import 'dart:math';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:gneissai/core/design/stone.dart';

void main() {
  test('a seed always gives the same stone', () {
    final first = Stone.fromSeed(7), second = Stone.fromSeed(7);
    expect(first.bands, second.bands);
    expect(
      (first.phase, first.fold, first.turn),
      (second.phase, second.fold, second.turn),
    );
  });

  test('neighbouring seeds look different', () {
    final looks = {
      for (var seed = 0; seed < 500; seed++)
        Stone.fromSeed(seed).bands.toString(),
    };
    expect(looks, hasLength(500));
  });

  test('stones stay inside their box', () {
    const size = Size.square(100);
    final random = Random(1);
    for (var i = 0; i < 200; i++) {
      final bounds = Stone.fromSeed(random.nextInt(1 << 32))
          .outline(size)
          .getBounds();
      expect(bounds.left, greaterThan(-6));
      expect(bounds.top, greaterThan(-6));
      expect(bounds.right, lessThan(106));
      expect(bounds.bottom, lessThan(106));
    }
  });
}
