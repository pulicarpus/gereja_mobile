// Surat Masuk & Surat Keluar — penomoran dan buku agenda surat.
//
// Nomor mengikuti pedoman penomoran surat GKII (lampiran pedoman BPD
// Ketungau, Agustus 2024):
//   01/SK-BPJ/GKII/VIII/2024
//   01 = nomor urut, SK = kode surat, BPJ = badan yang mengeluarkan surat,
//   GKII = lembaga, VIII = bulan, 2024 = tahun.
// Kode surat:
//   SKh = Surat Khusus (nikah, baptisan, persembahan anak, sertifikat, piagam)
//   SK  = Surat Keputusan
//   SU  = Surat Umum (undangan, pemberitahuan, permohonan, rekomendasi,
//         himbauan, pengantar)
// Badan: BPJ untuk jemaat, BPD untuk daerah. Nomor urut mulai lagi dari 01
// setiap tahun; bawaannya terpisah per kode surat (SKh, SK, SU), dan lewat
// Pengaturan bisa dibuat satu urutan untuk semua kode.
//
// Nomor diambil di server dalam satu transaksi: dua admin yang menekan
// "Ambil Nomor" bersamaan selalu mendapat nomor berbeda. Nomor yang sudah
// terbit tidak pernah dihapus atau dipakai ulang; surat yang batal ditandai
// BATAL beserta alasannya.
import 'package:cloud_firestore/cloud_firestore.dart';

import 'region_names.dart';

const kodeSurat = <String, String>{
  'SKh': 'Surat Khusus',
  'SK': 'Surat Keputusan',
  'SU': 'Surat Umum',
};

/// Jenis surat yang bisa dipilih, dengan kode suratnya menurut pedoman.
const suratJenisKode = <String, ({String label, String kode})>{
  'NIKAH': (label: 'Surat Nikah', kode: 'SKh'),
  'BAPTIS': (label: 'Surat Baptisan', kode: 'SKh'),
  'ANAK': (label: 'Surat Persembahan Anak', kode: 'SKh'),
  'SERTIFIKAT': (label: 'Sertifikat', kode: 'SKh'),
  'PIAGAM': (label: 'Piagam', kode: 'SKh'),
  'SK': (label: 'Surat Keputusan', kode: 'SK'),
  'UND': (label: 'Surat Undangan', kode: 'SU'),
  'PMB': (label: 'Surat Pemberitahuan', kode: 'SU'),
  'PMH': (label: 'Surat Permohonan', kode: 'SU'),
  'REK': (label: 'Surat Rekomendasi', kode: 'SU'),
  'HIMB': (label: 'Surat Himbauan', kode: 'SU'),
  'PNG': (label: 'Surat Pengantar', kode: 'SU'),
  'UMUM': (label: 'Surat Umum lainnya', kode: 'SU'),
};

/// Label untuk tampilan, termasuk jenis lama yang tidak dipilih lagi.
final suratJenis = <String, String>{
  for (final e in suratJenisKode.entries) e.key: e.value.label,
  'KET': 'Surat Keterangan',
  'ST': 'Surat Tugas',
  'SE': 'Surat Edaran',
};

String kodeSuratUntuk(String jenis) => suratJenisKode[jenis]?.kode ?? 'SU';

String bulanRomawi(int month) {
  const r = ['I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X', 'XI', 'XII'];
  if (month < 1 || month > 12) throw ArgumentError.value(month, 'month');
  return r[month - 1];
}

/// Huruf dan angka saja: tanda "/" atau "-" akan merusak bentuk nomor.
String bersihkanKode(String kode) => kode.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// 01/SK-BPJ/GKII/VIII/2024
String formatNomorSurat({required int urut, required String kode, required String badan, String lembaga = 'GKII', required DateTime tanggal}) =>
    [urut.toString().padLeft(2, '0'), '$kode-$badan', lembaga, bulanRomawi(tanggal.month), '${tanggal.year}'].join('/');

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

  DocumentReference<Map<String, dynamic>> root(FirebaseFirestore db) =>
      daerah ? db.collection('surat_daerah').doc(regionNameKey(id).replaceAll('/', '_')) : db.collection('churches').doc(id);
}

class SuratPengaturan {
  final String badan;
  final String lembaga;

  /// true: SKh, SK dan SU masing-masing punya nomor urut sendiri (bawaan).
  /// false: satu nomor urut untuk semua surat keluar.
  final bool urutPerKode;
  const SuratPengaturan({required this.badan, this.lembaga = 'GKII', this.urutPerKode = true});

  String contoh(String kode, DateTime t, {int urut = 1}) => formatNomorSurat(urut: urut, kode: kode, badan: badan, lembaga: lembaga, tanggal: t);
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
    final badan = bersihkanKode('${d['badan'] ?? ''}');
    final lembaga = bersihkanKode('${d['lembaga'] ?? ''}');
    return SuratPengaturan(
      badan: badan.isEmpty ? scope.badan : badan,
      lembaga: lembaga.isEmpty ? 'GKII' : lembaga,
      urutPerKode: d['urutPerKode'] != false,
    );
  }

  Future<void> simpanPengaturan(SuratPengaturan p, String uid) async {
    final badan = bersihkanKode(p.badan), lembaga = bersihkanKode(p.lembaga);
    if (badan.isEmpty || lembaga.isEmpty) throw ArgumentError('Kode badan dan lembaga wajib diisi');
    await _pengaturan.set({
      'badan': badan,
      'lembaga': lembaga,
      'urutPerKode': p.urutPerKode,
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
    final kode = kodeSuratUntuk(jenis);
    // Field penghitung: per kode surat (SKh/SK/SU) atau satu untuk semua ('keluar').
    final urutan = p.urutPerKode ? kode : 'keluar';
    final ref = keluar.doc();
    final counter = _counter(tanggal.year);
    final nomor = await _berurutan(() => db.runTransaction((tx) async {
          final c = await tx.get(counter);
          final urut = ((c.data()?[urutan] as num?)?.toInt() ?? 0) + 1;
          final nomor = p.contoh(kode, tanggal, urut: urut);
          tx.set(counter, {...?c.data(), urutan: urut, 'tahun': tanggal.year});
          tx.set(ref, {
            'nomor': nomor,
            'urut': urut,
            'urutan': urutan,
            'kode': kode,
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
          tx.set(counter, {...?c.data(), 'masuk': n, 'tahun': diterima.year});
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
  final hay = [d['nomor'], d['nomorSurat'], d['perihal'], d['tujuan'], d['pengirim'], d['keterangan'], suratJenis[d['jenis']], kodeSurat[d['kode']]]
      .whereType<String>()
      .join(' ')
      .toLowerCase();
  return query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).every(hay.contains);
}
