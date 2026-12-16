# frozen_string_literal: true

#  USAGE::
#
#    bin/rails runner script/image_manifest.rb public/image_manifest.csv
#
#  Run nightly by script/update_snapshots. See ImageManifest.

path = ARGV.first
abort("Usage: bin/rails runner script/image_manifest.rb <output.csv>") \
  if path.blank? || ARGV.size > 1

ImageManifest.new.write_file(path)
