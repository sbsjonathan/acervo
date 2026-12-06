// The server accepts cleanupOnly exclusively for the recorded file of a completed deletion.
const prefixFor = url => `acervo-limpeza-v1:${url}:`;

async function cleanFile(source, key, image) {
  try {
    const result = await source.deleteImage({ image, cleanupOnly: true });
    if (result.cleanupPending) return;
  } catch (error) {
    if (error.status !== 404) return;
  }
  try { localStorage.removeItem(key); } catch {}
}

export function scheduleFileCleanup(source, url, image) {
  const key = prefixFor(url) + image.id;
  try { localStorage.setItem(key, image.storagePath); } catch {}
  setTimeout(() => void cleanFile(source, key, image), 5000);
}

export async function resumeFileCleanup(source, url) {
  const prefix = prefixFor(url);
  const jobs = [];
  try {
    for (let i = 0; i < localStorage.length; i++) {
      const key = localStorage.key(i);
      if (key?.startsWith(prefix)) jobs.push([key, { id: key.slice(prefix.length), storagePath: localStorage.getItem(key) }]);
    }
  } catch { return; }
  for (const [key, image] of jobs) await cleanFile(source, key, image);
}
