# frozen_string_literal: true

# Review page for a machine-read field slip. Shows the slip photo beside
# the values read off it, flags the two things worth a second look
# before anything is saved, and hands the rest to the form.
module Views::Controllers::Images::FieldSlipExtracts
  class Edit < Views::FullPageBase
    prop :extract, ::FieldSlipExtract
    prop :observation, ::Observation
    prop :user, ::User
    # Set only on the confirmation round-trip, when the reviewed ID
    # needs a Name created or disambiguated before it can be proposed.
    prop :name_feedback, _Nilable(Hash), default: nil
    prop :given_name, _Nilable(String), default: nil
    prop :context, _Nilable(::FieldSlip::ReviewContext), default: nil

    def view_template
      add_page_title(:field_slip_extract_title.t(id: @observation.id))
      container_class(:full)

      render_claim
      render_flags
      render_observation_links
      render_main_row
      render_provenance
    end

    private

    # Whether the slip landed in the right Occurrence is checked on the
    # Observations, so they are one click away.
    def render_observation_links
      p(class: "mb-3") do
        render_back_link
        Link(type: :get, name: :field_slip_extract_observation_link.l,
             target: permanent_observation_path(@observation.id),
             new_tab: true)
        render_sibling_links
        render_aliases_link
      end
    end

    # Every reviewer gets it: the aliases also work on the form for
    # someone who can't edit them.
    def render_aliases_link
      project = @context&.project || @observation.field_slip&.project
      return unless project

      plain(" | ")
      Link(type: :get, name: :project_aliases.ti,
           target: project_aliases_path(project_id: project.id),
           new_tab: true)
    end

    def render_back_link
      return unless @context&.from_list?

      Link(type: :get, name: :field_slip_review_back.l,
           target: project_field_slip_review_items_path(
             @context.project.id, page: @context.page
           ))
      plain(" | ")
    end

    # Someone else's claim is a warning, not a lock: it lapses by itself,
    # and the save still goes through. The viewer's own claim can be let go.
    def render_claim
      claim = @context&.claim
      return unless claim

      if @context.claimed_by_other?
        Alert(level: :warning) { plain(claim_text(claim)) }
      else
        render_own_claim(claim)
      end
    end

    def render_own_claim(claim)
      project = @context.release_project
      div(class: "mb-3") do
        plain(claim_text(claim))
        render_release(project) if project
      end
    end

    def render_release(project)
      whitespace
      Button(type: :delete, name: :field_slip_review_release.l, size: :sm,
             icon: nil, confirm: false, danger: false,
             target: project_field_slip_claim_path(
               project.id, @context.claim.id, page: @context.page
             ))
    end

    def claim_text(claim)
      :field_slip_review_claimed_by.l(
        user: claim.user.login, time: claim.expires_at.strftime("%H:%M")
      )
    end

    def render_sibling_links
      siblings = sibling_ids
      return if siblings.empty?

      whitespace
      plain("| #{:field_slip_extract_same_occurrence.l}")
      whitespace
      siblings.each_with_index do |id, index|
        plain(", ") if index.positive?
        Link(type: :get, name: id.to_s, target: permanent_observation_path(id),
             new_tab: true)
      end
    end

    def sibling_ids
      @observation.occurrence&.observation_ids.to_a.sort - [@observation.id]
    end

    # The strongest signal that this image is not this observation's
    # slip: the printed code the model read is not the code attached.
    def render_flags
      render_template_mismatch
      render_code_mismatch
      render_unknown_alias
    end

    # A slip was seen, but printed on a layout this project's slips
    # don't use, so nothing was read off it. If the project should
    # accept the layout, its entry in FieldSlip::Template needs
    # updating -- then re-extract.
    def render_template_mismatch
      return unless @extract.template_mismatch?

      Alert(level: :danger) do
        plain(:field_slip_extract_template_mismatch.l)
      end
    end

    def render_code_mismatch
      read, attached = @extract.code_mismatch
      return unless read

      Alert(level: :danger) do
        plain(:field_slip_extract_code_mismatch.l(read: read,
                                                  attached: attached))
      end
    end

    # An abbreviation nobody has defined -- "EB2" where the project only
    # knows "2". Worth fixing at the source: the prompt is built from
    # the same alias table, so defining it improves every later slip.
    def render_unknown_alias
      written = @extract.unknown_location_alias
      return unless written

      suggestion = @extract.location_suggestion
      Alert(level: :warning) do
        if suggestion
          plain(:field_slip_extract_location_guess.l(
                  written: written, suggestion: suggestion.name
                ))
        else
          plain(:field_slip_extract_unknown_alias.l(name: written))
          whitespace
          render_alias_link
        end
      end
    end

    # The attached slip's project, so the link defines the alias where
    # the slip actually lives -- `projects.first` sent it to whichever
    # other project the observation happened to be in.
    def render_alias_link
      project = @observation.field_slip&.project ||
                @observation.projects.first
      return unless project

      Link(type: :get, name: :field_slip_extract_add_alias.l,
           target: new_project_alias_path(project_id: project.id),
           new_tab: true)
    end

    # The form comes first, so it leads on a narrow screen: the photo
    # is only needed now and then to settle a value.
    def render_main_row
      Row do
        div(class: Components::Column.classes_for(xs: 12, md: 7, lg: 8)) do
          render_form
        end
        div(class: Components::Column.classes_for(xs: 12, md: 5, lg: 4)) do
          render_slip_photo
          render(Edit::NamePanels.new(groups: @extract.observation_groups,
                                      user: @user))
        end
      end
    end

    def render_slip_photo
      InteractiveImage(image: @extract.image, user: @user, votes: false,
                       link_new_tab: true, class: "mb-3")
    end

    def render_form
      render(Form.new(image: @extract.image, extract: @extract,
                      approved_name: (@given_name if @name_feedback.present?),
                      name_feedback: @name_feedback,
                      context: @context,
                      review: FormObject::FieldSlipReview.build(
                        extract: @extract, observation: @observation,
                        user: @user
                      ),
                      class: "mb-3"))
    end

    # Which setup produced these values -- the part that stays useful
    # once extraction has moved on.
    def render_provenance
      small do
        plain(:field_slip_extract_provenance.l(
                provider: @extract.provider, model: @extract.model,
                template: @extract.template.key,
                version: @extract.prompt_version.to_s,
                time: @extract.updated_at.web_time
              ))
      end
    end
  end
end
