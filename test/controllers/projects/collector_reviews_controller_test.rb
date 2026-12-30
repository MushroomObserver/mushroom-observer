# frozen_string_literal: true

require("test_helper")

module Projects
  class CollectorReviewsControllerTest < FunctionalTestCase
    def setup
      super
      @project = projects(:falmouth_2023_09_project)
      @obs = @project.observations.order(:id).to_a
      @andrew = participants(:karwowski_participant)
      Observation::ParticipantSync.new(@obs[3]).assign!([@andrew])
      @obs[2].update_columns(collector: nil, collector_user_id: nil)
      set_collector(@obs[0], "Andy Karwowsky")
      set_collector(@obs[1], "Beth and Andrew Karwowski")
    end

    def test_show_for_admins_only
      login("rolf")
      get(:show, params: { project_id: @project.id })
      assert_redirected_to(project_path(@project.id))
    end

    def test_show_a_cluster
      login("dick")
      get(:show, params: { project_id: @project.id })

      assert_response(:success)
      assert_select("#collector_review_candidate a[href='" \
                    "#{participant_path(@andrew.id)}']")
      assert_select("#collector_review_entries " \
                    "input[type='checkbox'][name='attach[texts][]']" \
                    "[value='Andy Karwowsky'][checked]")
      assert_select("input[name='attach[all][]'][value='Andy Karwowsky']")
      assert_select("#collector_review_entries a[href='" \
                    "#{observations_path(id_in_set: [@obs[0].id])}']",
                    text: "1")
      assert_select("input[name='attach[candidate]'][value='p#{@andrew.id}']")
      assert_select("button[name='attach[use]']",
                    text: :collector_review_attach.l(name: @andrew.name))
      assert_select("input[name='attach[name]'][value='Andy Karwowsky']")
      assert_select("#collector_review_entries td",
                    text: "Beth and Andrew Karwowski", count: 0)
      assert_select("textarea[name='split_text[names]']", count: 0)
    end

    # A string naming several people comes last, alone, to be split.
    def test_show_a_string_naming_several_people
      last = Project::CollectorReview.new(@project).size - 1
      login("dick")
      get(:show, params: { project_id: @project.id, n: last })

      assert_select("#collector_review_entries td",
                    text: "Beth and Andrew Karwowski")
      assert_select("#collector_review_entries input[type='checkbox']",
                    count: 0)
      assert_select("#collector_review_candidate", count: 0)
      assert_select("form[action='" \
                    "#{split_project_collector_review_path(
                      project_id: @project.id
                    )}'] textarea[name='split_text[names]']",
                    text: "Beth Karwowski\nAndrew Karwowski")
    end

    # A slip read is named by its slip's code, or by its Observation
    # when there is no Field Slip.
    def test_show_links_slip_reads
      unslipped = add_slip_read(@obs[0], images(:turned_over_image))
      slipped = add_slip_read(@obs[1], images(:in_situ_image))
      set_collector(@obs[1], "Andy Karwowsky")
      slip = FieldSlip.create!(project: @project, code: "TEST-0042",
                               user: dick)
      @obs[1].update!(field_slip: slip)
      login("dick")
      get(:show, params: { project_id: @project.id })

      assert_select("#collector_review_entries a[href='" \
                    "#{edit_image_field_slip_extract_path(unslipped.id)}']" \
                    "[target='_blank']",
                    text: :collector_review_slip.l(id: @obs[0].id))
      assert_select("#collector_review_entries a[href='" \
                    "#{edit_image_field_slip_extract_path(slipped.id)}']",
                    text: "TEST-0042")
    end

    def test_show_with_nothing_to_review
      set_collector(@obs[0], nil)
      set_collector(@obs[1], nil)
      login("dick")
      get(:show, params: { project_id: @project.id })

      assert_select("#collector_review_none")
    end

    def test_attach_to_the_suggested_participant
      set_collector(@obs[2], "Andrew Karwowski Jr")
      login("dick")
      post(:create, params: { project_id: @project.id, n: "0", attach: {
             texts: ["Andy Karwowsky"], candidate: "p#{@andrew.id}",
             all: ["Andy Karwowsky", "Andrew Karwowski Jr"], use: "Add"
           } })

      assert_redirected_to(project_collector_review_path(
                             project_id: @project.id, n: "0"
                           ))
      page = Project::CollectorReview.new(@project).
             page_of("Andrew Karwowski Jr")
      assert_not_nil(page, "The unchecked name should come back for review")
      assert_includes(get_last_flash, :collector_review_kept_apart.l(
                                        name: @andrew.name,
                                        texts: :collector_review_page.l(
                                          text: "Andrew Karwowski Jr", page:
                                        )
                                      ))
      assert_flash_success
      assert_equal("Andrew Karwowski", @obs[0].reload.collector)
      assert(ParticipantDistinction.pairs_among(
        ["Andrew Karwowski Jr", @andrew.name]
      ).any?, "An unchecked name should be kept apart")
    end

    def test_attach_to_a_new_participant
      login("dick")
      post(:create, params: { project_id: @project.id, attach: {
             texts: ["Andy Karwowsky"], candidate: "p#{@andrew.id}",
             name: "Andrzej Karwowsky", new: "Create"
           } })

      created = Participant.find_by(name: "Andrzej Karwowsky")
      assert_not_nil(created, "Cannot find the new Participant")
      assert_equal([created], @obs[0].reload.participants.to_a)
    end

    def test_attach_warns_of_kept_spellings
      other = Participant.create!(name: "Someone Else")
      set_collector(@obs[0], "A. Karwowski")
      login("dick")
      post(:create, params: { project_id: @project.id, attach: {
             texts: ["A. Karwowski"], candidate: "p#{other.id}", use: "x"
           } })

      assert_flash_warning
    end

    def test_attach_needs_texts_and_a_participant
      login("dick")
      post(:create, params: { project_id: @project.id,
                              attach: { candidate: "p#{@andrew.id}" } })
      assert_flash_error

      post(:create, params: { project_id: @project.id,
                              attach: { texts: ["Andy Karwowsky"],
                                        candidate: "" } })
      assert_flash_error
      assert_equal("Andy Karwowsky", @obs[0].reload.collector)
    end

    def test_split
      login("dick")
      post(:split, params: { project_id: @project.id, split_text: {
             text: "Beth and Andrew Karwowski",
             names: "Beth Karwowski\nAndrew Karwowski"
           } })

      assert_redirected_to(project_collector_review_path(
                             project_id: @project.id
                           ))
      assert_equal("Beth Karwowski, Andrew Karwowski",
                   @obs[1].reload.collector)
    end

    def test_split_needs_two_names
      login("dick")
      post(:split, params: { project_id: @project.id, split_text: {
             text: "Beth and Andrew Karwowski", names: "Beth Karwowski"
           } })

      assert_flash_error
      assert_empty(@obs[1].reload.participants)
    end

    private

    def add_slip_read(obs, image)
      obs.images << image unless obs.images.include?(image)
      FieldSlipExtract.create!(image:, user: dick, status: "complete",
                               provider: "gemini", model: "test")
      image
    end

    def set_collector(obs, text)
      obs.update_columns(collector: text, collector_user_id: nil)
      ObservationParticipant.where(observation: obs).delete_all
    end
  end
end
