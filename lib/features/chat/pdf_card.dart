import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/design/theme.dart';
import '../../core/utils/pdf_document.dart';

const _files = MethodChannel('com.app.gneissai/files');

/// Writes a PDF to a temporary file and returns its path.
final pdfWriterProvider = Provider<Future<String> Function(PdfDraft)>(
  (ref) => _write,
);

Future<String> _write(PdfDraft draft) async {
  Future<ByteData> font(String name) => rootBundle.load('assets/pdf/$name.ttf');
  final fonts = PdfFonts(
    regular: await font('Roboto-Regular'),
    bold: await font('Roboto-Bold'),
    italic: await font('Roboto-Italic'),
    boldItalic: await font('Roboto-BoldItalic'),
    symbols: await font('DejaVuSans'),
  );
  final bytes = await Isolate.run(() => buildPdf(draft, fonts));
  final folder = Directory(p.join((await getTemporaryDirectory()).path, 'pdf'));
  // Earlier PDFs were saved or shared as copies.
  if (await folder.exists()) await folder.delete(recursive: true);
  await folder.create(recursive: true);
  final file = File(p.join(folder.path, draft.fileName));
  await file.writeAsBytes(bytes);
  return file.path;
}

/// Offers [draft] as a file. The PDF is made when a button is pressed.
class PdfCard extends ConsumerStatefulWidget {
  const PdfCard(this.draft, {super.key});
  final PdfDraft draft;

  @override
  ConsumerState<PdfCard> createState() => _PdfCardState();
}

class _PdfCardState extends ConsumerState<PdfCard> {
  bool _busy = false;

  Future<void> _run(Future<String?> Function(String path) action) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    String? message;
    try {
      message = await action(await ref.read(pdfWriterProvider)(widget.draft));
    } on PdfAlphabetException {
      message =
          'This PDF can\'t be made. It needs letters other than Latin, Greek '
          'or Cyrillic.';
    } catch (error) {
      message = 'The PDF could not be made: $error';
    }
    if (mounted) setState(() => _busy = false);
    if (message != null) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  /// Android asks where to put the file. Null means nothing was saved.
  Future<String?> _save(String path) async {
    final saved = await _files.invokeMethod<bool>('savePdf', path);
    return saved ?? false ? 'Saved.' : null;
  }

  Future<String?> _share(String path) async {
    // iPads need an anchor for the share sheet.
    final box = mounted ? context.findRenderObject() as RenderBox? : null;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path, mimeType: 'application/pdf')],
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The iPhone share sheet has its own "Save to Files".
    final canSave = theme.platform == TargetPlatform.android;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.picture_as_pdf_outlined,
                    color: Minerals.of(context).garnet,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.draft.fileName,
                      style: theme.textTheme.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
              ),
              Align(
                alignment: Alignment.centerRight,
                child: OverflowBar(
                  children: [
                    if (canSave)
                      TextButton.icon(
                        onPressed: _busy ? null : () => _run(_save),
                        icon: const Icon(Icons.download),
                        label: const Text('Save'),
                      ),
                    TextButton.icon(
                      onPressed: _busy ? null : () => _run(_share),
                      icon: const Icon(Icons.share),
                      label: Text(canSave ? 'Share' : 'Save or share'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
