# frozen_string_literal: true

# Action-nav for the Participants index: the other view (visible or
# hidden) and create.
class Tab::Participant::IndexNav < Tab::Collection
  def initialize(hidden:)
    super()
    @hidden = hidden
  end

  private

  def tabs
    [
      @hidden ? Tab::Participant::Index.new : Tab::Participant::HiddenIndex.new,
      Tab::Participant::New.new
    ]
  end
end
