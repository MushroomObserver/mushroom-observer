# frozen_string_literal: true

module Views::Controllers::Projects::AutoImports
  # What a fresh count leaves the project able to do, inside the modal
  # that turns automatic importing on. Replaced by
  # InatCandidateCountJob when iNaturalist answers, so the modal opens
  # on a spinner and fills in (#5853).
  #
  # The confirm button is in here rather than the modal's footer: a
  # count past the cap has to leave no way through, and the server is
  # what knows.
  class Decision < Views::Base
    REGION_ID = "auto_import_decision"

    prop :project_site, ::ProjectExternalSite
    prop :candidates, _Nilable(::Inat::CandidateCount::Candidates),
         default: nil

    def view_template
      div(id: REGION_ID) do
        next render_waiting unless answered?

        render_arrival
        render_verdict
      end
    end

    private

    def answered?
      @candidates&.total
    end

    def render_waiting
      p do
        Icon(type: :spinner, class: "spinner-right mr-2")
        plain(:project_auto_import_counting.l)
      end
    end

    # What the first run brings, which is not the whole number when
    # the number is past what one run takes.
    def render_arrival
      p { :project_auto_import_arriving.t(count: first_run) }
      return unless later_runs.positive?

      p { :project_auto_import_later_runs.t(count: later_runs) }
    end

    def render_verdict
      return render_refusal unless fits?

      p { :project_auto_import_explanation.t }
      Button(type: :post, name: :project_auto_import_on_confirm.l,
             target: project_auto_import_path(project_id: project_id),
             variant: :primary)
    end

    def render_refusal
      p(class: "text-danger") do
        :project_auto_import_over_cap.t(total: projected, cap: cap)
      end
    end

    def total
      @candidates.total.to_i
    end

    def first_run
      [total, ::InatImport::MAX_IMPORTABLE].min
    end

    def later_runs
      [total - ::InatImport::MAX_IMPORTABLE, 0].max
    end

    # The job stores the number before it broadcasts, so the row
    # answers for the count this modal is showing.
    def projected
      @project_site.projected_total.to_i
    end

    def fits?
      projected <= cap
    end

    def cap
      ::Inat::Constants::IMPORT_CAP
    end

    def project_id
      @project_site.project_id
    end
  end
end
