import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/database.dart';
import '../../core/design/stone.dart';
import '../../core/providers.dart';
import '../widgets.dart';
import 'chat_controller.dart';

/// Section heading for a chat last used at [time].
String historyGroup(DateTime time, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(time.year, time.month, time.day);
  // Rounding absorbs the 23 and 25 hour days around clock changes.
  final days = (today.difference(day).inHours / 24).round();
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days < 7) return 'Last 7 days';
  if (days < 30) return 'Last 30 days';
  return 'Older';
}

Future<void> renameChat(
  BuildContext context,
  WidgetRef ref,
  Conversation conversation,
) async {
  final field = TextEditingController(text: conversation.title);
  final title = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Rename chat'),
      content: TextField(
        controller: field,
        autofocus: true,
        maxLength: 60,
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, field.text),
          child: const Text('Rename'),
        ),
      ],
    ),
  );
  final trimmed = title?.trim() ?? '';
  if (trimmed.isEmpty) return;
  await ref.read(databaseProvider).renameConversation(conversation.id, trimmed);
}

Future<void> deleteChat(
  BuildContext context,
  WidgetRef ref,
  Conversation conversation,
) async {
  final accepted = await confirm(
    context,
    title: 'Delete this chat?',
    message: '“${conversation.title}” will be removed from this phone.',
    action: 'Delete',
  );
  if (accepted) {
    await ref.read(chatProvider.notifier).deleteConversation(conversation.id);
  }
}

/// Every chat as its own stone, grouped by when it was last used.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final conversations =
        ref.watch(conversationsProvider(_search)).value ??
        const <Conversation>[];
    final groups = <String, List<Conversation>>{};
    final now = DateTime.now();
    for (final conversation in conversations) {
      groups
          .putIfAbsent(historyGroup(conversation.updatedAt, now), () => [])
          .add(conversation);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Your chats')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              onChanged: (value) => setState(() => _search = value.trim()),
              decoration: const InputDecoration(
                hintText: 'Search chats',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          Expanded(
            child: groups.isEmpty
                ? EmptyState(
                    title: _search.isEmpty ? 'No chats yet' : 'No matches',
                    message: _search.isEmpty
                        ? 'Each chat you start becomes a stone in this '
                              'collection.'
                        : 'Try a word from the title or a message.',
                  )
                : CustomScrollView(
                    slivers: [
                      for (final MapEntry(key: name, value: chats)
                          in groups.entries) ...[
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                          sliver: SliverToBoxAdapter(
                            child: Text(
                              name,
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          sliver: SliverGrid.builder(
                            gridDelegate:
                                SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 140,
                                  mainAxisExtent:
                                      104 +
                                      MediaQuery.textScalerOf(context)
                                          .scale(46),
                                ),
                            itemCount: chats.length,
                            itemBuilder: (_, i) => _StoneTile(chats[i]),
                          ),
                        ),
                      ],
                      SliverPadding(
                        padding: EdgeInsets.only(
                          bottom: 24 + MediaQuery.paddingOf(context).bottom,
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

class _StoneTile extends ConsumerWidget {
  const _StoneTile(this.conversation);
  final Conversation conversation;

  Future<void> _showOptions(BuildContext context, WidgetRef ref) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Rename'),
              onTap: () => Navigator.pop(context, 'rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Delete'),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    switch (action) {
      case 'rename':
        await renameChat(context, ref, conversation);
      case 'delete':
        await deleteChat(context, ref, conversation);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chat = ref.watch(chatProvider);
    final current = chat.conversationId == conversation.id;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      // A reply in progress belongs to the open chat; don't switch away.
      onTap: chat.isBusy && !current
          ? null
          : () {
              ref.read(chatProvider.notifier).open(conversation);
              Navigator.pop(context);
            },
      onLongPress: chat.isBusy ? null : () => _showOptions(context, ref),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          children: [
            Pebble(size: 84, seed: conversation.id),
            const SizedBox(height: 6),
            Text(
              conversation.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                height: 1.25,
                fontWeight: current ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
