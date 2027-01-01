# frozen_string_literal: true

require("pathname")
require("yaml")

class ImageConfigData
  def initialize
    root = File.expand_path("..", __dir__)
    @env = ENV.fetch("RAILS_ENV", "development")
    @base_config = YAML.load_file("#{root}/config/image_config.yml")[@env]
    @worker_config_cache = {}
    @cache_mutex = Mutex.new
  end

  # Return config with worker-specific paths applied lazily
  def config
    # Check database worker number each time to support parallel testing
    # (Rails appends -N to database names for parallel workers)
    if parallel_test_mode?
      # Cache the worker-specific config to avoid repeated deep copies
      worker_id = database_worker_number
      # Thread-safe cache access to support multi-threaded environments
      @cache_mutex.synchronize do
        @worker_config_cache[worker_id] ||=
          apply_worker_specific_paths(@base_config)
      end
    else
      @base_config
    end
  end

  # Extract worker number from database name for parallel testing
  # Rails 7 parallel testing uses database names like mo_test-0, mo_test-1, etc.
  # This is publicly accessible so both app and test code can use it
  def database_worker_number
    return @database_worker_number if defined?(@database_worker_number)

    @database_worker_number = extract_database_worker_number
  end

  private

  def parallel_test_mode?
    # Rails 7 parallel testing appends worker numbers to database names
    # (e.g., mo_test-0, mo_test-1, etc.) but doesn't set TEST_ENV_NUMBER
    @env == "test" && database_worker_number.present?
  end

  def worker_suffix
    database_worker_number || "0"
  end

  def apply_worker_specific_paths(base_config)
    # Deep copy to avoid modifying the base config
    config = base_config.deep_dup

    # Update local_image_files path
    config["local_image_files"] =
      append_worker_suffix(config["local_image_files"])

    # Update image_sources paths
    config["image_sources"]&.each_value do |source_config|
      [:test, :read, :write].each do |key|
        next unless source_config[key].is_a?(String)
        next if source_config[key] == ":transferred_flag"

        source_config[key] = append_worker_suffix(source_config[key])
      end
    end

    config
  end

  def append_worker_suffix(path)
    # Don't modify URLs or special flags
    return path if path.start_with?("https://",
                                    "http://") || path == ":transferred_flag"

    # Handle file:// URLs and regular paths
    if path.start_with?("file://")
      prefix = "file://"
      actual_path = path.sub(%r{^file://}, "")
    else
      prefix = ""
      actual_path = path
    end

    # Append worker suffix to test_images, test_server paths
    modified_path = actual_path.gsub(
      %r{(test_images|test_server\d+|test_locales)(?=/|$)},
      "\\1-#{worker_suffix}"
    )

    "#{prefix}#{modified_path}"
  end

  # Extract worker number from database name (e.g., "mo_test-8" -> "8")
  # This works in both Rails 7 parallelization and parallel_tests gem
  def extract_database_worker_number
    require("active_record") unless defined?(ActiveRecord)
    return nil unless ActiveRecord::Base.connected?

    db_name = ActiveRecord::Base.connection_db_config.configuration_hash[:database]
    match = db_name.to_s.match(/-(\d+)$/)
    match ? match[1] : nil
  rescue StandardError
    nil
  end
end

IMAGE_CONFIG_DATA = ImageConfigData.new

MushroomObserver::Application.configure do
  # Ensure that these are defined in case we're executing this script
  # on its own (e.g., to provide access to configs for bash sripts).
  config.root = File.expand_path("..", __dir__)
  config.env  = ENV.fetch("RAILS_ENV", nil)

  # List of alternate server domains.  We redirect from each of these
  # to the real one.
  config.bad_domains = []

  config.site_name = "Mushroom Observer"
  config.domain = "mushroomobserver.org"
  config.http_domain = "https://mushroomobserver.org"

  # Base URL of the source repository.
  config.code_repository = "https://github.com/MushroomObserver"

  # Date after which votes become public.
  config.vote_cutoff = "19000101"

  # Code appended to ids to make "sync_id".  Must start with letter.
  config.server_code = "XX"

  # Default locale when nothing sets it explicitly.
  config.default_locale = "en"

  # Scan uploaded photos for field slip QR codes and auto-attach the
  # observation to the slip (and so its project). Also requires the
  # zbar tool (zbarimg) on the machine -- see FieldSlip::QRDecoder.
  config.field_slip_qr_detection = true

  # I18n namespace all our app-specific translations are kept in
  # inside localization files.
  config.locale_namespace = "mo"

  # Make Active Record use UTC instead of local time.  This is critical if we
  # want to sync up remote servers.  It causes Rails to store dates in UTC and
  # convert from UTC to whatever we've set the timezone to when reading them
  # back in.  It shouldn't actually make any difference how the database is
  # configured.  It takes dates as a string, stores them however it chooses,
  # performing whatever conversions it deems fit, then returns them back to us
  # in exactly the same format we gave them to it.  (NOTE: only the first line
  # should be necessary, but for whatever reason, Rails is failing to do the
  # other configs on some platforms.)
  config.time_zone = "America/New_York"

  # Date/time formats for website UI.
  config.web_date_format = "%Y-%m-%d"
  config.web_time_format = "%Y-%m-%d %H:%M:%S %Z (%z)"

  # Date/time formats for API XML responses.
  config.api_date_format = "%Y-%m-%d"
  config.api_time_format = "%Y-%m-%d %H:%M:%S"

  # Date/time formats for emails.
  config.email_date_format = "%Y-%m-%d"
  config.email_time_format = "%Y-%m-%d %H:%M:%S %Z (%z)"

  # Default theme for users not logged in, new users and robots.
  config.default_theme = "BlackOnWhite"

  # Available themes.
  config.themes = %w[Agaricus Amanita Cantharellaceae Hygrocybe BlackOnWhite]

  # Default email addresses.
  config.news_email_address = "news@#{config.domain}"
  config.noreply_email_address = "no-reply@#{config.domain}"
  config.accounts_email_address = "webmaster@#{config.domain}"
  config.webmaster_email_address = "webmaster@#{config.domain}"
  config.donation_business = "UQ23P3G6FBYKN"

  # Fill new Names' identifier, author, citation and classification
  # from Index Fungorum (NameCompletionJob and the Name form).
  config.complete_names = true

  # Take that classification from MycoBank, given credentials.mycobank.
  config.classify_names_from_mycobank = true

  # File where we keep name_lister data cache.
  config.name_lister_cache_file =
    "#{config.root}/app/javascript/src/name_list_data.js"

  # Configuration files for location validator.
  location_path = "#{config.root}/config/location/"
  config.location_continents_file = "#{location_path}continents.yml"
  config.location_countries_file = "#{location_path}countries.yml"
  config.location_states_file    = "#{location_path}states.yml"
  config.location_prefixes_file  = "#{location_path}prefixes.yml"
  config.location_bad_terms_file = "#{location_path}bad_terms.yml"
  config.unknown_location_name = "Earth"
  config.obs_location_max_area = 24_000
  # Geographic epsilon for bounding box comparisons (~11 meters at equator).
  # Used for: rounding tolerance, point vs box threshold, minimal box size.
  config.box_epsilon = 0.0001

  # Limit the number of objects we draw on a google map.
  config.max_map_objects = 100

  # Where images are kept locally until they are transferred.
  # In test environment with parallel workers, paths include worker ID
  # to avoid conflicts
  # Define as a method to ensure lazy evaluation for parallel testing
  def config.local_image_files
    format(IMAGE_CONFIG_DATA.config["local_image_files"], root: MO.root)
  end

  # Path to the mail-delivery debug log. Per-worker in test mode so
  # parallel workers don't write to a shared file (the
  # MailDeliveryErrorLoggingTest reads this file by offset and would
  # see other workers' lines if they shared it). Returned as a
  # Pathname for callers that want to call open/exist?/etc. on it.
  def config.email_debug_log_path
    name = if env == "test" &&
              (worker_num = IMAGE_CONFIG_DATA.database_worker_number)
             "email-debug-#{worker_num}.log"
           else
             "email-debug.log"
           end
    Pathname.new("#{root}/log/#{name}")
  end

  # Definition of image sources.  Keys are :test, :read and :write.  Values are
  # URLs.  Leave :write blank for read-only sources.  :transferred_flag tells MO
  # to test for existence of file by using image#transferred flag.
  # Define as a method to ensure lazy evaluation for parallel testing
  def config.image_sources
    IMAGE_CONFIG_DATA.config["image_sources"]
  end

  # Search order when serving images.
  # Key is size, e.g., :thumbnail, :small, etc.
  # config.image_precedence = {
  #   :default => [:local, :mycolab]
  # }
  # config.image_fallback_source = :mycolab

  # Array of sizes to be kept on the web server, e.g., :thumbnail, :small, etc.
  # Define as a method to ensure lazy evaluation for parallel testing
  def config.keep_these_image_sizes_local
    IMAGE_CONFIG_DATA.config["keep_these_image_sizes_local"]
  end

  # We transfer originals to cloud archive storage right away, but we keep
  # them on the image server for as long as we can, deleting them in batches.
  # All images with `id >= next_image_id_to_go_to_cloud` are still being served
  # from the image server. NOTE: this number must be kept in sync with the
  # nginx configuration!
  config.next_image_id_to_go_to_cloud = 0

  # This is where original images from cloud storage are temporarily cached.
  config.local_original_image_cache_path = "#{config.root}/public/orig_cache"
  config.local_original_image_cache_url = "/orig_cache"

  # Maximum number of original images per day a user is allowed to download.
  config.original_image_user_quota = 100
  config.original_image_site_quota = 10_000

  # Cloud storage bucket name.
  config.image_bucket_name = "mo-image-archive-bucket"

  # Limit size of image uploads (ImageMagick bogs down on large images).
  config.image_upload_max_size = 20_971_520 # 20*1024*1024 = 20 Mb

  # Files used to prevent abuse of server.
  # Define as methods to ensure worker-specific paths in parallel testing
  def config.blocked_ips_file
    if env == "test" &&
       (worker_num = IMAGE_CONFIG_DATA.database_worker_number)
      "#{root}/config/blocked_ips-#{worker_num}.txt"
    else
      "#{root}/config/blocked_ips.txt"
    end
  end

  def config.okay_ips_file
    if env == "test" &&
       (worker_num = IMAGE_CONFIG_DATA.database_worker_number)
      "#{root}/config/okay_ips-#{worker_num}.txt"
    else
      "#{root}/config/okay_ips.txt"
    end
  end

  def config.ip_stats_file
    if env == "test" &&
       (worker_num = IMAGE_CONFIG_DATA.database_worker_number)
      "#{root}/log/ip_stats-#{worker_num}.txt"
    else
      "#{root}/log/ip_stats.txt"
    end
  end

  # Flag intended for controller when the debugger gets invoked.
  # Use with lines like: debugger if MO.debugger_flag
  config.debugger_flag = false

  # Watch objects with comment wars between these two sets of users.
  config.water_users = []
  config.oil_users   = []

  # List of IP addresses to blacklist no longer in Rails
  # Instead will be handled in Iptables

  # Default "secret key", see rails docs.
  config.secret_key_base = "a" * 30

  # EOL parameters.
  config.eol_ranks = %w[
    Form Variety Subspecies Genus Family Order Class Phylum Kingdom
  ]
  config.eol_ranks_for_export = %w[Form Variety Subspecies Species Genus]
  config.eol_min_image_vote = 2
  config.eol_min_observation_vote = 2.4

  # MyCoPortal export parameters.
  config.mycoportal_min_observation_vote = 2.0
  config.mycoportal_excluded_names = [
    "Duplicate", "Undetermined", "Mixed collection", "Non-fungal",
    "Slime-flux", "Eukarya", "Eukaryota"
  ]

  # Default number of items for an RSS page
  config.default_layout_count = 12

  # Max number of results Query will put in "IN (...)" clauses.  This
  # was originally 1000, but searching for "Russula" or "Amanita" now
  # exceeds that limit (Dec. 2024) and is causing issues.  Raising it
  # to 10,000 allows those cases to work.  Tested a simple query with
  # 11,000 ids on the current version of MySQL which completed in
  # around 0.1 seconds.
  config.query_max_array = 10_000

  # Filter(s) to apply to all Querys
  config.default_content_filter = nil

  # Maximum number of Observations that can be downloaded in a single request
  config.max_downloads = 5000

  # Above this many Observations, SpeciesLists::ObservationsController's
  # bulk add/remove asks for confirmation before running.
  config.max_species_list_bulk_edit = 100

  # List of User ids of users that can see the image recognition
  # "Suggest Names" button on the observation page.
  config.image_model_beta_testers = [103_233]

  # Header for print_labels RTF file.
  config.label_rtf_header_file = "#{config.root}/public/label_header.rtf"
end
