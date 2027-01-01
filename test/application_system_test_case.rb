# frozen_string_literal: true

# Set env var to run with window:
# HEADLESS=0 rails test:system, or for a specific test:
# HEADLESS=0 rails t test/system/your_test.rb:234 (line number, optional)
require("test_helper")
require("database_cleaner/active_record")
require("capybara/cuprite")
require("test_helpers/system/cuprite_setup")
require("test_helpers/system/cuprite_helpers")

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  # Maps JS API key whitelists ports 3000-3009 (start at 3001, not
  # 3000, so a running `bin/rails server` is left alone).
  #
  # Parallel Chromium workers risk CPU/memory contention. Drop to 1
  # if that causes widespread, unrelated system-test timing failures.
  MAPS_API_PORT_FIRST = 3001
  MAPS_API_PORT_COUNT = 2
  parallelize(workers: MAPS_API_PORT_COUNT)

  driven_by :mo_cuprite, using: :chromium
  # Include MO's helpers
  include GeneralExtensions
  include FlashExtensions
  include CapybaraSessionExtensions
  include CapybaraMacros
  include CupriteHelpers

  # Capybara registers :puma logging a startup banner unless Silent:
  # true; the registered proc signature cannot take that flag
  # directly, so wrap registration and force it, keeping
  # NoTestConsoleNoise from flagging the first test per worker. Set at
  # class-load time, not in #setup -- the first test in a fresh worker
  # process can trigger a server boot before any instance's #setup
  # runs, which raced the :puma_silent assignment when it lived there.
  Capybara.register_server(:puma_silent) do |app, port, host|
    Capybara.servers[:puma].call(app, port, host, Silent: true)
  end
  Capybara.server = :puma_silent

  def setup
    # Be sure your test sets up/waits on authenticated requests correctly!
    ApplicationController.allow_forgery_protection = true

    # experimental, does it fix pending logins?
    Capybara.reset_sessions!
    # Capybara.current_driver = :mo_cuprite
    Capybara.server_host = "localhost"
    # One Maps-whitelisted port per worker (MAPS_API_PORT_FIRST..+N),
    # skipping 3000 so a running `bin/rails server` is left alone.
    # Serial runs leave TEST_ENV_NUMBER unset -> port 3001.
    Capybara.server_port = MAPS_API_PORT_FIRST + ENV["TEST_ENV_NUMBER"].to_i
    # Normalize whitespaces when using `has_text?` and similar matchers,
    # i.e., ignore newlines, trailing spaces, etc.
    # That makes tests less dependent on slight UI changes.
    Capybara.default_normalize_ws = true
    # Usually, especially when using Selenium, developers tend to increase the
    # max wait time. With Cuprite, there is no need for that - except on GitHub.
    # you can set the Capybara default value 2 here explicitly, but fails on CI.
    Capybara.default_max_wait_time = 3
    # disable CSS transitions and jQuery animations
    Capybara.disable_animation = true
    # Capybara.always_include_port = true
    # Capybara.raise_server_errors = true
    # default in test_helper = true. some SO threads suggest false
    self.use_transactional_tests = true

    # using_session tracks the last session name for failure
    # screenshots across multi-session (e.g. WebSocket) tests.
    Capybara.singleton_class.prepend(Module.new do
      attr_accessor :last_used_session

      def using_session(name, &block)
        self.last_used_session = name
        super
      ensure
        self.last_used_session = nil
      end
    end)

    # https://github.com/DatabaseCleaner/database_cleaner
    # https://github.com/DatabaseCleaner/database_cleaner#minitest-example
    # https://stackoverflow.com/questions/15675125/database-cleaner-not-working-in-minitest-rails
    DatabaseCleaner.strategy = :transaction # :transaction :truncation
    DatabaseCleaner.start

    # Treat Rails html requests as coming from non-robots.
    # If it's a bot, controllers often do not serve the expected content.
    # The requester looks like a bot to the `browser` gem because the User Agent
    # in the request is blank. I don't see an easy way to change that. -JDC
    MO.bot_enabled = false
  end

  def teardown
    silence_action_cable_disconnect_noise do
      close_action_cable_connections
      Capybara.reset_sessions!
    end
    Capybara.use_default_driver

    DatabaseCleaner.clean

    ApplicationController.allow_forgery_protection = false
    MO.bot_enabled = true
  end

  private

  # Capybara.reset_sessions! kills the browser context outright
  # without closing a page's live Turbo Cable subscription (e.g.
  # CameraInfo's exif_geocode turbo_stream_from) -- ActionCable logs
  # that severed socket as an ERROR. Closing each connection sends a
  # clean close frame first, through ActionCable's public API,
  # before the context teardown touches the socket.
  def close_action_cable_connections
    ActionCable.server.connections.each do |connection|
      connection.close
    rescue StandardError
      nil
    end
  end

  # Even with the graceful close above, a message already in flight
  # when the browser tears down (e.g. a "subscribe" the worker pool
  # hasn't dispatched yet, or a write racing the socket's close) can
  # still have ActionCable log an ERROR for the now-dead connection
  # -- ActionCable's connection/worker loggers all delegate to this
  # same Rails.logger instance, so raising its level for this span
  # silences that specific, expected noise.
  def silence_action_cable_disconnect_noise
    logger = Rails.logger
    previous_level = logger.level
    logger.level = Logger::FATAL
    yield
  ensure
    logger.level = previous_level
  end
end
