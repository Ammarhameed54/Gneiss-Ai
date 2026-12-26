import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Decodes any picture the phone can show, turns it upright, shrinks it so its
/// long side is at most [maxEdge] and returns it as PNG.
///
/// The engine reads neither HEIC nor the rotation cameras store beside the
/// picture. Re-encoding also drops hidden data such as the GPS position.
Future<Uint8List> shrinkPhoto(Uint8List bytes, int maxEdge) async {
  final codec = await ui.instantiateImageCodecWithSize(
    await ui.ImmutableBuffer.fromUint8List(bytes),
    getTargetSize: (width, height) {
      final scale = maxEdge / math.max(width, height);
      if (scale >= 1) return const ui.TargetImageSize();
      return ui.TargetImageSize(
        width: math.max(1, (width * scale).round()),
        height: math.max(1, (height * scale).round()),
      );
    },
  );
  try {
    final image = (await codec.getNextFrame()).image;
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return Uint8List.sublistView(data!);
  } finally {
    codec.dispose();
  }
}
