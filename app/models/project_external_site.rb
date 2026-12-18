# frozen_string_literal: true

#
#  = Project External Site
#
#  A project's relationship with one external site (#5416): where its
#  observations may come from there, and what MO may do about them.
#
#  A project admin creates and configures the row (#5853). A site
#  admin was the gate while an import of unknown size was the worry;
#  the cap on what enabling imports commits the project to is that
#  gate now. The row has one source shape:
#
#  remote_project_id::  the site's own identifier for a sister
#                       collection, e.g. an iNat project id. Curated
#                       membership is what makes it selective, which is
#                       what a foray needs -- its box is a whole state.
#
#  The search always narrows by the project's constraints as well --
#  whichever of target names, target locations, the area of its
#  location and its dates it sets. Searching a sister collection
#  without them is how a project mirroring something the size of an
#  order would flood MO, and a project setting no constraints
#  searches the same either way (#5853).
#
#  One flag says what MO does with whatever the site returns:
#
#  importing::    candidates may be brought into MO, which a project
#                 admin does from the project's Review page.
#                 `Project#add_automatically` is what brings them in
#                 unattended, and that belongs to the project rather
#                 than to one of its sites.
#
#  Alerting is a question about the project, not about one of its
#  sources (#5721): an admin subscribes once, on the project, and
#  hears about a match whichever source found it.
#
#  == Instance methods
#
#  configured?::   at least one source shape is set
#  acting?::       the project alerts, or this site imports, so the
#                  cycle should look at it
#  remote_url::    the sister collection's page on the site
#
#  candidate_count:: how many observations the site holds that an
#                    import would bring in, as of
#                    candidate_count_checked_at. Stored rather than
#                    asked per page view, so no one waits on iNat to
#                    read a page; InatCandidateCountJob writes it.
#
class ProjectExternalSite < AbstractModel
  belongs_to :project
  belongs_to :external_site

  validates :external_site_id,
            uniqueness: { scope: :project_id,
                          message: ->(*) { :project_site_duplicate_site.t } }
  validates :remote_project_id, length: { maximum: 100 }

  validate :importing_needs_a_source
  validate :auto_import_needs_importing, if: :auto_import?
  validate :imports_fit_under_the_cap, if: :importing_turning_on?

  # A changed source shape describes a different search, so the number
  # stored under the old one is not an answer to the new question.
  # Whoever saves the row queues a fresh count.
  #
  # Before validation, not before the write: clearing the iNaturalist
  # project leaves a project with no constraints nothing to search, so
  # importing has to go off in time for `importing_needs_a_source` to
  # read it.
  before_validation :forget_candidate_count, if: :search_shape_changed?,
                                             on: :update

  scope :importing, -> { where(importing: true) }
  # iNaturalist's switch is this row's, set from the iNaturalist
  # panel; `Project#add_automatically` is MO's and says nothing
  # about imports (#5853).
  scope :auto_importing, -> { where(importing: true, auto_import: true) }
  scope :acting, lambda {
    where(importing: true).or(where(project: Project.alerting))
  }

  # A sister collection to mirror, or constraints of the
  # project's to search by. With neither there is nothing to ask
  # the site for.
  def configured?
    remote_project_id.present? || project.constraints?
  end

  def acting?
    project.alerting? || importing?
  end

  # Saved a moment ago and not answered yet: the count the save queued
  # is still asking iNat. A count that does not land stops counting as
  # pending once the window passes, so the page goes back to saying
  # the number is unconfirmed.
  COUNT_PENDING_FOR = 1.minute

  def candidate_count_pending?
    persisted? && candidate_count_checked_at.nil? &&
      updated_at.present? && updated_at > COUNT_PENDING_FOR.ago
  end

  # iNat serves a project's page by id as well as by slug, so the id MO
  # stores is enough to link to it.
  def remote_url
    return nil if remote_project_id.blank?

    "#{Inat::Constants::SITE}/projects/#{remote_project_id}"
  end

  # What enabling imports would commit this project to: what MO has
  # brought in from the site already, plus what the search says is
  # waiting. Nil until iNaturalist has answered, since there is
  # nothing to project from before that.
  def projected_total
    return nil if candidate_count.nil?

    project.external_site_holdings(external_site).imported +
      candidate_count
  end

  # Written by InatCandidateCountJob. update_columns rather than
  # update!, so storing a number neither trips the callback above nor
  # moves updated_at, which tracks what an admin changed.
  #
  # Importing follows the count rather than anyone's choice: a
  # number that fits under the cap turns it on, and one that does
  # not leaves it off (#5853).
  def record_candidate_count(total)
    fits = fits_under_the_cap?(total)
    update_columns(candidate_count: total,
                   candidate_count_checked_at: Time.zone.now,
                   importing: fits,
                   auto_import: auto_import? && fits)
  end

  private

  # Unattended importing rests on the count, so a row the count
  # leaves unable to import cannot import unattended either.
  def auto_import_needs_importing
    return if importing?

    errors.add(:base, :project_site_auto_needs_importing)
  end

  def search_shape_changed?
    remote_project_id_changed?
  end

  def forget_candidate_count
    self.candidate_count = nil
    self.candidate_count_checked_at = nil
    self.importing = false
    self.auto_import = false
  end

  def fits_under_the_cap?(total)
    project.external_site_holdings(external_site).imported + total <=
      Inat::Constants::IMPORT_CAP
  end

  def importing_turning_on?
    importing? && will_save_change_to_importing?
  end

  # A known total over the cap is refused here, which is the rule the
  # data has to keep whatever sets the column. An unknown total is
  # not a reason to reject the row: a count needs a saved row to be
  # asked for, so refusing here would make the first save
  # impossible.
  def imports_fit_under_the_cap
    total = projected_total
    return if total.nil? || total <= Inat::Constants::IMPORT_CAP

    errors.add(:base, :project_site_over_import_cap,
               total: total, cap: Inat::Constants::IMPORT_CAP)
  end

  def importing_needs_a_source
    return unless importing?
    return if configured?

    errors.add(:base, :project_site_needs_a_source)
  end
end
