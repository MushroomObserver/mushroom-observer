# frozen_string_literal: true

# Creates a Name, credited to the admin user, for each rank in a
# classification that MO has no Name for, so the Classification panel
# can show and link it. Each new Name carries the ranks above it.
#
#   NameCompletion::ClassificationNames.new(classification).create_missing
class NameCompletion::ClassificationNames
  def initialize(classification)
    @lines = Name.parse_classification(classification)
  end

  # The Names created.
  def create_missing
    @lines.each_with_index.filter_map do |(rank, text_name), index|
      next if Name.where(text_name:).exists?

      create(rank, text_name, @lines.first(index))
    end
  end

  private

  def create(rank, text_name, ancestors)
    parse = Name.parse_name(text_name, rank:)
    return nil unless parse&.rank == rank

    name = Name.new_name(parse.params.merge(user: User.admin))
    name.classification = classification_string(ancestors)
    return name if name.save_with_log(User.admin, :log_name_created)

    Rails.logger.warn("Classification Name #{text_name} not created: " \
                      "#{name.errors.full_messages.join("; ")}")
    nil
  end

  def classification_string(ancestors)
    return nil if ancestors.empty?

    ancestors.map { |rank, text_name| "#{rank}: _#{text_name}_" }.
      join("\r\n")
  end
end
