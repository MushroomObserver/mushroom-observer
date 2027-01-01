# frozen_string_literal: true

# For NamesController#create and #update: fills a Name's blank
# identifier, author and citation from a nomenclature source, and asks
# the user to choose where what they typed differs. A user who keeps the
# typed value over the source's is taken at their word, and the
# webmaster is told.
module Names::CompletionValues
  private

  # True when some typed value differs from the source's and the user
  # has not yet chosen between them.
  def completion_choice_pending?(name = @name)
    suggestion = NameCompletion::Suggestion.new(name)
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

  def edit_completion_choice_pending?
    return false unless editable_in_session?

    # Check a copy carrying the typed values: the update steps after this
    # compare against the stored Name, and some of them send email or save.
    draft = edited_copy
    return false unless draft.completion_wanted?

    typed = completion_fields(draft)
    pending = completion_choice_pending?(draft)
    @completion_draft = draft
    @completion_fills = completion_fields(draft).reject do |field, value|
      typed[field] == value
    end
    pending
  end

  def edited_copy
    copy = Name.find(@name.id)
    copy.attributes = @parse.params
    set_unparsed_attrs(copy)
    # The status change itself is made after the save, by approve or
    # deprecate; the copy carries it so the form shows what was chosen.
    if params[:name].key?(:deprecated)
      copy.deprecated = params[:name][:deprecated].to_s == "true"
    end
    copy
  end

  def completion_fields(name)
    NameCompletion::Suggestion::FIELDS.index_with do |field|
      name.public_send(field)
    end
  end

  # The values completion filled or the user chose on the copy.
  def apply_completion_fills
    @completion_fills&.each do |field, value|
      NameCompletion::Suggestion.assign(@name, field, value)
    end
  end

  def render_edit_completion_choice
    @name = @completion_draft
    @name_string = params[:name][:text_name]
    render_edit_view_invalid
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
