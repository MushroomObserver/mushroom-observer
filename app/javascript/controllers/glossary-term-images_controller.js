import { Controller } from "@hotwired/stimulus"
import { post, destroy } from "@rails/request.js"

// Lives on the wrapper around a glossary term's Edit-page image
// gallery. The gallery itself is replaced via turbo-stream on every
// upload/remove -- this element is not, so it stays the stable
// ancestor both actions bind against. Can't be a literal nested
// <form> (it sits inside the term's own Name/Description form), so
// both actions go through a manual fetch instead of a submission.
//
// Connects to data-controller="glossary-term-images"
export default class extends Controller {
  static targets = ["copyrightHolder", "copyrightYear", "license"]

  async upload({ target, params }) {
    for (const file of target.files) {
      const formData = new FormData()
      formData.append("image[upload]", file, file.name)
      formData.append("image[copyright_holder]",
        this.copyrightHolderTarget.value)
      formData.append("image[copyright_year]",
        this.copyrightYearTarget.value)
      formData.append("image[license_id]", this.licenseTarget.value)
      await post(params.url, { body: formData, responseKind: "turbo-stream" })
    }
    target.value = ""
  }

  async remove({ params }) {
    await destroy(params.url, { responseKind: "turbo-stream" })
  }
}
