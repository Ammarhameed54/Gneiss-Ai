import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gneissai/core/design/strata.dart';

/// Draws the launcher icon and splash art with the app's own painter.
///
///   flutter test tool/render_brand_assets.dart
///   dart run flutter_launcher_icons
///   dart run flutter_native_splash:create
void main() {
  test('render brand assets', () async {
    // Bands run edge to edge: the launcher's own mask shapes the stone.
    await _render('icon.png', 1024, (canvas, size) {
      const StrataPainter().paint(canvas, size);
    });
    // Themed icons are one tint, so alternate bands become gaps.
    await _render('icon_monochrome.png', 1024, (canvas, size) {
      _centred(canvas, size, 0.56, (mark) {
        // Turn black bands transparent by using brightness as opacity.
        canvas.saveLayer(
          Offset.zero & mark,
          Paint()
            ..colorFilter = const ColorFilter.matrix([
              0, 0, 0, 0, 255, //
              0, 0, 0, 0, 255,
              0, 0, 0, 0, 255,
              1, 0, 0, 0, 0,
            ]),
        );
        const StrataPainter(
          bands: [
            (_solid, 1.3),
            (_gap, 0.35),
            (_solid, 0.8),
            (_gap, 0.35),
            (_solid, 1.1),
            (_gap, 0.35),
            (_solid, 1.4),
          ],
        ).paint(canvas, mark);
        canvas.restore();
      });
    });
    await _render('splash.png', 512, (canvas, size) {
      _centred(canvas, size, 1, (mark) {
        const StrataPainter().paint(canvas, mark);
      });
    });
    // Android 12 crops the splash icon to a circle two thirds as wide.
    await _render('splash_android12.png', 1152, (canvas, size) {
      _centred(canvas, size, 0.5, (mark) {
        const StrataPainter().paint(canvas, mark);
      });
    });
  });
}

const _solid = Color(0xFFFFFFFF);
const _gap = Color(0xFF000000);

void _centred(
  Canvas canvas,
  Size size,
  double scale,
  void Function(Size mark) draw,
) {
  final mark = size * scale;
  canvas
    ..translate((size.width - mark.width) / 2, (size.height - mark.height) / 2)
    ..clipPath(pebblePath(mark));
  draw(mark);
}

Future<void> _render(
  String name,
  int size,
  void Function(Canvas canvas, Size size) draw,
) async {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder), Size.square(size.toDouble()));
  final image = await recorder.endRecording().toImage(size, size);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  final bytes = data!.buffer.asUint8List();
  File('assets/brand/$name').writeAsBytesSync(bytes);
}
