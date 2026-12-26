import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/db/database.dart';
import '../../core/providers.dart';

/// Save and Share buttons for a generated image.
class ImageActions extends ConsumerWidget {
  const ImageActions(this.image, {super.key});
  final GeneratedImage image;

  Future<void> _save(BuildContext context, String path) async {
    final messenger = ScaffoldMessenger.of(context);
    String message;
    try {
      if (await Gal.requestPermission()) {
        await Gal.putImage(path);
        message = 'Saved to your photos.';
      } else {
        message = 'Allow photo access in system settings to save images.';
      }
    } on GalException catch (error) {
      message = 'Could not save: ${error.type.message}';
    }
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _share(BuildContext context, String path) async {
    // iPads need an anchor for the share sheet.
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path, mimeType: 'image/png')],
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = ref.watch(pathsProvider).imagePath(image.imagePath);
    return OverflowBar(
      alignment: MainAxisAlignment.end,
      children: [
        TextButton.icon(
          onPressed: () => _save(context, path),
          icon: const Icon(Icons.download),
          label: const Text('Save'),
        ),
        TextButton.icon(
          onPressed: () => _share(context, path),
          icon: const Icon(Icons.share),
          label: const Text('Share'),
        ),
      ],
    );
  }
}
