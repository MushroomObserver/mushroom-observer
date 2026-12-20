# frozen_string_literal: true

require("test_helper")

class LinkInatCitationsJobTest < ActiveJob::TestCase
  def setup
    @native = observations(:coprinus_comatus_obs)
    @native.update_column(:occurrence_id, nil)
    @native.update!(field_slip: FieldSlip.find_or_create_by_code(
      "OPEN-0970", @native.user
    ))
  end

  def test_links_a_copy_and_imports_a_number_with_none
    copy = observations(:minimal_unknown_obs)
    copy.update_column(:occurrence_id, nil)
    copy.update!(reflected_at: Time.zone.now)
    ExternalLink.create!(user: copy.user, target: copy,
                         external_site: external_sites(:inaturalist),
                         external_id: "387314240", relationship: :import)
    @native.update!(notes: { Other: "iNat 387314240, iNat 388000001" })

    imported = nil
    Inat::CitedImport.stub(:run, ->(_native, ids) { imported = ids }) do
      LinkInatCitationsJob.perform_now(@native.id)
    end

    assert_equal(@native.reload.occurrence, copy.reload.occurrence)
    assert_equal(["388000001"], imported)
  end

  def test_nothing_to_import_and_a_vanished_observation
    Inat::CitedImport.stub(:run, ->(*) { flunk("imported") }) do
      LinkInatCitationsJob.perform_now(@native.id)
      LinkInatCitationsJob.perform_now(-1)
    end

    assert_nil(@native.reload.occurrence.observations.find_by(
                 Observation[:id].not_eq(@native.id)
               ))
  end

  def test_saving_a_cited_number_queues_the_job
    assert_enqueued_with(job: LinkInatCitationsJob, args: [@native.id]) do
      @native.update!(notes: { Other_Codes: "iNat 387314240" })
    end
  end

  # The slip written onto an Occurrence that had none leaves the
  # Observation's occurrence_id as it was.
  def test_a_slip_on_an_existing_occurrence_queues_the_job
    native = observations(:detailed_unknown_obs)
    native.update_column(:occurrence_id, nil)
    native.update!(notes: { Other_Codes: "iNat 387314240" })
    occurrence = Occurrence.create!(user: native.user,
                                    primary_observation: native)
    native.update!(occurrence: occurrence)

    assert_enqueued_with(job: LinkInatCitationsJob, args: [native.id]) do
      native.update!(field_slip: FieldSlip.find_or_create_by_code(
        "OPEN-0971", native.user
      ))
    end
    assert_equal(occurrence.id, native.reload.occurrence_id)
  end

  def test_other_saves_queue_nothing
    assert_no_enqueued_jobs(only: LinkInatCitationsJob) do
      @native.update!(notes: { Other: "no number here" })
      @native.update!(text_name: "Coprinus")
    end

    copy = observations(:minimal_unknown_obs)
    copy.update!(reflected_at: Time.zone.now)
    assert_no_enqueued_jobs(only: LinkInatCitationsJob) do
      copy.update!(notes: { Other: "iNat 387314240" })
    end
  end
end
