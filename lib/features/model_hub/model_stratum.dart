import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai/model_catalog.dart';
import '../../core/db/database.dart';
import '../../core/providers.dart';
import '../../core/utils/device_profile.dart';
import '../image_studio/image_studio_controller.dart';
import '../widgets.dart';
import 'model_hub_controller.dart';

/// Solid colours of installed layers, darker with depth. White text stays
/// readable on all of them.
const _textShades = [
  Color(0xFF3A70B6),
  Color(0xFF2F62A4),
  Color(0xFF26528C),
  Color(0xFF1D4172),
  Color(0xFF17355E),
  Color(0xFF122A4B),
];
const _imageShades = [Color(0xFFA93552), Color(0xFF8E2842), Color(0xFF701C33)];

Color _solid(CatalogModel model) {
  final siblings = modelCatalog.where((m) => m.type == model.type).toList();
  final shades = model.type == ModelType.llm ? _textShades : _imageShades;
  return shades[siblings.indexOf(model) % shades.length];
}

/// How far each layer's surface is shifted from the one above it.
const _waveShift = 0.37;

/// How much of a layer has downloaded, from 0 to 1, and its colour.
typedef LayerFill = (double, Color);

/// Models drawn as layers of ground, one under the other.
///
/// A layer is pale until its model is on the phone, fills from the left while
/// it downloads, and is thicker for a bigger file.
class ModelCrossSection extends ConsumerWidget {
  const ModelCrossSection({
    super.key,
    required this.models,
    this.recommended = const {},
    this.open = false,
  });

  final List<CatalogModel> models;
  final Set<String> recommended;

  /// Whether layers start with their details showing.
  final bool open;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ground = theme.scaffoldBackgroundColor;
    final depth = theme.brightness == Brightness.dark ? 0.42 : 0.26;
    final installed = {
      for (final model in ref.watch(installedModelsProvider).value ?? const [])
        model.id: model,
    };
    Color colorOf(CatalogModel model) => installed.containsKey(model.id)
        ? _solid(model)
        : Color.alphaBlend(
            // Alternating strength keeps neighbouring empty layers apart.
            _solid(model).withValues(
              alpha: models.indexOf(model).isEven ? depth : depth * 0.6,
            ),
            ground,
          );
    final downloads = ref.watch(modelHubProvider);
    LayerFill? fillOf(CatalogModel model) => switch (downloads[model.id]) {
      null => null,
      final status => (
        status.received / model.downloadBytes,
        Color.alphaBlend(_solid(model).withValues(alpha: 0.62), ground),
      ),
    };
    return Column(
      children: [
        for (final (index, model) in models.indexed)
          ModelStratum(
            key: ValueKey(model.id),
            model,
            installed: installed[model.id],
            recommended: recommended.contains(model.id),
            initiallyOpen: open,
            color: colorOf(model),
            fill: fillOf(model),
            above: index == 0 ? Colors.transparent : colorOf(models[index - 1]),
            aboveFill: index == 0 ? null : fillOf(models[index - 1]),
            wave: index * _waveShift,
          ),
        if (models.isNotEmpty)
          CustomPaint(
            size: const Size(double.infinity, 34),
            painter: _StratumPainter(
              above: colorOf(models.last),
              aboveFill: fillOf(models.last),
              color: ground,
              wave: models.length * _waveShift,
            ),
          ),
      ],
    );
  }
}

class ModelStratum extends ConsumerStatefulWidget {
  const ModelStratum(
    this.model, {
    super.key,
    required this.installed,
    required this.recommended,
    required this.initiallyOpen,
    required this.color,
    required this.fill,
    required this.above,
    required this.aboveFill,
    required this.wave,
  });

  final CatalogModel model;
  final InstalledModel? installed;
  final bool recommended;
  final bool initiallyOpen;
  final Color color;
  final LayerFill? fill;
  final Color above;
  final LayerFill? aboveFill;
  final double wave;

  @override
  ConsumerState<ModelStratum> createState() => _ModelStratumState();
}

class _ModelStratumState extends ConsumerState<ModelStratum> {
  late bool _open = widget.initiallyOpen;

  CatalogModel get model => widget.model;
  ModelHubController get _hub => ref.read(modelHubProvider.notifier);

  Future<void> _download() async {
    if (!await ref.read(unmeteredProvider)()) {
      if (!mounted) return;
      final accepted = await confirm(
        context,
        title: 'Not on Wi-Fi',
        message:
            '${model.name} is ${formatBytes(model.downloadBytes)}. Downloading it '
            'now may use mobile data.',
        action: 'Download anyway',
      );
      if (!accepted) return;
    }
    await _hub.download(model);
  }

  Future<void> _delete(InstalledModel installed) async {
    final accepted = await confirm(
      context,
      title: 'Delete ${model.name}?',
      message:
          'This frees ${formatBytes(installed.sizeBytes)}. You can download '
          'it again later.',
      action: 'Delete',
    );
    if (accepted) await _hub.delete(installed);
  }

  void _use(InstalledModel installed) {
    _hub.activate(installed);
    if (model.type == ModelType.diffusion) {
      ref.read(imageStudioProvider.notifier).resetSampling();
    }
  }

  String _statusLine(DownloadStatus? status, String? obstacle) {
    final kind = switch (model.type) {
      ModelType.llm when model.photoReader != null => 'Chat and photos',
      ModelType.llm => 'Chat',
      ModelType.diffusion => 'Images',
    };
    final size = formatBytes(model.downloadBytes);
    if (status == null) {
      return obstacle == null ? '$kind, $size' : '$kind, $size. $obstacle';
    }
    final percent = (100 * status.received / model.downloadBytes).floor();
    final speed = status.bytesPerSecond;
    final eta = status.eta(model.downloadBytes);
    return switch (status.phase) {
      DownloadPhase.verifying => 'Checking the file',
      DownloadPhase.paused => 'Paused at $percent% of $size',
      DownloadPhase.failed => 'Stopped at $percent% of $size',
      DownloadPhase.downloading => [
        '$percent% of $size',
        if (speed != null) '${formatBytes(speed.round())}/s',
        if (eta != null) '${formatDuration(eta)} left',
      ].join(', '),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final installed = widget.installed;
    final status = ref.watch(modelHubProvider.select((s) => s[model.id]));
    final device = ref.watch(deviceProfileProvider).value;
    final obstacle = device?.obstacleTo(model);
    final ink = installed == null ? theme.colorScheme.onSurface : Colors.white;
    final solid = _solid(model);

    final button = FilledButton.styleFrom(
      backgroundColor: installed == null
          ? (model.type == ModelType.llm ? _textShades : _imageShades).first
          : Colors.white,
      foregroundColor: installed == null ? Colors.white : solid,
    );
    final quiet = TextButton.styleFrom(foregroundColor: ink);

    final Widget action;
    if (installed != null) {
      action = obstacle != null
          ? const SizedBox()
          : installed.isActive
          ? Text(
              'In use',
              style: TextStyle(color: ink, fontWeight: FontWeight.w700),
            )
          : FilledButton(
              style: button,
              onPressed: () => _use(installed),
              child: const Text('Use'),
            );
    } else if (status == null) {
      action = FilledButton(
        style: button,
        onPressed: obstacle == null ? _download : null,
        child: const Text('Download'),
      );
    } else if (status.phase == DownloadPhase.downloading) {
      action = FilledButton(
        style: button,
        onPressed: () => _hub.pause(model),
        child: const Text('Pause'),
      );
    } else if (status.phase == DownloadPhase.verifying) {
      action = SizedBox.square(
        dimension: 24,
        child: CircularProgressIndicator(strokeWidth: 3, color: solid),
      );
    } else {
      action = FilledButton(
        style: button,
        onPressed: _download,
        child: const Text('Resume'),
      );
    }

    return CustomPaint(
      painter: _StratumPainter(
        above: widget.above,
        aboveFill: widget.aboveFill,
        color: widget.color,
        fill: widget.fill,
        wave: widget.wave,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => setState(() => _open = !_open),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: 96 + 30 * model.downloadBytes / 1e9,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 38, 16, 16),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: ink),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                model.name,
                                style: theme.textTheme.titleLarge?.copyWith(
                                  color: ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(_statusLine(status, obstacle)),
                              if (widget.recommended && installed == null)
                                const Text(
                                  'Best fit for this phone',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        action,
                      ],
                    ),
                    if (status?.error case final error?) ErrorBanner(error),
                    AnimatedSize(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: !_open
                          ? const SizedBox(width: double.infinity)
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 12),
                                Text(model.description),
                                const SizedBox(height: 4),
                                Text('${model.quantization}, ${model.license}'),
                                if (installed != null)
                                  TextButton(
                                    style: quiet,
                                    onPressed: () => _delete(installed),
                                    child: const Text('Delete from phone'),
                                  )
                                else if (status != null && !status.isRunning)
                                  TextButton(
                                    style: quiet,
                                    onPressed: () => _hub.discard(model),
                                    child: const Text('Discard download'),
                                  ),
                              ],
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

class _StratumPainter extends CustomPainter {
  const _StratumPainter({
    required this.above,
    required this.aboveFill,
    required this.color,
    this.fill,
    required this.wave,
  });

  final Color above;
  final LayerFill? aboveFill;
  final Color color;
  final LayerFill? fill;
  final double wave;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawColor(above, BlendMode.srcOver);
    if (aboveFill case (final amount, final color)) {
      // Carries on from where the front left the bottom of the layer above.
      final edge = size.width * amount + _bulge(1, wave - _waveShift);
      canvas.drawRect(
        Rect.fromLTRB(0, 0, edge, size.height),
        Paint()..color = color,
      );
    }
    canvas.restore();

    final layer = Path()..moveTo(0, size.height + 1);
    for (var i = 0; i <= 60; i++) {
      final t = i / 60;
      final angle = 2 * math.pi * (t * 0.9 + wave);
      final y = 17 + 12 * math.sin(angle) + 4 * math.sin(2 * angle + 1);
      layer.lineTo(t * size.width, y);
    }
    layer
      ..lineTo(size.width, size.height + 1)
      ..close();
    canvas.drawPath(layer, Paint()..color = color);

    if (fill case (final amount, final color)) {
      final front = Path()..moveTo(0, 0);
      for (var i = 0; i <= 20; i++) {
        final t = i / 20;
        front.lineTo(size.width * amount + _bulge(t, wave), t * size.height);
      }
      front
        ..lineTo(0, size.height)
        ..close();
      canvas
        ..save()
        ..clipPath(layer)
        ..drawPath(front, Paint()..color = color)
        ..restore();
    }
  }

  static double _bulge(double t, double wave) =>
      6 * math.sin(2 * math.pi * (t + wave));

  @override
  bool shouldRepaint(_StratumPainter old) =>
      old.above != above ||
      old.aboveFill != aboveFill ||
      old.color != color ||
      old.fill != fill;
}
