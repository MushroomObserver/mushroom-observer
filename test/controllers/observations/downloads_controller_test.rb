# frozen_string_literal: true

require("test_helper")

module Observations
  class DownloadsControllerTest < FunctionalTestCase
    # A direct visit with a recognized filter param (here by_user:)
    # must build a query from it, not silently reuse whatever's
    # already stored in session from browsing the index unfiltered.
    def test_new_with_filter_param_overrides_stored_query
      Query.lookup_and_save(:Observation)

      login(:rolf)
      get(:new, params: { by_user: mary.id })

      assert_response(:success)
      query = @controller.instance_variable_get(:@query)
      assert_equal([mary.id], query.params[:by_users])
    end

    def test_new
      query = Query.lookup_and_save(:Observation, by_users: mary.id)
      assert(query.num_results > 1, "Test needs query with multiple results")

      login(:rolf)
      get(:new, params: { q: @controller.q_param(query) })

      assert_no_flash
      assert_response(:success)
      # The query filter caption, like on the Observations index.
      assert_select("#index_bar")
      # Permanently exempt -- see .claude/rules/turbo_submit_forms.md.
      assert_select("form[data-turbo='false']")
      assert_select(
        "input[type=radio][id=download_format_mycoportal]", false,
        "Missing a MyCoPortal radio button"
      )
      assert_select(
        "input[type=radio]" \
        "[id=download_format_mycoportal_image_list]", false,
        "Missing a MyCoPortal Images radio button"
      )
    end

    # Regression: the page showed no project banner even when the
    # query was scoped to one project -- derive_ivar_from_query needs
    # to run before the view renders. Also checks the Observations
    # tab and the Download observation sub-tab both highlight --
    # ProjectNavs derives both from controller_path, not from a
    # per-controller active_project_tab override.
    def test_new_with_project_query_shows_project_banner
      project = projects(:open_membership_project)
      query = Query.lookup_and_save(:Observation, projects: project)

      login(:rolf)
      get(:new, params: { q: @controller.q_param(query) })

      assert_response(:success)
      assert_select("#project_banner")
      assert_select(
        "#project_tabs a.nav-link.active[href='#{observations_path(
          project: project.id, by: "thumbnail_quality"
        )}']"
      )
      assert_select(
        "#project_observation_subtabs a.nav-link.active" \
        "[href^='#{new_observations_download_path}']"
      )
    end

    def test_new_admin
      query = Query.lookup_and_save(:Observation, by_users: mary.id)
      assert(query.num_results > 1, "Test needs query with multiple results")

      login(:rolf)
      make_admin("rolf")
      get(:new, params: { q: @controller.q_param(query) })

      assert_no_flash
      assert_response(:success)
      assert_select(
        "input[type=radio][id=download_format_mycoportal]", true,
        "Missing a MyCoPortal radio button"
      )
      assert_select(
        "input[type=radio]" \
        "[id=download_format_mycoportal_image_list]", true,
        "Missing a MyCoPortal Images radio button"
      )
    end

    # `params[:by]` reaches `find_or_create_query` unguarded (no
    # `order_by_or_flash_if_unknown` check, unlike a controller's own
    # sorted_index) -- an invalid value must still fall back to the
    # model's default_order rather than silently sorting by id: :desc.
    def test_new_invalid_by_falls_back_to_default_order
      login(:rolf)
      get(:new, params: { by: "totally_bogus_sort_key" })

      assert_response(:success)
      query = @controller.instance_variable_get(:@query)
      assert_nil(
        query.params[:order_by],
        "Invalid `by` should be cleared, not passed through to Query"
      )
      assert_equal(Query::Observations.default_order, query.default_order)
    end

    def test_download_observation_index
      obs = Observation.reorder(id: :asc).where(user: mary)
      assert(obs.length >= 4)
      query = Query.lookup_and_save(:Observation, by_users: mary.id)

      # Add herbarium_record to fourth obs for testing purposes.
      login("mary")
      fourth = obs.fourth
      fourth.herbarium_records << HerbariumRecord.create!(
        herbarium: herbaria(:nybg_herbarium),
        user: mary,
        initial_det: fourth.name.text_name,
        accession_number: "Mary #1234"
      )

      q = @controller.q_param(query)
      get(:new, params: { q: })
      assert_no_flash
      assert_response(:success)
      assert_select("form[action*='#{query_string(q)}']")

      post(
        :create,
        params: {
          q:,
          download: { format: :raw, encoding: "UTF-8" },
          commit: "Cancel"
        }
      )
      assert_no_flash
      # assert_redirected_to(action: :index)
      assert_redirected_to(%r{/observations})

      post(
        :create,
        params: {
          q:,
          download: { format: :raw, encoding: "UTF-8" },
          commit: "Download"
        }
      )
      rows = @response.body.split("\n")
      ids = rows.map { |s| s.sub(/,.*/, "") }
      expected = %w[observation_id] + obs.map { |o| o.id.to_s }
      last_expected_index = expected.length - 1

      assert_no_flash
      assert_response(:success)
      assert_equal(expected, ids[0..last_expected_index],
                   "Exported 1st column incorrect")
      o = obs.last
      nm = o.name
      l = o.location
      country = l.name.split(", ")[-1]
      state =   l.name.split(", ")[-2]
      city =    l.name.split(", ")[-3]
      labels =  o.try(:herbarium_records).map(&:herbarium_label).join(", ")
      cns = o.collection_numbers.map do |cn|
        "#{cn.id}\t#{cn.name}\t#{cn.number}"
      end
      cn_str = cns.join("\n")

      # Hard coded values below come from the actual
      # part of a test failure message.
      # If fixtures change, these may also need to be changed.
      expected = "#{o.id},#{mary.id},mary,Mary Newbie,#{o.when}," \
        ",X,\"#{labels}\",\"#{cn_str}\"," \
        "#{nm.id},#{nm.text_name},#{nm.author},#{nm.rank},0.0," \
        "#{l.id},#{country},#{state},,#{city}," \
        ",,,34.22,34.15,-118.29,-118.37," \
        "#{l.high.to_f.round},#{l.low.to_f.round}," \
        "#{"X" if o.is_collection_location},#{o.thumb_image_id}," \
        "#{o.notes[Observation.other_notes_key]}," \
        "#{MO.http_domain}/obs/#{o.id}"

      assert(response.body.include?(expected))

      post(
        :create,
        params: {
          q:,
          download: { format: "raw", encoding: "ASCII" },
          commit: "Download"
        }
      )
      assert_no_flash
      assert_response(:success)

      post(
        :create,
        params: {
          q:,
          download: { format: "raw", encoding: "UTF-16" },
          commit: "Download"
        }
      )
      assert_no_flash
      assert_response(:success)

      post(
        :create,
        params: {
          q:,
          download: { format: "adolf", encoding: "UTF-8" },
          commit: "Download"
        }
      )
      assert_no_flash
      assert_response(:success)

      post(
        :create,
        params: {
          q:,
          download: { format: "dwca", encoding: "UTF-8" },
          commit: "Download"
        }
      )
      assert_no_flash
      assert_response(:success)

      post(
        :create,
        params: {
          q:,
          download: { format: "symbiota", encoding: "UTF-8" },
          commit: "Download"
        }
      )
      assert_no_flash
      assert_response(:success)

      post(
        :create,
        params: {
          q:,
          download: { format: "fundis", encoding: "UTF-8" },
          commit: "Download"
        }
      )
      assert_no_flash
      assert_response(:success)

      post(
        :create,
        params: {
          q:,
          download: { format: "mycoportal", encoding: "UTF-8" },
          commit: "Download"
        }
      )
      assert_no_flash
      assert_response(:success)

      # Regression: an invalid format falls back to the default ("raw")
      # instead of raising -- unvalidated params shouldn't be able to
      # 500 this action.
      post(
        :create,
        params: {
          q:,
          download: { format: "nonexistent" },
          commit: "Download"
        }
      )
      assert_no_flash
      assert_response(:success)
    end

    def test_download_too_many_observations
      query = Query.lookup_and_save(:Observation)
      login("mary")

      MO.stub(:max_downloads, Observation.count - 1) do
        get(:new, params: { q: @controller.q_param(query) })
      end

      assert_redirected_to(observations_path)
      assert_flash_error
    end

    def test_download_too_many_observations_reasonable_query
      query = Query.lookup_and_save(
        :Observation, locations: { lookup: locations(:albion) }
      )
      login("mary")

      MO.stub(:max_downloads, Observation.count - 1) do
        get(:new, params: { q: @controller.q_param(query) })
      end

      assert_response(:success)
    end

    def test_download_too_many_observations_admin
      query = Query.lookup_and_save(:Observation)
      login("mary")
      make_admin("mary")

      MO.stub(:max_downloads, Observation.count - 1) do
        get(:new, params: { q: @controller.q_param(query) })
      end

      assert_response(:success)
    end

    def test_print_labels
      login
      query = Query.lookup_and_save(:Observation, by_users: mary.id)
      assert_operator(query.num_results, :>=, 4)
      get(:print_labels, params: { q: query.id.alphabetize })
      assert_pdf(@response)

      # Alternative entry point.
      post(
        :create,
        params: {
          q: @controller.q_param(query),
          commit: "Print Labels"
        }
      )
      assert_pdf(@response)
    end

    def rtf_user(user)
      user.label_format = "rtf"
      user.save
      user
    end

    def test_print_rtf_labels
      user = rtf_user(rolf)
      login(user.login)
      query = Query.lookup_and_save(:Observation, by_users: mary.id)
      assert_operator(query.num_results, :>=, 4)
      get(:print_labels, params: { q: query.id.alphabetize })
      # \pard is paragraph command in rtf, one paragraph per result
      assert_equal(query.num_results, @response.body.scan("\\pard").size)
      # RTF (not HTML) — use string search rather than assert_select
      # rubocop:disable MO/NoFullHtmlAssertion
      assert_includes(@response.body, "314159") # fundis id
      assert_includes(@response.body, "Mary Newbie 174") # collection number
      # rubocop:enable MO/NoFullHtmlAssertion

      # Alternative entry point.
      post(
        :create,
        params: {
          q: @controller.q_param(query),
          commit: "Print Labels"
        }
      )
      assert_equal(query.num_results, @response.body.scan("\\pard").size)
    end

    def assert_pdf(response)
      assert_equal("application/pdf", response.content_type)
      pdf_content = response.body.force_encoding("ASCII-8BIT")
      assert(pdf_content.start_with?("%PDF-"), "Should generate valid PDF")
      assert(pdf_content.include?("%%EOF"), "Should have valid PDF ending")
    end

    def test_project_labels
      login("roy")
      query = Query.lookup_and_save(
        :Observation, projects: projects(:open_membership_project)
      )
      get(:print_labels, params: { q: query.id.alphabetize })
      assert_pdf(@response)
    end

    def test_project_labels_rtf
      user = rtf_user(roy)
      login(user.login)
      query = Query.lookup_and_save(
        :Observation, projects: projects(:open_membership_project)
      )
      get(:print_labels, params: { q: query.id.alphabetize })
      trusted_hidden = observations(:trusted_hidden)
      untrusted_hidden = observations(:untrusted_hidden)
      # RTF (not HTML) — use string search rather than assert_select
      # rubocop:disable-next MO/NoFullHtmlAssertion
      assert_includes(@response.body, trusted_hidden.lat.to_s)
      assert_not_includes(@response.body, untrusted_hidden.lat.to_s)
    end

    # Print labels for all observations just to be sure all cases (more or less)
    # are tested and at least not crashing.
    def test_print_labels_all
      login
      query = Query.lookup_and_save(:Observation)
      get(:print_labels, params: { q: @controller.q_param(query) })
    end

    def test_print_labels_all_rtf
      user = rtf_user(rolf)
      login(user.login)
      query = Query.lookup_and_save(:Observation)
      get(:print_labels, params: { q: @controller.q_param(query) })
    end

    def test_print_labels_query_nil
      login
      query = Query.lookup_and_save(:Observation, by_users: mary.id)

      # simulate passing a query param, but that query doesn't exist
      @controller.stub(:find_query, nil) do
        get(
          :print_labels,
          params: {
            q: @controller.q_param(query), commit: "Print Labels"
          }
        )
      end

      assert_flash_error
    end

    def test_mycoportal_image_list
      query = Query.lookup_and_save(:Observation, by_users: [dick])
      obss_with_images =
        Observation.joins(:images).where(id: query.results(&:id)).
        order(id: :asc, image_id: :asc)
      assert(obss_with_images.many?,
             "Test needs query which results in many Observations with Images")
      assert(
        obss_with_images.any? { |obs| obs.images.many? },
        "Test needs query which results in >=1 Observations with many Images"
      )
      expect = ["catalogNumber,imageId,rights"]
      obss_with_images.uniq.each do |obs|
        obs.images.includes(:user, :license).find_each do |image|
          img_url = "https://mushroomobserver.org/images/1280/#{image.id}.jpg"
          expect << "MUOB #{obs.id},#{img_url},#{image_rights(image)}"
        end
      end

      login
      post(:create,
           params: {
             q: @controller.q_param(query),
             download: { format: :mycoportal_image_list,
                         encoding: "UTF-8" },
             commit: "Download"
           })

      assert_response(:success)
      rows = @response.body.split("\n")
      assert_equal("catalogNumber,imageId,rights", rows.first,
                   "Wrong header row")
      assert_equal(obss_with_images.count + 1, rows.count)
      assert_equal(expect, rows, "Wrong MyCoPortal Image List csv")
    end

    def test_mycoportal_image_list_marks_images_exported
      query = Query.lookup_and_save(:Observation, by_users: [dick])
      obs = Observation.joins(:images).where(id: query.results(&:id)).first
      assert_not_nil(
        obs, "Test needs a query which results in an Observation with Images"
      )
      image = obs.images.first
      site = ExternalSite.mycoportal

      login
      post(:create,
           params: {
             q: @controller.q_param(query),
             download: { format: :mycoportal_image_list,
                         encoding: "UTF-8" },
             commit: "Download"
           })

      assert_response(:success)
      assert(
        ExternalLink.exists?(target: image, external_site: site,
                             relationship: :export),
        "Downloading the MyCoPortal image list should mark included " \
        "images as exported"
      )
    end

    private

    def image_rights(image)
      name = image.copyright_holder.presence || image.user.unique_text_name
      image.license.rights_for(name)
    end
  end
end
