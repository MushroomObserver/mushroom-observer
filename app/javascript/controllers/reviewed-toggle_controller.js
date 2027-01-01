import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="reviewed-toggle", on a wrapper div
// (not the form). The stretched-click-toggles-checkbox behavior
// lives in the generic checkbox-zone_controller.js instead, composed
// alongside this one when the toggle is stretched.
export default class extends Controller {
  static targets = ['form']

  connect() {
    this.element.dataset.reviewedToggle = "connected";
  }

  // https://stackoverflow.com/questions/68624668/how-can-i-submit-a-form-on-input-change-with-turbo-streams
  submitForm() {
    this.formTarget.requestSubmit();
  }
}
