import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/design/strata.dart';

class FoldNavItem {
  const FoldNavItem(this.icon, this.selectedIcon, this.label, this.accent);
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final Color accent;
}

/// A tab bar with one polished stone lying under its edge.
///
/// The stone rolls to the selected tab and takes that tab's colour, and the
/// edge of the bar folds over it. The fold rises above the bar's own box, so
/// pages reach the flat edge and pass under it.
class FoldNavBar extends StatelessWidget {
  const FoldNavBar({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
  });

  final List<FoldNavItem> items;
  final int selected;
  final ValueChanged<int> onSelected;

  /// How far the fold covers the page above. Anything fixed to the bottom of
  /// a page needs this much more room.
  static const foldHeight = 14.0;

  static const _height = 62.0;
  static const _stone = Size(60, 38);
  static const _stoneCentre = 15.0;
  static const _labelTop = 37.0;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: selected.toDouble()),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 420),
        curve: Curves.easeInOutCubic,
        builder: (context, position, _) => CustomPaint(
          painter: _FoldPainter(
            position: position,
            accents: [for (final item in items) item.accent],
            body: colors.surfaceContainer,
          ),
          // Ink is drawn on the nearest Material, which must be above the bar.
          child: Material(
            type: MaterialType.transparency,
            child: SafeArea(
              top: false,
              child: SizedBox(
                height: _height,
                child: Row(
                  children: [
                    for (final (index, item) in items.indexed)
                      Expanded(
                        child: _Tab(
                          item,
                          lift: math.max(0, 1 - (position - index).abs()),
                          selected: index == selected,
                          onTap: () {
                            if (index != selected) {
                              HapticFeedback.selectionClick();
                            }
                            onSelected(index);
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Black or white, whichever is easier to see on [background].
Color _readableOn(Color background) => background.computeLuminance() > 0.2
    ? const Color(0xFF14191B)
    : Colors.white;

class _Tab extends StatelessWidget {
  const _Tab(
    this.item, {
    required this.lift,
    required this.selected,
    required this.onTap,
  });

  static const _iconSize = 24.0;

  final FoldNavItem item;

  /// 1 while the stone is under this tab, 0 when it is a tab or more away.
  final double lift;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // The icon changes colour only once the stone is really behind it.
    final covered = const Interval(0.5, 0.8).transform(lift);
    return Semantics(
      selected: selected,
      button: true,
      child: InkResponse(
        onTap: onTap,
        radius: 40,
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            Positioned(
              top: FoldNavBar._stoneCentre - _iconSize / 2 + 3 * (1 - lift),
              child: Icon(
                selected ? item.selectedIcon : item.icon,
                size: _iconSize,
                color: Color.lerp(
                  colors.onSurfaceVariant,
                  _readableOn(item.accent),
                  covered,
                ),
              ),
            ),
            Positioned(
              top: FoldNavBar._labelTop,
              child: Text(
                item.label,
                style: TextStyle(
                  color: Color.lerp(
                    colors.onSurfaceVariant,
                    colors.onSurface,
                    lift,
                  ),
                  fontSize: 12,
                  height: 1.2,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FoldPainter extends CustomPainter {
  const _FoldPainter({
    required this.position,
    required this.accents,
    required this.body,
  });

  final double position;
  final List<Color> accents;
  final Color body;

  @override
  void paint(Canvas canvas, Size size) {
    final tab = size.width / accents.length;
    final centre = tab * (position + 0.5);
    final between = position - position.floor();
    final accent = Color.lerp(
      accents[position.floor()],
      accents[position.ceil()],
      between,
    )!;

    // The coloured seam opens over the crest and closes on the flat.
    final reach = math.min(tab * 0.46, 52.0);
    const segments = 96;
    List<Offset> edge(double rise) => [
      for (var i = 0; i <= segments; i++)
        Offset(
          size.width * i / segments,
          -FoldNavBar.foldHeight *
              rise *
              math.exp(
                -math.pow((size.width * i / segments - centre) / reach, 2),
              ),
        ),
    ];
    final surface = edge(0.74);
    canvas
      ..drawPath(
        Path()..addPolygon([
          ...surface,
          size.bottomRight(Offset.zero),
          size.bottomLeft(Offset.zero),
        ], true),
        Paint()..color = body,
      )
      ..drawPath(
        Path()..addPolygon([...edge(1), ...surface.reversed], true),
        Paint()..color = accent,
      );

    // The stone stretches a little while it travels.
    final stretch = math.sin(math.pi * between);
    final stone = Size(
      FoldNavBar._stone.width + 14 * stretch,
      FoldNavBar._stone.height - 4 * stretch,
    );
    final vein = Color.lerp(
      accent,
      _readableOn(accent) == Colors.white ? Colors.black : Colors.white,
      0.16,
    )!;
    canvas
      ..save()
      ..translate(
        centre - stone.width / 2,
        FoldNavBar._stoneCentre - stone.height / 2,
      )
      ..clipPath(pebblePath(stone));
    StrataPainter(
      bands: [
        (accent, 1.5),
        (vein, 0.22),
        (accent, 0.9),
        (vein, 0.55),
        (accent, 1.6),
      ],
      phase: position * 0.5,
    ).paint(canvas, stone);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FoldPainter old) =>
      old.position != position || old.body != body;
}
