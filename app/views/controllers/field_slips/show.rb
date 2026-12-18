# frozen_string_literal: true

# Action template for `FieldSlipsController#show` — the single
# field-slip page. `FieldSlipPanel` pads the details column (the
# observation box stays unpadded) and renders the
# `Views::Layouts::ObjectFooter` inside that column.
module Views::Controllers::FieldSlips
  class Show < Views::FullPageBase
    prop :field_slip, ::FieldSlip
    prop :notice, _Nilable(String), default: nil

    def view_template
      add_page_title("#{:field_slip.ti}: #{@field_slip.code}")
      add_edit_icons(@field_slip, current_user)
      container_class(:full)

      Alert(message: @notice, level: :success) if @notice

      render(FieldSlipPanel.new(field_slip: @field_slip,
                                content_padded: true, render_footer: true))
    end
  end
end
