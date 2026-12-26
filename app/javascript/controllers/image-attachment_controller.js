import { Controller } from "@hotwired/stimulus"
import { post, destroy } from "@rails/request.js"

// Lives on the wrapper around a target's (User/Project) current-image
// display. That display is replaced via turbo-stream on every
// upload/remove -- this element is not, so it stays the stable
// ancestor both actions bind against. On a page where the wrapper sits
// inside another <form> (e.g. a term's own Name/Description form), a
// literal nested <form> would break that form's submission, so both
// actions go through a manual fetch instead.
//
// A new record's create form (no id yet to upload against) uses
// `select`/`renderPreviews` only -- its file submits as a plain part
// of that form's own create request (see new_record_upload_fields);
// the controller builds and attaches the Image server-side.
//
// GlossaryTerm's multi-image upload moved onto the
// form-images--glossary-term controller instead -- see
// app/javascript/controllers/form-images/glossary_term_controller.js.
// This controller still serves User/Project's single-image,
// shared-field-set flow unchanged.
//
// Connects to data-controller="image-attachment"
export default class extends Controller {
  static targets = [
    "upload", "uploadFields", "preview",
    "copyrightHolder", "copyrightYear", "license"
  ]

  // Picking a file doesn't upload it immediately -- it stages the
  // selection, previews it, and reveals the copyright/license fields
  // (plus the Upload button, for the staged flow) so those can be set
  // first.
  select({ target }) {
    this.pendingFiles = target.files.length > 0 ? target.files : null
    this.uploadFieldsTarget.classList.toggle("d-none", !this.pendingFiles)
    this.renderPreviews()
  }

  // Same FileReader-to-base64-src approach as form-images-- observation's
  // setImgSrc -- the file isn't uploaded yet, so there's no URL to
  // point an <img> at. Max-size is CSS's job
  // ([data-image-attachment-target="preview"] img, mo/_images.scss);
  // mr-2/mb-2 spacing is skipped for a banner-shaped preview (a
  // single full-width image, not a row of thumbnails) so the
  // right-margin doesn't push it past 100% width.
  renderPreviews() {
    this.previewTarget.innerHTML = ""
    if (!this.pendingFiles) return

    const banner = this.previewTarget.classList.contains("banner-image-wrap")
    for (const file of this.pendingFiles) {
      const img = document.createElement("img")
      if (!banner) img.className = "mr-2 mb-2"
      const reader = new FileReader()
      reader.onload = (event) => { img.src = event.target.result }
      reader.readAsDataURL(file)
      this.previewTarget.appendChild(img)
    }
  }

  async confirmUpload({ params }) {
    if (!this.pendingFiles) return

    for (const file of this.pendingFiles) {
      const formData = new FormData()
      formData.append("image[upload]", file, file.name)
      formData.append("image[copyright_holder]",
        this.copyrightHolderTarget.value)
      formData.append("image[copyright_year]",
        this.copyrightYearTarget.value)
      formData.append("image[license_id]", this.licenseTarget.value)
      await post(params.url, { body: formData, responseKind: "turbo-stream" })
    }
    this.uploadTarget.value = ""
    this.pendingFiles = null
    this.uploadFieldsTarget.classList.add("d-none")
    this.previewTarget.innerHTML = ""
  }

  async remove({ params }) {
    await destroy(params.url, { responseKind: "turbo-stream" })
  }
}
