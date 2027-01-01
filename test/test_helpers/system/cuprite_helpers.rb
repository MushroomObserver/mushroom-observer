# frozen_string_literal: true

module CupriteHelpers
  # Types into an autocompleter-backed field and, by default, selects
  # the matching dropdown entry, instead of fill_in: its synthetic
  # blur aborts the autocompleter's in-flight lookup, leaving a
  # hidden id field (location_id, etc.) stale. Clears with set(""),
  # not ctrl-a (moves the cursor instead of selecting on a Mac),
  # since the field may already hold a default. Types all but the
  # last character when selecting a match -- a complete, exact value
  # leaves no dropdown to pick from. select_match: false is for free
  # text with no dropdown entry (a nonexistent locality, text headed
  # for a "create new" button).
  def fill_in_autocompleter(field_id, with:, select_match: true)
    field = find_field(field_id)
    field.set("")
    return field.send_keys(with) unless select_match

    field.send_keys(with[0..-2])
    assert_selector(".auto_complete", wait: 6)
    page.driver.browser.keyboard.type(:down, :tab)
  end

  # Sets a plain text/textarea field's value via JS instead of typing
  # keystrokes, which can drop characters under worker contention.
  # Safe only when nothing in the field's behavior depends on
  # per-keystroke input events (a character counter, an
  # autocompleter) -- those still need fill_in or send_keys.
  def set_field_value(field_id, value)
    execute_script(<<~JS, find_field(field_id), value)
      arguments[0].value = arguments[1];
      arguments[0].dispatchEvent(new Event("input", { bubbles: true }));
      arguments[0].dispatchEvent(new Event("change", { bubbles: true }));
    JS
  end

  # Shared retry loop for every wait_for_* helper: re-checks the
  # block every 0.1s until it returns true or `wait` seconds elapse.
  def poll_until(wait: 10)
    Timeout.timeout(wait) do
      loop do
        break if yield

        # rubocop:disable-next MO/NoSleepInSystemTests -- retry-loop
        # pacing; the block above is the state check on each pass.
        sleep(0.1)
      end
    end
  end

  # Drop #pause anywhere in a test to stop the execution.
  # Useful when you want to checkout the contents of a web page in the middle
  # of a test running in a headful mode.
  def pause
    page.driver.pause
  end

  # Drop #debug anywhere in a test to open inspector and pause execution
  def debug(*)
    page.driver.debug(*)
  end
end
