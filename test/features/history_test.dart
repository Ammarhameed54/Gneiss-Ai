import 'package:flutter_test/flutter_test.dart';
import 'package:gneissai/features/chat/chat_controller.dart';
import 'package:gneissai/features/chat/history_screen.dart';

import '../fakes.dart';

void main() {
  late TestApp app;
  setUp(() => app = TestApp());
  tearDown(() => app.dispose());

  Future<List<String>> titles(String search) async => [
    for (final c in await app.db.watchConversations(search: search).first)
      c.title,
  ];

  test('search matches titles and message text', () async {
    final trip = await app.db.createConversation('Trip ideas', 's');
    final work = await app.db.createConversation('Work email', 's');
    await app.db.addMessage(trip, 'user', 'What about Lisbon?');
    await app.db.addMessage(work, 'user', 'Reschedule the call');
    expect(await titles(''), hasLength(2));
    expect(await titles('trip'), ['Trip ideas']);
    expect(await titles('lisbon'), ['Trip ideas']);
    expect(await titles('zebra'), isEmpty);
  });

  test('rename keeps the messages', () async {
    final id = await app.db.createConversation('Old', 's');
    await app.db.addMessage(id, 'user', 'hi');
    await app.db.renameConversation(id, 'New');
    expect((await app.db.conversation(id)).title, 'New');
    expect(await app.db.messagesOf(id), hasLength(1));
  });

  test('a reopened chat continues with its earlier messages', () async {
    await app.addModel('m', 'llm');
    final chat = app.container.read(chatProvider.notifier);
    await chat.send('First');
    await waitFor(() => !app.container.read(chatProvider).isBusy);
    final id = app.container.read(chatProvider).conversationId!;
    chat.newChat();
    expect(app.container.read(chatProvider).conversationId, isNull);

    chat.open(await app.db.conversation(id));
    await chat.send('Second');
    await waitFor(() => !app.container.read(chatProvider).isBusy);
    expect(app.container.read(chatProvider).conversationId, id);
    expect(
      [for (final turn in app.llm.lastTurns.skip(1)) turn.content],
      ['First', 'Hello there', 'Second'],
    );
  });

  test('groups chats by calendar day, not by hours', () {
    final now = DateTime(2026, 12, 25, 0, 30);
    String group(DateTime time) => historyGroup(time, now);
    expect(group(DateTime(2026, 12, 25)), 'Today');
    expect(group(DateTime(2026, 12, 24, 23, 59)), 'Yesterday');
    expect(group(DateTime(2026, 12, 20)), 'Last 7 days');
    expect(group(DateTime(2026, 12, 1)), 'Last 30 days');
    expect(group(DateTime(2026, 5, 1)), 'Older');
  });
}
