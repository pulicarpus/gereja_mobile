import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
// Scan surat: aturan Storage folder surat/ (docs/storage_rules_surat.rules).
// npm run test:storage   (menyalin ../storage_rules_surat.rules ke storage.rules lalu menjalankan emulator)
import { readFileSync } from 'node:fs';
const env = await initializeTestEnvironment({
  projectId: 'demo-gkii',
  firestore: { host: '127.0.0.1', port: 8085, rules: "rules_version = '2'; service cloud.firestore { match /databases/{d}/documents { match /{p=**} { allow read, write: if false; } } }" },
  storage: { host: '127.0.0.1', port: 9199, rules: readFileSync('../storage_rules_surat.rules', 'utf8') },
});
let pass = 0, fail = 0;
async function t(name, f) { try { await f(); pass++; } catch (e) { fail++; console.log('FAIL', name, '-', e.message); } }
await env.withSecurityRulesDisabled(async (c) => {
  const d = c.firestore();
  await d.doc('users/admin1').set({ role: 'admin', churchId: 'C1' });
  await d.doc('users/admin2').set({ role: 'admin', churchId: 'C2' });
  await d.doc('users/jemaat').set({ role: 'user', churchId: 'C1' });
  await d.doc('users/blokir').set({ role: 'admin', churchId: 'C1', isBlocked: true });
  await d.doc('users/boss').set({ role: 'superadmin' });
  await d.doc('users/bpd').set({ role: 'user', adminDaerahArea: 'Kapuas  Hulu' });
});
const jpg = new Uint8Array([255, 216, 255, 224, 1, 2, 3]);
const st = (uid) => (uid ? env.authenticatedContext(uid) : env.unauthenticatedContext()).storage();
const J = 'surat/jemaat/C1/surat_masuk/S1/1_1.jpg', D = 'surat/daerah/kapuas hulu/surat_keluar/S2/1_1.jpg';
const up = (uid, path, data = jpg, contentType = 'image/jpeg') => st(uid).ref(path).put(data, { contentType });
await t('admin gereja unggah scan', () => assertSucceeds(up('admin1', J)));
await t('admin gereja lihat scan', () => assertSucceeds(st('admin1').ref(J).getDownloadURL()));
await t('superadmin lihat scan', () => assertSucceeds(st('boss').ref(J).getMetadata()));
await t('jemaat biasa tidak bisa lihat', () => assertFails(st('jemaat').ref(J).getDownloadURL()));
await t('jemaat biasa tidak bisa unggah', () => assertFails(up('jemaat', 'surat/jemaat/C1/surat_masuk/S1/x.jpg')));
await t('admin gereja lain ditolak', () => assertFails(st('admin2').ref(J).getMetadata()));
await t('akun diblokir ditolak', () => assertFails(up('blokir', 'surat/jemaat/C1/surat_masuk/S1/y.jpg')));
await t('tanpa login ditolak', () => assertFails(st(null).ref(J).getMetadata()));
await t('bukan foto/PDF ditolak', () => assertFails(up('admin1', 'surat/jemaat/C1/surat_masuk/S1/z.txt', new Uint8Array([1, 2]), 'text/plain')));
await t('PDF boleh', () => assertSucceeds(up('admin1', 'surat/jemaat/C1/surat_keluar/S3/a.pdf', new Uint8Array([37, 80, 68, 70, 45]), 'application/pdf')));
await t('lebih dari 20 MB ditolak', () => assertFails(up('admin1', 'surat/jemaat/C1/surat_masuk/S1/big.jpg', new Uint8Array(20 * 1024 * 1024 + 1))));
await t('koleksi lain ditolak', () => assertFails(up('admin1', 'surat/jemaat/C1/lainnya/S1/a.jpg')));
await t('menimpa scan ditolak', () => assertFails(up('admin1', J)));
await t('admin daerah unggah scan daerahnya (nama dirapikan)', () => assertSucceeds(up('bpd', D)));
await t('admin daerah tidak bisa lihat scan jemaat', () => assertFails(st('bpd').ref(J).getMetadata()));
await t('admin gereja tidak bisa lihat scan daerah', () => assertFails(st('admin1').ref(D).getMetadata()));
await t('admin daerah hapus scan daerahnya', () => assertSucceeds(st('bpd').ref(D).delete()));
await t('jemaat tidak bisa hapus', () => assertFails(st('jemaat').ref(J).delete()));
await t('admin gereja hapus scan', () => assertSucceeds(st('admin1').ref(J).delete()));
console.log(`\n${pass} lulus, ${fail} gagal`);
await env.cleanup();
process.exit(fail ? 1 : 0);
