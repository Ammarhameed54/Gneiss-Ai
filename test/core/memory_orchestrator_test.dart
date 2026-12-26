import 'package:flutter_test/flutter_test.dart';
import 'package:gneissai/core/ai/memory_orchestrator.dart';

import '../fakes.dart';

void main() {
  late MemoryLedger ledger;
  late FakeLlm llm;
  late MemoryOrchestrator orchestrator;

  setUp(() {
    ledger = MemoryLedger();
    llm = FakeLlm(ledger);
    orchestrator = MemoryOrchestrator(
      llm: llm,
      diffusion: FakeDiffusion(ledger),
    );
  });

  test('unloads the LLM before loading the diffusion model', () async {
    await orchestrator.acquireLlm('a', contextSize: 2048);
    await orchestrator.acquireDiffusion('b');
    expect(ledger.log, ['load llm', 'unload llm', 'load diffusion']);
    expect(orchestrator.active, ActiveEngine.diffusion);
  });

  test('concurrent requests never leave both engines loaded', () async {
    // The ledger throws if two engines are ever resident together.
    await Future.wait([
      for (var i = 0; i < 10; i++) ...[
        orchestrator.acquireLlm('a', contextSize: 2048),
        orchestrator.acquireDiffusion('b'),
        if (i.isEven) orchestrator.unloadAll(),
      ],
    ]);
    expect(ledger.loaded, {'diffusion'});
  });

  test('reuses a loaded model but reloads for a new context size', () async {
    await orchestrator.acquireLlm('a', contextSize: 2048);
    await orchestrator.acquireLlm('a', contextSize: 2048);
    expect(ledger.log, ['load llm']);
    await orchestrator.acquireLlm('a', contextSize: 4096);
    expect(ledger.log, ['load llm', 'unload llm', 'load llm']);
  });

  test(
    'a failed load reports none active and does not block later ones',
    () async {
      llm.loadError = StateError('corrupt');
      await expectLater(
        orchestrator.acquireLlm('a', contextSize: 2048),
        throwsStateError,
      );
      expect(orchestrator.active, ActiveEngine.none);
      await orchestrator.acquireDiffusion('b');
      expect(orchestrator.active, ActiveEngine.diffusion);
    },
  );
}
