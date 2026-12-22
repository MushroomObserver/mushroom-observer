# frozen_string_literal: true

# The review page's non-form states (see ExtractFieldSlipJob): a
# self-refreshing "reading..." panel while the job runs, the error
# with a retry button when the provider failed, and a not-scanned-yet
# panel with a scan button when no extract exists -- the landing spot
# for the no-slip-detected flash, and how a zbar-missed slip photo
# gets read at all. Once an extract completes, the reload (or the
# next visit) lands on the review form.
module Views::Controllers::Images::FieldSlipExtracts
  class Status < Views::FullPageBase
    prop :image, ::Image
    prop :extract, _Nilable(::FieldSlipExtract), default: nil
    prop :user, ::User
    prop :context, _Nilable(::FieldSlip::ReviewContext), default: nil

    def view_template
      add_page_title(:field_slip_extract_status_title.t)

      if @extract.nil?
        render_unscanned
      elsif @extract.failed?
        render_failed
      else
        render_pending
      end
      render_observation_link
    end

    private

    # No polling: nothing is running until the button is pressed.
    # Scans just THIS photo; picking among the observation's photos is
    # the observation-scoped scan page's job (linked below), since
    # which photo shows the slip is a decision about the observation.
    def render_unscanned
      Panel(id: "field_slip_extract_none") do |p|
        p.with_body do
          plain(:field_slip_extract_none_yet.l)
        end
      end
      Button(type: :post, name: :field_slip_extract_button.l,
             target: read_path)
      render_all_photos_link
    end

    def render_all_photos_link
      observation = @image.observations.first
      return unless observation

      p(class: "mt-3") do
        Link(type: :get, name: :field_slip_scan_all_photos.l,
             target: field_slip_scan_observation_path(observation.id))
      end
    end

    def render_pending
      div(data: { controller: "reload-poll" }) do
        Panel(id: "field_slip_extract_pending") do |p|
          p.with_body do
            # `.spinner-right` only animates; the visible glyph is the
            # icon (a bare span shows nothing since the SVG-sprite
            # conversion dropped the class's glyphicon).
            Icon(type: :spinner, class: "spinner-right mx-2")
            plain(:field_slip_extract_pending.l)
          end
        end
      end
    end

    def render_failed
      Alert(level: :danger) do
        plain(:field_slip_extract_failed.l(error: @extract.error.to_s))
      end
      Button(type: :post, name: :field_slip_extract_retry.l,
             target: read_path)
    end

    def render_observation_link
      observation = @image.observations.first
      return unless observation

      p(class: "mt-3") do
        render_back_link
        Link(type: :get, name: :field_slip_extract_observation_link.l,
             target: permanent_observation_path(observation.id))
      end
    end

    def render_back_link
      return unless @context&.from_list?

      Link(type: :get, name: :field_slip_review_back.l,
           target: project_slip_reviews_path(@context.project.id,
                                             page: @context.page))
      plain(" | ")
    end

    def read_path
      list_params = @context ? @context.list_params : {}
      image_field_slip_extract_path(@image.id, **list_params)
    end
  end
end
