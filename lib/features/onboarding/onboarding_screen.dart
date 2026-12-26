import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai/model_catalog.dart';
import '../../core/design/stone.dart';
import '../../core/design/strata.dart';
import '../../core/providers.dart';
import '../../core/utils/device_profile.dart';
import '../model_hub/model_stratum.dart';
import '../notice_screen.dart';
import '../widgets.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  bool _started = false;

  @override
  Widget build(BuildContext context) {
    if (!_started) {
      return _PrivacyPage(onNext: () => setState(() => _started = true));
    }
    if (!ref.watch(settingsProvider.select((s) => s.noticeAccepted))) {
      return NoticeScreen(
        onAccept: ref.read(settingsProvider.notifier).acceptNotice,
      );
    }
    return const _SetupPage();
  }
}

class _PrivacyPage extends ConsumerWidget {
  const _PrivacyPage({required this.onNext});
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final abilities = ref.watch(canMakeImagesProvider)
        ? 'Chat and make images'
        : 'Chat with AI';
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 200),
                    child: const FoldingStrata(),
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '100% offline AI.\nNo cloud, no tracking.',
                          style: theme.textTheme.displaySmall,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          '$abilities on your phone. Nothing you write or create leaves '
                          'it. You only need internet to download a model.',
                          style: theme.textTheme.bodyLarge,
                        ),
                        const SizedBox(height: 28),
                        FilledButton(
                          onPressed: onNext,
                          child: const Text('Continue'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SetupPage extends ConsumerWidget {
  const _SetupPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final hasTextModel =
        ref
            .watch(installedModelsProvider)
            .value
            ?.any((m) => m.type == ModelType.llm.name) ??
        false;
    void finish() => ref.read(settingsProvider.notifier).completeOnboarding();
    return Scaffold(
      appBar: AppBar(title: const Text('Pick a model')),
      body: ref
          .watch(deviceProfileProvider)
          .when(
            loading: () => const Center(child: Pebble(active: true)),
            error: (error, _) => EmptyState(
              title: 'Could not check this phone',
              message: '$error',
            ),
            data: (device) {
              final advice = device.canMakeImages
                  ? 'You need the blue model to chat. The red one is only '
                        'for making images, and you can add it later.'
                  : 'It can chat, but its processor is too old to make '
                        'images.';
              return CustomScrollView(
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                          child: Text(
                            'This phone has '
                            '${(device.physicalRamMb / 1024).toStringAsFixed(1)} '
                            'GB of RAM and '
                            '${formatBytes(device.freeDiskBytes)} free. '
                            '$advice',
                            style: theme.textTheme.bodyLarge,
                          ),
                        ),
                        const Spacer(),
                        // A stone resting on the ground it came from.
                        Transform.translate(
                          offset: const Offset(-40, 34),
                          child: const Pebble(size: 150),
                        ),
                        ModelCrossSection(
                          open: true,
                          models: [
                            device.recommended(ModelType.llm),
                            if (device.canMakeImages)
                              device.recommended(ModelType.diffusion),
                          ],
                          recommended: {device.recommended(ModelType.llm).id},
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: hasTextModel
              ? FilledButton(
                  onPressed: finish,
                  child: const Text('Start chatting'),
                )
              : TextButton(
                  onPressed: finish,
                  child: const Text('Choose a model later'),
                ),
        ),
      ),
    );
  }
}
