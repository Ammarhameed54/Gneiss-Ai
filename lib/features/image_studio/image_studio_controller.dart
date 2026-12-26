import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/engines.dart';
import '../../core/ai/model_catalog.dart';
import '../../core/ai/prompts.dart';
import '../../core/db/database.dart';
import '../../core/providers.dart';
import '../../core/utils/png_metadata.dart';
import '../chat/chat_controller.dart';

enum StudioPhase { idle, enhancing, loading, rendering }

/// Width × height presets. Diffusion models here are trained at 512 px.
const imageSizes = <String, (int, int)>{
  'Square': (512, 512),
  'Portrait': (384, 512),
  'Landscape': (512, 384),
  'Fast': (384, 384),
};

class StudioState {
  const StudioState({
    this.prompt = '',
    this.negative = defaultNegativePrompt,
    this.size = (512, 512),
    this.steps,
    this.cfgScale,
    this.seed,
    this.runSeed,
    this.phase = StudioPhase.idle,
    this.status = '',
    this.progress,
    this.result,
    this.error,
  });

  final String prompt;
  final String negative;
  final (int, int) size;

  /// Null means the active model's default.
  final int? steps;
  final double? cfgScale;

  /// Null means a new random seed for every image.
  final int? seed;

  /// The seed of the image being made or shown.
  final int? runSeed;
  final StudioPhase phase;
  final String status;
  final double? progress;
  final GeneratedImage? result;
  final String? error;

  bool get isBusy => phase != StudioPhase.idle;

  StudioState copyWith({
    String? prompt,
    String? negative,
    (int, int)? size,
    int? Function()? steps,
    double? Function()? cfgScale,
    int? Function()? seed,
    int? runSeed,
    StudioPhase? phase,
    String? status,
    double? Function()? progress,
    GeneratedImage? Function()? result,
    String? error,
  }) => StudioState(
    prompt: prompt ?? this.prompt,
    negative: negative ?? this.negative,
    size: size ?? this.size,
    steps: steps == null ? this.steps : steps(),
    cfgScale: cfgScale == null ? this.cfgScale : cfgScale(),
    seed: seed == null ? this.seed : seed(),
    runSeed: runSeed ?? this.runSeed,
    phase: phase ?? this.phase,
    status: status ?? this.status,
    progress: progress == null ? this.progress : progress(),
    result: result == null ? this.result : result(),
    error: error,
  );
}

class ImageStudioController extends Notifier<StudioState> {
  bool _cancelRequested = false;

  @override
  StudioState build() => const StudioState();

  void setPrompt(String value) => state = state.copyWith(prompt: value);
  void setNegative(String value) => state = state.copyWith(negative: value);
  void setSize((int, int) value) => state = state.copyWith(size: value);
  void setSteps(int value) => state = state.copyWith(steps: () => value);
  void setCfg(double value) => state = state.copyWith(cfgScale: () => value);
  void setSeed(int? value) => state = state.copyWith(seed: () => value);

  /// Another model has other sensible defaults.
  void resetSampling() =>
      state = state.copyWith(steps: () => null, cfgScale: () => null);

  /// Loads a gallery image's settings so it can be reproduced or tweaked.
  void reuse(GeneratedImage image) {
    if (state.isBusy) return;
    state = StudioState(
      prompt: image.prompt,
      negative: image.negativePrompt,
      size: (image.width, image.height),
      steps: image.steps,
      cfgScale: image.cfgScale,
      seed: image.seed,
    );
  }

  void cancel() {
    if (!state.isBusy) return;
    _cancelRequested = true;
    state = state.copyWith(status: 'Cancelling');
    final orchestrator = ref.read(orchestratorProvider);
    orchestrator.llm.stop();
    orchestrator.diffusion.cancel();
  }

  bool _begin() {
    if (state.isBusy) return false;
    if (state.prompt.trim().isEmpty) {
      state = state.copyWith(error: 'Describe the image you want first.');
      return false;
    }
    if (ref.read(chatProvider).isBusy) {
      state = state.copyWith(
        error: 'Chat is still replying. Wait for it or stop it first.',
      );
      return false;
    }
    _cancelRequested = false;
    return true;
  }

  Future<void> enhance() async {
    if (!_begin()) return;
    try {
      await _enhance();
    } catch (error) {
      _fail(error);
    } finally {
      _finish();
    }
  }

  /// Runs the whole bridge: optional LLM expansion, engine swap, render, save.
  Future<void> generate({bool enhanceFirst = false}) async {
    if (!_begin()) return;
    try {
      final db = ref.read(databaseProvider);
      final model = await db.activeModel('diffusion');
      if (model == null) {
        state = state.copyWith(
          error: 'Download an image model in the Models tab first.',
        );
        return;
      }
      // Nine digits, so any seed can be typed back in.
      state = state.copyWith(
        runSeed: state.seed ?? Random().nextInt(1000000000),
      );
      if (enhanceFirst) {
        await _enhance();
        if (_cancelRequested) return;
      }
      await _render(model);
    } catch (error) {
      _fail(error);
    } finally {
      _finish();
    }
  }

  Future<void> _enhance() async {
    final idea = state.prompt.trim();
    state = state.copyWith(
      phase: StudioPhase.enhancing,
      status: 'Improving your prompt',
      progress: () => null,
    );
    final model = await ref.read(databaseProvider).activeModel('llm');
    if (model == null) {
      throw const StudioException(
        'Enhancing needs a text model. Download one in the Models tab.',
      );
    }
    final engine = await ref
        .read(orchestratorProvider)
        .acquireLlm(
          ref.read(pathsProvider).modelPath(model.filePath),
          contextSize: ref.read(settingsProvider).llm.contextSize,
        );
    if (_cancelRequested) return;
    final reply = StringBuffer();
    await for (final text in engine.chat([
      ChatTurn('system', ChatPreset.promptEnhancer.systemPrompt),
      ChatTurn('user', idea),
    ], const LlmSettings(maxTokens: 160, temperature: 0.6))) {
      reply.write(text);
    }
    if (_cancelRequested) return;
    final enhanced = parseEnhancedPrompt('$reply', original: idea);
    state = state.copyWith(
      prompt: enhanced.prompt,
      negative: enhanced.negative,
    );
  }

  Future<void> _render(InstalledModel model) async {
    final defaults = catalogModelById(model.id);
    state = state.copyWith(
      phase: StudioPhase.loading,
      status: 'Loading ${model.name}',
      progress: () => null,
      result: () => null,
    );
    // Swaps engines: the orchestrator unloads the LLM before this loads.
    final engine = await ref
        .read(orchestratorProvider)
        .acquireDiffusion(ref.read(pathsProvider).modelPath(model.filePath));
    if (_cancelRequested) return;

    final job = ImageJob(
      prompt: state.prompt.trim(),
      negativePrompt: state.negative.trim(),
      width: state.size.$1,
      height: state.size.$2,
      steps: state.steps ?? defaults?.defaultSteps ?? 20,
      cfgScale: state.cfgScale ?? defaults?.defaultCfg ?? 7,
      seed: state.runSeed,
    );
    state = state.copyWith(phase: StudioPhase.rendering, status: 'Starting');
    final image = await engine.render(
      job,
      onProgress: (phase, fraction) {
        if (_cancelRequested || !ref.mounted) return;
        state = state.copyWith(status: phase, progress: () => fraction);
      },
    );
    if (image == null) return;
    final saved = await _save(job, image, model);
    state = state.copyWith(result: () => saved);
  }

  Future<GeneratedImage> _save(
    ImageJob job,
    RenderedImage image,
    InstalledModel model,
  ) async {
    final name = '${DateTime.now().millisecondsSinceEpoch}_${image.seed}.png';
    final file = File(ref.read(pathsProvider).imagePath(name));
    // "parameters" is the layout other Stable Diffusion tools read.
    final png = embedPngText(image.png, {
      'parameters':
          '${job.prompt}\nNegative prompt: ${job.negativePrompt}\n'
          'Steps: ${job.steps}, CFG scale: ${job.cfgScale}, '
          'Seed: ${image.seed}, Size: ${job.width}x${job.height}, '
          'Model: ${model.name}',
    });
    await file.writeAsBytes(png, flush: true);
    return ref
        .read(databaseProvider)
        .addImage(
          GeneratedImagesCompanion.insert(
            prompt: job.prompt,
            negativePrompt: job.negativePrompt,
            imagePath: name,
            seed: image.seed,
            steps: job.steps,
            cfgScale: job.cfgScale,
            width: job.width,
            height: job.height,
            modelId: Value(model.id),
            modelName: model.name,
          ),
        );
  }

  void _fail(Object error) {
    if (_cancelRequested || !ref.mounted) return;
    state = state.copyWith(
      error: error is StudioException ? error.message : 'Failed: $error',
    );
  }

  void _finish() {
    if (!ref.mounted) return;
    state = state.copyWith(
      phase: StudioPhase.idle,
      status: '',
      progress: () => null,
      error: state.error,
    );
  }
}

class StudioException implements Exception {
  const StudioException(this.message);
  final String message;
}

final imageStudioProvider =
    NotifierProvider<ImageStudioController, StudioState>(
      ImageStudioController.new,
    );

final galleryProvider = StreamProvider<List<GeneratedImage>>(
  (ref) => ref.watch(databaseProvider).watchImages(),
);
