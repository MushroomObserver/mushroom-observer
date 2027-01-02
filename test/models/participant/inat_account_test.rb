# frozen_string_literal: true

require("test_helper")

class Participant::InatAccountTest < UnitTestCase
  def test_finds_an_account_once
    stub = stub_request(:get, %r{v1/users/mushycarrots}).to_return(
      body: { results: [{ login: "mushycarrots", name: "Jeff" }] }.to_json
    )
    account = Participant::InatAccount.new(pause: 0)

    assert_equal({ login: "mushycarrots", name: "Jeff" },
                 account.find("mushycarrots"))
    account.find("mushycarrots")
    assert_requested(stub, times: 1)
  end

  def test_missing_and_failed_accounts
    stub_request(:get, %r{v1/users/nbyssl}).to_return(status: 404)
    stub_request(:get, %r{v1/users/down}).to_return(status: 503)
    account = Participant::InatAccount.new(pause: 0)

    assert_equal(:missing, account.find("nbyssl"))
    assert_equal(:failed, account.find("down"))
  end
end
