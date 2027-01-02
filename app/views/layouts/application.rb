# frozen_string_literal: true

# The default application layout. `Views::FullPageBase#around_template`
# wraps every action view in this layout when `session[:layout]` is
# anything other than `"printable"`.
#
# Extends `Components::Base` directly, NOT `Views::Base`: the wrap
# lives on `Views::FullPageBase < Views::Base`, and re-entering it
# from the layout itself would recurse.
module Views::Layouts
  class Application < Components::Base
    register_value_helper :browser

    # Action-specific customizations. `Views::FullPageBase#layout_props`
    # reads these off the controller's instance variables
    # (`@canonical_url`, `@any_content_filters_applied`) and forwards
    # them into this layout's constructor; the layout itself doesn't
    # touch the controller.
    prop :canonical_url, _Nilable(::String), default: nil
    prop :any_content_filters_applied, _Nilable(_Boolean), default: nil

    def view_template(&block)
      user = current_user
      theme = css_theme(user)
      doctype
      html(class: html_class) do
        head { render_head(theme) }
        body(class: body_class(user, theme),
             data: { controller: "lazyload tooltip",
                     **google_maps_api_stub_data }) do
          render_body(&block)
        end
      end
    end

    private

    # map_controller.js/geocode_controller.js check for this before
    # loading @googlemaps/js-api-loader -- see config/environments/
    # test.rb's stub_google_maps_api.
    def google_maps_api_stub_data
      return {} unless Rails.env.test? && MO.stub_google_maps_api

      { google_maps_api_stub: "1" }
    end

    # Picks the stylesheet bundle for this page. Admin-mode flips to
    # the admin stylesheet, sudo-mode flags itself visually; otherwise
    # `theme_for(user)` picks the user's stylesheet.
    def css_theme(user)
      return "Admin" if in_admin_mode?
      return "Sudo" if session[:real_user_id].present?

      theme_for(user)
    end

    # Bots and themeless users fall back to `MO.default_theme`; an
    # `action_name` that matches a theme name renders THAT theme (so
    # browsing a theme's info page shows the theme); a logged-in user
    # with a registered preference wins; otherwise a random theme
    # (logged-in users see the variety).
    def theme_for(user)
      return MO.default_theme if browser.bot? || !user
      return action_name if theme_matches_action?
      return user.theme if user_has_valid_theme?(user)

      MO.themes.sample
    end

    def theme_matches_action?
      MO.themes.member?(action_name)
    end

    def user_has_valid_theme?(user)
      user.theme.present? && MO.themes.member?(user.theme)
    end

    def html_class
      Rails.env.test? ? "" : "scroll-behavior-smooth"
    end

    def render_head(theme)
      render(Views::Layouts::App::Head.new(
               css_theme: theme,
               canonical_url: @canonical_url
             ))
    end

    def render_body(&block)
      render_gtm_iframe_when_production
      render_main_container(&block)
      render_bottom_singletons
    end

    def render_main_container(&block)
      banner = ::Banner.current
      div(id: "main_container", class: "px-sm-2",
          data: main_container_data(banner)) do
        render(Views::Layouts::App::Banners.new(banner: banner))
        Row(class: "row-offcanvas row-offcanvas-left",
            data: { nav_target: "offcanvas" }) do
          render(Views::Layouts::Sidebar.new(
                   user: current_user,
                   browser: browser,
                   request: request,
                   languages: current_languages
                 ))
          render_right_side(banner: banner, &block)
        end
      end
    end

    # `banner` is only added to `#main_container`'s controller list
    # when a banner exists -- `TopNav`'s show-announcements button and
    # `Banners`' dismiss button both need the same `banner` Stimulus
    # controller instance, and `#main_container` is their nearest
    # common ancestor.
    def main_container_data(banner)
      controllers = banner ? "nav links banner" : "nav links"
      { controller: controllers, nav_target: "container" }
    end

    def render_right_side(banner:, &block)
      Column(id: "right_side", xs: 12, md: 10) do
        render_nav_chrome(banner: banner)
        render_header_main_and_footer(&block)
      end
    end

    # Ahead of `render_header_main_and_footer`'s
    # `content_for(:container_class)` width cap -- a project's banner
    # image/tabs always span the full page width, regardless of the
    # page's container_class. Ahead of the flash too, so a flash
    # message from a project-page action (e.g. after adding a target
    # location) reads below the banner, not sandwiched between it and
    # the title.
    def render_project_banner
      banner = content_for(:project_banner)
      trusted_html(banner) if banner.present?
    end

    # The page chrome above `#content`: the top nav, the collapsible
    # search-bar row (a sibling, not a child -- see
    # `Views::Layouts::SearchNav`), the index bar, the project
    # banner, and the flash row.
    def render_nav_chrome(banner:)
      render(Views::Layouts::TopNav.new(user: current_user,
                                        query: current_query,
                                        banner: banner))
      render(Views::Layouts::SearchNav.new)
      render_index_bar
      render_project_banner
      render(Views::Layouts::App::PageFlash.new)
    end

    # `content_for(:container_class)` wraps the title bar + `#content` +
    # `#footer` (not the nav chrome above it) so a `:wide` page's width
    # ceiling only constrains the body, not the top nav/search bar/index
    # bar. `content_for(:content_padding)` lands on `#content` alone.
    #
    # `#footer` is a sibling of `#content`, always rendered (even with
    # no translator-credit content) as a reliable anchor for
    # content-pane insertions -- see content-pane_controller.js.
    def render_header_main_and_footer(&block)
      div(class: content_for(:container_class), data: content_pane_data) do
        render(Views::Layouts::Header.new)
        render_main(&block)
        render_footer
      end
    end

    def render_main
      Container(element: :main, id: "content",
                class: content_for(:content_padding),
                data: { controller: "lightgallery",
                        "content-pane-target": "content" }) do
        comment { "MAIN_PAGE_CONTENT" }
        yield
        comment { "/MAIN_PAGE_CONTENT" }
      end
    end

    def render_footer
      div(id: "footer", class: "hidden-print p-card border-top") do
        render(Views::Layouts::TranslatorsCredit.new)
      end
    end

    # `content-pane` lives on this wrapper rather than `#content`
    # itself, so it can both hide `#content` (its `content` target)
    # and insert fetched content as a sibling before `#footer` -- a
    # single controller instance covering two elements it doesn't
    # live on. Reused beyond the Reuse picker (its first caller) is
    # the point -- any link/form elsewhere in the page can drive the
    # same instance.
    def content_pane_data
      {
        controller: "content-pane",
        action: "content-pane:close->content-pane#close"
      }
    end

    # `Header::IndexBar` lives here, not inside `Header`, so it sits
    # above `:page_flash` instead of below it.
    def render_index_bar
      return unless index_bar?

      maybe_set_filter_help
      render(Views::Layouts::Header::IndexBar.new)
    end

    def index_bar?
      action = controller.action_name
      controller_name = controller.controller_name
      (action == "index" && controller_name != "articles") ||
        controller_name == "maps" ||
        controller.controller_path == "observations/downloads"
    end

    def maybe_set_filter_help
      return unless @any_content_filters_applied

      content_for(:filter_help) do
        Help(type: :tooltip,
             label: "(#{:filtered.t})",
             title: :rss_filtered_mouseover.t,
             class: "filter-help")
      end
    end

    def render_gtm_iframe_when_production
      render(Views::Layouts::App::GtmIframe.new) if Rails.env.production?
    end

    def render_bottom_singletons
      Modal(type: :progress_spinner)
      Modal(type: :confirm)
      render(Views::Layouts::App::MediaQueryTests.new)
      render(Views::Layouts::App::GtmFooter.new)
    end

    # The body's class list is "what page the user is looking at" —
    # see the comment on `controller_action_class` for why `create`
    # falls through to `new` and `update` to `edit`.
    def body_class(user, theme)
      class_names(controller_action_class,
                  "theme-#{theme.underscore.dasherize}",
                  "location-format-#{user&.location_format || "postal"}",
                  user ? "logged-in-user" : "no-user")
    end

    # `create` failures fall through to `new`, `update` failures to
    # `edit`. The body class reflects "the page the user is looking
    # at" rather than "the verb that brought us here" so test
    # assertions like `assert_select("body.<thing>__new")` don't need
    # a separate variant for the re-rendered-after-validation-failure
    # path.
    def controller_action_class
      action = case controller.action_name
               when "create" then "new"
               when "update" then "edit"
               else controller.action_name
               end
      "#{controller.controller_name}__#{action}"
    end
  end
end
