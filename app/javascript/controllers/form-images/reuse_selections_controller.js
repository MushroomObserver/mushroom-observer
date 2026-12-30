import { Controller } from "@hotwired/stimulus"
import { get } from "@rails/request.js"

// "Add selected" button inside the Reuse picker panel (Observation
// and GlossaryTerm forms). Collects the checked checkboxes' image
// ids and fetches their carousel-item templates via the same
// turbo_stream endpoint a freshly-selected file uses
// (Images::ItemTemplatesController#new) -- the response inserts
// directly into #added_images/#added_thumbnails wherever those live
// on the underlying form page, so this controller needs no
// reference to that form's own upload controller. Closes the panel
// once the fetch succeeds; nothing attaches until the form itself is
// saved.
// Connects to data-controller="form-images--reuse-selections"
export default class extends Controller {
  static targets = ["checkbox"]
  static values = { templateUri: String }

  async addSelections() {
    const ids = this.checkboxTargets.
      filter((el) => el.checked).
      map((el) => el.value)
    if (ids.length === 0) return

    const response = await get(this.templateUriValue, {
      contentType: "text/html",
      responseKind: "turbo-stream",
      query: { image_ids: ids }
    })

    if (response.ok) {
      this.element.dispatchEvent(
        new CustomEvent("reuse-panel:close", { bubbles: true })
      )
    }
  }
}
