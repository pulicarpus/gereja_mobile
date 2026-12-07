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

## Aturan keamanan Firestore
File lengkap siap tempel: [`docs/firestore_rules_dengan_surat.rules`](firestore_rules_dengan_surat.rules)
(Firebase Console → Firestore → Rules → ganti semua → Publish). Isinya = rules produksi
yang dikirim Bos (7 Des 2026) dengan dua perubahan, ditandai `[SURAT]`:

1. Wildcard `churches/{churchId}/{allPaths=**}` (semua subkoleksi gereja terbuka untuk
   pengguna login) diganti `/{sub}/{rest=**}` dengan pengecualian `surat_keluar`,
   `surat_masuk`, `surat_nomor`. Subkoleksi lain tetap seperti sebelumnya.
2. Aturan surat jemaat (`churches/{id}/surat_*`) dan surat daerah (`surat_daerah/{daerah}/surat_*`):
   hanya admin gereja itu / admin daerah itu / superadmin (akun tidak diblokir); penghitung
   hanya naik 1; nomor urut surat harus sama dengan penghitung; nomor, urut, tahun, tanggal
   dan pembuat tidak bisa diubah; surat BATAL terkunci; tidak ada yang bisa menghapus.

Diuji di Firestore Emulator: `docs/surat_rules_test/` (`npm install && npm test`), 32/32 lulus,
termasuk 3 tes bahwa perilaku lama (jadwal, dokumen gereja, data jemaat) tidak berubah.

## Tes
`test/surat_test.dart` (16): format (pola 120/BPP-GKII/V/2010), urutan & reset tahunan,
nomor berbeda untuk pengambilan bersamaan, BATAL tidak dipakai ulang, ubah tidak mengubah
nomor, pengaturan kode, urutan jemaat vs daerah terpisah, agenda surat masuk, pencarian,
hak akses (admin gereja sendiri/admin daerah sendiri/superadmin saja), dan alur halaman.
Seluruh suite: 219/219 lulus.

## Status
IMPLEMENTED · HOST TESTED (Flutter + Firestore Emulator) · DEVICE UNVERIFIED.
Rules belum terpasang di produksi sampai ditempel di Firebase Console.

## Tahap berikutnya
2. Lampiran scan surat (pemindai dokumen) + disposisi surat masuk dengan notifikasi.
3. Template PDF dengan kop GKII dan data jemaat otomatis.
