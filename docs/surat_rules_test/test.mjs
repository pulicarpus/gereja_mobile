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
  const buku = opts.buku ?? String(tahun);
  const counter = d.doc(`${root}/surat_nomor/${buku}`);
  const ref = d.collection(`${root}/surat_keluar`).doc(opts.id ?? undefined);
  const urutan = opts.urutan ?? 'SU', kode = urutan === 'keluar' ? 'SU' : urutan;
  return d.runTransaction(async (tx) => {
    const c = await tx.get(counter);
    const lama = c.exists ? c.data() : {};
    const urut = (lama[urutan] ?? 0) + 1;
    tx.set(counter, { ...lama, [urutan]: urut + (opts.lompat ?? 0), ...(opts.buku ? { periode: buku.slice(1) } : { tahun }) });
    tx.set(ref, { nomor: `${String(urut).padStart(2, '0')}/${kode}-BPJ/GKII/XII/${tahun}`, urut: urut + (opts.urutSalah ?? 0), tahun,
      urutan: opts.urutanDicatat ?? urutan, kode, ...(opts.buku ? { buku } : {}),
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
    tx.set(counter, { ...(c.exists ? c.data() : {}), masuk: n, tahun });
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
await t('[pedoman] SK dan SKh punya urutan sendiri', async () => {
  await assertSucceeds(ambil(as('admin1'), C1, 2026, { urutan: 'SK' }));
  await assertSucceeds(ambil(as('admin1'), C1, 2026, { urutan: 'SKh' }));
  await assertSucceeds(ambil(as('admin1'), C1, 2026, { urutan: 'SK' }));
});
await t('[pedoman] satu urutan untuk semua (pengaturan)', () => assertSucceeds(ambil(as('admin1'), C1, 2026, { urutan: 'keluar' })));
await t('[pedoman] penghitung SK tidak boleh melompat', () => assertFails(ambil(as('admin1'), C1, 2026, { urutan: 'SK', lompat: 3 })));
await t('[pedoman] urut harus cocok dengan penghitung yang dipakai', () => assertFails(ambil(as('admin1'), C1, 2026, { urutan: 'SK', urutanDicatat: 'SU' })));
await t('[pedoman] penghitung asing ditolak', () => assertFails(ambil(as('admin1'), C1, 2026, { urutan: 'XYZ' })));
await t('[periode] nomor satu periode pelayanan (P2025-2028)', async () => {
  await assertSucceeds(ambil(as('admin1'), C1, 2026, { buku: 'P2025-2028', urutan: 'keluar' }));
  await assertSucceeds(ambil(as('admin1'), C1, 2027, { buku: 'P2025-2028', urutan: 'keluar' }));
  await assertSucceeds(ambil(as('admin1'), C1, 2027, { buku: 'P2025-2028', urutan: 'SKh' }));
});
await t('[periode] tahun surat di luar periode ditolak', () => assertFails(ambil(as('admin1'), C1, 2030, { buku: 'P2025-2028', urutan: 'keluar' })));
await t('[periode] buku asing ditolak', async () => {
  await assertFails(ambil(as('admin1'), C1, 2026, { buku: 'pengaturan', urutan: 'keluar' }));
  await assertFails(ambil(as('admin1'), C1, 2026, { buku: '2025', urutan: 'keluar' }));
});
await t('[periode] penghitung periode tidak boleh melompat', () => assertFails(ambil(as('admin1'), C1, 2026, { buku: 'P2025-2028', urutan: 'keluar', lompat: 2 })));
await t('penghitung tidak boleh dihapus', () => assertFails(as('admin1').doc(`${C1}/surat_nomor/2026`).delete()));
const id = await ambil(as('admin1'), C1);
const doc = (u) => as(u).doc(`${C1}/surat_keluar/${id}`);
await t('ubah perihal boleh', () => assertSucceeds(doc('admin1').update({ perihal: 'Baru', diubahOleh: 'admin1', diubahPada: FV.serverTimestamp() })));
await t('ubah nomor ditolak', () => assertFails(doc('admin1').update({ nomor: '999/X/XII/2026' })));
await t('ubah urut/tanggal ditolak', () => assertFails(doc('admin1').update({ urut: 99, tanggal: new Date() })));
await t('hapus surat ditolak (juga superadmin)', async () => { await assertFails(doc('admin1').delete()); await assertFails(doc('boss').delete()); });
await t('batalkan boleh', () => assertSucceeds(doc('admin1').update({ status: 'batal', alasanBatal: 'ditunda', dibatalkanOleh: 'admin1', dibatalkanPada: FV.serverTimestamp() })));
await t('surat BATAL terkunci', () => assertFails(doc('admin1').update({ status: 'terbit' })));
const scan = (n = 1) => Array.from({ length: n }, (_, i) => ({ url: 'https://x/' + i, path: 'surat/jemaat/C1/surat_keluar/x/' + i + '.jpg', nama: i + '.jpg', tipe: 'image/jpeg', ukuran: 10 }));
await t('[scan] surat BATAL tidak bisa diberi scan', () => assertFails(doc('admin1').update({ lampiran: scan(), diubahOleh: 'admin1', diubahPada: FV.serverTimestamp() })));
await t('[scan] admin tambah scan surat keluar', async () => {
  const k = await ambil(as('admin1'), C1);
  await assertSucceeds(as('admin1').doc(`${C1}/surat_keluar/${k}`).update({ lampiran: scan(2), diubahOleh: 'admin1', diubahPada: FV.serverTimestamp() }));
  await assertFails(as('jemaat').doc(`${C1}/surat_keluar/${k}`).update({ lampiran: scan(1) }));
  await assertFails(as('admin1').doc(`${C1}/surat_keluar/${k}`).update({ lampiran: scan(21) }));
  await assertFails(as('admin1').doc(`${C1}/surat_keluar/${k}`).update({ lampiran: 'bukan daftar' }));
});
await t('[scan] admin tambah scan surat masuk; nomor agenda tetap terkunci', async () => {
  const m = await masuk(as('admin1'), C1);
  await assertSucceeds(as('admin1').doc(`${C1}/surat_masuk/${m}`).update({ lampiran: scan(3), diubahOleh: 'admin1', diubahPada: FV.serverTimestamp() }));
  await assertFails(as('admin1').doc(`${C1}/surat_masuk/${m}`).update({ lampiran: scan(1), agenda: 99 }));
  await assertFails(as('admin2').doc(`${C1}/surat_masuk/${m}`).update({ lampiran: scan(1) }));
});
await t('pengaturan: admin boleh', () => assertSucceeds(as('admin1').doc(`${C1}/surat_nomor/pengaturan`).set({ badan: 'BPJ', lembaga: 'GKII', urutan: 'peraturan', berlaku: 'periode', periodeMulai: 2025, periodeSelesai: 2028, diubahOleh: 'admin1', diubahPada: FV.serverTimestamp() }, { merge: true })));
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


// ======================= KEAMANAN: akun, jemaat, aset, lagu, kamus, doa =======================
await seed();
await env.withSecurityRulesDisabled(async (c) => {
  const d = c.firestore();
  await d.doc('churches/C2').set({ namaGereja: 'Lain', daerah: 'Sintang' });
  await d.doc('users/anggota').set({ role: 'user', churchId: 'C1', jemaatId: '', kelompok: 'Umum', isPengurus: false });
  await d.doc('users/anggotaLain').set({ role: 'user', churchId: 'C2', jemaatId: '' });
  await d.doc('users/baru').set({ role: 'user', churchId: '', jemaatId: '', isBlocked: false });
  await d.doc('churches/C1/jemaat/J1').set({ namaLengkap: 'Andi', uid: '' });
  await d.doc('churches/C1/jemaat/J2').set({ namaLengkap: 'Budi', uid: 'orangLain' });
  await d.doc('churches/C2/jemaat/K1').set({ namaLengkap: 'Citra', uid: '' });
  await d.doc('aset_gereja/A1').set({ gerejaId: 'C1', nama: 'Kursi' });
  await d.doc('songs/S1').set({ judul: 'Lagu', nomor: '1' });
  await d.doc('kamus_global/kasih').set({ kata_asli: 'kasih', arti: 'cinta' });
  await d.doc('prayers/P1').set({ uid: 'anggota', churchId: 'C1', isiDoa: 'Doa', isPrivat: false, daftarAmin: [] });
});
const u = (uid, path) => as(uid).doc(path);

// --- Celah 1: admin menjadikan dirinya superadmin
await t('admin TIDAK bisa menjadikan dirinya superadmin', () => assertFails(u('admin1', 'users/admin1').update({ role: 'superadmin' })));
await t('admin TIDAK bisa mengangkat orang lain jadi superadmin', () => assertFails(u('admin1', 'users/anggota').update({ role: 'superadmin', isPengurus: false })));
await t('admin TIDAK bisa membuat akun superadmin baru', () => assertFails(u('admin1', 'users/siluman').set({ role: 'superadmin', churchId: 'C1' })));
await t('admin TIDAK bisa pindah ke gereja lain sendiri', () => assertFails(u('admin1', 'users/admin1').update({ churchId: 'C2', churchName: 'Lain' })));
await t('admin TIDAK bisa memberi jabatan daerah', () => assertFails(u('admin1', 'users/anggota').update({ adminDaerahArea: 'Belitang' })));
await t('admin TIDAK bisa memblokir/membuka blokir', () => assertFails(u('admin1', 'users/blokir').update({ isBlocked: false })));
await t('admin TIDAK bisa mengubah akun gereja lain', () => assertFails(u('admin1', 'users/anggotaLain').update({ role: 'admin', isPengurus: false })));
await t('admin TIDAK bisa menurunkan admin lain', () => assertFails(u('admin1', 'users/blokir').update({ role: 'user', isPengurus: false })));
await t('jemaat TIDAK bisa menjadikan dirinya pengurus', () => assertFails(u('anggota', 'users/anggota').update({ isPengurus: true })));
await t('jemaat TIDAK bisa menjadikan dirinya admin', () => assertFails(u('anggota', 'users/anggota').update({ role: 'admin' })));
await t('admin TIDAK bisa menghapus akun orang lain', () => assertFails(u('admin1', 'users/anggota').delete()));
// alur aplikasi yang harus tetap jalan
await t('[aplikasi] Kelola Anggota: admin angkat jemaat jadi admin', () => assertSucceeds(u('admin1', 'users/anggota').update({ role: 'admin', isPengurus: false })));
await t('[aplikasi] Kelola Anggota: admin turunkan kembali jadi jemaat', async () => {
  await env.withSecurityRulesDisabled((c) => c.firestore().doc('users/anggota').update({ role: 'user' }));
  await assertSucceeds(u('admin1', 'users/anggota').update({ kelompok: 'Pemuda', isPengurus: false }));
  await assertSucceeds(u('admin1', 'users/anggota').update({ isPengurus: true }));
});
await t('[aplikasi] superadmin tetap bisa semuanya', async () => {
  await assertSucceeds(u('boss', 'users/anggota').update({ adminDaerahArea: 'Belitang', isBlocked: false }));
  await assertSucceeds(u('boss', 'users/anggotaLain').update({ churchId: 'C1', role: 'user' }));
});
await t('[aplikasi] daftar akun baru (jemaat biasa)', () => assertSucceeds(u('pendatang', 'users/pendatang').set({ uid: 'pendatang', role: 'user', isBlocked: false, churchId: '', churchName: '', jemaatId: '', isPengurus: false, daerah: '' })));
await t('[aplikasi] daftar dengan jabatan ditolak', () => assertFails(u('pendatang2', 'users/pendatang2').set({ role: 'admin', churchId: 'C1' })));
await t('[aplikasi] kode undangan: pilih gereja pertama kali', () => assertSucceeds(u('baru', 'users/baru').update({ churchId: 'C1', churchName: 'Siloam' })));
await t('pindah gereja sendiri setelah terdaftar ditolak', () => assertFails(u('baru', 'users/baru').update({ churchId: 'C2', churchName: 'Lain' })));
await t('[aplikasi] ubah nama/foto profil sendiri', () => assertSucceeds(u('anggota', 'users/anggota').update({ namaLengkap: 'Andi S', photoUrl: null })));

// --- Celah 2: data jemaat & aset
await t('jemaat TIDAK bisa mengubah data jemaat', () => assertFails(u('anggota', 'churches/C1/jemaat/J2').update({ namaLengkap: 'X' })));
await t('jemaat TIDAK bisa menghapus data jemaat', () => assertFails(u('anggota', 'churches/C1/jemaat/J2').delete()));
await t('jemaat TIDAK bisa menambah data jemaat', () => assertFails(u('anggota', 'churches/C1/jemaat/J9').set({ namaLengkap: 'Palsu' })));
await t('admin gereja lain TIDAK bisa mengubah data jemaat', () => assertFails(u('admin2', 'churches/C1/jemaat/J1').update({ namaLengkap: 'X' })));
await t('[aplikasi] admin gereja ini tambah/ubah/hapus jemaat', async () => {
  await assertSucceeds(u('admin1', 'churches/C1/jemaat/J3').set({ namaLengkap: 'Dedi', uid: '' }));
  await assertSucceeds(u('admin1', 'churches/C1/jemaat/J3').update({ namaLengkap: 'Dedi S' }));
  await assertSucceeds(u('admin1', 'churches/C1/jemaat/J3').delete());
});
await t('[aplikasi] Profil Saya: tautkan akun ke data jemaat sendiri', async () => {
  const d = as('anggota');
  await assertSucceeds(d.runTransaction(async (tx) => {
    await tx.get(d.doc('churches/C1/jemaat/J1'));
    tx.update(d.doc('churches/C1/jemaat/J1'), { uid: 'anggota' });
    tx.update(d.doc('users/anggota'), { jemaatId: 'J1', kelompok: 'Umum' });
  }));
});
await t('menautkan ke data jemaat milik orang lain ditolak', async () => {
  const d = as('baru');
  await assertFails(d.runTransaction(async (tx) => {
    await tx.get(d.doc('churches/C1/jemaat/J2'));
    tx.update(d.doc('churches/C1/jemaat/J2'), { uid: 'baru' });
    tx.update(d.doc('users/baru'), { jemaatId: 'J2', kelompok: 'Umum' });
  }));
});
await t('mengisi jemaatId tanpa tautan sah ditolak', () => assertFails(u('baru', 'users/baru').update({ jemaatId: 'J2' })));
await t('jemaat TIDAK bisa mengubah/menghapus aset', async () => {
  await assertFails(u('anggota', 'aset_gereja/A1').update({ nama: 'X' }));
  await assertFails(u('anggota', 'aset_gereja/A1').delete());
  await assertFails(u('anggota', 'aset_gereja/A9').set({ gerejaId: 'C1', nama: 'X' }));
});
await t('admin gereja lain TIDAK bisa mengubah aset', () => assertFails(u('admin2', 'aset_gereja/A1').update({ nama: 'X' })));
await t('aset tidak bisa dipindah ke gereja lain', () => assertFails(u('admin1', 'aset_gereja/A1').update({ gerejaId: 'C2' })));
await t('[aplikasi] admin gereja ini kelola aset', async () => {
  await assertSucceeds(u('admin1', 'aset_gereja/A2').set({ gerejaId: 'C1', nama: 'Meja' }));
  await assertSucceeds(u('admin1', 'aset_gereja/A2').update({ nama: 'Meja Besar' }));
  await assertSucceeds(u('admin1', 'aset_gereja/A2').delete());
});
await t('[aplikasi] semua tetap bisa melihat aset dan jemaat', async () => {
  await assertSucceeds(as('anggota').collection('aset_gereja').where('gerejaId', '==', 'C1').get());
  await assertSucceeds(as('anggota').collection('churches/C1/jemaat').get());
});

// --- Celah 3: lagu, kamus, doa, chat daerah, pending_notifications
await t('jemaat TIDAK bisa mengubah/menghapus lagu', async () => {
  await assertFails(u('anggota', 'songs/S1').update({ judul: 'X' }));
  await assertFails(u('anggota', 'songs/S1').delete());
  await assertFails(u('anggota', 'songs/S9').set({ judul: 'X' }));
});
await t('[aplikasi] admin kelola Buku Nyanyian; semua bisa membaca', async () => {
  await assertSucceeds(u('admin1', 'songs/S2').set({ judul: 'Baru' }));
  await assertSucceeds(u('admin1', 'songs/S2').delete());
  await assertSucceeds(as('anggota').collection('songs').get());
});
await t('[aplikasi] Kamus AI: menyumbang kata baru', () => assertSucceeds(u('anggota', 'kamus_global/damai').set({ kata_asli: 'damai', arti: 'tenteram', dicari_pada: firebase.firestore.FieldValue.serverTimestamp() })));
await t('kamus: menimpa/menghapus arti kata ditolak', async () => {
  await assertFails(u('anggota', 'kamus_global/kasih').set({ kata_asli: 'kasih', arti: 'palsu', dicari_pada: new Date() }));
  await assertFails(u('anggota', 'kamus_global/kasih').delete());
  await assertFails(u('admin1', 'kamus_global/kasih').delete());
});
await t('[aplikasi] superadmin koreksi kamus', () => assertSucceeds(u('boss', 'kamus_global/kasih').update({ arti: 'kasih sayang' })));
await t('[aplikasi] buat pokok doa atas nama sendiri', () => assertSucceeds(u('gembala', 'prayers/P2').set({ id: 'P2', uid: 'gembala', nama: 'G', isiDoa: 'Doa', tanggal: new Date(), churchId: 'C1', isPrivat: false, daftarAmin: [] })));
await t('pokok doa atas nama orang lain ditolak', () => assertFails(u('gembala', 'prayers/P3').set({ uid: 'anggota', churchId: 'C1', isiDoa: 'X', daftarAmin: [] })));
await t('[aplikasi] semua boleh memberi Amin', () => assertSucceeds(u('gembala', 'prayers/P1').update({ daftarAmin: firebase.firestore.FieldValue.arrayUnion('Gembala') })));
await t('Amin tidak boleh menghapus Amin orang lain', () => assertFails(u('gembala', 'prayers/P1').update({ daftarAmin: [] })));
await t('orang lain TIDAK bisa mengubah isi doa', () => assertFails(u('gembala', 'prayers/P1').update({ isiDoa: 'Diubah' })));
await t('[aplikasi] pemilik ubah isi doa', () => assertSucceeds(u('anggota', 'prayers/P1').update({ isiDoa: 'Doa baru', isPrivat: true })));
await t('orang lain TIDAK bisa menghapus doa', () => assertFails(u('gembala', 'prayers/P1').delete()));
await t('admin gereja lain TIDAK bisa menghapus doa', () => assertFails(u('admin2', 'prayers/P1').delete()));
await t('[aplikasi] admin gereja ini hapus doa', () => assertSucceeds(u('admin1', 'prayers/P1').delete()));
await t('chat daerah: jemaat TIDAK bisa menulis', () => assertFails(u('anggotaLain', 'chats_daerah/Belitang').set({ x: 1 })));
await t('chat daerah: admin daerah itu boleh', () => assertSucceeds(u('bpd', 'chats_daerah/Belitang/pesan/m1').set({ x: 1 })));
await t('pending_notifications tertutup', async () => {
  await assertFails(u('anggota', 'pending_notifications/n1').set({ x: 1 }));
  await assertFails(as('anggota').collection('pending_notifications').get());
});
await t('akun diblokir TIDAK bisa menulis lagu/jemaat', async () => {
  await assertFails(u('blokir', 'songs/S3').set({ judul: 'X' }));
  await assertFails(u('blokir', 'churches/C1/jemaat/J1').update({ namaLengkap: 'X' }));
});
await t('[lama] subkoleksi gereja lain tetap seperti sebelumnya', () => assertSucceeds(u('anggota', 'churches/C1/perpuluhan/p1').set({ a: 1 })));

console.log(`\n${pass} lulus, ${fail} gagal`);
await env.cleanup();
process.exit(fail ? 1 : 0);
