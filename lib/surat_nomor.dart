// Surat Masuk & Surat Keluar — penomoran dan buku agenda surat.
//
// Pola nomor mengikuti surat resmi GKII yang ditemukan, misalnya
// SK BPP "120/BPP-GKII/V/2010": nomor urut / kode badan pengurus /
// bulan (angka Romawi) / tahun. Untuk jemaat dan daerah:
//   007/BPJ-GKII.SILOAM/XII/2026   (Badan Pengurus Jemaat)
//   007/BPD-GKII.BELITANG/XII/2026 (Badan Pengurus Daerah)
// Satu urutan per unit per tahun (mulai lagi dari 001 setiap 1 Januari).
// Kode jenis surat (SK, UND, ...) opsional lewat Pengaturan.
//
// Nomor diambil di server dalam satu transaksi: dua admin yang menekan
// "Ambil Nomor" bersamaan selalu mendapat nomor berbeda. Nomor yang sudah
// terbit tidak pernah dihapus atau dipakai ulang; surat yang batal ditandai
// BATAL beserta alasannya.
import 'package:cloud_firestore/cloud_firestore.dart';

import 'region_names.dart';

const suratJenis = <String, String>{
  'UMUM': 'Surat Umum',
  'UND': 'Undangan',
  'KET': 'Surat Keterangan',
  'SK': 'Surat Keputusan',
  'ST': 'Surat Tugas',
  'SE': 'Surat Edaran',
  'REK': 'Rekomendasi',
  'PMB': 'Pemberitahuan',
  'PMH': 'Permohonan',
};

String bulanRomawi(int month) {
  const r = ['I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X', 'XI', 'XII'];
  if (month < 1 || month > 12) throw ArgumentError.value(month, 'month');
  return r[month - 1];
}

/// "GKII Siloam Tuka" -> "SILOAM.TUKA"; the word GKII/Jemaat/Daerah is dropped.
String singkatanUnit(String nama) {
  final words = nama
      .toUpperCase()
      .replaceAll(RegExp(r'[^A-Z0-9 ]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && !const {'GKII', 'GEREJA', 'JEMAAT', 'DAERAH', 'KEMAH', 'INJIL', 'INDONESIA'}.contains(w))
      .take(2)
      .toList();
  return words.isEmpty ? 'X' : words.join('.');
}

/// Only letters, digits, dot and dash: a "/" would break the number.
String bersihkanKode(String kode) => kode.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9.\-]'), '').replaceAll(RegExp(r'[.\-]{2,}'), '-');

String formatNomorSurat({required int urut, required String kodeUnit, required DateTime tanggal, String? kodeJenis}) {
  final parts = [
    urut.toString().padLeft(3, '0'),
    if (kodeJenis != null && kodeJenis.isNotEmpty) kodeJenis,
    kodeUnit,
    bulanRomawi(tanggal.month),
    '${tanggal.year}',
  ];
  return parts.join('/');
}

/// Where the letters of a church or of a region live.
class SuratScope {
  final bool daerah;
  final String id; // churchId, or the region name
  final String nama;
  const SuratScope.jemaat(this.id, this.nama) : daerah = false;
  const SuratScope.daerah(String area)
      : daerah = true,
        id = area,
        nama = area;

  String get badan => daerah ? 'BPD' : 'BPJ';
  String get kodeBawaan => '$badan-GKII.${singkatanUnit(nama)}';

  DocumentReference<Map<String, dynamic>> root(FirebaseFirestore db) =>
      daerah ? db.collection('surat_daerah').doc(regionNameKey(id).replaceAll('/', '_')) : db.collection('churches').doc(id);
}

class SuratPengaturan {
  final String kodeUnit;
  final bool pakaiKodeJenis;
  const SuratPengaturan(this.kodeUnit, this.pakaiKodeJenis);
}

class SuratRepository {
  /// Numbers taken from this screen go one after another. Between devices
  /// the Firestore transaction retries on contention, so two admins never
  /// write the same number.
  Future<void> _antrian = Future.value();
  Future<T> _berurutan<T>(Future<T> Function() f) {
    final r = _antrian.then((_) => f());
    _antrian = r.then((_) {}, onError: (_) {});
    return r;
  }

  final FirebaseFirestore db;
  final SuratScope scope;
  SuratRepository(this.db, this.scope);

  DocumentReference<Map<String, dynamic>> get _root => scope.root(db);
  CollectionReference<Map<String, dynamic>> get keluar => _root.collection('surat_keluar');
  CollectionReference<Map<String, dynamic>> get masuk => _root.collection('surat_masuk');
  DocumentReference<Map<String, dynamic>> get _pengaturan => _root.collection('surat_nomor').doc('pengaturan');
  DocumentReference<Map<String, dynamic>> _counter(int tahun) => _root.collection('surat_nomor').doc('$tahun');

  Future<SuratPengaturan> pengaturan() async {
    final d = (await _pengaturan.get()).data() ?? const {};
    final kode = bersihkanKode('${d['kodeUnit'] ?? ''}');
    return SuratPengaturan(kode.isEmpty ? scope.kodeBawaan : kode, d['pakaiKodeJenis'] == true);
  }

  Future<void> simpanPengaturan(SuratPengaturan p, String uid) async {
    final kode = bersihkanKode(p.kodeUnit);
    if (kode.isEmpty) throw ArgumentError('Kode unit kosong');
    await _pengaturan.set({
      'kodeUnit': kode,
      'pakaiKodeJenis': p.pakaiKodeJenis,
      'diubahOleh': uid,
      'diubahPada': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Takes the next number of [tanggal]'s year and saves the letter, atomically.
  Future<({String id, String nomor})> ambilNomor({
    required DateTime tanggal,
    required String jenis,
    required String perihal,
    required String tujuan,
    String keterangan = '',
    required String uid,
    required String namaPembuat,
  }) async {
    if (perihal.trim().isEmpty) throw ArgumentError('Perihal wajib diisi');
    final p = await pengaturan();
    final ref = keluar.doc();
    final counter = _counter(tanggal.year);
    final nomor = await _berurutan(() => db.runTransaction((tx) async {
          final c = await tx.get(counter);
          final urut = ((c.data()?['keluar'] as num?)?.toInt() ?? 0) + 1;
          final nomor = formatNomorSurat(urut: urut, kodeUnit: p.kodeUnit, tanggal: tanggal, kodeJenis: p.pakaiKodeJenis ? jenis : null);
          tx.set(counter, {'keluar': urut, 'tahun': tanggal.year}, SetOptions(merge: true));
          tx.set(ref, {
            'nomor': nomor,
            'urut': urut,
            'tahun': tanggal.year,
            'tanggal': Timestamp.fromDate(DateTime(tanggal.year, tanggal.month, tanggal.day)),
            'jenis': jenis,
            'perihal': perihal.trim(),
            'tujuan': tujuan.trim(),
            'keterangan': keterangan.trim(),
            'status': 'terbit',
            'dibuatOleh': uid,
            'namaPembuat': namaPembuat,
            'dibuatPada': FieldValue.serverTimestamp(),
          });
          return nomor;
        }));
    return (id: ref.id, nomor: nomor);
  }

  /// Letters are never deleted: a cancelled number stays in the book as BATAL.
  Future<void> batalkan(String id, String alasan, String uid) async {
    if (alasan.trim().isEmpty) throw ArgumentError('Alasan pembatalan wajib diisi');
    await db.runTransaction((tx) async {
      final d = await tx.get(keluar.doc(id));
      if (!d.exists) throw StateError('Surat tidak ditemukan');
      if (d.data()!['status'] == 'batal') return;
      tx.update(keluar.doc(id), {
        'status': 'batal',
        'alasanBatal': alasan.trim(),
        'dibatalkanOleh': uid,
        'dibatalkanPada': FieldValue.serverTimestamp(),
      });
    });
  }

  /// Only the descriptive fields can change; number, sequence and date cannot.
  Future<void> ubahKeluar(String id, {required String perihal, required String tujuan, required String keterangan, required String uid}) =>
      keluar.doc(id).update({
        'perihal': perihal.trim(),
        'tujuan': tujuan.trim(),
        'keterangan': keterangan.trim(),
        'diubahOleh': uid,
        'diubahPada': FieldValue.serverTimestamp(),
      });

  /// Surat masuk gets the next agenda number of the year it was received.
  Future<({String id, int agenda})> catatMasuk({
    required DateTime diterima,
    DateTime? tanggalSurat,
    required String nomorSurat,
    required String pengirim,
    required String perihal,
    String keterangan = '',
    required String uid,
    required String namaPembuat,
  }) async {
    if (pengirim.trim().isEmpty || perihal.trim().isEmpty) throw ArgumentError('Pengirim dan perihal wajib diisi');
    final ref = masuk.doc();
    final counter = _counter(diterima.year);
    final agenda = await _berurutan(() => db.runTransaction((tx) async {
          final c = await tx.get(counter);
          final n = ((c.data()?['masuk'] as num?)?.toInt() ?? 0) + 1;
          tx.set(counter, {'masuk': n, 'tahun': diterima.year}, SetOptions(merge: true));
          tx.set(ref, {
            'agenda': n,
            'tahun': diterima.year,
            'diterima': Timestamp.fromDate(DateTime(diterima.year, diterima.month, diterima.day)),
            if (tanggalSurat != null) 'tanggalSurat': Timestamp.fromDate(DateTime(tanggalSurat.year, tanggalSurat.month, tanggalSurat.day)),
            'nomorSurat': nomorSurat.trim(),
            'pengirim': pengirim.trim(),
            'perihal': perihal.trim(),
            'keterangan': keterangan.trim(),
            'status': 'baru',
            'dibuatOleh': uid,
            'namaPembuat': namaPembuat,
            'dibuatPada': FieldValue.serverTimestamp(),
          });
          return n;
        }));
    return (id: ref.id, agenda: agenda);
  }

  Future<void> tandaiMasuk(String id, bool selesai, String uid) => masuk.doc(id).update({
        'status': selesai ? 'selesai' : 'baru',
        'diubahOleh': uid,
        'diubahPada': FieldValue.serverTimestamp(),
      });

  Stream<QuerySnapshot<Map<String, dynamic>>> keluarTahun(int tahun) => keluar.where('tahun', isEqualTo: tahun).snapshots();
  Stream<QuerySnapshot<Map<String, dynamic>>> masukTahun(int tahun) => masuk.where('tahun', isEqualTo: tahun).snapshots();
}

/// Search by number, subject, addressee/sender (every word, any order).
bool suratCocok(Map<String, dynamic> d, String query) {
  final hay = [d['nomor'], d['nomorSurat'], d['perihal'], d['tujuan'], d['pengirim'], d['keterangan'], suratJenis[d['jenis']]]
      .whereType<String>()
      .join(' ')
      .toLowerCase();
  return query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).every(hay.contains);
}
