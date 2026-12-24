# frozen_string_literal: true

# Rules for the names a completed classification may hold.
module NameCompletion::Classification
  # A name MO accepts as the value of this rank in a classification.
  def self.classifiable?(rank, name)
    # One capitalized word
    return false unless name&.match?(/\A[A-Z][a-z]+\z/)

    # Guess the rank from the name for ranks other than Kingdom.
    # Kingdom has no automatically typified suffix. ICN chapter III,
    # https://www.iaptglobal.org/_functions/code/madrid?m=chIII
    rank == "Kingdom" || Name.guess_rank(name) == rank
  end
end
