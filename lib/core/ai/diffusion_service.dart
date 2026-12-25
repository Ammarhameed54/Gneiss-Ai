import 'package:llamadart/llamadart.dart';

import 'engines.dart';

/// stable-diffusion.cpp engine. Sampling runs in llamadart's worker isolate.
class DiffusionService implements DiffusionEngine {
  ImageGenerationEngine? _engine;
  ImageGenerationTask? _task;

  @override
  bool get isLoaded => _engine != null;

  @override
  Future<void> load(String path) async {
    await unload();
    _engine = await ImageGenerationEngine.load(
      ImageGenerationModel(ModelSource.path(path)),
    );
  }

  @override
  Future<RenderedImage?> render(
    ImageJob job, {
    ImageProgress? onProgress,
  }) async {
    final engine = _engine;
    if (engine == null) throw StateError('No image model is loaded.');
    final task = await engine.generate(
      ImageGenerationRequest(
        prompt: job.prompt,
        negativePrompt: job.negativePrompt,
        width: job.width,
        height: job.height,
        steps: job.steps,
        guidanceScale: job.cfgScale,
        seed: job.seed,
      ),
    );
    _task = task;
    final events = task.events.listen((event) {
      if (event is! ImageGenerationProgressEvent) return;
      switch (event.phase) {
        case ImageGenerationPhase.loading:
          onProgress?.call('Preparing', null);
        case ImageGenerationPhase.encodingPrompt:
          onProgress?.call('Reading prompt', null);
        case ImageGenerationPhase.sampling:
          onProgress?.call(
            'Denoising ${event.step}/${event.steps}',
            event.steps == 0 ? null : event.step / event.steps,
          );
        case ImageGenerationPhase.decoding:
          onProgress?.call('Decoding image', null);
      }
    });
    try {
      final completion = await task.done;
      switch (completion.state) {
        case ImageGenerationCompletionState.cancelled:
          return null;
        case ImageGenerationCompletionState.failed:
          throw completion.error!;
        case ImageGenerationCompletionState.completed:
          final result = completion.result!;
          return RenderedImage(
            png: result.images.first.toPng(),
            seed: result.seed,
            elapsed: result.elapsed,
          );
      }
    } finally {
      await events.cancel();
      if (identical(_task, task)) _task = null;
    }
  }

  @override
  void cancel() => _task?.cancel();

  @override
  Future<void> unload() async {
    final engine = _engine;
    final task = _task;
    _engine = null;
    if (engine == null) return;
    task?.cancel();
    await task?.done;
    await engine.dispose();
  }
}
