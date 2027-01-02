# frozen_string_literal: true

# Abstract base class for image components. Provides shared functionality
# for rendering images with:
# - Lazy loading with aspect ratio preservation
# - Lightbox support
# - Vote sections
# - Stretched links (GET, POST, PUT, PATCH, DELETE)
# - Original filename display
# - Image sizing calculations
#
# Subclasses should implement view_template to define their specific rendering.
class Components::Image::Base < Components::Base
  # Type definitions
  Size = _Union(*::Image::ALL_SIZES)
  Verb = _Union(:get, :post, :put, :patch, :delete)
  Fit = _Union(:cover, :contain)

  # Core properties
  prop :user, _Nilable(User)
  prop :image, _Nilable(::Image)

  # Allow for explicitly passed img_id in uploads
  # String IDs are needed for form components (e.g., Form::UploadGallery::Item)
  # that handle newly uploaded images with provisional IDs before persistence.
  prop :img_id, _Union(Integer, String, nil) do |value|
    case value
    when Integer then value.to_s
    when String then value
    end
  end

  # Display options
  prop :size, Size, default: :small
  prop :votes, _Boolean, default: true
  prop :original, _Boolean, default: false
  prop :is_set, _Boolean, default: true
  prop :full_width, _Boolean, default: false
  prop :notes, String, default: ""
  prop :extra_classes, String, default: ""
  prop :id_prefix, String, default: "interactive_image"
  # Suppress the inline filename/id-badge row -- for a caller that
  # renders `Image::OriginalFilenameRow` directly somewhere else (e.g.
  # a Panel's `:body` slot instead of this component's inline
  # placement).
  prop :show_filename_row, _Boolean, default: true

  # Link configuration
  prop :image_link, _Nilable(_Union(String, Hash)), default: nil
  prop :link_method, Verb, default: :get
  # Set false to render a plain, non-clickable thumbnail, skipping
  # even the default `image_path` fallback. The lightbox/zoom overlay
  # is unaffected (see `render_image_overlays`) -- a separate trigger.
  prop :link, _Boolean, default: true
  prop :link_new_tab, _Boolean, default: false

  # Image fitting and data
  prop :fit, Fit, default: :cover
  prop :data, _Hash(Symbol, _Any), default: -> { {} }
  prop :data_sizes, _Hash(String, Integer), default: -> { {} }

  # Lightbox and observation context
  prop :obs, _Union(Observation, Hash), default: -> { {} }
  prop :identify, _Boolean, default: false
  prop :observation_view, _Nilable(ObservationView), default: nil

  # Upload mode (no image instance)
  prop :upload, _Boolean, default: false

  # This should be implemented by subclasses
  def view_template
    raise(NotImplementedError.new("Subclasses must implement view_template"))
  end

  protected

  # Extract image instance and ID from the image prop.
  # Allow for explicitly passed img_id in uploads
  def extract_image_and_id
    if @image.is_a?(::Image)
      @img_id ||= @image.id
      [@image, @img_id]
    else
      @img_id ||= @image
      [nil, @img_id]
    end
  end

  # Build all rendering data needed for image display
  def build_render_data(img_instance, img_id)
    img_urls = fetch_image_urls(img_instance, img_id)
    sizing = calculate_sizing(img_instance)

    {
      img_src: img_urls[@size] || "",
      img_class: build_image_classes,
      img_data: build_data_attributes(img_urls),
      img_id: img_id,
      # Size-scoped so a broadcast re-render of one size (see
      # Image#broadcast_processed_update) targets only the element
      # actually showing that size -- the same image can be on-screen
      # at different sizes on different pages (grid-box thumbnail
      # vs. image-show huge vs. edit-page medium), all sharing the
      # same default id_prefix.
      html_id: "#{@id_prefix}_#{img_id}_#{@size}",
      proportion: sizing[:proportion],
      width: sizing[:width],
      image_link: @link && (normalize_link(@image_link) || image_path(img_id)),
      lightbox_data: build_lightbox_data(img_instance, img_id, img_urls)
    }
  end

  def fetch_image_urls(img_instance, img_id)
    return {} if @upload

    img_instance&.all_urls || ::Image.all_urls(img_id)
  end

  def build_image_classes
    class_names("img-fluid ab-fab object-fit-#{@fit}", @extra_classes)
  end

  def build_data_attributes(img_urls)
    { src: img_urls[@size] || "" }.merge(@data)
  end

  # Calculate image sizing for lazy load aspect ratio
  def calculate_sizing(img_instance)
    return { proportion: 100, width: false } unless img_instance

    proportion = calculate_proportion(img_instance)
    width_value = calculate_width(img_instance, proportion[:ratio])

    {
      proportion: proportion[:padding],
      width: width_value
    }
  end

  def calculate_proportion(img_instance)
    img_width = BigDecimal(img_instance.width || 100)
    img_height = BigDecimal(img_instance.height || 100)
    img_proportion = img_height / img_width
    img_padding = (img_proportion * 100).to_f.truncate(1)

    # Limit proportion 1.3:1 h/w for thumbnail
    img_padding = "133.33" if img_padding.to_i > 133

    { padding: img_padding, ratio: img_proportion }
  end

  def calculate_width(img_instance, img_proportion)
    return false if @full_width

    img_width = BigDecimal(img_instance.width || 100)
    img_height = BigDecimal(img_instance.height || 100)
    size_index = ::Image::ALL_SIZES_INDEX[@size]

    container_width = if img_width > img_height
                        size_index
                      else
                        size_index / img_proportion
                      end
    container_width.to_f.truncate(0)
  end

  # Build lightbox data hash
  def build_lightbox_data(img_instance, img_id, img_urls)
    return nil unless img_instance

    lb_size = @user&.image_size&.to_sym || :huge

    {
      url: img_urls[lb_size],
      id: @is_set ? "observation-set" : SecureRandom.uuid,
      image: img_instance,
      image_id: img_id,
      obs: @obs,
      identify: @identify,
      observation_view: @observation_view
    }
  end

  # `div`, not `a` -- the caption sibling rendered inside it (see
  # `render_lightbox_caption`) contains interactive content (vote
  # buttons, propose-naming modal trigger), and HTML forbids nesting
  # interactive content inside an `<a>`. lightGallery binds its click
  # listener to whatever matches its `.theater-btn` selector and
  # reads `href` off that element for the full-size image URL --
  # vendored lightgallery.js's `convertToData` maps a literal `href`
  # attribute (not just `data-href`) to `src`, so this works as both
  # click target and image-URL source without being an anchor.
  def render_lightbox_link
    lightbox_data = @data&.[](:lightbox_data)
    return unless lightbox_data

    div(
      href: lightbox_data[:url],
      class: "theater-btn btn btn-overlay",
      role: "button",
      tabindex: "0",
      data: { sub_html: ".lightbox-caption" }
    ) do
      Icon(type: :fullscreen)
      render_lightbox_caption(lightbox_data)
    end
  end

  # The caption itself: hidden, and nested inside the theater-btn so
  # lightGallery's `subHtmlSelectorRelative: true` (see
  # lightgallery_controller.js) scopes its `.lightbox-caption` lookup
  # to *this* item specifically (`$LG(items).eq(e).find(...)`) instead
  # of grabbing the first `.lightbox-caption` anywhere on the page. A
  # real, stably-`id`'d DOM element -- not a captured-HTML string --
  # means Turbo Streams can target it directly and lightGallery re-reads
  # it fresh from the DOM on every slide open, so ordinary
  # `turbo_stream.replace`/`update` calls just work, open or closed.
  def render_lightbox_caption(lightbox_data)
    # `hidden`, not just `.d-none` -- Capybara's non-JS integration
    # tests don't honor CSS classes, only the `hidden` attribute.
    div(class: "lightbox-caption d-none", hidden: true,
        id: "lightbox_caption_#{lightbox_data[:image_id]}") do
      ImageFragment(
        type: :lightbox_caption,
        user: @user,
        image: lightbox_data[:image],
        image_id: lightbox_data[:image_id],
        obs: lightbox_data[:obs],
        identify: lightbox_data[:identify],
        observation_view: lightbox_data[:observation_view],
        votes: @votes
      )
    end
  end

  # Render vote section for an image using ImageVoteInterface component
  def render_image_vote_section
    return unless @votes && @img_instance

    ImageFragment(type: :lazy_vote_interface, image: @img_instance,
                  context: vote_context)
  end

  # Which VoteInterface surface this is -- :grid by default (a
  # single-image hover overlay, InteractiveImage); Carousel::Item
  # overrides to :carousel (per-slide caption, different tooltip
  # placement/container needs -- see VoteInterface#context doc).
  def vote_context
    :grid
  end

  # Original filename + id badge row. Skipped entirely when
  # `show_filename_row` is false -- a caller rendering
  # `Image::OriginalFilenameRow` itself elsewhere (see that class).
  def render_original_filename
    return unless @show_filename_row && @img_instance

    render(Components::Image::OriginalFilenameRow.new(
             image: @img_instance, attempt: @original
           ))
  end

  # Render stretched link based on link method
  def render_stretched_link
    path = @data&.[](:image_link)

    case @link_method
    when :get
      Link(type: :get, name: "", target: path, new_tab: @link_new_tab,
           class: stretched_link_classes)
    when :post, :put, :patch, :delete
      # These require a mutation Button, which generates a form with
      # CSRF protection (Button::CRUDBase defaults `form: { data:
      # { turbo: true } }`, matching the original `button_to` call).
      # `variant: :strip` skips the default btn framing so only
      # `stretched_link_classes` apply, and `icon: nil` suppresses
      # Button::Delete's default delete icon -- both matching the
      # bare, empty stretched-link content of the original.
      Button(
        type: @link_method,
        name: "",
        icon: nil,
        target: path,
        variant: :strip,
        class: stretched_link_classes
      )
    end
  end

  # CSS classes for stretched links
  def stretched_link_classes
    "image-link ab-fab stretched-link"
  end

  # Normalize link to URL string (convert Hash to URL if needed)
  def normalize_link(link)
    return nil if link.nil?
    return link if link.is_a?(String)

    # Convert Hash to relative URL path using url_for
    url_for(link.merge(only_path: true))
  end
end
