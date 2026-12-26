import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'strata.dart';

const _quartz = Color(0xFFD9E0DC);
const _mica = Color(0xFF14191B);
const _minerals = [
  Color(0xFF9B2A47), // garnet
  Color(0xFF2F65AB), // kyanite
  Color(0xFFE9A897), // feldspar
  Color(0xFF3F7A66), // epidote
  Color(0xFFD9A244), // ochre
  Color(0xFF6B5B95), // amethyst
];

/// The look of one particular stone. The same seed always gives the same one,
/// so a chat or an image seed can be recognised by sight.
class Stone {
  const Stone._(this.bands, this.phase, this.fold, this.turn, this._radii);

  factory Stone.fromSeed(int seed) {
    final dice = _Dice(seed);
    final colors = [..._minerals];
    for (var i = colors.length - 1; i > 0; i--) {
      final j = dice.below(i + 1);
      final swap = colors[i];
      colors[i] = colors[j];
      colors[j] = swap;
    }
    final bands = <(Color, double)>[(colors[0], 1 + dice.next())];
    for (var i = 1; i <= 4; i++) {
      // Pale or dark seams keep neighbouring colours apart.
      bands
        ..add((dice.next() < 0.65 ? _quartz : _mica, 0.12 + 0.5 * dice.next()))
        ..add((colors[i % 3], 0.4 + 0.9 * dice.next()));
    }
    return Stone._(
      bands,
      dice.next(),
      0.45 + 0.75 * dice.next(),
      (dice.next() - 0.5) * 1.6,
      [for (var i = 0; i < 7; i++) 0.8 + 0.2 * dice.next()],
    );
  }

  /// The app's own mark, as on the launcher icon.
  static const brand = Stone._(gneissBands, 0, 1, 0, []);

  final List<(Color, double)> bands;
  final double phase;
  final double fold;
  final double turn;
  final List<double> _radii;

  Path outline(Size size) {
    if (_radii.isEmpty) return pebblePath(size);
    final centre = size.center(Offset.zero);
    final count = _radii.length;
    Offset point(int i) {
      final angle = 2 * math.pi * (i % count) / count;
      final radius = size.shortestSide / 2 * _radii[i % count];
      return centre + Offset.fromDirection(angle, radius);
    }

    // A closed Catmull-Rom curve: smooth through every point.
    final path = Path()..moveTo(point(0).dx, point(0).dy);
    for (var i = 0; i < count; i++) {
      final from = point(i), to = point(i + 1);
      final a = from + (to - point(i + count - 1)) / 5;
      final b = to - (point(i + 2) - from) / 5;
      path.cubicTo(a.dx, a.dy, b.dx, b.dy, to.dx, to.dy);
    }
    return path..close();
  }

  void paint(Canvas canvas, Size size, {double shift = 0}) {
    final centre = size.center(Offset.zero);
    canvas
      ..save()
      ..clipPath(outline(size))
      ..translate(centre.dx, centre.dy)
      ..rotate(turn)
      // Rotated bands must still reach every corner.
      ..scale(turn == 0 ? 1 : 1.35)
      ..translate(-centre.dx, -centre.dy);
    StrataPainter(
      bands: bands,
      fold: fold,
      phase: phase + shift,
    ).paint(canvas, size);
    canvas.restore();
  }
}

/// Draws a [Stone]. While [active], its bands keep folding.
class Pebble extends StatefulWidget {
  const Pebble({super.key, this.size = 72, this.seed, this.active = false});
  final double size;

  /// Null draws the app's own mark.
  final int? seed;
  final bool active;

  @override
  State<Pebble> createState() => _PebbleState();
}

class _PebbleState extends State<Pebble> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  late Stone _stone = _read();

  Stone _read() => switch (widget.seed) {
    null => Stone.brand,
    final seed => Stone.fromSeed(seed),
  };

  void _sync() {
    final animate = widget.active && !MediaQuery.disableAnimationsOf(context);
    if (animate == _controller.isAnimating) return;
    animate ? _controller.repeat() : _controller.stop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(Pebble old) {
    super.didUpdateWidget(old);
    if (old.seed != widget.seed) _stone = _read();
    _sync();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _StonePainter(_stone, _controller),
      ),
    ),
  );
}

class _StonePainter extends CustomPainter {
  _StonePainter(this.stone, this.shift) : super(repaint: shift);
  final Stone stone;
  final Animation<double> shift;

  @override
  void paint(Canvas canvas, Size size) =>
      stone.paint(canvas, size, shift: shift.value);

  @override
  bool shouldRepaint(_StonePainter old) => old.stone != stone;
}

/// A small fixed random generator. Dart's own may change between versions,
/// which would silently give everyone's chats new stones.
class _Dice {
  _Dice(int seed) : _state = (seed ^ 0x9E3779B9) & _mask;

  static const _mask = 0xFFFFFFFF;
  int _state;

  double next() {
    _state = (_state + 0x6D2B79F5) & _mask;
    var t = _state;
    t = ((t ^ (t >> 15)) * (t | 1)) & _mask;
    t ^= (t + (((t ^ (t >> 7)) * (t | 61)) & _mask)) & _mask;
    return ((t ^ (t >> 14)) & _mask) / 0x100000000;
  }

  int below(int limit) => (next() * limit).floor();
}
