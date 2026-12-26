import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/database.dart';
import '../../core/design/stone.dart';
import '../../core/providers.dart';
import '../home_shell.dart';
import '../image_studio/image_studio_controller.dart';
import '../widgets.dart';
import 'image_actions.dart';

class GalleryScreen extends ConsumerWidget {
  const GalleryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final images = ref.watch(galleryProvider).value ?? const <GeneratedImage>[];
    return Scaffold(
      appBar: AppBar(title: const Text('Gallery')),
      body: images.isEmpty
          ? const EmptyState(
              title: 'No images yet',
              message: 'Images you generate are kept here, on this phone.',
            )
          : _Masonry(images),
    );
  }
}

/// Two columns that keep each picture's own shape.
class _Masonry extends ConsumerWidget {
  const _Masonry(this.images);
  final List<GeneratedImage> images;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final columns = <List<GeneratedImage>>[[], []];
    final heights = [0.0, 0.0];
    for (final image in images) {
      final shortest = heights[0] <= heights[1] ? 0 : 1;
      columns[shortest].add(image);
      heights[shortest] += image.height / image.width;
    }
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          sliver: SliverCrossAxisGroup(
            slivers: [
              for (final (index, column) in columns.indexed)
                SliverPadding(
                  padding: EdgeInsets.only(
                    left: index == 0 ? 0 : 5,
                    right: index == 0 ? 5 : 0,
                  ),
                  sliver: SliverList.builder(
                    itemCount: column.length,
                    itemBuilder: (_, i) => _Tile(column[i]),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Tile extends ConsumerWidget {
  const _Tile(this.image);
  final GeneratedImage image;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = ref.watch(pathsProvider).imagePath(image.imagePath);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AspectRatio(
        aspectRatio: image.width / image.height,
        child: Material(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.file(
                File(path),
                fit: BoxFit.cover,
                cacheWidth: 500,
                semanticLabel: image.prompt,
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.broken_image_outlined),
              ),
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => ImageDetailScreen(image),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ImageDetailScreen extends ConsumerWidget {
  const ImageDetailScreen(this.image, {super.key});
  final GeneratedImage image;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final accepted = await confirm(
      context,
      title: 'Delete this image?',
      message: 'This cannot be undone.',
      action: 'Delete',
    );
    if (!accepted) return;
    await ref.read(databaseProvider).removeImage(image.id);
    final file = File(ref.read(pathsProvider).imagePath(image.imagePath));
    if (await file.exists()) await file.delete();
    if (context.mounted) Navigator.pop(context);
  }

  void _reuse(BuildContext context, WidgetRef ref) {
    ref.read(imageStudioProvider.notifier).reuse(image);
    ref.read(homeTabProvider.notifier).show(HomeTab.studio);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = ref.watch(imageStudioProvider.select((s) => s.isBusy));
    final path = ref.watch(pathsProvider).imagePath(image.imagePath);
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: 'Delete',
            onPressed: () => _delete(context, ref),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: InteractiveViewer(
              child: Image.file(File(path), semanticLabel: image.prompt),
            ),
          ),
          ImageActions(image),
          FilledButton.icon(
            onPressed: busy ? null : () => _reuse(context, ref),
            icon: Pebble(size: 28, seed: image.seed),
            label: const Text('Reuse Prompt & Seed'),
          ),
          const SizedBox(height: 16),
          for (final (label, value) in [
            ('Prompt', image.prompt),
            if (image.negativePrompt.isNotEmpty)
              ('Avoid', image.negativePrompt),
            ('Model', image.modelName),
            ('Seed', '${image.seed}'),
            ('Steps', '${image.steps}'),
            ('Guidance', '${image.cfgScale}'),
            ('Size', '${image.width}×${image.height}'),
          ])
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(label),
              subtitle: SelectableText(value),
            ),
        ],
      ),
    );
  }
}
