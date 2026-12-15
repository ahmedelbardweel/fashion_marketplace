import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:background_downloader/background_downloader.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import 'download_state.dart';

const modelFilename = 'Qwen3.5-2B-Q4_K_M.gguf';
const modelBytes = 1280835840;
const modelDigest =
    'aaf42c8b7c3cab2bf3d69c355048d4a0ee9973d48f16c731c0520ee914699223';
const modelUrl =
    'https://huggingface.co/unsloth/Qwen3.5-2B-GGUF/resolve/'
    'f6d5376be1edb4d416d56da11e5397a961aca8ae/$modelFilename';

Future<Directory> modelDirectory() async {
  final root = await getApplicationSupportDirectory();
  return Directory('${root.path}/local_assistant').create(recursive: true);
}

class ModelInstallation {
  ModelInstallation(
    this.dir, {
    this.size = modelBytes,
    this.digest = modelDigest,
  });
  final Directory dir;
  final int size;
  final String digest;
  File get file => File('${dir.path}/$modelFilename');
  File get receipt => File('${dir.path}/$modelFilename.verified.json');

  Future<bool> ready() async {
    try {
      final stat = await file.stat();
      if (stat.size != size || !await receipt.exists()) return false;
      final metadata = jsonDecode(await receipt.readAsString()) as Map;
      return metadata['sha256'] == digest &&
          metadata['size'] == size &&
          metadata['modified'] == stat.modified.microsecondsSinceEpoch;
    } catch (_) {
      return false;
    }
  }

  Future<void> verify() async {
    final path = file.path;
    final stat = await file.stat();
    if (stat.size != size ||
        await Isolate.run(
              () async =>
                  (await sha256.bind(File(path).openRead()).first).toString(),
            ) !=
            digest) {
      if (await file.exists()) await file.delete();
      throw const FileSystemException('Model verification failed');
    }
    final receiptTemp = File('${receipt.path}.tmp');
    await receiptTemp.writeAsString(
      jsonEncode({
        'size': size,
        'sha256': digest,
        'modified': stat.modified.microsecondsSinceEpoch,
      }),
      flush: true,
    );
    await receiptTemp.rename(receipt.path);
  }
}

Future<String> verifiedModelPath() async {
  final installation = ModelInstallation(await modelDirectory());
  if (!await installation.ready()) throw StateError('Missing verified model');
  return installation.file.path;
}

/// One stable OS task, independent of the lifetime of either chat surface.
class ModelTransfer {
  ModelTransfer(this.update);
  final DownloadUpdate update;
  static const _id = 'assistant-qwen35-2b-aaf42c8b';
  static const _group = 'assistant-model';
  final _downloader = FileDownloader();
  Future<void>? _startup;
  Future<void>? _verification;
  int _received = 0;
  late ModelInstallation _installation;
  void _emit(AssistantDownloadState state) =>
      update(state, _received, modelBytes);

  Future<void> _start() async {
    _installation = ModelInstallation(await modelDirectory());
    await _downloader.configure(
      globalConfig: [(Config.checkAvailableSpace, 256)],
      androidConfig: [
        (Config.useCacheDir, Config.never),
        (Config.runInForeground, Config.always),
      ],
    );
    _downloader
        .registerCallbacks(
          group: _group,
          taskProgressCallback: (u) {
            if (u.task.taskId != _id ||
                u.progress < 0 ||
                u.progress >= 1 ||
                _verification != null) {
              return;
            }
            _received = (u.progress * modelBytes).floor();
            _emit(AssistantDownloadState.downloading);
          },
          taskStatusCallback: (u) {
            if (u.task.taskId == _id) _status(u.status);
          },
        )
        .configureNotificationForGroup(
          _group,
          running: const TaskNotification(
            'تنزيل المساعد الذكي',
            '{progress} • {timeRemaining}',
          ),
          complete: const TaskNotification(
            'اكتمل التنزيل',
            'افتح التطبيق للتحقق من النموذج',
          ),
          paused: const TaskNotification(
            'تنزيل المساعد متوقف مؤقتًا',
            'يمكن استكمال التنزيل من التطبيق',
          ),
          error: const TaskNotification(
            'تعذّر تنزيل المساعد',
            'تحقق من الاتصال ومساحة التخزين',
          ),
          progressBar: true,
        );
    await _downloader.start();
  }

  void _status(TaskStatus status) {
    if (_verification != null) return;
    switch (status) {
      case TaskStatus.complete:
        _verification = _verify().whenComplete(() => _verification = null);
      case TaskStatus.paused:
        _emit(AssistantDownloadState.paused);
      case TaskStatus.canceled:
      case TaskStatus.failed:
      case TaskStatus.notFound:
        _emit(AssistantDownloadState.failed);
      default:
        _emit(AssistantDownloadState.downloading);
    }
  }

  Future<void> _verify() async {
    _received = modelBytes;
    _emit(AssistantDownloadState.verifying);
    try {
      if (!await _installation.ready()) await _installation.verify();
      _emit(AssistantDownloadState.downloaded);
    } catch (_) {
      _received = 0;
      _emit(AssistantDownloadState.failed);
    }
  }

  Future<void> _ensureStarted() async {
    try {
      await (_startup ??= _start());
    } catch (_) {
      _startup = null;
      rethrow;
    }
  }

  Future<void> restore() async {
    await _ensureStarted();
    if (_verification != null) return _verification!;
    if (await _installation.ready()) {
      _received = modelBytes;
      _emit(AssistantDownloadState.downloaded);
      return;
    }
    final record = await _downloader.database.recordForId(_id);
    if (_verification != null) return _verification!;
    if (await _installation.file.exists()) {
      _status(TaskStatus.complete);
      await _verification;
    } else if (record == null || record.status == TaskStatus.complete) {
      _received = 0;
      _emit(AssistantDownloadState.missing);
    } else {
      _received = (record.progress.clamp(0.0, 1.0) * modelBytes).floor();
      _status(record.status);
    }
  }

  Future<void> download() async {
    await _ensureStarted();
    final record = await _downloader.database.recordForId(_id);
    final previous = record?.task;
    if (record?.status == TaskStatus.paused &&
        previous is DownloadTask &&
        await _downloader.resume(previous)) {
      return;
    }
    if (record != null &&
        !record.status.isFinalState &&
        record.status != TaskStatus.paused) {
      await restore();
      return;
    }
    if (await _installation.file.exists()) {
      await restore();
      return;
    }
    _received = 0;
    _emit(AssistantDownloadState.downloading);
    if (record == null && (Platform.isAndroid || Platform.isIOS)) {
      // Request notification access only on first download, never at startup.
      try {
        const permission = PermissionType.notifications;
        final permissions = _downloader.permissions;
        if (await permissions.status(permission) != PermissionStatus.granted) {
          await permissions.request(permission);
        }
      } catch (_) {
        // Progress is still available in the app without notifications.
      }
    }
    final task = DownloadTask(
      taskId: _id,
      group: _group,
      url: modelUrl,
      baseDirectory: BaseDirectory.applicationSupport,
      directory: 'local_assistant',
      filename: modelFilename,
      updates: Updates.statusAndProgress,
      allowPause: true,
      retries: 3,
    );
    if (!await _downloader.enqueue(task)) _emit(AssistantDownloadState.failed);
  }

  Future<bool> pause() async {
    final task = await _downloader.taskForId(_id);
    return task is DownloadTask && await _downloader.pause(task);
  }

  /// Cancels any leftover 1.28 GB background download task enqueued from an
  /// earlier local-model build so it stops consuming CPU, battery, and storage
  /// when Cloud mode is active.
  Future<void> cancelPendingIfUnused() async {
    try {
      await _downloader.cancelTaskWithId(_id);
    } catch (_) {
      // Best-effort cleanup only.
    }
  }
}
