# frozen_string_literal: true

# Renders one field-slip's details: project line, observation details
# (date / collector / location / notes / id / id_by / other_codes),
# creator line, and a single observation box for the occurrence's
# primary observation -- the box's "See matching observations" link
# covers the rest of the occurrence's members. Two columns via
# :opposed_columns -- details on the left, the observation box on the
# right.
#
# Used by the field-slip `Show` action template and by the index
# page's `ObjectRow` (one entry per slip). The `:prepend` slot is the
# index-page's per-row heading (an `<h4>` with
# `#{:field_slip_code.l}: <CODE>`); `Show` passes nothing.
module Views::Controllers::FieldSlips
  class FieldSlipPanel < Views::Base
    prop :field_slip, ::FieldSlip
    prop :prepend, _Nilable(String), default: nil
    # `Show` renders this standalone and wants the details column
    # padded; `Index` renders it inside a ListGroup whose item
    # padding already does that. The observation column is unpadded
    # either way.
    prop :content_padded, _Boolean, default: false
    # `Show` wants the page's `Views::Layouts::ObjectFooter` inside
    # the details column; `Index` renders one panel per slip and has
    # no per-row footer.
    prop :render_footer, _Boolean, default: false

    def view_template
      div(id: "field_slip_#{@field_slip.id}") do
        Row do
          render_details_column
          render_observation_column
        end
      end
    end

    private

    # `left_column_class_for`/`right_column_class_for` live on
    # `Views::FullPageBase::LayoutClasses`, mixed into full-page
    # views only -- this is a sub-view (`Views::Base`), so it reads
    # the named pair straight from the shared constant instead.
    def opposed_column_classes
      Views::FullPageBase::LayoutClasses::COLUMN_PAIRS[:opposed_columns].call
    end

    def render_details_column
      Column(class: opposed_column_classes.first) do
        if @content_padded
          ContentPadded { render_details_with_footer }
        else
          render_details_with_footer
        end
      end
    end

    def render_details_with_footer
      render_details
      render_object_footer if @render_footer
    end

    def render_object_footer
      render(Views::Layouts::ObjectFooter.new(
               user: current_user, obj: @field_slip, no_wrap: true
             ))
    end

    def render_details
      trusted_html(@prepend) if @prepend
      ul(class: "list-unstyled") do
        li { render_project_line }
        render_observation_details if observation
        li { render_creator_line } if @field_slip.user
      end
    end

    def observation
      @field_slip.observation
    end

    def render_project_line
      strong { trusted_html(append_colon(:project.ti)) }
      if @field_slip.project
        Link(type: :object, object: @field_slip.project)
      else
        plain(:field_slip_no_project.t)
      end
    end

    def render_observation_details
      obs = observation
      render_observation_top_lines(obs)
      li do
        strong { trusted_html(append_colon(:notes.ti)) }
        render_notes_block
      end
      render_observation_id_lines(obs)
    end

    def render_observation_top_lines(obs)
      labeled(:date) { plain(obs.when.to_s) }
      render_collector_line(obs)
      labeled(:location) { render_location_link(obs) }
    end

    # Omit the line entirely when no collector is recorded (#4211).
    # collector_textile is the column's markup/link form (with the
    # expand-window legacy-notes fallback).
    def render_collector_line(obs)
      return unless obs.collector_textile

      labeled(:collector) { trusted_html(obs.collector_textile.tl) }
    end

    def render_observation_id_lines(obs)
      labeled(:id) { trusted_html(obs.field_slip_name.tl) }
      labeled(:id_by.t) { trusted_html(obs.field_slip_id_by.tl) }
      render_other_codes_line(obs)
    end

    def render_other_codes_line(obs)
      return if obs.other_codes.to_s.empty?

      labeled(:field_slip_other_codes.t) { trusted_html(obs.other_codes.tl) }
    end

    # Emits `<li><strong>Label: </strong>` + the block's content.
    # A Symbol is title-cased (most of these tags are lowercase prose:
    # `date`, `location`, `collector`). Already-cased tags -- `ID By`,
    # `Other Codes` -- must come in pre-resolved as Strings, because
    # `.ti` would flatten them to "ID by" / "Other codes".
    def labeled(key)
      li do
        strong { trusted_html(append_colon(key.is_a?(Symbol) ? key.ti : key)) }
        yield
      end
    end

    def render_location_link(obs)
      Link(type: :location, where: obs.where,
           location: obs.location, click: true)
    end

    def render_notes_block
      ul(class: "list-unstyled ml-3 mb-2") do
        @field_slip.notes_fields.each do |field|
          next if field.value.blank?

          li do
            strong { trusted_html(append_colon(field.label)) }
            trusted_html(field.value.tl)
          end
        end
      end
    end

    def render_creator_line
      usr = @field_slip.user
      strong { trusted_html(append_colon(:field_slip_creator.t)) }
      Link(type: :user, user: usr, name: usr.legal_name)
    end

    def render_observation_column
      Column(class: opposed_column_classes.last) do
        render_observation_box
      end
    end

    # Reads `@field_slip.occurrence.primary_observation` without
    # running a query -- the controller eager-loads
    # `occurrence: [:primary_observation, ...]` at lookup time, so
    # this hits the cached association. New callers of
    # `FieldSlipPanel` must preserve that contract.
    def render_observation_box
      primary = @field_slip.occurrence&.primary_observation
      return plain(:field_slip_no_observation.t) unless primary

      Row(element: :ul, class: "list-unstyled") do
        render(Components::Grid::Box.new(
                 user: current_user, object: primary,
                 columns: Components::Column.classes_for(xs: 12)
               ))
      end
    end
  end
end
