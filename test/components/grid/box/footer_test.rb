# frozen_string_literal: true

require("test_helper")

# Tests for Components::Grid::Box::Footer, the mixin included by
# Components::Grid::Box that owns all footer slot rendering.
#
# Content methods (render_footer_detail, render_footer_time,
# render_user_detail) are tested by creating a minimal anonymous
# Phlex component that includes the module and calls the method
# directly in view_template — same technique as collapsible_test.rb.
#
# Slot-level methods (render_log_footer, render_identify_footer,
# render_project_admin_footer) are tested through a full Box render
# so the Panel slot machinery is exercised.
class Components::Grid::Box::FooterTest < ComponentTestCase
  def setup
    super
    @user = users(:rolf)
  end

  # ---------------------------------------------------------------
  # render_footer_detail
  # ---------------------------------------------------------------

  def test_footer_detail_nil_renders_nothing
    assert_equal("", render_detail(nil))
  end

  def test_footer_detail_empty_string_renders_nothing
    assert_equal("", render_detail(""))
  end

  # detail is an [tag, args] pair from RenderData#rss_log_detail_tag
  # (#4868 -- moved off RssLog#detail), resolved via
  # Footer#resolve_rss_detail at render time.
  def test_footer_detail_array_renders_resolved_tag
    html = render_detail([:rss_created_at, { type: :observation }])

    assert_html(html, ".log-detail",
                text: :rss_created_at.t(type: :observation).as_displayed)
  end

  def test_footer_detail_array_with_nil_tag_renders_nothing
    assert_equal("", render_detail([nil, nil]))
  end

  # resolve_rss_detail's rescue: outside production, a broken tag
  # degrades to an empty detail instead of a 500. Symbol instances
  # can't take a singleton method (`TypeError: can't define
  # singleton`), so this duck-types a plain object in place of the
  # tag Symbol -- resolve_rss_detail just calls `tag.t(...)`.
  def test_footer_detail_array_with_broken_tag_is_rescued
    tag = Object.new
    tag.define_singleton_method(:t) { |*| raise(StandardError.new("broken")) }

    html = render_detail([tag, {}])

    assert_html(html, ".log-detail", text: "")
  end

  def test_footer_detail_user_renders_user_info
    user = users(:rolf)
    html = render_detail(user)

    assert_html(html, ".log-detail")
    assert_html(html,
                "a[href='#{routes.observations_path(by_user: user.id)}']",
                text: :list_users_observations.t(login: user.login).
                      as_displayed)
  end

  # ---------------------------------------------------------------
  # render_footer_time
  # ---------------------------------------------------------------

  def test_footer_time_nil_renders_nothing
    assert_equal("", render_time(nil))
  end

  def test_footer_time_renders_local_time_indicator
    time = Time.zone.parse("2024-06-01 12:00:00 UTC")
    html = render_time(time)

    assert_html(html,
                "[data-controller='local-time']" \
                "[data-local-time-utc-value='#{time.utc.iso8601}']")
  end

  # ---------------------------------------------------------------
  # render_project_admin_footer (via full Box render)
  # ---------------------------------------------------------------

  def test_project_admin_footer_shown_for_admin
    project = projects(:bolete_project)
    obs = observations(:coprinus_comatus_obs)
    dick = users(:dick) # member of bolete_admins
    html = render_box(user: dick, object: obs, project: project)

    expected_path = routes.exclude_observation_project_update_path(
      project_id: project.id, id: obs.id
    )
    assert_html(html, "form[action='#{expected_path}']")
  end

  def test_project_admin_footer_hidden_for_non_admin
    project = projects(:bolete_project)
    obs = observations(:coprinus_comatus_obs)
    html = render_box(user: @user, object: obs, project: project)

    expected_path = routes.exclude_observation_project_update_path(
      project_id: project.id, id: obs.id
    )
    assert_no_html(html, "form[action='#{expected_path}']")
  end

  def test_project_admin_footer_hidden_without_project
    obs = observations(:coprinus_comatus_obs)
    html = render_box(user: @user, object: obs)

    assert_no_html(html, "form[action*='exclude']")
  end

  private

  def render_box(**)
    render(Components::Grid::Box.new(**))
  end

  # Renders render_footer_detail(detail) in a Phlex context.
  def render_detail(detail)
    render(Class.new(Components::Base) do
      include Components::Grid::Box::Footer

      define_method(:view_template) { render_footer_detail(detail) }
    end.new)
  end

  # Renders render_footer_time(time) in a Phlex context.
  def render_time(time)
    render(Class.new(Components::Base) do
      include Components::Grid::Box::Footer

      define_method(:view_template) { render_footer_time(time) }
    end.new)
  end
end
