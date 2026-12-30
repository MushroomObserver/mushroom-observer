# frozen_string_literal: true

require("test_helper")

module Tab::Participant
  class TabsTest < UnitTestCase
    def routes
      Rails.application.routes.url_helpers
    end

    def setup
      @participant = participants(:karwowski_participant)
    end

    def test_index_tabs
      assert_equal(routes.participants_path, Index.new.path)
      assert_equal(routes.participants_path(hidden: true),
                   HiddenIndex.new.path)
      assert_equal(routes.new_participant_path, New.new.path)
    end

    def test_visibility_title_follows_hidden
      tab = Visibility.new(participant: @participant)
      assert_equal(:hide_participant.t, tab.title)
      assert_equal(routes.edit_participant_visibility_path(@participant.id),
                   tab.path)

      hidden = participants(:hidden_participant)
      assert_equal(:unhide_participant.t,
                   Visibility.new(participant: hidden).title)
    end

    def test_index_nav_offers_the_other_view
      assert_equal([HiddenIndex, New],
                   IndexNav.new(hidden: false).to_a.map(&:class))
      assert_equal([Index, New],
                   IndexNav.new(hidden: true).to_a.map(&:class))
    end

    def test_show_nav
      assert_equal([Index],
                   nav(user: nil, admin: false).to_a.map(&:class))
      assert_equal([Index, Edit, Visibility],
                   nav(user: users(:mary), admin: false).to_a.map(&:class))
      assert_equal([Index, Edit, Visibility, Destroy],
                   nav(user: users(:rolf), admin: true).to_a.map(&:class))
    end

    private

    def nav(user:, admin:)
      ShowNav.new(participant: @participant, user:, admin:)
    end
  end
end
