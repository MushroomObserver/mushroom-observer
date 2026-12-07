# frozen_string_literal: true

# Phlex form for `account/preferences#edit`.
#
# Multiple submit buttons (one per section) let users save changes
# from any section without scrolling to the bottom of the page.
# The form's URL is the resource path (PATCH to
# `account_preferences_path`).
#
# Content-filter fields (`Query::Filter.all`) live under the
# `user[<filter_sym>]` namespace and read their `checked` /
# `value` state from `@user.content_filter[filter.sym]` rather
# than a direct model attribute. The controller's
# `update_content_filter` private method writes them back to the
# hash.
class Views::Controllers::Account::Preferences::Form <
  Components::ApplicationForm
  # Email-section logic (EMAIL_GROUPS constant + two render methods)
  # lives in its own concern to keep this class under the
  # `Metrics/ClassLength` limit.
  include EmailSection

  prop :licenses, _Array(_Tuple(String, Integer))
  prop :languages, _Array(::Language)

  def initialize(user, **)
    super(user, id: "account_preferences_form", **)
  end

  def form_action
    account_preferences_path
  end

  def view_template
    render_login_section
    render_privacy_section
    render_appearance_section
    render_filters_section
    render_email_section
  end

  private

  # ====================================================================
  # Login
  # ====================================================================

  def render_login_section
    text_field(:login, prefs: true)
    text_field(:email, prefs: true, type: "email")
    password_field(:password, label: :prefs_password_new)
    password_field(:password_confirmation,
                   label: :prefs_password_confirm)
    submit(:save_edits.ti, center: true)
  end

  # ====================================================================
  # Privacy
  # ====================================================================

  # Each Privacy select renders inline with a retroactive-trigger
  # addon via the input-group `:button` wrapper option. Two of the
  # three triggers are GET links to their respective edit pages —
  # they navigate AWAY from the prefs form and do NOT apply the
  # neighbouring select's value, so they open in a new tab and carry
  # a glyph + accessible title saying so. The filename-purge trigger
  # is the only in-page mutation, so it stays a same-tab PUT gated
  # by a turbo-confirm.
  def render_privacy_section
    h5(class: "mt-4 font-weight-bold") { plain(:prefs_privacy.l) }
    render_votes_anonymous_select
    render_keep_filenames_select
    render_license_id_select
    submit(:save_edits.ti, center: true)
  end

  def render_votes_anonymous_select
    addon = external_addon(:prefs_apply_to_votes.l,
                           images_edit_vote_anonymity_path)
    select_field(:votes_anonymous, anon_values, prefs: true, **addon)
  end

  def render_keep_filenames_select
    # Reuses the `:new_window` glyph the external triggers carry even
    # though this one doesn't navigate. The icon signals "this click
    # opens something" (the turbo-confirm modal), softening the
    # "destructive button" read. No target=_blank / rel / new-tab
    # title here — those would be lies.
    select_field(:keep_filenames, filename_values,
                 label: :prefs_keep_image_filenames,
                 **addon_button_defaults,
                 button: :prefs_purge_filenames.l,
                 button_href: images_bulk_filename_purge_path,
                 button_data: filename_purge_data)
  end

  def filename_purge_data
    { turbo_method: :put,
      turbo_confirm: :prefs_bulk_filename_purge_confirm.l }
  end

  def render_license_id_select
    addon = external_addon(:prefs_apply_to_images.l,
                           images_edit_licenses_path)
    select_field(:license_id, @licenses,
                 label: :license.ti, **addon) do |f|
      f.with_between { render_license_note }
    end
  end

  # Shared defaults for all three addon buttons: outline-sm styling +
  # new-window glyph. Callers merge their own button:, button_href:,
  # and any target/rel/title/data particulars on top.
  def addon_button_defaults
    { button_variant: :outline, button_size: :sm, button_icon: :new_window }
  end

  # GET trigger opened in a new tab — rel-hardened, with a tooltip so
  # the new-tab signal isn't only visual.
  def external_addon(text, href)
    addon_button_defaults.merge(
      button: text, button_href: href,
      button_target: "_blank", button_rel: "noopener noreferrer",
      button_title: :opens_in_new_tab.l
    )
  end

  def anon_values
    values = [
      [:prefs_votes_anonymous_no.l, :no],
      [:prefs_votes_anonymous_yes.l, :yes]
    ]
    # Pre-`vote_cutoff` users get the "grandfather old anonymous votes"
    # option so they can flip to public going forward without
    # retroactively de-anonymizing.
    if model.created_at && model.created_at < Time.zone.parse(MO.vote_cutoff)
      values << [:prefs_votes_anonymous_old.l(cutoff: MO.vote_cutoff), :old]
    end
    values
  end

  def filename_values
    [
      [:prefs_keep_image_filenames_toss.l, "toss"],
      [:prefs_keep_image_filenames_keep_but_hide.l, "keep_but_hide"],
      [:prefs_keep_image_filenames_keep_and_show.l, "keep_and_show"]
    ]
  end

  def render_license_note
    Help(element: :span, content: ["(", :prefs_license_note.t, ")"].safe_join)
  end

  # ====================================================================
  # Appearance
  # ====================================================================

  def render_appearance_section
    h5(class: "mt-4 font-weight-bold") { plain(:prefs_appearance.l) }
    render_appearance_text_selects
    render_appearance_obs_options
    render_appearance_image_selects
    render_notes_field
    submit(:save_edits.ti, center: true)
  end

  def render_appearance_text_selects
    select_field(:hide_authors, hide_authors_values,
                 prefs: true, inline: true)
    select_field(:location_format, location_format_values,
                 prefs: true, inline: true)
    select_field(:theme, theme_values, prefs: true, inline: true) do |f|
      f.with_append { render_theme_about_link }
    end
    select_field(:locale, locale_values, prefs: true, inline: true)
  end

  def render_appearance_obs_options
    checkbox_field(:thumbnail_maps, prefs: true, wrap_class: "form-group")
    checkbox_field(:view_owner_id, prefs: true)
    number_field(:layout_count, prefs: true, class: "mt-3", inline: true)
  end

  def render_appearance_image_selects
    select_field(:image_size, image_size_values,
                 prefs: true, inline: true)
    select_field(:label_format, label_format_values,
                 prefs: true, inline: true)
  end

  def hide_authors_values
    [
      [:prefs_hide_authors_none.l, "none"],
      [:prefs_hide_authors_above_species.l, "above_species"]
    ]
  end

  def location_format_values
    [
      [:prefs_location_format_postal.l, "postal"],
      [:prefs_location_format_scientific.l, "scientific"]
    ]
  end

  def theme_values
    [[:theme_random.l, "RANDOM"]] +
      MO.themes.map { |t| [t.underscore.to_sym.l, t] }
  end

  def render_theme_about_link
    Link(type: :get, name: :prefs_themes_about.l,
         target: theme_color_themes_path, class: "ml-4")
  end

  def locale_values
    @languages.map do |lang|
      name = lang.name
      name += " (beta)" if lang.beta
      [name, lang.locale]
    end
  end

  # Only show image sizes larger than `small` — small is the
  # display-size default so it's not interesting as a "show" choice.
  def image_size_values
    User.image_sizes.filter_map do |key, value|
      next unless value > User.image_sizes[:small]

      [:"image_show_#{key}".l, key]
    end
  end

  def label_format_values
    [
      [:prefs_label_format_pdf.l, "pdf"],
      [:prefs_label_format_rtf.l, "rtf"]
    ]
  end

  def render_notes_field
    textarea_field(:notes_template, prefs: true, rows: 2,
                                    help_placement: :above) do |f|
      f.with_help { render_notes_help }
    end
  end

  def render_notes_help
    trusted_html(:prefs_notes_template_explanation.l)
  end

  # ====================================================================
  # Filters
  # ====================================================================

  def render_filters_section
    h5(class: "mt-4 font-weight-bold") { plain(:prefs_content_filters.l) }
    div(class: "mb-2") { plain(:prefs_content_filters_explanation.l) }
    render_has_images_and_specimen_filters
    remaining_filters.each { |filter| render_filter_field(filter) }
    submit(:save_edits.ti, center: true)
  end

  # "Hide observations with no images"/"...no specimens" share one
  # form-group -- they read as a pair, not two separate settings.
  def render_has_images_and_specimen_filters
    div(class: "form-group") do
      render_filter_field(Query::Filter.find(:has_images))
      render_filter_field(Query::Filter.find(:has_specimen))
    end
  end

  def remaining_filters
    Query::Filter.all.reject do |filter|
      [:has_images, :has_specimen].include?(filter.sym)
    end
  end

  # Renders one content-filter field. Branches on the filter's
  # declared `type` + `prefs_vals` shape, mirroring the pre-Phlex
  # filters/_checkbox / _select / _text_field sub-partials.
  def render_filter_field(filter)
    case filter.type
    when :boolean
      render_boolean_filter(filter)
    when [:string]
      render_string_filter(filter)
    else
      raise("unrecognized content filter type #{filter.type.inspect}")
    end
  end

  def render_boolean_filter(filter)
    return if filter.prefs_vals.empty?

    if filter.prefs_vals.one?
      render_boolean_checkbox_filter(filter)
    else
      render_boolean_select_filter(filter)
    end
  end

  def render_boolean_checkbox_filter(filter)
    checkbox_field(filter.sym,
                   label: :"prefs_filters_#{filter.sym}",
                   checked: model.content_filter[filter.sym] ==
                            filter.prefs_vals.first)
  end

  def render_boolean_select_filter(filter)
    options = [[:prefs_filter_off.l, filter.off_val]] +
              filter.prefs_vals.map do |val|
                [:"prefs_filters_#{filter.sym}_#{val}".t, val]
              end
    select_field(filter.sym, options,
                 label: :"prefs_filters_#{filter.sym}",
                 selected: model.content_filter[filter.sym],
                 inline: true)
  end

  def render_string_filter(filter)
    text_field(filter.sym,
               label: :"prefs_filters_#{filter.sym}",
               value: model.content_filter[filter.sym],
               help_placement: :above) do |f|
      f.with_help { render_string_filter_help(filter) }
    end
  end

  def render_string_filter_help(filter)
    trusted_html(:"prefs_filters_#{filter.sym}_help".t)
  end
end
