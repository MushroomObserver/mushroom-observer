# frozen_string_literal: true

# Draw an interactive image with all the fixin's.
#
# This Phlex component renders an interactive image with lazy loading,
# lightbox support, voting, and other features. It inherits shared
# functionality from Image::Base.
#
# @example
#   InteractiveImage(
#     user: @user,
#     image: @image,
#     size: :thumbnail,
#     votes: true
#   )
class Components::InteractiveImage < Components::Image::Base
  # Override :image prop to only accept Image instances (not Integer IDs).
  # InteractiveImage is for displaying existing, persisted images.
  # Form components like `Form::UploadGallery::Item` inherit from
  # `BaseImage` instead, which accepts Integer IDs for newly uploaded
  # images with provisional IDs.
  prop :image, _Nilable(::Image)

  # Image#broadcast_processed_update re-renders with this true, to
  # refresh only the image itself (src/data-src, once resized copies
  # exist) -- never the link/votes/overlays, which are page-specific
  # (image_link, votes, extra_classes, identify all vary by call site;
  # the model has no way to know which page's props to replay). See
  # the comment on Image::INTERACTIVE_BROADCAST_SIZES.
  prop :media_only, _Boolean, default: false
  # The layout's lazyload instance only scans on a full page load --
  # any other Turbo Stream fragment that inserts an `img.lazy` (not
  # just the media_only broadcast case above) needs this too, to
  # re-run window.lazyLoadInstance.update() on connect. See the
  # comment in render_image_container.
  prop :lazyload, _Boolean, default: false
  # Catch-all for class:, data:, and any other HTML attrs on the
  # outer `.image-sizer` wrapper div.
  prop :attributes, _Hash(Symbol, _Any?), :**

  def view_template
    return if @upload && @image.blank?

    # Get image instance and ID
    @img_instance, @img_id = extract_image_and_id

    # Build render data
    @data = build_render_data(@img_instance, @img_id)

    if @media_only
      render_image_container
    else
      render_interactive_image
    end
  end

  private

  def render_interactive_image
    div(**mix({
                id: @data[:html_id],
                class: "image-sizer position-relative mx-auto",
                style: build_width_style(@data[:width])
              }, @attributes)) do
      render_image_container
      render_stretched_link if @data[:image_link]
      render_image_overlays
    end

    render_original_filename
  end

  def build_width_style(width)
    width.present? ? "width: #{width}px;" : ""
  end

  def render_image_container
    div(
      id: "#{@data[:html_id]}_media",
      class: "image-lazy-sizer overflow-hidden",
      style: "padding-bottom: #{@data[:proportion]}%;",
      # The lazyload Stimulus controller (re-)runs
      # window.lazyLoadInstance.update() on connect. The layout-level
      # instance only fires on full page loads, so the img.lazy inside
      # any Turbo Stream fragment (Image#broadcast_processed_update,
      # a reuse-picker modal body, etc.) would otherwise stay stuck on
      # placeholder.svg. Not needed on an initial page render -- the
      # layout already covers that.
      data: (@media_only || @lazyload ? { controller: "lazyload" } : {})
    ) do
      render_lazy_image
      render_noscript_image
    end
  end

  def render_lazy_image
    img(
      src: asset_path("placeholder.svg"),
      alt: @notes,
      class: "#{@data[:img_class]} lazy image_#{@img_id}",
      data: @data[:img_data]
    )
  end

  def render_noscript_image
    noscript do
      img(
        src: @data[:img_src],
        alt: @notes,
        class: "#{@data[:img_class]} img-noscript image_#{@img_id}"
      )
    end
  end

  def render_image_overlays
    render_lightbox_link if @data[:lightbox_data]
    render_image_vote_section
  end
end
