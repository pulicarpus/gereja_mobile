import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../lib/surat_nomor.dart';
import '../lib/surat_page.dart';
import '../lib/user_manager.dart';

void main() {
  setUpAll(() => initializeDateFormatting('id_ID', null));

  late FakeFirebaseFirestore db;
  const siloam = SuratScope.jemaat('C1', 'GKII Siloam');
  setUp(() {
    db = FakeFirebaseFirestore();
    UserManager()
      ..userId = 'admin1'
      ..userNama = 'Sekretaris'
      ..userRole = 'admin'
      ..originalChurchId = 'C1'
      ..activeChurchId = 'C1'
      ..adminDaerahArea = null;
  });

  group('format nomor (pedoman GKII: 01/SK-BPJ/GKII/VIII/2024)', () {
    test('bulan Romawi', () {
      expect([1, 4, 9, 12].map(bulanRomawi), ['I', 'IV', 'IX', 'XII']);
      expect(() => bulanRomawi(13), throwsArgumentError);
    });

    test('contoh di pedoman persis sama', () {
      final t = DateTime(2024, 8, 15);
      expect(formatNomorSurat(urut: 1, kode: 'SKh', badan: 'BPJ', tanggal: t), '01/SKh-BPJ/GKII/VIII/2024');
      expect(formatNomorSurat(urut: 1, kode: 'SK', badan: 'BPJ', tanggal: t), '01/SK-BPJ/GKII/VIII/2024');
      expect(formatNomorSurat(urut: 1, kode: 'SU', badan: 'BPJ', tanggal: t), '01/SU-BPJ/GKII/VIII/2024');
      expect(formatNomorSurat(urut: 139, kode: 'SK', badan: 'BPD', tanggal: DateTime(2019, 4)), '139/SK-BPD/GKII/IV/2019');
    });

    test('jenis surat masuk ke kode yang benar', () {
      for (final j in ['NIKAH', 'BAPTIS', 'ANAK', 'SERTIFIKAT', 'PIAGAM']) {
        expect(kodeSuratUntuk(j), 'SKh', reason: j);
      }
      expect(kodeSuratUntuk('SK'), 'SK');
      for (final j in ['UND', 'PMB', 'PMH', 'REK', 'HIMB', 'PNG', 'UMUM']) {
        expect(kodeSuratUntuk(j), 'SU', reason: j);
      }
      expect(suratJenis['KET'], 'Surat Keterangan', reason: 'jenis lama tetap terbaca');
    });

    test('badan bawaan: BPJ untuk jemaat, BPD untuk daerah; garis miring tidak bisa masuk', () {
      expect(siloam.badan, 'BPJ');
      expect(const SuratScope.daerah('Belitang').badan, 'BPD');
      expect(bersihkanKode('bp-j/ 2'), 'BPJ2');
    });
  });

  group('penomoran di server', () {
    Future<String> ambil(SuratRepository r, DateTime t, {String jenis = 'UND', String perihal = 'Undangan rapat'}) async =>
        (await r.ambilNomor(tanggal: t, jenis: jenis, perihal: perihal, tujuan: 'Jemaat', uid: 'admin1', namaPembuat: 'Sek')).nomor;

    test('berurutan per kode, mulai lagi dari 01 setiap tahun', () async {
      final r = SuratRepository(db, siloam);
      expect(await ambil(r, DateTime(2026, 11, 30)), '01/SU-BPJ/GKII/XI/2026');
      expect(await ambil(r, DateTime(2026, 12, 7)), '02/SU-BPJ/GKII/XII/2026');
      expect(await ambil(r, DateTime(2026, 12, 7), jenis: 'SK'), '01/SK-BPJ/GKII/XII/2026');
      expect(await ambil(r, DateTime(2026, 12, 7), jenis: 'BAPTIS'), '01/SKh-BPJ/GKII/XII/2026');
      expect(await ambil(r, DateTime(2026, 12, 8), jenis: 'NIKAH'), '02/SKh-BPJ/GKII/XII/2026');
      expect(await ambil(r, DateTime(2027, 1, 2)), '01/SU-BPJ/GKII/I/2027');
      expect(await ambil(r, DateTime(2026, 12, 31), jenis: 'PMH'), '03/SU-BPJ/GKII/XII/2026');
      final d = (await db.collection('churches/C1/surat_keluar').get()).docs.map((e) => e.data()).toList();
      expect(d.length, 7);
      expect(d.every((x) => x['status'] == 'terbit' && x['dibuatOleh'] == 'admin1'), isTrue);
      expect((await db.doc('churches/C1/surat_nomor/2026').get()).data(), {'SU': 3, 'SK': 1, 'SKh': 2, 'tahun': 2026});
    });

    test('pengaturan: satu urutan untuk semua kode', () async {
      final r = SuratRepository(db, siloam);
      await r.simpanPengaturan(const SuratPengaturan(badan: 'BPJ', urutPerKode: false), 'admin1');
      expect(await ambil(r, DateTime(2026, 12, 1)), '01/SU-BPJ/GKII/XII/2026');
      expect(await ambil(r, DateTime(2026, 12, 2), jenis: 'SK'), '02/SK-BPJ/GKII/XII/2026');
      expect(await ambil(r, DateTime(2026, 12, 3), jenis: 'PIAGAM'), '03/SKh-BPJ/GKII/XII/2026');
    });

    test('beberapa admin bersamaan tetap mendapat nomor berbeda', () async {
      final r = SuratRepository(db, siloam);
      final all = await Future.wait([for (var i = 0; i < 6; i++) ambil(r, DateTime(2026, 12, 7), perihal: 'Surat $i')]);
      expect(all.toSet().length, 6);
      expect(all.map((n) => n.substring(0, 2)).toSet(), {'01', '02', '03', '04', '05', '06'});
    });

    test('surat batal tetap tercatat dan nomornya tidak dipakai ulang', () async {
      final r = SuratRepository(db, siloam);
      await ambil(r, DateTime(2026, 12, 1), jenis: 'SK');
      final dua =
          await r.ambilNomor(tanggal: DateTime(2026, 12, 2), jenis: 'SK', perihal: 'SK Panitia', tujuan: '', uid: 'admin1', namaPembuat: 'Sek');
      await expectLater(r.batalkan(dua.id, '  ', 'admin1'), throwsArgumentError);
      await r.batalkan(dua.id, 'Salah ketik tujuan', 'admin1');
      final d = (await r.keluar.doc(dua.id).get()).data()!;
      expect(d['status'], 'batal');
      expect(d['nomor'], '02/SK-BPJ/GKII/XII/2026');
      expect(d['alasanBatal'], 'Salah ketik tujuan');
      expect(await ambil(r, DateTime(2026, 12, 3), jenis: 'SK'), '03/SK-BPJ/GKII/XII/2026');
    });

    test('ubah perihal tidak mengubah nomor, urut, atau tanggal', () async {
      final r = SuratRepository(db, siloam);
      final a = await r.ambilNomor(tanggal: DateTime(2026, 12, 2), jenis: 'UMUM', perihal: 'Lama', tujuan: '', uid: 'admin1', namaPembuat: 'Sek');
      final before = (await r.keluar.doc(a.id).get()).data()!;
      await r.ubahKeluar(a.id, perihal: 'Baru', tujuan: 'BPD', keterangan: '', uid: 'admin1');
      final after = (await r.keluar.doc(a.id).get()).data()!;
      expect(after['perihal'], 'Baru');
      for (final k in ['nomor', 'urut', 'tanggal', 'tahun']) {
        expect(after[k], before[k], reason: k);
      }
    });

    test('pengaturan: badan dan lembaga sendiri', () async {
      final r = SuratRepository(db, siloam);
      await r.simpanPengaturan(const SuratPengaturan(badan: 'bp-j', lembaga: 'gkii'), 'admin1');
      expect(await ambil(r, DateTime(2026, 12, 7)), '01/SU-BPJ/GKII/XII/2026');
      await expectLater(r.simpanPengaturan(const SuratPengaturan(badan: '///'), 'admin1'), throwsArgumentError);
    });

    test('jemaat dan daerah punya urutan sendiri-sendiri', () async {
      final jemaat = SuratRepository(db, siloam);
      final daerah = SuratRepository(db, const SuratScope.daerah('Belitang'));
      await ambil(jemaat, DateTime(2026, 12, 7));
      await ambil(jemaat, DateTime(2026, 12, 7));
      expect(await ambil(daerah, DateTime(2026, 12, 7)), '01/SU-BPD/GKII/XII/2026');
      expect((await db.collection('surat_daerah/belitang/surat_keluar').get()).docs.length, 1);
    });

    test('surat masuk mendapat nomor agenda per tahun', () async {
      final r = SuratRepository(db, siloam);
      Future<int> catat(DateTime t) async => (await r.catatMasuk(
              diterima: t, nomorSurat: '045/BPD-GKII/XII/2026', pengirim: 'BPD', perihal: 'Undangan konferensi', uid: 'admin1', namaPembuat: 'Sek'))
          .agenda;
      expect(await catat(DateTime(2026, 12, 1)), 1);
      expect(await catat(DateTime(2026, 12, 5)), 2);
      expect(await catat(DateTime(2027, 1, 3)), 1);
      await ambil(r, DateTime(2026, 12, 9), jenis: 'SK');
      expect(await catat(DateTime(2026, 12, 9)), 3, reason: 'surat keluar tidak menghapus penghitung surat masuk');
      expect((await db.doc('churches/C1/surat_nomor/2026').get()).data(), {'masuk': 3, 'SK': 1, 'tahun': 2026});
      await expectLater(
          r.catatMasuk(diterima: DateTime(2026), nomorSurat: '', pengirim: '', perihal: 'x', uid: 'a', namaPembuat: 'b'), throwsArgumentError);
    });
  });

  test('pencarian: nomor, perihal, tujuan, semua kata', () {
    final d = {'nomor': '12/SU-BPJ/GKII/XII/2026', 'perihal': 'Undangan Ibadah Natal', 'tujuan': 'BPD Belitang', 'jenis': 'UND', 'kode': 'SU'};
    expect(suratCocok(d, ''), isTrue);
    expect(suratCocok(d, '12/su'), isTrue);
    expect(suratCocok(d, 'surat umum'), isTrue);
    expect(suratCocok(d, 'natal belitang'), isTrue);
    expect(suratCocok(d, 'natal paskah'), isFalse);
  });

  test('hak akses: hanya admin dan superadmin', () {
    final u = UserManager();
    const lain = SuratScope.jemaat('C2', 'Lain');
    expect(bolehKelolaSurat(u, siloam), isTrue, reason: 'admin gereja sendiri');
    expect(bolehKelolaSurat(u, lain), isFalse, reason: 'admin gereja lain');
    expect(bolehKelolaSurat(u, const SuratScope.daerah('Belitang')), isFalse, reason: 'bukan admin daerah');
    for (final role in ['user', 'gembala', 'bpj', 'pengurus']) {
      u.userRole = role;
      expect(bolehKelolaSurat(u, siloam), isFalse, reason: role);
    }
    u
      ..userRole = 'user'
      ..adminDaerahArea = 'Belitang';
    expect(bolehKelolaSurat(u, const SuratScope.daerah('Belitang')), isTrue, reason: 'admin daerah sendiri');
    expect(bolehKelolaSurat(u, const SuratScope.daerah('Sintang')), isFalse);
    u
      ..userRole = 'superadmin'
      ..adminDaerahArea = null;
    expect(bolehKelolaSurat(u, lain), isTrue);
    expect(bolehKelolaSurat(u, const SuratScope.daerah('Sintang')), isTrue);
    u.userId = null;
    expect(bolehKelolaSurat(u, siloam), isFalse, reason: 'belum login');
  });

  group('halaman Surat', () {
    Future<void> pump(WidgetTester t) async {
      t.view.physicalSize = const Size(1080, 2200);
      t.view.devicePixelRatio = 2.5;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: SuratPage(scope: siloam, db: db, now: () => DateTime(2026, 12, 7))));
      await t.pumpAndSettle();
    }

    testWidgets('ambil nomor, lihat di buku, lalu batalkan', (t) async {
      await pump(t);
      expect(find.text('Belum ada surat keluar tahun 2026.'), findsOneWidget);
      await t.tap(find.byKey(const Key('suratTambah')));
      await t.pumpAndSettle();
      expect(find.textContaining('##/SU-BPJ/GKII/XII/2026'), findsOneWidget);
      await t.tap(find.byKey(const Key('simpanSurat')));
      await t.pumpAndSettle();
      expect(find.text('Perihal wajib diisi'), findsOneWidget);
      await t.enterText(find.byKey(const Key('perihalField')), 'Undangan Ibadah Natal');
      await t.enterText(find.byKey(const Key('tujuanField')), 'BPD Belitang');
      await t.tap(find.byKey(const Key('simpanSurat')));
      await t.pumpAndSettle();
      expect(find.text('01/SU-BPJ/GKII/XII/2026'), findsWidgets);
      await t.tap(find.text('Selesai'));
      await t.pumpAndSettle();
      expect(find.text('Undangan Ibadah Natal\nKepada: BPD Belitang · 7 Des 2026'), findsOneWidget);

      await t.tap(find.text('01/SU-BPJ/GKII/XII/2026'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('suratBatalkan')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('alasanField')), 'Acara ditunda');
      await t.tap(find.byKey(const Key('alasanOk')));
      await t.pumpAndSettle();
      expect(find.text('BATAL'), findsOneWidget);
      expect((await db.collection('churches/C1/surat_keluar').get()).docs.single.data()['status'], 'batal');
      expect(t.takeException(), isNull);
    });

    testWidgets('catat surat masuk', (t) async {
      await pump(t);
      await t.tap(find.text('SURAT MASUK'));
      await t.pumpAndSettle();
      expect(find.text('Catat Surat Masuk'), findsOneWidget);
      await t.tap(find.byKey(const Key('suratTambah')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('pengirimField')), 'BPD Belitang');
      await t.enterText(find.byKey(const Key('nomorMasukField')), '045/BPD-GKII.BELITANG/XII/2026');
      await t.enterText(find.byKey(const Key('perihalMasukField')), 'Undangan Konferensi Daerah');
      await t.tap(find.byKey(const Key('simpanMasuk')));
      await t.pumpAndSettle();
      expect(find.text('Surat masuk dicatat dengan nomor agenda 1'), findsOneWidget);
      expect(find.text('Undangan Konferensi Daerah'), findsOneWidget);
    });

    testWidgets('pengaturan menampilkan contoh nomor sesuai pedoman', (t) async {
      await pump(t);
      await t.tap(find.byKey(const Key('suratPengaturan')));
      await t.pumpAndSettle();
      expect(find.text('01/SKh-BPJ/GKII/XII/2026'), findsOneWidget);
      expect(find.text('01/SK-BPJ/GKII/XII/2026'), findsOneWidget);
      expect(find.text('01/SU-BPJ/GKII/XII/2026'), findsOneWidget);
      await t.tap(find.byKey(const Key('urutPerKodeSwitch')));
      await t.pumpAndSettle();
      expect(find.text('Satu nomor urut untuk semua surat keluar'), findsOneWidget);
      await t.tap(find.byKey(const Key('pengaturanSimpan')));
      await t.pumpAndSettle();
      expect((await db.doc('churches/C1/surat_nomor/pengaturan').get()).data()!['urutPerKode'], isFalse);
    });

    testWidgets('pilih jenis Surat Keputusan: pratinjau memakai kode SK', (t) async {
      await pump(t);
      await t.tap(find.byKey(const Key('suratTambah')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('jenisSurat')));
      await t.pumpAndSettle();
      await t.tap(find.text('Surat Keputusan (SK)').last);
      await t.pumpAndSettle();
      expect(find.textContaining('##/SK-BPJ/GKII/XII/2026'), findsOneWidget);
      await t.enterText(find.byKey(const Key('perihalField')), 'SK Panitia Natal');
      await t.tap(find.byKey(const Key('simpanSurat')));
      await t.pumpAndSettle();
      expect(find.text('01/SK-BPJ/GKII/XII/2026'), findsWidgets);
    });

    testWidgets('jemaat biasa tidak bisa membuka menu Surat', (t) async {
      UserManager().userRole = 'user';
      await pump(t);
      expect(find.byKey(const Key('suratDitolak')), findsOneWidget);
      expect(find.byKey(const Key('suratTambah')), findsNothing);
    });
  });
}
