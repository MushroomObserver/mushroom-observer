# frozen_string_literal: true

require("test_helper")

module Images
  class FieldSlipExtractsControllerTest < FunctionalTestCase
    include ActiveJob::TestHelper

    def setup
      super
      @obs = observations(:minimal_unknown_obs)
      @image = images(:in_situ_image)
      @obs.images << @image unless @obs.images.include?(@image)
      @project = projects(:eol_project)
    end

    def record_extract(fields: {}, confidence: {}, template: "mo")
      FieldSlipExtract.record(
        image: @image, user: rolf, prompt_version: "1",
        result: FieldSlip::Extractor::Result.new(
          provider: "g", model: "m", raw: {}, fields: fields,
          confidence: confidence, template: template
        )
      )
    end

    def login_as_site_admin
      login("rolf")
      make_admin
    end

    # A project bounded by Albion, the observation's user a member, and
    # the observation on a slip of the project.
    def located_slip_project(code)
      project = projects(:open_membership_project)
      project.update!(location: locations(:albion))
      project.join(@obs.user)
      @obs.update!(occurrence: nil)
      slip = FieldSlip.find_or_create_by_code(code, @obs.user)
      @obs.field_slip = slip
      @obs.save!
      [project, slip]
    end

    def another_unreviewed_read
      obs = observations(:detailed_unknown_obs)
      @project.observations << obs
      image = Image.create!(user: rolf, when: Time.zone.today)
      obs.images << image
      FieldSlipExtract.create!(image: image, user: rolf, provider: "gemini",
                               model: "test", status: "complete")
      [obs, image]
    end

    def scan_item(obs, image, code)
      FieldSlipReviewItem.create!(project: @project, observation: obs,
                                  image: image, kind: "scan", code: code,
                                  reason: "occurrence_conflict")
    end

    def join_project_as_admin(user)
      @project.observations << @obs unless @project.observations.include?(@obs)
      login(user.login)
    end

    # ---------- permissions ----------

    def test_edit_requires_login
      record_extract(fields: { "Collector" => "A" })

      get(:edit, params: { image_id: @image.id })

      assert_redirected_to(new_account_login_path)
    end

    def test_edit_refused_for_an_ordinary_user
      record_extract(fields: { "Collector" => "A" })
      login("katrina")

      get(:edit, params: { image_id: @image.id })

      assert_redirected_to(image_path(@image.id))
      assert_flash_error
    end

    def test_edit_allowed_for_a_site_admin
      record_extract(fields: { "Collector" => "A" })
      login_as_site_admin

      get(:edit, params: { image_id: @image.id })

      assert_response(:success)
    end

    # A foray's own organizers are the people who can tell whether a
    # slip was transcribed right.
    def test_edit_allowed_for_a_project_admin
      record_extract(fields: { "Collector" => "A" })
      join_project_as_admin(rolf)

      assert(@obs.reload.can_edit?(rolf), "premise: rolf can edit the obs")
      assert_not_equal(rolf, @image.user, "premise: not the image owner")
      get(:edit, params: { image_id: @image.id })

      assert_response(:success)
    end

    def test_create_refused_for_an_ordinary_user
      login("katrina")

      post(:create, params: { image_id: @image.id })

      assert_redirected_to(image_path(@image.id))
    end

    # ---------- create ----------

    # The provider call runs in a job now (see ExtractFieldSlipJob);
    # the button's request just queues it and lands on the review page,
    # which shows the pending state.
    def test_create_enqueues_the_read_and_redirects_to_review
      login_as_site_admin

      assert_enqueued_with(job: ExtractFieldSlipJob,
                           args: [@image.id, rolf.id]) do
        post(:create, params: { image_id: @image.id })
      end

      assert_redirected_to(edit_image_field_slip_extract_path(@image.id))
      extract = FieldSlipExtract.find_by(image_id: @image.id)

      assert(extract.pending?, "the review page needs a status to show")
    end

    def test_create_from_the_list_stays_on_the_list
      join_project_as_admin(rolf)

      post(:create,
           params: { image_id: @image.id, review: @project.id, page: 2 })

      assert_redirected_to(edit_image_field_slip_extract_path(
                             @image.id, review: @project.id, page: 2
                           ))
    end

    def test_a_failed_read_from_the_list_keeps_the_way_back
      FieldSlipExtract.fail!(image: @image, user: rolf, error: "quota")
      join_project_as_admin(rolf)

      get(:edit, params: { image_id: @image.id, review: @project.id, page: 2 })

      assert_select("a[href=?]",
                    project_field_slip_review_items_path(@project.id, page: 2),
                    text: :field_slip_review_back.l)
      assert_select("form[action=?]",
                    image_field_slip_extract_path(@image.id,
                                                  review: @project.id, page: 2))
    end

    def test_a_photo_on_no_observation_reads_without_a_list
      image = Image.create!(user: rolf, when: Time.zone.today)
      login_as_site_admin

      post(:create, params: { image_id: image.id, review: @project.id })

      assert_redirected_to(edit_image_field_slip_extract_path(image.id))
    end

    def test_create_with_an_unknown_image_redirects
      login_as_site_admin

      post(:create, params: { image_id: -1 })

      assert_redirected_to(images_path)
      assert_flash_error
    end

    # ---------- edit ----------

    # No extract renders the not-scanned-yet page with the scan button
    # -- the landing spot for the no-slip-detected flash, and how a
    # zbar-missed slip photo gets read at all. No polling: nothing is
    # running until the button is pressed.
    def test_edit_without_an_extract_offers_the_scan
      login_as_site_admin

      get(:edit, params: { image_id: @image.id })

      assert_response(:success)
      assert_select(
        "form[action='#{image_field_slip_extract_path(@image.id)}'] " \
        "button[type='submit']"
      )
      assert_select("[data-controller='reload-poll']", count: 0)
    end

    def test_edit_shows_a_pending_read_with_self_refresh
      FieldSlipExtract.start!(image: @image, user: rolf)
      login_as_site_admin

      get(:edit, params: { image_id: @image.id })

      assert_response(:success)
      assert_select("[data-controller='reload-poll']")
    end

    def test_edit_shows_a_failed_read_with_a_retry_button
      FieldSlipExtract.fail!(image: @image, user: rolf, error: "quota")
      login_as_site_admin

      get(:edit, params: { image_id: @image.id })

      assert_response(:success)
      assert_select(".alert-danger", text: /quota/)
      assert_select(
        "form[action='#{image_field_slip_extract_path(@image.id)}']"
      )
      assert_select("[data-controller='reload-poll']", count: 0)
    end

    # The observation-create redirect arrives before the QR jobs have
    # attached anything; `await=1` is what makes an extract-less page
    # wait instead of bouncing.
    # The create redirect appends await=1; the page renders the same
    # meaningful state with or without it.
    def test_edit_with_await_param_renders_the_same_page
      login_as_site_admin

      get(:edit, params: { image_id: @image.id, await: 1 })

      assert_response(:success)
    end

    # The collector may watch their read progress even before the
    # observation has joined any project -- permission is edit rights
    # on the observation, not the observation's project membership.
    def test_owner_sees_their_pending_read
      owner = @obs.user
      login(owner.login)

      assert(@obs.can_edit?(owner), "premise: owner can edit the observation")
      assert(FieldSlipExtract.permitted?(image: @image, user: owner))

      FieldSlipExtract.start!(image: @image, user: owner)

      get(:edit, params: { image_id: @image.id })

      assert_response(:success)
      assert_select("[data-controller='reload-poll']")
    end

    # The fix for the field-scanner lockout: a constraint-violating
    # location kept the observation out of its project, and the old
    # policy then denied the collector the review. The owner now reviews
    # their completed read.
    def test_owner_may_review_their_completed_extract
      owner = @obs.user
      login(owner.login)

      assert(@obs.can_edit?(owner), "premise: owner can edit the observation")
      record_extract(fields: { "Collector" => "Scott Shapiro" })

      get(:edit, params: { image_id: @image.id })

      assert_response(:success)
      assert_select("input[name='value[Collector]'][value='Scott Shapiro']")
    end

    def test_edit_renders_the_rows_and_the_name_section
      record_extract(fields: { "Collector" => "Scott Shapiro",
                               "ID" => "Boletus" })
      login_as_site_admin

      get(:edit, params: { image_id: @image.id })

      assert_select("input[name='value[Collector]'][value='Scott Shapiro']")
      assert_select("input[name='use[Collector]']")
      assert_select("[name='value[ID]']")
      assert_select("#field_slip_extract_name")
    end

    def test_edit_notes_an_unlinked_inat_number_and_a_login_as_a_code
      record_extract(fields: { "Other Codes" => "iNat 386448182",
                               "MycoMap Voucher Number" => "@swampwytch" })
      login_as_site_admin

      get(:edit, params: { image_id: @image.id })

      assert_select("small",
                    text: "386448182 " \
                          "#{:field_slip_extract_check_not_linked.l}")
      assert_select("small", text: :field_slip_extract_check_not_a_code.l)
    end

    # A misread one digit from the Project's copy is offered corrected,
    # unticked, even though the Observation holds the misread.
    def test_edit_offers_the_likely_inat_number_for_a_held_misread
      copy = observations(:coprinus_comatus_obs)
      @project.add_observation(copy)
      ExternalLink.create!(user: rolf, target: copy,
                           external_site: external_sites(:inaturalist),
                           external_id: "386675256", relationship: :import)
      @obs.update!(notes: { Other_Codes: "384675256" })
      record_extract(fields: { "Field Slip Code" => "EOL-1",
                               "Other Codes" => "384675256" })
      login_as_site_admin

      get(:edit, params: { image_id: @image.id })

      assert_select("input[name='value[Other Codes]'][value='386675256']")
      assert_select("input[name='use[Other Codes]'][type='checkbox']")
      assert_select("input[name='use[Other Codes]'][checked]", count: 0)
      assert_select("small",
                    text: "384675256 " \
                          "#{:field_slip_extract_check_not_linked.l} " \
                          "386675256 #{:field_slip_extract_check_probably.l}")
    end

    # ---------- update ----------

    # ---------- opened from the Slip Review list ----------

    def test_edit_from_the_list_claims_the_read
      record_extract(fields: { "Collector" => "A" })
      join_project_as_admin(rolf)

      get(:edit, params: { image_id: @image.id, review: @project.id, page: 2 })

      assert_equal(rolf, FieldSlipClaim.holder(@obs.id).user)
      assert_select("a[href=?]",
                    project_field_slip_review_items_path(@project.id, page: 2),
                    text: :field_slip_review_back.l)
      assert_select("input[name='review'][value=?]", @project.id.to_s)
      assert_select("button[name='next']",
                    text: :field_slip_review_save_and_next.l)
      claim = FieldSlipClaim.holder(@obs.id)
      assert_select("form[action=?] input[name='_method'][value='delete']",
                    project_field_slip_claim_path(@project.id, claim.id,
                                                  page: 2))
    end

    # From the image page there is no list to go on to.
    def test_edit_from_elsewhere_offers_no_next_and_claims_nothing
      record_extract(fields: { "Collector" => "A" })
      join_project_as_admin(rolf)

      get(:edit, params: { image_id: @image.id })

      assert_nil(FieldSlipClaim.holder(@obs.id))
      assert_select("button[name='next']", count: 0)
      assert_select("a", text: :field_slip_review_back.l, count: 0)
    end

    # A user's claim made on the list can be let go from the image page.
    def test_edit_from_elsewhere_offers_release_of_the_users_claim
      record_extract(fields: { "Collector" => "A" })
      join_project_as_admin(rolf)
      claim = FieldSlipClaim.take(observation_id: @obs.id, user: rolf)

      get(:edit, params: { image_id: @image.id })

      assert_select("form[action=?]",
                    project_field_slip_claim_path(@project.id, claim.id))
    end

    def test_edit_warns_about_someone_elses_claim
      record_extract(fields: { "Collector" => "A" })
      join_project_as_admin(rolf)
      FieldSlipClaim.take(observation_id: @obs.id, user: dick)

      get(:edit, params: { image_id: @image.id, review: @project.id })

      assert_equal(dick, FieldSlipClaim.holder(@obs.id).user)
      assert_select(".alert-warning", text: /\AClaimed by dick until/)
      assert_select("button[name='next']")
    end

    def test_edit_ignores_a_list_the_user_cannot_admin
      record_extract(fields: { "Collector" => "A" })
      join_project_as_admin(rolf)

      get(:edit, params: { image_id: @image.id,
                           review: projects(:bolete_project).id })

      assert_nil(FieldSlipClaim.holder(@obs.id))
      assert_select("button[name='next']", count: 0)
    end

    def test_update_lets_go_of_the_users_claim
      record_extract(fields: { "Collector" => "A" })
      join_project_as_admin(rolf)
      FieldSlipClaim.take(observation_id: @obs.id, user: rolf)

      put(:update, params: { image_id: @image.id,
                             use: { "Collector" => "1" },
                             value: { "Collector" => "A" } })

      assert_nil(FieldSlipClaim.holder(@obs.id))
      assert_redirected_to(permanent_observation_path(@obs.id))
    end

    def test_save_and_next_opens_the_next_unclaimed_read
      record_extract(fields: { "Collector" => "A" })
      join_project_as_admin(rolf)
      next_obs, next_image = another_unreviewed_read

      put(:update, params: { image_id: @image.id, review: @project.id,
                             page: 2, next: "1",
                             use: { "Collector" => "1" },
                             value: { "Collector" => "A" } })

      assert_redirected_to(edit_image_field_slip_extract_path(
                             next_image.id, review: @project.id, page: 2
                           ))
      assert_equal(rolf, FieldSlipClaim.holder(next_obs.id).user)
    end

    def test_edit_from_a_scan_row_carries_the_item
      record_extract(fields: { "Collector" => "A" })
      join_project_as_admin(rolf)
      item = scan_item(@obs, @image, "NEMF-14105")

      get(:edit, params: { image_id: @image.id, review: @project.id,
                           item: item.id })

      assert_select("input[name='item'][value=?]", item.id.to_s)
    end

    # The reviewer unticked the slip code, so the Observation does not
    # hold it, and the scan item settles anyway: someone looked.
    def test_saving_a_read_opened_from_a_scan_settles_the_scan
      record_extract(fields: { "Collector" => "A" })
      join_project_as_admin(rolf)
      item = scan_item(@obs, @image, "NEMF-14105")

      put(:update, params: { image_id: @image.id, review: @project.id,
                             item: item.id, use: { "Collector" => "0" },
                             value: { "Collector" => "A" } })

      assert_equal(rolf, item.reload.settled_by)
    end

    def test_an_item_for_another_photo_is_not_settled
      record_extract(fields: { "Collector" => "A" })
      join_project_as_admin(rolf)
      other_obs, other_image = another_unreviewed_read
      item = scan_item(other_obs, other_image, "NEMF-14103")

      put(:update, params: { image_id: @image.id, review: @project.id,
                             item: item.id, use: { "Collector" => "0" },
                             value: { "Collector" => "A" } })

      assert_nil(item.reload.settled_at)
    end

    def test_save_and_next_goes_to_the_next_scan_before_any_read
      record_extract(fields: { "Collector" => "A" })
      join_project_as_admin(rolf)
      item = scan_item(@obs, @image, "NEMF-14105")
      other_obs, other_image = another_unreviewed_read
      next_item = scan_item(other_obs, other_image, "NEMF-14103")

      put(:update, params: { image_id: @image.id, review: @project.id,
                             page: 2, item: item.id, next: "1",
                             use: { "Collector" => "0" },
                             value: { "Collector" => "A" } })

      assert_redirected_to(edit_image_field_slip_extract_path(
                             other_image.id, review: @project.id, page: 2,
                                             item: next_item.id
                           ))
      assert_equal(rolf, FieldSlipClaim.holder(other_obs.id).user)
    end

    def test_save_and_next_with_nothing_left_returns_to_the_list
      record_extract(fields: { "Collector" => "A" })
      join_project_as_admin(rolf)

      put(:update, params: { image_id: @image.id, review: @project.id,
                             next: "1", use: { "Collector" => "1" },
                             value: { "Collector" => "A" } })

      assert_redirected_to(project_field_slip_review_items_path(@project.id))
      assert_flash_success
    end

    def test_update_applies_only_ticked_fields
      record_extract(fields: { "Collector" => "Scott Shapiro",
                               "Substrate" => "wood" })
      login_as_site_admin

      put(:update, params: { image_id: @image.id,
                             use: { "Collector" => "1", "Substrate" => "0" },
                             value: { "Collector" => "Scott Shapiro",
                                      "Substrate" => "wood" } })

      @obs.reload

      assert_equal("Scott Shapiro", @obs.collector)
      assert_nil(@obs.notes[:Substrate])
      assert_redirected_to(permanent_observation_path(@obs.id))
    end

    # The reviewer's edit wins over what the model read: the extract is
    # a starting point, the form is the decision.
    def test_update_saves_the_edited_value_not_the_extracted_one
      record_extract(fields: { "Collector" => "Scott Shapior" })
      login_as_site_admin

      put(:update, params: { image_id: @image.id,
                             use: { "Collector" => "1" },
                             value: { "Collector" => "Scott Shapiro" } })

      assert_equal("Scott Shapiro", @obs.reload.collector)
    end

    def test_update_without_any_ticks_changes_nothing
      record_extract(fields: { "Collector" => "Scott Shapiro" })
      was = @obs.collector
      login_as_site_admin

      put(:update, params: { image_id: @image.id })

      assert_equal_even_if_nil(was, @obs.reload.collector)
      assert_redirected_to(permanent_observation_path(@obs.id))
      extract = FieldSlipExtract.find_by(image_id: @image.id)
      assert(extract.reviewed?)
      assert_not_nil(extract.reviewed_by)
    end

    # The flag rides along as a top-level param, the same shape the
    # observation form uses for the same decision.
    def test_update_stores_a_flagged_code_as_an_inat_link
      record_extract(fields: { "Other Codes" => "386717373" })
      login_as_site_admin

      put(:update, params: { image_id: @image.id, inat: "1",
                             use: { "Other Codes" => "1" },
                             value: { "Other Codes" => "386717373" } })

      assert_equal(FieldSlipNotesBuilder.inat_link("386717373"),
                   @obs.reload.notes[:Other_Codes])
    end

    def test_update_stores_an_unflagged_code_verbatim
      record_extract(fields: { "Other Codes" => "386717373" })
      login_as_site_admin

      put(:update, params: { image_id: @image.id, inat: "0",
                             use: { "Other Codes" => "1" },
                             value: { "Other Codes" => "386717373" } })

      assert_equal("386717373", @obs.reload.notes[:Other_Codes])
    end

    # A dbg extract reviews and saves through its own field labels --
    # the name lives in "Species", the iNat id in "iNaturalist", and
    # the coordinates land as a pair.
    def test_update_applies_a_dbg_extract
      record_extract(template: "dbg",
                     fields: { "Species" => "Coprinus comatus",
                               "Latitude" => "38.8703",
                               "Longitude" => "-105.0442",
                               "iNaturalist" => "10:29 388879492" })
      before = @obs.namings.count
      login_as_site_admin

      put(:update,
          params: { image_id: @image.id, inat: "1",
                    use: { "Species" => "1", "Latitude" => "1",
                           "Longitude" => "1", "iNaturalist" => "1" },
                    value: { "Species" => "Coprinus comatus",
                             "Latitude" => "38.8703",
                             "Longitude" => "-105.0442",
                             "iNaturalist" => "10:29 388879492" } })

      @obs.reload

      assert_equal(before + 1, @obs.namings.count)
      assert_in_delta(38.8703, @obs.lat)
      assert_in_delta(-105.0442, @obs.lng)
      link = FieldSlipNotesBuilder.inat_link("388879492")

      assert_equal("#{link} (10:29)", @obs.notes[:iNaturalist])
      assert_redirected_to(permanent_observation_path(@obs.id))
    end

    def test_update_proposes_a_ticked_known_name
      record_extract(fields: { "ID" =>
                               "Coprinus comatus" })
      before = @obs.namings.count
      login_as_site_admin

      put(:update, params: { image_id: @image.id, use: { "ID" => "1" },
                             value: { "ID" => "Coprinus comatus" } })

      assert_equal(before + 1, @obs.reload.namings.count)
      assert_redirected_to(permanent_observation_path(@obs.id))
    end

    def test_update_leaves_an_unticked_name_alone
      record_extract(fields: { "ID" =>
                               "Coprinus comatus" })
      before = @obs.namings.count
      login_as_site_admin

      put(:update, params: { image_id: @image.id, use: { "ID" => "0" },
                             value: { "ID" => "Coprinus comatus" } })

      assert_equal(before, @obs.reload.namings.count)
    end

    # An unrecognized name comes back for confirmation rather than being
    # created off a machine reading.
    def test_update_asks_before_creating_an_unknown_name
      record_extract(fields: { "ID" =>
                               "Lumpy Bracket" })
      names_before = Name.count
      login_as_site_admin

      put(:update, params: { image_id: @image.id, use: { "ID" => "1" },
                             value: { "ID" => "Lumpy Bracket" } })

      assert_unprocessable
      assert_equal(names_before, Name.count)
      assert_not(FieldSlipExtract.find_by(image_id: @image.id).reviewed?)
      assert_flash_warning
      assert_select("form[data-turbo='true']")
    end

    # The other fields land on the first pass, so confirming the name
    # does not mean re-doing the rest.
    def test_update_applies_fields_even_when_the_name_needs_approval
      record_extract(fields: { "Collector" => "Scott Shapiro",
                               "ID" =>
                               "Lumpy Bracket" })
      login_as_site_admin

      put(:update, params: { image_id: @image.id,
                             use: { "Collector" => "1", "ID" => "1" },
                             value: { "Collector" => "Scott Shapiro",
                                      "ID" => "Lumpy Bracket" } })

      assert_equal("Scott Shapiro", @obs.reload.collector)
    end

    # A placeholder is no opinion, not a name to create: the save must
    # complete rather than bouncing to a confirmation page whose
    # feedback panel would render empty.
    def test_update_completes_when_the_id_is_a_placeholder
      record_extract(fields: { "ID" =>
                               "unknown" })
      login_as_site_admin

      put(:update, params: { image_id: @image.id, use: { "ID" => "1" },
                             value: { "ID" => "unknown" } })

      assert_redirected_to(permanent_observation_path(@obs.id))
    end

    def test_update_creates_the_name_once_approved
      record_extract(fields: { "ID" =>
                               "Lumpysomething bracketii" })
      names_before = Name.count
      login_as_site_admin

      put(:update, params: { image_id: @image.id, use: { "ID" => "1" },
                             value: { "ID" => "Lumpysomething bracketii" },
                             approved_name: "Lumpysomething bracketii" })

      assert_operator(Name.count, :>, names_before)
      assert_redirected_to(permanent_observation_path(@obs.id))
    end

    def test_update_without_an_extract_redirects
      login_as_site_admin

      put(:update, params: { image_id: @image.id })

      assert_redirected_to(image_path(@image.id))
    end

    # ---------- attaching the ticked code ----------

    def test_update_attaches_a_ticked_code_to_a_slipless_observation
      @obs.update!(occurrence: nil)
      record_extract(fields: { "Field Slip Code" => "OPEN-0219" })
      login_as_site_admin

      put(:update, params: { image_id: @image.id,
                             use: { "Field Slip Code" => "1" },
                             value: { "Field Slip Code" => "OPEN-0219" } })

      assert_equal("OPEN-0219", @obs.reload.field_slip.code)
      assert_includes(projects(:open_membership_project).observations.reload,
                      @obs)
    end

    # A pre-existing spare slip gets "attached", not "created".
    # Submitted lowercase to pin the canonicalization: the lookup, the
    # attach, and the flash all speak the upcased code.
    def test_update_attaching_an_existing_spare_slip_says_attached
      @obs.update!(occurrence: nil)
      FieldSlip.find_or_create_by_code("OPEN-0219", @obs.user)
      record_extract(fields: { "Field Slip Code" => "OPEN-0219" })
      login_as_site_admin

      put(:update, params: { image_id: @image.id,
                             use: { "Field Slip Code" => "1" },
                             value: { "Field Slip Code" => "open-0219" } })

      assert_equal("OPEN-0219", @obs.reload.field_slip.code)
      assert_flash([[:field_slip_attached, { code: "OPEN-0219" }],
                    :field_slip_extract_saved])
    end

    # The reviewer's edit wins here too: a misread code gets corrected
    # in the box and the corrected one attaches.
    def test_update_attaches_the_edited_code_not_the_read_one
      @obs.update!(occurrence: nil)
      record_extract(fields: { "Field Slip Code" => "OPEN-9999" })
      login_as_site_admin

      put(:update, params: { image_id: @image.id,
                             use: { "Field Slip Code" => "1" },
                             value: { "Field Slip Code" => "OPEN-0220" } })

      assert_equal("OPEN-0220", @obs.reload.field_slip.code)
    end

    # An in-use code is the "second observation of the same collection"
    # case (a recorder re-photographing an already-used slip): saving
    # the review joins the slip's occurrence, and the newly reviewed
    # observation becomes its primary.
    def test_update_with_an_in_use_code_joins_the_occurrence
      @obs.update!(occurrence: nil)
      other = observations(:coprinus_comatus_obs)
      other.update!(occurrence: nil)
      slip = FieldSlip.find_or_create_by_code("OPEN-0500", other.user)
      other.field_slip = slip
      other.save!
      record_extract(fields: { "Field Slip Code" => "OPEN-0500" })
      login_as_site_admin

      put(:update, params: { image_id: @image.id,
                             use: { "Field Slip Code" => "1" },
                             value: { "Field Slip Code" => "OPEN-0500" } })

      @obs.reload

      assert_equal(slip.reload.occurrence, @obs.occurrence)
      assert_equal(@obs.id, @obs.occurrence.primary_observation_id)
    end

    # The reviewed observation already belongs to an occurrence (e.g. a
    # reflection paired with its companion), and the slip is on another
    # one: saving the ticked code merges the two (#4214), rather than
    # doing nothing silently as it did before.
    def test_update_merges_when_the_observation_already_has_an_occurrence
      own = Occurrence.create!(user: @obs.user, primary_observation: @obs)
      @obs.update!(occurrence: own)
      other = observations(:coprinus_comatus_obs)
      other.update!(occurrence: nil)
      slip = FieldSlip.find_or_create_by_code("OPEN-0540", other.user)
      other.field_slip = slip
      other.save!
      slip_occ = slip.reload.occurrence
      record_extract(fields: { "Field Slip Code" => "OPEN-0540" })
      login_as_site_admin

      put(:update, params: { image_id: @image.id,
                             use: { "Field Slip Code" => "1" },
                             value: { "Field Slip Code" => "OPEN-0540" } })

      assert_flash_success
      assert_equal(slip_occ.id, @obs.reload.occurrence_id)
      assert_not(Occurrence.exists?(own.id))
      assert_includes(slip_occ.reload.observations, other.reload)
    end

    def test_update_warns_when_the_ticked_code_cannot_attach
      @obs.update!(occurrence: nil)
      other = observations(:coprinus_comatus_obs)
      other.update!(occurrence: nil)
      slip = FieldSlip.find_or_create_by_code("OPEN-0501", other.user)
      other.field_slip = slip
      other.save!
      record_extract(fields: { "Field Slip Code" => "OPEN-0501",
                               "Collector" => "A. Recorder" })
      login_as_site_admin

      original = Occurrence::MAX_OBSERVATIONS
      Occurrence.send(:remove_const, :MAX_OBSERVATIONS)
      Occurrence.const_set(:MAX_OBSERVATIONS, 1)

      put(:update, params: { image_id: @image.id,
                             use: { "Field Slip Code" => "1",
                                    "Collector" => "1" },
                             value: { "Field Slip Code" => "OPEN-0501",
                                      "Collector" => "A. Recorder" } })

      assert_nil(@obs.reload.occurrence)
      assert_flash_warning
      # The failed link never blocks the rest of the save.
      assert_equal("A. Recorder", @obs.collector)
    ensure
      Occurrence.send(:remove_const, :MAX_OBSERVATIONS)
      Occurrence.const_set(:MAX_OBSERVATIONS, original)
    end

    # The reported bug: the join decision at slip-attach time ran
    # against the create form's default date and locality, silently
    # keeping the observation out of its slip's project -- and the
    # review then fixed exactly those fields. Re-evaluating after the
    # apply joins the project.
    def test_update_joins_the_slips_project_once_constraints_are_met
      project = projects(:open_membership_project)
      project.update!(location: locations(:albion),
                      start_date: Date.parse("2026-07-30"),
                      end_date: Date.parse("2026-08-02"))
      project.join(@obs.user)
      @obs.update!(occurrence: nil)
      slip = FieldSlip.find_or_create_by_code("OPEN-0950", @obs.user)
      @obs.field_slip = slip
      @obs.save!

      assert(project.violates_constraints?(@obs),
             "premise: pre-review data violates the constraints")
      assert_not_includes(project.observations, @obs)

      record_extract(fields: { "Date" => "2026-08-01",
                               "Location" => locations(:albion).name })
      login_as_site_admin

      put(:update,
          params: { image_id: @image.id,
                    use: { "Date" => "1", "Location" => "1" },
                    value: { "Date" => "2026-08-01",
                             "Location" => locations(:albion).name } })

      assert_includes(project.observations.reload, @obs.reload)
      assert_flash_success
    end

    def test_update_warns_when_the_review_still_violates_constraints
      project = projects(:open_membership_project)
      project.update!(location: locations(:albion),
                      start_date: Date.parse("2026-07-30"),
                      end_date: Date.parse("2026-08-02"))
      project.join(@obs.user)
      @obs.update!(occurrence: nil)
      slip = FieldSlip.find_or_create_by_code("OPEN-0951", @obs.user)
      @obs.field_slip = slip
      @obs.save!
      record_extract(fields: { "Collector" => "A. W. Wilson" })
      login_as_site_admin

      put(:update, params: { image_id: @image.id,
                             use: { "Collector" => "1" },
                             value: { "Collector" => "A. W. Wilson" } })

      assert_not_includes(project.observations.reload, @obs.reload)
      assert_equal(project, slip.reload.project,
                   "the slip keeps its project")
      assert_flash_warning
    end

    # An observation that joined the project on pre-review data and
    # violates it once the reviewed values land stays in it, with its
    # slip: the warning asks for its location or date to be fixed.
    def test_update_keeps_obs_and_slip_when_review_data_violates
      project = projects(:open_membership_project)
      project.join(@obs.user)
      @obs.update!(occurrence: nil)
      slip = FieldSlip.find_or_create_by_code("OPEN-0952", @obs.user)
      @obs.field_slip = slip
      @obs.save!
      project.add_observation(@obs)
      project.update!(start_date: Date.parse("2026-07-30"),
                      end_date: Date.parse("2026-08-02"))
      record_extract(fields: { "Date" => "2026-07-01" })
      login_as_site_admin

      put(:update, params: { image_id: @image.id,
                             use: { "Date" => "1" },
                             value: { "Date" => "2026-07-01" } })

      @obs.reload

      assert_equal(Date.parse("2026-07-01"), @obs.when,
                   "the reviewed values still apply")
      assert_includes(project.observations.reload, @obs)
      assert_equal(project, slip.reload.project)
      assert_equal(slip, @obs.field_slip, "the slip stays attached")
      assert_flash_warning
    end

    # A spare slip (its project released by an earlier violation)
    # re-claims the prefix's project once the observation satisfies
    # the constraints.
    def test_update_restores_a_spare_slips_project_on_rejoin
      project = projects(:open_membership_project)
      project.update!(location: locations(:albion))
      project.join(@obs.user)
      @obs.update!(occurrence: nil)
      slip = FieldSlip.find_or_create_by_code("OPEN-0953", @obs.user)
      slip.update!(project: nil)
      @obs.field_slip = slip
      @obs.save!
      record_extract(fields: { "Location" => locations(:albion).name })
      login_as_site_admin

      put(:update, params: { image_id: @image.id,
                             use: { "Location" => "1" },
                             value: { "Location" => locations(:albion).name } })

      @obs.reload

      assert_includes(project.observations.reload, @obs)
      assert_equal(project, slip.reload.project,
                   "the slip re-claims the prefix's project")
    end

    # A violation in an occurrence with siblings leaves the
    # observation in the occurrence and the project.
    def test_update_keeps_a_shared_occurrence_on_violation
      project = projects(:open_membership_project)
      project.join(@obs.user)
      other = observations(:coprinus_comatus_obs)
      other.update!(occurrence: nil)
      slip = FieldSlip.find_or_create_by_code("OPEN-0954", other.user)
      other.field_slip = slip
      other.save!
      @obs.update!(occurrence: nil)
      @obs.field_slip = slip
      @obs.save!
      occurrence = slip.reload.occurrence
      occurrence.update!(primary_observation_id: @obs.id)
      project.add_observation(@obs)
      project.update!(start_date: Date.parse("2026-07-30"),
                      end_date: Date.parse("2026-08-02"))
      record_extract(fields: { "Date" => "2026-07-01" })
      login_as_site_admin

      put(:update, params: { image_id: @image.id,
                             use: { "Date" => "1" },
                             value: { "Date" => "2026-07-01" } })

      @obs.reload

      assert_equal(Date.parse("2026-07-01"), @obs.when,
                   "the reviewed values still apply")
      assert_equal(occurrence, @obs.occurrence)
      assert_includes(project.observations.reload, @obs)
      assert_equal(@obs.id, occurrence.reload.primary_observation_id)
      assert_equal(slip, @obs.field_slip)
      assert_flash_warning
    end

    # A slip locality MO does not know keeps a Location that fits the
    # slip's project, rather than leaving the observation outside it.
    def test_update_keeps_a_fitting_location_for_an_unknown_place
      project, slip = located_slip_project("OPEN-0955")
      @obs.update!(location: locations(:albion),
                   where: locations(:albion).name)
      project.add_observation(@obs)
      record_extract(fields: { "Location" => "Old Forge Rd." })
      login_as_site_admin

      put(:update, params: { image_id: @image.id,
                             use: { "Location" => "1" },
                             value: { "Location" => "Old Forge Rd." } })

      @obs.reload

      assert_equal(locations(:albion), @obs.location)
      assert_equal(locations(:albion).name, @obs.where)
      assert_includes(project.observations.reload, @obs)
      assert_equal(slip, @obs.field_slip)
      assert_flash_warning
    end

    # With no fitting Location of its own, the observation takes one
    # from its occurrence.
    def test_update_takes_the_occurrence_location_for_an_unknown_place
      _, slip = located_slip_project("OPEN-0956")
      other = observations(:coprinus_comatus_obs)
      other.update!(occurrence: nil, location: locations(:albion),
                    where: locations(:albion).name)
      other.field_slip = slip
      other.save!
      @obs.update!(occurrence: nil, location: locations(:burbank),
                   where: locations(:burbank).name)
      @obs.field_slip = slip
      @obs.save!
      record_extract(fields: { "Location" => "Old Forge Rd." })
      login_as_site_admin

      put(:update, params: { image_id: @image.id,
                             use: { "Location" => "1" },
                             value: { "Location" => "Old Forge Rd." } })

      assert_equal(locations(:albion), @obs.reload.location)
      assert_equal(slip.reload.occurrence, @obs.occurrence)
      assert_flash_warning
    end

    def test_update_never_moves_a_linked_observation
      slip = FieldSlip.find_or_create_by_code("OPEN-0800", @obs.user)
      @obs.update!(occurrence: nil)
      @obs.field_slip = slip
      @obs.save!
      record_extract(fields: { "Field Slip Code" => "OPEN-0219" })
      login_as_site_admin

      put(:update, params: { image_id: @image.id,
                             use: { "Field Slip Code" => "1" },
                             value: { "Field Slip Code" => "OPEN-0219" } })

      assert_equal("OPEN-0800", @obs.reload.field_slip.code)
    end
  end
end
