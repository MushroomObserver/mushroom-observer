import { Controller } from "@hotwired/stimulus"

// Generic click-anywhere-in-this-element toggle for a checkbox whose
// label carries `.stretched-checkbox` -- that label's own native
// click-toggles-checkbox behavior (nested checkbox, or a sibling
// input with `for=`) already covers clicks landing on the label
// itself, so this only handles clicks elsewhere in the zone, or a
// label click would double-toggle back off.
// Connects to data-controller="checkbox-zone", composed alongside
// whatever other controller(s) the host element needs.
export default class CheckboxZone extends Controller {
  static targets = ["checkbox"]

  toggle(event) {
    if (event.target.closest(".stretched-checkbox")) return

    this.checkboxTarget.checked = !this.checkboxTarget.checked
    // Stimulus's default action event for an <input> is "input", not
    // "change" -- a real checkbox toggle fires both; match that.
    this.checkboxTarget.dispatchEvent(new Event("input", { bubbles: true }))
    this.checkboxTarget.dispatchEvent(new Event("change", { bubbles: true }))
  }
}
