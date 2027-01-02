import { Controller } from "@hotwired/stimulus"
import { get } from "@rails/request.js"

// Swaps #content for fetched turbo-stream content, in place, without
// navigating away -- hides #content (the layout's <main>, a sibling
// of where the pane inserts itself -- see Views::Layouts::Application
// #render_header_main_and_footer) instead of reparenting the page
// content, which preserves any JS controller state inside it (e.g.
// the upload carousel). Also hides #header, since a pane carries its
// own header-shaped title/back-button row (#content_pane_header) --
// see Images::Reuse::Index::Pane::Header.
//
// Connects to data-controller="content-pane"
export default class extends Controller {
  static targets = ["content", "header"]
  static values = { paneId: { type: String, default: "reuse_panel" } }

  async open(event) {
    event.preventDefault()
    const pageTitle = document.getElementById("title")?.textContent?.trim()
    this.contentTarget.classList.add("d-none")
    this.headerTarget.classList.add("d-none")
    const url = this.withGoodImageIds(event.currentTarget.getAttribute("href"))
    const ok = await this.fetchTurboStream(url)
    if (ok) {
      this.setBackLabel(pageTitle)
    } else {
      this.contentTarget.classList.remove("d-none")
      this.headerTarget.classList.remove("d-none")
    }
  }

  // #content_pane_header's back button starts out with a generic
  // label (rendered server-side, with no access to the originating
  // page's title) -- replace it with the page's own title, read from
  // #header before it's hidden above. No icon/wrapper div to work
  // around: Button's label is the button's only <span> child.
  // data-keep-label (set for Observation/GlossaryTerm's "Save
  // choices") opts a pane out of this rename.
  setBackLabel(pageTitle) {
    if (!pageTitle) return
    if ("keepLabel" in (document.getElementById("content_pane_header")
      ?.dataset ?? {})) return

    const label = document.getElementById("content_pane_close")
      ?.querySelector("span")
    if (label) label.textContent = `Back to ${pageTitle}`
  }

  // Pagination links carry their own full href. The all-users toggle
  // is a <select> with no href of its own -- baseUrlParam supplies
  // the path, and the chosen value becomes its query string. The
  // pattern filter is a GET form whose action already carries
  // target_id/target_type -- merge its field(s) into that query
  // rather than appending a second "?", since preventDefault (below)
  // skips the browser's own query-string submission.
  async refresh(event) {
    event.preventDefault()
    const url = this.refreshUrl(event)
    await this.fetchTurboStream(this.withGoodImageIds(url))
  }

  refreshUrl(event) {
    const target = event.currentTarget
    if (target.tagName === "FORM") {
      const url = new URL(target.getAttribute("action"), window.location.href)
      new URLSearchParams(new FormData(target)).forEach((value, key) => {
        url.searchParams.set(key, value)
      })
      return url.toString()
    }
    if (target.tagName === "SELECT") {
      return `${event.params.baseUrl}?all_users=${encodeURIComponent(target.value)}`
    }
    return target.getAttribute("href")
  }

  // Carries the carousel's current good_image_ids along with every
  // pane fetch, so the server can pre-check boxes for images already
  // staged (or already attached) -- Observation/GlossaryTerm's upload
  // controller owns that hidden field, under its own namespaced
  // target, but its `name=` is stable across both regardless of which
  // upload controller rendered it. Project/Profile have no such
  // field, so this is a no-op for them.
  withGoodImageIds(url) {
    const field = this.contentTarget
      .querySelector('input[name$="[good_image_ids]"]')
    if (!field?.value) return url

    const withParam = new URL(url, window.location.href)
    withParam.searchParams.set("good_image_ids", field.value)
    return withParam.toString()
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
    if (await this.fetchTurboStream(url)) {
      this.syncImageIdParam(url)
      this.close()
    }
  }

  // Staging never navigates, so the picked id wouldn't otherwise
  // survive a refresh of the landing page -- mirror it onto the
  // page's own URL the way a real redirect would, without
  // triggering one.
  syncImageIdParam(stageUrl) {
    const imageId = new URL(stageUrl, window.location.href)
      .searchParams.get("image_id")
    if (!imageId) return

    const pageUrl = new URL(window.location.href)
    pageUrl.searchParams.set("image_id", imageId)
    history.replaceState(history.state, "", pageUrl)
  }

  close() {
    document.getElementById(this.paneIdValue)?.remove()
    document.getElementById("content_pane_header")?.remove()
    this.contentTarget.classList.remove("d-none")
    this.headerTarget.classList.remove("d-none")
  }

  async fetchTurboStream(url) {
    const response = await get(url, { responseKind: "turbo-stream" })
    return response.ok
  }
}
