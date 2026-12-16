(() => {
  const STORAGE_KEY = 'moh-pos-fresh-v1';
  const $ = (id) => document.getElementById(id);
  const status = $('backupStatus');
  const download = $('downloadPosBackup');
  const fileInput = $('restorePosBackup');
  const restore = $('restorePosBackupBtn');
  if (!download || !fileInput || !restore) return;

  function say(message, isError = false) {
    if (status) {
      status.textContent = message;
      status.style.color = isError ? '#ff8a8a' : '#9fcfff';
    }
  }

  function readCurrentData() {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) throw new Error('No POS data was found in this browser.');
    const data = JSON.parse(raw);
    if (!data || typeof data !== 'object' || Array.isArray(data)) throw new Error('POS data format is not valid.');
    return data;
  }

  download.addEventListener('click', () => {
    try {
      const data = readCurrentData();
      const backup = {
        app: 'MALL OF HADI POS SYSTEM',
        formatVersion: 1,
        exportedAt: new Date().toISOString(),
        data
      };
      const blob = new Blob([JSON.stringify(backup, null, 2)], { type: 'application/json' });
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = 'MALL-OF-HADI-POS-Backup-' + new Date().toISOString().slice(0, 10) + '.json';
      document.body.appendChild(a);
      a.click();
      a.remove();
      URL.revokeObjectURL(url);
      say('Backup downloaded successfully. Keep this file somewhere safe.');
    } catch (error) {
      say(error.message || 'Could not create backup.', true);
    }
  });

  restore.addEventListener('click', async () => {
    const file = fileInput.files && fileInput.files[0];
    if (!file) return say('Please choose a backup JSON file first.', true);
    try {
      const text = await file.text();
      const parsed = JSON.parse(text);
      const data = parsed && parsed.app === 'MALL OF HADI POS SYSTEM' ? parsed.data : parsed;
      const required = ['products', 'suppliers', 'stock', 'sales', 'returns', 'book'];
      if (!data || typeof data !== 'object' || Array.isArray(data) ||
          !required.every((key) => Array.isArray(data[key])) ||
          !Number.isFinite(Number(data.nextBill)) || !Number.isFinite(Number(data.nextSku))) {
        throw new Error('This file does not look like a valid MALL OF HADI POS backup.');
      }
      const confirmed = window.confirm(
        'Restore this backup?\n\nThis will REPLACE the POS data currently saved on this computer. Download a backup of the current data first if you need it.'
      );
      if (!confirmed) return;
      localStorage.setItem(STORAGE_KEY, JSON.stringify(data));
      say('Backup restored. Reloading POS...');
      window.setTimeout(() => window.location.reload(), 700);
    } catch (error) {
      say(error.message || 'Could not restore this backup.', true);
    }
  });
})();
