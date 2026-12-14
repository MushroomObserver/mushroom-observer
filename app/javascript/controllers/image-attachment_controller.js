import { Controller } from "@hotwired/stimulus"
import { post, destroy } from "@rails/request.js"

// Lives on the wrapper around a target's (GlossaryTerm/User/Project)
// current-image or gallery display. That display is replaced via
// turbo-stream on every upload/remove -- this element is not, so it
// stays the stable ancestor both actions bind against. On a page
// where the wrapper sits inside another <form> (e.g. a term's own
// Name/Description form), a literal nested <form> would break that
// form's submission, so both actions go through a manual fetch
// instead.
//
// Connects to data-controller="image-attachment"
export default class extends Controller {
  static targets = [
    "upload", "uploadFields", "preview",
    "copyrightHolder", "copyrightYear", "license"
  ]

  // Picking a file doesn't upload it immediately -- it stages the
  // selection, previews it, and reveals the copyright/license fields
  // (plus the Upload button) so those can be set first.
  select({ target }) {
    this.pendingFiles = target.files.length > 0 ? target.files : null
    this.uploadFieldsTarget.classList.toggle("d-none", !this.pendingFiles)
    this.renderPreviews()
  }

  // Same FileReader-to-base64-src approach as form-images_controller's
  // setImgSrc -- the file isn't uploaded yet, so there's no URL to
  // point an <img> at.
  renderPreviews() {
    this.previewTarget.innerHTML = ""
    if (!this.pendingFiles) return

    for (const file of this.pendingFiles) {
      const img = document.createElement("img")
      img.className = "img-thumbnail mr-2 mb-2"
      img.style.maxWidth = "120px"
      img.style.maxHeight = "120px"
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
