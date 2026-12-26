import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gneissai/core/db/database.dart';

import '../fakes.dart';

void main() {
  late TestApp app;
  setUp(() => app = TestApp());
  tearDown(() => app.dispose());

  test('keeps one active model per slot', () async {
    await app.addModel('a', 'llm');
    await app.addModel('b', 'llm');
    await app.addModel('c', 'diffusion');
    expect((await app.db.activeModel('llm'))!.id, 'a');
    expect((await app.db.activeModel('diffusion'))!.id, 'c');

    final models = await app.db.watchModels().first;
    await app.db.setActiveModel(models.firstWhere((m) => m.id == 'b'));
    expect((await app.db.activeModel('llm'))!.id, 'b');

    await app.db.removeModel((await app.db.activeModel('llm'))!);
    expect((await app.db.activeModel('llm'))!.id, 'a');
  });

  test('re-registering the active model keeps it active', () async {
    await app.addModel('a', 'llm');
    await app.addModel('a', 'llm');
    expect((await app.db.activeModel('llm'))!.id, 'a');
  });

  test('chats and models from version 1 survive the upgrade', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) => raw
          ..execute(File('test/core/schemas/v1.sql').readAsStringSync())
          ..execute(
            "INSERT INTO models VALUES "
            "('m', 'M', 'llm', 'm.gguf', 9, 'x', 'Q4', 1)",
          )
          ..execute(
            "INSERT INTO conversations (title, system_prompt) "
            "VALUES ('Old chat', 's')",
          )
          ..execute(
            "INSERT INTO messages (conversation_id, role, content) "
            "VALUES (1, 'user', 'My name is Zed')",
          )
          ..userVersion = 1,
      ),
    );
    addTearDown(db.close);
    expect((await db.activeModel('llm'))!.photoReaderPath, isNull);
    final old = (await db.messagesOf(1)).single;
    expect((old.content, old.photo), ('My name is Zed', null));

    await db.addMessage(1, 'user', 'Look', photo: 'p.png');
    expect((await db.messagesOf(1)).last.photo, 'p.png');
  });

  test('deleting a chat deletes its messages', () async {
    final id = await app.db.createConversation('t', 's');
    await app.db.addMessage(id, 'user', 'hi');
    await app.db.deleteConversation(id);
    expect(await app.db.messagesOf(id), isEmpty);
  });

  test('images survive deletion of their model', () async {
    await app.addModel('sd', 'diffusion');
    await app.db.addImage(
      GeneratedImagesCompanion.insert(
        prompt: 'fox',
        negativePrompt: '',
        imagePath: 'x.png',
        seed: 1,
        steps: 1,
        cfgScale: 1,
        width: 512,
        height: 512,
        modelId: const Value('sd'),
        modelName: 'SDXS',
      ),
    );
    await app.db.removeModel((await app.db.activeModel('diffusion'))!);
    final image = (await app.db.watchImages().first).single;
    expect(image.modelId, isNull);
    expect(image.modelName, 'SDXS');
  });
}
