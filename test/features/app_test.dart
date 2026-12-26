import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gneissai/core/providers.dart';
import 'package:gneissai/core/utils/device_profile.dart';
import 'package:gneissai/core/utils/pdf_document.dart';
import 'package:gneissai/features/chat/pdf_card.dart';
import 'package:gneissai/features/fold_nav_bar.dart';
import 'package:gneissai/features/model_hub/models_screen.dart';
import 'package:gneissai/main.dart';
import 'package:material_ui/material_ui.dart';

import '../fakes.dart';

const _timeout = Timeout(Duration(minutes: 1));

void main() {
  testWidgets('onboarding leads to the four tabs', timeout: _timeout, (
    tester,
  ) async {
    final app = TestApp();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: app.container,
        child: const StudioApp(),
      ),
    );
    expect(find.textContaining('100% offline AI'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('AI gets things wrong'), findsOneWidget);
    await tester.tap(find.text('I understand'));
    await tester.pumpAndSettle();
    expect(find.text('Qwen 2.5 1.5B'), findsOneWidget);
    expect(find.text('Best fit for this phone'), findsOneWidget);

    await tester.tap(find.text('Choose a model later'));
    await tester.pumpAndSettle();
    expect(find.text('What’s on your mind?'), findsOneWidget);

    // The keyboard must not come back with the chat when history closes.
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(find.byTooltip('Your chats'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);

    // Without a model that can see, the photo button explains what to do.
    await tester.tap(find.byTooltip('Add a photo'));
    await tester.pumpAndSettle();
    expect(find.text('Photos need another model'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Not for medical'), findsOneWidget);

    // With one installed, the button switches to it and says so once.
    await tester.drive(app.addModel('plain', 'llm'));
    await tester.drive(app.addModel('seeing', 'llm', photoReader: 'eye.gguf'));
    for (final switched in [findsOneWidget, findsNothing]) {
      await tester.tap(find.byTooltip('Add a photo'));
      await tester.pumpAndSettle();
      expect(find.text('Take a photo').hitTestable(), findsOneWidget);
      expect(find.textContaining('Switched to seeing').hitTestable(), switched);
      await tester.tapAt(const Offset(400, 20));
      await tester.pumpAndSettle();
    }

    for (final (tab, content) in [
      ('Image', 'Generate Image'),
      ('Gallery', 'No images yet'),
      ('Models', 'Unload All Models'),
    ]) {
      await tester.tap(
        find.descendant(of: find.byType(FoldNavBar), matching: find.text(tab)),
      );
      await tester.pumpAndSettle();
      expect(find.text(content), findsWidgets);
    }

    // Settings speak of words, not tokens.
    await tester.scrollUntilVisible(
      find.text('Reply length: about 400 words'),
      400,
      scrollable: find
          .descendant(
            of: find.byType(ModelsScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Memory: about 1,500 words'), findsOneWidget);

    // Drift closes its streams on a timer; let it run before the test ends.
    await tester.pumpWidget(const SizedBox());
    await tester.drive(app.dispose());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a PDF is offered only when asked for', timeout: _timeout, (
    tester,
  ) async {
    final written = <PdfDraft>[];
    final app = TestApp(
      overrides: [
        pdfWriterProvider.overrideWithValue((draft) async {
          written.add(draft);
          throw const PdfAlphabetException();
        }),
      ],
    );
    final settings = app.container.read(settingsProvider.notifier);
    await tester.drive(settings.completeOnboarding());
    await tester.drive(settings.acceptNotice());
    await tester.drive(app.addModel('m', 'llm'));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: app.container,
        child: const StudioApp(),
      ),
    );
    Future<void> say(String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.tap(find.byTooltip('Send'));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    app.llm.reply = ['## Rocks\n', '- **Hard** and old\n2 ** 3 * 4'];
    await say('Tell me about rocks');
    expect(find.text('Rocks\n•  Hard and old\n2 ** 3 * 4'), findsOneWidget);
    expect(find.byType(PdfCard), findsNothing);

    await say('Save that as a PDF');
    expect(find.byType(PdfCard), findsOneWidget);
    expect(find.text('Rocks.pdf'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(written.single.title, 'Rocks');
    expect(find.textContaining("This PDF can't be made"), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.drive(app.dispose());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('people from before the notice see it once', timeout: _timeout, (
    tester,
  ) async {
    final app = TestApp();
    await tester.drive(
      app.container.read(settingsProvider.notifier).completeOnboarding(),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: app.container,
        child: const StudioApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('I understand'));
    await tester.pumpAndSettle();
    expect(find.text('What’s on your mind?'), findsOneWidget);
    expect(
      (await tester.drive(app.db.allSettings()))['notice'],
      AppSettings.noticeVersion,
    );

    await tester.pumpWidget(const SizedBox());
    await tester.drive(app.dispose());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
    'a phone that cannot make images offers only chat',
    timeout: _timeout,
    (tester) async {
      final app = TestApp(
        device: const DeviceProfile(
          physicalRamMb: 7640,
          availableRamMb: 2800,
          freeDiskBytes: 20000000000,
          canMakeImages: false,
        ),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: app.container,
          child: const StudioApp(),
        ),
      );
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('I understand'));
      await tester.pumpAndSettle();
      expect(find.text('Qwen 2.5 1.5B'), findsOneWidget);
      expect(find.text('SDXS 512'), findsNothing);

      await tester.tap(find.text('Choose a model later'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Send to Image Studio'), findsNothing);
      await tester.tap(find.text('Image'));
      await tester.pumpAndSettle();
      expect(find.text("This phone can't make images"), findsOneWidget);
      expect(find.text('Generate Image'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.drive(app.dispose());
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
