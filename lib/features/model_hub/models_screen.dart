import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai/memory_orchestrator.dart';
import '../../core/ai/model_catalog.dart';
import '../../core/design/theme.dart';
import '../../core/providers.dart';
import '../../core/utils/device_profile.dart';
import '../chat/chat_controller.dart';
import '../image_studio/image_studio_controller.dart';
import '../notice_screen.dart';
import 'model_stratum.dart';

class ModelsScreen extends ConsumerWidget {
  const ModelsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final device = ref.watch(deviceProfileProvider).value;
    return Scaffold(
      // Clips the list below the status bar, so nothing scrolls under the clock.
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Models', style: text.displaySmall),
                  const SizedBox(height: 8),
                  Text(
                    'Blue layers chat, and some of them can look at photos. '
                    'Red layers make images. A layer fills in once it is on '
                    'your phone.',
                    style: text.bodyLarge,
                  ),
                  const SizedBox(height: 20),
                  const _StorageBar(),
                  const _MemoryCard(),
                ],
              ),
            ),
            ModelCrossSection(
              models: modelCatalog,
              recommended: {
                if (device != null)
                  for (final type in ModelType.values)
                    if (device.recommended(type) case final model
                        when device.obstacleTo(model) == null)
                      model.id,
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 12),
                    child: Text('Chat settings', style: text.titleLarge),
                  ),
                  const _ChatSettings(),
                  const SizedBox(height: 12),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      title: const Text('What not to use AI for'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const NoticeScreen(),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The phone's storage as a drilled core: one band per model.
class _StorageBar extends ConsumerWidget {
  const _StorageBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final minerals = Minerals.of(context);
    final models = ref.watch(installedModelsProvider).value ?? const [];
    final free = ref.watch(deviceProfileProvider).value?.freeDiskBytes ?? 0;
    final used = models.fold(0, (sum, model) => sum + model.sizeBytes);
    // Expanded needs whole numbers; megabytes keep them small.
    int flex(int bytes) => (bytes ~/ 1000000).clamp(1, 1 << 30);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: SizedBox(
            height: 18,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final model in models)
                  Expanded(
                    flex: flex(model.sizeBytes),
                    child: Container(
                      margin: const EdgeInsets.only(right: 2),
                      color: model.type == ModelType.llm.name
                          ? minerals.kyanite
                          : minerals.garnet,
                    ),
                  ),
                Expanded(
                  flex: flex(free),
                  child: ColoredBox(
                    color: theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Models use ${formatBytes(used)}. ${formatBytes(free)} is free.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _MemoryCard extends ConsumerWidget {
  const _MemoryCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final active = ref.watch(activeEngineProvider).value ?? ActiveEngine.none;
    final busy =
        ref.watch(chatProvider.select((s) => s.isBusy)) ||
        ref.watch(imageStudioProvider.select((s) => s.isBusy));
    final (label, color) = switch (active) {
      ActiveEngine.none => ('Memory is clear', null),
      ActiveEngine.llm => ('Text model in memory', Minerals.light.kyanite),
      ActiveEngine.diffusion => (
        'Image model in memory',
        Minerals.light.garnet,
      ),
    };
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color ?? theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(
          color: color == null ? theme.colorScheme.onSurface : Colors.white,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.textTheme.titleMedium?.copyWith(
                color: color == null ? null : Colors.white,
              ),
            ),
            const SizedBox(height: 4),
            const Text('Phones have room for one model at a time.'),
            const SizedBox(height: 12),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF14191B),
              ),
              onPressed: active == ActiveEngine.none || busy
                  ? null
                  : () => ref.read(orchestratorProvider).unloadAll(),
              child: const Text('Unload All Models'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tokens as words people can picture. A token is about three quarters of an
/// English word.
String _aboutWords(double tokens) {
  final words = (tokens * 0.75 / 100).round() * 100;
  final rest = '${words % 1000}'.padLeft(3, '0');
  return words < 1000
      ? 'about $words words'
      : 'about ${words ~/ 1000},$rest words';
}

class _ChatSettings extends ConsumerWidget {
  const _ChatSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final llm = settings.llm;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          children: [
            _SliderTile(
              label: 'Memory',
              explanation:
                  'How much of a chat the AI can remember. '
                  'More can make it slower.',
              value: llm.contextSize.toDouble(),
              min: 1024,
              max: 8192,
              divisions: 7,
              format: _aboutWords,
              onChanged: (v) => controller.setContextSize(v.round()),
            ),
            _SliderTile(
              label: 'Creativity',
              explanation:
                  'Low stays focused. High is more varied, but makes more '
                  'mistakes.',
              value: llm.temperature,
              min: 0,
              max: 1.5,
              divisions: 15,
              format: (v) => v.toStringAsFixed(1),
              onChanged: controller.setTemperature,
            ),
            _SliderTile(
              label: 'Reply length',
              explanation:
                  'The most it writes in one answer. Raise it if answers '
                  'stop too soon.',
              value: llm.maxTokens.toDouble(),
              min: 128,
              max: 1024,
              divisions: 7,
              format: _aboutWords,
              onChanged: (v) => controller.setMaxTokens(v.round()),
            ),
            SwitchListTile(
              title: const Text('Show speed under replies'),
              value: settings.showTelemetry,
              onChanged: controller.setTelemetry,
            ),
          ],
        ),
      ),
    );
  }
}

/// Saves only when the drag ends, so one drag is one database write.
class _SliderTile extends StatefulWidget {
  const _SliderTile({
    required this.label,
    required this.explanation,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.format,
    required this.onChanged,
  });

  final String label;
  final String explanation;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String Function(double) format;
  final ValueChanged<double> onChanged;

  @override
  State<_SliderTile> createState() => _SliderTileState();
}

class _SliderTileState extends State<_SliderTile> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final value = _dragging ?? widget.value;
    return ListTile(
      title: Text('${widget.label}: ${widget.format(value)}'),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.explanation),
          Slider(
            value: value.clamp(widget.min, widget.max),
            min: widget.min,
            max: widget.max,
            divisions: widget.divisions,
            semanticFormatterCallback: widget.format,
            onChanged: (v) => setState(() => _dragging = v),
            onChangeEnd: (v) {
              widget.onChanged(v);
              setState(() => _dragging = null);
            },
          ),
        ],
      ),
    );
  }
}
