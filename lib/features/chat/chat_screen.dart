import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:material_ui/material_ui.dart';

import '../../core/ai/model_catalog.dart';
import '../../core/ai/prompts.dart';
import '../../core/db/database.dart';
import '../../core/design/stone.dart';
import '../../core/design/theme.dart';
import '../../core/providers.dart';
import '../../core/utils/device_profile.dart';
import '../../core/utils/pdf_document.dart';
import '../../core/utils/photo.dart';
import '../fold_nav_bar.dart';
import '../home_shell.dart';
import '../image_studio/image_studio_controller.dart';
import '../notice_screen.dart';
import '../widgets.dart';
import 'chat_controller.dart';
import 'history_screen.dart';
import 'pdf_card.dart';
import 'pdf_request.dart';
import 'photo_picker.dart';
import 'reply_text.dart';

const _starters = [
  'Explain black holes to a ten-year-old',
  'Write a polite message to reschedule a meeting',
];

/// Long side of the copy kept in the chat, big enough to look good.
const _keptPhotoEdge = 1024;

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _input = TextEditingController();
  bool _toStudio = false;
  Uint8List? _photo;

  @override
  void initState() {
    super.initState();
    _recoverPhoto();
  }

  Future<void> _recoverPhoto() async {
    final photo = await ref.read(recoveredPhotoProvider.future);
    if (photo != null) await _attach(photo);
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _input.text;
    final photo = _photo;
    if (text.trim().isEmpty && photo == null) return;
    if (_toStudio) {
      if (_openInStudio(text)) _input.clear();
      return;
    }
    _input.clear();
    setState(() => _photo = null);
    final accepted = await _send(text, photo: photo);
    if (!accepted && mounted && _input.text.isEmpty && _photo == null) {
      _input.text = text;
      setState(() => _photo = photo);
    }
  }

  Future<bool> _send(String text, {Uint8List? photo}) async {
    if (!await confirmBattery(context, ref)) return false;
    return ref.read(chatProvider.notifier).send(text, photo: photo);
  }

  Future<void> _addPhoto() async {
    final model = await _photoModel();
    if (model == null || !mounted) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!model.isActive)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  'Switched to ${model.name}, which can see photos.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose a photo'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    try {
      final photo = await ref.read(photoPickerProvider)(source);
      if (photo != null) await _attach(photo);
    } on PlatformException {
      _say(
        source == ImageSource.camera
            ? 'The camera could not be opened.'
            : 'Your photos could not be opened.',
      );
    }
  }

  Future<void> _attach(Uint8List picked) async {
    try {
      final photo = await shrinkPhoto(picked, _keptPhotoEdge);
      if (!mounted) return;
      setState(() {
        _photo = photo;
        _toStudio = false;
      });
    } on Exception {
      _say('That picture could not be read.');
    }
  }

  /// Makes sure the model in use can see photos, switching to an installed one
  /// that can. Returns that model as it was before any switch, or null when
  /// none is installed.
  Future<InstalledModel?> _photoModel() async {
    final installed = await ref.read(installedModelsProvider.future);
    final able = installed.where((model) => model.photoReaderPath != null);
    final model =
        able.where((model) => model.isActive).firstOrNull ?? able.firstOrNull;
    if (model != null) {
      if (!model.isActive) {
        await ref.read(databaseProvider).setActiveModel(model);
      }
      return model;
    }
    if (!mounted) return null;
    final suggestion = modelCatalog.firstWhere((m) => m.photoReader != null);
    final open = await confirm(
      context,
      title: 'Photos need another model',
      message:
          '${suggestion.name} can look at photos. It is a '
          '${formatBytes(suggestion.downloadBytes)} download.',
      action: 'Open Models',
    );
    if (open) ref.read(homeTabProvider.notifier).show(HomeTab.models);
    return null;
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  bool _openInStudio(String text) {
    if (ref.read(imageStudioProvider).isBusy) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Image Studio is busy. Try again when it finishes.'),
        ),
      );
      return false;
    }
    final parsed = parseEnhancedPrompt(text, original: text);
    ref.read(imageStudioProvider.notifier)
      ..setPrompt(parsed.prompt)
      ..setNegative(parsed.negative);
    ref.read(homeTabProvider.notifier).show(HomeTab.studio);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final chat = ref.watch(chatProvider);
    final controller = ref.read(chatProvider.notifier);
    final canMakeImages = ref.watch(canMakeImagesProvider);
    final id = chat.conversationId;
    final messages = id == null
        ? const <Message>[]
        : ref.watch(messagesProvider(id)).value ?? const <Message>[];
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 8,
        title: _ChatTitle(chat),
        actions: [
          if (id != null) _ChatMenu(id, enabled: !chat.isBusy),
          IconButton(
            tooltip: 'New chat',
            onPressed: chat.isBusy ? null : controller.newChat,
            icon: const Icon(Icons.add),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: messages.isEmpty && !chat.isBusy
                ? _Welcome(
                    onPick: chat.preset == null ? _send : null,
                    onPhoto: _addPhoto,
                    preset: chat.preset,
                  )
                : _MessageList(
                    messages,
                    chat,
                    onUseAsPrompt: canMakeImages ? _openInStudio : null,
                  ),
          ),
          if (chat.error case final error?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ErrorBanner(error),
            ),
          _PresetBar(chat, onSelect: controller.selectPreset),
          _Composer(
            input: _input,
            photo: _photo,
            toStudio: _toStudio,
            busy: chat.isBusy,
            onAddPhoto: _addPhoto,
            onRemovePhoto: () => setState(() => _photo = null),
            onToggleStudio: canMakeImages
                ? () => setState(() {
                    _toStudio = !_toStudio;
                    _photo = null;
                  })
                : null,
            onSubmit: _submit,
            onStop: controller.stop,
          ),
          const _Caution(),
        ],
      ),
    );
  }
}

/// The open chat's stone and name. Tapping it opens the whole collection.
class _ChatTitle extends ConsumerWidget {
  const _ChatTitle(this.chat);
  final ChatState chat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = chat.conversationId;
    final title = id == null
        ? null
        : ref
              .watch(conversationsProvider(''))
              .value
              ?.where((c) => c.id == id)
              .firstOrNull
              ?.title;
    return Tooltip(
      message: 'Your chats',
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          // Otherwise the keyboard comes back when history closes.
          FocusManager.instance.primaryFocus?.unfocus();
          Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const HistoryScreen()),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Pebble(size: 32, seed: id),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  title ?? chat.preset?.label ?? 'New chat',
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              const Icon(Icons.expand_more),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChatMenu extends ConsumerWidget {
  const _ChatMenu(this.id, {required this.enabled});
  final int id;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> run(
      Future<void> Function(BuildContext, WidgetRef, Conversation) action,
    ) async {
      final conversation = await ref.read(databaseProvider).conversation(id);
      if (context.mounted) await action(context, ref, conversation);
    }

    return PopupMenuButton<void>(
      tooltip: 'Chat options',
      enabled: enabled,
      itemBuilder: (_) => [
        PopupMenuItem(
          onTap: () => run(renameChat),
          child: const Text('Rename'),
        ),
        PopupMenuItem(
          onTap: () => run(deleteChat),
          child: const Text('Delete'),
        ),
      ],
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({
    required this.onPick,
    required this.onPhoto,
    required this.preset,
  });
  final ValueChanged<String>? onPick;
  final VoidCallback onPhoto;
  final ChatPreset? preset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final message = switch (preset) {
      null => 'Your words stay on this phone, even in airplane mode.',
      ChatPreset.summarize => 'Paste a long text and get the main points.',
      ChatPreset.rewrite => 'Paste a draft and get a cleaner version.',
      ChatPreset.brainstorm => 'Name a topic and get seven ideas.',
      ChatPreset.promptEnhancer =>
        'Describe a picture and get a detailed prompt for Image Studio.',
    };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              preset?.label ?? 'What’s on your mind?',
              style: theme.textTheme.displaySmall,
            ),
            const SizedBox(height: 8),
            Text(message, style: theme.textTheme.bodyLarge),
            if (onPick != null) ...[
              const SizedBox(height: 24),
              for (final (index, (starter, start)) in [
                for (final text in _starters) (text, () => onPick!(text)),
                ('Ask about a photo', onPhoto),
              ].indexed)
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: start,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Pebble(size: 48, seed: 900 + index),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            starter,
                            style: theme.textTheme.bodyLarge,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PresetBar extends StatelessWidget {
  const _PresetBar(this.chat, {required this.onSelect});
  final ChatState chat;
  final ValueChanged<ChatPreset?> onSelect;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        for (final preset in ChatPreset.values)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(preset.label),
              selected: chat.preset == preset,
              onSelected: chat.isBusy
                  ? null
                  : (on) => onSelect(on ? preset : null),
            ),
          ),
      ],
    ),
  );
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.input,
    required this.photo,
    required this.toStudio,
    required this.busy,
    required this.onAddPhoto,
    required this.onRemovePhoto,
    required this.onToggleStudio,
    required this.onSubmit,
    required this.onStop,
  });

  final TextEditingController input;

  /// Waiting to be sent with the next message.
  final Uint8List? photo;
  final bool toStudio;
  final bool busy;
  final VoidCallback onAddPhoto;
  final VoidCallback onRemovePhoto;

  /// Null on phones that can't make images.
  final VoidCallback? onToggleStudio;
  final VoidCallback onSubmit;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final minerals = Minerals.of(context);
    final colors = Theme.of(context).colorScheme;
    final (accent, onAccent) = toStudio
        ? (colors.secondary, colors.onSecondary)
        : (colors.primary, colors.onPrimary);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (photo case final photo?)
            _AttachedPhoto(photo, onRemove: onRemovePhoto),
          TextField(
            controller: input,
            minLines: 1,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: toStudio
                  ? 'Describe an image'
                  : photo != null
                  ? 'Ask about this photo'
                  : 'Message',
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(20),
                borderSide: BorderSide(color: accent, width: 2),
              ),
              prefixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Add a photo',
                    onPressed: busy ? null : onAddPhoto,
                    color: minerals.muted,
                    icon: const Icon(Icons.add_a_photo_outlined),
                  ),
                  if (onToggleStudio != null)
                    IconButton(
                      tooltip: 'Send to Image Studio',
                      isSelected: toStudio,
                      onPressed: onToggleStudio,
                      color: toStudio ? minerals.garnet : minerals.muted,
                      icon: const Icon(Icons.brush_outlined),
                      selectedIcon: const Icon(Icons.brush),
                    ),
                ],
              ),
              suffixIcon: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: IconButton.filled(
                  tooltip: busy
                      ? 'Stop'
                      : toStudio
                      ? 'Open in Image Studio'
                      : 'Send',
                  style: IconButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: onAccent,
                    fixedSize: const Size.square(44),
                  ),
                  onPressed: busy ? onStop : onSubmit,
                  icon: Icon(
                    busy
                        ? Icons.stop
                        : toStudio
                        ? Icons.arrow_forward
                        : Icons.arrow_upward,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AttachedPhoto extends StatelessWidget {
  const _AttachedPhoto(this.photo, {required this.onRemove});
  final Uint8List photo;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Image.memory(
            photo,
            width: 84,
            height: 84,
            fit: BoxFit.cover,
            semanticLabel: 'Photo to send',
          ),
        ),
        Positioned(
          top: -10,
          right: -10,
          child: IconButton.filled(
            tooltip: 'Remove photo',
            iconSize: 16,
            style: IconButton.styleFrom(
              fixedSize: const Size.square(28),
              minimumSize: const Size.square(28),
              padding: EdgeInsets.zero,
            ),
            onPressed: onRemove,
            icon: const Icon(Icons.close),
          ),
        ),
      ],
    ),
  );
}

/// Always in sight, because people skim the notice they accepted once.
class _Caution extends StatelessWidget {
  const _Caution();

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () {
      FocusManager.instance.primaryFocus?.unfocus();
      Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => const NoticeScreen()),
      );
    },
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10 + FoldNavBar.foldHeight),
      child: Text(
        'AI can be wrong. Not for medical, legal or money advice.',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ),
  );
}

class _MessageList extends StatelessWidget {
  const _MessageList(this.messages, this.chat, {required this.onUseAsPrompt});

  final List<Message> messages;
  final ChatState chat;
  final ValueChanged<String>? onUseAsPrompt;

  @override
  Widget build(BuildContext context) {
    // Reversed, so the newest text stays in view while it streams.
    final live = chat.isBusy ? 1 : 0;
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      itemCount: messages.length + live,
      itemBuilder: (context, index) {
        if (index < live) return _LiveReply(chat);
        final position = messages.length - 1 - (index - live);
        final message = messages[position];
        return message.role == 'user'
            ? _UserMessage(message, key: ValueKey(message.id))
            : _Reply(
                message,
                key: ValueKey(message.id),
                pdf: pdfFor(messages, position),
                onUseAsPrompt: onUseAsPrompt,
              );
      },
    );
  }
}

class _UserMessage extends StatelessWidget {
  const _UserMessage(this.message, {super.key});
  final Message message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        const SizedBox(height: 20),
        if (message.photo case final photo?) _SentPhoto(photo),
        Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.8,
          ),
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: colors.primary,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(22),
              topRight: Radius.circular(22),
              bottomLeft: Radius.circular(22),
              bottomRight: Radius.circular(6),
            ),
          ),
          child: SelectableText(
            message.content,
            style: TextStyle(
              color: colors.onPrimary,
              fontSize: 16,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}

class _SentPhoto extends ConsumerWidget {
  const _SentPhoto(this.name);
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final file = File(ref.watch(pathsProvider).photoPath(name));
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: GestureDetector(
        onTap: () => showDialog<void>(
          context: context,
          builder: (context) => GestureDetector(
            onTap: () => Navigator.pop(context),
            child: InteractiveViewer(child: Image.file(file)),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220, maxHeight: 260),
            child: Image.file(
              file,
              semanticLabel: 'Photo you sent',
              errorBuilder: (_, _, _) => const Padding(
                padding: EdgeInsets.all(16),
                child: Text('This photo is no longer on the phone.'),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LiveReply extends StatelessWidget {
  const _LiveReply(this.chat);
  final ChatState chat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (chat.streaming.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text.rich(replyText(context, chat.streaming)),
          ),
        Row(
          children: [
            Pebble(size: 32, seed: chat.conversationId, active: true),
            const SizedBox(width: 10),
            Text(
              chat.isLoadingModel
                  ? 'Loading model'
                  : chat.streaming.isNotEmpty
                  ? 'Writing'
                  : chat.isReadingPhoto
                  ? 'Looking at the photo'
                  : 'Thinking',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ],
    );
  }
}

/// Replies read as plain text across the full width, not as a second bubble.
class _Reply extends ConsumerWidget {
  const _Reply(
    this.message, {
    super.key,
    required this.pdf,
    required this.onUseAsPrompt,
  });
  final Message message;

  /// Set when the user asked for a PDF.
  final PdfDraft? pdf;
  final ValueChanged<String>? onUseAsPrompt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = Minerals.of(context).muted;
    final speed = message.tokensPerSec;
    final ttft = message.ttftMs;
    final showSpeed =
        speed != null &&
        ttft != null &&
        ref.watch(settingsProvider.select((s) => s.showTelemetry));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectableText.rich(replyText(context, message.content)),
        if (pdf case final pdf?) PdfCard(pdf),
        Row(
          children: [
            Transform.translate(
              offset: const Offset(-12, 0),
              child: IconButton(
                tooltip: 'Copy',
                iconSize: 18,
                color: muted,
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: message.content));
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('Copied.')));
                },
                icon: const Icon(Icons.copy),
              ),
            ),
            if (onUseAsPrompt case final usePrompt?)
              Transform.translate(
                offset: const Offset(-12, 0),
                child: IconButton(
                  tooltip: 'Send to Image Studio',
                  iconSize: 18,
                  color: muted,
                  onPressed: () => usePrompt(message.content),
                  icon: const Icon(Icons.brush_outlined),
                ),
              ),
            if (showSpeed)
              Expanded(
                child: Text(
                  '${speed.toStringAsFixed(1)} tokens/s, first after '
                  '${(ttft / 1000).toStringAsFixed(1)} s',
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ],
    );
  }
}
