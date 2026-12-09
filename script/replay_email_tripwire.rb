# frozen_string_literal: true

# Replays RedundantEmailMonitor's rule over a mail debug log: would it
# have alerted, and on what? Read-only.
#
#   bin/rails runner script/replay_email_tripwire.rb [LOG] \
#     [--window=3] [--threshold=12] [--near=6] [--list=25]
#
# LOG defaults to MO.email_debug_log_path; --window is in hours.
class EmailTripwireReplay
  OPTIONS = { "window" => 3, "threshold" => nil, "near" => nil,
              "list" => 25 }.freeze

  # One pass over the log, collecting send times per fingerprint.
  class Log
    LINE = /^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d [-+]\d{4}) MAIL (\S+)(.*)$/
    FIELD = /(\w+)=(\S+)/
    PROGRESS_EVERY = 100_000

    attr_reader :times, :lines, :sends, :first_at, :last_at

    def initialize(path)
      @path = path
      @times = {}
      @lines = 0
      @sends = 0
    end

    def read
      File.foreach(@path) do |line|
        @lines += 1
        progress if (@lines % PROGRESS_EVERY).zero?
        record(line)
      end
      self
    end

    private

    def record(line)
      return unless (match = LINE.match(line))

      at = Time.zone.parse(match[1])
      @sends += 1
      @first_at = at if @first_at.nil? || at < @first_at
      @last_at = at if @last_at.nil? || at > @last_at
      (@times[fingerprint(match[2], match[3])] ||= []) << at
    end

    # An approximation of the live fingerprint: a line holds the ids its
    # mailer handed debug_log, not the records the monitor reads off the
    # view params. The import digest logs a count and no ids, so its
    # repeats group by that count; merge_request and webmaster_question
    # log nothing and are missing here. `from` is left out: who sent an
    # email is not what makes it redundant to its recipient.
    def fingerprint(template, rest)
      fields = rest.scan(FIELD).to_h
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
    @path = nil
    @options = OPTIONS.dup
    parse(argv)
    @options["threshold"] ||= RedundantEmailMonitor::THRESHOLD
    @options["near"] ||= [@options["threshold"] / 2, 2].max
    @path ||= MO.email_debug_log_path
  end

  def run
    abort("No such log: #{@path}") unless File.exist?(@path)

    @log = Log.new(@path).read
    header
    section("WOULD HAVE ALERTED", hits)
    section("NEAR MISSES (peak >= #{@options["near"]})", near_misses)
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
        @path = arg
      end
    end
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

  def header
    puts("Tripwire replay: #{@path}")
    puts("window #{@options["window"]}h, threshold #{threshold} -- " \
         "#{@log.sends} sends of #{@log.lines} lines, " \
         "#{stamp(@log.first_at)} to #{stamp(@log.last_at)}")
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
