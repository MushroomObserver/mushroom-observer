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
      assert_equal([Index, Edit, Visibility, Merge, Split],
                   nav(user: users(:mary), admin: false).to_a.map(&:class))
      assert_equal([Index, Edit, Visibility, Merge, Split, Destroy],
                   nav(user: users(:rolf), admin: true).to_a.map(&:class))
    end

    def test_show_nav_for_a_merged_participant
      merged = Participant.create!(name: "Andy K", merged_into: @participant)
      tabs = ShowNav.new(participant: merged, user: users(:mary),
                         admin: false).to_a

      assert_equal([Index, Unmerge], tabs.map(&:class))
      assert_equal(routes.new_participant_unmerge_path(merged.id),
                   tabs.last.path)
    end

    def test_event_tabs
      assert_equal(routes.new_participant_merge_path(@participant.id),
                   Merge.new(participant: @participant).path)
      assert_equal(routes.new_participant_split_path(@participant.id),
                   Split.new(participant: @participant).path)
      assert_equal(routes.participant_path(@participant.id),
                   Show.new(participant: @participant).path)
    end

    private

    def nav(user:, admin:)
      ShowNav.new(participant: @participant, user:, admin:)
    end
  end
end
