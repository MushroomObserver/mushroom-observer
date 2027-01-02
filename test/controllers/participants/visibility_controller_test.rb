# frozen_string_literal: true

require("test_helper")

module Participants
  class VisibilityControllerTest < FunctionalTestCase
    def test_edit_asks_for_a_note
      login
      get(:edit, params: { participant_id: andrew.id })

      assert_select("form[action='#{participant_visibility_path(andrew.id)}']")
      assert_select("textarea[name='visibility[note]']")
    end

    def test_hide_requires_a_note
      login
      patch(:update, params: { participant_id: andrew.id,
                               visibility: { note: " " } })

      assert_unprocessable
      assert_flash_error
      assert_not(andrew.reload.hidden)
    end

    def test_hide_then_unhide_with_notes
      login
      patch(:update, params: { participant_id: andrew.id,
                               visibility: { note: "Entered twice" } })
      assert_redirected_to(participant_path(andrew.id))
      assert(andrew.reload.hidden)

      patch(:update, params: { participant_id: andrew.id,
                               visibility: { note: "Not a duplicate" } })
      assert_not(andrew.reload.hidden)
      assert_equal(["Entered twice", "Not a duplicate"],
                   ParticipantVersion.where(participant: andrew).
                   order(:id).last(2).map(&:note))
    end

    def test_missing_participant
      login
      get(:edit, params: { participant_id: 0 })
      assert_redirected_to(participants_path)
    end

    private

    def andrew = participants(:karwowski_participant)
  end
end
