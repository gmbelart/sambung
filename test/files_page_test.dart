import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sambung/context_menu.dart';
import 'package:sambung/files_page.dart';
import 'package:sambung/hosts_page.dart';
import 'package:sambung/main.dart';
import 'package:sambung/prefs.dart';
import 'package:sambung/remote_files.dart';
import 'package:sambung/strings.dart';
import 'package:sambung/vault.dart';

import 'ssh_server.dart';

const _fast = KdfParams(memory: 64, iterations: 1);

class _FakeRemoteFiles implements RemoteFiles {
  _FakeRemoteFiles({
    this.homePath = '/home/user',
    Map<String, List<RemoteEntry>>? dirs,
    Map<String, int>? counts,
    this.listDelay,
    this.listError,
    this.onUpload,
    this.onDownload,
  }) : dirs = dirs ?? {},
       counts = counts ?? {};

  final String homePath;
  final Map<String, List<RemoteEntry>> dirs;
  final Map<String, int> counts;
  final Future<void> Function(String path)? listDelay;
  Object? listError;
  final Future<void> Function(
    File localFile,
    String remotePath,
    void Function(int sent, int total) onProgress,
    CancelToken? cancel,
  )?
  onUpload;
  final Future<void> Function(
    String remotePath,
    File localFile,
    void Function(int received, int total) onProgress,
    CancelToken? cancel,
  )?
  onDownload;

  bool closed = false;
  final createdDirs = <String>[];
  final renamed = <(String, String)>[];
  final deleted = <RemoteEntry>[];
  final counted = <String>[];
  final existingPaths = <String>{};

  @override
  bool get isClosed => closed;

  @override
  Future<String> home() async => homePath;

  @override
  Future<String> resolve(String path) async => path == '.' ? homePath : path;

  @override
  Future<List<RemoteEntry>> list(String path) async {
    if (listDelay != null) await listDelay!(path);
    if (listError != null) throw listError!;
    return sortRemoteEntries(dirs[path] ?? const []);
  }

  @override
  Future<bool> exists(String path) async {
    if (existingPaths.contains(path)) return true;
    final dir = parentRemotePath(path);
    final name = remoteBaseName(path);
    return (dirs[dir] ?? const []).any((e) => e.name == name);
  }

  @override
  Future<void> createDirectory(String path) async {
    createdDirs.add(path);
    final parent = parentRemotePath(path);
    final name = remoteBaseName(path);
    dirs.putIfAbsent(parent, () => []);
    dirs[parent]!.add(RemoteEntry(name: name, path: path, isDirectory: true));
    dirs.putIfAbsent(path, () => []);
  }

  @override
  Future<void> rename(String from, String to) async {
    renamed.add((from, to));
    final parent = parentRemotePath(from);
    final list = dirs[parent];
    if (list != null) {
      final idx = list.indexWhere((e) => e.path == from);
      if (idx >= 0) {
        final old = list[idx];
        list[idx] = RemoteEntry(
          name: remoteBaseName(to),
          path: to,
          isDirectory: old.isDirectory,
          size: old.size,
          modified: old.modified,
          isLink: old.isLink,
          brokenLink: old.brokenLink,
          linkTargetIsDir: old.linkTargetIsDir,
        );
      }
    }
  }

  @override
  Future<int> countContents(String path) async {
    counted.add(path);
    return counts[path] ?? 0;
  }

  @override
  Future<void> delete(RemoteEntry entry) async {
    deleted.add(entry);
    final parent = parentRemotePath(entry.path);
    dirs[parent]?.removeWhere((e) => e.path == entry.path);
  }

  @override
  Future<void> upload(
    File localFile,
    String remotePath, {
    required void Function(int sent, int total) onProgress,
    CancelToken? cancel,
  }) async {
    if (onUpload != null) {
      await onUpload!(localFile, remotePath, onProgress, cancel);
      return;
    }
    final len = await localFile.length();
    onProgress(len, len);
    final parent = parentRemotePath(remotePath);
    dirs.putIfAbsent(parent, () => []);
    dirs[parent]!.removeWhere((e) => e.path == remotePath);
    dirs[parent]!.add(
      RemoteEntry(
        name: remoteBaseName(remotePath),
        path: remotePath,
        isDirectory: false,
        size: len,
      ),
    );
  }

  @override
  Future<void> download(
    String remotePath,
    File localFile, {
    int? expectedSize,
    required void Function(int received, int total) onProgress,
    CancelToken? cancel,
  }) async {
    if (onDownload != null) {
      await onDownload!(remotePath, localFile, onProgress, cancel);
      return;
    }
    localFile.writeAsStringSync('unduhan:$remotePath');
    final len = localFile.lengthSync();
    onProgress(len, len);
  }

  @override
  Future<void> close() async {
    closed = true;
  }
}

class _FakePicker implements FilePickerBridge {
  _FakePicker({
    this.uploadFiles = const [],
    this.saveFile,
    this.usesAndroidSaver = false,
    this.tempDir,
    this.androidSaveResult = true,
  });

  List<PickedUploadFile> uploadFiles;
  File? saveFile;
  @override
  final bool usesAndroidSaver;
  final Directory? tempDir;
  bool androidSaveResult;
  final savedAndroidCalls = <(String, String)>[];

  @override
  Future<List<PickedUploadFile>> pickUploadFiles() async => uploadFiles;

  @override
  Future<File?> pickSaveFile(String suggestedName) async => saveFile;

  @override
  Future<Directory> tempDirectory() async => tempDir!;

  @override
  Future<bool> saveOnAndroid(File cachedFile, String suggestedName) async {
    savedAndroidCalls.add((cachedFile.path, suggestedName));
    expect(cachedFile.existsSync(), isTrue);
    return androidSaveResult;
  }
}

Widget _app({
  required Widget child,
  Language language = Language.en,
  Brightness brightness = Brightness.dark,
  double textScale = 1.0,
}) {
  return MaterialApp(
    locale: language.locale,
    supportedLocales: [for (final l in Language.values) l.locale],
    localizationsDelegates: const [
      Strings.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    theme: ThemeData(
      colorScheme: brightness == Brightness.dark
          ? const ColorScheme.dark()
          : const ColorScheme.light(),
    ),
    builder: (context, w) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: w!,
    ),
    home: child,
  );
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('sambung_files_ui_');
  });

  tearDown(() {
    for (var i = 0; i < 5; i++) {
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        return;
      } on FileSystemException {
        if (!Platform.isWindows) rethrow;
        sleep(const Duration(milliseconds: 50));
      }
    }
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      if (!Platform.isWindows) rethrow;
    }
  });

  _FakeRemoteFiles sampleFiles() => _FakeRemoteFiles(
    homePath: '/home/user',
    dirs: {
      '/': [
        const RemoteEntry(name: 'home', path: '/home', isDirectory: true),
        const RemoteEntry(name: 'etc', path: '/etc', isDirectory: true),
      ],
      '/home': [
        const RemoteEntry(name: 'user', path: '/home/user', isDirectory: true),
      ],
      '/home/user': [
        const RemoteEntry(
          name: 'docs',
          path: '/home/user/docs',
          isDirectory: true,
        ),
        const RemoteEntry(
          name: 'link_docs',
          path: '/home/user/link_docs',
          isDirectory: true,
          isLink: true,
          linkTargetIsDir: true,
        ),
        const RemoteEntry(
          name: 'broken_link',
          path: '/home/user/broken_link',
          isDirectory: false,
          isLink: true,
          brokenLink: true,
        ),
        RemoteEntry(
          name: 'notes.txt',
          path: '/home/user/notes.txt',
          isDirectory: false,
          size: 2048,
          modified: DateTime(2026, 12, 31, 10, 30),
        ),
        const RemoteEntry(
          name: '.env',
          path: '/home/user/.env',
          isDirectory: false,
          size: 64,
        ),
      ],
      '/home/user/docs': [
        const RemoteEntry(
          name: 'report.pdf',
          path: '/home/user/docs/report.pdf',
          isDirectory: false,
          size: 5120,
        ),
      ],
      '/home/user/link_docs': [
        const RemoteEntry(
          name: 'linked.txt',
          path: '/home/user/link_docs/linked.txt',
          isDirectory: false,
          size: 100,
        ),
      ],
      '/etc': [],
    },
    counts: {'/home/user/docs': 7},
  );

  testWidgets('menjelajah folder, breadcrumb, naik, ketik lokasi, dan hidden', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final fake = sampleFiles();
    final tr = Language.en.strings;

    await tester.pumpWidget(
      _app(
        child: FilesPage(
          title: 'prod-1',
          openRemote: () async => fake,
          isDialog: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('docs'), findsOneWidget);
    expect(find.text('notes.txt'), findsOneWidget);
    expect(find.text('broken_link'), findsOneWidget);
    expect(find.text(tr.filesBrokenLink), findsOneWidget);
    expect(find.text('.env'), findsNothing);

    // Nyalakan file tersembunyi.
    await tester.tap(find.byTooltip(tr.filesShowHidden));
    await tester.pumpAndSettle();
    expect(find.text('.env'), findsOneWidget);

    // Buka folder docs.
    await tester.tap(find.text('docs'));
    await tester.pumpAndSettle();
    expect(find.text('report.pdf'), findsOneWidget);

    // Naik satu folder.
    await tester.tap(find.byTooltip(tr.filesUp));
    await tester.pumpAndSettle();
    expect(find.text('notes.txt'), findsOneWidget);

    // Buka tautan simbolis ke folder.
    await tester.tap(find.text('link_docs'));
    await tester.pumpAndSettle();
    expect(find.text('linked.txt'), findsOneWidget);

    // Ketuk breadcrumb 'user' untuk kembali.
    await tester.tap(find.text('user'));
    await tester.pumpAndSettle();
    expect(find.text('notes.txt'), findsOneWidget);

    // Ketik lokasi '/etc' dan buka (folder kosong).
    await tester.enterText(find.byType(TextField), '/etc');
    await tester.tap(find.byTooltip(tr.filesGo));
    await tester.pumpAndSettle();
    expect(find.text(tr.filesEmptyFolder), findsOneWidget);
  });

  testWidgets('pindah folder cepat mengabaikan hasil folder lama', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final slowDocs = Completer<void>();
    final fake = _FakeRemoteFiles(
      homePath: '/home/user',
      dirs: {
        '/home/user': [
          const RemoteEntry(
            name: 'docs',
            path: '/home/user/docs',
            isDirectory: true,
          ),
        ],
        '/home/user/docs': [
          const RemoteEntry(
            name: 'lama.txt',
            path: '/home/user/docs/lama.txt',
            isDirectory: false,
          ),
        ],
        '/fast': [
          const RemoteEntry(
            name: 'baru.txt',
            path: '/fast/baru.txt',
            isDirectory: false,
          ),
        ],
      },
      listDelay: (path) async {
        if (path == '/home/user/docs') await slowDocs.future;
      },
    );

    await tester.pumpWidget(
      _app(
        child: FilesPage(
          title: 'srv',
          openRemote: () async => fake,
          isDialog: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Mulai buka /home/user/docs (lambat).
    await tester.tap(find.text('docs'));
    await tester.pump();

    // Sebelum selesai, langsung pindah ke /fast.
    await tester.enterText(find.byType(TextField), '/fast');
    await tester.tap(find.byTooltip(Language.en.strings.filesGo));
    await tester.pumpAndSettle();
    expect(find.text('baru.txt'), findsOneWidget);

    // Hasil folder lama datang belakangan -> harus diabaikan.
    slowDocs.complete();
    await tester.pumpAndSettle();
    expect(find.text('baru.txt'), findsOneWidget);
    expect(find.text('lama.txt'), findsNothing);
  });

  testWidgets(
    'konfirmasi hapus folder menghitung isi, tautan tidak ditelusuri',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final fake = sampleFiles();
      final tr = Language.id.strings;

      await tester.pumpWidget(
        _app(
          language: Language.id,
          child: FilesPage(
            title: 'srv',
            openRemote: () async => fake,
            isDialog: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Hapus folder 'docs' (berisi 7 item).
      await tester.tap(find.byTooltip(tr.filesMoreActions('docs')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.delete));
      await tester.pumpAndSettle();

      expect(fake.counted, ['/home/user/docs']);
      expect(find.text(tr.filesDeleteTitle('docs')), findsOneWidget);
      expect(find.text(tr.filesDeleteFolderBody(7)), findsOneWidget);
      await tester.tap(find.text(tr.delete));
      await tester.pumpAndSettle();
      expect(fake.deleted.map((e) => e.name), ['docs']);

      // Hapus tautan ke folder 'link_docs' -> TIDAK memanggil countContents.
      await tester.tap(find.byTooltip(tr.filesMoreActions('link_docs')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.delete));
      await tester.pumpAndSettle();

      expect(fake.counted, ['/home/user/docs']);
      expect(find.text(tr.filesDeleteLinkBody), findsOneWidget);
      await tester.tap(find.text(tr.delete));
      await tester.pumpAndSettle();
      expect(fake.deleted.map((e) => e.name), ['docs', 'link_docs']);
    },
  );

  testWidgets('folder baru, ganti nama, dan salin lokasi', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final fake = sampleFiles();
    final tr = Language.en.strings;

    await tester.pumpWidget(
      _app(
        child: FilesPage(
          title: 'srv',
          openRemote: () async => fake,
          isDialog: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Folder baru.
    await tester.tap(find.byTooltip(tr.filesNewFolder));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'backup');
    await tester.tap(find.text(tr.create));
    await tester.pumpAndSettle();
    expect(fake.createdDirs, ['/home/user/backup']);
    expect(find.text('backup'), findsOneWidget);

    // Salin lokasi.
    await tester.tap(find.byTooltip(tr.filesMoreActions('notes.txt')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.filesCopyPath));
    await tester.pumpAndSettle();
    expect(copied, '/home/user/notes.txt');

    // Ganti nama.
    await tester.tap(find.byTooltip(tr.filesMoreActions('notes.txt')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.filesRename));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'catatan.txt');
    await tester.tap(find.text(tr.save));
    await tester.pumpAndSettle();
    expect(fake.renamed, [('/home/user/notes.txt', '/home/user/catatan.txt')]);
    expect(find.text('catatan.txt'), findsOneWidget);
  });

  testWidgets('keadaan memuat dan galat ditampilkan dalam bahasa biasa', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final gate = Completer<void>();
    final fake = _FakeRemoteFiles(
      listDelay: (_) => gate.future,
      listError: AppException((tr) => tr.filesPermissionDenied),
    );
    final tr = Language.id.strings;

    await tester.pumpWidget(
      _app(
        language: Language.id,
        child: FilesPage(
          title: 'srv',
          openRemote: () async => fake,
          isDialog: true,
        ),
      ),
    );
    await tester.pump();
    expect(find.text(tr.filesLoading), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text(tr.filesPermissionDenied), findsOneWidget);
  });

  testWidgets(
    'unggah bentrok, batal saat menutup, dan tutup otomatis saat sesi tutup',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final localFile = File('${tempDir.path}/notes.txt')
        ..writeAsStringSync('isi baru');
      final uploadGate = Completer<void>();
      var uploadCancelled = false;
      String? uploadedPath;

      final fake = sampleFiles();
      final controlled = _FakeRemoteFiles(
        homePath: fake.homePath,
        dirs: fake.dirs,
        onUpload: (file, remotePath, onProgress, cancel) async {
          uploadedPath = remotePath;
          onProgress(4, 8);
          cancel?.onCancel(() {
            uploadCancelled = true;
            if (!uploadGate.isCompleted) uploadGate.complete();
          });
          await uploadGate.future;
          if (cancel?.isCancelled == true) throw const TransferCancelled();
        },
      );
      final picker = _FakePicker(
        uploadFiles: [PickedUploadFile(name: 'notes.txt', file: localFile)],
      );

      VoidCallback? closeSession;
      final tr = Language.en.strings;

      await tester.pumpWidget(
        _app(
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () {
                Navigator.of(ctx).push(
                  MaterialPageRoute<void>(
                    builder: (_) => FilesPage(
                      title: 'srv',
                      openRemote: () async => controlled,
                      picker: picker,
                      registerClose: (cb) {
                        closeSession = cb;
                        return () => closeSession = null;
                      },
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Mulai unggah file yang sudah ada -> dialog bentrok -> Simpan keduanya.
      await tester.tap(find.text(tr.filesUpload));
      await tester.pumpAndSettle();
      expect(find.text(tr.filesConflictTitle), findsOneWidget);
      await tester.tap(find.text(tr.filesKeepBoth));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(uploadedPath, '/home/user/notes (2).txt');
      expect(find.text(tr.filesTransfers), findsOneWidget);

      // Coba tutup saat transfer berjalan -> tanyakan konfirmasi.
      await tester.tap(find.byTooltip(tr.close));
      await tester.pumpAndSettle();
      expect(find.text(tr.filesCloseBusyTitle), findsOneWidget);
      // Pilih batal -> panel tetap terbuka.
      await tester.tap(find.text(tr.cancel));
      await tester.pumpAndSettle();
      expect(find.byType(FilesPage), findsOneWidget);

      // Brankas dikunci / tab ditutup -> transfer batal dan panel tertutup.
      closeSession!.call();
      await tester.pumpAndSettle();
      expect(uploadCancelled, isTrue);
      expect(find.byType(FilesPage), findsNothing);
    },
  );

  testWidgets('salinan pemilih berkas Android selalu dibersihkan', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    PickedUploadFile pick(String name, {bool isCopy = true}) {
      final dir = Directory('${tempDir.path}/salinan-$name')..createSync();
      final file = File('${dir.path}/$name')..writeAsStringSync('rahasia');
      return PickedUploadFile(name: name, file: file, isCopy: isCopy);
    }

    final original = pick('asli.txt', isCopy: false);
    final finished = [pick('selesai.txt'), pick('gagal.txt')];
    final skipped = pick('notes.txt');
    final held = [pick('jalan1.txt'), pick('jalan2.txt')];
    final queued = pick('antre.txt');

    final sample = sampleFiles();
    final fake = _FakeRemoteFiles(
      homePath: sample.homePath,
      dirs: sample.dirs,
      onUpload: (file, remotePath, onProgress, cancel) async {
        if (remotePath.contains('gagal')) {
          throw AppException((tr) => tr.filesDiskFull);
        }
        if (!remotePath.contains('jalan')) return;
        final stop = Completer<void>();
        cancel?.onCancel(stop.complete);
        await stop.future;
        throw const TransferCancelled();
      },
    );
    final tr = Language.en.strings;
    VoidCallback? closeSession;
    await tester.pumpWidget(
      _app(
        child: FilesPage(
          title: 'srv',
          openRemote: () async => fake,
          picker: _FakePicker(
            uploadFiles: [original, ...finished, skipped, ...held, queued],
          ),
          registerClose: (cb) {
            closeSession = cb;
            return () => closeSession = null;
          },
          onDismiss: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.filesUpload));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.filesSkip));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    for (final item in [...finished, skipped]) {
      expect(item.file.parent.existsSync(), isFalse, reason: item.name);
    }
    for (final item in [...held, queued]) {
      expect(item.file.existsSync(), isTrue, reason: item.name);
    }

    closeSession!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    for (final item in [...held, queued]) {
      expect(item.file.parent.existsSync(), isFalse, reason: item.name);
    }
    expect(original.file.existsSync(), isTrue);
  });

  testWidgets('unduh di desktop menangani bentrok dan menyimpan file', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final existing = File('${tempDir.path}/notes.txt')
      ..writeAsStringSync('lokal-lama');
    File? downloadedTo;
    final sample = sampleFiles();
    final fake = _FakeRemoteFiles(
      homePath: sample.homePath,
      dirs: sample.dirs,
      onDownload: (remotePath, localFile, onProgress, cancel) async {
        downloadedTo = localFile;
        localFile.writeAsStringSync('dari-server');
        onProgress(11, 11);
      },
    );
    final picker = _FakePicker(saveFile: existing);
    final tr = Language.en.strings;

    await tester.pumpWidget(
      _app(
        child: FilesPage(
          title: 'srv',
          openRemote: () async => fake,
          picker: picker,
          isDialog: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip(tr.filesMoreActions('notes.txt')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.filesDownload));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    // Bentrok -> pilih Simpan keduanya.
    expect(find.text(tr.filesConflictTitle), findsOneWidget);
    await tester.tap(find.text(tr.filesKeepBoth));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(downloadedTo, isNotNull);
    expect(
      downloadedTo!.path,
      '${tempDir.path}${Platform.pathSeparator}notes (2).txt',
    );
    expect(existing.readAsStringSync(), 'lokal-lama');
    expect(downloadedTo!.readAsStringSync(), 'dari-server');
    expect(find.text(tr.filesTransferDone), findsOneWidget);
  });

  testWidgets('unduh di Android lewat cache dan dibersihkan saat batal', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final fake = sampleFiles();
    final picker = _FakePicker(
      usesAndroidSaver: true,
      tempDir: tempDir,
      androidSaveResult: false,
    );
    final tr = Language.en.strings;

    await tester.pumpWidget(
      _app(
        child: FilesPage(
          title: 'srv',
          openRemote: () async => fake,
          picker: picker,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip(tr.filesMoreActions('notes.txt')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.filesDownload));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(picker.savedAndroidCalls, hasLength(1));
    expect(picker.savedAndroidCalls.first.$2, 'notes.txt');
    // File cache harus sudah terhapus meski pengguna membatalkan simpan.
    expect(File(picker.savedAndroidCalls.first.$1).existsSync(), isFalse);
    expect(find.text(tr.filesTransferCancelled), findsOneWidget);
  });

  testWidgets('pemilih berkas Android memakai saluran sendiri', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const channel = MethodChannel('sambung/berkas');
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const bridge = SystemFilePickerBridge();

    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pickFiles');
      return [
        {'path': '/cache/unggahan/x/isi', 'name': 'besar.iso'},
      ];
    });
    final picked = await bridge.pickUploadFiles();
    expect(picked.single.name, 'besar.iso');
    expect(picked.single.file.path, '/cache/unggahan/x/isi');
    expect(picked.single.isCopy, isTrue);

    final tr = Language.en.strings;
    for (final (code, text) in [
      ('penuh', tr.filesDiskFull),
      ('gagal', tr.filesPickFailed),
    ]) {
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: code),
      );
      await expectLater(
        bridge.pickUploadFiles(),
        throwsA(
          isA<AppException>().having((e) => e.message(tr), 'pesan', text),
        ),
      );
    }
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('saluran Android sambung/berkas mengirim sourcePath & fileName', (
    tester,
  ) async {
    const channel = MethodChannel('sambung/berkas');
    final calls = <Map<Object?, Object?>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      expect(call.method, 'saveFile');
      calls.add(call.arguments as Map<Object?, Object?>);
      return calls.length == 1;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );

    const bridge = SystemFilePickerBridge();
    final f = File('${tempDir.path}/x.txt');
    expect(await bridge.saveOnAndroid(f, 'contoh.txt'), isTrue);
    expect(await bridge.saveOnAndroid(f, 'batal.txt'), isFalse);
    expect(calls, [
      {'sourcePath': f.path, 'fileName': 'contoh.txt'},
      {'sourcePath': f.path, 'fileName': 'batal.txt'},
    ]);
  });

  testWidgets(
    'koneksi putus tetap menampilkan daftar dan pulih saat muat ulang',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var connected = true;
      final notifier = ValueNotifier<int>(0);
      var opens = 0;

      await tester.pumpWidget(
        _app(
          child: FilesPage(
            title: 'srv',
            isSessionConnected: () => connected,
            sessionListenable: notifier,
            openRemote: () async {
              opens++;
              return sampleFiles();
            },
            isDialog: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(opens, 1);
      expect(find.text('notes.txt'), findsOneWidget);

      // Koneksi putus -> daftar tetap tampil, spanduk putus tampil.
      connected = false;
      notifier.value++;
      await tester.pumpAndSettle();
      expect(find.text('notes.txt'), findsOneWidget);
      expect(find.text(Language.en.strings.filesDisconnected), findsOneWidget);

      // Sesi tersambung lagi -> tekan Muat ulang membuka SFTP baru.
      connected = true;
      notifier.value++;
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(Language.en.strings.filesRefresh));
      await tester.pumpAndSettle();
      expect(opens, 2);
      expect(find.text(Language.en.strings.filesDisconnected), findsNothing);
      expect(find.text('notes.txt'), findsOneWidget);
    },
  );

  testWidgets(
    'tampilan rapi di lebar 390 & 1280, terang & gelap, EN & ID, teks 1.5x',
    (tester) async {
      for (final size in [const Size(1280, 800), const Size(390, 844)]) {
        for (final brightness in [Brightness.dark, Brightness.light]) {
          for (final lang in [Language.en, Language.id]) {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1;

            final fake = sampleFiles();
            await tester.pumpWidget(
              _app(
                language: lang,
                brightness: brightness,
                textScale: 1.5,
                child: FilesPage(
                  title: 'server-contoh',
                  openRemote: () async => fake,
                  isDialog: size.width >= 720,
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(find.text(lang.strings.filesTitle), findsOneWidget);
            expect(find.text('notes.txt'), findsOneWidget);
          }
        }
      }
      tester.view.reset();
    },
  );

  group('integrasi pintu masuk di HomePage', () {
    final skip = TestSshServer.missing;
    late TestSshServer server;
    if (skip == null) {
      setUpAll(() async => server = await TestSshServer.start());
      tearDownAll(() => server.dispose());
    }

    testWidgets(
      'pintu masuk hanya muncul untuk sesi SSH tersambung, bukan terminal lokal',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.reset();
          debugDefaultTargetPlatformOverride = null;
        });

        final vFile = File('${tempDir.path}/v.json');
        await tester.runAsync(() async {
          final v = await Vault.create(vFile, 'p', kdf: _fast);
          await v.put(server.host('srv1'));
        });
        final prefs = Prefs(File('${tempDir.path}/tampilan.json'))
          ..quickUnlock = false
          ..language = Language.en;
        final tr = Language.en.strings;

        await tester.pumpWidget(SambungApp(vFile, prefs));
        await tester.pump();

        Future<void> settle() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
        }

        // Di terminal lokal, File server tidak muncul di palet maupun menu tab.
        await tester.tap(find.byTooltip('${tr.searchAnything} (Ctrl+Shift+K)'));
        await settle();
        expect(find.text(tr.filesTitle), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();

        // Buka brankas lalu sambungkan ke host SSH.
        await tester.tap(find.text(tr.hosts));
        await tester.pump();
        await tester.enterText(find.byType(EditableText).first, 'p');
        await tester.tap(find.text(tr.unlock));
        await tester.pump();
        await tester.runAsync(() async {
          for (
            var i = 0;
            i < 100 && find.byType(HostsPage).evaluate().isEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            await tester.pump();
          }
        });
        expect(find.byType(HostsPage), findsOneWidget);

        await tester.tap(find.text('srv1').hitTestable().last);
        await tester.pump();

        // Tunggu sesi SSH tersambung.
        await tester.runAsync(() async {
          for (var i = 0; i < 120; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
            if (find
                .byTooltip(
                  '${server.host('srv1').username}@127.0.0.1:${server.port}, connected',
                )
                .evaluate()
                .isNotEmpty) {
              break;
            }
          }
        });

        // Klik kanan tab SSH -> ada 'Server files'.
        final tabFinder = find.text('srv1').first;
        final gesture = await tester.startGesture(
          tester.getCenter(tabFinder),
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryButton,
        );
        await tester.pump();
        await gesture.up();
        await settle();
        expect(find.text(tr.filesTitle), findsOneWidget);

        // Klik 'Server files' -> membuka dialog FilesPage lewat SFTP asli.
        await tester.tap(find.text(tr.filesTitle));
        await tester.pump();
        await tester.runAsync(() async {
          for (
            var i = 0;
            i < 60 && find.text(tr.filesLoading).evaluate().isNotEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
        });
        await settle();
        expect(find.byType(FilesPage), findsOneWidget);

        // Dialog di dalam FilesPage (mis. Folder baru) harus terbuka rapi
        // meski SambungApp memakai flutter/material.dart.
        await tester.tap(find.byTooltip(tr.filesNewFolder));
        await settle();
        expect(find.text(tr.filesFolderName), findsOneWidget);
        await tester.tap(find.text(tr.cancel));
        await settle();

        // Tutup dialog FilesPage.
        await tester.tap(find.byTooltip(tr.close).last);
        await settle();
        expect(find.byType(FilesPage), findsNothing);

        // Buka lewat palet perintah -> ada 'Server files'.
        await tester.tap(find.byTooltip('${tr.searchAnything} (Ctrl+Shift+K)'));
        await settle();
        await tester.enterText(find.byType(EditableText).last, 'server f');
        await settle();
        expect(find.text(tr.filesTitle), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();

        // Pengaturan menampilkan pintasan 'Server files' (Ctrl+Shift+O).
        await tester.tap(find.byTooltip(tr.settings));
        await settle();
        expect(find.text(tr.filesTitle), findsOneWidget);
        expect(find.text('Ctrl+Shift+O'), findsOneWidget);
        await tester.tap(find.text(tr.done));
        await settle();

        // Kunci brankas agar sesi SSH dan timer SyncService bersih sebelum selesai.
        await tester.tap(find.byTooltip(tr.lockVaultHint));
        await settle();
        if (find.text(tr.lock).evaluate().isNotEmpty) {
          await tester.tap(find.text(tr.lock));
          await settle();
        }

        // Bersihkan sesi sebelum teardown.
        dismissFastContextMenu();
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
      },
      skip: skip != null,
    );
  });
}
