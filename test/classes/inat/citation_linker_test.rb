# frozen_string_literal: true

require("test_helper")

class Inat::CitationLinkerTest < UnitTestCase
  INAT_ID = "387314240"

  def setup
    @project = projects(:open_membership_project)
    @native = observations(:coprinus_comatus_obs)
    @native.update_column(:occurrence_id, nil)
    @native.update!(field_slip: FieldSlip.find_or_create_by_code(
      "OPEN-0950", @native.user
    ))
    @native.update!(notes: { Other_Codes: "iNat #{INAT_ID}" })
    @copy = import_copy(:minimal_unknown_obs, INAT_ID)
  end

  def test_cited_ids
    notes = { Other: "iNat 387314240, see also " \
                     "https://www.inaturalist.org/observations/38800001" }

    assert_equal(%w[387314240 38800001],
                 Inat::CitationLinker.cited_ids(notes))
    assert_not(Inat::CitationLinker.cites?({ Other: "Photo 3873" }))
  end

  # The note a slip read leaves records the number as written.
  def test_a_number_written_in_groups_is_one_number
    notes = { Other_Codes: "\"iNat 387345385 (slip: INat 387345 385)\":" \
                           "https://www.inaturalist.org/observations/" \
                           "387345385 (slip: INat 387345 385)" }

    assert_equal(%w[387345385], Inat::CitationLinker.cited_ids(notes))
    assert_equal(%w[387345385 386902975],
                 Inat::CitationLinker.cited_ids(
                   { Other: "iNat 387-345-385\niNat 386902975" }
                 ))
  end

  def test_plan_writes_nothing
    outcomes = linker.plan

    assert_equal([[INAT_ID, :linkable, @copy.id]], rows(outcomes))
    assert_nil(@copy.reload.occurrence_id)
  end

  def test_links_the_copy_into_the_slips_occurrence_and_project
    outcomes = linker.link!

    assert_equal([[INAT_ID, :linked, @copy.id]], rows(outcomes))
    occurrence = @native.reload.occurrence
    assert_equal(occurrence, @copy.reload.occurrence)
    assert_equal(@native.id, occurrence.primary_observation_id)
    assert_shared_consensus(occurrence)
    assert_includes(@project.observations.reload, @copy)
    assert_equal([[INAT_ID, :already_linked, @copy.id]], rows(linker.plan))
  end

  def test_merges_a_slipless_occurrence_the_copy_was_in
    other = observations(:detailed_unknown_obs)
    other.update_column(:occurrence_id, nil)
    shared = Occurrence.create!(user: @copy.user, primary_observation: other)
    other.update!(occurrence: shared)
    @copy.update!(occurrence: shared)

    linker.link!

    assert_equal(@native.reload.occurrence, other.reload.occurrence)
    assert_equal(@native.occurrence, @copy.reload.occurrence)
    assert_shared_consensus(@native.occurrence)
  end

  def test_a_copy_holding_another_slip_is_left_for_review
    @copy.field_slip = FieldSlip.find_or_create_by_code("OPEN-0951",
                                                        @copy.user)
    @copy.save!

    assert_equal([[INAT_ID, :other_slip, @copy.id]], rows(linker.link!))
    assert_not_equal(@native.reload.occurrence, @copy.reload.occurrence)
    item = FieldSlipReviewItem.find_by(observation: @native, code: INAT_ID)
    assert_equal(%w[citation other_slip], [item.kind, item.reason])
    assert_equal(@native.occurrence.field_slip.project, item.project)
  end

  def test_a_full_occurrence_is_not_overfilled
    stub_const_max(1) do
      assert_equal([[INAT_ID, :occurrence_full, @copy.id]], rows(linker.plan))
    end
  end

  def test_numbers_without_a_copy_and_of_the_wrong_length
    @native.update!(notes: { Other_Codes: "iNat 388000001, iNat 3873452" })

    assert_equal([["388000001", :no_import_copy, nil],
                  ["3873452", :implausible, nil]], rows(linker.plan))
    assert_equal(0, FieldSlipReviewItem.count)

    linker.link!
    assert_equal(["3873452"],
                 FieldSlipReviewItem.where(observation: @native).pluck(:code))
  end

  def test_acts_only_for_a_foray_observation_holding_a_slip
    @native.update!(reflected_at: Time.zone.now)
    assert_empty(linker.link!)

    @native.update!(reflected_at: nil, occurrence: nil)
    assert_empty(Inat::CitationLinker.new(@native.reload).plan)
  end

  def test_a_constraint_violation_joins_and_shows_as_one
    @copy.update!(when: Date.new(1990, 1, 1))
    @project.update!(start_date: Date.new(2000, 1, 1),
                     end_date: Date.new(2100, 1, 1))
    linker.link!

    assert_equal(@native.reload.occurrence, @copy.reload.occurrence)
    assert_includes(@project.observations.reload, @copy)
    assert(@project.violates_constraints?(@copy))
  end

  private

  def linker = Inat::CitationLinker.new(@native.reload)

  def rows(outcomes)
    outcomes.map { |o| [o.inat_id, o.status, o.reflection_id] }
  end

  def import_copy(fixture, inat_id)
    obs = observations(fixture)
    obs.update_column(:occurrence_id, nil)
    obs.update!(reflected_at: Time.zone.now)
    ExternalLink.create!(user: obs.user, target: obs,
                         external_site: external_sites(:inaturalist),
                         external_id: inat_id, relationship: :import)
    obs
  end

  def stub_const_max(value)
    original = Occurrence::MAX_OBSERVATIONS
    Occurrence.send(:remove_const, :MAX_OBSERVATIONS)
    Occurrence.const_set(:MAX_OBSERVATIONS, value)
    yield
  ensure
    Occurrence.send(:remove_const, :MAX_OBSERVATIONS)
    Occurrence.const_set(:MAX_OBSERVATIONS, original)
  end
end
