# frozen_string_literal: true

require("test_helper")

# `Components::InlineCRUDLinks` — polymorphic `[ edit | destroy ]` /
# `[ + ]` group for observation-show sub-panel records. Keyed on
# presence/absence of `target:`. Tests cover one target type per
# polymorphism branch, plus the add-link mode.
class InlineCRUDLinksTest < ComponentTestCase
  def setup
    super
    @user = users(:rolf)
    @obs = observations(:minimal_unknown_obs)
  end

  def test_no_render_when_user_cannot_edit
    stranger = users(:lone_wolf)
    cn = collection_numbers(:detailed_unknown_coll_num_one)

    html = render_links(target: cn, observation: @obs, user: stranger)

    assert_equal("", html.strip)
  end

  def test_collection_number_remove_link
    cn = collection_numbers(:detailed_unknown_coll_num_one)
    obs = cn.observations.first

    html = render_links(target: cn, observation: obs, user: cn.user)

    # Edit → ModalLink, modal_identifier carries the record's id
    assert_html(html,
                "a.inline-icon-link" \
                "[data-modal='modal_collection_number_#{cn.id}']")
    # Destroy → detach-from-obs path (record path + observation_id qs)
    expected_path = routes.collection_number_path(
      cn.id, observation_id: obs.id
    )
    assert_html(html, "form[action='#{expected_path}'][method='post']")
    assert_html(html, "form input[name='_method'][value='delete']",
                visible: :all)
    assert_html(html,
                "button.inline-icon-link" \
                ".remove_collection_number_link_#{cn.id}")
    assert_html(
      html,
      "form[data-turbo-confirm='" \
      "#{:remove_object_confirm.t(type: :collection_number,
                                  association: :observation)}']"
    )
  end

  def test_sequence_real_destroy_with_back_redirect
    seq = sequences(:local_sequence)
    obs = seq.observation

    # No `observation:` -- Sequence derives it from `@target.observation`.
    html = render_links(target: seq, user: seq.user)

    assert_html(html,
                "a[data-modal='modal_sequence_#{seq.id}']")
    # `back: permanent_observation_path(obs)` is encoded as a query parameter
    expected_path = routes.sequence_path(
      id: seq.id, back: routes.permanent_observation_path(obs)
    )
    assert_html(html, "form[action='#{expected_path}']")
    assert_html(html, "button.destroy_sequence_link_#{seq.id}")
  end

  # The Observation's owner may destroy, but not edit, a sequence
  # another user added.
  def test_sequence_destroy_without_edit_for_observation_owner
    seq = Sequence.create!(
      observation: observations(:locally_sequenced_obs),
      user: users(:rolf), locus: "ITS", bases: "ACGTTGCAACGTTGCA"
    )

    html = render_links(target: seq, user: seq.observation.user)

    assert_html(html, "button.destroy_sequence_link_#{seq.id}")
    assert_no_html(html, "a[data-modal='modal_sequence_#{seq.id}']")
  end

  def test_external_link_real_destroy
    link = external_links(:coprinus_comatus_obs_inaturalist_link)

    # No `observation:` -- ExternalLink's handlers never read it.
    html = render_links(target: link, user: link.user)

    assert_html(html,
                "a[data-modal='modal_external_link_#{link.id}']")
    assert_html(html, "button.destroy_external_link_link_#{link.id}")
  end

  def test_herbarium_record_remove_link
    record = herbarium_records(:coprinus_comatus_rolf_spec)
    obs = record.observations.first

    html = render_links(target: record, observation: obs, user: record.user)

    assert_html(html,
                "a[data-modal='modal_herbarium_record_#{record.id}']")
    expected_path = routes.herbarium_record_path(
      record.id, observation_id: obs.id
    )
    assert_html(html, "form[action='#{expected_path}'][method='post']")
    assert_html(html, "button.remove_herbarium_record_link_#{record.id}")
    assert_html(
      html,
      "form[data-turbo-confirm='" \
      "#{:remove_object_confirm.t(type: :herbarium_record,
                                  association: :observation)}']"
    )
  end

  # No `observation:` -- the standalone index page, not an obs-show
  # sub-panel. Edit goes back to the index, destroy is a plain
  # destroy (not detach), with the generic confirm/class/label.
  def test_collection_number_from_index
    cn = collection_numbers(:detailed_unknown_coll_num_one)

    html = render_links(target: cn, user: cn.user)

    assert_html(html,
                "a.inline-icon-link" \
                "[data-modal='modal_collection_number_#{cn.id}']")
    assert_html(html, "form[action='#{routes.collection_number_path(cn)}']")
    assert_html(html, "button.destroy_collection_number_link_#{cn.id}")
    # Generic confirm, not `path_detach_from_obs`'s remove-from-observation
    # wording -- there's no observation here to detach from.
    assert_html(html, "form[data-turbo-confirm='#{:are_you_sure.l}']")
  end

  def test_herbarium_record_from_index
    record = herbarium_records(:coprinus_comatus_rolf_spec)

    html = render_links(target: record, user: record.user)

    assert_html(html,
                "a.inline-icon-link" \
                "[data-modal='modal_herbarium_record_#{record.id}']")
    assert_html(html,
                "form[action='#{routes.herbarium_record_path(record)}']")
    assert_html(html, "button.destroy_herbarium_record_link_#{record.id}")
    assert_html(html, "form[data-turbo-confirm='#{:are_you_sure.l}']")
  end

  def test_naming_edit_and_destroy_links
    naming = namings(:detailed_unknown_naming)

    html = render_links(target: naming, user: naming.user)

    assert_html(html, "a[data-modal='modal_obs_#{naming.observation_id}" \
                      "_naming_#{naming.id}']")
    expected_path = routes.observation_naming_path(
      observation_id: naming.observation_id, id: naming.id
    )
    assert_html(html, "form[action='#{expected_path}']")
    assert_html(html, "button.destroy_naming_link_#{naming.id}")
  end

  def test_comment_edit_and_destroy_links
    comment = comments(:minimal_unknown_obs_comment_1)

    html = render_links(target: comment, user: comment.user)

    assert_html(html, "a[data-modal='modal_comment_#{comment.id}']")
    expected_path = routes.comment_path(comment.id)
    assert_html(html, "form[action='#{expected_path}']")
  end

  def test_project_alias_edit_and_destroy_links
    alias_ = project_aliases(:one)

    html = render_links(target: alias_, user: users(:rolf))

    assert_html(html, "a[data-modal='modal_project_alias_#{alias_.id}']")
    expected_path = routes.project_alias_path(
      project_id: alias_.project_id, id: alias_.id
    )
    assert_html(html, "form[action='#{expected_path}']")
  end

  def test_project_alias_no_render_for_non_admin
    alias_ = project_aliases(:one)
    stranger = users(:lone_wolf)

    html = render_links(target: alias_, user: stranger)

    assert_equal("", html.strip)
  end

  def test_project_alias_no_render_for_member_who_is_not_admin
    alias_ = project_aliases(:one)
    member = users(:katrina)

    html = render_links(target: alias_, user: member)

    assert_equal("", html.strip)
  end

  def test_visual_model_edit_and_destroy_links
    vm = visual_models(:visual_model_one)

    # No permission restriction -- any signed-in user, including a
    # stranger with no special relationship to this record.
    html = render_links(target: vm, user: users(:lone_wolf))

    edit_path = routes.edit_visual_model_path(vm.id)
    assert_html(html, "a.inline-icon-link[href='#{edit_path}']")
    expected_path = routes.visual_model_path(vm.id)
    assert_html(html, "form[action='#{expected_path}']")
    assert_html(html, "form input[name='_method'][value='delete']",
                visible: :all)
  end

  def test_visual_group_edit_and_destroy_links
    group = visual_groups(:visual_group_one)

    html = render_links(target: group, user: users(:lone_wolf))

    edit_path = routes.edit_visual_group_path(group.id)
    assert_html(html, "a.inline-icon-link[href='#{edit_path}']")
    expected_path = routes.visual_group_path(group.id)
    assert_html(html, "form[action='#{expected_path}']")
    assert_html(html, "form input[name='_method'][value='delete']",
                visible: :all)
  end

  def test_name_description_uses_icon_link_edit
    desc = name_descriptions(:peltigera_user_desc)

    html = render_links(target: desc, user: desc.user)

    # NameDescription edit is an IconLink, NOT a ModalLink
    assert_html(html, "a.edit_name_description_link_#{desc.id}")
    assert_no_html(html, "[data-modal]")
  end

  def test_extras_rendered_before_edit_destroy
    seq = sequences(:deposited_sequence)
    extra_html = '<a href="/archive">archive</a>'.html_safe

    html = render_links(target: seq, user: seq.user, extras: [extra_html])

    assert_html(html, "a[href='/archive']")
    assert_html(html,
                "a.inline-icon-link[data-modal='modal_sequence_#{seq.id}']")
    assert_html(html, "button.inline-icon-link.destroy_sequence_link_#{seq.id}")
    # Extras render before edit/destroy: archive link's position in
    # the raw HTML precedes the modal-edit link's position.
    assert_operator(html.index("/archive"), :<,
                    html.index("modal_sequence_#{seq.id}"))
  end

  # ----- add-link mode (target: absent) ---------------------------

  def test_add_link_mode_renders_icon_only_with_descriptive_title
    obs = observations(:detailed_unknown_obs)
    tab = ::Tab::CollectionNumber::New.new(observation: obs)

    html = render_links(modal_id: "collection_number", tab: tab)

    assert_html(html, "a[data-modal='modal_collection_number'] " \
                      "svg.mo-icon-add")
    # Icon-only -- the tab's own descriptive title drives the tooltip
    # + sr-only text, not a generic "Add".
    assert_html(html, "a[title='#{tab.title}']")
    assert_html(html, "a .sr-only", text: tab.title)
    assert_no_html(html, "a .d-sm-inline")
  end

  private

  def render_links(**)
    render(Components::InlineCRUDLinks.new(**))
  end
end
