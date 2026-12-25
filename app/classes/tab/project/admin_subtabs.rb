# frozen_string_literal: true

# The sub-tab strip rendered under the project Admin tab: Details /
# Members / Aliases / Field Slips / External Sites. Anyone reading the
# strip is already a project admin, and configuring what MO pulls from
# iNaturalist is theirs as of #5853 -- the cap on what enabling
# imports commits the project to is what a site admin's permission
# used to stand in for.
class Tab::Project::AdminSubtabs < Tab::Collection
  def initialize(project:)
    super()
    @project = project
  end

  private

  def tabs
    [
      Tab::Project::AdminDetails.new(project: @project),
      Tab::Project::AdminMembers.new(project: @project),
      Tab::Project::AdminAliases.new(project: @project),
      Tab::Project::AdminFieldSlips.new(project: @project),
      Tab::Project::AdminExternalSites.new(project: @project)
    ]
  end
end
