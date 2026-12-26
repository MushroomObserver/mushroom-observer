import BaseImageUploadController from "controllers/form-images/base_controller"

// When the user selects images, our JS loads them into browser memory. Note
// that this takes a couple seconds, but it is NOT the upload step, even though
// it may seem like it to the user: we are just displaying the image thumbnail
// preview from memory, and offering form fields for the eventual Image record
// creation. But nothing of the image exists on our servers yet.

// On form submit, our JS blocks submission while it uploads the images,
// creating Image records not yet associated with the Observation. Any
// that fail get reported back; the good ones are kept as created
// records, and the user can add more images or remove the bad ones.

// Once every image processes cleanly, the JS adds the created image
// IDs to the form and submits it programmatically -- images attach to
// the Observation after it's created. This final step is quick; the
// upload/process/transfer step above is most of the time “creating
// the observation” takes.

// This controller needs to be on the whole form, to enable the large drop area.
// (formerly "observation_images" section of the form). Adds drag/drop/paste
// and EXIF-wait on top of the shared form-images machinery (base_controller.js)
// -- genuinely about Observation's own data/UI, not shared upload mechanics.
//
// Connects to data-controller="form-images--observation"
export default class extends BaseImageUploadController {
  // How long we poll for EXIF extraction before giving up and submitting
  // anyway (30 * 100ms = 3s). See submitWhenExifReady for why this is
  // bounded rather than an unbounded wait.
  static MAX_EXIF_WAIT_ATTEMPTS = 30

  set_bindings() {
    super.set_bindings();

    // Drag and Drop bindings on the form
    this.drop_zone.addEventListener('dragover', (e) => {
      e.preventDefault();
      this.addDashedBorder();
      return false;
    });
    this.drop_zone.addEventListener('dragenter', (e) => {
      e.preventDefault();
      e.stopPropagation();
      this.addDashedBorder();
      return false;
    });
    this.drop_zone.addEventListener('dragleave', this.removeDashedBorder());

    // ADDING FILES
    this.drop_zone.addEventListener('drop', (e) => {
      this.dropFiles(e);
    });

    // Paste works anywhere on the page, like drop works anywhere on
    // the form. Document-level, so it needs the disconnect() cleanup.
    this.paste_listener = (e) => { this.pasteFiles(e) };
    document.addEventListener('paste', this.paste_listener);
  }

  disconnect() {
    document.removeEventListener('paste', this.paste_listener);
  }

  addDashedBorder() {
    this.drop_zone.classList.add('dashed-border');
  }

  removeDashedBorder() {
    this.drop_zone.classList.remove('dashed-border');
  }

  dropFiles(e) {
    if (e.preventDefault) { e.preventDefault(); }
    this.removeDashedBorder();
    const dataTransfer = e.dataTransfer;
    if (dataTransfer.files.length > 0)
      this.addFiles(dataTransfer.files);
  }

  // Only claims the paste when the clipboard holds image files --
  // pasting text into the form's inputs must stay untouched.
  pasteFiles(e) {
    const files = Array.from(e.clipboardData?.files || [])
      .filter((file) => file.type.startsWith('image/'));
    if (files.length === 0) return;

    e.preventDefault();
    this.addFiles(files);
  }

  // Callback for form-images--exif's "populated" event, dispatched with
  // an explicit target: itemElement so event.target resolves to this
  // item, not the shared ancestor <form> -- otherwise exif_populated
  // would stay unset, and submitWhenExifReady would always hit its
  // timeout.
  itemExifPopulated(event) {
    const _item = this.findFileStoreItem(event.target);
    // The item may already be gone (user removed it, or EXIF finished
    // after `fileStore.items` drained past it during upload) -- `index`
    // is kept in sync with removals, so a miss here means "no longer
    // relevant," not a bug.
    if (_item) _item.exif_populated = true;
  }

  // Checks `index`, not the upload-queue `items` array: `items` is
  // drained via `.splice(0)` when the batch uploads (see `uploadAll`),
  // so by the time uploading starts it's always empty -- `index` is the
  // only place a full, still-accurate "every item added" list survives
  // to this point.
  areAllItemsExifPopulated() {
    return Object.values(this.fileStore.index).every(
      (item) => item.exif_populated
    );
  }

  // EXIF extraction runs async per image, parallel with uploads --
  // nothing guarantees it finishes first, so GPS/date could lose the
  // race. Poll briefly instead of submitting mid-extraction. Bounded:
  // an image with no/unparseable EXIF doesn't dispatch "populated",
  // so MAX_EXIF_WAIT_ATTEMPTS caps the wait at 3s and submits anyway.
  afterBatchUploaded() {
    this.submitWhenExifReady();
  }

  submitWhenExifReady(attempt = 0) {
    if (this.areAllItemsExifPopulated() ||
      attempt >= this.constructor.MAX_EXIF_WAIT_ATTEMPTS) {
      this.block_form_submission = false;
      this.submitForm();
    } else {
      setTimeout(() => this.submitWhenExifReady(attempt + 1), 100);
    }
  }

  // FileStoreItem grows an EXIF-tracking flag on top of the base shape.
  FileStoreItem(file_or_url, uuid) {
    const item = super.FileStoreItem(file_or_url, uuid);
    item.exif_data = null;
    item.exif_populated = false; // check the async status of files
    return item;
  }
}
