# frozen_string_literal: true

require("test_helper")

module Participants
  class MergesControllerTest < FunctionalTestCase
    def setup
      super
      @andrew = participants(:karwowski_participant)
      @dup = Participant.create!(name: "Andy K")
      @obs = observations(:minimal_unknown_obs)
      @obs.update!(collector: "Andy K")
    end

    def test_new
      login
      get(:new, params: { participant_id: @dup.id })

      assert_select("form[action='#{participant_merge_path(@dup.id)}']")
      assert_select("input[name='merge[into]']")
      assert_select("textarea[name='merge[note]']")
    end

    def test_new_prefills_the_target
      login
      get(:new, params: { participant_id: @dup.id, into: @andrew.id })

      assert_select("input[name='merge[into]'][value='#{@andrew.id}']")
    end

    def test_merge_by_spelling
      login
      post(:create, params: { participant_id: @dup.id,
                              merge: { into: "A. Karwowski",
                                       note: "Same person" } })

      assert_redirected_to(participant_path(@andrew.id))
      assert_equal(@andrew, @dup.reload.merged_into)
      assert_equal([@andrew], @obs.reload.participants.to_a)
    end

    def test_merge_by_id
      login
      post(:create, params: { participant_id: @dup.id,
                              merge: { into: @andrew.id.to_s,
                                       note: "Same person" } })

      assert_redirected_to(participant_path(@andrew.id))
    end

    def test_merge_needs_a_note_and_a_match
      login
      post(:create, params: { participant_id: @dup.id,
                              merge: { into: @andrew.id.to_s, note: "" } })
      assert_unprocessable
      assert_select("form[data-turbo='true']")

      post(:create, params: { participant_id: @dup.id,
                              merge: { into: "Nobody At All", note: "x" } })
      assert_unprocessable
      assert_nil(@dup.reload.merged_into)
    end

    def test_merge_refused
      login
      post(:create, params: { participant_id: @dup.id,
                              merge: { into: @dup.id.to_s, note: "x" } })

      assert_unprocessable
      assert_flash_error
    end
  end
end
