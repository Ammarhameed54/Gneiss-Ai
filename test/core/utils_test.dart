import 'package:flutter_test/flutter_test.dart';
import 'package:gneissai/core/ai/model_catalog.dart';
import 'package:gneissai/core/ai/prompts.dart';
import 'package:gneissai/core/utils/device_profile.dart';
import 'package:gneissai/core/utils/png_metadata.dart';
import 'package:gneissai/features/model_hub/model_hub_controller.dart';

import '../fakes.dart';

DeviceProfile phone(int ramMb, {int disk = 50000000000}) => DeviceProfile(
  physicalRamMb: ramMb,
  availableRamMb: ramMb ~/ 3,
  freeDiskBytes: disk,
);

void main() {
  group('enhanced prompt parsing', () {
    test('reads the requested two-line format', () {
      final result = parseEnhancedPrompt(
        'Prompt: neon street, rain\nNegative: blurry, text',
        original: 'x',
      );
      expect(result.prompt, 'neon street, rain');
      expect(result.negative, 'blurry, text');
    });

    test('tolerates markdown, quotes and wrapped lines', () {
      final result = parseEnhancedPrompt(
        '**Positive Prompt:** "neon street,\nheavy rain"\n\n'
        '**Negative Prompt:** blurry',
        original: 'x',
      );
      expect(result.prompt, 'neon street, heavy rain');
      expect(result.negative, 'blurry');
    });

    test('uses unlabelled text as the prompt with default negatives', () {
      final result = parseEnhancedPrompt('a red fox', original: 'x');
      expect(result.prompt, 'a red fox');
      expect(result.negative, defaultNegativePrompt);
    });

    test('keeps the original idea when the reply is empty', () {
      expect(parseEnhancedPrompt(' \n', original: 'fox').prompt, 'fox');
    });
  });

  group('PNG metadata', () {
    test('round-trips Unicode text', () {
      final png = embedPngText(tinyPng, {'parameters': 'café 雨\nSeed: 7'});
      expect(readPngText(png), {'parameters': 'café 雨\nSeed: 7'});
    });

    test('rejects data that is not a PNG', () {
      expect(() => embedPngText(tinyPng.sublist(1), {}), throwsFormatException);
    });
  });

  group('device profile', () {
    test('offers images only when every core has the instructions', () {
      const old = 'Features\t: fp asimd aes pmull sha1 sha2 crc32 cpuid\n';
      const recent = 'Features\t: fp asimd aes fphp asimdhp cpuid asimddp\n';
      expect(cpuRunsImageEngine('processor\t: 0\n$recent$recent'), isTrue);
      expect(cpuRunsImageEngine('processor\t: 0\n$old$old'), isFalse);
      expect(cpuRunsImageEngine('$recent$old'), isFalse);
      expect(cpuRunsImageEngine(''), isFalse);
    });

    test('recommends a text model that fits each RAM class', () {
      for (final ram in [2800, 3700, 5500, 7640, 11500]) {
        final device = phone(ram);
        expect(device.hasRamFor(device.recommended(ModelType.llm)), isTrue);
      }
      expect(phone(3700).recommended(ModelType.llm).id, 'llama-3.2-1b-q4km');
      expect(phone(7640).recommended(ModelType.llm).id, 'qwen2.5-1.5b-q4km');
    });

    test('keeps a storage reserve and counts partial downloads', () {
      final model = modelCatalog.first;
      final tight = phone(4000, disk: model.sizeBytes);
      expect(tight.hasDiskFor(model), isFalse);
      expect(
        tight.hasDiskFor(model, alreadyDownloaded: model.sizeBytes),
        isFalse,
      );
      expect(phone(4000).hasDiskFor(model), isTrue);
    });
  });

  test('catalog entries are unique and pinned', () {
    expect({
      for (final m in modelCatalog) m.id,
    }, hasLength(modelCatalog.length));
    for (final model in modelCatalog) {
      expect(model.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(model.revision, matches(RegExp(r'^[0-9a-f]{40}$')));
    }
  });

  test('download speed follows the recent window', () {
    final meter = SpeedMeter();
    expect(meter.add(Duration.zero, 0), isNull);
    expect(meter.add(const Duration(seconds: 2), 2000), 1000);
    meter.add(const Duration(seconds: 10), 10000);
    expect(meter.add(const Duration(seconds: 12), 30000), 10000);
  });
}
