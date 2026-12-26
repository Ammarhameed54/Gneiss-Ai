import 'dart:typed_data';

/// Something that holds model weights in native memory.
abstract interface class NativeEngine {
  bool get isLoaded;

  /// Stops running work and frees native memory. Safe to call when idle.
  Future<void> unload();
}

class ChatTurn {
  const ChatTurn(this.role, this.content, {this.photo});
  final String role; // 'system' | 'user' | 'assistant'
  final String content;

  /// An encoded picture to look at together with [content].
  final Uint8List? photo;
}

class LlmSettings {
  const LlmSettings({
    this.contextSize = 2048,
    this.temperature = 0.7,
    this.maxTokens = 512,
  });

  final int contextSize;
  final double temperature;
  final int maxTokens;
}

abstract interface class LlmEngine implements NativeEngine {
  /// [photoReaderPath] is the extra file that lets some models see photos.
  Future<void> load(
    String path, {
    required int contextSize,
    String? photoReaderPath,
  });

  /// Streams reply text. [turns] ends with the user's message.
  Stream<String> chat(List<ChatTurn> turns, LlmSettings settings);
  Future<int> countTokens(String text);
  void stop();
}

class ImageJob {
  const ImageJob({
    required this.prompt,
    required this.negativePrompt,
    required this.width,
    required this.height,
    required this.steps,
    required this.cfgScale,
    this.seed,
  });

  final String prompt;
  final String negativePrompt;
  final int width;
  final int height;
  final int steps;
  final double cfgScale;
  final int? seed;
}

class RenderedImage {
  const RenderedImage({
    required this.png,
    required this.seed,
    required this.elapsed,
  });

  final Uint8List png;
  final int seed;
  final Duration elapsed;
}

/// [fraction] is null while a phase has no measurable progress.
typedef ImageProgress = void Function(String phase, double? fraction);

abstract interface class DiffusionEngine implements NativeEngine {
  Future<void> load(String path);

  /// Returns null when the job was cancelled.
  Future<RenderedImage?> render(ImageJob job, {ImageProgress? onProgress});
  void cancel();
}
