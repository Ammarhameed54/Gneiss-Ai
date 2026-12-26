import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gneissai/core/ai/engines.dart';
import 'package:gneissai/core/ai/memory_orchestrator.dart';
import 'package:gneissai/core/db/database.dart';
import 'package:gneissai/core/providers.dart';
import 'package:gneissai/core/utils/app_paths.dart';
import 'package:gneissai/core/utils/device_profile.dart';
import 'package:gneissai/core/utils/pdf_document.dart';

/// Records what is resident, failing the moment both engines hold weights.
class MemoryLedger {
  final loaded = <String>{};
  final log = <String>[];

  void load(String engine) {
    loaded.add(engine);
    log.add('load $engine');
    if (loaded.length > 1) throw StateError('Both engines loaded: $loaded');
  }

  void unload(String engine) {
    if (loaded.remove(engine)) log.add('unload $engine');
  }
}

class FakeLlm implements LlmEngine {
  FakeLlm(this.ledger);
  final MemoryLedger ledger;
  List<String> reply = ['Hello', ' there'];
  List<ChatTurn> lastTurns = const [];
  LlmSettings? lastSettings;
  String? lastPhotoReader;
  Object? loadError;

  /// When set, chat waits here after its first piece of text.
  Completer<void>? gate;
  bool _stopped = false;

  @override
  bool get isLoaded => ledger.loaded.contains('llm');

  @override
  Future<void> load(
    String path, {
    required int contextSize,
    String? photoReaderPath,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 2));
    if (loadError case final error?) throw error;
    lastPhotoReader = photoReaderPath;
    ledger.load('llm');
  }

  @override
  Stream<String> chat(List<ChatTurn> turns, LlmSettings settings) async* {
    lastTurns = turns;
    lastSettings = settings;
    _stopped = false;
    for (final text in reply) {
      if (_stopped) return;
      yield text;
      await gate?.future;
    }
  }

  @override
  Future<int> countTokens(String text) async => text.split(' ').length;

  @override
  void stop() {
    _stopped = true;
    if (gate case final gate? when !gate.isCompleted) gate.complete();
  }

  @override
  Future<void> unload() async {
    await Future<void>.delayed(const Duration(milliseconds: 2));
    ledger.unload('llm');
  }
}

class FakeDiffusion implements DiffusionEngine {
  FakeDiffusion(this.ledger);
  final MemoryLedger ledger;
  ImageJob? lastJob;
  Completer<void>? gate;
  bool _cancelled = false;

  @override
  bool get isLoaded => ledger.loaded.contains('diffusion');

  @override
  Future<void> load(String path) async {
    await Future<void>.delayed(const Duration(milliseconds: 2));
    ledger.load('diffusion');
  }

  @override
  Future<RenderedImage?> render(
    ImageJob job, {
    ImageProgress? onProgress,
  }) async {
    lastJob = job;
    _cancelled = false;
    onProgress?.call('Denoising 1/1', 1);
    await gate?.future;
    if (_cancelled) return null;
    return RenderedImage(
      png: tinyPng,
      seed: job.seed ?? 42,
      elapsed: const Duration(seconds: 1),
    );
  }

  @override
  void cancel() {
    _cancelled = true;
    if (gate case final gate? when !gate.isCompleted) gate.complete();
  }

  @override
  Future<void> unload() async {
    await Future<void>.delayed(const Duration(milliseconds: 2));
    ledger.unload('diffusion');
  }
}

/// A valid 1×1 PNG.
final tinyPng = Uint8List.fromList([
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, 84,
  120, 156, 99, 248, 207, 192, 240, 31, 0, 5, 0, 1, 255, 137, 153, 61, 29, 0,
  0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130,
]);

PdfFonts testPdfFonts() {
  ByteData font(String name) =>
      ByteData.sublistView(File('assets/pdf/$name.ttf').readAsBytesSync());
  return PdfFonts(
    regular: font('Roboto-Regular'),
    bold: font('Roboto-Bold'),
    italic: font('Roboto-Italic'),
    boldItalic: font('Roboto-BoldItalic'),
    symbols: font('DejaVuSans'),
  );
}

const testDevice = DeviceProfile(
  physicalRamMb: 7640,
  availableRamMb: 2800,
  freeDiskBytes: 20000000000,
);

class TestApp {
  TestApp({
    DeviceProfile device = testDevice,
    List<Override> overrides = const [],
  }) {
    final root = Directory.systemTemp.createTempSync('gneissai_test');
    paths = AppPaths(
      models: Directory('${root.path}/models')..createSync(),
      images: Directory('${root.path}/images')..createSync(),
      photos: Directory('${root.path}/photos')..createSync(),
    );
    orchestrator = MemoryOrchestrator(llm: llm, diffusion: diffusion);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        pathsProvider.overrideWithValue(paths),
        orchestratorProvider.overrideWithValue(orchestrator),
        deviceProfileProvider.overrideWith((ref) async => device),
        lowBatteryProvider.overrideWithValue(() async => null),
        ...overrides,
      ],
    );
    _root = root;
  }

  final ledger = MemoryLedger();
  late final llm = FakeLlm(ledger);
  late final diffusion = FakeDiffusion(ledger);
  final db = AppDatabase(NativeDatabase.memory());
  late final AppPaths paths;
  late final MemoryOrchestrator orchestrator;
  late final ProviderContainer container;
  late final Directory _root;

  Future<void> addModel(String id, String type, {String? photoReader}) =>
      db.registerModel(
        ModelsCompanion.insert(
          id: id,
          name: id,
          type: type,
          filePath: '$id.gguf',
          photoReaderPath: Value(photoReader),
          sizeBytes: 1000,
          sha256: 'x',
          quantization: 'Q4',
        ),
      );

  Future<void> dispose() async {
    container.dispose();
    await db.close();
    if (_root.existsSync()) _root.deleteSync(recursive: true);
  }
}

/// Polls until [condition] holds; fails the test after two seconds.
Future<void> waitFor(bool Function() condition) async {
  final clock = Stopwatch()..start();
  while (!condition()) {
    if (clock.elapsed > const Duration(seconds: 2)) {
      throw TimeoutException('Condition was never met');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

extension DriveAsync on WidgetTester {
  /// Completes [work] in a widget test. Awaiting the database directly would
  /// deadlock, because its locks belong to the test's simulated clock.
  Future<T> drive<T>(Future<T> work) async {
    var done = false;
    unawaited(work.then((_) => done = true, onError: (_) => done = true));
    for (var i = 0; !done && i < 200; i++) {
      await runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await pump(const Duration(milliseconds: 20));
    }
    if (!done) throw TimeoutException('Work never finished');
    return work;
  }
}
