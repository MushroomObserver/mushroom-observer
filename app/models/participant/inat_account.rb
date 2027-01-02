# frozen_string_literal: true

# Looks up iNat accounts by login, once each, pausing between requests
# as iNat asks of API clients.
class Participant::InatAccount
  def initialize(pause: 1)
    @pause = pause
    @found = {}
  end

  # { login:, name: } as iNat has them, :missing when iNat has no such
  # account, or :failed when iNat could not be asked.
  def find(login)
    return @found[login] if @found.key?(login)

    sleep(@pause) if @found.any? && @pause.positive?
    @found[login] = request(login)
  end

  private

  def request(login)
    response = Inat::APIRequest.new(nil).
               request(path: "users/#{CGI.escape(login)}", timeout: 20)
    user = JSON.parse(response.body)["results"]&.first
    user ? { login: user["login"], name: user["name"].to_s } : :missing
  rescue RestClient::NotFound
    :missing
  rescue StandardError
    :failed
  end
end
