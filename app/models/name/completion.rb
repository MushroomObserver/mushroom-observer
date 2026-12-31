# frozen_string_literal: true

# Queues NameCompletionJob when a Name is created, or when an edit
# saves a new version that changes its name, author, citation or
# identifier, or leaves the Name incomplete. For a created Name, the job
# sends the webmaster the "created" email.
module Name::Completion
  EDIT_TRIGGERS = %w[text_name author citation icn_id].freeze
  FILLABLE = %w[icn_id author citation].freeze

  extend ActiveSupport::Concern

  included do
    after_create_commit do
      NameCompletionJob.complete_later(self, announce: !skip_notify)
    end
    after_update_commit :complete_after_edit
  end

  # The completer sets this so its save doesn't queue the job again.
  attr_writer :skip_completion

  def skip_completion
    @skip_completion || false
  end

  # Missing an identifier, author or citation.
  def incomplete?
    FILLABLE.any? { |field| self[field].blank? }
  end

  # An edit that should look the Name up again.
  def completion_wanted?
    incomplete? || changed.intersect?(EDIT_TRIGGERS)
  end

  private

  def complete_after_edit
    return if skip_completion
    # Saves touching only the timestamp or count a page view make no version.
    return unless saved_changes.key?("version")
    return unless incomplete? || saved_changes.keys.intersect?(EDIT_TRIGGERS)

    NameCompletionJob.complete_later(self, resolve_synonyms: false)
  end
end
