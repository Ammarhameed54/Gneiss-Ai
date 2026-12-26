import 'package:battery_plus/battery_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ai/diffusion_service.dart';
import 'ai/engines.dart';
import 'ai/llm_service.dart';
import 'ai/memory_orchestrator.dart';
import 'db/database.dart';
import 'utils/app_paths.dart';
import 'utils/device_profile.dart';

/// Overridden in main() once storage is ready.
final databaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('databaseProvider must be overridden'),
);
final pathsProvider = Provider<AppPaths>(
  (ref) => throw UnimplementedError('pathsProvider must be overridden'),
);
final initialSettingsProvider = Provider<Map<String, String>>(
  (ref) => const {},
);

final orchestratorProvider = Provider<MemoryOrchestrator>((ref) {
  final orchestrator = MemoryOrchestrator(
    llm: LlmService(),
    diffusion: DiffusionService(),
  );
  ref.onDispose(orchestrator.dispose);
  return orchestrator;
});

final activeEngineProvider = StreamProvider<ActiveEngine>((ref) async* {
  final orchestrator = ref.watch(orchestratorProvider);
  yield orchestrator.active;
  yield* orchestrator.changes;
});

final deviceProfileProvider = FutureProvider<DeviceProfile>(
  (ref) => DeviceProfile.read(),
);

/// True until the phone is known to lack what the image engine needs.
final canMakeImagesProvider = Provider<bool>(
  (ref) => ref.watch(deviceProfileProvider).value?.canMakeImages ?? true,
);

final installedModelsProvider = StreamProvider<List<InstalledModel>>(
  (ref) => ref.watch(databaseProvider).watchModels(),
);

/// Battery percentage when it is low enough to warn about, otherwise null.
final lowBatteryProvider = Provider<Future<int?> Function()>(
  (ref) => () async {
    try {
      final battery = Battery();
      final level = await battery.batteryLevel;
      final state = await battery.batteryState;
      final plugged =
          state == BatteryState.charging || state == BatteryState.full;
      return level < 15 && !plugged ? level : null;
    } on Exception {
      return null; // Unknown battery state is not a reason to block.
    }
  },
);

class AppSettings {
  const AppSettings({
    this.onboarded = false,
    this.noticeAccepted = false,
    this.showTelemetry = false,
    this.llm = const LlmSettings(),
  });

  factory AppSettings.fromMap(Map<String, String> map) => AppSettings(
    onboarded: map['onboarded'] == 'true',
    noticeAccepted: map['notice'] == noticeVersion,
    showTelemetry: map['telemetry'] == 'true',
    llm: LlmSettings(
      contextSize: int.tryParse(map['contextSize'] ?? '') ?? 2048,
      temperature: double.tryParse(map['temperature'] ?? '') ?? 0.7,
      maxTokens: int.tryParse(map['maxTokens'] ?? '') ?? 512,
    ),
  );

  /// Raise this when the notice changes, so everyone is asked again.
  static const noticeVersion = '1';

  final bool onboarded;
  final bool noticeAccepted;
  final bool showTelemetry;
  final LlmSettings llm;
}

class SettingsController extends Notifier<AppSettings> {
  late Map<String, String> _values;

  @override
  AppSettings build() {
    _values = {...ref.watch(initialSettingsProvider)};
    return AppSettings.fromMap(_values);
  }

  Future<void> _put(String key, Object value) async {
    _values[key] = '$value';
    state = AppSettings.fromMap(_values);
    await ref.read(databaseProvider).putSetting(key, '$value');
  }

  Future<void> acceptNotice() => _put('notice', AppSettings.noticeVersion);
  Future<void> completeOnboarding() => _put('onboarded', true);
  Future<void> setTelemetry(bool value) => _put('telemetry', value);
  Future<void> setContextSize(int value) => _put('contextSize', value);
  Future<void> setTemperature(double value) => _put('temperature', value);
  Future<void> setMaxTokens(int value) => _put('maxTokens', value);
}

final settingsProvider = NotifierProvider<SettingsController, AppSettings>(
  SettingsController.new,
);
