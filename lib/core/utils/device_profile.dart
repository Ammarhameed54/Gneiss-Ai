import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';

import '../ai/model_catalog.dart';

/// RAM, storage and processor facts used to recommend models that fit.
class DeviceProfile {
  const DeviceProfile({
    required this.physicalRamMb,
    required this.availableRamMb,
    required this.freeDiskBytes,
    this.canMakeImages = true,
  });

  final int physicalRamMb;
  final int availableRamMb;
  final int freeDiskBytes;

  /// Whether the processor can run the image engine.
  final bool canMakeImages;

  /// Space kept free so a download never fills the phone.
  static const diskReserveBytes = 500 * 1000 * 1000;

  static Future<DeviceProfile> read() async {
    final info = DeviceInfoPlugin();
    if (Platform.isAndroid) {
      final android = await info.androidInfo;
      return DeviceProfile(
        physicalRamMb: android.physicalRamSize,
        availableRamMb: android.availableRamSize,
        freeDiskBytes: android.freeDiskSize,
        canMakeImages: cpuRunsImageEngine(
          await File('/proc/cpuinfo').readAsString(),
        ),
      );
    }
    if (Platform.isIOS) {
      final ios = await info.iosInfo;
      return DeviceProfile(
        physicalRamMb: ios.physicalRamSize,
        availableRamMb: ios.availableRamSize,
        freeDiskBytes: ios.freeDiskSize,
      );
    }
    throw UnsupportedError('Gneiss Ai runs on Android and iOS.');
  }

  /// Why this phone can't run [model], or null when it can.
  String? obstacleTo(CatalogModel model) {
    if (model.type == ModelType.diffusion && !canMakeImages) {
      return "This phone's processor can't run it.";
    }
    return hasRamFor(model) ? null : 'Needs more RAM than this phone has.';
  }

  bool hasRamFor(CatalogModel model) => physicalRamMb >= model.minRamMb;

  bool hasDiskFor(CatalogModel model, {int alreadyDownloaded = 0}) =>
      freeDiskBytes >=
      model.downloadBytes - alreadyDownloaded + diskReserveBytes;

  /// The starter model: the most capable one that leaves RAM headroom.
  CatalogModel recommended(ModelType type) {
    final candidates = modelCatalog.where((m) => m.type == type).toList();
    if (type == ModelType.diffusion) return candidates.first;
    final id = physicalRamMb >= 7000
        ? 'qwen2.5-1.5b-q4km'
        : physicalRamMb >= 3400
        ? 'llama-3.2-1b-q4km'
        : 'smollm2-360m-q4km';
    return candidates.firstWhere((m) => m.id == id);
  }
}

/// Whether every core listed in an Android `/proc/cpuinfo` has the
/// instructions llamadart's image engine is compiled for (Armv8.2 dot product
/// and fp16). Phones without them can still chat.
bool cpuRunsImageEngine(String cpuInfo) {
  final cores = [
    for (final line in cpuInfo.split('\n'))
      if (line.startsWith('Features'))
        line.substring(line.indexOf(':') + 1).trim().split(RegExp(r'\s+')),
  ];
  return cores.isNotEmpty &&
      cores.every(
        (features) =>
            const ['asimddp', 'fphp', 'asimdhp'].every(features.contains),
      );
}

String formatBytes(int bytes) {
  if (bytes >= 1000 * 1000 * 1000) {
    return '${(bytes / 1e9).toStringAsFixed(1)} GB';
  }
  if (bytes >= 1000 * 1000) return '${(bytes / 1e6).round()} MB';
  return '${(bytes / 1e3).round()} KB';
}

String formatDuration(Duration duration) {
  if (duration.inHours > 0) {
    return '${duration.inHours} h ${duration.inMinutes % 60} min';
  }
  if (duration.inMinutes > 0) {
    return '${duration.inMinutes} min ${duration.inSeconds % 60} s';
  }
  return '${duration.inSeconds} s';
}
