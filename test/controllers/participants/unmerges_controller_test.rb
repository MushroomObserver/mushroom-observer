# frozen_string_literal: true

require("test_helper")

module Participants
  class UnmergesControllerTest < FunctionalTestCase
    def setup
      super
      @andrew = participants(:karwowski_participant)
      @dup = Participant.create!(name: "Andy K")
      @obs = observations(:minimal_unknown_obs)
      @obs.update!(collector: "Andy K")
      Participant::Merge.new(merged: @dup, survivor: @andrew,
                             note: "Same").merge!
    end

    def test_new
      login
      get(:new, params: { participant_id: @dup.id })

      assert_select("form[action='#{participant_unmerge_path(@dup.id)}']")
      assert_select("textarea[name='unmerge[note]']")
    end

    def test_unmerge
      login
      post(:create, params: { participant_id: @dup.id,
                              unmerge: { note: "Two people" } })

      assert_redirected_to(participant_path(@dup.id))
      assert_flash_success
      assert_nil(@dup.reload.merged_into)
      assert_equal([@dup], @obs.reload.participants.to_a)
    end

    def test_unmerge_warns_of_conflicts
      @obs.reload.update!(collector: "Someone Else Entirely")
      login
      post(:create, params: { participant_id: @dup.id,
                              unmerge: { note: "Two people" } })

      assert_redirected_to(participant_path(@dup.id))
      assert_flash_warning
    end

    def test_unmerge_needs_a_note
      login
      post(:create, params: { participant_id: @dup.id,
                              unmerge: { note: " " } })

      assert_unprocessable
      assert_equal(@andrew, @dup.reload.merged_into)
    end

    def test_unmerge_refused_when_not_merged
      login
      post(:create, params: { participant_id: @andrew.id,
                              unmerge: { note: "x" } })

      assert_unprocessable
      assert_flash_error
    end
  end
end
