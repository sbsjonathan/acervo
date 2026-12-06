export function createPhotoViewer({ replacePhoto, deletePhoto, describeDeletion, archivePhoto, describeArchive, report }) {
  const byId = id => document.getElementById(id);
  const viewer = byId('detail-dialog');
  const preview = byId('detail-image');
  const toggle = byId('detail-actions-toggle');
  const menu = byId('photo-actions');
  const picker = byId('replacement-file');
  const confirm = byId('delete-confirm');
  const confirmButton = byId('confirm-delete');
  const cancelButton = byId('cancel-delete');
  const feedback = byId('detail-feedback');
  const pending = new Map();
  let viewed = null;
  let menuImage = null;
  let pickerImage = null;
  let confirmedAction = null;
  let feedbackTimer;

  function showMessage(message = '', duration = 0) {
    clearTimeout(feedbackTimer);
    feedback.textContent = message;
    feedback.hidden = !message;
    if (duration) feedbackTimer = setTimeout(() => showMessage(), duration);
  }

  function updateActions() {
    const busy = pending.has(viewed?.id);
    toggle.disabled = !viewed || busy;
    toggle.setAttribute('aria-busy', String(busy));
  }

  function open(image) {
    viewed = image;
    preview.alt = image.parentId ? (image.title || 'Variação da capa') : `Foto do álbum ${String(image.slot).padStart(2, '0')}`;
    preview.src = image.src;
    updateActions();
    showMessage(pending.get(image.id));
    viewer.showModal();
  }

  async function apply(image, progress, operation, remove = false) {
    if (pending.has(image.id)) return;
    pending.set(image.id, progress);
    updateActions();
    if (viewed === image && viewer.open) showMessage(progress);
    try {
      const message = await operation();
      if (viewed === image && viewer.open) {
        if (remove) {
          viewer.close();
          report(image, message);
        } else {
          preview.src = image.src;
          showMessage(message, 2500);
        }
      } else {
        report(image, message);
      }
    } catch (error) {
      if (viewed === image && viewer.open && !error.dismissViewer) {
        // The server may have returned the current file after a conflicting edit.
        preview.src = image.src;
        showMessage(error.message);
      } else {
        if (viewed === image && viewer.open) viewer.close();
        report(image, error.message, true);
      }
    } finally {
      pending.delete(image.id);
      updateActions();
    }
  }

  toggle.addEventListener('click', () => {
    if (!viewer.open || !viewed || pending.has(viewed.id)) return;
    menuImage = viewed;
    picker.value = '';
    byId('archive-label').textContent = viewed.parentId ? 'Arquivar foto' : 'Arquivar álbum';
    showMessage();
    menu.showModal();
    toggle.setAttribute('aria-expanded', 'true');
  });
  byId('cancel-photo-actions').addEventListener('click', () => menu.close());
  menu.addEventListener('close', () => {
    if (menu.open) return;
    menuImage = null;
    toggle.setAttribute('aria-expanded', 'false');
  });

  // The native file input is the tap target. Pin the image before iOS opens Photos.
  picker.addEventListener('click', () => { pickerImage = menuImage; });
  picker.addEventListener('cancel', () => { pickerImage = null; });
  picker.addEventListener('change', () => {
    const image = pickerImage ?? menuImage;
    const file = picker.files?.[0];
    picker.value = '';
    pickerImage = null;
    if (!image || !file) return;
    if (menu.open && menuImage === image) menu.close();
    void apply(image, 'Substituindo foto…', () => replacePhoto(image, file));
  });

  function requestConfirmation(action) {
    const image = menuImage;
    if (!image || !menu.open) return;
    menu.close();
    const archive = action === 'archive';
    const title = byId('delete-title');
    try {
      if (archive) {
        const { description, paths } = describeArchive(image);
        title.textContent = image.parentId ? 'Arquivar esta foto?' : 'Arquivar este álbum?';
        byId('delete-description').textContent = description;
        const progress = image.parentId ? 'Arquivando foto…' : 'Arquivando álbum…';
        confirmedAction = () => apply(image, progress, () => archivePhoto(image, paths), true);
      } else {
        title.textContent = 'Apagar esta foto?';
        byId('delete-description').textContent = describeDeletion(image);
        const path = image.storagePath;
        confirmedAction = () => apply(image, 'Apagando foto…', () => deletePhoto(image, path), true);
      }
    } catch (error) {
      confirmedAction = null;
      showMessage(error.message);
      return;
    }
    confirmButton.textContent = archive ? 'Arquivar' : 'Apagar foto';
    confirm.dataset.action = action;
    confirm.showModal();
    cancelButton.focus({ preventScroll: true });
  }
  byId('delete-detail').addEventListener('click', () => requestConfirmation('delete'));
  byId('archive-detail').addEventListener('click', () => requestConfirmation('archive'));
  cancelButton.addEventListener('click', () => confirm.close());
  confirm.addEventListener('close', () => {
    if (!confirm.open) confirmedAction = null;
  });
  confirmButton.addEventListener('click', () => {
    const action = confirmedAction;
    if (!confirm.open || !action) return;
    confirmedAction = null;
    confirm.close();
    void action();
  });

  viewer.querySelector('[data-close]').addEventListener('click', () => viewer.close());
  viewer.addEventListener('close', () => {
    if (viewer.open) return;
    if (menu.open) menu.close();
    if (confirm.open) confirm.close();
    viewed = null;
    preview.removeAttribute('src');
    showMessage();
  });

  return { open };
}
