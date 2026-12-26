import 'package:llamadart/llamadart.dart';

import 'engines.dart';

/// llama.cpp chat engine. Inference runs in llamadart's worker isolate.
class LlmService implements LlmEngine {
  LlamaEngine? _engine;
  int _contextSize = 0;

  /// Context set aside for a photo. The session counts only text.
  static const _photoTokens = 640;

  @override
  bool get isLoaded => _engine != null;

  @override
  Future<void> load(
    String path, {
    required int contextSize,
    String? photoReaderPath,
  }) async {
    await unload();
    _contextSize = contextSize;
    Future<LlamaEngine> open() => LlamaEngine.load(
      LlamaModel(
        ModelSource.path(path),
        projector: photoReaderPath == null
            ? null
            : ModelSource.path(photoReaderPath),
      ),
      params: ModelParams(contextSize: contextSize),
    );
    try {
      _engine = await open();
    } on LlamaException catch (error) {
      // Starting the engine can time out while the phone is busy. By the
      // second try its libraries are already in memory.
      if (!'$error'.contains('Timed out')) rethrow;
      _engine = await open();
    }
  }

  @override
  Stream<String> chat(List<ChatTurn> turns, LlmSettings settings) async* {
    final engine = _engine;
    if (engine == null) throw StateError('No text model is loaded.');
    final system = turns
        .where((turn) => turn.role == 'system')
        .map((turn) => turn.content)
        .join('\n');
    final dialogue = turns.where((turn) => turn.role != 'system').toList();

    // ChatSession drops the oldest turns once the context window is full.
    final session = ChatSession(
      engine,
      systemPrompt: system.isEmpty ? null : system,
      maxContextTokens: dialogue.any((turn) => turn.photo != null)
          ? _contextSize - _photoTokens
          : null,
    );
    for (final turn in dialogue.take(dialogue.length - 1)) {
      session.addMessage(
        LlamaChatMessage.withContent(
          role: turn.role == 'user'
              ? LlamaChatRole.user
              : LlamaChatRole.assistant,
          content: _parts(turn),
        ),
      );
    }
    final stream = session.create(
      _parts(dialogue.last),
      params: GenerationParams(
        maxTokens: settings.maxTokens,
        temp: settings.temperature,
        // Emit every token: batching looks like stutter on slow phones.
        streamBatchTokenThreshold: 1,
      ),
      enableThinking: false,
    );
    await for (final chunk in stream) {
      if (chunk.text.isNotEmpty) yield chunk.text;
    }
  }

  List<LlamaContentPart> _parts(ChatTurn turn) => [
    if (turn.photo case final photo?) LlamaImageContent(bytes: photo),
    LlamaTextContent(turn.content),
  ];

  @override
  Future<int> countTokens(String text) async =>
      await _engine?.getTokenCount(text) ?? 0;

  @override
  void stop() => _engine?.cancelGeneration();

  @override
  Future<void> unload() async {
    final engine = _engine;
    _engine = null;
    if (engine == null) return;
    engine.cancelGeneration();
    await engine.dispose();
  }
}
