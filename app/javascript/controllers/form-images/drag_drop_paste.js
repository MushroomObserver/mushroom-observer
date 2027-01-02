// Shared drag/drop/paste wiring for image-upload controllers. Binds
// dragover/dragenter/dragleave/drop on `dropZone` (toggling
// `dashed-border`, mo/_utilities.scss) and a document-level paste
// listener, both feeding dropped/pasted files to `addFiles`.
//
// Used by both form-images/base_controller.js (the multi-file
// carousel) and image-attachment_controller.js (the single-image
// select/confirm flow) -- the two controller families don't share a
// class hierarchy, so this is a plain function, not a shared base
// class. Returns an unbind function for the caller's disconnect().
export function bindDragDropPaste(dropZone, addFiles) {
  const dragover = (e) => {
    e.preventDefault();
    dropZone.classList.add('dashed-border');
    return false;
  };
  const dragenter = (e) => {
    e.preventDefault();
    e.stopPropagation();
    dropZone.classList.add('dashed-border');
    return false;
  };
  const dragleave = () => {
    dropZone.classList.remove('dashed-border');
  };
  const drop = (e) => {
    e.preventDefault();
    dropZone.classList.remove('dashed-border');
    if (e.dataTransfer.files.length > 0) addFiles(e.dataTransfer.files);
  };
  // Only claims the paste when the clipboard holds image files --
  // pasting text into the form's inputs must stay untouched.
  const paste = (e) => {
    const files = Array.from(e.clipboardData?.files || [])
      .filter((file) => file.type.startsWith('image/'));
    if (files.length === 0) return;
    e.preventDefault();
    addFiles(files);
  };

  dropZone.addEventListener('dragover', dragover);
  dropZone.addEventListener('dragenter', dragenter);
  dropZone.addEventListener('dragleave', dragleave);
  dropZone.addEventListener('drop', drop);
  document.addEventListener('paste', paste);

  return () => {
    dropZone.removeEventListener('dragover', dragover);
    dropZone.removeEventListener('dragenter', dragenter);
    dropZone.removeEventListener('dragleave', dragleave);
    dropZone.removeEventListener('drop', drop);
    document.removeEventListener('paste', paste);
  };
}
