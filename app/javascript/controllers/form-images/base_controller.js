import { Controller } from "@hotwired/stimulus"
import { get, post } from '@rails/request.js'
import { bindDragDropPaste } from "controllers/form-images/drag_drop_paste"

// Shared machinery for the form-images family of Stimulus controllers --
// today `form-images/observation_controller.js` (Observation's form,
// EXIF/GPS on top of this) and `form-images/glossary_term_controller.js`
// (GlossaryTerm's upload carousel). Drag/drop and paste live here since
// both forms offer them. Each concrete controller still registers under
// its own Stimulus identifier (`form-images--observation`,
// `form-images--glossary-term`),
// configured per instance via data attributes on the controller's root
// element -- `get_template_uri` (the per-item carousel-slide template
// endpoint, generalized by `target_type`) and `record_param` (the
// top-level params key the slide's fields and thumb radio are
// namespaced under, e.g. "observation" or "glossary_term" -- see
// FieldProxy.image_proxy).
//
// On select, a file is only previewed and its fields revealed --
// nothing uploads yet. The actual upload is triggered by the page's
// main Save/Create button (see set_bindings' form.onsubmit), and runs
// through the worker pool below rather than one request at a time:
// uploads run concurrently (#5238), but unthrottled concurrency once
// hung the production server, so any multi-file upload path needs this
// cap, not just Observation's.
const internalConfig = {
  block_form_submission: true,
  content: document.getElementById('content'),
  upload_image_uri: "/images/uploads",
  dots: [".", "..", "..."],
  localized_text: {
    uploading_text: "Uploading",
    image_too_big_text: "This image is too large. Image files must be less than 20Mb.",
    creating_observation_text: "Creating Observation...",
    months: "January, February, March, April, May, June, July, August, September, October, November, December",
    show_on_map: "Show on map",
    something_went_wrong: "Something went wrong while uploading image."
  }
}

export default class BaseImageUploadController extends Controller {
  static targets = ["form", "carousel", "item", "thumbnail", "removeImg",
    "goodImageIds", "reusedImageIds"]

  static MAX_CONCURRENT_UPLOADS = 3

  connect() {
    this.element.dataset.formImages = "connected";

    Object.assign(this, internalConfig);
    Object.assign(this.localized_text,
      JSON.parse(this.element.dataset.localization));
    this.get_template_uri = this.element.dataset.getTemplateUri;
    this.record_param = this.element.dataset.recordParam;

    this.form = this.element;
    this.drop_zone = this.formTarget;
    this.submit_buttons = this.element.querySelectorAll('button[type="submit"]');
    // Phlex renders `data: { upload_max_size: }` as `dataset.uploadMaxSize`
    // (camelCase), not `dataset.upload_max_size` -- the old underscore
    // key was always undefined, so the size-limit check went
    // silently unenforced. Number() so the comparison is numeric.
    this.max_image_size = Number(this.element.dataset.uploadMaxSize);

    this.fileStore = { items: [], index: {} }

    this.set_bindings();
  }

  carouselTargetConnected() {
    this.sortCarousel();
  }

  // Doing this rather than stimulus actions on the form element, because
  // there are so many, and this gives finer-grain control (e.g. dragenter,
  // in bindDragDropPaste)
  set_bindings() {
    // make sure submit buttons are enabled when the dom is loaded
    this.submit_buttons.forEach((element) => {
      element.disabled = false;
    });
    // ...and the rest of the form is interactive (a Turbo-swapped-in
    // form after a validation failure is a fresh element, but this
    // covers it explicitly rather than relying on that).
    this.form.inert = false;
    this.form.removeAttribute('aria-busy');
    // Captured so a failed upload (handleUploadFailures) can restore
    // the "Create"/"Save changes" text -- uploadAll swaps it to the
    // uploading_text for the upload window, and there's otherwise no
    // way back to what the button said before.
    this.original_button_labels = new Map(
      Array.from(this.submit_buttons).map(
        (el) => [el, el.tagName === 'BUTTON' ? el.textContent : el.value]
      )
    );

    // Detect when a user submits the form; includes upload logic
    this.form.onsubmit = (event) => {
      if (this.block_form_submission) {
        this.uploadAll();
        return false;
      }
      return true;
    };

    // Drag/drop/paste, on the form-target element -- the whole form
    // for Observation, the carousel's container for GlossaryTerm.
    this.unbindDragDropPaste = bindDragDropPaste(
      this.drop_zone, (files) => this.addFiles(files)
    );
  }

  disconnect() {
    this.unbindDragDropPaste();
  }

  addSelectedFiles(event) {
    // Get the files from the browser
    const files = event.target.files;
    this.addFiles(files);
    event.target.value = "";
  }

  /*********************/
  /*     FileStore     */
  /*********************/
  // Container for the image files.

  addFiles(files) {
    // loop through attached FileList.
    // FileList is a peculiar object: { 0: File, 1: File, length: 2 }
    for (let i = 0; i < files.length; i++) {
      // uuid is used as the index for the ruby form template. // **
      const _item = this.FileStoreItem(files[i], this.generateUUID());
      this.loadAndDisplayItem(_item, i);

      this.fileStore.items.push(_item)
      this.fileStore.index[_item.uuid] = _item
    }
  }

  addUrl(url) {
    // check if the url is already in the fileStore
    if (this.fileStore.items.find((item) => item.url === url) == undefined) {
      const _item = this.FileStoreItem(url, this.generateUUID());
      this.loadAndDisplayItem(_item, 0);

      this.fileStore.items.push(_item);
      this.fileStore.index[_item.uuid] = _item
    }
  }

  // remove all the images as they were uploaded. unused
  removeAll() {
    // or maybe bump the item from the fileStore.items? indexOf and splice
    this.fileStore.items.forEach((item) => { this.removeItem(item) });
  }

  uploadAll() {
    // Block submission entirely if any pending image is over the size
    // limit, rather than silently dropping it and stalling the upload
    // queue on a failed empty POST (issue #4872). Report every offending
    // file by name so the user knows exactly what to fix.
    const _oversized = this.fileStore.items.filter(
      (item) => item.file_size > this.max_image_size
    );
    if (_oversized.length > 0) {
      this.reportOversizedItems(_oversized);
      return false;
    }

    // disable submit and remove image buttons during upload process,
    // and show the uploading label.
    this.submit_buttons.forEach((element) => {
      element.disabled = true;
      this.setButtonLabel(element, this.localized_text.uploading_text + '...');
    });
    // Note that remove image links are not present at initialization.
    // Disabled, not hidden (issue #5068 option 1) -- an image mid-write
    // shouldn't be removable, but the carousel item it belongs to stays
    // visible until navigation.
    this.removeImgTargets.forEach((elem) => {
      elem.disabled = true;
    });

    // Locks the whole form, not just the buttons -- values serialize
    // at the deferred requestSubmit(), so anything editable during
    // upload could race it. `inert` blocks interaction without
    // excluding fields from serialization (unlike `disabled`), and
    // doesn't block this controller's own JS writes while inert.
    this.form.inert = true;
    this.form.setAttribute('aria-busy', 'true');

    // Upload the whole queue concurrently (#5238) rather than one image
    // at a time. Snapshot the items (in selection order) off the queue.
    const _items = this.fileStore.items.splice(0);
    if (_items.length === 0) {
      this.afterBatchUploaded();
    } else {
      this.uploadBatch(_items);
    }

    return false;
  }

  // Show a prominent, blocking message naming each file that exceeds the
  // upload size limit, so an over-limit photo can never be mistaken for a
  // successful upload (issue #4872). The message text carries the limit;
  // we append the offending file names.
  reportOversizedItems(items) {
    const _names = items.map((item) => item.file_name).join("\n");
    alert(`${this.localized_text.image_too_big_text}\n\n${_names}`);
  }

  // Upload every image in the batch concurrently (capped), then submit.
  // good_images is assembled from the succeeded items in their original
  // selection order -- not completion order -- so parallel uploads don't
  // reorder the record's images. On any failure the form is
  // recovered and only the failed items are re-queued (#5238).
  async uploadBatch(items) {
    const _failed = await this.runUploads(
      items, this.constructor.MAX_CONCURRENT_UPLOADS
    );

    const _ids = items.filter((item) => item.uploaded_image).
      map((item) => item.uploaded_image.id);
    _ids.forEach((id) => this.addGoodImageId(id));

    if (_failed.length > 0) {
      // _failed is in completion order (runUploads' workers push as
      // each settles), not selection order -- restore items' order so
      // a retry re-uploads failed photos in the order they were
      // picked, not scrambled by which one happened to fail first.
      const _failedSet = new Set(_failed);
      this.handleUploadFailures(items.filter((item) => _failedSet.has(item)));
    } else {
      this.submit_buttons.forEach((element) => {
        this.setButtonLabel(element,
          this.localized_text.creating_observation_text);
      });
      this.afterBatchUploaded();
    }
  }

  // Run uploadItem over `items` with at most `limit` uploads in flight.
  // Returns the items that failed. A fixed pool of `limit` workers each
  // pull the next item off a shared queue until it drains.
  async runUploads(items, limit) {
    const _queue = items.slice();
    const _failed = [];
    const _worker = async () => {
      let _item;
      while ((_item = _queue.shift())) {
        const _ok = await this.uploadItem(_item);
        if (!_ok) _failed.push(_item);
      }
    };
    const _count = Math.min(limit, _queue.length);
    await Promise.all(Array.from({ length: _count }, _worker));
    return _failed;
  }

  // Called once the whole batch (if any) has uploaded successfully.
  // Observation's subclass overrides this to poll for EXIF extraction
  // first (see observation_controller.js#submitWhenExifReady) --
  // GlossaryTerm has no EXIF wiring, so submitting right away is correct.
  afterBatchUploaded() {
    this.block_form_submission = false;
    this.submitForm();
  }

  // Deferred via setTimeout: a batch-upload callback sometimes calls
  // this synchronously from inside the original onsubmit handler -- a
  // same-stack requestSubmit() re-enters mid-submission and the
  // spec's reentrancy guard silently no-ops it. requestSubmit(),
  // unlike form.submit(), dispatches a submit event Turbo needs.
  submitForm() {
    setTimeout(() => this.form.requestSubmit(), 0);
  }

  /*********************/
  /*   FileStoreItem   */
  /*********************/
  // This is a temporary object representing the file.
  // When initializing, also loadAndDisplayItem(item)
  FileStoreItem(file_or_url, uuid) {
    const item = {};

    if (typeof file_or_url == "string") {
      item.is_file = false;
      item.url = file_or_url;
      item.file_name = decodeURI(file_or_url.replace(/.*\//, ""));
      item.file_size = 0;
    } else {
      item.is_file = true;
      item.file = file_or_url;
      item.file_name = file_or_url.name;
      item.file_size = file_or_url.size;
    }
    item.uuid = uuid;
    item.dom_element = null;
    item.thumbnail_element = null;
    return item;
  }

  // requestjs-rails fetches the carousel-item template (image + its
  // form) and the thumbnail template; it calls renderStreamMessage on
  // the response, so Turbo appends it automatically, and
  // itemTargetConnected populates it with the file data.
  async loadAndDisplayItem(item, i) {
    const _file_size = item.is_file ?
      Math.floor((item.file_size / 1024)) + "kb" : "";
    const response = await get(this.get_template_uri,
      {
        contentType: "text/html",
        responseKind: "turbo-stream",
        query: {
          index: i,
          img_id: item.uuid,
          file_name: item.file_name,
          file_size: _file_size
        }
      });

    if (response.ok) {
      const html = await response.text
      if (html) {
        // handling it with itemTargetConnected callback
      }
    } else {
      console.log(`got a ${response.status}`);
    }
  }

  // Stimulus "target callback" on carousel item added.
  // When Turbo appends the carousel item to the page, we need to
  // - re-sort the carousel
  // - read the file with FileReader to display the image
  // Idempotent: a "good" item's id is already here at initial page
  // render. A reuse pick turbo_stream-inserts a "good" item after
  // load, so its id needs adding -- this guards against double-adding
  // the ids that were already there.
  addGoodImageId(id) {
    const _ids = this.goodImageIdsTarget.value.split(" ").filter(Boolean);
    if (_ids.includes(String(id))) return;

    this.goodImageIdsTarget.value = [..._ids, id].join(" ");
  }

  removeGoodImageId(id) {
    const _ids = this.goodImageIdsTarget.value.split(" ").filter(Boolean);
    this.goodImageIdsTarget.value =
      _ids.filter((existing) => existing !== String(id)).join(" ");
  }

  addReusedImageId(id) {
    if (!this.hasReusedImageIdsTarget) return;

    const _ids = this.reusedImageIdsTarget.value.split(" ").filter(Boolean);
    if (_ids.includes(String(id))) return;

    this.reusedImageIdsTarget.value = [..._ids, id].join(" ");
  }

  // A reuse pick renders as a plain "good" item (so it gets the same
  // EXIF/geocode treatment as any already-attached image -- see
  // item_templates_controller.rb) but carries data-reused="true" so
  // its id lands in good_image_ids (newly, since it wasn't there at
  // page load) and in reused_image_ids (for log_reuse_for at save).
  registerReuseIfNeeded(element) {
    if (element.dataset.reused !== "true") return;

    const id = element.dataset.imageUuid;
    this.addGoodImageId(id);
    this.addReusedImageId(id);
  }

  itemTargetConnected(itemElement) {
    itemElement.dataset.formImagesItem = "connected";
    this.sortCarousel(this.newlyAddedUuid(itemElement));
    if (itemElement.dataset.imageStatus == "good") {
      this.registerReuseIfNeeded(itemElement);
      return;
    }

    // Attach a reference to the dom element to the item object so we can
    // populate the item object as well as the element
    const item = this.findFileStoreItem(itemElement);
    if (!item) {
      console.error("Could not find FileStore item for carousel item", {
        uuid: itemElement.dataset.imageUuid,
        fileStore: this.fileStore
      });
      return;
    }
    item.dom_element = itemElement;

    if (item.file_size > this.max_image_size)
      itemElement.querySelector('.warn-text').innerText =
        this.localized_text.image_too_big_text;

    // uses FileReader to load image as base64 async and set the img src
    this.setImgSrc(item, itemElement);
  }

  thumbnailTargetConnected(thumbElement) {
    thumbElement.dataset.formImagesThumbnail = "connected";
    if (thumbElement.dataset.imageStatus == "good") {
      this.sortCarousel(this.newlyAddedUuid(thumbElement));
      return;
    }

    // Attach it to the FileStore item if there is one,
    const item = this.findFileStoreItem(thumbElement);
    if (!item) {
      console.error("Could not find FileStore item for thumbnail", {
        uuid: thumbElement.dataset.imageUuid,
        fileStore: this.fileStore
      });
      return;
    }
    item.thumbnail_element = thumbElement;
    this.setImgSrc(item, thumbElement);
    this.sortCarousel(this.newlyAddedUuid(thumbElement));
  }

  // Items/thumbnails are appended, so a pre-existing attached image
  // (status "good", not a reuse pick) connecting at page load must
  // not steal the active slide from the carousel's first item --
  // only a genuinely new item (a pending upload, or a fresh reuse
  // pick) should become the active slide.
  newlyAddedUuid(element) {
    const _isNew = element.dataset.imageStatus !== "good" ||
      element.dataset.reused === "true";
    return _isNew ? element.dataset.imageUuid : null;
  }

  // Adjust the carousel controls and indicators for the new/removed item.
  // Can't bind to targetDisconnected because there are two targets to remove.
  sortCarousel(newItemUuid = null) {
    const items = this.carouselTarget.querySelectorAll('.carousel-item'),
      indicators = this.carouselTarget.querySelectorAll('.carousel-indicator'),
      _active = this.carouselTarget.querySelectorAll('.active');

    // Remove all active classes from items and indicators
    _active.forEach((elem) => { elem.classList.remove('active') });

    // Activate the newly added item/indicator if given, else default
    // to the first (initial page load, or after a removal).
    const _activeItem = newItemUuid &&
      [...items].find((item) => item.dataset.imageUuid === newItemUuid);
    const _activeIndicator = newItemUuid &&
      [...indicators].find((ind) => ind.dataset.imageUuid === newItemUuid);
    (_activeItem || items[0])?.classList?.add('active');
    (_activeIndicator || indicators[0])?.classList?.add('active');

    this.showOrHideCarouselControls();
    this.resortCarouselIndicators(items, indicators);
  }

  // Show or hide the controls, depending on the total.
  showOrHideCarouselControls() {
    const _items = this.carouselTarget.querySelectorAll('.carousel-item'),
      _indicontrols = this.carouselTarget.querySelector('#added_thumbnails'),
      _controls = this.carouselTarget.querySelectorAll('.carousel-control'),
      _count = _items.length;

    if (_count > 1) {
      _indicontrols?.classList.remove('d-none');
      _controls.forEach((control) => control.classList.remove('d-none'));
    } else {
      _indicontrols?.classList.add('d-none');
      _controls.forEach((control) => control.classList.add('d-none'));
    }
  }

  // Required because thumbnails may load out of order of items.
  // This resorts based on the order of the items in the carousel, and sets
  // the slideTo attribute of the indicators to match the new order.
  resortCarouselIndicators(items, indicators) {
    // This could load on item or indicator, and one may be ahead of other.
    if (items.length == 0 || indicators.length == 0 ||
      items.length !== indicators.length) return;

    const _new_ordering = [],
      _indicontrols = this.carouselTarget.querySelector('.carousel-indicators');

    items.forEach((item, i) => {
      _new_ordering[i] =
        [...indicators].filter((indicator) => {
          return indicator.dataset.imageUuid == item.dataset.imageUuid
        })[0];
    });
    indicators.forEach((_indicator, i) => {
      _new_ordering[i].dataset.slideTo = i;
      _indicontrols.appendChild(_new_ordering[i]);
    });
  }

  // This is for removing an image that hasn't been uploaded yet.
  // Carousel gets sorted out separately by the itemTargetDisconnected callback.
  removeClickedItem(event) {
    const _item = this.findFileStoreItem(event.target);
    this.removeItem(_item);
  }

  // Detaches an already-attached image (not a fileStore item) on the
  // edit form -- removes the carousel item and its id from
  // good_images, no effect until submit. If its thumb radio was the
  // checked one, nothing stays checked; the hidden sidecar with
  // value="" wins on submit, clearing thumb_image_id server-side.
  removeAttachedItem(event) {
    const _good_images = this.goodImageIdsTarget.value,
      _good_image_vals = _good_images.split(" "),
      // event.target may be a nested span without data, so get data from button
      _image_id = event.target.closest("button").dataset.imageId;

    const _new = _good_image_vals.filter(item => item !== _image_id).join(" ");
    this.goodImageIdsTarget.value = _new;

    document.getElementById("carousel_item_" + _image_id).remove();
    document.getElementById("carousel_thumbnail_" + _image_id).remove();

    // Re-sort the carousel
    this.sortCarousel();
  }

  // "closest" works even if the element is the item itself.
  findFileStoreItem(element) {
    if (this.fileStore == undefined) return;

    const _identifiable = element.closest(".carousel-item") ??
      element.closest(".carousel-indicator");

    // `index` (keyed by uuid), not `items` -- `items` is a draining
    // upload queue and may no longer hold this item by the time this
    // is called.
    return this.fileStore.index[_identifiable?.dataset?.imageUuid];
  }

  // This gives the img src a base64 string, or the url.
  // In most cases it's the base64, which is as long as the file.
  // That's why we can't send the src attribute to the template call
  // to get a complete layout; it has to be added by JS.
  setImgSrc(item, element) {
    // find the image element in carousel-item
    const _img = element.querySelector('.set-src');

    if (item.is_file) {
      const fileReader = new FileReader();

      fileReader.onload = (fileLoadedEvent) => {
        // set the src to base64 img url
        _img.setAttribute('src', fileLoadedEvent.target.result);
      };

      fileReader.readAsDataURL(item.file);
    } else {
      _img.setAttribute('src', item.url)
        .onerror = () => {
          alert("Couldn't read image from: " + item.url);
          this.removeItem(item);
        };
    }
  }

  // Get the info straight from the form inputs. Matched by id suffix,
  // not the full id, so this works regardless of the record-type
  // namespace prefix the fields were rendered under (FieldProxy.image_proxy).
  getUserEnteredInfo(item) {
    const _elem = item.dom_element,
      day = _elem.querySelector('[id$="when_3i"]').value,
      month = _elem.querySelector('[id$="when_2i"]').value,
      year = _elem.querySelector('[id$="when_1i"]').value,
      license = _elem.querySelector('[id$="license_id"]').value,
      notes = _elem.querySelector('[id$="notes"]').value,
      copyright_holder = _elem.querySelector('[id$="copyright_holder"]').value;

    return { day, month, year, license, notes, copyright_holder };
  }

  // Because it can't be a form (within a form), we build formData manually.
  asFormData(item) {
    const _info = this.getUserEnteredInfo(item),
      _fd = new FormData();

    if (item.file_size > this.max_image_size)
      return null;

    if (item.is_file)
      _fd.append("image[file]", item.file, item.file_name);
    else
      _fd.append("image[url]", item.url);
    _fd.append("image[when(3i)]", _info.day);
    _fd.append("image[when(2i)]", _info.month);
    _fd.append("image[when(1i)]", _info.year);
    _fd.append("image[notes]", _info.notes);
    _fd.append("image[copyright_holder]", _info.copyright_holder);
    _fd.append("image[license_id]", _info.license);
    _fd.append("image[original_name]", item.file_name);
    return _fd;
  }

  // Image fields nest inside the form, so there's no form to submit --
  // builds a FormData object by hand. On success, remembers the image
  // on the item (uploadBatch assembles good_images from these) and
  // swaps the overlay to a checkmark. Doesn't chain to the next item --
  // runUploads owns the queue.
  async uploadItem(item) {
    this.showUploadSpinner(item);

    const _formData = this.asFormData(item);
    // asFormData returns null for an over-limit file. uploadAll blocks
    // these up front (issue #4872), so this is a belt-and-suspenders guard:
    // skip the pointless empty POST and treat the item as done.
    if (_formData === null) return true;

    try {
      const response = await post(this.upload_image_uri,
        { body: _formData, responseKind: "json" });
      if (response.ok) {
        const image = await response.json;
        if (image) {
          item.uploaded_image = image;
          this.updateThumbRadio(item, image);
          this.showUploadCheckmark(item);
          return true;
        }
      }
      console.log(`got a ${response.status}`);
    } catch (_e) {
      console.log(`image upload failed: ${_e}`);
    }
    this.hideUploadSpinner(item);
    return false;
  }

  // uploadAll's inert lock is normally undone when the batch
  // succeeds (uploadBatch -> afterBatchUploaded) or a fresh connect
  // after a Turbo-swapped form -- neither happens on failure, since
  // the form doesn't submit. Re-queues the failed items
  // (snapshotted off fileStore.items) so Create/Save retries just those.
  handleUploadFailures(items) {
    // Re-queue the failed items (their successful siblings already added
    // their ids to good_images) so clicking Create/Save again retries only
    // those, then unlock the form the batch had left inert. One
    // unshift(...items) call, not a per-item loop -- unshifting items
    // one at a time reverses whatever order `items` arrived in.
    this.fileStore.items.unshift(...items);

    this.form.inert = false;
    this.form.removeAttribute('aria-busy');
    this.submit_buttons.forEach((element) => {
      element.disabled = false;
      this.setButtonLabel(element, this.original_button_labels.get(element));
    });
    this.removeImgTargets.forEach((elem) => {
      elem.disabled = false;
    });

    const _names = items.map((item) => item.file_name).join("\n");
    alert(`${this.localized_text.something_went_wrong}\n\n${_names}`);
  }

  // Counterpart to showUploadSpinner -- a failed item shouldn't be
  // left looking like it's still uploading.
  hideUploadSpinner(item) {
    const overlay = item.dom_element?.querySelector('.upload-status-overlay');
    if (!overlay) return;

    overlay.classList.add('d-none');
  }

  // Upload-in-progress feedback (issue #5068 option 1): show the
  // spinner overlay on this item. Uploads run concurrently now (#5238),
  // so several items may show a spinner at once. The overlay's own
  // translucent background dims the photo underneath; the carousel item
  // itself stays visible throughout.
  showUploadSpinner(item) {
    const overlay = item.dom_element?.querySelector('.upload-status-overlay');
    if (!overlay) return;

    overlay.classList.remove('d-none');
  }

  // Swap the same overlay from spinner to checkmark on success, rather
  // than hiding the carousel item (the old behavior) -- the gallery no
  // longer visibly empties out item-by-item as uploads finish.
  showUploadCheckmark(item) {
    const overlay = item.dom_element?.querySelector('.upload-status-overlay');
    if (!overlay) return;

    overlay.querySelector('.upload-status-spinner')?.classList.add('d-none');
    overlay.querySelector('.upload-status-check')?.classList.remove('d-none');
  }

  // Points the carousel-item's thumb radio (value, id, label's for=)
  // at the server's image id -- good_images is assembled separately
  // by uploadBatch. Before this, the radio's value/id were a
  // placeholder ("true"/a client UUID); switching to the image's id
  // keeps the submitted thumb_image_id and the label's for= correct.
  // `record_param` (e.g. "observation"/"glossary_term") is read from
  // the controller's own data attribute -- see FieldProxy.image_proxy
  // for the matching server-side namespace.
  updateThumbRadio(item, image) {
    const _radio = item.dom_element.querySelector(
      `input[type="radio"][name="${this.record_param}[thumb_image_id]"]`
    );
    const _label = _radio.closest("label");
    const _new_id = `thumb_image_id_${image.id}`;

    _radio.value = image.id;
    _radio.id = _new_id;
    if (_label) _label.htmlFor = _new_id;
  }

  removeItem(item) {
    // remove element from the dom;
    item.dom_element.remove();
    item.thumbnail_element.remove();

    // A partially-failed batch re-enables the remove button on its
    // successful siblings (handleUploadFailures) -- their id already
    // landed in good_image_ids (uploadBatch), so removing one here
    // has to strip it back out, or a "removed" image still attaches.
    if (item.uploaded_image) this.removeGoodImageId(item.uploaded_image.id);

    // remove item from items
    const idx = this.fileStore.items.indexOf(item);
    if (idx > -1)
      this.fileStore.items.splice(idx, 1);
    delete this.fileStore.index[item.uuid];

    // Re-sort the carousel
    this.sortCarousel();
  }

  /*********************/
  /*      Helpers      */
  /*********************/

  // Phlex renders submit buttons as <button>, not <input> -- setting
  // .value on a <button> is a no-op for its displayed text (.value is
  // only its submitted form value there).
  setButtonLabel(button, text) {
    if (button.tagName === 'BUTTON') {
      button.textContent = text;
    } else {
      button.value = text;
    }
  }

  generateUUID() {
    return 'xxxxxxxxxxxx4xxxyxxxxxxxxxxxxxxx'.replace(/[xy]/g, function (c) {
      const r = Math.random() * 16 | 0, v = c == 'x' ? r : (r & 0x3 | 0x8);
      return v.toString(16);
    });
  }
}
