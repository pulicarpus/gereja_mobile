# Menu Surat (Surat Keluar & Surat Masuk)

Branch `feat/surat-menyurat` (dari `feat/gkii-cast-notes-link`).

## Siapa yang bisa membuka
| Tingkat | Menu | Boleh |
| --- | --- | --- |
| Jemaat | Menu samping → **Surat** | admin gereja itu (`role == admin`, `churchId` sama) dan superadmin |
| Daerah | Pusat Kendali Daerah → **Surat Masuk & Keluar** | admin daerah itu (`adminDaerahArea`) dan superadmin |

Gembala, BPJ, pengurus dan jemaat biasa tidak melihat menunya; jika halaman dibuka paksa muncul "Menu Surat hanya untuk admin dan superadmin".

## Format nomor
Tidak ditemukan pedoman resmi GKII yang terbit di web. Pola diambil dari surat GKII yang ada,
misalnya SK BPP **120/BPP-GKII/V/2010**: `nomor urut / kode badan pengurus / bulan Romawi / tahun`.

- Jemaat: `007/BPJ-GKII.SILOAM/XII/2026`
- Daerah: `007/BPD-GKII.BELITANG/XII/2026`
- Opsional (Pengaturan): kode jenis surat, mis. `007/UND/BPJ-GKII.SILOAM/XII/2026`.
- Kode unit bawaan dibuat dari nama jemaat/daerah; admin bisa menggantinya di ⚙ Pengaturan
  (berlaku untuk nomor berikutnya saja).
- Satu urutan per unit per tahun; mulai lagi dari 001 setiap 1 Januari. Bulan dan tahun nomor
  mengikuti tanggal surat.

## Aturan
- Nomor diambil dalam satu transaksi Firestore → tidak pernah dobel. Perlu internet.
- Nomor yang sudah terbit **tidak bisa dihapus**. Surat yang tidak jadi → **BATAL** + alasan;
  nomornya tidak dipakai lagi.
- Yang bisa diubah hanya perihal, tujuan, keterangan. Nomor, urut, tanggal tetap.
- Surat masuk: nomor agenda otomatis per tahun, pengirim, nomor surat pengirim, perihal,
  tanggal surat/diterima, status Baru/Selesai.
- Ikon PDF: **Buku Agenda Surat Keluar/Masuk** per tahun (dibagikan lewat Share).

## Data
```
churches/{churchId}/surat_keluar/{id}
churches/{churchId}/surat_masuk/{id}
churches/{churchId}/surat_nomor/{tahun}        {keluar: n, masuk: n}
churches/{churchId}/surat_nomor/pengaturan     {kodeUnit, pakaiKodeJenis}
surat_daerah/{nama daerah huruf kecil}/...     (struktur yang sama)
```

## Aturan keamanan Firestore (tempel di Firebase Console → Firestore → Rules)
Tanpa aturan ini, keamanan hanya dijaga aplikasi. Tempel di dalam
`match /databases/{database}/documents { ... }` dan sesuaikan jika nama fungsi bentrok.

```
function suratMe() {
  return get(/databases/$(database)/documents/users/$(request.auth.uid)).data;
}
function suratSuper() {
  return request.auth != null && suratMe().get('role', '') == 'superadmin';
}
function suratAdminJemaat(churchId) {
  return request.auth != null && (suratSuper() ||
    (suratMe().get('role', '') == 'admin' && suratMe().get('churchId', '') == churchId));
}
function suratAdminDaerah(key) {
  return request.auth != null && (suratSuper() ||
    suratMe().get('adminDaerahArea', '').lower().trim() == key);
}
// Counter: hanya naik tepat 1 (atau dibuat mulai 1).
function suratNaik(field) {
  return resource == null
    ? request.resource.data.get(field, 1) == 1
    : request.resource.data.get(field, 0) == resource.data.get(field, 0) + 1
      || request.resource.data.get(field, 0) == resource.data.get(field, 0);
}
function suratCounterOk() {
  return suratNaik('keluar') && suratNaik('masuk')
    && request.resource.data.keys().hasOnly(['keluar', 'masuk', 'tahun']);
}
// Surat keluar baru harus memakai nomor urut yang sama dengan counter sesudah transaksi.
function suratKeluarBaruOk(counterPath) {
  return request.resource.data.status == 'terbit'
    && request.resource.data.dibuatOleh == request.auth.uid
    && getAfter(counterPath).data.keluar == request.resource.data.urut;
}
function suratMasukBaruOk(counterPath) {
  return request.resource.data.dibuatOleh == request.auth.uid
    && getAfter(counterPath).data.masuk == request.resource.data.agenda;
}
// Nomor, urut, tahun, tanggal, pembuat tidak pernah berubah; surat BATAL terkunci.
function suratKeluarUbahOk() {
  return resource.data.status != 'batal'
    && request.resource.data.diff(resource.data).affectedKeys().hasOnly(
      ['perihal', 'tujuan', 'keterangan', 'diubahOleh', 'diubahPada',
       'status', 'alasanBatal', 'dibatalkanOleh', 'dibatalkanPada'])
    && request.resource.data.status in ['terbit', 'batal'];
}
function suratMasukUbahOk() {
  return request.resource.data.diff(resource.data).affectedKeys().hasOnly(
      ['status', 'diubahOleh', 'diubahPada'])
    && request.resource.data.status in ['baru', 'selesai'];
}

match /churches/{churchId}/surat_nomor/{doc} {
  allow read: if suratAdminJemaat(churchId);
  allow write: if suratAdminJemaat(churchId) && (doc == 'pengaturan' || suratCounterOk());
}
match /churches/{churchId}/surat_keluar/{id} {
  allow read: if suratAdminJemaat(churchId);
  allow create: if suratAdminJemaat(churchId) && suratKeluarBaruOk(
    /databases/$(database)/documents/churches/$(churchId)/surat_nomor/$(string(request.resource.data.tahun)));
  allow update: if suratAdminJemaat(churchId) && suratKeluarUbahOk();
  allow delete: if false;
}
match /churches/{churchId}/surat_masuk/{id} {
  allow read: if suratAdminJemaat(churchId);
  allow create: if suratAdminJemaat(churchId) && suratMasukBaruOk(
    /databases/$(database)/documents/churches/$(churchId)/surat_nomor/$(string(request.resource.data.tahun)));
  allow update: if suratAdminJemaat(churchId) && suratMasukUbahOk();
  allow delete: if false;
}

match /surat_daerah/{key}/surat_nomor/{doc} {
  allow read: if suratAdminDaerah(key);
  allow write: if suratAdminDaerah(key) && (doc == 'pengaturan' || suratCounterOk());
}
match /surat_daerah/{key}/surat_keluar/{id} {
  allow read: if suratAdminDaerah(key);
  allow create: if suratAdminDaerah(key) && suratKeluarBaruOk(
    /databases/$(database)/documents/surat_daerah/$(key)/surat_nomor/$(string(request.resource.data.tahun)));
  allow update: if suratAdminDaerah(key) && suratKeluarUbahOk();
  allow delete: if false;
}
match /surat_daerah/{key}/surat_masuk/{id} {
  allow read: if suratAdminDaerah(key);
  allow create: if suratAdminDaerah(key) && suratMasukBaruOk(
    /databases/$(database)/documents/surat_daerah/$(key)/surat_nomor/$(string(request.resource.data.tahun)));
  allow update: if suratAdminDaerah(key) && suratMasukUbahOk();
  allow delete: if false;
}
```

Catatan: jika rules produksi punya wildcard `match /churches/{id}/{document=**}` yang
mengizinkan tulis semua, wildcard itu tetap berlaku bersama aturan di atas (Firestore
mengizinkan jika salah satu aturan mengizinkan). Untuk perlindungan penuh, wildcard itu
perlu dipersempit seperti kandidat di branch `security/firestore-compatibility`.

## Tes
`test/surat_test.dart` (16): format (pola 120/BPP-GKII/V/2010), urutan & reset tahunan,
nomor berbeda untuk pengambilan bersamaan, BATAL tidak dipakai ulang, ubah tidak mengubah
nomor, pengaturan kode, urutan jemaat vs daerah terpisah, agenda surat masuk, pencarian,
hak akses (admin gereja sendiri/admin daerah sendiri/superadmin saja), dan alur halaman.
Seluruh suite: 219/219 lulus.

## Status
IMPLEMENTED · HOST TESTED · DEVICE UNVERIFIED. Aturan Firestore di atas belum dipasang
(perlu ditempel di Firebase Console) dan belum diuji di emulator Firestore.

## Tahap berikutnya
2. Lampiran scan surat (pemindai dokumen) + disposisi surat masuk dengan notifikasi.
3. Template PDF dengan kop GKII dan data jemaat otomatis.
