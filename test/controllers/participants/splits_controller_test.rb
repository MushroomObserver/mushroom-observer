# frozen_string_literal: true

require("test_helper")

module Participants
  class SplitsControllerTest < FunctionalTestCase
    def setup
      super
      @andrew = participants(:karwowski_participant)
      @obs = observations(:minimal_unknown_obs)
      @obs.update!(collector: "A. Karwowski")
    end

    def test_new
      login
      get(:new, params: { participant_id: @andrew.id })

      assert_select("form[action='#{participant_split_path(@andrew.id)}']")
      assert_select("input[name='split[name]']")
      assert_select("input[name='split[spelling_ids][]']", count: 2)
      assert_select("textarea[name='split[observation_ids]']")
    end

    def test_split
      spelling = @andrew.spellings.find_by(spelling: "A. Karwowski")
      login
      post(:create, params: { participant_id: @andrew.id, split: {
             name: "Anna Karwowski", note: "Two people",
             spelling_ids: [spelling.id.to_s],
             observation_ids: "#{@obs.id}, 0"
           } })

      created = Participant.find_by(name: "Anna Karwowski")
      assert_not_nil(created, "Cannot find the split-off Participant")
      assert_redirected_to(participant_path(created.id))
      assert_equal([created], @obs.reload.participants.to_a)
      assert_equal(["A. Karwowski"], created.spellings.map(&:spelling))
    end

    def test_split_refused_without_choices
      login
      post(:create, params: { participant_id: @andrew.id,
                              split: { name: "Anna", note: "x" } })

      assert_unprocessable
      assert_flash_error
      assert_nil(Participant.find_by(name: "Anna"))
    end

    def test_split_needs_a_note
      login
      post(:create, params: { participant_id: @andrew.id,
                              split: { name: "Anna", note: "",
                                       observation_ids: @obs.id.to_s } })

      assert_unprocessable
    end
  end
end
