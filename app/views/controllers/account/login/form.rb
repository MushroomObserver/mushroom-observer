# frozen_string_literal: true

module Views::Controllers::Account::Login
  # Form for user login. Rendered by the account/login controller's
  # `new.rb`.
  class Form < ::Components::ApplicationForm
    def view_template
      render_login_field
      render_password_field
      render_remember_me_field
      submit(:login_login.l, center: true)
      render_forgot_login_text
      render_help_text
      render_security_notice
    end

    private

    # Reached by anyone the November 2026 password reset signed out, who
    # has no other way to the notice once the site banner comes down.
    def render_security_notice
      Alert(level: :info, id: "login_security_notice", class: "mb-4") do
        trusted_html(:login_security_notice.t)
      end
    end

    def render_login_field
      text_field(:login, label: :login_user, wrap_class: "mt-3",
                         data: { autofocus: @model.login.blank? })
    end

    def render_password_field
      password_field(:password, label: :login_password,
                                wrap_class: "mt-3",
                                data: { autofocus: @model.login.present? })
    end

    def render_remember_me_field
      checkbox_field(:remember_me, label: :login_remember_me,
                                   wrap_class: "mt-3 mb-3")
    end

    def render_forgot_login_text
      div(class: "form-group mt-3", id: "login_forgot_password") do
        raw(:login_forgot_password.tp) # rubocop:disable Rails/OutputSafety
      end
    end

    def render_help_text
      div(class: "form-group mt-3", id: "login_having_problems") do
        raw(:login_having_problems.tp) # rubocop:disable Rails/OutputSafety
      end
    end
  end
end
