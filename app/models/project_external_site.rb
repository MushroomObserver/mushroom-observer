# frozen_string_literal: true

#
#  = Project External Site
#
#  A project's relationship with one external site (#5416): where its
#  observations may come from there, and what MO may do about them.
#
#  A site admin creates the row, which is what makes the arrangement
#  permitted -- there is no separate approval step. The row has two
#  source shapes, and a project may set either or both:
#
#  remote_project_id::  the site's own identifier for a sister
#                       collection, e.g. an iNat project id. Curated
#                       membership is what makes it selective, which is
#                       what a foray needs -- its box is a whole state.
#  use_constraints::    consider only observations meeting the project's
#                       constraints -- whichever of target names, target
#                       locations, the area of its location and its
#                       dates it sets. Target names are what make it
#                       selective, which is what a rare challenge has.
#
#  Separately, two flags say what MO does with whatever the site
#  returns:
#
#  importing::    candidates may be brought into MO, which a project
#                 admin does from the project's Update page
#  auto_import::  the ten-minute cycle brings them in unattended,
#                 which is off until a project asks for it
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
  validates :import_limit,
            numericality: { only_integer: true, greater_than: 0 }
  validates :remote_project_id, length: { maximum: 100 }

  validate :importing_needs_a_source
  validate :auto_import_needs_importing

  # A changed source shape describes a different search, so the number
  # stored under the old one is not an answer to the new question.
  # Whoever saves the row queues a fresh count.
  before_update :forget_candidate_count, if: :search_shape_changed?

  scope :importing, -> { where(importing: true) }
  scope :auto_importing, -> { where(importing: true, auto_import: true) }
  scope :acting, lambda {
    where(importing: true).or(where(project: Project.alerting))
  }

  def configured?
    remote_project_id.present? || use_constraints?
  end

  def acting?
    project.alerting? || importing?
  end

  # iNat serves a project's page by id as well as by slug, so the id MO
  # stores is enough to link to it.
  def remote_url
    return nil if remote_project_id.blank?

    "#{Inat::Constants::SITE}/projects/#{remote_project_id}"
  end

  # Written by InatCandidateCountJob. update_columns rather than
  # update!, so storing a number neither trips the callback above nor
  # moves updated_at, which tracks what an admin changed.
  def record_candidate_count(total)
    update_columns(candidate_count: total,
                   candidate_count_checked_at: Time.zone.now)
  end

  private

  def search_shape_changed?
    remote_project_id_changed? || use_constraints_changed?
  end

  def forget_candidate_count
    self.candidate_count = nil
    self.candidate_count_checked_at = nil
  end

  def importing_needs_a_source
    return unless importing?
    return if configured?

    errors.add(:base, :project_site_needs_a_source)
  end

  def auto_import_needs_importing
    return unless auto_import?
    return if importing?

    errors.add(:base, :project_site_auto_needs_importing)
  end
end
