import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Mineral bands from top to bottom, with their relative thickness.
///
/// The rock keeps its own deep colours in both themes, like the app icon.
/// Dark mica only appears as thin seams, so no band melts into a dark screen.
const gneissBands = <(Color, double)>[
  (Color(0xFFD9E0DC), 1.5), // quartz
  (Color(0xFF9B2A47), 0.95), // garnet
  (Color(0xFF14191B), 0.16), // mica
  (Color(0xFFE9A897), 0.7), // feldspar
  (Color(0xFFD9E0DC), 0.32),
  (Color(0xFF2F65AB), 1.15), // kyanite
  (Color(0xFF14191B), 0.16),
  (Color(0xFFD9E0DC), 0.6),
  (Color(0xFFE9A897), 0.28),
  (Color(0xFF9B2A47), 1.7),
];

/// Folded mineral bands: the app's one recurring picture.
///
/// The launcher icon, splash, onboarding, "thinking" mark and image progress
/// are all drawn by this painter.
class StrataPainter extends CustomPainter {
  const StrataPainter({
    this.bands = gneissBands,
    this.fold = 1,
    this.phase = 0,
    this.fill = 1,
  });

  final List<(Color, double)> bands;

  /// 0 is flat sediment, 1 is fully folded rock.
  final double fold;

  /// Slides the fold sideways; one turn is 1.
  final double phase;

  /// How much of the area has been deposited, from the bottom up.
  final double fill;

  static const _tilt = 0.14;

  @override
  void paint(Canvas canvas, Size size) {
    if (fill <= 0 || size.isEmpty) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final total = bands.fold(0.0, (sum, band) => sum + band.$2);
    final amplitude = size.height * 0.15 * fold;
    // Extra height hides the fold's troughs when everything is deposited.
    final margin = amplitude * 1.2 + size.width * _tilt / 2;
    final reach = size.height + 2 * margin;
    final segments = (size.width / 3).round().clamp(48, 140);
    var y = size.height + margin - reach * fill;
    for (final (index, (color, thickness)) in bands.indexed) {
      final path = Path()..moveTo(0, size.height);
      for (var s = 0; s <= segments; s++) {
        final t = s / segments;
        path.lineTo(t * size.width, y + _offset(t, index, size, amplitude));
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
      y += reach * thickness / total;
    }
    canvas.restore();
  }

  double _offset(double t, int band, Size size, double amplitude) {
    // Deeper bands fold a little later, as in real rock.
    final angle = 2 * math.pi * (t * 0.95 + phase + 0.08 - band * 0.022);
    return amplitude * (math.sin(angle) + 0.22 * math.sin(2 * angle + 1.1)) -
        (t - 0.5) * size.width * _tilt;
  }

  @override
  bool shouldRepaint(StrataPainter old) =>
      old.fold != fold ||
      old.phase != phase ||
      old.fill != fill ||
      old.bands != bands;
}

/// A smooth, slightly uneven river stone.
Path pebblePath(Size size) {
  final w = size.width, h = size.height;
  return Path()
    ..moveTo(w * 0.50, h * 0.04)
    ..cubicTo(w * 0.80, h * 0.02, w * 0.99, h * 0.24, w * 0.97, h * 0.53)
    ..cubicTo(w * 0.95, h * 0.83, w * 0.73, h * 0.98, w * 0.45, h * 0.96)
    ..cubicTo(w * 0.17, h * 0.94, w * 0.01, h * 0.75, w * 0.03, h * 0.47)
    ..cubicTo(w * 0.05, h * 0.20, w * 0.23, h * 0.06, w * 0.50, h * 0.04)
    ..close();
}

/// Flat layers that fold into rock once, then rest.
class FoldingStrata extends StatelessWidget {
  const FoldingStrata({super.key});

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: still ? 1 : 0, end: 1),
        duration: const Duration(milliseconds: 2400),
        curve: Curves.easeInOutCubic,
        builder: (_, t, _) => CustomPaint(
          size: Size.infinite,
          painter: StrataPainter(fold: t, phase: 0.12 * t),
        ),
      ),
    );
  }
}

/// Layers settle from the bottom up as [progress] goes from 0 to 1.
class DepositingStrata extends StatelessWidget {
  const DepositingStrata({
    super.key,
    required this.progress,
    this.bands = gneissBands,
  });

  final double progress;
  final List<(Color, double)> bands;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: progress.clamp(0, 1)),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (_, value, _) => CustomPaint(
          size: Size.infinite,
          painter: StrataPainter(
            bands: bands,
            fill: value,
            fold: 0.35 + 0.65 * value,
            phase: 0.3,
          ),
        ),
      ),
    );
  }
}
