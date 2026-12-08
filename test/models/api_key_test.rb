# frozen_string_literal: true

require("test_helper")

class APIKeyTest < UnitTestCase
  def test_create
    count = APIKey.count

    APIKey.create
    assert_equal(count, APIKey.count)

    APIKey.create(notes: "app name", current_user: dick)
    key = APIKey.find_by(notes: "app name", user: dick)
    assert_not_nil(key, "Cannot find APIKey")
    assert(key.created_at > 1.minute.ago)
    assert_nil(key.last_used)
    assert_equal(0, key.num_uses)
    assert_users_equal(dick, key.user)
    assert(key.key.length > 30)
    assert_equal("app name", key.notes)

    key.touch!
    key.reload
    assert(key.last_used > 1.minute.ago)
    assert_equal(1, key.num_uses)
  end

  def test_show_controller_and_index_action
    assert_equal("/account", APIKey.show_controller)
    assert_equal(:api_keys, APIKey.index_action)
  end

  def test_check_key_rejects_duplicate_key
    original = APIKey.create!(notes: "original", current_user: dick,
                              key: "duplicate_test_key")
    dupe = APIKey.new(notes: "dupe", current_user: rolf,
                      key: "duplicate_test_key")

    assert_not(dupe.valid?)
    assert_includes(dupe.errors[:key], :account_api_keys_duplicate_key.t)

    original.destroy
  end

  # API2 refuses an unverified key, so the one call that both finds and
  # verifies is what keeps a caller from minting a key that cannot work
  # (#5845).
  def test_find_or_create_verified_verifies_what_it_creates
    key = APIKey.find_or_create_verified(user: mary, notes: "inat import")

    assert_not_nil(key.verified)
    assert_equal(mary, key.user)
    assert_equal("inat import", key.notes)
  end

  def test_find_or_create_verified_reuses_a_key_it_finds
    first = APIKey.find_or_create_verified(user: mary, notes: "inat import")
    again = APIKey.find_or_create_verified(user: mary, notes: "inat import")

    assert_equal(first.id, again.id)
    assert_equal(1, APIKey.where(user: mary, notes: "inat import").count)
  end

  # The state an unattended import left behind: a key created and not
  # verified, which API2 refuses on every call.
  def test_find_or_create_verified_activates_a_key_left_unverified
    stale = api_keys(:dick_inat_api_key)
    stale.update!(verified: nil)

    found = APIKey.find_or_create_verified(user: dick, notes: "inat import")

    assert_equal(stale.id, found.id)
    assert_not_nil(found.reload.verified)
  end
end
