# frozen_string_literal: true

# Strips the `!image ID!` Textile macro out of every GlossaryTerm's
# description (see GlossaryTerm's callbacks for the mechanism --
# #5682), saving each affected term under the webmaster account.
#
# Dry run by default -- nothing written. To apply:
#   bin/rails runner script/strip_glossary_image_macros.rb --apply

APPLY = ARGV.delete("--apply")
unless ARGV.empty?
  warn("Unknown argument(s): #{ARGV.join(" ")}")
  exit(1)
end

WEBMASTER_ID = 55_281

def report(term, before)
  puts("##{term.id} #{term.name}")
  if term.recovered_image_ids.present?
    puts("  attaching image(s): #{term.recovered_image_ids.join(", ")}")
  end
  puts("  before: #{before[-80..]&.inspect}")
  puts("  after:  #{term.description[-80..]&.inspect}")
  puts
end

count = 0
GlossaryTerm.find_each do |term|
  next unless term.description&.match?(GlossaryTerm::IMAGE_MACRO)

  before = term.description
  term.current_user = User.find(WEBMASTER_ID)
  if APPLY
    term.save!
  else
    term.valid? # runs before_validation (the strip) without persisting
  end
  next if term.description == before

  count += 1
  report(term, before)
end

puts("#{count} term(s) #{APPLY ? "updated" : "would be updated"}.")
if APPLY
  puts("Applied.")
else
  puts("Dry run -- nothing written. To apply: " \
       "bin/rails runner script/strip_glossary_image_macros.rb --apply")
end
