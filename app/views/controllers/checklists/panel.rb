# frozen_string_literal: true

module Views::Controllers::Checklists
  # Renders a single checklist panel: a <ul> of name links wrapped in
  # the shared Panel component. Used by the Contents component for
  # each section (unobserved / species-level / higher-level / default).
  #
  # Every taxon row, its display content, link path, and the optional
  # "remove target name" button live here as private methods.
  class Panel < ::Components::Base
    prop :data, ::Checklist
    prop :context, ::Views::Controllers::Checklists::Context
    prop :taxa, _Array(Array)
    prop :panel_id, String, default: "checklist_panel"
    prop :link_to_name_page, _Boolean, default: false

    # taxa: defaults to the full checklist when the caller doesn't
    # pass a filtered subset (see Checklists::Contents#render_panel_
    # section, which passes species_level_observed_taxa etc).
    def initialize(data:, taxa: nil, **)
      super(data: data, taxa: taxa || data.taxa, **)
    end

    def view_template
      div(id: @panel_id) do
        # Must stay `render(::Components::Panel.new(...))`, not bare
        # `Panel(...)` Kit syntax -- this view class is itself named
        # `Panel`, so Kit's constant lookup would recurse into itself
        # instead of resolving `Components::Panel` (see commit
        # 33fdc952e5 for the same bug with a view class named `Table`).
        render(::Components::Panel.new(class: "checklist")) do |panel|
          panel.with_body do
            ul(class: "list-unstyled") do
              @taxa.each { |taxon| render_taxon(taxon) }
            end
          end
        end
      end
    end

    private

    def render_taxon(taxon)
      name, name_id, deprecated, synonym_id, _rank, display_name = taxon
      li_class = target_name?(name_id) ? "checklist-target-name" : nil
      li(class: li_class) do
        if @context.logged_out
          render_taxon_name(display_name)
        else
          Link(type: :get, name: name, target: taxon_link_path(name_id)) do
            render_taxon_name(display_name)
          end
        end
        # One InlineIconBlock for the count badge, markers, and the
        # remove button -- same gap-based spacing and
        # vertical-align: middle baseline alignment for all of them,
        # instead of separately-spaced groups.
        InlineIconBlock(items: taxon_marker_items(name, deprecated,
                                                  synonym_id) +
                               taxon_remove_button_items(name_id))
      end
    end

    # display_name carries italic/bold textile markup (bold for
    # accepted, plain italic for deprecated) -- no outer <i> wrapper
    # needed the way plain text_name needed.
    def render_taxon_name(display_name)
      trusted_html(display_name.t)
    end

    def taxon_marker_items(name, deprecated, synonym_id)
      items = [Components::Badge.new(variant: :count,
                                     count: @data.counts[name],
                                     class: "badge-outline ml-2")]
      if deprecated
        # :approve, not :deprecate -- Tab::Name::Approve's icon is the
        # "currently deprecated" state indicator (see its comment);
        # Tab::Name::Deprecate's icon means the opposite (currently
        # approved).
        items << Components::Icon.new(type: :approve,
                                      title: :checklist_any_deprecated.t)
      end
      return items unless @data.duplicate_synonyms&.include?(synonym_id)

      items << Components::Icon.new(type: :observations,
                                    title: :checklist_duplicate_synonyms.t)
    end

    def taxon_link_path(name_id)
      return name_path(name_id) if @link_to_name_page

      user, project, location, list = @context.link_params
      prefix = link_prefix_for(user:, project:, list:)
      prefix += " location:#{location.id}" if prefix && location
      return name_path(name_id) unless prefix

      observations_path(pattern: "#{prefix} name:#{name_id} " \
                                 "include_synonyms:false " \
                                 "include_subtaxa:false")
    end

    # The list wins over the project -- a species-list checklist may
    # carry a project as banner context, but its taxa are list-scoped.
    def link_prefix_for(user:, project:, list:)
      return "user:#{user.id}" if user
      return "list:#{list.id}" if list

      "project:#{project.id}" if project
    end

    def target_name?(name_id)
      @data.respond_to?(:target_name_ids) &&
        @data.target_name_ids.include?(name_id)
    end

    def taxon_remove_button_items(name_id)
      return [] unless @context.admin?
      return [] unless target_name?(name_id)

      [taxon_remove_button(name_id)]
    end

    def taxon_remove_button(name_id)
      Components::Button.new(
        type: :delete,
        name: :remove.ti,
        target: project_target_name_path(
          project_id: @context.project.id, id: name_id
        ),
        confirm: :project_target_name_confirm_remove.t(
          name: Name.safe_find(name_id)&.text_name
        ),
        icon: :remove,
        variant: :strip,
        class: Components::InlineIconBlock.item_class
      )
    end
  end
end
