# frozen_string_literal: true

module Views::Controllers::Projects::AutoImports
  # Confirms turning automatic iNaturalist importing on. Opens on a
  # spinner and enqueues a fresh count, the way
  # Views::Controllers::Images::EXIF::Modal does: the number decides
  # whether there is a way through, so it is asked for here rather
  # than read from what the page last stored (#5853).
  class ConfirmOn < Views::Base
    include Phlex::Rails::Helpers::TurboStreamFrom

    # The suffix a modal trigger passes as `modal_id:`; the
    # element itself carries the modal_ prefix.
    MODAL_ID = "project_auto_import_on"

    prop :project_site, ::ProjectExternalSite

    def view_template
      InatCandidateCountJob.count_later(@project_site)

      Modal(
        id: "modal_#{MODAL_ID}", title: :project_auto_import_on_title.l,
        user: current_user
      ) do |m|
        m.with_body { render_body }
      end
    end

    private

    def render_body
      turbo_stream_from(InatCandidateCountJob.stream(@project_site.project))
      p { :project_auto_import_warning.t }
      render(Decision.new(project_site: @project_site))
    end
  end
end
