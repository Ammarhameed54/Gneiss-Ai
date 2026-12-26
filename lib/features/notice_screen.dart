import 'package:material_ui/material_ui.dart';

import '../core/design/stone.dart';

/// Says what the AI must not be trusted with. Everyone accepts it once before
/// the first chat; without [onAccept] it is there to be read again.
class NoticeScreen extends StatelessWidget {
  const NoticeScreen({super.key, this.onAccept});
  final VoidCallback? onAccept;

  static const _limits = [
    (Icons.medical_services_outlined, 'Health, symptoms, medicines or doses'),
    (Icons.balance, 'Legal or money decisions'),
    (Icons.eco_outlined, 'Whether a plant, food or pill is safe'),
    (Icons.emergency_outlined, 'Emergencies. Call your local emergency number'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: onAccept == null ? AppBar() : null,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _FaultedStone(size: 132),
              const SizedBox(height: 24),
              Text('AI gets things wrong', style: theme.textTheme.displaySmall),
              const SizedBox(height: 12),
              Text(
                'This app runs a small AI model. It can make things up or '
                'misread a photo and still sound sure. Check anything '
                'important with someone qualified.',
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: 24),
              Text('Never rely on it for', style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              for (final (icon, text) in _limits)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Icon(icon, color: theme.colorScheme.secondary),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(text, style: theme.textTheme.bodyLarge),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: onAccept == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                child: FilledButton(
                  onPressed: onAccept,
                  child: const Text('I understand'),
                ),
              ),
            ),
    );
  }
}

/// The app's stone, cracked by a fault: its two halves slip out of line.
class _FaultedStone extends StatelessWidget {
  const _FaultedStone({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: still ? 1 : 0, end: 1),
        duration: const Duration(milliseconds: 1100),
        curve: Curves.easeInOutBack,
        builder: (_, slip, _) =>
            CustomPaint(size: Size.square(size), painter: _FaultPainter(slip)),
      ),
    );
  }
}

class _FaultPainter extends CustomPainter {
  const _FaultPainter(this.slip);

  /// 0 is whole, 1 is fully broken.
  final double slip;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    // The crack leans, and runs past the stone so both halves stay complete.
    final top = Offset(w * 0.78, -h), bottom = Offset(w * 0.27, h * 2);
    for (final side in const [-1.0, 1.0]) {
      final half = Path()
        ..moveTo(top.dx, top.dy)
        ..lineTo(bottom.dx, bottom.dy)
        ..lineTo(side < 0 ? -w : w * 2, h * 2)
        ..lineTo(side < 0 ? -w : w * 2, -h)
        ..close();
      canvas
        ..save()
        ..translate(side * w * 0.018 * slip, side * h * 0.065 * slip)
        ..clipPath(half);
      Stone.brand.paint(canvas, size);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_FaultPainter old) => old.slip != slip;
}
