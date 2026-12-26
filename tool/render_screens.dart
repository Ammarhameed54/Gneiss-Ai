import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gneissai/core/db/database.dart';
import 'package:gneissai/core/providers.dart';
import 'package:gneissai/features/chat/chat_controller.dart';
import 'package:gneissai/features/home_shell.dart';
import 'package:gneissai/features/image_studio/image_studio_controller.dart';
import 'package:gneissai/features/model_hub/models_screen.dart';
import 'package:gneissai/main.dart';
import 'package:material_ui/material_ui.dart';

import '../test/fakes.dart';

const _timeout = Timeout(Duration(minutes: 2));

/// Saves a picture of every screen, with sample data and fake engines.
///
///   SHOTS_DIR=/some/folder flutter test tool/render_screens.dart
void main() {
  final folder = Platform.environment['SHOTS_DIR'] ?? 'build/screens';

  setUpAll(() async {
    Directory(folder).createSync(recursive: true);
    final cache =
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    for (final (family, path) in [
      ('Roboto', '$cache/Roboto-Regular.ttf'),
      ('MaterialIcons', '$cache/MaterialIcons-Regular.otf'),
      ('Bricolage Grotesque', 'assets/fonts/BricolageGrotesque.ttf'),
    ]) {
      final bytes = File(path).readAsBytesSync();
      await (FontLoader(
        family,
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('render ${brightness.name}', timeout: _timeout, (tester) async {
      tester.view
        ..physicalSize = const Size(824, 1784)
        ..devicePixelRatio = 2;
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);

      final app = TestApp();
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: UncontrolledProviderScope(
            container: app.container,
            child: const StudioApp(),
          ),
        ),
      );

      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 350));
        }
      }

      Future<void> shot(String name) async {
        await settle();
        await tester.runAsync(() async {
          final render =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await render.toImage(pixelRatio: 1.5);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          File('$folder/${name}_${brightness.name}.png')
              .writeAsBytesSync(data!.buffer.asUint8List());
        });
      }

      void show(HomeTab tab) =>
          app.container.read(homeTabProvider.notifier).show(tab);

      await shot('1_onboarding');
      await tester.tap(find.text('Continue'));
      await shot('2_notice');
      await tester.tap(find.text('I understand'));
      await shot('2_setup');
      await tester.drive(
        app.container.read(settingsProvider.notifier).completeOnboarding(),
      );
      await shot('3_chat_empty');

      late int chatId;
      Future<void> seedChats() async {
        await app.addModel('qwen2.5-1.5b-q4km', 'llm');
        await app.addModel('sdxs-512-q8', 'diffusion');
        await (app.db.update(app.db.models)..where((m) => m.type.equals('llm')))
            .write(const ModelsCompanion(sizeBytes: Value(1117320736)));
        await (app.db.update(app.db.models)
              ..where((m) => m.type.equals('diffusion')))
            .write(const ModelsCompanion(sizeBytes: Value(682847200)));
        for (final (title, age) in [
          ('Packing list for the mountains', 40),
          ('Polite email to the landlord', 4),
          ('Names for a small bakery', 1),
          ('Learn to juggle in a week', 3),
          ('Birthday poem for Mum', 5),
          ('Is this contract fair?', 5),
          ('Bread that never rises', 45),
        ]) {
          final id = await app.db.createConversation(title, 's');
          await (app.db.update(
            app.db.conversations,
          )..where((c) => c.id.equals(id))).write(
            ConversationsCompanion(
              updatedAt: Value(DateTime.now().subtract(Duration(days: age))),
            ),
          );
        }
        chatId = await app.db.createConversation(
          'Why do rocks have stripes?',
          's',
        );
        await app.db.addMessage(chatId, 'user', 'Why do rocks have stripes?');
        await app.db.addMessage(
          chatId,
          'assistant',
          'Stripes usually record how a rock formed.\n\nIn sandstone they are '
              'layers of sediment laid down over time. In gneiss, heat and '
              'pressure sorted the minerals into light and dark bands, then '
              'folded them.',
          tokensPerSec: 8.4,
          ttftMs: 900,
        );
        await app.container.read(settingsProvider.notifier).setTelemetry(true);
        app.container
            .read(chatProvider.notifier)
            .open(await app.db.conversation(chatId));
      }

      await tester.drive(seedChats());
      await shot('4_chat');

      app.llm
        ..reply = ['Look for quartz and feldspar in the pale bands', '.']
        ..gate = Completer();
      await tester.drive(
        app.container
            .read(chatProvider.notifier)
            .send('Which minerals are the light ones?'),
      );
      await shot('5_chat_writing');
      app.llm.gate!.complete();
      await settle();

      app.llm
        ..reply = [
          '# Why rocks have stripes\n\n## Sediment\n\nSand and mud settle in '
              '**layers**, the oldest at the bottom.\n\n## Heat\n\n- Minerals '
              'separate\n- Pressure folds them',
        ]
        ..gate = null;
      await tester.drive(
        app.container
            .read(chatProvider.notifier)
            .send('Create a PDF about striped rocks'),
      );
      await shot('5_chat_pdf');
      await tester.tap(find.byTooltip('Your chats'));
      await shot('6_history');
      await tester.pageBack();
      await settle();

      show(HomeTab.studio);
      final studio = app.container.read(imageStudioProvider.notifier)
        ..setPrompt('Cyberpunk street in the rain, neon signs, wet asphalt');
      await shot('7_studio');
      app.diffusion.gate = Completer();
      unawaited(studio.generate());
      await shot('8_studio_rendering');
      app.diffusion.gate!.complete();
      await settle();

      Future<void> seedGallery() async {
        final art = File('assets/brand/icon.png');
        for (final (index, (width, height)) in [
          (512, 512),
          (384, 512),
          (512, 384),
          (384, 512),
          (512, 512),
        ].indexed) {
          final name = 'sample$index.png';
          if (art.existsSync()) art.copySync(app.paths.imagePath(name));
          await app.db.addImage(
            GeneratedImagesCompanion.insert(
              prompt: 'Sample',
              negativePrompt: '',
              imagePath: name,
              seed: index,
              steps: 1,
              cfgScale: 1,
              width: width,
              height: height,
              modelName: 'SDXS 512',
            ),
          );
        }
      }

      await tester.drive(seedGallery());
      show(HomeTab.gallery);
      await shot('9_gallery');
      show(HomeTab.models);
      await shot('10_models');
      await tester.scrollUntilVisible(
        find.text('What not to use AI for'),
        400,
        scrollable: find
            .descendant(
              of: find.byType(ModelsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await shot('11_chat_settings');

      await tester.pumpWidget(const SizedBox());
      await tester.drive(app.dispose());
      await tester.pump(const Duration(seconds: 1));
    });
  }
}
