import 'package:llamadart/llamadart.dart';

import 'engines.dart';

/// llama.cpp chat engine. Inference runs in llamadart's worker isolate.
class LlmService implements LlmEngine {
  LlamaEngine? _engine;

  @override
  bool get isLoaded => _engine != null;

  @override
  Future<void> load(String path, {required int contextSize}) async {
    await unload();
    _engine = await LlamaEngine.load(
      LlamaModel(ModelSource.path(path)),
      params: ModelParams(contextSize: contextSize),
    );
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
    );
    for (final turn in dialogue.take(dialogue.length - 1)) {
      session.addMessage(
        LlamaChatMessage.fromText(
          role: turn.role == 'user'
              ? LlamaChatRole.user
              : LlamaChatRole.assistant,
          text: turn.content,
        ),
      );
    }
    final stream = session.create(
      [LlamaTextContent(dialogue.last.content)],
      params: GenerationParams(
        maxTokens: settings.maxTokens,
        temp: settings.temperature,
      ),
      enableThinking: false,
    );
    await for (final chunk in stream) {
      if (chunk.text.isNotEmpty) yield chunk.text;
    }
  }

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
