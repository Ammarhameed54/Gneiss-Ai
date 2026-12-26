import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai/model_catalog.dart';
import '../../core/design/stone.dart';
import '../../core/design/strata.dart';
import '../../core/design/theme.dart';
import '../../core/providers.dart';
import '../fold_nav_bar.dart';
import '../gallery/image_actions.dart';
import '../widgets.dart';
import 'image_studio_controller.dart';

class ImageStudioScreen extends ConsumerStatefulWidget {
  const ImageStudioScreen({super.key});

  @override
  ConsumerState<ImageStudioScreen> createState() => _ImageStudioScreenState();
}

class _ImageStudioScreenState extends ConsumerState<ImageStudioScreen> {
  final _prompt = TextEditingController();
  final _negative = TextEditingController();
  final _seed = TextEditingController();
  final _scroll = ScrollController();
  bool _autoEnhance = false;

  @override
  void initState() {
    super.initState();
    _syncFields(ref.read(imageStudioProvider));
  }

  @override
  void dispose() {
    _prompt.dispose();
    _negative.dispose();
    _seed.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Mirrors changes made elsewhere: enhancer, chat hand-off, gallery reuse.
  void _syncFields(StudioState state) {
    if (_prompt.text != state.prompt) _prompt.text = state.prompt;
    if (_negative.text != state.negative) _negative.text = state.negative;
    final seed = state.seed?.toString() ?? '';
    if (_seed.text != seed) _seed.text = seed;
  }

  Future<void> _generate() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (!await confirmBattery(context, ref)) return;
    // Bring the forming picture into view.
    if (_scroll.hasClients) {
      unawaited(
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        ),
      );
    }
    await ref
        .read(imageStudioProvider.notifier)
        .generate(enhanceFirst: _autoEnhance);
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(canMakeImagesProvider)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Image Studio')),
        body: const EmptyState(
          title: "This phone can't make images",
          message:
              'The image engine needs a newer processor. Chat works '
              'normally.',
        ),
      );
    }
    ref.listen(imageStudioProvider, (_, next) => _syncFields(next));
    final state = ref.watch(imageStudioProvider);
    final controller = ref.read(imageStudioProvider.notifier);
    final active = ref
        .watch(installedModelsProvider)
        .value
        ?.where((m) => m.type == ModelType.diffusion.name && m.isActive)
        .firstOrNull;
    final model = active == null ? null : catalogModelById(active.id);
    final maxSteps = model?.maxSteps ?? 30;
    final steps = (state.steps ?? model?.defaultSteps ?? 20).clamp(1, maxSteps);
    final cfg = state.cfgScale ?? model?.defaultCfg ?? 7;
    final result = state.result;

    return Scaffold(
      appBar: AppBar(title: const Text('Image Studio')),
      body: ListView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          _StudioCanvas(state),
          if (result != null && !state.isBusy)
            ImageActions(result)
          else
            const SizedBox(height: 16),
          TextField(
            controller: _prompt,
            enabled: !state.isBusy,
            minLines: 3,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            onChanged: controller.setPrompt,
            decoration: const InputDecoration(
              hintText: 'Describe an image, like “a lighthouse in fog”',
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: state.isBusy ? null : controller.enhance,
              icon: const Icon(Icons.auto_awesome),
              label: const Text('Enhance with LLM'),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Always enhance before generating'),
            value: _autoEnhance,
            onChanged: state.isBusy
                ? null
                : (value) => setState(() => _autoEnhance = value),
          ),
          Row(
            children: [
              for (final MapEntry(key: label, value: size)
                  in imageSizes.entries)
                Expanded(
                  child: _FrameChoice(
                    label: label,
                    size: size,
                    selected: state.size == size,
                    onTap: state.isBusy ? null : () => controller.setSize(size),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Steps: $steps'),
          Slider(
            activeColor: Minerals.of(context).garnet,
            value: steps.toDouble(),
            min: 1,
            max: maxSteps.toDouble(),
            divisions: maxSteps - 1,
            onChanged: state.isBusy
                ? null
                : (value) => controller.setSteps(value.round()),
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Advanced'),
            childrenPadding: const EdgeInsets.only(top: 8, bottom: 8),
            children: [
              TextField(
                controller: _negative,
                enabled: !state.isBusy,
                minLines: 1,
                maxLines: 3,
                onChanged: controller.setNegative,
                decoration: InputDecoration(
                  labelText: 'Avoid (negative prompt)',
                  helperText: cfg <= 1
                      ? 'Has no effect while guidance is 1.'
                      : null,
                ),
              ),
              const SizedBox(height: 16),
              Text('Guidance (CFG): ${cfg.toStringAsFixed(1)}'),
              Slider(
                activeColor: Minerals.of(context).garnet,
                value: cfg.clamp(1, 15).toDouble(),
                min: 1,
                max: 15,
                divisions: 28,
                onChanged: state.isBusy ? null : controller.setCfg,
              ),
              TextField(
                controller: _seed,
                enabled: !state.isBusy,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(9),
                ],
                onChanged: (value) => controller.setSeed(int.tryParse(value)),
                decoration: InputDecoration(
                  hintText: 'Random seed',
                  helperText:
                      'The same seed always gives the same stone, '
                      'and the same picture for the same settings.',
                  helperMaxLines: 2,
                  prefixIcon: Padding(
                    padding: const EdgeInsets.all(8),
                    child: state.seed == null
                        ? const Icon(Icons.shuffle)
                        : Pebble(size: 32, seed: state.seed),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: _GenerateBar(state, onGenerate: _generate),
    );
  }
}

/// An image size drawn as a small frame of that shape.
class _FrameChoice extends StatelessWidget {
  const _FrameChoice({
    required this.label,
    required this.size,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final (int, int) size;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final garnet = Minerals.of(context).garnet;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              SizedBox(
                height: 52,
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: size.$1 / 10,
                    height: size.$2 / 10,
                    decoration: BoxDecoration(
                      color: selected ? garnet : null,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: selected
                            ? garnet
                            : theme.colorScheme.onSurfaceVariant,
                        width: 2,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(label, style: const TextStyle(fontSize: 13)),
              Text('${size.$1}×${size.$2}', style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

/// Stays above the tabs, so Generate and Cancel are always in reach.
class _GenerateBar extends ConsumerWidget {
  const _GenerateBar(this.state, {required this.onGenerate});
  final StudioState state;
  final VoidCallback onGenerate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final garnet = Minerals.of(context).garnet;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        16,
        12,
        16,
        12 + FoldNavBar.foldHeight,
      ),
      // Marks where the settings scroll out of sight.
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (state.error case final error?) ErrorBanner(error),
          if (state.isBusy)
            SizedBox(
              height: 56,
              child: Row(
                children: [
                  Pebble(size: 36, seed: state.runSeed, active: true),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(state.status),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: state.progress,
                          color: garnet,
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: ref.read(imageStudioProvider.notifier).cancel,
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            )
          else
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: garnet,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(56),
              ),
              onPressed: onGenerate,
              icon: const Icon(Icons.brush),
              label: const Text('Generate Image'),
            ),
        ],
      ),
    );
  }
}

/// The picture's frame. Rock settles into it while the image is being made.
class _StudioCanvas extends ConsumerWidget {
  const _StudioCanvas(this.state);
  final StudioState state;

  /// Loading and prompt work come before the first measurable step.
  double get _progress => switch (state.phase) {
    StudioPhase.idle => 0,
    StudioPhase.enhancing => 0.12,
    StudioPhase.loading => 0.25,
    StudioPhase.rendering => 0.35 + 0.6 * (state.progress ?? 0),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final result = state.result;
    final (width, height) = result == null
        ? state.size
        : (result.width, result.height);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.34,
        ),
        child: AspectRatio(
          aspectRatio: width / height,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: ColoredBox(
              color: theme.colorScheme.surfaceContainerHighest,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 600),
                child: result != null
                    ? Image.file(
                        File(
                          ref.watch(pathsProvider).imagePath(result.imagePath),
                        ),
                        key: ValueKey(result.id),
                        fit: BoxFit.cover,
                        semanticLabel: result.prompt,
                      )
                    : state.isBusy
                    ? DepositingStrata(
                        progress: _progress,
                        bands: switch (state.runSeed) {
                          null => gneissBands,
                          final seed => Stone.fromSeed(seed).bands,
                        },
                      )
                    : Stack(
                        fit: StackFit.expand,
                        children: [
                          // The first sediment, waiting for more.
                          DepositingStrata(
                            progress: 0.22,
                            bands: switch (state.seed) {
                              null => gneissBands,
                              final seed => Stone.fromSeed(seed).bands,
                            },
                          ),
                          Align(
                            alignment: const Alignment(0, -0.35),
                            child: Text(
                              'Your image forms here',
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: Minerals.of(context).muted,
                              ),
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
