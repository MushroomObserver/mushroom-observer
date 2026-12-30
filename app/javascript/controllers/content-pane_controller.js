import { Controller } from "@hotwired/stimulus"
import { get } from "@rails/request.js"

// Swaps #content for fetched turbo-stream content, in place, without
// navigating away -- hides #content (the layout's <main>, a sibling
// of where the pane inserts itself -- see Views::Layouts::Application
// #render_header_main_and_footer) instead of reparenting the page
// content, which preserves any JS controller state inside it (e.g.
// the upload carousel).
//
// Connects to data-controller="content-pane"
export default class extends Controller {
  static targets = ["content"]
  static values = { paneId: { type: String, default: "reuse_panel" } }

  async open(event) {
    event.preventDefault()
    this.contentTarget.classList.add("d-none")
    const ok = await this.fetchTurboStream(event.currentTarget.getAttribute("href"))
    if (!ok) this.contentTarget.classList.remove("d-none")
  }

  // Pagination links carry their own full href. The all-users toggle
  // is a <select> with no href of its own -- baseUrlParam supplies
  // the path, and the chosen value becomes its query string.
  async refresh(event) {
    event.preventDefault()
    const target = event.currentTarget
    const url = target.tagName === "SELECT"
      ? `${event.params.baseUrl}?all_users=${encodeURIComponent(target.value)}`
      : target.getAttribute("href")
    await this.fetchTurboStream(url)
  }

  // A Project/Profile thumbnail, "Use" button, or the id-entry form
  // (its action already rewritten by id-sanitizer) pick: stages the
  // image into the single-slot form elsewhere on the page via a
  // turbo_stream `replace`, then closes the pane. A thumbnail/button
  // carries its url as a Stimulus param (urlParam); the form reads
  // its own, just-rewritten action attribute instead.
  async stage(event) {
    event.preventDefault()
    const target = event.currentTarget
    const url = target.tagName === "FORM"
      ? target.getAttribute("action")
      : event.params.url
    if (await this.fetchTurboStream(url)) this.close()
  }

  close() {
    document.getElementById(this.paneIdValue)?.remove()
    this.contentTarget.classList.remove("d-none")
  }

  async fetchTurboStream(url) {
    const response = await get(url, { responseKind: "turbo-stream" })
    return response.ok
  }
}
