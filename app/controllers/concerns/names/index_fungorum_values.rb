# frozen_string_literal: true

# For NamesController#create: fills a new Name's blank identifier, author
# and citation from Index Fungorum, and asks the user to choose where
# what they typed differs. A user who keeps the typed value over Index
# Fungorum's is taken at their word, and the webmaster is told.
module Names::IndexFungorumValues
  private

  # True when some typed value differs from Index Fungorum's and the user
  # has not yet chosen between them.
  def index_fungorum_choice_pending?
    suggestion = IndexFungorum::NameSuggestion.new(@name)
    suggestion.fill_blanks
    @index_fungorum_overrides = []
    @index_fungorum_conflicts = suggestion.conflicts.reject do |conflict|
      index_fungorum_choice_made?(suggestion, conflict)
    end
    @index_fungorum_conflicts.any?
  end

  # Applies the choice the user made for this field, if any.
  def index_fungorum_choice_made?(suggestion, conflict)
    case index_fungorum_choices[conflict.field].to_s
    when "auto" then suggestion.apply(conflict)
    when "mine" then @index_fungorum_overrides << conflict
    else return false
    end
    true
  end

  def index_fungorum_choices
    @index_fungorum_choices ||=
      params.permit(index_fungorum: IndexFungorum::NameSuggestion::FIELDS).
      fetch(:index_fungorum, {})
  end

  def render_index_fungorum_choice
    @name_string = params[:name][:text_name]
    render_new_view_invalid
  end

  def email_webmaster_index_fungorum_overrides
    return if @index_fungorum_overrides.blank?

    WebmasterMailer.build(
      sender_email: @user.email,
      subject: "Index Fungorum values overridden for #{@name.search_name}",
      message: WebmasterMailer.prepend_user(@user, overrides_message)
    ).deliver_later
  end

  def overrides_message
    lines = @index_fungorum_overrides.map do |conflict|
      "#{conflict.field}: Index Fungorum has #{conflict.auto}; " \
        "user kept #{conflict.mine}"
    end
    ["#{MO.http_domain}/names/#{@name.id}", *lines].join("\n")
  end
end
