# frozen_string_literal: true

require("test_helper")

# The import that follows turning automatic importing on (#5853).
class InatAutoImportStartJobTest < ActiveJob::TestCase
  def setup
    super
    @site = ProjectExternalSite.create!(
      project: projects(:eol_project),
      external_site: external_sites(:inaturalist),
      importing: true, auto_import: true, remote_project_id: "303327"
    )
  end

  # The whole search in one run, rather than a batch a cycle, so what
  # the modal quoted arrives.
  def test_it_walks_the_whole_search_for_the_one_project
    calls = []
    Inat::ImportPass.stub(:run, ->(**args) { calls << args }) do
      InatAutoImportStartJob.perform_now(@site)
    end

    assert_equal([{ only: @site, single_batch: false }], calls)
  end

  # Turning it off between the press and the run leaves nothing to do.
  def test_a_project_that_turned_it_off_imports_nothing
    @site.update!(auto_import: false)
    calls = []
    Inat::ImportPass.stub(:run, ->(**args) { calls << args }) do
      InatAutoImportStartJob.perform_now(@site)
    end

    assert_empty(calls)
  end
end
