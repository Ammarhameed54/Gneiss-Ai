@Timeout(Duration(minutes: 30))
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gneissai/core/ai/memory_orchestrator.dart';
import 'package:gneissai/core/ai/model_catalog.dart';
import 'package:gneissai/core/db/database.dart';
import 'package:gneissai/core/providers.dart';
import 'package:gneissai/core/utils/app_paths.dart';
import 'package:gneissai/core/utils/pdf_document.dart';
import 'package:gneissai/core/utils/png_metadata.dart';
import 'package:gneissai/features/chat/chat_controller.dart';
import 'package:gneissai/features/chat/pdf_request.dart';
import 'package:gneissai/features/image_studio/image_studio_controller.dart';
import 'package:gneissai/features/model_hub/model_hub_controller.dart';

import 'package:llamadart/llamadart.dart' show ImageGenerationEngine;

import '../fakes.dart' show testDevice, testPdfFonts;

/// Runs the real engines with real models (about 1 GB of downloads).
///
///   GNEISSAI_E2E_DIR=/some/folder flutter test test/e2e
///
/// Files are kept in that folder, so later runs skip the download.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The test binding blocks the network unless told otherwise.
  HttpOverrides.global = null;
  final folder = Platform.environment['GNEISSAI_E2E_DIR'];
  final skip = folder == null ? 'Set GNEISSAI_E2E_DIR to run.' : false;

  late ProviderContainer app;
  late AppDatabase db;
  late AppPaths paths;

  setUpAll(() {
    if (folder == null) return;
    paths = AppPaths(
      models: Directory('$folder/models')..createSync(recursive: true),
      images: Directory('$folder/images')..createSync(recursive: true),
      photos: Directory('$folder/photos')..createSync(recursive: true),
    );
    db = AppDatabase(NativeDatabase.memory());
    app = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        pathsProvider.overrideWithValue(paths),
        deviceProfileProvider.overrideWith((ref) async => testDevice),
      ],
    );
  });

  tearDownAll(() async {
    if (folder == null) return;
    await app.read(orchestratorProvider).unloadAll();
    app.dispose();
    await db.close();
  });

  String rss() => '${ProcessInfo.currentRss ~/ 1000000} MB';

  test('downloads, pauses, resumes and verifies a text model', () async {
    final model = catalogModelById('smollm2-360m-q4km')!;
    final hub = app.read(modelHubProvider.notifier);
    final received = <int>[];
    var pauseAt = model.sizeBytes ~/ 10;
    app.listen(modelHubProvider, (_, next) {
      final status = next[model.id];
      if (status?.phase != DownloadPhase.downloading) return;
      received.add(status!.received);
      if (status.received > pauseAt && status.received < model.sizeBytes) {
        pauseAt = model.sizeBytes;
        hub.pause(model);
      }
    });
    await hub.download(model);
    final paused = app.read(modelHubProvider)[model.id];
    if (paused != null) {
      expect(paused.phase, DownloadPhase.paused, reason: paused.error);
      received.clear();
      await hub.download(model);
      final resumedFrom = received.firstWhere((bytes) => bytes > 0);
      // ignore: avoid_print
      print('paused at ${paused.received}, resumed from $resumedFrom');
      expect(resumedFrom, greaterThan(model.sizeBytes ~/ 20));
    }
    expect(app.read(modelHubProvider)[model.id], isNull);
    final active = (await db.activeModel('llm'))!;
    final file = File(paths.modelPath(active.filePath));
    expect(file.lengthSync(), model.sizeBytes);
  }, skip: skip);

  test('chats with the real model and remembers the conversation', () async {
    final chat = app.read(chatProvider.notifier);
    for (final text in ['My name is Zed. Say hello.', 'What is my name?']) {
      expect(await chat.send(text), isTrue);
      while (app.read(chatProvider).isBusy) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(app.read(chatProvider).error, isNull);
    }
    final id = app.read(chatProvider).conversationId!;
    final saved = await db.messagesOf(id);
    for (final message in saved) {
      // ignore: avoid_print
      print(
        '${message.role}: ${message.content} '
        '[${message.tokensPerSec?.toStringAsFixed(1)} tok/s, '
        '${message.ttftMs} ms]',
      );
    }
    expect(saved, hasLength(4));
    expect(saved.last.content.toLowerCase(), contains('zed'));
  }, skip: skip);

  test('writes documents for people who ask for a PDF', () async {
    await app
        .read(modelHubProvider.notifier)
        .download(catalogModelById('smollm2-360m-q4km')!);
    final chat = app.read(chatProvider.notifier);
    for (final request in [
      'Create a PDF about photosynthesis',
      'I am a student. Make me a pdf on the causes of World War 1 please',
    ]) {
      chat.newChat();
      expect(await chat.send(request), isTrue);
      while (app.read(chatProvider).isBusy) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(app.read(chatProvider).error, isNull);
      final saved = await db.messagesOf(app.read(chatProvider).conversationId!);
      final draft = pdfFor(saved, 1)!;
      final path = '$folder/${draft.fileName}';
      File(path).writeAsBytesSync(await buildPdf(draft, testPdfFonts()));
      // ignore: avoid_print
      print('$request -> $path\n${saved.last.content}');
      expect(saved.last.content.toLowerCase(), isNot(contains('pdf')));
      expect(saved.last.content.length, greaterThan(400));
    }
  }, skip: skip);

  test('describes a real photo and answers a follow-up', () async {
    final model = catalogModelById('smolvlm2-500m-q8')!;
    await app.read(modelHubProvider.notifier).download(model);
    expect(app.read(modelHubProvider)[model.id]?.error, isNull);
    final installed = (await db.watchModels().first).firstWhere(
      (m) => m.id == model.id,
    );
    await db.setActiveModel(installed);

    final chat = app.read(chatProvider.notifier)..newChat();
    Future<String> ask(String text, {Uint8List? photo}) async {
      expect(await chat.send(text, photo: photo), isTrue);
      while (app.read(chatProvider).isBusy) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(app.read(chatProvider).error, isNull);
      final id = app.read(chatProvider).conversationId!;
      final reply = (await db.messagesOf(id)).last;
      // ignore: avoid_print
      print('$text -> ${reply.content} [${reply.ttftMs} ms, ${rss()}]');
      return reply.content.toLowerCase();
    }

    final fox = File('test/e2e/fox.png').readAsBytesSync();
    expect(
      await ask('What animal is in this photo?', photo: fox),
      contains('fox'),
    );
    expect(
      await ask('What is on the ground around it?'),
      anyOf(contains('lea'), contains('autumn')),
    );
  }, skip: skip);

  test('enhances a prompt, swaps engines and renders an image', () async {
    final runtime = await ImageGenerationEngine.checkRuntime();
    if (!runtime.isSupported) {
      // On Apple hosts the engine is linked into the built app, not into
      // `flutter test`.
      markTestSkipped('No image engine here: ${runtime.unsupportedReason}');
      return;
    }
    final model = catalogModelById('sdxs-512-q8')!;
    await app.read(modelHubProvider.notifier).download(model);
    expect(app.read(modelHubProvider)[model.id]?.error, isNull);

    // ignore: avoid_print
    print('RSS with text model: ${rss()}');
    final studio = app.read(imageStudioProvider.notifier)
      ..setPrompt('a red fox in autumn leaves')
      ..setSeed(7);
    final phases = <String>{};
    app.listen(imageStudioProvider, (_, next) => phases.add(next.status));
    await studio.generate(enhanceFirst: true);

    final state = app.read(imageStudioProvider);
    expect(state.error, isNull);
    final orchestrator = app.read(orchestratorProvider);
    expect(orchestrator.active, ActiveEngine.diffusion);
    expect(orchestrator.llm.isLoaded, isFalse);

    final path = paths.imagePath(state.result!.imagePath);
    // ignore: avoid_print
    print('RSS with image model: ${rss()}\nphases: $phases\nimage: $path');
    expect(readPngText(File(path).readAsBytesSync()), contains('parameters'));

    await orchestrator.unloadAll();
    // ignore: avoid_print
    print('RSS after unload: ${rss()}');
  }, skip: skip);
}
