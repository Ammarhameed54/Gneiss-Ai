import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gneissai/core/utils/pdf_document.dart';

import '../fakes.dart' show testPdfFonts;

/// Set PDF_DIR to keep the files and look at them.
Future<int> _pages(String name, PdfDraft draft) async {
  final bytes = await buildPdf(draft, _fonts);
  if (Platform.environment['PDF_DIR'] case final folder?) {
    File('$folder/$name.pdf').writeAsBytesSync(bytes);
  }
  expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
  final text = latin1.decode(bytes);
  return RegExp(r'/Type\s*/Page\b').allMatches(text).length;
}

final _fonts = testPdfFonts();

void main() {
  test('lays out everything small models write', () async {
    final pages = await _pages(
      'sample',
      const PdfDraft('Photosynthesis — “light to sugar”', [
        PdfSection('''
Plants turn **light** into *chemical* energy. The overall reaction is
6CO₂ + 6H₂O → C₆H₁₂O₆ + 6O₂, where x² ≥ 0 and ΔG ≠ 0. 🌱

## Stages

1. **Light reactions** happen in the thylakoids and need water, which is split into oxygen, protons and electrons along the way.
2. The Calvin cycle
   - fixes CO₂
   - makes sugar ✓

### Compared

| Stage | Where | Needs |
|---|---|---|
| Light reactions | Thylakoid | Light, H₂O |
| Calvin cycle | Stroma | ATP, NADPH |

> Oxygen is a by-product.

```python
def rate(light):
    if light > 0:
        return light * 0.5  # made up
```

---

- [x] Read
- [ ] Revise

Uses `chlorophyll` and ~~magic~~. Café, naïve, Привет, γάμμα.
'''),
      ]),
    );
    expect(pages, 1);
  });

  test('long answers and chats run over several pages', () async {
    final long = 'Cells divide and grow in many different ways. ' * 90;
    final pages = await _pages(
      'long',
      PdfDraft('Everything', [
        PdfSection('- $long\n- ${long.substring(0, 900)}', question: 'Cells?'),
        PdfSection('$long$long$long', question: 'More?'),
        PdfSection('```\n${'line of code\n' * 120}```'),
      ]),
    );
    expect(pages, greaterThan(5));
  });

  test('refuses text it cannot show, but not one stray letter', () async {
    const arabic = PdfDraft('الخلية', [PdfSection('الخلية هي وحدة الحياة')]);
    expect(
      () => buildPdf(arabic, _fonts),
      throwsA(isA<PdfAlphabetException>()),
    );
    final stray = 'Tea is called 茶 in Chinese. ${'It is a drink. ' * 20}';
    expect(await _pages('stray', PdfDraft('Tea', [PdfSection(stray)])), 1);
  });
}
