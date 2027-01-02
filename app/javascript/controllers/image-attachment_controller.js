import { Controller } from "@hotwired/stimulus"
import { bindDragDropPaste } from "controllers/form-images/drag_drop_paste"

// Lives on the wrapper around a target's (User/Project) single-image
// slot. Picking, pasting or dropping a file only stages it client-side
// -- the file submits as a plain part of the record's own form, and
// Remove just clears the slot -- so nothing here writes to the db
// until the page's main Save button is clicked.
//
// GlossaryTerm's multi-image upload lives on the
// form-images--glossary-term controller instead -- see
// app/javascript/controllers/form-images/glossary_term_controller.js.
//
// Connects to data-controller="image-attachment"
export default class extends Controller {
  // Select and take-photo both mark their file input `upload` --
  // `remove()` iterates `uploadTargets` (plural) to clear whichever
  // one has a pending file, not just the first declared.
  static targets = [
    "upload", "uploadFields", "previewImg", "removeWrapper", "imageId",
    "addControls", "emptyMessage"
  ]

  // The element this controller is scoped to is already the wrapper
  // around the image slot and the select button, so it doubles as the
  // drop zone -- same shared drag/drop/paste wiring as the form-images
  // controllers (controllers/form-images/drag_drop_paste.js), just
  // scoped to this element instead of a whole <form>. Only one image
  // is ever staged here, unlike form-images' multi-file carousel, so a
  // multi-file drop or paste still only stages the first.
  connect() {
    this.unbindDragDropPaste = bindDragDropPaste(
      this.element, (files) => this.stageDroppedFile(files[0])
    );
  }

  disconnect() {
    this.unbindDragDropPaste();
  }

  // Picking a file doesn't upload it -- it stages the selection,
  // previews it in the slot, and reveals the copyright/license fields
  // so those can be set before the form is submitted. Shared by both
  // the select button and the take-photo capture input -- same
  // handler name the form-images carousel controllers use.
  addSelectedFiles({ target }) {
    this.addFiles(target.files)
  }

  // A dropped/pasted file never touches a real <input type="file">,
  // so the record's form would submit nothing for it. Copy it onto
  // the select input via DataTransfer -- the same element the file
  // picker itself fills -- and clear the take-photo input, since
  // both share one `[file]` name and the last non-blank one wins.
  stageDroppedFile(file) {
    const dataTransfer = new DataTransfer()
    dataTransfer.items.add(file)
    const [selectInput, ...otherInputs] = this.uploadTargets
    selectInput.files = dataTransfer.files
    otherInputs.forEach((input) => { input.value = "" })
    this.addFiles(selectInput.files)
  }

  addFiles(files) {
    this.pendingFiles = files.length > 0 ? files : null
    this.uploadFieldsTarget.classList.toggle("d-none", !this.pendingFiles)
    this.renderPreview()
  }

  // Same FileReader-to-base64-src approach as form-images'
  // setImgSrc (form-images/base_controller.js) -- the file isn't
  // uploaded yet, so there's no URL to point the slot's <img> at.
  renderPreview() {
    if (!this.pendingFiles) return

    const reader = new FileReader()
    reader.onload = (event) => {
      this.previewImgTarget.src = event.target.result
      this.previewImgTarget.classList.remove("d-none")
      this.removeWrapperTarget.classList.remove("d-none")
      this.addControlsTarget.classList.add("d-none")
      if (this.hasEmptyMessageTarget) {
        this.emptyMessageTarget.classList.add("d-none")
      }
    }
    reader.readAsDataURL(this.pendingFiles[0])
  }

  // Clears the slot -- whatever it was showing, the current image or
  // a staged selection -- client-side only, no request. Blanking
  // imageId is what tells the controller, on Save, to detach rather
  // than keep the record's current image. Reveals the reuse/select
  // controls, hidden up to now so Remove is the only thing offered
  // alongside an image that's already there.
  remove() {
    this.uploadTargets.forEach((el) => { el.value = "" })
    this.pendingFiles = null
    this.uploadFieldsTarget.classList.add("d-none")
    this.previewImgTarget.src = ""
    this.previewImgTarget.classList.add("d-none")
    this.removeWrapperTarget.classList.add("d-none")
    this.imageIdTarget.value = ""
    this.addControlsTarget.classList.remove("d-none")
    if (this.hasEmptyMessageTarget) {
      this.emptyMessageTarget.classList.remove("d-none")
    }
    this.resetUploadFields()
  }

  // The copyright/year/license/notes/original_name fields are
  // server-rendered once from whatever image was attached at page
  // load and never update on their own -- without this, removing an
  // image and attaching a new one silently carries the old image's
  // metadata onto the new file.
  resetUploadFields() {
    const fields = this.uploadFieldsTarget
    const { defaultCopyrightHolder, defaultLicenseId } = fields.dataset

    const holder = fields.querySelector('input[name$="[copyright_holder]"]')
    if (holder) holder.value = defaultCopyrightHolder || ""

    const year = fields.querySelector('input[name$="(1i)]"]')
    if (year) year.value = new Date().getFullYear()

    const license = fields.querySelector('select[name$="[license_id]"]')
    if (license && defaultLicenseId) license.value = defaultLicenseId

    const notes = fields.querySelector('textarea[name$="[notes]"]')
    if (notes) notes.value = ""

    const originalName = fields.querySelector(
      'input[name$="[original_name]"]'
    )
    if (originalName) originalName.value = ""
  }
}
