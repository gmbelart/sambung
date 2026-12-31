import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sambung/remote_files.dart';
import 'package:sambung/strings.dart';
import 'package:sambung/terminal_page.dart';
import 'package:sambung/vault.dart';

import 'ssh_server.dart';

const _fast = KdfParams(memory: 64, iterations: 1);

/// Menulis file acak berukuran [totalBytes] secara streaming tanpa memakan
/// banyak memori. Mengembalikan checksum sederhana (FNV-1a 64-bit).
Future<int> _writeRandomFile(File file, int totalBytes, {int seed = 42}) async {
  final rng = Random(seed);
  final block = Uint8List(64 * 1024);
  for (var i = 0; i < block.length; i++) {
    block[i] = rng.nextInt(256);
  }
  final raf = await file.open(mode: FileMode.write);
  var hash = 0x811c9dc5;
  var remaining = totalBytes;
  var chunkIndex = 0;
  try {
    while (remaining > 0) {
      final n = min(remaining, block.length);
      // Variasikan tiap blok agar isi tidak berulang persis.
      block[0] = (chunkIndex * 31) & 0xff;
      block[n - 1] = (chunkIndex * 17 + 7) & 0xff;
      final slice = n == block.length
          ? block
          : Uint8List.sublistView(block, 0, n);
      await raf.writeFrom(slice);
      for (var i = 0; i < n; i++) {
        hash = ((hash ^ slice[i]) * 0x01000193) & 0x7fffffff;
      }
      remaining -= n;
      chunkIndex++;
    }
  } finally {
    await raf.close();
  }
  return hash;
}

Future<int> _hashFile(File file) async {
  var hash = 0x811c9dc5;
  await for (final chunk in file.openRead()) {
    for (final b in chunk) {
      hash = ((hash ^ b) * 0x01000193) & 0x7fffffff;
    }
  }
  return hash;
}

bool _isRoot() {
  if (!Platform.isLinux && !Platform.isMacOS) return false;
  final r = Process.runSync('id', ['-u']);
  return r.exitCode == 0 && (r.stdout as String).trim() == '0';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final skip = TestSshServer.missing;
  late TestSshServer server;
  late Vault vault;
  late Directory workDir;

  if (skip == null) {
    setUpAll(() async => server = await TestSshServer.start());
    tearDownAll(() => server.dispose());
  }

  setUp(() async {
    workDir = Directory.systemTemp.createTempSync('sambung_files_test_');
    vault = await Vault.create(
      File('${workDir.path}/vault.json'),
      'p',
      kdf: _fast,
    );
  });

  tearDown(() {
    // Kembalikan izin folder/berkas sebelum menghapus agar cleanup selalu aman.
    if (Platform.isLinux || Platform.isMacOS) {
      Process.runSync('chmod', ['-R', 'u+rwx', workDir.path]);
    }
    if (workDir.existsSync()) workDir.deleteSync(recursive: true);
  });

  Future<void> until(bool Function() done, {int maxSteps = 200}) async {
    for (var i = 0; i < maxSteps && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(done(), isTrue);
  }

  Future<(SshSession, SftpRemoteFiles)> openSftp() async {
    final session = SshSession(
      server.host('s'),
      vault,
      (_, _, _) async => false,
      (_, _, {echo = false}) async => null,
    );
    await until(() => session.status == SessionStatus.connected);
    final files = await SftpRemoteFiles.open(session.client!);
    return (session, files);
  }

  group('pembersihan nama dan utilitas', () {
    test('pembersihan nama lokal: ../../x, a/b, CON, nama.', () {
      for (final raw in [
        '../../x',
        'a/b',
        r'a\b',
        'CON',
        'nul.txt',
        'COM1',
        'LPT9.log',
        'nama.',
        'nama   ',
        'halo\x00dunia\n.txt',
        '..',
        '...',
        '   ',
      ]) {
        final clean = sanitizeLocalFilename(raw);
        expect(clean, isNotEmpty, reason: raw);
        expect(clean.contains('/'), isFalse, reason: '$raw -> $clean');
        expect(clean.contains(r'\'), isFalse, reason: '$raw -> $clean');
        expect(clean.contains('..'), isFalse, reason: '$raw -> $clean');
        expect(
          RegExp(r'[\x00-\x1F\x7F]').hasMatch(clean),
          isFalse,
          reason: '$raw -> $clean',
        );
        expect(clean.endsWith('.'), isFalse, reason: '$raw -> $clean');
        expect(clean.endsWith(' '), isFalse, reason: '$raw -> $clean');
        final stem = clean.split('.').first.toUpperCase();
        expect(
          {'CON', 'PRN', 'AUX', 'NUL', 'COM1', 'LPT9'}.contains(stem),
          isFalse,
          reason: '$raw -> $clean',
        );
      }

      expect(sanitizeLocalFilename('CON'), '_CON');
      expect(sanitizeLocalFilename('nama.'), 'nama');
      expect(sanitizeLocalFilename('a/b'), 'a_b');
      expect(sanitizeLocalFilename('.hidden'), '.hidden');
      expect(displayRemoteName('a\x00b\nc'), 'a\uFFFDb\uFFFDc');
    });

    test('jalur remote, breadcrumb, dan format ukuran', () {
      expect(joinRemotePath('/', 'etc'), '/etc');
      expect(joinRemotePath('/home/u', 'docs'), '/home/u/docs');
      expect(parentRemotePath('/home/u/docs'), '/home/u');
      expect(parentRemotePath('/home'), '/');
      expect(parentRemotePath('/'), '/');
      expect(
        remoteBreadcrumbs('/home/u/docs').map((b) => '${b.label}:${b.path}'),
        ['/:/', 'home:/home', 'u:/home/u', 'docs:/home/u/docs'],
      );
      expect(formatBytes(0), '0 B');
      expect(formatBytes(1536), '1.5 KB');
      expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
      expect(isValidRemoteName('file.txt'), isTrue);
      expect(isValidRemoteName('a/b'), isFalse);
      expect(isValidRemoteName('..'), isFalse);
      expect(isValidRemoteName('.'), isFalse);
      expect(isValidRemoteName(''), isFalse);
    });

    test('antrean: tiga transfer, dua berjalan bersamaan', () async {
      final queue = TransferQueue(maxConcurrent: 2);
      final gates = [Completer<void>(), Completer<void>(), Completer<void>()];
      var peakRunning = 0;

      for (var i = 0; i < 3; i++) {
        queue.enqueue(
          name: 'file-$i.bin',
          direction: TransferDirection.upload,
          remotePath: '/tmp/file-$i.bin',
          localPath: '/tmp/local-$i.bin',
          totalBytes: 100,
          runner: (onProgress, cancel) async {
            peakRunning = max(peakRunning, queue.runningCount);
            onProgress(50, 100);
            await gates[i].future;
            onProgress(100, 100);
          },
        );
      }

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(queue.runningCount, 2);
      expect(queue.items[0].state, TransferState.running);
      expect(queue.items[1].state, TransferState.running);
      expect(queue.items[2].state, TransferState.queued);

      gates[0].complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(queue.items[0].state, TransferState.done);
      expect(queue.items[2].state, TransferState.running);
      expect(peakRunning, 2);

      gates[1].complete();
      gates[2].complete();
      await queue.waitForAll();
      expect(queue.runningCount, 0);
      expect(queue.items.every((t) => t.state == TransferState.done), isTrue);
      queue.dispose();
    });
  });

  group('SFTP dengan TestSshServer', () {
    test('daftar, urutan, tersembunyi, tautan ke folder, tautan rusak, nama khusus', () async {
      final (session, files) = await openSftp();
      try {
        final remote = Directory('${workDir.path}/remote')..createSync();
        final targetDir = Directory('${workDir.path}/target_dir')..createSync();
        File('${targetDir.path}/inside.txt').writeAsStringSync('isi');

        Directory('${remote.path}/BetaDir').createSync();
        Directory('${remote.path}/alphaDir').createSync();
        Directory('${remote.path}/.hiddenDir').createSync();
        File('${remote.path}/zebra.txt').writeAsStringSync('z');
        File('${remote.path}/Apple.txt').writeAsStringSync('a');
        File('${remote.path}/.secret').writeAsStringSync('s');
        File("${remote.path}/spasi 'kutip' café 日本語.txt")
            .writeAsStringSync('khusus');
        Link('${remote.path}/link_ke_folder').createSync(targetDir.path);
        Link('${remote.path}/tautan_rusak')
            .createSync('${workDir.path}/tidak_ada');

        final home = await files.home();
        expect(home.startsWith('/'), isTrue);

        final entries = await files.list(remote.path);
        final names = entries.map((e) => e.name).toList();
        expect(names.contains('.'), isFalse);
        expect(names.contains('..'), isFalse);

        // Folder (termasuk tautan ke folder) muncul dulu, lalu nama tanpa
        // membedakan huruf besar kecil.
        expect(names, [
          '.hiddenDir',
          'alphaDir',
          'BetaDir',
          'link_ke_folder',
          '.secret',
          'Apple.txt',
          "spasi 'kutip' café 日本語.txt",
          'tautan_rusak',
          'zebra.txt',
        ]);

        final hidden = entries.where((e) => e.isHidden).map((e) => e.name);
        expect(hidden, containsAll(['.hiddenDir', '.secret']));

        final dirLink = entries.firstWhere((e) => e.name == 'link_ke_folder');
        expect(dirLink.isLink, isTrue);
        expect(dirLink.brokenLink, isFalse);
        expect(dirLink.canOpen, isTrue);
        final inside = await files.list(dirLink.path);
        expect(inside.map((e) => e.name), ['inside.txt']);

        final broken = entries.firstWhere((e) => e.name == 'tautan_rusak');
        expect(broken.isLink, isTrue);
        expect(broken.brokenLink, isTrue);
        expect(broken.canOpen, isFalse);

        // Nama dengan spasi, kutip, dan non-ASCII dapat diunduh.
        final special = entries.firstWhere((e) => e.name.contains('café'));
        final dl = File('${workDir.path}/special_out.txt');
        await files.download(special.path, dl, onProgress: (_, _) {});
        expect(dl.readAsStringSync(), 'khusus');
      } finally {
        await files.close();
        session.release();
      }
    }, skip: skip);

    test(
      'unggah lalu unduh 5 MB acak: isi sama persis, kemajuan naik ke 100%',
      () async {
        final (session, files) = await openSftp();
        try {
          const size = 5 * 1024 * 1024;
          final src = File('${workDir.path}/src5m.bin');
          final expectedHash = await _writeRandomFile(src, size, seed: 101);
          final remoteDir = Directory('${workDir.path}/srv5m')..createSync();
          final remotePath = '${remoteDir.path}/uploaded.bin';

          final upProgress = <int>[];
          await files.upload(
            src,
            remotePath,
            onProgress: (sent, total) {
              expect(total, size);
              upProgress.add(sent);
            },
          );
          expect(upProgress, isNotEmpty);
          for (var i = 1; i < upProgress.length; i++) {
            expect(upProgress[i], greaterThanOrEqualTo(upProgress[i - 1]));
          }
          expect(upProgress.last, size);
          expect(await _hashFile(File(remotePath)), expectedHash);

          final dst = File('${workDir.path}/dst5m.bin');
          final downProgress = <int>[];
          await files.download(
            remotePath,
            dst,
            expectedSize: size,
            onProgress: (rec, total) {
              expect(total, size);
              downProgress.add(rec);
            },
          );
          expect(downProgress, isNotEmpty);
          for (var i = 1; i < downProgress.length; i++) {
            expect(downProgress[i], greaterThanOrEqualTo(downProgress[i - 1]));
          }
          expect(downProgress.last, size);
          expect(dst.lengthSync(), size);
          expect(await _hashFile(dst), expectedHash);
        } finally {
          await files.close();
          session.release();
        }
      },
      skip: skip,
    );

    test('file 0 byte dapat diunggah dan diunduh', () async {
      final (session, files) = await openSftp();
      try {
        final src = File('${workDir.path}/empty.bin')..createSync();
        final remoteDir = Directory('${workDir.path}/srv0')..createSync();
        final remotePath = '${remoteDir.path}/empty.bin';

        var upDone = false;
        await files.upload(
          src,
          remotePath,
          onProgress: (sent, total) {
            expect(sent, 0);
            expect(total, 0);
            upDone = true;
          },
        );
        expect(upDone, isTrue);
        expect(File(remotePath).existsSync(), isTrue);
        expect(File(remotePath).lengthSync(), 0);

        final dst = File('${workDir.path}/empty_dl.bin');
        var downDone = false;
        await files.download(
          remotePath,
          dst,
          expectedSize: 0,
          onProgress: (rec, total) {
            expect(rec, 0);
            downDone = true;
          },
        );
        expect(downDone, isTrue);
        expect(dst.existsSync(), isTrue);
        expect(dst.lengthSync(), 0);
      } finally {
        await files.close();
        session.release();
      }
    }, skip: skip);

    test(
      'batal unggah: berkas lama di server utuh dan tidak ada sisa .sambung-',
      () async {
        final (session, files) = await openSftp();
        try {
          final remoteDir = Directory('${workDir.path}/srv_cancel')
            ..createSync();
          final target = File('${remoteDir.path}/penting.bin')
            ..writeAsStringSync('DATA-LAMA-UTUH');
          final src = File('${workDir.path}/big_cancel.bin');
          await _writeRandomFile(src, 25 * 1024 * 1024, seed: 7);

          final cancel = CancelToken();
          await expectLater(
            files.upload(
              src,
              target.path,
              cancel: cancel,
              onProgress: (sent, _) {
                if (sent > 0) cancel.cancel();
              },
            ),
            throwsA(isA<TransferCancelled>()),
          );

          expect(target.readAsStringSync(), 'DATA-LAMA-UTUH');
          final leftovers = remoteDir
              .listSync()
              .where((e) => e.path.contains('.sambung-'))
              .toList();
          expect(leftovers, isEmpty);
        } finally {
          await files.close();
          session.release();
        }
      },
      skip: skip,
    );

    test(
      'dropConnections() di tengah unggah: berkas lama utuh dan tidak macet',
      () async {
        final (session, files) = await openSftp();
        try {
          final remoteDir = Directory('${workDir.path}/srv_drop')..createSync();
          final target = File('${remoteDir.path}/utuh.bin')
            ..writeAsStringSync('ISI-ASLI-TIDAK-RUSAK');
          final src = File('${workDir.path}/big_drop.bin');
          await _writeRandomFile(src, 40 * 1024 * 1024, seed: 9);

          var dropped = false;
          await expectLater(
            files
                .upload(
                  src,
                  target.path,
                  onProgress: (sent, _) {
                    if (!dropped && sent > 0) {
                      dropped = true;
                      unawaited(server.dropConnections());
                    }
                  },
                )
                .timeout(const Duration(seconds: 15)),
            throwsA(
              isA<AppException>().having(
                (e) => e.message(Language.en.strings),
                'pesan',
                contains('Connection lost'),
              ),
            ),
          );

          expect(target.readAsStringSync(), 'ISI-ASLI-TIDAK-RUSAK');
        } finally {
          await files.close();
          session.release();
        }
      },
      skip: skip,
    );

    test(
      'hapus folder berisi tautan ke folder lain: isi folder lain tetap ada',
      () async {
        final (session, files) = await openSftp();
        try {
          final externalDir = Directory('${workDir.path}/luar')..createSync();
          final externalFile = File('${externalDir.path}/berharga.txt')
            ..writeAsStringSync('jangan dihapus');

          final victim = Directory('${workDir.path}/hapus_ini')..createSync();
          File('${victim.path}/biasa.txt').writeAsStringSync('ok');
          Directory('${victim.path}/sub').createSync();
          File('${victim.path}/sub/dalam.txt').writeAsStringSync('ok2');
          Link('${victim.path}/tautan_luar').createSync(externalDir.path);

          // countContents menghitung biasa.txt, sub, dalam.txt, tautan_luar = 4
          // dan TIDAK menelusuri isi externalDir.
          final count = await files.countContents(victim.path);
          expect(count, 4);

          await files.delete(
            RemoteEntry(
              name: 'hapus_ini',
              path: victim.path,
              isDirectory: true,
            ),
          );

          expect(victim.existsSync(), isFalse);
          expect(externalDir.existsSync(), isTrue);
          expect(externalFile.existsSync(), isTrue);
          expect(externalFile.readAsStringSync(), 'jangan dihapus');
        } finally {
          await files.close();
          session.release();
        }
      },
      skip: skip,
    );

    test('nama bentrok untuk ketiga pilihan (unggah dan unduh)', () async {
      final (session, files) = await openSftp();
      try {
        final remoteDir = Directory('${workDir.path}/srv_conflict')
          ..createSync();
        final localDir = Directory('${workDir.path}/loc_conflict')
          ..createSync();

        final existingRemote = File('${remoteDir.path}/doc.txt')
          ..writeAsStringSync('lama');
        final newLocal = File('${localDir.path}/doc.txt')
          ..writeAsStringSync('baru');

        // 1. Unggah: Lewati
        final skipPath = await resolveUploadTarget(
          files,
          remoteDir.path,
          'doc.txt',
          (_) async => ConflictChoice.skip,
        );
        expect(skipPath, isNull);
        expect(existingRemote.readAsStringSync(), 'lama');

        // 2. Unggah: Simpan keduanya -> doc (2).txt
        final bothPath = await resolveUploadTarget(
          files,
          remoteDir.path,
          'doc.txt',
          (_) async => ConflictChoice.keepBoth,
        );
        expect(bothPath, '${remoteDir.path}/doc (2).txt');
        await files.upload(newLocal, bothPath!, onProgress: (_, _) {});
        expect(existingRemote.readAsStringSync(), 'lama');
        expect(File(bothPath).readAsStringSync(), 'baru');

        // 3. Unggah: Ganti
        final replacePath = await resolveUploadTarget(
          files,
          remoteDir.path,
          'doc.txt',
          (_) async => ConflictChoice.replace,
        );
        expect(replacePath, existingRemote.path);
        await files.upload(newLocal, replacePath!, onProgress: (_, _) {});
        expect(existingRemote.readAsStringSync(), 'baru');

        // Rename menolak menimpa berkas yang sudah ada.
        await expectLater(
          files.rename(bothPath, existingRemote.path),
          throwsA(
            isA<AppException>().having(
              (e) => e.message(Language.en.strings),
              'pesan',
              contains('already taken'),
            ),
          ),
        );

        // Unduh: Lewati, Simpan keduanya, Ganti
        final dlTarget = File('${localDir.path}/dl.txt')
          ..writeAsStringSync('lokal-lama');

        expect(
          await resolveDownloadTarget(
            dlTarget,
            (_) async => ConflictChoice.skip,
          ),
          isNull,
        );

        final dlBoth = await resolveDownloadTarget(
          dlTarget,
          (_) async => ConflictChoice.keepBoth,
        );
        expect(
          dlBoth!.path,
          '${localDir.path}${Platform.pathSeparator}dl (2).txt',
        );
        await files.download(
          existingRemote.path,
          dlBoth,
          onProgress: (_, _) {},
        );
        expect(dlTarget.readAsStringSync(), 'lokal-lama');
        expect(dlBoth.readAsStringSync(), 'baru');

        final dlReplace = await resolveDownloadTarget(
          dlTarget,
          (_) async => ConflictChoice.replace,
        );
        expect(dlReplace!.path, dlTarget.path);
        await files.download(
          existingRemote.path,
          dlReplace,
          onProgress: (_, _) {},
        );
        expect(dlTarget.readAsStringSync(), 'baru');
      } finally {
        await files.close();
        session.release();
      }
    }, skip: skip);

    test(
      'izin ditolak menghasilkan pesan bahasa biasa',
      () async {
        final (session, files) = await openSftp();
        try {
          final locked = Directory('${workDir.path}/no_access')..createSync();
          File('${locked.path}/secret.txt').writeAsStringSync('x');
          Process.runSync('chmod', ['000', locked.path]);

          await expectLater(
            files.list(locked.path),
            throwsA(
              isA<AppException>().having(
                (e) => e.message(Language.id.strings),
                'pesan',
                'Tidak punya izin.',
              ),
            ),
          );
        } finally {
          await files.close();
          session.release();
        }
      },
      skip:
          skip ??
          (_isRoot() ? 'tidak berlaku saat berjalan sebagai root' : null),
    );

    test(
      '200 MB naik dan turun secara streaming tanpa memori ikut naik sebesar itu',
      () async {
        final (session, files) = await openSftp();
        try {
          const size = 200 * 1024 * 1024;
          final src = File('${workDir.path}/big200m.bin');
          final expectedHash = await _writeRandomFile(src, size, seed: 2026);
          final remoteDir = Directory('${workDir.path}/srv200m')..createSync();
          final remotePath = '${remoteDir.path}/big200m.bin';
          final dst = File('${workDir.path}/dst200m.bin');

          final rssBefore = ProcessInfo.currentRss;
          var peakRss = rssBefore;

          await files.upload(
            src,
            remotePath,
            onProgress: (sent, _) {
              if (sent % (16 * 1024 * 1024) < 64 * 1024) {
                peakRss = max(peakRss, ProcessInfo.currentRss);
              }
            },
          );
          peakRss = max(peakRss, ProcessInfo.currentRss);

          await files.download(
            remotePath,
            dst,
            expectedSize: size,
            onProgress: (rec, _) {
              if (rec % (16 * 1024 * 1024) < 64 * 1024) {
                peakRss = max(peakRss, ProcessInfo.currentRss);
              }
            },
          );
          peakRss = max(peakRss, ProcessInfo.currentRss);

          expect(dst.lengthSync(), size);
          expect(await _hashFile(dst), expectedHash);
          // Kenaikan memori harus jauh di bawah 200 MB (aliran chunk kecil).
          final deltaMb = (peakRss - rssBefore) / (1024 * 1024);
          expect(
            deltaMb,
            lessThan(120),
            reason:
                'Kenaikan RSS ${deltaMb.toStringAsFixed(1)} MB terlalu besar',
          );
        } finally {
          await files.close();
          session.release();
        }
      },
      skip: skip,
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });
}
