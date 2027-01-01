import { Controller } from "@hotwired/stimulus"
import { get } from "@rails/request.js"

// Checkboxes inside the Reuse picker panel (Observation and
// GlossaryTerm forms). Each checkbox toggles immediately on change --
// checking one fetches its carousel-item template via the same
// turbo_stream endpoint a freshly-selected file uses
// (Images::ItemTemplatesController#new) and inserts it into
// #added_images/#added_thumbnails wherever those live on the
// underlying form page; unchecking one removes it by clicking that
// item's own remove button, reusing the carousel's existing
// good_image_ids-stripping logic (form-images/base_controller.js#
// removeAttachedItem) instead of duplicating it here. This controller
// needs no reference to that form's own upload controller either way.
// Nothing attaches until the form itself is saved; the pane stays
// open throughout so more than one image can be picked per visit.
// Connects to data-controller="form-images--reuse-selections"
export default class extends Controller {
  static values = { templateUri: String }

  async toggle(event) {
    const checkbox = event.target
    if (checkbox.checked) {
      await this.addImage(checkbox)
    } else {
      this.removeImage(checkbox.value)
    }
  }

  async addImage(checkbox) {
    const response = await get(this.templateUriValue, {
      contentType: "text/html",
      responseKind: "turbo-stream",
      query: { image_ids: [checkbox.value] }
    })
    if (!response.ok) {
      checkbox.checked = false
      return
    }
    // The checkbox may have been unchecked while this request was in
    // flight -- removeImage found nothing to remove at that point, so
    // reconcile now that the item has actually landed.
    if (!checkbox.checked) this.removeImage(checkbox.value)
  }

  removeImage(id) {
    document.querySelector(
      `[data-image-id="${id}"][data-action*="removeAttachedItem"]`
    )?.click()
  }
}
