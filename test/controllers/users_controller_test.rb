# frozen_string_literal: true

require("test_helper")

# ------------------------------------------------------------
#  Users
#  users_controller
# ------------------------------------------------------------
class UsersControllerTest < FunctionalTestCase
  include QueryParamRoundTripTestHelpers

  # See QueryParamRoundTripTestHelpers.
  def test_create_query_from_url_params_recognizes_every_top_level_param
    login

    assert_all_top_level_params_survive(
      Query::Users, :User,
      overrides: {
        id_in_set: rolf.id,
        member_of_project: projects(:bolete_project).id
      }
    )
  end

  def modified_generic_params(params, user)
    params[:username] = user.login
    params
  end

  def test_page_loads
    login
    get(:show, params: { id: rolf.id })
    assert_select("body.users__show")
  end

  #   -------------
  #    user_search
  #   -------------

  # Prove that user-type pattern searches go to correct page
  # When pattern is a user's id, go directly to that user's page
  def test_user_search_id
    login
    user = users(:rolf)
    get(:index, params: { pattern: user.id })
    assert_redirected_to(user_path(user.id))
  end

  # When a non-id pattern matches only one user, show that user.
  def test_user_search_name
    login
    user = users(:uniquely_named_user)
    get(:index, params: { pattern: user.name })
    # Must test against regex because passed query param borks path match
    assert_redirected_to(/#{user_path(user.id)}/)
  end

  # When pattern matches multiple users, list them.
  def test_user_search_multiple_hits
    login

    pattern = "Roy"
    get(:index, params: { pattern: pattern })
    # matcher includes optional quotation mark (?.)
    assert_page_title(:users.ti)
    assert_displayed_filters("#{:query_pattern.l}: #{pattern}")
    # index_display_opts's grid: option drives num_per_page via @layout.
    assert_not_nil(@controller.instance_variable_get(:@layout))

    prove_sorting_links_include_contribution
  end

  # When pattern has no matches, go to list page with flash message,
  #  title displayed is default no_hits_title
  def test_user_search_unmatched
    login

    unmatched_pattern = "NonexistentUserContent"
    get_without_clearing_flash(:index,
                               params: { pattern: unmatched_pattern })
    assert_select("body.users__index")

    assert_page_title(:users.ti)
    assert_empty(css_select(".sorts"), "There should be no sort links")

    assert_flash(:runtime_no_matches, type: :user)
  end

  #   ---------------
  #    admin indexes
  #   ---------------

  # Prove that user_index (without search or id param) is restricted to admins
  def test_index
    login("rolf")

    get(:index)
    assert_redirected_to(:root)

    make_admin

    get(:index)
    assert_response(:success)
  end

  def test_index_sorted_by_non_default_admin_only
    login
    make_admin

    sort_orders = %w[last_login contribution]
    sort_orders.each do |order|
      get(:index, params: { by: order })
      assert_page_title(:users.ti)
      assert_sorted_by(order)
    end
  end

  #   ---------------
  #    show
  #   ---------------

  # Exercises the bonuses-each + languages-summary branches of
  # `UsersController::UserStatsBuilder`. The default user_stats
  # fixtures have neither field populated, so the show-page render
  # never hits `user_stats.bonuses&.each` or
  # `user_stats[:languages].map`. Populate both here.
  def test_show_user_stats_with_bonuses_and_languages
    user = users(:rolf)
    user_stats(:rolf).update!(
      bonuses: [[7, "lucky_bonus"]],
      languages: { "en" => 100 }
    )

    login
    get(:show, params: { id: user.id })

    assert_select("body.users__show")
  end

  def test_show_user_shows_at_most_six_favorite_photos
    user = users(:rolf)
    7.times do
      image = Image.create!(user: user, when: Time.zone.today)
      ImageVote.create!(image: image, user: user, value: 3)
      obs = Observation.create!(user: user, thumb_image: image)
      obs.images << image
    end

    login
    get(:show, params: { id: user.id })

    assert_equal(6, @controller.instance_variable_get(:@best_images).size)
  end

  def test_show_user_no_query
    user = users(:rolf)

    login
    get(:show, params: { id: user.id })

    assert_select("body.users__show")
    assert_select(
      "a[href = '#{location_descriptions_index_path}?by_author=#{user.id}']"
    )
    assert_select(
      "a[href = '#{name_descriptions_index_path}?by_author=#{user.id}']"
    )
    assert_select(
      "a:match('href', ?)",
      /\?.*=(\d+).*&id=\1/, # some param=n followed by id with same value
      false,
      "Links should not use the same value for id and another param"
    )
    assert_select(
      "a:match('href', ?)",
      /\?.*id=(\d+).*&\S+=\1/, # id=n followed by another param with same value
      false,
      "Links should not use the same value for id and another param"
    )
    assert_select(
      "a:match('href', ?)", /\?.*flow=prev/, false,
      "There should not be a Prev/Index/Next UI without a User query"
    )
    assert_select(
      "a:match('href', ?)", /\?.*flow=next/, false,
      "There should not be a Prev/Index/Next UI without a User query"
    )
    assert_select(
      "#content a:match('href', ?)", /users/, false,
      "There should not be a Prev/Index/Next UI without a User query"
    )
  end

  def test_show_nonexistent_user
    login
    get(:show, params: { id: "123456789" })
    assert_redirected_to({ action: :index })
  end

  # An unverified user has verified: nil; the profile heading must not
  # crash on nil.strftime when rendering the "Joined" date (#4551).
  def test_show_unverified_user
    user = users(:unverified)
    assert_nil(user.verified)

    login
    get(:show, params: { id: user.id })

    assert_response(:success)
    assert_select("body.users__show")
  end

  #   ---------------------
  #    show_selected users
  #   ---------------------

  # The unfiltered user :index is admin-only, but selected/searched users
  # can be shown via the same action.
  # Prove that sorting links include "Contribution" (when not in admin mode)
  def prove_sorting_links_include_contribution
    sorting_links = css_select(".sorts")
    assert_match(/Contribution/, sorting_links.text)
  end
  private :prove_sorting_links_include_contribution

  def test_show_next
    query = Query.lookup_and_save(:User)
    assert_operator(query.num_results, :>, 1)
    number8 = query.results[7]
    number9 = query.results[8]
    q = @controller.q_param(query)

    login
    get(:show, params: { id: number8.id, q: q, flow: "next" })
    assert_redirected_to(user_path(number9.id, q: q))
  end

  def test_show_prev
    query = Query.lookup_and_save(:User)
    assert_operator(query.num_results, :>, 1)
    number8 = query.results[7]
    number7 = query.results[6]
    q = @controller.q_param(query)

    login
    get(:show, params: { id: number8.id, q: q, flow: "prev" })
    assert_redirected_to(user_path(number7.id, q: q))
  end

  #   ---------------

  def test_admin_show_user
    user = users(:mary)

    login("rolf")
    make_admin
    get(:show, params: { id: user.id })

    # Prove that the page has a Delete User button
    assert_select("form.button_to[action =?]", admin_user_path(id: user.id)) do
      assert_select("input[value=?]", "delete")
    end
  end
end
