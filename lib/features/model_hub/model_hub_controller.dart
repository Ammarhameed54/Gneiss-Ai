import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:llamadart/llamadart.dart';
import 'package:path/path.dart' as p;

import '../../core/ai/model_catalog.dart';
import '../../core/db/database.dart';
import '../../core/providers.dart';
import '../../core/utils/device_profile.dart';

enum DownloadPhase { downloading, verifying, paused, failed }

class DownloadStatus {
  const DownloadStatus(
    this.phase, {
    this.received = 0,
    this.bytesPerSecond,
    this.error,
  });

  final DownloadPhase phase;
  final int received;
  final double? bytesPerSecond;
  final String? error;

  bool get isRunning =>
      phase == DownloadPhase.downloading || phase == DownloadPhase.verifying;

  Duration? eta(int total) {
    final speed = bytesPerSecond;
    if (speed == null || speed < 1) return null;
    return Duration(seconds: ((total - received) / speed).ceil());
  }
}

/// Speed over a short sliding window, so the ETA follows the current network.
class SpeedMeter {
  static const window = Duration(seconds: 5);
  final _samples = <(Duration, int)>[];

  double? add(Duration time, int bytes) {
    _samples.add((time, bytes));
    while (_samples.length > 2 && time - _samples.first.$1 > window) {
      _samples.removeAt(0);
    }
    final (startTime, startBytes) = _samples.first;
    final elapsed = (time - startTime).inMilliseconds;
    if (elapsed < 500) return null;
    return (bytes - startBytes) * 1000 / elapsed;
  }
}

/// The model's files with their size and checksum, in download order.
List<({ModelSource source, int bytes, String sha256})> filesOf(
  CatalogModel model,
) {
  ModelSource source(String file) => ModelSource.huggingFace(
    repoId: model.repo,
    revision: model.revision,
    filePath: file,
  );
  return [
    (source: source(model.file), bytes: model.sizeBytes, sha256: model.sha256),
    if (model.photoReader case final reader?)
      (
        source: source(reader.file),
        bytes: reader.sizeBytes,
        sha256: reader.sha256,
      ),
  ];
}

final downloadManagerProvider = Provider<ModelDownloadManager>(
  (ref) => DefaultModelDownloadManager.appPrivate(
    cacheDirectory: ref.watch(pathsProvider).models.path,
  ),
);

/// True on Wi-Fi or Ethernet; downloads elsewhere need explicit consent.
final unmeteredProvider = Provider<Future<bool> Function()>(
  (ref) => () async {
    final links = await Connectivity().checkConnectivity();
    return links.contains(ConnectivityResult.wifi) ||
        links.contains(ConnectivityResult.ethernet);
  },
);

class ModelHubController extends Notifier<Map<String, DownloadStatus>> {
  final _tokens = <String, ModelDownloadCancelToken>{};

  @override
  Map<String, DownloadStatus> build() {
    ref.onDispose(() {
      for (final token in _tokens.values) {
        token.cancel();
      }
    });
    return const {};
  }

  void _set(String id, DownloadStatus? status) {
    if (!ref.mounted) return;
    final next = {...state};
    status == null ? next.remove(id) : next[id] = status;
    state = next;
  }

  /// Downloads (or resumes) [model], verifies its SHA-256 and registers it.
  Future<void> download(CatalogModel model) async {
    if (state[model.id]?.isRunning ?? false) return;
    final alreadyReceived = state[model.id]?.received ?? 0;
    final token = ModelDownloadCancelToken();
    _tokens[model.id] = token;
    _set(
      model.id,
      DownloadStatus(DownloadPhase.downloading, received: alreadyReceived),
    );

    var received = alreadyReceived;
    try {
      final device = await ref.refresh(deviceProfileProvider.future);
      if (!device.hasDiskFor(model, alreadyDownloaded: alreadyReceived)) {
        _set(
          model.id,
          DownloadStatus(
            DownloadPhase.failed,
            received: alreadyReceived,
            error:
                'Not enough storage. Free up space and try again '
                '(${formatBytes(device.freeDiskBytes)} available, '
                '${formatBytes(model.downloadBytes)} needed).',
          ),
        );
        return;
      }

      final clock = Stopwatch()..start();
      final meter = SpeedMeter();
      var lastUpdate = Duration.zero;
      final paths = <String>[];
      var finishedBytes = 0;
      for (final file in filesOf(model)) {
        final entry = await ref
            .read(downloadManagerProvider)
            .ensureModel(
              file.source,
              options: ModelLoadOptions(
                sha256: file.sha256,
                cancelToken: token,
              ),
              onProgress: (progress) {
                received = finishedBytes + progress.receivedBytes;
                final now = clock.elapsed;
                final finished = progress.receivedBytes >= file.bytes;
                if (!finished &&
                    now - lastUpdate < const Duration(milliseconds: 250)) {
                  return;
                }
                lastUpdate = now;
                _set(
                  model.id,
                  DownloadStatus(
                    finished
                        ? DownloadPhase.verifying
                        : DownloadPhase.downloading,
                    received: received,
                    bytesPerSecond: meter.add(now, received),
                  ),
                );
              },
            );
        finishedBytes += file.bytes;
        paths.add(
          p.relative(entry.filePath, from: ref.read(pathsProvider).models.path),
        );
      }
      await ref
          .read(databaseProvider)
          .registerModel(
            ModelsCompanion.insert(
              id: model.id,
              name: model.name,
              type: model.type.name,
              filePath: paths.first,
              photoReaderPath: Value(paths.elementAtOrNull(1)),
              sizeBytes: model.downloadBytes,
              sha256: model.sha256,
              quantization: model.quantization,
              isActive: const Value(false),
            ),
          );
      _set(model.id, null);
    } catch (error) {
      if (token.isCancelled) {
        _set(
          model.id,
          DownloadStatus(DownloadPhase.paused, received: received),
        );
      } else {
        _set(
          model.id,
          DownloadStatus(
            DownloadPhase.failed,
            received: received,
            error: _describe(error),
          ),
        );
      }
    } finally {
      _tokens.remove(model.id);
      if (ref.mounted) ref.invalidate(deviceProfileProvider);
    }
  }

  /// Stops the transfer and keeps the partial file for resuming.
  void pause(CatalogModel model) => _tokens[model.id]?.cancel();

  /// Deletes the partial file of a paused or failed download.
  Future<void> discard(CatalogModel model) async {
    if (state[model.id]?.isRunning ?? false) return;
    await _deleteFiles(model);
    _set(model.id, null);
    ref.invalidate(deviceProfileProvider);
  }

  Future<void> activate(InstalledModel model) =>
      ref.read(databaseProvider).setActiveModel(model);

  Future<void> delete(InstalledModel installed) async {
    // The file may be memory-mapped by a loaded engine.
    await ref.read(orchestratorProvider).unloadAll();
    final model = catalogModelById(installed.id);
    if (model != null) await _deleteFiles(model);
    await ref.read(databaseProvider).removeModel(installed);
    ref.invalidate(deviceProfileProvider);
  }

  Future<void> _deleteFiles(CatalogModel model) async {
    for (final (:source, bytes: _, sha256: _) in filesOf(model)) {
      await ref.read(downloadManagerProvider).remove(source.cacheKey);
      // remove() only knows completed entries; partial files stay here.
      final folder = Directory(
        ref.read(pathsProvider).modelPath(source.cacheDirectoryName),
      );
      if (await folder.exists()) await folder.delete(recursive: true);
    }
  }

  String _describe(Object error) {
    final text = '$error'.toLowerCase();
    if (error is SocketException ||
        text.contains('socket') ||
        text.contains('connection') ||
        text.contains('host lookup')) {
      return 'Connection lost. Your progress is saved; tap Resume to continue.';
    }
    if (text.contains('sha') || text.contains('checksum')) {
      return 'The file did not pass verification. Discard it and try again.';
    }
    if (text.contains('no space')) {
      return 'Storage is full. Free up space, then tap Resume.';
    }
    return error is LlamaException ? error.message : '$error';
  }
}

final modelHubProvider =
    NotifierProvider<ModelHubController, Map<String, DownloadStatus>>(
      ModelHubController.new,
    );
