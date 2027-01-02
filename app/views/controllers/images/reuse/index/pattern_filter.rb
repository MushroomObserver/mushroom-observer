# frozen_string_literal: true

# Filters the reuse grid by pattern; attaching still happens there.
module Views::Controllers::Images::Reuse
  class Index::PatternFilter < Components::ApplicationForm
    prop :target, _Union(::Observation, ::User, ::GlossaryTerm, ::Project)
    # True inside the Reuse pane (see content-pane_controller.js) --
    # refreshes the pane via turbo instead of navigating the page.
    prop :pane_mode, _Boolean, default: false

    def initialize(pattern: nil, **)
      super(FormObject::ImageSearch.new(pattern: pattern), **)
    end

    def form_action
      Index::IDForm.reuse_path_for(@target)
    end

    def form_method
      "get"
    end

    def authenticity_token_field; end
    def _method_field; end

    def around_template
      if @pane_mode
        @attributes[:data] ||= {}
        @attributes[:data][:action] = "submit->content-pane#refresh:prevent"
      end
      super
    end

    def view_template
      Container(class: "border-bottom mb-2") do
        Row do
          Column(md: 6) do
            ContentPadded { plain(:image_reuse_pattern_help.l) }
          end
          Column(md: 6) do
            ContentPadded { render_pattern_field_row }
          end
        end
      end
    end

    private

    def render_pattern_field_row
      div(class: "form-group form-inline m-0") do
        text_field("pattern", label: :image_reuse_pattern,
                              value: model.pattern,
                              inline: true, size: 8,
                              wrap_class: "mb-0",
                              data: { autofocus: "true" })
        submit(:image_reuse_search.l, as: :button,
                                      name: "commit", class: "ml-3")
      end
    end
  end
end
