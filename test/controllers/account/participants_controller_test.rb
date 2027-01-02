# frozen_string_literal: true

require("test_helper")

module Account
  class ParticipantsControllerTest < FunctionalTestCase
    def test_show_redirects_to_the_linked_participant
      login("rolf")
      get(:show)

      assert_redirected_to(
        edit_participant_path(participants(:rolf_participant).id)
      )
    end

    # No Participant yet: the form is prefilled and saving creates one.
    def test_show_offers_a_linked_new_participant
      user = users(:dick)
      assert_nil(Participant.find_by(user_id: user.id), "premise")

      login(user.login)
      get(:show)

      assert_response(:success)
      assert_select("form[action='#{participants_path}']")
      assert_select("input[name='participant[name]'][value=?]",
                    user.name.presence || user.login)
      assert_select("input[name='participant[user_login]'][value=?]",
                    user.login)
      assert_nil(Participant.find_by(user_id: user.id), "GET saved nothing")
    end

    def test_show_requires_login
      get(:show)

      assert_redirected_to(new_account_login_path)
    end
  end
end
