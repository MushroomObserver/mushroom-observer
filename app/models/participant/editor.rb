# frozen_string_literal: true

# Saves a Participant from its form: name, iNat handle, the MO account
# by login, and the spellings (one a line; any left off are removed).
# Everything saves together or not at all; errors land on the
# Participant.
class Participant::Editor
  def initialize(participant)
    @participant = participant
  end

  def save(form)
    Participant.transaction do
      next true if applied?(form) && @participant.save &&
                   spellings_replaced?(form[:spellings])

      raise(ActiveRecord::Rollback)
    end || false
  end

  private

  def applied?(form)
    @participant.name = form[:name].to_s.squish
    @participant.inat_username = form[:inat_username].presence
    return true unless form.key?(:user_login)

    account_linked?(form[:user_login].to_s.strip)
  end

  def account_linked?(login)
    @participant.user = login.present? ? User.find_by(login:) : nil
    return true if login.blank? || @participant.user

    @participant.errors.add(:user, :invalid)
    false
  end

  def spellings_replaced?(text)
    return true if text.nil?

    wanted = spelling_list(text)
    @participant.spellings.reject { |s| listed?(wanted, s.spelling) }.
      each(&:destroy!)
    wanted.each { |spelling| @participant.add_spelling(spelling) }
    true
  rescue ActiveRecord::RecordInvalid => e
    @participant.errors.add(:spellings, :taken)
    false
  end

  def spelling_list(text)
    text.to_s.lines.map { |line| ParticipantSpelling.normalize(line) }.
      compact_blank.uniq(&:downcase)
  end

  def listed?(wanted, spelling)
    wanted.any? { |w| w.casecmp?(spelling) }
  end
end
