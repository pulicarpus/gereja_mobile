// Scan/lampiran untuk Surat Masuk dan Surat Keluar.
//
// Android: pemindai dokumen ML Kit (potong tepi otomatis, banyak halaman,
// boleh ambil dari galeri). Windows/lainnya: pilih foto atau PDF dari komputer.
// Berkas disimpan di Firebase Storage
//   surat/{jemaat|daerah}/{id unit}/{surat_keluar|surat_masuk}/{id surat}/{nama}
// dan dicatat di field `lampiran` dokumen surat.
import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

import 'surat_nomor.dart';
import 'upload_support.dart';

const maksLampiranPerSurat = 20;

class LampiranSurat {
  final String url, path, nama, tipe;
  final int ukuran;
  const LampiranSurat({required this.url, required this.path, required this.nama, required this.tipe, required this.ukuran});

  bool get pdf => tipe == 'application/pdf';

  Map<String, dynamic> toMap() => {'url': url, 'path': path, 'nama': nama, 'tipe': tipe, 'ukuran': ukuran};

  static List<LampiranSurat> dari(Object? list) => [
        if (list is List)
          for (final m in list)
            if (m is Map && m['url'] is String)
              LampiranSurat(
                url: m['url'] as String,
                path: '${m['path'] ?? ''}',
                nama: '${m['nama'] ?? ''}',
                tipe: '${m['tipe'] ?? ''}',
                ukuran: (m['ukuran'] as num?)?.toInt() ?? 0,
              ),
      ];
}

/// Everything that touches the device or Storage, so tests can replace it.
class SuratLampiranIo {
  final bool bisaPindai;
  final Future<List<File>> Function() pindai;
  final Future<List<File>> Function() pilih;
  final Future<String> Function(String path, File file, SettableMetadata meta) unggah;
  final Future<void> Function(String path) hapus;
  final Future<void> Function(LampiranSurat l) bukaPdf;

  const SuratLampiranIo({
    required this.bisaPindai,
    required this.pindai,
    required this.pilih,
    required this.unggah,
    required this.hapus,
    required this.bukaPdf,
  });

  static SuratLampiranIo get perangkat => SuratLampiranIo(
        bisaPindai: Platform.isAndroid,
        pindai: _pindaiMlKit,
        pilih: _pilihBerkas,
        unggah: _unggahStorage,
        hapus: (path) => FirebaseStorage.instance.ref(path).delete(),
        bukaPdf: (l) async {
          if (!await launchUrl(Uri.parse(l.url), mode: LaunchMode.externalApplication)) throw StateError('PDF tidak bisa dibuka');
        },
      );
}

Future<List<File>> _pindaiMlKit() async {
  final scanner = DocumentScanner(
    options: DocumentScannerOptions(mode: ScannerMode.full, pageLimit: maksLampiranPerSurat, isGalleryImport: true),
  );
  try {
    final r = await scanner.scanDocument();
    return [for (final p in r.images ?? const <String>[]) File(p)];
  } finally {
    unawaited(scanner.close().catchError((_) {}));
  }
}

Future<List<File>> _pilihBerkas() async {
  final r = await FilePicker.platform.pickFiles(
    allowMultiple: true,
    type: FileType.custom,
    allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
  );
  return [for (final f in r?.files ?? const <PlatformFile>[]) if (f.path != null) File(f.path!)];
}

Future<String> _unggahStorage(String path, File file, SettableMetadata meta) async {
  final ref = FirebaseStorage.instance.ref(path);
  final task = ref.putFile(file, meta);
  try {
    await task.timeout(const Duration(seconds: 120));
  } on TimeoutException {
    await task.cancel();
    rethrow;
  }
  return ref.getDownloadURL().timeout(const Duration(seconds: 30));
}

String _ekstensi(String tipe) => switch (tipe) {
      'application/pdf' => 'pdf',
      'image/png' => 'png',
      'image/webp' => 'webp',
      _ => 'jpg',
    };

extension SuratLampiranRepo on SuratRepository {
  String folderLampiran(String koleksi, String id) => 'surat/${scope.daerah ? 'daerah' : 'jemaat'}/${scope.root(db).id}/$koleksi/$id';

  /// Uploads [files] and records them on the letter. Pages uploaded before a
  /// failure are still recorded, then the error is rethrown.
  Future<int> tambahLampiran(String koleksi, String id, List<File> files, String uid, SuratLampiranIo io) async {
    if (files.isEmpty) return 0;
    final doc = (koleksi == 'surat_keluar' ? keluar : masuk).doc(id);
    final ada = LampiranSurat.dari((await doc.get()).data()?['lampiran']).length;
    if (ada + files.length > maksLampiranPerSurat) throw StateError('Maksimal $maksLampiranPerSurat halaman/berkas per surat.');
    final jadi = <LampiranSurat>[];
    Object? galat;
    StackTrace? jejak;
    final waktu = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < files.length; i++) {
      try {
        final meta = await prepareUpload(files[i], attachment: true);
        final tipe = meta.contentType ?? '';
        if (!(tipe.startsWith('image/') || tipe == 'application/pdf')) throw StateError('Scan harus berupa foto atau PDF.');
        final nama = '${waktu}_${i + 1}.${_ekstensi(tipe)}';
        final path = '${folderLampiran(koleksi, id)}/$nama';
        final url = await io.unggah(path, files[i], meta);
        jadi.add(LampiranSurat(url: url, path: path, nama: nama, tipe: tipe, ukuran: await files[i].length()));
      } catch (e, s) {
        galat = e;
        jejak = s;
        break;
      }
    }
    if (jadi.isNotEmpty) {
      await doc.update({
        'lampiran': FieldValue.arrayUnion([for (final l in jadi) l.toMap()]),
        'diubahOleh': uid,
        'diubahPada': FieldValue.serverTimestamp(),
      });
    }
    if (galat != null) Error.throwWithStackTrace(galat, jejak!);
    return jadi.length;
  }

  Future<void> hapusLampiran(String koleksi, String id, LampiranSurat l, String uid, SuratLampiranIo io) async {
    await (koleksi == 'surat_keluar' ? keluar : masuk).doc(id).update({
      'lampiran': FieldValue.arrayRemove([l.toMap()]),
      'diubahOleh': uid,
      'diubahPada': FieldValue.serverTimestamp(),
    });
    try {
      await io.hapus(l.path);
    } catch (_) {
      // The record is gone; a leftover file in Storage is harmless.
    }
  }
}

/// Scan section of a form: buttons plus the pages picked so far (not uploaded yet).
class PilihScanSurat extends StatelessWidget {
  final SuratLampiranIo io;
  final List<File> berkas;
  final ValueChanged<List<File>> onChanged;
  const PilihScanSurat({super.key, required this.io, required this.berkas, required this.onChanged});

  Future<void> _tambah(BuildContext context, Future<List<File>> Function() ambil) async {
    try {
      final baru = await ambil();
      if (baru.isEmpty) return;
      final semua = [...berkas, ...baru];
      if (semua.length > maksLampiranPerSurat && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Maksimal $maksLampiranPerSurat halaman/berkas per surat.')));
      }
      onChanged(semua.take(maksLampiranPerSurat).toList());
    } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Scan belum berhasil: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 12),
      Text('Scan surat (opsional)', style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (io.bisaPindai)
          FilledButton.tonalIcon(
            key: const Key('scanPindai'),
            onPressed: () => _tambah(context, io.pindai),
            icon: const Icon(Icons.document_scanner),
            label: const Text('Pindai dengan kamera'),
          ),
        OutlinedButton.icon(
          key: const Key('scanPilih'),
          onPressed: () => _tambah(context, io.pilih),
          icon: const Icon(Icons.attach_file),
          label: Text(io.bisaPindai ? 'Pilih foto/PDF' : 'Pilih scan (foto/PDF)'),
        ),
      ]),
      if (berkas.isNotEmpty) ...[
        const SizedBox(height: 8),
        SizedBox(
          height: 96,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: berkas.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) => Stack(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(width: 72, height: 96, child: _thumbFile(berkas[i])),
              ),
              Positioned(
                right: 0,
                top: 0,
                child: InkWell(
                  key: Key('scanBuang$i'),
                  onTap: () => onChanged([...berkas]..removeAt(i)),
                  child: const CircleAvatar(radius: 11, backgroundColor: Colors.black54, child: Icon(Icons.close, size: 14, color: Colors.white)),
                ),
              ),
            ]),
          ),
        ),
        Text('${berkas.length} halaman/berkas, diunggah saat disimpan.', key: const Key('scanJumlah'), style: const TextStyle(fontSize: 12, color: Colors.black54)),
      ],
    ]);
  }
}

Widget _ikonPdf() => Container(
      color: Colors.red.shade50,
      alignment: Alignment.center,
      child: const Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.picture_as_pdf, color: Colors.red), Text('PDF', style: TextStyle(fontSize: 11))]),
    );

Widget _rusak() => Container(color: Colors.grey.shade200, alignment: Alignment.center, child: const Icon(Icons.broken_image, color: Colors.grey));

Widget _thumbFile(File f) => f.path.toLowerCase().endsWith('.pdf')
    ? _ikonPdf()
    : Image.file(f, fit: BoxFit.cover, cacheWidth: 200, errorBuilder: (_, __, ___) => _rusak());

/// Thumbnails of uploaded scans in a letter's detail sheet.
class GaleriLampiran extends StatelessWidget {
  final List<LampiranSurat> items;
  final void Function(int index) onBuka;
  const GaleriLampiran({super.key, required this.items, required this.onBuka});

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const Text('Belum ada scan surat.', key: Key('lampiranKosong'), style: TextStyle(color: Colors.black54));
    return SizedBox(
      height: 96,
      child: ListView.separated(
        key: const Key('lampiranGaleri'),
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) => InkWell(
          key: Key('lampiran$i'),
          onTap: () => onBuka(i),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              width: 72,
              height: 96,
              child: items[i].pdf ? _ikonPdf() : Image.network(items[i].url, fit: BoxFit.cover, cacheWidth: 200, errorBuilder: (_, __, ___) => _rusak()),
            ),
          ),
        ),
      ),
    );
  }
}

/// Full-screen pages of a scan; PDFs open in the PDF viewer of the device.
class LihatLampiranPage extends StatefulWidget {
  final List<LampiranSurat> items;
  final int awal;
  final String judul;
  final Future<void> Function(LampiranSurat l)? onHapus;
  final SuratLampiranIo io;
  const LihatLampiranPage({super.key, required this.items, required this.awal, required this.judul, required this.io, this.onHapus});

  @override
  State<LihatLampiranPage> createState() => _LihatLampiranPageState();
}

class _LihatLampiranPageState extends State<LihatLampiranPage> {
  late final pages = PageController(initialPage: widget.awal);
  late int i = widget.awal;

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  Future<void> _hapus() async {
    final l = widget.items[i];
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Hapus halaman scan ini?'),
        content: const Text('Hanya gambar/berkas scan yang dihapus. Data dan nomor surat tetap.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Tidak')),
          FilledButton(key: const Key('lampiranHapusOk'), onPressed: () => Navigator.pop(c, true), child: const Text('Hapus')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.onHapus!(l);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal menghapus: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${widget.judul} · ${i + 1}/${widget.items.length}'),
        actions: [
          if (widget.onHapus != null) IconButton(key: const Key('lampiranHapus'), tooltip: 'Hapus halaman ini', icon: const Icon(Icons.delete_outline), onPressed: _hapus),
        ],
      ),
      body: PageView.builder(
        controller: pages,
        itemCount: widget.items.length,
        onPageChanged: (p) => setState(() => i = p),
        itemBuilder: (_, p) {
          final l = widget.items[p];
          if (l.pdf) {
            return Center(
              child: FilledButton.icon(
                key: const Key('lampiranBukaPdf'),
                onPressed: () async {
                  try {
                    await widget.io.bukaPdf(l);
                  } catch (e) {
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                  }
                },
                icon: const Icon(Icons.picture_as_pdf),
                label: const Text('Buka PDF'),
              ),
            );
          }
          return InteractiveViewer(
            maxScale: 6,
            child: Center(
              child: Image.network(
                l.url,
                loadingBuilder: (_, child, progress) => progress == null ? child : const CircularProgressIndicator(),
                errorBuilder: (_, __, ___) => const Text('Gambar tidak bisa dimuat (perlu internet).', style: TextStyle(color: Colors.white)),
              ),
            ),
          );
        },
      ),
    );
  }
}
