import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gneissai/core/ai/prompts.dart';
import 'package:gneissai/core/utils/png_metadata.dart';
import 'package:gneissai/features/chat/chat_controller.dart';
import 'package:gneissai/features/chat/pdf_request.dart';
import 'package:gneissai/features/image_studio/image_studio_controller.dart';

import '../fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TestApp app;
  setUp(() => app = TestApp());
  tearDown(() => app.dispose());

  ChatController chat() => app.container.read(chatProvider.notifier);
  ChatState chatState() => app.container.read(chatProvider);
  ImageStudioController studio() =>
      app.container.read(imageStudioProvider.notifier);
  StudioState studioState() => app.container.read(imageStudioProvider);

  group('chat', () {
    test('saves both turns and sends history with the system prompt', () async {
      await app.addModel('m', 'llm');
      expect(await chat().send('Hi'), isTrue);
      await waitFor(() => !chatState().isBusy);
      expect(await chat().send('More'), isTrue);
      await waitFor(() => !chatState().isBusy);

      final saved = await app.db.messagesOf(chatState().conversationId!);
      expect(
        [for (final m in saved) (m.role, m.content)],
        [
          ('user', 'Hi'),
          ('assistant', 'Hello there'),
          ('user', 'More'),
          ('assistant', 'Hello there'),
        ],
      );
      expect(saved[1].ttftMs, isNotNull);
      expect(
        [for (final t in app.llm.lastTurns) t.role],
        ['system', 'user', 'assistant', 'user'],
      );
      expect(app.llm.lastTurns.first.content, defaultSystemPrompt);
    });

    test('asks the model for a document when someone wants a PDF', () async {
      await app.addModel('m', 'llm');
      await chat().send('Create a PDF about rocks');
      await waitFor(() => !chatState().isBusy);
      expect(app.llm.lastTurns.first.content, documentSystemPrompt);
      expect(app.llm.lastTurns.last.content, 'Create a document about rocks');
      expect(app.llm.lastSettings!.maxTokens, 1024);

      // Saving what is already there doesn't need the model.
      app.llm.lastTurns = const [];
      await chat().send('Now save that as a PDF');
      await waitFor(() => !chatState().isBusy);
      expect(app.llm.lastTurns, isEmpty);
      final id = chatState().conversationId!;
      final saved = await app.db.messagesOf(id);
      expect(saved.map((m) => m.content), [
        'Create a PDF about rocks',
        'Hello there',
        'Now save that as a PDF',
        pdfReadyReply,
      ]);
      expect(pdfFor(saved, 3)!.sections.single.markdown, 'Hello there');

      // The model never sees that exchange, and is back to normal.
      await chat().send('Thanks');
      await waitFor(() => !chatState().isBusy);
      expect(app.llm.lastTurns.map((t) => t.content), [
        defaultSystemPrompt,
        'Create a PDF about rocks',
        'Hello there',
        'Thanks',
      ]);
      expect(app.llm.lastSettings!.maxTokens, 512);
    });

    test('rejects a message when no model is installed', () async {
      expect(await chat().send('Hi'), isFalse);
      expect(chatState().error, contains('Models tab'));
      expect(chatState().isBusy, isFalse);
    });

    test('shows the model only the newest photo', () async {
      await app.addModel('smolvlm2-500m-q8', 'llm', photoReader: 'eye.gguf');
      for (final text in ['', 'And this one?']) {
        expect(await chat().send(text, photo: tinyPng), isTrue);
        await waitFor(() => !chatState().isBusy);
        expect(chatState().error, isNull);
      }
      final turns = app.llm.lastTurns;
      expect(app.llm.lastPhotoReader, endsWith('eye.gguf'));
      expect(turns[1].photo, isNull);
      expect(turns[1].content, startsWith('What is in this photo?'));
      expect(turns[1].content, contains('no longer see'));
      expect(turns[3].photo, isNotNull);
      expect(turns[3].content, 'And this one?');

      // A follow-up still gets the photo it is about.
      await chat().send('What colour?');
      await waitFor(() => !chatState().isBusy);
      expect(app.llm.lastTurns[3].photo, isNotNull);
    });

    test('refuses a photo when the model cannot see', () async {
      await app.addModel('m', 'llm');
      expect(await chat().send('Look', photo: tinyPng), isFalse);
      expect(chatState().error, contains("can't see photos"));
      expect(app.paths.photos.listSync(), isEmpty);
    });

    test('deleting a chat deletes its photos', () async {
      await app.addModel('smolvlm2-500m-q8', 'llm', photoReader: 'eye.gguf');
      await chat().send('Look', photo: tinyPng);
      await waitFor(() => !chatState().isBusy);
      expect(app.paths.photos.listSync(), hasLength(1));
      await chat().deleteConversation(chatState().conversationId!);
      expect(app.paths.photos.listSync(), isEmpty);
    });

    test('stop keeps the partial reply', () async {
      await app.addModel('m', 'llm');
      app.llm.gate = Completer();
      await chat().send('Hi');
      await waitFor(() => chatState().streaming == 'Hello');
      chat().stop();
      await waitFor(() => !chatState().isBusy);
      final saved = await app.db.messagesOf(chatState().conversationId!);
      expect(saved.last.content, 'Hello');
      expect(chatState().error, isNull);
    });

    test('a load failure is shown and the chat stays usable', () async {
      await app.addModel('m', 'llm');
      app.llm.loadError = StateError('corrupt');
      await chat().send('Hi');
      await waitFor(() => !chatState().isBusy);
      expect(chatState().error, contains('corrupt'));
      app.llm.loadError = null;
      expect(await chat().send('Again'), isTrue);
      await waitFor(() => !chatState().isBusy);
      expect(chatState().error, isNull);
    });
  });

  group('image studio', () {
    test('enhances, swaps engines, renders and saves metadata', () async {
      await app.addModel('t', 'llm');
      await app.addModel('i', 'diffusion');
      app.llm.reply = ['Prompt: neon fox\n', 'Negative: blur'];
      studio()
        ..setPrompt('fox')
        ..setSeed(7);
      await studio().generate(enhanceFirst: true);

      expect(studioState().error, isNull);
      expect(app.ledger.log, ['load llm', 'unload llm', 'load diffusion']);
      expect(app.diffusion.lastJob!.prompt, 'neon fox');
      expect(app.diffusion.lastJob!.negativePrompt, 'blur');

      final saved = studioState().result!;
      expect(saved.seed, 7);
      final file = File(app.paths.imagePath(saved.imagePath));
      final text = readPngText(file.readAsBytesSync())['parameters']!;
      expect(text, allOf(contains('neon fox'), contains('Seed: 7')));
    });

    test('cancelling saves nothing and returns to idle', () async {
      await app.addModel('i', 'diffusion');
      app.diffusion.gate = Completer();
      studio().setPrompt('fox');
      final run = studio().generate();
      await waitFor(() => studioState().phase == StudioPhase.rendering);
      studio().cancel();
      await run;
      expect(studioState().isBusy, isFalse);
      expect(studioState().error, isNull);
      expect(await app.db.watchImages().first, isEmpty);
    });

    test('chat and image generation cannot run at the same time', () async {
      await app.addModel('t', 'llm');
      await app.addModel('i', 'diffusion');
      app.diffusion.gate = Completer();
      studio().setPrompt('fox');
      final run = studio().generate();
      await waitFor(() => studioState().phase == StudioPhase.rendering);
      expect(await chat().send('Hi'), isFalse);
      expect(chatState().error, contains('image'));
      app.diffusion.gate!.complete();
      await run;

      app.llm.gate = Completer();
      await chat().send('Hi');
      await studio().generate();
      expect(studioState().error, contains('Chat'));
      app.llm.gate!.complete();
      await waitFor(() => !chatState().isBusy);
    });

    test('reuse restores every setting of a past image', () async {
      await app.addModel('i', 'diffusion');
      studio()
        ..setPrompt('fox')
        ..setSize((384, 512))
        ..setSteps(3)
        ..setCfg(2);
      await studio().generate();
      final image = studioState().result!;
      studio()
        ..setPrompt('other')
        ..setSteps(1);
      studio().reuse(image);
      final state = studioState();
      expect(
        (state.prompt, state.size, state.steps, state.cfgScale, state.seed),
        ('fox', (384, 512), 3, 2.0, image.seed),
      );
    });
  });
}
