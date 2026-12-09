# frozen_string_literal: true

# Replays RedundantEmailMonitor's rule over mail debug logs: would it
# have alerted, and on what? Read-only.
#
#   bin/rails runner script/replay_email_tripwire.rb [LOG ...] \
#     [--window=1] [--threshold=6] [--near=3] [--list=25] [--top=20]
#
# A LOG may be a file, a .gz file, or a directory read recursively.
# With none given it reads MO.email_debug_log_path; --window is hours,
# and the window and threshold default to the live monitor's.
class EmailTripwireReplay
  OPTIONS = { "window" => nil, "threshold" => nil, "near" => nil,
              "list" => 25, "top" => 20 }.freeze

  # One pass over the log, collecting send times per fingerprint.
  class Log
    LINE = /^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d [-+]\d{4}) MAIL (\S+)(.*)$/
    FIELD = /(\w+)=(\S+)/
    PROGRESS_EVERY = 100_000

    attr_reader :times, :by_recipient, :lines, :sends, :first_at, :last_at

    def initialize(paths)
      @paths = paths
      @times = {}
      @by_recipient = {}
      @lines = 0
      @sends = 0
    end

    def read
      @paths.each { |path| read_one(path) }
      self
    end

    private

    def read_one(path)
      each_line(path) do |line|
        @lines += 1
        progress if (@lines % PROGRESS_EVERY).zero?
        record(line)
      end
    end

    def each_line(path, &block)
      return File.foreach(path, &block) unless path.to_s.end_with?(".gz")

      Zlib::GzipReader.open(path) { |gz| gz.each_line(&block) }
    end

    def record(line)
      return unless (match = LINE.match(line))

      at = Time.zone.parse(match[1])
      @sends += 1
      span(at)
      fields = match[3].scan(FIELD).to_h
      (@times[fingerprint(match[2], fields)] ||= []) << at
      tally_recipient(fields["to"], match[2])
    end

    def span(at)
      @first_at = at if @first_at.nil? || at < @first_at
      @last_at = at if @last_at.nil? || at > @last_at
    end

    # Per recipient, how much email and from which mailers, which is the
    # question a threshold is chosen against.
    def tally_recipient(recipient, template)
      return if recipient.blank?

      entry = (@by_recipient[recipient] ||= { total: 0, mailers: {} })
      entry[:total] += 1
      entry[:mailers][template] = entry[:mailers].fetch(template, 0) + 1
    end

    # An approximation of the live fingerprint: a line holds the ids its
    # mailer handed debug_log, not the records the monitor reads off the
    # view params. The import digest logs a count and no ids, so its
    # repeats group by that count; merge_request and webmaster_question
    # log nothing and are missing here. `from` is left out: who sent an
    # email is not what makes it redundant to its recipient.
    def fingerprint(template, fields)
      about = fields.except("from", "to").sort.map { |k, v| "#{k}=#{v}" }
      "#{template} to=#{fields["to"]} #{about.join(" ")}".strip
    end

    def progress
      warn("  #{@lines} lines, #{@sends} sends, #{@times.size} fingerprints")
    end
  end

  def self.run(argv)
    new(argv).run
  end

  def initialize(argv)
    @given = []
    @options = OPTIONS.dup
    parse(argv)
    @options["window"] ||= RedundantEmailMonitor::WINDOW.in_hours.to_i
    @options["threshold"] ||= RedundantEmailMonitor::THRESHOLD
    @options["near"] ||= [@options["threshold"] / 2, 2].max
    @given = [MO.email_debug_log_path] if @given.empty?
  end

  def run
    paths = expand(@given)
    abort("No logs found in #{@given.join(", ")}") if paths.empty?

    @log = Log.new(paths).read
    header(paths)
    section("WOULD HAVE ALERTED", hits)
    section("NEAR MISSES (peak >= #{@options["near"]})", near_misses)
    recipients
  end

  private

  def parse(argv)
    argv.each do |arg|
      if (match = /^--(\w+)=(\d+)$/.match(arg)) && OPTIONS.key?(match[1])
        @options[match[1]] = match[2].to_i
      elsif arg.start_with?("-")
        abort("Unknown option #{arg}. See the comment at the top of " \
              "script/replay_email_tripwire.rb")
      else
        @given << arg
      end
    end
  end

  def expand(given)
    given.flat_map do |path|
      if File.directory?(path)
        Dir.glob("#{path}/**/*").select { |f| File.file?(f) }
      else
        File.exist?(path) ? [path] : abort("No such log: #{path}")
      end
    end.sort
  end

  def threshold = @options["threshold"]

  def hits
    peaks.select { |_key, peak| peak >= threshold }
  end

  def near_misses
    peaks.select do |_key, peak|
      peak >= @options["near"] && peak < threshold
    end
  end

  # The most sends one fingerprint saw inside one window, which is what
  # the counter would have reached before expiring.
  def peaks
    @peaks ||= @log.times.to_h { |key, at| [key, peak(at.sort!)] }.
               sort_by { |_key, count| -count }
  end

  def peak(times)
    window = @options["window"].hours
    best = 0
    start = 0
    times.each_with_index do |at, i|
      start += 1 while at - times[start] > window
      best = [best, i - start + 1].max
    end
    best
  end

  def header(paths)
    puts("Tripwire replay: #{paths.size} log(s), #{paths.first} .. " \
         "#{paths.last}")
    puts("window #{@options["window"]}h, threshold #{threshold} -- " \
         "#{@log.sends} sends of #{@log.lines} lines, " \
         "#{stamp(@log.first_at)} to #{stamp(@log.last_at)}")
  end

  # Volume per recipient, which is how a threshold gets chosen: a person
  # on a lot of ordinary email is who a tighter one would reach first.
  def recipients
    all = @log.by_recipient.sort_by { |_to, tally| -tally[:total] }
    puts("\nTOP RECIPIENTS (#{all.size} addressed)")
    rows = all.first(@options["top"])
    logins = logins_for(rows.map(&:first))
    rows.each { |to, tally| recipient_row(to, tally, logins) }
  end

  def recipient_row(recipient, tally, logins)
    puts(format("  %-6d %-28s %s", tally[:total],
                logins[recipient.to_i] || recipient,
                mailer_breakdown(tally[:mailers])))
  end

  def mailer_breakdown(mailers)
    mailers.sort_by { |_name, count| -count }.first(4).
      map { |name, count| "#{name}=#{count}" }.join(" ")
  end

  def logins_for(ids)
    User.where(id: ids.map(&:to_i)).pluck(:id, :login).
      to_h { |id, login| [id, "#{login} (#{id})"] }
  end

  def section(title, rows)
    puts("\n#{title} (#{rows.size})")
    return puts("  none") if rows.empty?

    rows.first(@options["list"]).each { |key, peak| row(key, peak) }
    return unless rows.size > @options["list"]

    puts("  ... #{rows.size - @options["list"]} more")
  end

  def row(key, peak)
    at = @log.times[key]
    puts(format("  peak %-5d total %-6d %s .. %s  %s", peak, at.size,
                stamp(at.first), stamp(at.last), key))
  end

  def stamp(time) = time&.strftime("%Y-%m-%d %H:%M")
end

EmailTripwireReplay.run(ARGV)
