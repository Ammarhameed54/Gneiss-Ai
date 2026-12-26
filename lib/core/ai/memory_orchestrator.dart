import 'dart:async';

import 'engines.dart';

enum ActiveEngine { none, llm, diffusion }

/// Guarantees that at most one engine holds weights in RAM.
///
/// Every load, swap and unload runs through one queue, so two callers can never
/// interleave and leave both models resident.
class MemoryOrchestrator {
  MemoryOrchestrator({required this.llm, required this.diffusion});

  final LlmEngine llm;
  final DiffusionEngine diffusion;

  final _changes = StreamController<ActiveEngine>.broadcast();
  Future<void> _tail = Future<void>.value();
  ActiveEngine _active = ActiveEngine.none;
  String? _llmKey;
  String? _diffusionPath;

  ActiveEngine get active => _active;
  Stream<ActiveEngine> get changes => _changes.stream;

  Future<LlmEngine> acquireLlm(
    String path, {
    required int contextSize,
    String? photoReaderPath,
  }) => _serialized(() async {
    final key = '$path@$contextSize@$photoReaderPath';
    if (llm.isLoaded && _llmKey == key) return llm;
    await _unloadAll();
    await llm.load(
      path,
      contextSize: contextSize,
      photoReaderPath: photoReaderPath,
    );
    _llmKey = key;
    _setActive(ActiveEngine.llm);
    return llm;
  });

  Future<DiffusionEngine> acquireDiffusion(String path) =>
      _serialized(() async {
        if (diffusion.isLoaded && _diffusionPath == path) return diffusion;
        await _unloadAll();
        await diffusion.load(path);
        _diffusionPath = path;
        _setActive(ActiveEngine.diffusion);
        return diffusion;
      });

  Future<void> unloadAll() => _serialized(_unloadAll);

  Future<void> _unloadAll() async {
    // Always ask both: a failed load may have left one partly initialised.
    await llm.unload();
    await diffusion.unload();
    _llmKey = null;
    _diffusionPath = null;
    _setActive(ActiveEngine.none);
  }

  void _setActive(ActiveEngine value) {
    if (_active == value) return;
    _active = value;
    if (!_changes.isClosed) _changes.add(value);
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    // A failed swap must not block the ones queued behind it.
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<void> dispose() async {
    await unloadAll();
    await _changes.close();
  }
}
