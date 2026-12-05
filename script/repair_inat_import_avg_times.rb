# frozen_string_literal: true

# Repair `inat_imports.avg_import_time` rows left holding hours (#5831).
# The clock timing one observation used to start when the previous one
# finished, so skips, page fetches and a continuation batch's wait in
# the queue landed on the next observation to import; at a run count of
# 1 the moving average collapses to that one reading. The repair falls
# back on the row's accumulated mean.

# Dry run by default:
#     bin/rails runner script/repair_inat_import_avg_times.rb
# Live:
#     bin/rails runner script/repair_inat_import_avg_times.rb --apply

apply = false
ARGV.each do |arg|
  case arg
  when "--apply" then apply = true
  else
    warn("Unknown argument: #{arg}")
    warn("Usage: bin/rails runner script/repair_inat_import_avg_times.rb " \
         "[--apply]")
    exit(1)
  end
end

# Above this, a per-observation average is not describing an import:
# production's accumulated means top out at 118 seconds.
IMPLAUSIBLE_SECONDS = 60

# And a reading this far above the row's accumulated mean is the
# collapsed-moving-average artifact rather than a slow run.
MULTIPLE_OF_MEAN = 2

def accumulated_mean(import)
  count = import.total_imported_count.to_i
  return nil unless count.positive?

  import.total_seconds.to_f / count
end

# Returns [found?, value, why]. A row whose mean is itself implausible
# imported too few observations to average out the inflation, so the
# value is cleared and `InatImport#observed_import_seconds` falls back
# on the user's history.
def repair_for(import)
  mean = accumulated_mean(import)
  return [false, nil, "no imports recorded, so no mean to read"] if mean.nil?

  if mean > IMPLAUSIBLE_SECONDS
    return [true, nil,
            "cleared: its mean over #{import.total_imported_count} " \
            "import(s) is #{mean.round(1)}s, carrying the same inflation"]
  end

  if import.avg_import_time.to_f <= mean * MULTIPLE_OF_MEAN
    return [false, nil, "within #{MULTIPLE_OF_MEAN}x of its mean"]
  end

  [true, mean.round(1),
   "accumulated mean of #{import.total_imported_count} imports"]
end

candidates = InatImport.
             where(InatImport[:avg_import_time].gt(IMPLAUSIBLE_SECONDS)).
             order(:id)

puts("#{candidates.count} rows hold an avg_import_time over " \
     "#{IMPLAUSIBLE_SECONDS}s.")

repaired = 0
skipped = 0
candidates.each do |import|
  found, new_avg, why = repair_for(import)
  was = import.avg_import_time.to_f.round(1)
  unless found
    skipped += 1
    puts("  skip  id=#{import.id} avg=#{was}s - #{why}")
    next
  end

  repaired += 1
  puts("  fix   id=#{import.id} avg=#{was}s -> " \
       "#{new_avg ? "#{new_avg}s" : "none"} - #{why}")
  import.update_columns(avg_import_time: new_avg) if apply
end

puts("")
puts("#{repaired} to repair, #{skipped} left as they are.")
unless apply
  puts("Dry run - nothing written. To apply: bin/rails runner " \
       "script/repair_inat_import_avg_times.rb --apply")
end
