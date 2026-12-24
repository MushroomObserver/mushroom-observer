# frozen_string_literal: true

# Queues NameCompletionJob when a Name is created, or when an edit
# changes its name, author, citation or identifier.
module Name::Completion
  EDIT_TRIGGERS = %w[text_name author citation icn_id].freeze

  extend ActiveSupport::Concern

  included do
    after_create_commit { NameCompletionJob.complete_later(self) }
    after_update_commit :complete_after_edit
  end

  # The completer sets this so its save doesn't queue the job again.
  attr_writer :skip_completion

  def skip_completion
    @skip_completion || false
  end

  private

  def complete_after_edit
    return if skip_completion
    return unless saved_changes.keys.intersect?(EDIT_TRIGGERS)

    NameCompletionJob.complete_later(self, resolve_synonyms: false)
  end
end
