# frozen_string_literal: true

# Puts a Name's protologue first among the References of its default
# Description, creating a public default Description when it has none.
# Edits are credited to the admin user.
class IndexFungorum::ProtologueWriter
  def initialize(name, protologue)
    @name = name
    @protologue = protologue
  end

  # The Description, when its References changed.
  def write
    return nil if @protologue.reference.blank?

    description = @name.description || new_description
    refs = @protologue.merge(description.refs)
    return nil if refs == description.refs

    description.refs = refs
    description if saved?(description)
  end

  private

  def admin
    @admin ||= User.admin
  end

  def new_description
    NameDescription.new(name: @name, user: admin, source_type: :public,
                        public: true, license: admin.license)
  end

  def saved?(description)
    created = description.new_record?
    description.current_user = admin
    unless description.save
      Rails.logger.warn("Protologue not saved for Name ##{@name.id}: " \
                        "#{description.errors.full_messages.join("; ")}")
      return false
    end

    make_default(description) if created
    true
  end

  # The permissions a public Description gets from the Description form.
  def make_default(description)
    description.reader_groups << UserGroup.all_users
    description.writer_groups << UserGroup.all_users
    description.admin_groups << UserGroup.reviewers
    @name.update(description: description)
    @name.log(:log_description_created,
              user: admin.login, touch: true,
              name: description.unique_partial_format_name)
  end
end
