# frozen_string_literal: true

# Fills Observation#inat_public_lat, #inat_public_lng and
# #inat_public_accuracy for Observations imported before those columns
# existed, from the "Public lat/lng: 44.01,-123.11 +/-133 m" line of the
# iNat snapshot note. Covers every Observation with a snapshot, whether
# or not it is a reflection.
# Idempotent: reads only rows whose columns are still nil.
#
#   bin/rails runner script/backfill_inat_public_gps_attributes.rb
#   bin/rails runner script/backfill_inat_public_gps_attributes.rb --apply

class InatPublicGpsBackfill
  PUBLIC_GPS = %r{(-?\d+(?:\.\d+)?),\s*(-?\d+(?:\.\d+)?)\s*
                  \+/-\s*(\d+(?:\.\d+)?)?\s*m\b}x
  PROGRESS_EVERY = 5_000
  COMMAND = "bin/rails runner script/backfill_inat_public_gps_attributes.rb"
  USAGE = "Usage: #{COMMAND} [--apply]".freeze

  def initialize(argv)
    unknown = argv - ["--apply"]
    abort("Unknown argument(s): #{unknown.join(" ")}\n#{USAGE}") if unknown.any?

    @apply = argv.include?("--apply")
    @counts = Hash.new(0)
  end

  def run
    total = scope.count
    puts("#{total} candidate Observations without public GPS.")
    scope.find_each { |obs| process(obs, total) }
    report
  end

  private

  # Notes are YAML, which writes the symbol key as ":key:".
  def scope
    Observation.where(inat_public_lat: nil).
      where(Observation[:notes].matches("%:#{snapshot_key}:%"))
  end

  def snapshot_key = Observation.inat_snapshot_key

  def process(obs, total)
    @counts[:read] += 1
    attrs = public_gps_attributes(obs.notes[snapshot_key])
    if attrs
      obs.update_columns(attrs) if @apply
      @counts[:filled] += 1
    else
      puts("No public GPS in snapshot: observation #{obs.id}")
      @counts[:no_gps] += 1
    end
    progress(total)
  end

  def public_gps_attributes(snapshot)
    match = snapshot.to_s.match(PUBLIC_GPS)
    return unless match

    { inat_public_lat: match[1].to_f, inat_public_lng: match[2].to_f,
      inat_public_accuracy: match[3]&.to_f }
  end

  def progress(total)
    return unless (@counts[:read] % PROGRESS_EVERY).zero?

    warn("  #{@counts[:read]}/#{total}")
  end

  def report
    verb = @apply ? "Filled" : "Would fill"
    puts("#{verb} #{@counts[:filled]}; " \
         "#{@counts[:no_gps]} have no public GPS in their snapshot.")
    return if @apply

    puts("Dry run - nothing written. To apply: #{COMMAND} --apply")
  end
end

InatPublicGpsBackfill.new(ARGV).run if $PROGRAM_NAME == __FILE__
