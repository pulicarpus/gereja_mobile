# Menu Surat (Surat Keluar & Surat Masuk)

Branch `feat/surat-menyurat` (dari `feat/gkii-cast-notes-link`).

## Siapa yang bisa membuka
| Tingkat | Menu | Boleh |
| --- | --- | --- |
| Jemaat | Menu samping → **Surat** | admin gereja itu (`role == admin`, `churchId` sama) dan superadmin |
| Daerah | Pusat Kendali Daerah → **Surat Masuk & Keluar** | admin daerah itu (`adminDaerahArea`) dan superadmin |

Gembala, BPJ, pengurus dan jemaat biasa tidak melihat menunya; jika halaman dibuka paksa muncul "Menu Surat hanya untuk admin dan superadmin".

## Format nomor
Mengikuti **pedoman penomoran surat GKII** (lampiran pedoman BPD Ketungau, contoh Agustus 2024,
difoto Bos 27 Sep 2026):

```
01/SK-BPJ/GKII/VIII/2024
01 = nomor urut surat   SK = kode surat   BPJ = badan yang mengeluarkan surat
GKII = lembaga          VIII = bulan surat dikeluarkan   2024 = tahun
```

| Kode | Arti | Jenis yang bisa dipilih |
| --- | --- | --- |
| SKh | Surat Khusus | Surat Nikah, Surat Baptisan, Surat Persembahan Anak, Sertifikat, Piagam |
| SK | Surat Keputusan | Surat Keputusan |
| SU | Surat Umum | Undangan, Pemberitahuan, Permohonan, Rekomendasi, Himbauan, Pengantar, Surat Umum lainnya |

- Jemaat: `01/SU-BPJ/GKII/XII/2026`; daerah: `01/SK-BPD/GKII/XII/2026` (seperti SK BPD Malinau
  `139/SK-BPD/GKII/Malinau/IV/2019`, tanpa nama daerah sesuai pedoman).
- Nomor urut minimal 2 digit (01, 02, … 99, 100).
- Pedoman tidak menyebut apakah urutan terpisah per kode. **Bawaan: terpisah per kode**
  (SKh, SK, SU masing-masing mulai 01, seperti contoh di pedoman yang semuanya 01). Di
  ⚙ Pengaturan bisa diganti menjadi satu urutan untuk semua surat keluar.
- ⚙ Pengaturan juga bisa mengganti kode badan (bawaan BPJ/BPD) dan lembaga (bawaan GKII).
  Perubahan hanya berlaku untuk nomor berikutnya.
- Mulai lagi dari 01 setiap 1 Januari. Bulan dan tahun mengikuti tanggal surat.
- Surat yang sudah terbit dengan format lama tetap tersimpan dengan nomor lamanya.

Riset sebelumnya (contoh nomor di web): BPP `120/BPP-GKII/V/2010`, BPW Kaltim
`03/III-6/BPW-GKII-KT/I/2008`, BPJ Mazmur Temindung `002/II-a/BPJ/GKII/MTS/VIII/2018`.

## Aturan
- Nomor diambil dalam satu transaksi Firestore → tidak pernah dobel. Perlu internet.
- Nomor yang sudah terbit **tidak bisa dihapus**. Surat yang tidak jadi → **BATAL** + alasan;
  nomornya tidak dipakai lagi.
- Yang bisa diubah hanya perihal, tujuan, keterangan. Nomor, urut, tanggal tetap.
- Surat masuk: nomor agenda otomatis per tahun, pengirim, nomor surat pengirim, perihal,
  tanggal surat/diterima, status Baru/Selesai.
- Ikon PDF: **Buku Agenda Surat Keluar/Masuk** per tahun (dibagikan lewat Share).

## Scan surat
- Form Surat Masuk dan Ambil Nomor Surat Keluar punya bagian **Scan surat (opsional)**:
  - Android: **Pindai dengan kamera** (pemindai dokumen ML Kit yang sudah dipakai Info Surat
    Daerah: tepi dipotong otomatis, banyak halaman, bisa dari galeri) dan **Pilih foto/PDF**.
  - Windows/PC: **Pilih scan (foto/PDF)** dari komputer (tidak ada kamera pemindai).
- Scan diunggah setelah surat tersimpan. Jika internet putus, surat dan nomornya tetap
  tersimpan; halaman yang sudah terunggah tetap tercatat, sisanya ditambah lagi lewat
  **Tambah scan** di detail surat.
- Detail surat menampilkan gambar kecil; ketuk untuk melihat layar penuh (bisa diperbesar,
  geser antarhalaman). PDF dibuka di aplikasi PDF. Satu halaman bisa dihapus (nomor dan data
  surat tetap). Surat BATAL tidak bisa diberi scan baru.
- Paling banyak 20 halaman/berkas per surat, 20 MB per berkas, hanya JPEG/PNG/WebP/PDF
  (isi berkas diperiksa, bukan hanya nama).
- Lokasi: Firebase Storage `surat/{jemaat|daerah}/{id gereja atau nama daerah}/{surat_keluar|surat_masuk}/{id surat}/`.

### Aturan Storage
[`docs/storage_rules_surat.rules`](storage_rules_surat.rules): hanya admin gereja itu / admin
daerah itu / superadmin yang bisa melihat, mengunggah, dan menghapus scan; berkas yang sudah ada
tidak bisa ditimpa; hanya foto/PDF ≤ 20 MB. Diuji di Storage Emulator
(`npm run test:storage` di `docs/surat_rules_test/`): 19/19 lulus.
Aturan Storage bersifat OR: jika rules Storage produksi punya aturan umum
`match /{allPaths=**}` untuk semua pengguna login, folder `surat/` harus dikecualikan.

## Data
```
churches/{churchId}/surat_keluar/{id}
churches/{churchId}/surat_masuk/{id}
churches/{churchId}/surat_nomor/{tahun}        {SKh: n, SK: n, SU: n, keluar: n, masuk: n, tahun}
churches/{churchId}/surat_nomor/pengaturan     {badan, lembaga, urutPerKode}
surat_keluar: ... urut, urutan (SKh/SK/SU atau keluar), kode, jenis, lampiran[] ...
surat_masuk:  ... agenda, ..., lampiran[{url, path, nama, tipe, ukuran}]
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

3. Perbaikan keamanan, ditandai `[KEAMANAN]`, mengikuti izin yang sudah dipakai aplikasi
   (`app_safety.dart`, Kelola Anggota):
   - **Akun (`users`)**: hanya superadmin yang bisa memberi/mengubah `superadmin`,
     `adminDaerahArea`, `isBlocked`, atau memindah gereja. Admin hanya bisa mengubah
     `role` (user/admin/gembala), `isPengurus`, `kelompok`, `daerah` milik anggota
     gerejanya sendiri, bukan dirinya sendiri dan bukan superadmin. Pengguna sendiri hanya
     data profil; memilih gereja hanya sekali saat daftar; `jemaatId` hanya lewat tautan sah.
   - **Data jemaat (`churches/{id}/jemaat`) dan aset (`aset_gereja`, `churches/{id}/aset`)**:
     tulis hanya admin gereja itu dan superadmin; membaca tetap semua yang login.
     Tautan "Profil Saya" (isi `uid` kosong dengan akun sendiri) tetap jalan.
   - **Lagu (`songs`)**: tulis hanya admin/superadmin.
   - **Kamus (`kamus_global`)**: semua boleh menambah kata baru; ubah/hapus hanya superadmin.
   - **Pokok doa (`prayers`)**: buat atas nama sendiri; isi diubah pemilik; semua boleh
     menambah Amin (tanpa menghapus Amin orang lain); hapus oleh pemilik, admin gereja itu,
     superadmin.
   - **Chat daerah**: tulis hanya admin daerah itu dan superadmin (aplikasi hanya membaca).
   - **`pending_notifications`**: tertutup untuk aplikasi (hanya server/Cloud Functions).

Diuji di Firestore Emulator: `docs/surat_rules_test/` (`npm install && npm test`), 91/91 lulus:
40 tes surat (termasuk penghitung per kode SKh/SK/SU dan scan) + 51 tes keamanan, termasuk alur aplikasi yang harus tetap jalan (daftar akun,
pilih gereja, Kelola Anggota, tautkan Profil, kelola jemaat/aset/lagu, kamus, Amin).

## Tes
`test/surat_test.dart`: format, urutan & reset tahunan,
nomor berbeda untuk pengambilan bersamaan, BATAL tidak dipakai ulang, ubah tidak mengubah
nomor, pengaturan kode, urutan jemaat vs daerah terpisah, agenda surat masuk, pencarian,
hak akses (admin gereja sendiri/admin daerah sendiri/superadmin saja), dan alur halaman.
Sekarang 19 tes (format persis seperti pedoman, urutan per kode, satu urutan, surat masuk/keluar tidak saling menimpa penghitung). Ditambah 9 tes scan (unggah, folder daerah, tolak berkas bukan foto/PDF, putus di tengah, batas 20, hapus, alur form + detail, PC tanpa kamera). Seluruh suite: 231/231 lulus.

## Status
IMPLEMENTED · HOST TESTED (Flutter + Firestore Emulator) · DEVICE UNVERIFIED.
Rules belum terpasang di produksi sampai ditempel di Firebase Console.

## Tahap berikutnya
2. ~~Lampiran scan surat~~ (selesai); disposisi surat masuk dengan notifikasi.
3. Template PDF dengan kop GKII dan data jemaat otomatis.
