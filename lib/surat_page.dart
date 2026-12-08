// Menu "Surat": buku Surat Keluar (nomor otomatis) dan Surat Masuk, untuk
// jemaat (admin gereja itu / superadmin) dan daerah (admin daerah itu /
// superadmin). Lihat surat_nomor.dart untuk aturan penomoran.
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import 'surat_lampiran.dart';
import 'surat_nomor.dart';
import 'user_manager.dart';

/// Only admin/superadmin: church admins for their own church, region admins
/// for their own region; superadmin everywhere.
bool bolehKelolaSurat(UserManager u, SuratScope s) {
  if (u.userId == null) return false;
  if (u.isSuperAdmin()) return true;
  if (s.daerah) return u.canEditRegion(s.id);
  return u.isAdmin() && UserManager.nonEmpty(u.originalChurchId) == s.id;
}

String _tgl(Object? t) => t is Timestamp ? DateFormat('d MMM yyyy', 'id_ID').format(t.toDate()) : '-';

class SuratPage extends StatefulWidget {
  final SuratScope scope;
  final FirebaseFirestore? db;
  final DateTime Function() now;
  final SuratLampiranIo? lampiranIo;
  const SuratPage({super.key, required this.scope, this.db, this.now = DateTime.now, this.lampiranIo});

  @override
  State<SuratPage> createState() => _SuratPageState();
}

class _SuratPageState extends State<SuratPage> with SingleTickerProviderStateMixin {
  late final SuratRepository repo = SuratRepository(widget.db ?? FirebaseFirestore.instance, widget.scope);
  late final TabController tabs = TabController(length: 2, vsync: this)..addListener(() => setState(() {}));
  late final SuratLampiranIo io = widget.lampiranIo ?? SuratLampiranIo.perangkat;
  late int tahun = widget.now().year;
  String query = '';
  final _search = TextEditingController();
  final user = UserManager();

  String get uid => user.userId ?? '';
  String get nama => user.userNama ?? '';

  @override
  void dispose() {
    tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _sorted(QuerySnapshot<Map<String, dynamic>>? s, String key) {
    final docs = [...?s?.docs.where((d) => suratCocok(d.data(), query))];
    docs.sort((a, b) => ((b.data()[key] as num?) ?? 0).compareTo((a.data()[key] as num?) ?? 0));
    return docs;
  }

  @override
  Widget build(BuildContext context) {
    if (!bolehKelolaSurat(user, widget.scope)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Surat')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('Menu Surat hanya untuk admin dan superadmin.', key: Key('suratDitolak'), textAlign: TextAlign.center),
          ),
        ),
      );
    }
    final years = [for (var y = widget.now().year; y >= widget.now().year - 5; y--) y];
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        backgroundColor: Colors.indigo.shade900,
        foregroundColor: Colors.white,
        title: Text('Surat — ${widget.scope.nama}', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          DropdownButton<int>(
            key: const Key('suratTahun'),
            value: tahun,
            dropdownColor: Colors.indigo.shade800,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            underline: const SizedBox(),
            iconEnabledColor: Colors.white,
            items: [for (final y in years) DropdownMenuItem(value: y, child: Text('$y'))],
            onChanged: (y) => setState(() => tahun = y!),
          ),
          IconButton(key: const Key('suratPdf'), tooltip: 'Buku agenda (PDF)', icon: const Icon(Icons.picture_as_pdf), onPressed: _exportPdf),
          IconButton(key: const Key('suratPengaturan'), tooltip: 'Pengaturan nomor', icon: const Icon(Icons.settings), onPressed: _pengaturan),
        ],
        bottom: TabBar(
          controller: tabs,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          indicatorColor: Colors.amber,
          tabs: const [Tab(text: 'SURAT KELUAR'), Tab(text: 'SURAT MASUK')],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('suratTambah'),
        backgroundColor: Colors.indigo.shade900,
        foregroundColor: Colors.white,
        onPressed: tabs.index == 0 ? _ambilNomor : _catatMasuk,
        icon: Icon(tabs.index == 0 ? Icons.confirmation_number_outlined : Icons.move_to_inbox),
        label: Text(tabs.index == 0 ? 'Ambil Nomor Surat' : 'Catat Surat Masuk'),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: TextField(
            key: const Key('suratCari'),
            controller: _search,
            decoration: InputDecoration(
              hintText: 'Cari nomor, perihal, tujuan/pengirim',
              prefixIcon: const Icon(Icons.search),
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() {
                            query = '';
                            _search.clear();
                          })),
            ),
            onChanged: (v) => setState(() => query = v),
          ),
        ),
        Expanded(
          child: TabBarView(controller: tabs, children: [
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: repo.keluarTahun(tahun),
              builder: (c, s) => _list(s, 'urut', _keluarTile, 'Belum ada surat keluar tahun $tahun.'),
            ),
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: repo.masukTahun(tahun),
              builder: (c, s) => _list(s, 'agenda', _masukTile, 'Belum ada surat masuk tahun $tahun.'),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _list(AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> s, String key, Widget Function(QueryDocumentSnapshot<Map<String, dynamic>>) tile,
      String empty) {
    if (s.hasError) return Center(child: Text('Gagal memuat: ${s.error}'));
    if (!s.hasData) return const Center(child: CircularProgressIndicator());
    final docs = _sorted(s.data, key);
    if (docs.isEmpty) {
      return Center(child: Text(query.isEmpty ? empty : 'Tidak ada surat yang cocok dengan "$query".', textAlign: TextAlign.center));
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
      itemCount: docs.length,
      itemBuilder: (_, i) => tile(docs[i]),
    );
  }

  Widget _keluarTile(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data();
    final batal = d['status'] == 'batal';
    return Card(
      key: Key('keluar_${doc.id}'),
      child: ListTile(
        onTap: () => _detailKeluar(doc.id, d),
        title: Text('${d['nomor']}',
            style: TextStyle(
                fontWeight: FontWeight.bold,
                color: batal ? Colors.red.shade300 : Colors.indigo.shade900,
                decoration: batal ? TextDecoration.lineThrough : null)),
        subtitle: Text('${d['perihal']}\n${(d['tujuan'] as String?)?.isNotEmpty == true ? 'Kepada: ${d['tujuan']} · ' : ''}${_tgl(d['tanggal'])}',
            maxLines: 2, overflow: TextOverflow.ellipsis),
        isThreeLine: true,
        trailing: batal
            ? const Chip(label: Text('BATAL', style: TextStyle(color: Colors.white, fontSize: 11)), backgroundColor: Colors.red)
            : Text(suratJenis[d['jenis']] ?? '', style: const TextStyle(fontSize: 11, color: Colors.black54)),
      ),
    );
  }

  Widget _masukTile(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data();
    final selesai = d['status'] == 'selesai';
    return Card(
      key: Key('masuk_${doc.id}'),
      child: ListTile(
        onTap: () => _detailMasuk(doc.id, d),
        leading: CircleAvatar(
          backgroundColor: selesai ? Colors.green.shade100 : Colors.orange.shade100,
          child: Text('${d['agenda']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
        ),
        title: Text('${d['perihal']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(
            'Dari: ${d['pengirim']}\n${(d['nomorSurat'] as String?)?.isNotEmpty == true ? '${d['nomorSurat']} · ' : ''}diterima ${_tgl(d['diterima'])}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis),
        isThreeLine: true,
        trailing: Icon(selesai ? Icons.check_circle : Icons.mark_email_unread_outlined, color: selesai ? Colors.green : Colors.orange),
      ),
    );
  }

  // ---- surat keluar ---------------------------------------------------------

  Future<void> _ambilNomor() async {
    final p = await repo.pengaturan();
    if (!mounted) return;
    final r = await Navigator.push<({String id, String nomor})>(
      context,
      MaterialPageRoute(builder: (_) => _FormKeluar(repo: repo, io: io, pengaturan: p, now: widget.now(), uid: uid, nama: nama)),
    );
    if (r == null || !mounted) return;
    setState(() => tahun = int.tryParse(r.nomor.split('/').last) ?? tahun);
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Nomor surat'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          SelectableText(r.nomor,
              key: const Key('nomorBaru'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text('Tulis nomor ini di surat. Nomor tidak bisa dihapus; jika surat tidak jadi dikirim, tandai BATAL.',
              style: TextStyle(fontSize: 12, color: Colors.black54), textAlign: TextAlign.center),
        ]),
        actions: [
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: r.nomor));
              Navigator.pop(c);
              _snack('Nomor disalin');
            },
            icon: const Icon(Icons.copy),
            label: const Text('Salin'),
          ),
          FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Selesai')),
        ],
      ),
    );
  }

  Future<void> _detailKeluar(String id, Map<String, dynamic> d) async {
    final batal = d['status'] == 'batal';
    final aksi = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            SelectableText('${d['nomor']}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            if (batal)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('BATAL — ${d['alasanBatal'] ?? ''}',
                    key: const Key('alasanBatal'), style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
              ),
            const Divider(),
            _baris('Jenis', suratJenis[d['jenis']] ?? '${d['jenis']}'),
            _baris('Tanggal', _tgl(d['tanggal'])),
            _baris('Perihal', '${d['perihal']}'),
            _baris('Kepada', '${d['tujuan'] ?? ''}'),
            if ((d['keterangan'] as String?)?.isNotEmpty == true) _baris('Keterangan', '${d['keterangan']}'),
            _baris('Dibuat oleh', '${d['namaPembuat'] ?? ''}'),
            const SizedBox(height: 8),
            GaleriLampiran(items: LampiranSurat.dari(d['lampiran']), onBuka: (i) => Navigator.pop(c, 'lihat:$i')),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(onPressed: () => Navigator.pop(c, 'salin'), icon: const Icon(Icons.copy), label: const Text('Salin nomor')),
              if (!batal)
                OutlinedButton.icon(
                    key: const Key('suratTambahScan'),
                    onPressed: () => Navigator.pop(c, 'scan'),
                    icon: const Icon(Icons.document_scanner),
                    label: const Text('Tambah scan')),
              if (!batal)
                OutlinedButton.icon(
                    key: const Key('suratUbah'), onPressed: () => Navigator.pop(c, 'ubah'), icon: const Icon(Icons.edit), label: const Text('Ubah')),
              if (!batal)
                FilledButton.icon(
                  key: const Key('suratBatalkan'),
                  style: FilledButton.styleFrom(backgroundColor: Colors.red),
                  onPressed: () => Navigator.pop(c, 'batal'),
                  icon: const Icon(Icons.block),
                  label: const Text('Batalkan'),
                ),
            ]),
          ]),
        ),
      ),
    );
    if (!mounted || aksi == null) return;
    if (await _aksiLampiran(aksi, 'surat_keluar', id, d, '${d['nomor']}', bolehHapus: !batal)) return;
    if (aksi == 'salin') {
      await Clipboard.setData(ClipboardData(text: '${d['nomor']}'));
      _snack('Nomor disalin');
    } else if (aksi == 'batal') {
      final alasan = await _tanya(
          'Batalkan ${d['nomor']}?', 'Alasan pembatalan', 'Nomor tetap tercatat di buku agenda dengan tanda BATAL dan tidak dipakai lagi.');
      if (alasan == null) return;
      await _jalan(() => repo.batalkan(id, alasan, uid), 'Surat ditandai BATAL');
    } else if (aksi == 'ubah') {
      await Navigator.push(context,
          MaterialPageRoute(builder: (_) => _FormKeluar(repo: repo, io: io, pengaturan: null, now: widget.now(), uid: uid, nama: nama, ubahId: id, awal: d)));
    }
  }

  Widget _baris(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 96, child: Text(k, style: const TextStyle(color: Colors.black54))),
          Expanded(child: Text(v.isEmpty ? '-' : v)),
        ]),
      );

  Future<String?> _tanya(String judul, String label, String info) {
    final ctl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(judul),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(info, style: const TextStyle(fontSize: 13)),
          TextField(key: const Key('alasanField'), controller: ctl, autofocus: true, decoration: InputDecoration(labelText: label)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Tidak')),
          FilledButton(
            key: const Key('alasanOk'),
            onPressed: () => ctl.text.trim().isEmpty ? null : Navigator.pop(c, ctl.text.trim()),
            child: const Text('Ya, batalkan'),
          ),
        ],
      ),
    );
  }

  Future<void> _jalan(Future<void> Function() f, String ok) async {
    try {
      await f();
      _snack(ok);
    } catch (e) {
      _snack('Gagal: $e');
    }
  }

  // ---- surat masuk ----------------------------------------------------------

  Future<void> _catatMasuk() async {
    final r = await Navigator.push<int>(context, MaterialPageRoute(builder: (_) => _FormMasuk(repo: repo, io: io, now: widget.now(), uid: uid, nama: nama)));
    if (r != null && mounted) _snack('Surat masuk dicatat dengan nomor agenda $r');
  }

  Future<void> _detailMasuk(String id, Map<String, dynamic> d) async {
    final selesai = d['status'] == 'selesai';
    final aksi = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Agenda No. ${d['agenda']} / ${d['tahun']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const Divider(),
            _baris('Pengirim', '${d['pengirim']}'),
            _baris('Nomor surat', '${d['nomorSurat'] ?? ''}'),
            _baris('Tgl surat', _tgl(d['tanggalSurat'])),
            _baris('Diterima', _tgl(d['diterima'])),
            _baris('Perihal', '${d['perihal']}'),
            if ((d['keterangan'] as String?)?.isNotEmpty == true) _baris('Keterangan', '${d['keterangan']}'),
            const SizedBox(height: 8),
            GaleriLampiran(items: LampiranSurat.dari(d['lampiran']), onBuka: (i) => Navigator.pop(c, 'lihat:$i')),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('suratTambahScan'),
              onPressed: () => Navigator.pop(c, 'scan'),
              icon: const Icon(Icons.document_scanner),
              label: const Text('Tambah scan'),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const Key('masukStatus'),
              onPressed: () => Navigator.pop(c, 'status'),
              icon: Icon(selesai ? Icons.undo : Icons.check),
              label: Text(selesai ? 'Tandai belum selesai' : 'Tandai sudah ditindaklanjuti'),
            ),
          ]),
        ),
      ),
    );
    if (!mounted || aksi == null) return;
    if (await _aksiLampiran(aksi, 'surat_masuk', id, d, 'Agenda ${d['agenda']}', bolehHapus: true)) return;
    if (aksi == 'status') await _jalan(() => repo.tandaiMasuk(id, !selesai, uid), selesai ? 'Ditandai belum selesai' : 'Ditandai selesai');
  }

  /// "scan" and "lihat:<i>" from a detail sheet. Returns true when handled.
  Future<bool> _aksiLampiran(String aksi, String koleksi, String id, Map<String, dynamic> d, String judul, {required bool bolehHapus}) async {
    if (aksi == 'scan') {
      final pilih = await _pilihSumberScan();
      if (pilih == null) return true;
      List<File> files;
      try {
        files = await pilih();
      } catch (e) {
        _snack('Scan belum berhasil: $e');
        return true;
      }
      if (files.isEmpty || !mounted) return true;
      _snack('Mengunggah ${files.length} halaman/berkas…');
      try {
        final n = await repo.tambahLampiran(koleksi, id, files, uid, io);
        _snack('$n scan ditambahkan');
      } catch (e) {
        _snack('Scan belum terunggah semua (perlu internet): $e');
      }
      return true;
    }
    if (aksi.startsWith('lihat:')) {
      final items = LampiranSurat.dari(d['lampiran']);
      final i = int.tryParse(aksi.substring(6)) ?? 0;
      if (items.isEmpty) return true;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => LihatLampiranPage(
            items: items,
            awal: i.clamp(0, items.length - 1),
            judul: judul,
            io: io,
            onHapus: bolehHapus ? (l) => repo.hapusLampiran(koleksi, id, l, uid, io) : null,
          ),
        ),
      );
      return true;
    }
    return false;
  }

  Future<Future<List<File>> Function()?> _pilihSumberScan() async {
    if (!io.bisaPindai) return io.pilih;
    return showModalBottomSheet<Future<List<File>> Function()>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              key: const Key('sumberPindai'),
              leading: const Icon(Icons.document_scanner),
              title: const Text('Pindai dengan kamera'),
              onTap: () => Navigator.pop(c, io.pindai)),
          ListTile(
              key: const Key('sumberPilih'),
              leading: const Icon(Icons.attach_file),
              title: const Text('Pilih foto/PDF'),
              onTap: () => Navigator.pop(c, io.pilih)),
        ]),
      ),
    );
  }

  // ---- pengaturan & ekspor --------------------------------------------------

  Future<void> _pengaturan() async {
    final p = await repo.pengaturan();
    if (!mounted) return;
    final badan = TextEditingController(text: p.badan);
    final lembaga = TextEditingController(text: p.lembaga);
    final now = widget.now();
    final mulai = TextEditingController(text: '${p.periodeMulai ?? now.year}');
    final selesai = TextEditingController(text: '${p.periodeSelesai ?? now.year + 3}');
    var urutan = p.urutan;
    var perPeriode = p.perPeriode;
    SuratPengaturan baca() {
      final b = bersihkanKode(badan.text), l = bersihkanKode(lembaga.text);
      return SuratPengaturan(
        badan: b.isEmpty ? '?' : b,
        lembaga: l.isEmpty ? '?' : l,
        urutan: urutan,
        perPeriode: perPeriode,
        periodeMulai: int.tryParse(mulai.text.trim()),
        periodeSelesai: int.tryParse(selesai.text.trim()),
      );
    }

    final simpan = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final contoh = baca();
          // Three letters in a row (SU, SK, SKh) show how the numbers run.
          final hitung = <String, int>{};
          final deret = [
            for (final k in ['SU', 'SK', 'SKh']) contoh.contoh(k, now, urut: hitung.update(contoh.penghitung(k), (n) => n + 1, ifAbsent: () => 1)),
          ];
          final salah = contoh.salahPeriode;
          return AlertDialog(
            title: const Text('Format nomor surat'),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Mengikuti Peraturan GKII Pasal V (Penulisan Kode dan Nomor Surat GKII).',
                    style: TextStyle(fontSize: 12, color: Colors.black54)),
                TextField(
                  key: const Key('badanField'),
                  controller: badan,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(labelText: 'Badan yang mengeluarkan surat', helperText: 'Bawaan: ${widget.scope.badan}'),
                  onChanged: (_) => set(() {}),
                ),
                TextField(
                  key: const Key('lembagaField'),
                  controller: lembaga,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'Organisasi induk', helperText: 'Bawaan: GKII'),
                  onChanged: (_) => set(() {}),
                ),
                const SizedBox(height: 12),
                const Text('Nomor urut', style: TextStyle(fontWeight: FontWeight.bold)),
                RadioGroup<String>(
                  groupValue: urutan,
                  onChanged: (v) => set(() => urutan = v!),
                  child: Column(children: [
                    for (final e in urutanSurat.entries)
                      RadioListTile<String>(
                        key: Key('urutan_${e.key}'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: e.key,
                        title: Text(e.value, style: const TextStyle(fontSize: 13)),
                      ),
                  ]),
                ),
                const Text('Nomor berlaku untuk', style: TextStyle(fontWeight: FontWeight.bold)),
                RadioGroup<bool>(
                  groupValue: perPeriode,
                  onChanged: (v) => set(() => perPeriode = v!),
                  child: const Column(children: [
                    RadioListTile<bool>(
                        key: Key('berlakuTahun'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: false,
                        title: Text('Satu tahun (mulai lagi dari 01 setiap Januari)', style: TextStyle(fontSize: 13))),
                    RadioListTile<bool>(
                        key: Key('berlakuPeriode'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: true,
                        title: Text('Satu periode pelayanan (mulai lagi dari 01 di periode baru)', style: TextStyle(fontSize: 13))),
                  ]),
                ),
                if (perPeriode)
                  Row(children: [
                    Expanded(
                      child: TextField(
                        key: const Key('periodeMulai'),
                        controller: mulai,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Periode dari tahun'),
                        onChanged: (_) => set(() {}),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        key: const Key('periodeSelesai'),
                        controller: selesai,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'sampai tahun'),
                        onChanged: (_) => set(() {}),
                      ),
                    ),
                  ]),
                if (salah != null) Text(salah, key: const Key('periodeSalah'), style: const TextStyle(color: Colors.red, fontSize: 12)),
                const SizedBox(height: 12),
                const Text('Contoh tiga surat berturut-turut (Umum, Keputusan, Khusus):', style: TextStyle(color: Colors.black54)),
                for (var i = 0; i < deret.length; i++)
                  Text(deret[i], key: Key('contohNomor$i'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(height: 8),
                const Text('SU = Surat Umum (undangan, pemberitahuan, permohonan, rekomendasi, himbauan, pengantar) · SK = Surat Keputusan · '
                    'SKh = Surat Khusus (nikah, baptisan, persembahan anak, sertifikat, piagam).\n'
                    'Perubahan hanya berlaku untuk nomor berikutnya.',
                    style: TextStyle(fontSize: 12, color: Colors.black54)),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
              FilledButton(key: const Key('pengaturanSimpan'), onPressed: salah == null ? () => Navigator.pop(c, true) : null, child: const Text('Simpan')),
            ],
          );
        },
      ),
    );
    if (simpan == true && mounted) {
      final p = baca();
      await _jalan(
          () => repo.simpanPengaturan(
              SuratPengaturan(
                badan: badan.text,
                lembaga: lembaga.text,
                urutan: p.urutan,
                perPeriode: p.perPeriode,
                periodeMulai: p.periodeMulai,
                periodeSelesai: p.periodeSelesai,
              ),
              uid),
          'Format nomor disimpan');
    }
  }

  Future<void> _exportPdf() async {
    final keluar = tabs.index == 0;
    final docs = _sorted(await (keluar ? repo.keluar : repo.masuk).where('tahun', isEqualTo: tahun).get(), keluar ? 'urut' : 'agenda')
        .reversed
        .map((d) => d.data())
        .toList();
    if (docs.isEmpty) {
      _snack('Belum ada surat untuk dicetak');
      return;
    }
    final judul = 'Buku Agenda Surat ${keluar ? 'Keluar' : 'Masuk'} $tahun';
    final pdf = pw.Document();
    pdf.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(24),
      build: (_) => [
        pw.Text(judul, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
        pw.Text(widget.scope.nama),
        pw.SizedBox(height: 10),
        pw.TableHelper.fromTextArray(
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
          cellStyle: const pw.TextStyle(fontSize: 9),
          headers: keluar
              ? ['No.', 'Nomor Surat', 'Tanggal', 'Jenis', 'Perihal', 'Kepada', 'Status']
              : ['Agenda', 'Diterima', 'Nomor Surat', 'Tgl Surat', 'Pengirim', 'Perihal', 'Status'],
          data: [
            for (final d in docs)
              keluar
                  ? [
                      '${d['urut']}',
                      '${d['nomor']}',
                      _tgl(d['tanggal']),
                      suratJenis[d['jenis']] ?? '',
                      '${d['perihal']}',
                      '${d['tujuan'] ?? ''}',
                      d['status'] == 'batal' ? 'BATAL: ${d['alasanBatal'] ?? ''}' : 'Terbit',
                    ]
                  : [
                      '${d['agenda']}',
                      _tgl(d['diterima']),
                      '${d['nomorSurat'] ?? ''}',
                      _tgl(d['tanggalSurat']),
                      '${d['pengirim']}',
                      '${d['perihal']}',
                      d['status'] == 'selesai' ? 'Selesai' : 'Baru',
                    ],
          ],
        ),
      ],
    ));
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/${judul.replaceAll(' ', '_')}.pdf');
    await file.writeAsBytes(await pdf.save());
    await Share.shareXFiles([XFile(file.path)], text: '$judul — ${widget.scope.nama}');
  }
}

class _FormKeluar extends StatefulWidget {
  final SuratRepository repo;
  final SuratLampiranIo io;
  final SuratPengaturan? pengaturan;
  final DateTime now;
  final String uid, nama;
  final String? ubahId;
  final Map<String, dynamic>? awal;
  const _FormKeluar({required this.repo, required this.io, required this.pengaturan, required this.now, required this.uid, required this.nama, this.ubahId, this.awal});
  @override
  State<_FormKeluar> createState() => _FormKeluarState();
}

class _FormKeluarState extends State<_FormKeluar> {
  late DateTime tanggal = widget.now;
  String jenis = 'UMUM';
  List<File> scan = [];
  late final perihal = TextEditingController(text: widget.awal?['perihal'] as String? ?? '');
  late final tujuan = TextEditingController(text: widget.awal?['tujuan'] as String? ?? '');
  late final keterangan = TextEditingController(text: widget.awal?['keterangan'] as String? ?? '');
  bool busy = false;

  bool get ubah => widget.ubahId != null;

  Future<void> _simpan() async {
    if (perihal.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Perihal wajib diisi')));
      return;
    }
    setState(() => busy = true);
    try {
      if (ubah) {
        await widget.repo.ubahKeluar(widget.ubahId!, perihal: perihal.text, tujuan: tujuan.text, keterangan: keterangan.text, uid: widget.uid);
        if (mounted) Navigator.pop(context);
      } else {
        final r = await widget.repo.ambilNomor(
            tanggal: tanggal,
            jenis: jenis,
            perihal: perihal.text,
            tujuan: tujuan.text,
            keterangan: keterangan.text,
            uid: widget.uid,
            namaPembuat: widget.nama);
        if (!mounted) return;
        await _unggahScan(context, widget.repo, widget.io, 'surat_keluar', r.id, scan, widget.uid);
        if (mounted) Navigator.pop(context, r);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Nomor belum bisa diambil (perlu internet): $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.pengaturan;
    return Scaffold(
      appBar: AppBar(title: Text(ubah ? 'Ubah ${widget.awal?['nomor']}' : 'Ambil Nomor Surat Keluar')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (!ubah) ...[
          ListTile(
            key: const Key('tanggalSurat'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: Text(DateFormat('EEEE, d MMMM yyyy', 'id_ID').format(tanggal)),
            subtitle: const Text('Tanggal surat (menentukan bulan dan tahun nomor)'),
            onTap: () async {
              final d = await showDatePicker(
                  context: context, initialDate: tanggal, firstDate: DateTime(widget.now.year - 1), lastDate: DateTime(widget.now.year, 12, 31));
              if (d != null) setState(() => tanggal = d);
            },
          ),
          DropdownButtonFormField<String>(
            key: const Key('jenisSurat'),
            initialValue: jenis,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Jenis surat'),
            items: [for (final e in suratJenisKode.entries) DropdownMenuItem(value: e.key, child: Text('${e.value.label} (${e.value.kode})'))],
            onChanged: (v) => setState(() => jenis = v!),
          ),
        ],
        TextField(key: const Key('perihalField'), controller: perihal, decoration: const InputDecoration(labelText: 'Perihal *')),
        TextField(key: const Key('tujuanField'), controller: tujuan, decoration: const InputDecoration(labelText: 'Kepada / tujuan')),
        TextField(controller: keterangan, maxLines: 3, minLines: 1, decoration: const InputDecoration(labelText: 'Keterangan (opsional)')),
        if (!ubah) PilihScanSurat(io: widget.io, berkas: scan, onChanged: (f) => setState(() => scan = f)),
        if (p != null) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.indigo.shade50, borderRadius: BorderRadius.circular(12)),
            child: Text(
              'Nomor akan berbentuk:\n${p.contoh(kodeSuratUntuk(jenis), tanggal, urut: 0).replaceFirst('00', '##')}\n'
              '## = nomor urut berikutnya ${p.labelBuku(tanggal)}, diberikan saat disimpan.',
              key: const Key('pratinjauNomor'),
            ),
          ),
        ],
        const SizedBox(height: 20),
        FilledButton.icon(
          key: const Key('simpanSurat'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), backgroundColor: Colors.indigo.shade900),
          onPressed: busy ? null : _simpan,
          icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check),
          label: Text(ubah ? 'Simpan perubahan' : 'Ambil nomor & simpan'),
        ),
      ]),
    );
  }
}

class _FormMasuk extends StatefulWidget {
  final SuratRepository repo;
  final SuratLampiranIo io;
  final DateTime now;
  final String uid, nama;
  const _FormMasuk({required this.repo, required this.io, required this.now, required this.uid, required this.nama});
  @override
  State<_FormMasuk> createState() => _FormMasukState();
}

class _FormMasukState extends State<_FormMasuk> {
  late DateTime diterima = widget.now;
  DateTime? tanggalSurat;
  List<File> scan = [];
  final nomor = TextEditingController(), pengirim = TextEditingController(), perihal = TextEditingController(), ket = TextEditingController();
  bool busy = false;

  Future<DateTime?> _pilih(DateTime awal) =>
      showDatePicker(context: context, initialDate: awal, firstDate: DateTime(widget.now.year - 2), lastDate: widget.now);

  Future<void> _simpan() async {
    if (pengirim.text.trim().isEmpty || perihal.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pengirim dan perihal wajib diisi')));
      return;
    }
    setState(() => busy = true);
    try {
      final r = await widget.repo.catatMasuk(
          diterima: diterima,
          tanggalSurat: tanggalSurat,
          nomorSurat: nomor.text,
          pengirim: pengirim.text,
          perihal: perihal.text,
          keterangan: ket.text,
          uid: widget.uid,
          namaPembuat: widget.nama);
      if (!mounted) return;
      await _unggahScan(context, widget.repo, widget.io, 'surat_masuk', r.id, scan, widget.uid);
      if (mounted) Navigator.pop(context, r.agenda);
    } catch (e) {
      if (!mounted) return;
      setState(() => busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal menyimpan (perlu internet): $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = DateFormat('d MMMM yyyy', 'id_ID');
    return Scaffold(
      appBar: AppBar(title: const Text('Catat Surat Masuk')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(key: const Key('pengirimField'), controller: pengirim, decoration: const InputDecoration(labelText: 'Pengirim *')),
        TextField(key: const Key('nomorMasukField'), controller: nomor, decoration: const InputDecoration(labelText: 'Nomor surat dari pengirim')),
        TextField(key: const Key('perihalMasukField'), controller: perihal, decoration: const InputDecoration(labelText: 'Perihal *')),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_note),
          title: Text(tanggalSurat == null ? 'Tanggal surat (opsional)' : f.format(tanggalSurat!)),
          onTap: () async {
            final d = await _pilih(tanggalSurat ?? widget.now);
            if (d != null) setState(() => tanggalSurat = d);
          },
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.move_to_inbox),
          title: Text('Diterima ${f.format(diterima)}'),
          onTap: () async {
            final d = await _pilih(diterima);
            if (d != null) setState(() => diterima = d);
          },
        ),
        TextField(controller: ket, maxLines: 3, minLines: 1, decoration: const InputDecoration(labelText: 'Keterangan / tindak lanjut (opsional)')),
        PilihScanSurat(io: widget.io, berkas: scan, onChanged: (f) => setState(() => scan = f)),
        const SizedBox(height: 20),
        FilledButton.icon(
          key: const Key('simpanMasuk'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), backgroundColor: Colors.indigo.shade900),
          onPressed: busy ? null : _simpan,
          icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check),
          label: Text(busy && scan.isNotEmpty ? 'Menyimpan & mengunggah scan…' : 'Simpan'),
        ),
      ]),
    );
  }
}

/// After the letter is saved: upload its scans. A failed upload never loses
/// the letter or its number; the admin can add the scan later from the detail.
Future<void> _unggahScan(BuildContext context, SuratRepository repo, SuratLampiranIo io, String koleksi, String id, List<File> scan, String uid) async {
  if (scan.isEmpty) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await repo.tambahLampiran(koleksi, id, scan, uid, io);
  } catch (e) {
    messenger.showSnackBar(SnackBar(
        duration: const Duration(seconds: 8),
        content: Text('Surat sudah tersimpan, tetapi scan belum terunggah semua: $e\nTambahkan lagi lewat "Tambah scan" di detail surat.')));
  }
}
