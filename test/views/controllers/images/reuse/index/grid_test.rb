# frozen_string_literal: true

require("test_helper")

module Views::Controllers::Images::Reuse
  class Index::GridTest < ComponentTestCase
    def setup
      super
      @user = users(:rolf)
      @obs = observations(:minimal_unknown_obs)
      @image = images(:in_situ_image)
    end

    def test_renders_one_item_per_image
      other_image = images(:turned_over_image)
      html = render_grid(objects: [@image, other_image])

      assert_html(html, "#box_#{@image.id}")
      assert_html(html, "#box_#{other_image.id}")
    end

    # Observation/GlossaryTerm are multi-select -- inside the pane
    # (where there's a carousel to stage into) a checkbox per card
    # toggles immediately, no id-entry form.
    def test_multi_select_target_in_pane_has_no_form_but_has_toggle_checkboxes
      html = render_grid(target: @obs, objects: [@image],
                         render_pagination: true)

      assert_no_html(html, "input[name='image_reuse[img_id]']")
      assert_html(
        html,
        "input[type='checkbox'][name='image_ids[]'][value='#{@image.id}']" \
        "[data-action='change->form-images--reuse-selections#toggle']"
      )
    end

    # A direct full-page visit has no carousel to stage into, so a
    # multi-select target falls back to the same per-image "Use" POST
    # a single-select target gets there.
    def test_multi_select_target_on_full_page_has_use_buttons_no_checkboxes
      html = render_grid(target: @obs, objects: [@image])

      assert_no_html(html, "input[type='checkbox']")
      assert_html(html, "button[type='submit']", text: :use.ti)
    end

    # User/Project are single-select -- a search field plus a plain
    # "Use" button per card, no checkboxes.
    def test_single_select_target_has_form_and_use_buttons_no_checkboxes
      project = projects(:eol_project)
      html = render_grid(target: project, objects: [@image])

      assert_html(html, "input[name='pattern']")
      assert_no_html(html, "input[type='checkbox']")
    end

    # Project offers "All images" -- switches from the pattern filter
    # to the id-entry form.
    def test_single_select_target_with_all_users_has_id_form
      project = projects(:eol_project)
      html = render_grid(target: project, objects: [@image],
                         all_users: true)

      assert_html(html, "input[name='image_reuse[img_id]']")
      assert_no_html(html, "input[name='pattern']")
    end

    def test_full_page_mode_renders_no_inline_pagination_or_pane_actions
      html = render_grid(pagination_data: paginated(50, 1))

      assert_no_html(html, ".pagination-top")
      assert_no_html(html, ".pagination-bottom")
      assert_no_html(html, "[data-action*='content-pane#refresh']")
    end

    # Project offers the "All images" toggle -- Observation/User don't
    # (see Index::Grid::HIDDEN_ALL_USERS_TOGGLE_TARGETS), so this uses
    # Project to exercise the toggle's pane-scoped refresh.
    def test_pane_mode_renders_inline_pagination_and_pane_scoped_refresh
      project = projects(:eol_project)
      html = render_grid(target: project, render_pagination: true,
                         pagination_data: paginated(50, 1))

      assert_html(html, ".pagination-top")
      assert_html(html, ".pagination-bottom")
      assert_html(html, "a[data-action*='click->content-pane#refresh:prevent']")
      assert_html(
        html,
        "select[data-action='change->content-pane#refresh:prevent']" \
        "[data-content-pane-base-url-param=" \
        "'#{routes.images_reuse_path(target_type: "Project",
                                     target_id: project.id)}']"
      )
    end

    # A single page of results needs no bottom pagination nav, even
    # inside the pane.
    def test_pane_mode_omits_bottom_pagination_on_a_single_page
      html = render_grid(render_pagination: true,
                         pagination_data: paginated(5, 1))

      assert_no_html(html, ".pagination-bottom")
    end

    # Inside the pane, a single-select target's id-entry form stages
    # the typed id via `content-pane#stage` instead of posting.
    def test_pane_mode_form_stages_instead_of_posting
      html = render_grid(target: projects(:eol_project), all_users: true,
                         render_pagination: true,
                         pagination_data: paginated(5, 1))

      assert_html(html, "form[method='get']" \
                        "[data-action*='content-pane#stage:prevent']")
    end

    # The pattern filter (the default, scoped case) refreshes the
    # pane instead -- it only filters the grid, it doesn't attach.
    def test_pane_mode_pattern_filter_refreshes_instead_of_posting
      html = render_grid(target: projects(:eol_project),
                         render_pagination: true,
                         pagination_data: paginated(5, 1))

      assert_html(html, "form[method='get']" \
                        "[data-action*='content-pane#refresh:prevent']")
    end

    private

    def paginated(num_total, number, num_per_page: 10)
      ::PaginationData.new(
        number: number, num_per_page: num_per_page,
        num_total: num_total, number_arg: :page
      )
    end

    def render_grid(target: @obs, objects: [], all_users: false,
                    render_pagination: false,
                    pagination_data: PaginationData.new)
      request_url = "http://test.host/images/reuse" if render_pagination
      render(Index::Grid.new(
               target: target,
               user: @user,
               objects: objects,
               pagination_data: pagination_data,
               all_users: all_users,
               render_pagination: render_pagination,
               request_url: request_url
             ))
    end
  end
end
