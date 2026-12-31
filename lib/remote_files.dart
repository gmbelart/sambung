import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';

import 'strings.dart';

/// Pilihan pengguna saat nama berkas tujuan sudah ada.
enum ConflictChoice { replace, keepBoth, skip }

/// Arah perpindahan berkas.
enum TransferDirection { upload, download }

/// Keadaan satu transfer di antrean.
enum TransferState { queued, running, done, failed, cancelled }

/// Satu entri di dalam folder server.
class RemoteEntry {
  const RemoteEntry({
    required this.name,
    required this.path,
    required this.isDirectory,
    this.size,
    this.modified,
    this.isLink = false,
    this.brokenLink = false,
    this.linkTargetIsDir = false,
  });

  final String name;
  final String path;

  /// True untuk folder langsung maupun tautan simbolis yang mengarah ke folder.
  final bool isDirectory;
  final int? size;
  final DateTime? modified;
  final bool isLink;
  final bool brokenLink;
  final bool linkTargetIsDir;

  bool get isHidden => name.startsWith('.');

  /// Folder biasa atau tautan valid ke folder yang bisa dibuka.
  bool get canOpen => (isDirectory || linkTargetIsDir) && !brokenLink;
}

/// Penanda pembatalan untuk satu operasi unggah atau unduh.
class CancelToken {
  bool _cancelled = false;
  final _callbacks = <void Function()>[];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final list = List<void Function()>.of(_callbacks);
    _callbacks.clear();
    for (final cb in list) {
      cb();
    }
  }

  void onCancel(void Function() cb) {
    if (_cancelled) {
      cb();
    } else {
      _callbacks.add(cb);
    }
  }
}

/// Dilempar secara internal saat transfer dibatalkan pengguna.
class TransferCancelled implements Exception {
  const TransferCancelled();
}

/// Menggabungkan jalur folder POSIX di server dengan nama anaknya.
String joinRemotePath(String dir, String name) {
  if (dir.isEmpty || dir == '/') return '/$name';
  return dir.endsWith('/') ? '$dir$name' : '$dir/$name';
}

/// Folder induk dari jalur POSIX di server.
String parentRemotePath(String path) {
  var p = path.trim();
  while (p.length > 1 && p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  if (p.isEmpty || p == '/') return '/';
  final idx = p.lastIndexOf('/');
  if (idx <= 0) return '/';
  return p.substring(0, idx);
}

/// Bagian nama terakhir dari jalur POSIX di server.
String remoteBaseName(String path) {
  var p = path.trim();
  while (p.length > 1 && p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  if (p.isEmpty || p == '/') return '/';
  final idx = p.lastIndexOf('/');
  return idx < 0 ? p : p.substring(idx + 1);
}

/// Memecah jalur server menjadi bagian yang bisa diketuk satu per satu.
List<({String label, String path})> remoteBreadcrumbs(String path) {
  var p = path.trim();
  if (p.isEmpty || !p.startsWith('/')) p = '/$p';
  while (p.length > 1 && p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  final out = <({String label, String path})>[(label: '/', path: '/')];
  if (p == '/') return out;
  final parts = p.substring(1).split('/');
  var acc = '';
  for (final part in parts) {
    if (part.isEmpty) continue;
    acc = '$acc/$part';
    out.add((label: part, path: acc));
  }
  return out;
}

/// Memeriksa nama baru yang diketik pengguna untuk folder atau ganti nama.
bool isValidRemoteName(String name) {
  if (name.isEmpty || name == '.' || name == '..') return false;
  if (name.contains('/') || name.contains('\x00')) return false;
  return true;
}

final _controlChars = RegExp(r'[\x00-\x1F\x7F]');
final _forbiddenLocalChars = RegExp(r'[/\\:*?"<>|]');
final _trailingDotsSpaces = RegExp(r'[. ]+$');
const _windowsReserved = {
  'CON',
  'PRN',
  'AUX',
  'NUL',
  'COM1',
  'COM2',
  'COM3',
  'COM4',
  'COM5',
  'COM6',
  'COM7',
  'COM8',
  'COM9',
  'LPT1',
  'LPT2',
  'LPT3',
  'LPT4',
  'LPT5',
  'LPT6',
  'LPT7',
  'LPT8',
  'LPT9',
};

/// Membersihkan nama berkas dari server agar aman disimpan di perangkat lokal.
/// Menghilangkan `/`, `\`, `..`, karakter kendali, akhiran titik/spasi, dan
/// nama terlarang Windows supaya server jahat tidak bisa menulis keluar folder.
String sanitizeLocalFilename(String raw) {
  var name = raw
      .replaceAll(_controlChars, '_')
      .replaceAll(_forbiddenLocalChars, '_');
  while (name.contains('..')) {
    name = name.replaceAll('..', '_');
  }
  name = name.trimLeft().replaceAll(_trailingDotsSpaces, '');
  if (name.isEmpty || name == '.' || name == '..') {
    return 'file';
  }
  final dot = name.indexOf('.');
  final stem = (dot < 0 ? name : name.substring(0, dot)).toUpperCase();
  if (_windowsReserved.contains(stem)) {
    name = '_$name';
  }
  if (name.length > 200) {
    final extDot = name.lastIndexOf('.');
    if (extDot > 0 && name.length - extDot <= 20) {
      final ext = name.substring(extDot);
      name = '${name.substring(0, 200 - ext.length)}$ext';
    } else {
      name = name.substring(0, 200);
    }
    name = name.replaceAll(_trailingDotsSpaces, '');
    if (name.isEmpty) return 'file';
  }
  return name;
}

/// Mengganti karakter kendali pada nama berkas dari server dengan tanda
/// pengganti saat ditampilkan di antarmuka.
String displayRemoteName(String raw) => raw.replaceAll(_controlChars, '\uFFFD');

/// Membentuk nama bernomor seperti `nama (2).txt` hingga belum dipakai.
String numberedName(String name, bool Function(String candidate) exists) {
  if (!exists(name)) return name;
  final (base, ext) = _splitExtension(name);
  for (var i = 2; ; i++) {
    final candidate = '$base ($i)$ext';
    if (!exists(candidate)) return candidate;
  }
}

/// Mencari nama tujuan di server yang belum ada (`nama (2).txt`, dst.).
Future<String> uniqueRemoteName(
  RemoteFiles files,
  String dir,
  String name, {
  bool Function(String path)? taken,
}) async {
  Future<bool> used(String n) async {
    final path = joinRemotePath(dir, n);
    return (taken?.call(path) ?? false) || await files.exists(path);
  }

  if (!await used(name)) return name;
  final (base, ext) = _splitExtension(name);
  for (var i = 2; ; i++) {
    final candidate = '$base ($i)$ext';
    if (!await used(candidate)) return candidate;
  }
}

/// Mencari berkas lokal yang belum ada di folder yang sama dengan [target].
File uniqueLocalFile(File target) {
  if (!target.existsSync()) return target;
  final dir = target.parent.path;
  final rawName = _localBaseName(target.path);
  final safeName = sanitizeLocalFilename(rawName);
  final name = numberedName(
    safeName,
    (c) => File(_joinLocal(dir, c)).existsSync(),
  );
  return File(_joinLocal(dir, name));
}

/// Memastikan berkas unduhan memakai nama yang sudah dibersihkan di dalam [dir].
File safeLocalFileIn(Directory dir, String remoteName) {
  final clean = sanitizeLocalFilename(remoteName);
  return File(_joinLocal(dir.path, clean));
}

String _joinLocal(String dir, String name) {
  final sep = Platform.pathSeparator;
  return dir.endsWith(sep) ? '$dir$name' : '$dir$sep$name';
}

(String, String) _splitExtension(String name) {
  final dot = name.lastIndexOf('.');
  // File tersembunyi seperti `.bashrc` tidak dianggap berekstensi.
  if (dot <= 0) return (name, '');
  return (name.substring(0, dot), name.substring(dot));
}

String _localBaseName(String path) {
  final idx = path.lastIndexOf(RegExp(r'[/\\]'));
  return idx < 0 ? path : path.substring(idx + 1);
}

/// Mengurutkan daftar isi folder: folder dulu, lalu nama tanpa membedakan
/// huruf besar dan kecil.
List<RemoteEntry> sortRemoteEntries(Iterable<RemoteEntry> entries) {
  final list = entries.toList();
  list.sort((a, b) {
    if (a.canOpen != b.canOpen) return a.canOpen ? -1 : 1;
    final cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    if (cmp != 0) return cmp;
    return a.name.compareTo(b.name);
  });
  return list;
}

/// Ukuran berkas yang mudah dibaca manusia.
String formatBytes(int bytes) {
  if (bytes < 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final decimals = value >= 100 ? 0 : 1;
  return '${value.toStringAsFixed(decimals)} ${units[unit]}';
}

/// Kecepatan transfer yang mudah dibaca manusia.
String formatSpeed(double bytesPerSecond) {
  if (bytesPerSecond <= 0 || !bytesPerSecond.isFinite) return '';
  return '${formatBytes(bytesPerSecond.round())}/s';
}

/// Waktu ubah berkas dalam bentuk ringkas (YYYY-MM-DD HH:mm).
String formatModified(DateTime? dt) {
  if (dt == null) return '';
  final local = dt.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

/// Menerjemahkan galat SFTP atau sistem berkas ke pesan bahasa biasa.
AppException mapRemoteFileError(Object error) {
  if (error is AppException) return error;
  if (error is SftpStatusError) {
    switch (error.code) {
      case SftpStatusCode.permissionDenied:
        return AppException((tr) => tr.filesPermissionDenied);
      case SftpStatusCode.noSuchFile:
        return AppException((tr) => tr.filesNotFound);
      case SftpStatusCode.noConnection:
      case SftpStatusCode.connectionLost:
        return AppException((tr) => tr.filesConnectionLost);
      case SftpStatusCode.opUnsupported:
        return AppException((tr) => tr.filesSftpUnsupported);
      case SftpStatusCode.failure:
        final msg = error.message.toLowerCase();
        if (msg.contains('no space') ||
            msg.contains('disk full') ||
            msg.contains('quota')) {
          return AppException((tr) => tr.filesDiskFull);
        }
        if (msg.contains('permission') || msg.contains('denied')) {
          return AppException((tr) => tr.filesPermissionDenied);
        }
        if (msg.contains('no such') || msg.contains('not found')) {
          return AppException((tr) => tr.filesNotFound);
        }
        if (msg.contains('exist')) {
          return AppException((tr) => tr.filesAlreadyExists);
        }
        return AppException((tr) => tr.filesOperationFailed(error.message));
      default:
        return AppException((tr) => tr.filesOperationFailed(error.message));
    }
  }
  if (error is SftpAbortError ||
      error is SSHStateError ||
      error is SSHChannelOpenError ||
      error is SocketException) {
    return AppException((tr) => tr.filesConnectionLost);
  }
  if (error is FileSystemException) {
    final code = error.osError?.errorCode;
    final msg = '${error.message} ${error.osError?.message ?? ''}'
        .toLowerCase();
    if (code == 28 ||
        code == 112 ||
        msg.contains('no space') ||
        msg.contains('disk full')) {
      return AppException((tr) => tr.filesDiskFull);
    }
    if (code == 13 ||
        code == 1 ||
        msg.contains('permission') ||
        msg.contains('access is denied')) {
      return AppException((tr) => tr.filesPermissionDenied);
    }
    if (code == 2 ||
        msg.contains('no such file') ||
        msg.contains('cannot find')) {
      return AppException((tr) => tr.filesNotFound);
    }
    return AppException((tr) => tr.filesOperationFailed(error.message));
  }
  final text = '$error'.toLowerCase();
  if (text.contains('closed') || text.contains('connection')) {
    return AppException((tr) => tr.filesConnectionLost);
  }
  return AppException((tr) => tr.filesOperationFailed('$error'));
}

/// Menentukan jalur unggahan bila nama tujuan di server sudah ada.
/// [taken] menandai nama yang sudah dipesan unggahan lain di antrean.
/// Mengembalikan null bila pengguna memilih Lewati atau membatalkan dialog.
Future<String?> resolveUploadTarget(
  RemoteFiles files,
  String dir,
  String fileName,
  Future<ConflictChoice?> Function(String name) onConflict, {
  bool Function(String path)? taken,
}) async {
  final initial = joinRemotePath(dir, fileName);
  final reserved = taken?.call(initial) ?? false;
  if (!reserved && !await files.exists(initial)) return initial;
  final choice = await onConflict(fileName);
  switch (choice) {
    case ConflictChoice.replace:
      return initial;
    case ConflictChoice.keepBoth:
      final unique = await uniqueRemoteName(files, dir, fileName, taken: taken);
      return joinRemotePath(dir, unique);
    case ConflictChoice.skip:
    case null:
      return null;
  }
}

/// Menentukan berkas lokal tujuan bila sudah ada saat mengunduh.
/// Mengembalikan null bila pengguna memilih Lewati atau membatalkan dialog.
Future<File?> resolveDownloadTarget(
  File target,
  Future<ConflictChoice?> Function(String name) onConflict,
) async {
  if (!target.existsSync()) return target;
  final choice = await onConflict(_localBaseName(target.path));
  switch (choice) {
    case ConflictChoice.replace:
      return target;
    case ConflictChoice.keepBoth:
      return uniqueLocalFile(target);
    case ConflictChoice.skip:
    case null:
      return null;
  }
}

/// Antarmuka akses file di server, dipisahkan agar tampilan bisa diuji dengan
/// tiruan tanpa server sungguhan.
abstract class RemoteFiles {
  bool get isClosed;

  /// Lokasi awal (folder home di server).
  Future<String> home();

  /// Menormalkan jalur menjadi jalur absolut di server.
  Future<String> resolve(String path);

  /// Isi folder yang sudah diurutkan dan tanpa `.` maupun `..`.
  Future<List<RemoteEntry>> list(String path);

  /// Memeriksa apakah jalur ada di server tanpa mengikuti tautan simbolis.
  Future<bool> exists(String path);

  /// Membuat folder baru.
  Future<void> createDirectory(String path);

  /// Mengganti nama berkas atau folder. Menolak bila tujuan sudah ada.
  Future<void> rename(String from, String to);

  /// Menghitung seluruh isi di dalam folder tanpa menelusuri tautan simbolis.
  Future<int> countContents(String path);

  /// Menghapus berkas, tautan simbolis, atau folder beserta isinya.
  /// Tautan simbolis dihapus tautannya saja.
  Future<void> delete(RemoteEntry entry);

  /// Mengunggah [localFile] ke [remotePath] secara streaming lewat berkas
  /// sementara `.nama.sambung-XXXX`.
  Future<void> upload(
    File localFile,
    String remotePath, {
    required void Function(int sent, int total) onProgress,
    CancelToken? cancel,
  });

  /// Mengunduh [remotePath] ke [localFile] secara streaming lewat berkas
  /// sementara di sebelahnya.
  Future<void> download(
    String remotePath,
    File localFile, {
    int? expectedSize,
    required void Function(int received, int total) onProgress,
    CancelToken? cancel,
  });

  Future<void> close();
}

/// Implementasi [RemoteFiles] di atas saluran SFTP dari koneksi SSH yang ada.
class SftpRemoteFiles implements RemoteFiles {
  SftpRemoteFiles(this._sftp, {this._client});

  final SftpClient _sftp;
  final SSHClient? _client;
  final _random = Random.secure();
  bool _closed = false;

  /// Ukuran potongan dan antrean paket dibatasi agar terminal di koneksi SSH
  /// yang sama tetap lancar saat mengunggah atau mengunduh file besar.
  static const _uploadChunkSize = 16 * 1024;
  static const _uploadMaxPending = 16;
  static const _downloadChunkSize = 32 * 1024;
  static const _downloadMaxPending = 16;
  static const _unboundedReadLength = 1099511627776;

  /// Membuka saluran SFTP di koneksi SSH yang sedang aktif.
  static Future<SftpRemoteFiles> open(SSHClient client) async {
    SftpClient? sftp;
    try {
      sftp = await client.sftp();
      await sftp.handshake;
      return SftpRemoteFiles(sftp, client: client);
    } catch (e) {
      unawaited(sftp?.close().catchError((_) {}));
      if (e is AppException) rethrow;
      if (!client.isClosed &&
          (e is SftpAbortError || e is SftpError || e is SSHChannelOpenError)) {
        throw AppException((tr) => tr.filesSftpUnsupported);
      }
      throw mapRemoteFileError(e);
    }
  }

  @override
  bool get isClosed => _closed || (_client?.isClosed ?? false);

  String _randomSuffix() {
    final v = _random.nextInt(0x10000);
    return v.toRadixString(16).padLeft(4, '0');
  }

  @override
  Future<String> home() => resolve('.');

  @override
  Future<String> resolve(String path) async {
    try {
      final p = path.trim().isEmpty ? '.' : path.trim();
      return await _sftp.absolute(p);
    } catch (e) {
      throw mapRemoteFileError(e);
    }
  }

  @override
  Future<List<RemoteEntry>> list(String path) async {
    try {
      final dir = path.isEmpty ? '/' : path;
      final raw = await _sftp.listdir(dir);
      final entries = <RemoteEntry>[];
      final linkIndices = <int>[];
      final linkPaths = <String>[];

      for (final item in raw) {
        final name = item.filename;
        if (name == '.' || name == '..') continue;
        final fullPath = joinRemotePath(dir, name);
        final attrs = item.attr;
        final modified = attrs.modifyTime != null
            ? DateTime.fromMillisecondsSinceEpoch(attrs.modifyTime! * 1000)
            : null;

        if (attrs.isSymbolicLink) {
          linkIndices.add(entries.length);
          linkPaths.add(fullPath);
          entries.add(
            RemoteEntry(
              name: name,
              path: fullPath,
              isDirectory: false,
              size: attrs.size,
              modified: modified,
              isLink: true,
            ),
          );
        } else {
          final isDir = attrs.isDirectory;
          entries.add(
            RemoteEntry(
              name: name,
              path: fullPath,
              isDirectory: isDir,
              size: isDir ? null : attrs.size,
              modified: modified,
            ),
          );
        }
      }

      // Periksa target tautan simbolis dengan paralelisme terbatas.
      const batch = 8;
      for (var i = 0; i < linkIndices.length; i += batch) {
        final end = min(i + batch, linkIndices.length);
        await Future.wait([
          for (var j = i; j < end; j++)
            _resolveLinkEntry(entries, linkIndices[j], linkPaths[j]),
        ]);
      }

      return sortRemoteEntries(entries);
    } catch (e) {
      throw mapRemoteFileError(e);
    }
  }

  Future<void> _resolveLinkEntry(
    List<RemoteEntry> entries,
    int index,
    String linkPath,
  ) async {
    final current = entries[index];
    try {
      final target = await _sftp.stat(linkPath, followLink: true);
      final targetIsDir = target.isDirectory;
      entries[index] = RemoteEntry(
        name: current.name,
        path: current.path,
        isDirectory: targetIsDir,
        size: targetIsDir ? null : (target.size ?? current.size),
        modified: current.modified,
        isLink: true,
        brokenLink: false,
        linkTargetIsDir: targetIsDir,
      );
    } on SftpStatusError catch (e) {
      if (e.code == SftpStatusCode.noConnection ||
          e.code == SftpStatusCode.connectionLost) {
        rethrow;
      }
      final broken =
          e.code == SftpStatusCode.noSuchFile ||
          e.code == SftpStatusCode.failure;
      entries[index] = RemoteEntry(
        name: current.name,
        path: current.path,
        isDirectory: false,
        size: current.size,
        modified: current.modified,
        isLink: true,
        brokenLink: broken,
        linkTargetIsDir: false,
      );
    }
  }

  @override
  Future<bool> exists(String path) async {
    try {
      await _sftp.stat(path, followLink: false);
      return true;
    } on SftpStatusError catch (e) {
      if (e.code == SftpStatusCode.noSuchFile) return false;
      throw mapRemoteFileError(e);
    } catch (e) {
      throw mapRemoteFileError(e);
    }
  }

  @override
  Future<void> createDirectory(String path) async {
    try {
      await _sftp.mkdir(path);
    } catch (e) {
      throw mapRemoteFileError(e);
    }
  }

  @override
  Future<void> rename(String from, String to) async {
    if (from == to) return;
    // SftpClient.rename memakai posix-rename bila tersedia, yang menimpa tanpa
    // bertanya. Periksa tujuan lebih dulu.
    if (await exists(to)) {
      throw AppException((tr) => tr.filesAlreadyExists);
    }
    try {
      await _sftp.rename(from, to);
    } catch (e) {
      throw mapRemoteFileError(e);
    }
  }

  @override
  Future<int> countContents(String path) async {
    try {
      final attrs = await _sftp.stat(path, followLink: false);
      // Jangan pernah menelusuri tautan simbolis.
      if (attrs.isSymbolicLink || !attrs.isDirectory) return 0;
      return await _countDir(path);
    } catch (e) {
      throw mapRemoteFileError(e);
    }
  }

  Future<int> _countDir(String dirPath) async {
    final items = await _sftp.listdir(dirPath);
    var count = 0;
    for (final item in items) {
      if (item.filename == '.' || item.filename == '..') continue;
      count++;
      final childPath = joinRemotePath(dirPath, item.filename);
      final attrs = item.attr.mode != null
          ? item.attr
          : await _sftp.stat(childPath, followLink: false);
      if (attrs.isDirectory && !attrs.isSymbolicLink) {
        count += await _countDir(childPath);
      }
    }
    return count;
  }

  @override
  Future<void> delete(RemoteEntry entry) async {
    try {
      // Selalu periksa lstat sendiri supaya tautan simbolis ke folder tidak
      // pernah ditelusuri isinya.
      final attrs = await _sftp.stat(entry.path, followLink: false);
      if (attrs.isSymbolicLink || !attrs.isDirectory) {
        await _sftp.remove(entry.path);
        return;
      }
      await _deleteDir(entry.path);
    } catch (e) {
      throw mapRemoteFileError(e);
    }
  }

  Future<void> _deleteDir(String dirPath) async {
    final items = await _sftp.listdir(dirPath);
    for (final item in items) {
      if (item.filename == '.' || item.filename == '..') continue;
      final childPath = joinRemotePath(dirPath, item.filename);
      final attrs = item.attr.mode != null
          ? item.attr
          : await _sftp.stat(childPath, followLink: false);
      if (attrs.isSymbolicLink) {
        // Hapus tautannya saja, jangan sentuh tujuannya.
        await _sftp.remove(childPath);
      } else if (attrs.isDirectory) {
        await _deleteDir(childPath);
      } else {
        await _sftp.remove(childPath);
      }
    }
    await _sftp.rmdir(dirPath);
  }

  @override
  Future<void> upload(
    File localFile,
    String remotePath, {
    required void Function(int sent, int total) onProgress,
    CancelToken? cancel,
  }) async {
    if (cancel?.isCancelled == true) throw const TransferCancelled();

    final int total;
    try {
      total = await localFile.length();
    } catch (e) {
      throw mapRemoteFileError(e);
    }

    final ({String path, SftpFileMode? mode}) old;
    try {
      old = await _replaced(remotePath);
    } catch (e) {
      throw mapRemoteFileError(e);
    }
    final dir = parentRemotePath(old.path);
    final base = remoteBaseName(old.path);
    final tempPath = joinRemotePath(dir, '.$base.sambung-${_randomSuffix()}');

    SftpFile? remoteFile;
    SftpFileWriter? writer;
    var tempCreated = false;
    var committed = false;

    try {
      remoteFile = await _sftp.open(
        tempPath,
        mode:
            SftpFileOpenMode.create |
            SftpFileOpenMode.write |
            SftpFileOpenMode.truncate,
      );
      tempCreated = true;

      if (old.mode case final mode?) await _applyMode(tempPath, mode);
      if (cancel?.isCancelled == true) throw const TransferCancelled();

      final byteStream = localFile.openRead().map(
        (chunk) => chunk is Uint8List ? chunk : Uint8List.fromList(chunk),
      );
      writer = remoteFile.write(
        byteStream,
        onProgress: (written) => onProgress(written, total),
        chunkSize: _uploadChunkSize,
        maxPendingRequests: _uploadMaxPending,
      );
      cancel?.onCancel(() => unawaited(writer?.abort()));

      await writer.done;

      if (cancel?.isCancelled == true) throw const TransferCancelled();

      await remoteFile.close();
      remoteFile = null;

      await _commitUpload(tempPath, old.path);
      committed = true;
      onProgress(total, total);
    } catch (e) {
      if (writer != null) {
        await writer.abort().catchError((_) {});
      }
      if (remoteFile != null) {
        await remoteFile.close().catchError((_) {});
      }
      if (tempCreated && !committed) {
        await _sftp.remove(tempPath).catchError((_) {});
      }
      if (cancel?.isCancelled == true || e is TransferCancelled) {
        throw const TransferCancelled();
      }
      throw mapRemoteFileError(e);
    }
  }

  /// Berkas yang akan digantikan: tujuan asli bila [path] tautan simbolis,
  /// beserta izinnya. Izinnya null bila belum ada berkas di sana.
  Future<({String path, SftpFileMode? mode})> _replaced(String path) async {
    try {
      final link = await _sftp.stat(path, followLink: false);
      if (!link.isSymbolicLink) return (path: path, mode: link.mode);
      final target = await _sftp.stat(path);
      return (path: await _sftp.absolute(path), mode: target.mode);
    } on SftpStatusError catch (e) {
      // Belum ada, atau tautannya rusak sehingga tautan itu yang diganti.
      if (e.code == SftpStatusCode.noSuchFile) return (path: path, mode: null);
      rethrow;
    }
  }

  /// Memasang izin berkas lama sebelum isinya ditulis, supaya berkas rahasia
  /// tidak sempat terbaca pengguna lain di server.
  Future<void> _applyMode(String path, SftpFileMode mode) async {
    try {
      await _sftp.setStat(
        path,
        SftpFileAttrs(mode: SftpFileMode.value(mode.value & 0x1FF)),
      );
    } on SftpStatusError catch (e) {
      if (e.code != SftpStatusCode.opUnsupported) rethrow;
    }
  }

  Future<void> _commitUpload(String tempPath, String remotePath) async {
    try {
      await _sftp.rename(tempPath, remotePath);
    } on SftpStatusError {
      // Fallback bila server tidak mendukung posix-rename dan tujuan sudah ada.
      final hs = await _sftp.handshake;
      if (hs.extensions.containsKey('posix-rename@openssh.com')) rethrow;
      if (!await exists(remotePath)) rethrow;
      await _sftp.remove(remotePath);
      await _sftp.rename(tempPath, remotePath);
    }
  }

  @override
  Future<void> download(
    String remotePath,
    File localFile, {
    int? expectedSize,
    required void Function(int received, int total) onProgress,
    CancelToken? cancel,
  }) async {
    if (cancel?.isCancelled == true) throw const TransferCancelled();

    final parentDir = localFile.parent.path;
    final sep = Platform.pathSeparator;
    final base = _localBaseName(localFile.path);
    final tempFile = File('$parentDir$sep.$base.sambung-${_randomSuffix()}');

    SftpFile? remoteFile;
    RandomAccessFile? raf;
    StreamSubscription<Uint8List>? sub;
    var writing = Future<void>.value();
    var tempCreated = false;
    var committed = false;

    try {
      remoteFile = await _sftp.open(remotePath, mode: SftpFileOpenMode.read);
      if (cancel?.isCancelled == true) throw const TransferCancelled();

      final attrs = await remoteFile.stat();
      final knownSize = attrs.size ?? expectedSize;
      final total = knownSize ?? 0;

      raf = await tempFile.open(mode: FileMode.write);
      tempCreated = true;

      if (cancel?.isCancelled == true) throw const TransferCancelled();

      final stream = attrs.size == null
          ? remoteFile.read(
              length: _unboundedReadLength,
              chunkSize: _downloadChunkSize,
              maxPendingRequests: 1,
            )
          : remoteFile.read(
              chunkSize: _downloadChunkSize,
              maxPendingRequests: _downloadMaxPending,
            );

      final done = Completer<void>();
      var received = 0;

      sub = stream.listen(
        (chunk) {
          if (cancel?.isCancelled == true || done.isCompleted) return;
          sub?.pause();
          writing = raf!
              .writeFrom(chunk)
              .then(
                (_) {
                  if (cancel?.isCancelled == true || done.isCompleted) return;
                  received += chunk.length;
                  onProgress(received, total > 0 ? total : received);
                  sub?.resume();
                },
                onError: (Object err, StackTrace st) {
                  if (!done.isCompleted) done.completeError(err, st);
                },
              );
        },
        onError: (Object err, StackTrace st) {
          if (!done.isCompleted) done.completeError(err, st);
        },
        onDone: () {
          if (!done.isCompleted) done.complete();
        },
        cancelOnError: true,
      );

      cancel?.onCancel(() {
        if (!done.isCompleted) {
          done.completeError(const TransferCancelled());
        }
      });

      await done.future;
      await writing;
      await sub.cancel();
      sub = null;

      await raf.close();
      raf = null;

      await remoteFile.close();
      remoteFile = null;

      if (cancel?.isCancelled == true) throw const TransferCancelled();

      await _moveLocal(tempFile, localFile);
      committed = true;
      onProgress(total > 0 ? total : received, total > 0 ? total : received);
    } catch (e) {
      if (sub != null) {
        // Jangan menunggu lama bila dibatalkan saat membaca dari server lambat.
        unawaited(sub.cancel().catchError((_) {}));
      }
      await writing.catchError((_) {});
      if (raf != null) {
        await raf.close().catchError((_) {});
      }
      if (remoteFile != null) {
        await remoteFile.close().catchError((_) {});
      }
      if (tempCreated && !committed) {
        try {
          if (await tempFile.exists()) await tempFile.delete();
        } catch (_) {}
      }
      if (cancel?.isCancelled == true || e is TransferCancelled) {
        throw const TransferCancelled();
      }
      throw mapRemoteFileError(e);
    }
  }

  Future<void> _moveLocal(File from, File to) async {
    try {
      await from.rename(to.path);
    } on FileSystemException {
      // Windows menolak rename bila file tujuan sudah ada.
      if (await to.exists()) {
        await to.delete();
        await from.rename(to.path);
      } else {
        rethrow;
      }
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _sftp.close().catchError((_) {});
  }
}

/// Keadaan satu proses unggah atau unduh yang sedang antre atau berjalan.
class Transfer extends ChangeNotifier {
  Transfer({
    required this.id,
    required this.name,
    required this.direction,
    required this.remotePath,
    required this.localPath,
    required this._totalBytes,
    required this._runner,
  });

  final String id;
  final String name;
  final TransferDirection direction;
  final String remotePath;
  final String localPath;
  final Future<void> Function(
    void Function(int transferred, int total) onProgress,
    CancelToken cancel,
  )
  _runner;

  final _cancel = CancelToken();

  TransferState _state = TransferState.queued;
  int _transferredBytes = 0;
  int _totalBytes;
  double _bytesPerSecond = 0;
  Message? _error;

  DateTime? _lastSampleAt;
  int _lastSampleBytes = 0;
  DateTime? _lastNotifyAt;

  TransferState get state => _state;
  int get transferredBytes => _transferredBytes;
  int get totalBytes => _totalBytes;
  double get bytesPerSecond => _bytesPerSecond;
  Message? get error => _error;

  bool get isActive =>
      _state == TransferState.queued || _state == TransferState.running;

  /// Kemajuan 0.0 sampai 1.0, atau null bila ukuran berkas belum diketahui.
  double? get progress {
    if (_state == TransferState.done) return 1.0;
    if (_totalBytes <= 0) return _state == TransferState.running ? null : 0.0;
    return (_transferredBytes / _totalBytes).clamp(0.0, 1.0);
  }

  int get percent => ((progress ?? 0.0) * 100).round().clamp(0, 100);

  void cancel() {
    if (!isActive) return;
    _cancel.cancel();
    if (_state == TransferState.queued) {
      _state = TransferState.cancelled;
      _bytesPerSecond = 0;
      notifyListeners();
    }
  }

  Future<void> _start() async {
    if (_state != TransferState.queued) return;
    if (_cancel.isCancelled) {
      _state = TransferState.cancelled;
      notifyListeners();
      return;
    }
    _state = TransferState.running;
    _lastSampleAt = DateTime.now();
    _lastSampleBytes = 0;
    _lastNotifyAt = null;
    notifyListeners();

    try {
      await _runner(_onProgress, _cancel);
      if (_cancel.isCancelled) {
        _state = TransferState.cancelled;
      } else {
        if (_totalBytes > 0) _transferredBytes = _totalBytes;
        _state = TransferState.done;
      }
      _bytesPerSecond = 0;
      notifyListeners();
    } on TransferCancelled {
      _state = TransferState.cancelled;
      _bytesPerSecond = 0;
      notifyListeners();
    } catch (e) {
      if (_cancel.isCancelled) {
        _state = TransferState.cancelled;
      } else {
        _state = TransferState.failed;
        _error = e is AppException ? e.message : mapRemoteFileError(e).message;
      }
      _bytesPerSecond = 0;
      notifyListeners();
    }
  }

  void _onProgress(int transferred, int total) {
    if (_state != TransferState.running) return;
    _transferredBytes = transferred;
    if (total > 0) _totalBytes = total;

    final now = DateTime.now();
    final prevAt = _lastSampleAt;
    if (prevAt != null) {
      final ms = now.difference(prevAt).inMilliseconds;
      if (ms >= 200) {
        final delta = transferred - _lastSampleBytes;
        final instant = delta * 1000.0 / ms;
        _bytesPerSecond = _bytesPerSecond <= 0
            ? instant
            : _bytesPerSecond * 0.6 + instant * 0.4;
        _lastSampleAt = now;
        _lastSampleBytes = transferred;
      }
    }

    final shouldNotify =
        _lastNotifyAt == null ||
        now.difference(_lastNotifyAt!).inMilliseconds >= 100 ||
        (total > 0 && transferred >= total);
    if (shouldNotify) {
      _lastNotifyAt = now;
      notifyListeners();
    }
  }
}

/// Antrean transfer yang menjalankan maksimal [maxConcurrent] transfer sekaligus
/// (bawaan dua) dan mengantrekan sisanya.
class TransferQueue extends ChangeNotifier {
  TransferQueue({this.maxConcurrent = 2, this.onFinished});

  final int maxConcurrent;
  final void Function(Transfer transfer)? onFinished;

  final _items = <Transfer>[];
  final _pendingFutures = <Future<void>>[];
  int _running = 0;
  int _nextId = 0;
  bool _disposed = false;

  List<Transfer> get items => List.unmodifiable(_items);
  int get runningCount => _running;
  int get activeCount => _items.where((t) => t.isActive).length;
  bool get hasActive => activeCount > 0;

  Transfer enqueue({
    required String name,
    required TransferDirection direction,
    required String remotePath,
    required String localPath,
    required int totalBytes,
    required Future<void> Function(
      void Function(int transferred, int total) onProgress,
      CancelToken cancel,
    )
    runner,
  }) {
    final transfer = Transfer(
      id: 't${++_nextId}',
      name: name,
      direction: direction,
      remotePath: remotePath,
      localPath: localPath,
      totalBytes: totalBytes,
      runner: runner,
    );
    transfer.addListener(_forwardChange);
    _items.add(transfer);
    notifyListeners();
    _pump();
    return transfer;
  }

  void _forwardChange() {
    if (!_disposed) notifyListeners();
  }

  void _pump() {
    if (_disposed) return;
    while (_running < maxConcurrent) {
      final next = _items
          .where((t) => t.state == TransferState.queued)
          .firstOrNull;
      if (next == null) break;
      _running++;
      late final Future<void> job;
      job = next._start().whenComplete(() {
        _running--;
        _pendingFutures.remove(job);
        if (!_disposed) {
          onFinished?.call(next);
          notifyListeners();
          _pump();
        }
      });
      _pendingFutures.add(job);
    }
  }

  void cancelAll() {
    for (final t in _items) {
      if (t.isActive) t.cancel();
    }
  }

  void clearFinished() {
    final done = _items.where((t) => !t.isActive).toList();
    if (done.isEmpty) return;
    for (final t in done) {
      t.removeListener(_forwardChange);
      t.dispose();
      _items.remove(t);
    }
    notifyListeners();
  }

  /// Menunggu seluruh transfer yang sedang berjalan atau antre hingga selesai.
  Future<void> waitForAll() async {
    while (_pendingFutures.isNotEmpty) {
      await Future.wait(List<Future<void>>.of(_pendingFutures));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    cancelAll();
    for (final t in _items) {
      t.removeListener(_forwardChange);
      t.dispose();
    }
    _items.clear();
    super.dispose();
  }
}
