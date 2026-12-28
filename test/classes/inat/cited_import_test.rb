# frozen_string_literal: true

require("test_helper")

class Inat::CitedImportTest < UnitTestCase
  include Inat::Constants

  def setup
    @project = projects(:open_membership_project)
    @native = observations(:coprinus_comatus_obs)
    @native.update_column(:occurrence_id, nil)
    @native.update!(
      field_slip: FieldSlip.find_or_create_by_code("OPEN-0960", @native.user),
      when: Date.new(2026, 7, 30), lat: 39.84, lng: -77.23
    )
  end

  def test_imports_the_records_seen_near_the_foray_observation
    stub_inat([record(1), record(2, iconic: "Aves"),
               record(3, observed: "2026-07-20"),
               record(4, lat: 43.08, lng: -79.09),
               record(5, lat: nil, lng: nil)])

    import = nil
    ran = nil
    with_credential do
      InatImportJob.stub(:perform_now, ->(rec, **) { ran = rec }) do
        import = Inat::CitedImport.run(@native, %w[1 2 3 4 5])
      end
    end

    assert_equal(import, ran)
    assert_equal("1,5", import.inat_ids)
    assert_equal(@project, import.project)
    assert_equal(users(:importer), import.user)
    assert_empty(InatImport.automatic_for(@project.id))
    assert_equal({ "2" => "not_a_fungus", "3" => "seen_too_far_apart_in_time",
                   "4" => "seen_too_far_away" },
                 FieldSlipReviewItem.where(observation: @native,
                                           kind: "citation").
                 to_h { |item| [item.code, item.reason] })
    assert(FieldSlipReviewItem.where(project: @project).exists?)
  end

  # A dry run says why, and writes nothing.
  def test_check_gives_reasons_without_recording_them
    stub_inat([record(1, iconic: nil)])

    importer = Inat::CitedImport.new({ @native => %w[1 2] })

    assert_empty(importer.check)
    assert_equal({ "1" => :no_taxon, "2" => :not_on_inat },
                 importer.rejections_for(@native))
    assert_equal(0, FieldSlipReviewItem.count)
  end

  def test_check_says_what_would_be_imported_without_importing
    stub_inat([record(1), record(2, observed: "2026-08-10")])

    InatImportJob.stub(:perform_now, ->(*) { flunk("imported") }) do
      assert_equal(["1"], Inat::CitedImport.new({ @native => %w[1 2] }).check)
    end
  end

  def test_nothing_qualifying_imports_nothing
    stub_inat([record(1, iconic: "Plantae")])

    assert_no_difference("InatImport.count") do
      with_credential { Inat::CitedImport.run(@native, %w[1]) }
    end
  end

  def test_an_unreachable_inat_imports_nothing
    stub_request(:get, "#{API_BASE}/observations").
      with(query: hash_including({})).to_timeout

    assert_nil(with_credential { Inat::CitedImport.run(@native, %w[1]) })
  end

  def test_a_native_on_a_location_alone_is_placed_at_its_center
    @native.update!(lat: nil, lng: nil, location: locations(:burbank))
    stub_inat([record(1, lat: -33.0, lng: 151.0)])

    assert_empty(Inat::CitedImport.new({ @native => %w[1] }).check)
  end

  def test_no_slip_project_or_unusable_credential_imports_nothing
    stub_inat([record(1)])
    unusable = Inat::ServiceCredential::Credential.new(api_token: nil,
                                                       problem: "none")
    Inat::ServiceCredential.stub(:mint, unusable) do
      assert_nil(Inat::CitedImport.run(@native, %w[1]))
    end

    @native.occurrence.field_slip.update_column(:project_id, nil)
    assert_nil(Inat::CitedImport.run(@native.reload, %w[1]))
    assert_empty(Inat::CitedImport.new({ @native => %w[1] }).check)
  end

  # Each record is held against the Observation that cites it, and a
  # long list goes to iNat a page at a time, one import for the lot.
  def test_one_import_for_many_foray_observations
    other = observations(:detailed_unknown_obs)
    other.update_column(:occurrence_id, nil)
    other.update!(
      field_slip: FieldSlip.find_or_create_by_code("OPEN-0961", other.user),
      when: Date.new(2026, 9, 10), lat: 44.0, lng: -72.0
    )
    stub_inat([record(1), record(2), record(3, observed: "2026-09-11",
                                               lat: 44.1, lng: -72.1)])
    importer = Inat::CitedImport.new({ @native => %w[1 2], other => %w[3 2] },
                                     per_request: 2)

    import = nil
    with_credential do
      InatImportJob.stub(:perform_now, nil) do
        importer.stub(:sleep, nil) do
          import = importer.run
        end
      end
    end

    assert_equal("1,2,3", import.inat_ids)
    assert_equal(%w[1 2], importer.matching_for(@native))
    assert_equal(%w[3], importer.matching_for(other))
    assert_equal({ "2" => :seen_too_far_apart_in_time },
                 importer.rejections_for(other))
    assert_equal(%w[2], FieldSlipReviewItem.where(observation: other).
                        pluck(:code))
    assert_requested(:get, "#{API_BASE}/observations",
                     query: hash_including({}), times: 2)
  end

  private

  # iconic: nil gives a record with no taxon.
  def record(id, iconic: "Fungi", observed: "2026-07-31", lat: 39.9,
             lng: -77.3)
    date = Date.parse(observed)
    { id: id, observed_on_details: { year: date.year, month: date.month,
                                     day: date.day },
      location: lat ? "#{lat},#{lng}" : nil, taxon: taxon(iconic) }
  end

  def taxon(iconic)
    return unless iconic

    { id: 47_170, name: "Fungi", rank: "kingdom", iconic_taxon_name: iconic,
      ancestor_ids: [48_460, iconic == "Fungi" ? 47_170 : 3] }
  end

  def stub_inat(results)
    stub_request(:get, "#{API_BASE}/observations").
      with(query: hash_including({})).
      to_return(status: 200, body: { results: results }.to_json)
  end

  def with_credential(&block)
    credential = Inat::ServiceCredential::Credential.new(api_token: "jwt",
                                                         problem: nil)
    Inat::ServiceCredential.stub(:mint, credential, &block)
  end
end
