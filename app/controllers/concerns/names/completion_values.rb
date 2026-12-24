# frozen_string_literal: true

# For NamesController#create: fills a new Name's blank identifier, author
# and citation from Index Fungorum, and asks the user to choose where
# what they typed differs. A user who keeps the typed value over Index
# Fungorum's is taken at their word, and the webmaster is told.
module Names::CompletionValues
  private

  # True when some typed value differs from Index Fungorum's and the user
  # has not yet chosen between them.
  def completion_choice_pending?
    suggestion = NameCompletion::Suggestion.new(@name)
    suggestion.fill_blanks
    @completion_overrides = []
    @completion_conflicts = suggestion.conflicts.reject do |conflict|
      completion_choice_made?(suggestion, conflict)
    end
    @completion_conflicts.any?
  end

  # Applies the choice the user made for this field, if any.
  def completion_choice_made?(suggestion, conflict)
    case completion_choices[conflict.field].to_s
    when "auto" then suggestion.apply(conflict)
    when "mine" then @completion_overrides << conflict
    else return false
    end
    true
  end

  def completion_choices
    @completion_choices ||=
      params.permit(completion: NameCompletion::Suggestion::FIELDS).
      fetch(:completion, {})
  end

  def render_completion_choice
    @name_string = params[:name][:text_name]
    render_new_view_invalid
  end

  def email_webmaster_completion_overrides
    return if @completion_overrides.blank?

    WebmasterMailer.build(
      sender_email: @user.email,
      subject: "Index Fungorum values overridden for #{@name.search_name}",
      message: WebmasterMailer.prepend_user(@user, overrides_message)
    ).deliver_later
  end

  def overrides_message
    lines = @completion_overrides.map do |conflict|
      "#{conflict.field}: Index Fungorum has #{conflict.auto}; " \
        "user kept #{conflict.mine}"
    end
    ["#{MO.http_domain}/names/#{@name.id}", *lines].join("\n")
  end
end
