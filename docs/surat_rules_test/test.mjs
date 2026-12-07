import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { readFileSync } from 'node:fs';
import firebase from 'firebase/compat/app';

const env = await initializeTestEnvironment({
  projectId: 'demo-gkii',
  firestore: { rules: readFileSync('../firestore_rules_dengan_surat.rules', 'utf8'), host: '127.0.0.1', port: 8085 },
});
const FV = firebase.firestore.FieldValue;
let pass = 0, fail = 0;
async function t(name, f) {
  try { await f(); pass++; console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '-', e.message.split('\n')[0]); }
}
async function seed() {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (c) => {
    const d = c.firestore();
    const users = {
      admin1: { role: 'admin', churchId: 'C1' },
      admin2: { role: 'admin', churchId: 'C2' },
      boss: { role: 'superadmin', churchId: 'HQ' },
      jemaat: { role: 'user', churchId: 'C1' },
      gembala: { role: 'gembala', churchId: 'C1' },
      blokir: { role: 'admin', churchId: 'C1', isBlocked: true },
      bpd: { role: 'user', churchId: 'C3', adminDaerahArea: 'Belitang' },
      bpd2: { role: 'user', churchId: 'C3', adminDaerahArea: 'Sintang' },
    };
    for (const [k, v] of Object.entries(users)) await d.doc(`users/${k}`).set(v);
    await d.doc('churches/C1').set({ namaGereja: 'Siloam', daerah: 'Belitang' });
  });
}
const db = (uid) => env.authenticatedContext(uid).firestore();

// Same writes as SuratRepository.ambilNomor / catatMasuk.
function ambil(d, root, tahun = 2026, opts = {}) {
  const counter = d.doc(`${root}/surat_nomor/${tahun}`);
  const ref = d.collection(`${root}/surat_keluar`).doc(opts.id ?? undefined);
  return d.runTransaction(async (tx) => {
    const c = await tx.get(counter);
    const urut = (c.exists ? (c.data().keluar ?? 0) : 0) + 1;
    tx.set(counter, { keluar: urut + (opts.lompat ?? 0), tahun }, { merge: true });
    tx.set(ref, { nomor: `${String(urut).padStart(3, '0')}/BPJ-GKII.SILOAM/XII/${tahun}`, urut: urut + (opts.urutSalah ?? 0), tahun,
      tanggal: new Date(), jenis: 'UND', perihal: 'Undangan', tujuan: '', keterangan: '', status: 'terbit',
      dibuatOleh: opts.pembuat ?? d._uid, namaPembuat: 'x', dibuatPada: FV.serverTimestamp() });
    return ref.id;
  });
}
function masuk(d, root, tahun = 2026) {
  const counter = d.doc(`${root}/surat_nomor/${tahun}`);
  const ref = d.collection(`${root}/surat_masuk`).doc();
  return d.runTransaction(async (tx) => {
    const c = await tx.get(counter);
    const n = (c.exists ? (c.data().masuk ?? 0) : 0) + 1;
    tx.set(counter, { masuk: n, tahun }, { merge: true });
    tx.set(ref, { agenda: n, tahun, diterima: new Date(), nomorSurat: '1/X', pengirim: 'BPD', perihal: 'Undangan', keterangan: '',
      status: 'baru', dibuatOleh: d._uid, namaPembuat: 'x', dibuatPada: FV.serverTimestamp() });
    return ref.id;
  });
}
function as(uid) { const d = db(uid); d._uid = uid; return d; }
const C1 = 'churches/C1', BL = 'surat_daerah/belitang';

await seed();
await t('admin gereja ambil nomor 1, 2', async () => { await assertSucceeds(ambil(as('admin1'), C1)); await assertSucceeds(ambil(as('admin1'), C1)); });
await t('superadmin ambil nomor di gereja mana pun', () => assertSucceeds(ambil(as('boss'), C1)));
await t('surat masuk + surat keluar berbagi dokumen penghitung', () => assertSucceeds(masuk(as('admin1'), C1)));
await t('jemaat biasa tidak bisa baca buku surat', () => assertFails(as('jemaat').collection(`${C1}/surat_keluar`).get()));
await t('jemaat biasa tidak bisa ambil nomor', () => assertFails(ambil(as('jemaat'), C1)));
await t('gembala tidak bisa baca', () => assertFails(as('gembala').collection(`${C1}/surat_masuk`).get()));
await t('admin gereja lain tidak bisa baca', () => assertFails(as('admin2').collection(`${C1}/surat_keluar`).get()));
await t('admin diblokir ditolak', () => assertFails(as('blokir').collection(`${C1}/surat_keluar`).get()));
await t('admin bisa baca bukunya', () => assertSucceeds(as('admin1').collection(`${C1}/surat_keluar`).where('tahun', '==', 2026).get()));
await t('penghitung tidak boleh melompat', () => assertFails(ambil(as('admin1'), C1, 2026, { lompat: 5 })));
await t('nomor urut surat harus sama dengan penghitung', () => assertFails(ambil(as('admin1'), C1, 2026, { urutSalah: -1 })));
await t('tidak boleh atas nama orang lain', () => assertFails(ambil(as('admin1'), C1, 2026, { pembuat: 'boss' })));
await t('penghitung tidak boleh diturunkan', () => assertFails(as('admin1').doc(`${C1}/surat_nomor/2026`).set({ keluar: 1, tahun: 2026 })));
await t('penghitung tidak boleh dihapus', () => assertFails(as('admin1').doc(`${C1}/surat_nomor/2026`).delete()));
const id = await ambil(as('admin1'), C1);
const doc = (u) => as(u).doc(`${C1}/surat_keluar/${id}`);
await t('ubah perihal boleh', () => assertSucceeds(doc('admin1').update({ perihal: 'Baru', diubahOleh: 'admin1', diubahPada: FV.serverTimestamp() })));
await t('ubah nomor ditolak', () => assertFails(doc('admin1').update({ nomor: '999/X/XII/2026' })));
await t('ubah urut/tanggal ditolak', () => assertFails(doc('admin1').update({ urut: 99, tanggal: new Date() })));
await t('hapus surat ditolak (juga superadmin)', async () => { await assertFails(doc('admin1').delete()); await assertFails(doc('boss').delete()); });
await t('batalkan boleh', () => assertSucceeds(doc('admin1').update({ status: 'batal', alasanBatal: 'ditunda', dibatalkanOleh: 'admin1', dibatalkanPada: FV.serverTimestamp() })));
await t('surat BATAL terkunci', () => assertFails(doc('admin1').update({ status: 'terbit' })));
await t('pengaturan: admin boleh', () => assertSucceeds(as('admin1').doc(`${C1}/surat_nomor/pengaturan`).set({ kodeUnit: 'BPJ-GKII.SLM', pakaiKodeJenis: false, diubahOleh: 'admin1', diubahPada: FV.serverTimestamp() }, { merge: true })));
await t('pengaturan: jemaat ditolak', () => assertFails(as('jemaat').doc(`${C1}/surat_nomor/pengaturan`).set({ kodeUnit: 'X' })));
await t('surat masuk: tandai selesai boleh, ubah pengirim ditolak', async () => {
  const m = await masuk(as('admin1'), C1);
  await assertSucceeds(as('admin1').doc(`${C1}/surat_masuk/${m}`).update({ status: 'selesai', diubahOleh: 'admin1', diubahPada: FV.serverTimestamp() }));
  await assertFails(as('admin1').doc(`${C1}/surat_masuk/${m}`).update({ pengirim: 'lain' }));
});
// Unchanged behaviour of the old rules for the rest of the church.
await t('[lama] jemaat tetap bisa tulis subkoleksi gereja lain (mis. jadwal)', () => assertSucceeds(as('jemaat').doc(`${C1}/jadwal/j1`).set({ a: 1 })));
await t('[lama] jemaat tetap bisa baca dokumen gereja', () => assertSucceeds(as('jemaat').doc(C1).get()));
await t('[lama] jemaat tetap bisa baca data jemaat', () => assertSucceeds(as('jemaat').collection(`${C1}/jemaat`).get()));
// Daerah
await t('admin daerah Belitang ambil nomor daerah', () => assertSucceeds(ambil(as('bpd'), BL)));
await t('admin daerah Belitang catat surat masuk', () => assertSucceeds(masuk(as('bpd'), BL)));
await t('admin daerah lain ditolak', () => assertFails(as('bpd2').collection(`${BL}/surat_keluar`).get()));
await t('admin gereja biasa ditolak di surat daerah', () => assertFails(ambil(as('admin1'), BL)));
await t('superadmin boleh di surat daerah', () => assertSucceeds(as('boss').collection(`${BL}/surat_keluar`).get()));
await t('belum login ditolak', () => assertFails(env.unauthenticatedContext().firestore().collection(`${C1}/surat_keluar`).get()));

console.log(`\n${pass} lulus, ${fail} gagal`);
await env.cleanup();
process.exit(fail ? 1 : 0);
