import BaseImageUploadController from "controllers/form-images/base_controller"

// GlossaryTerm's upload carousel. Selecting files only previews them
// and reveals their per-image fields (copyright/license/notes/date) --
// uploading and attaching both happen when the page's own Save/Create
// button is clicked, same job-style flow as Observation
// (base_controller.js's uploadAll/uploadBatch/runUploads), not a
// separate "Upload" button. Drag/drop/paste come from the shared
// form-images machinery (base_controller.js). No EXIF wiring, which
// stays specific to Observation's own form (observation_controller.js).
//
// Connects to data-controller="form-images--glossary-term"
export default class extends BaseImageUploadController {
}
