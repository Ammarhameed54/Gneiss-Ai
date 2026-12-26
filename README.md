# Gneiss Ai

A private AI app for Android and iPhone. It chats, answers questions about
photos, makes images and writes PDFs, all on the phone itself. There is no
account, no server and no tracking. The internet is used only to download AI
models.

| | | | |
| --- | --- | --- | --- |
| ![Welcome screen](docs/screenshots/onboarding.png) | ![A chat reply with a PDF to save](docs/screenshots/chat.png) | ![Image Studio making an image](docs/screenshots/images.png) | ![The list of models](docs/screenshots/models.png) |

These screens show sample data. `tool/render_screens.dart` draws them.

## What it does

- **Chat** with streamed replies, saved history and presets for common jobs.
- **Photos:** attach one and ask about it.
- **Images** from a description, with a gallery for the results.
- **PDFs:** ask for one in the chat, then save or share it.
- **Models:** pick which ones to download. Interrupted downloads resume, and
  every file is checked against its SHA-256.

AI replies can be wrong. Don't use the app for medical, legal, money or safety
decisions, or in an emergency.

## Status

This is an early version. Chat and photo questions have been tested on an
Android phone. Making images and the iPhone app have had much less testing.
Reports from other phones are welcome.

## Which phones work

| | Chat | Making images |
| --- | --- | --- |
| Android | Android 7.0, 64-bit (arm64) | Also an Armv8.2 processor with dot product and fp16 |
| iPhone | iOS 16.4 | iOS 16.4 |

The prebuilt image engine is compiled for Armv8.2, so on older processors the
app offers only chat. On Android, images are made on the processor, not the
graphics chip, because that is all the prebuilt engine supports there.

## Models

No models are included in this repository or in the app. Each one downloads
from Hugging Face and has its own licence, separate from this code. Some limit
what you may use them for, so read the terms before using one commercially.

| Model | For | Download | Phone memory | Licence |
| --- | --- | --- | --- | --- |
| SmolLM2 360M | Chat | 271 MB | 2 GB | Apache 2.0 |
| SmolVLM2 500M | Chat, photos | 546 MB | 3 GB | Apache 2.0 |
| Llama 3.2 1B | Chat | 808 MB | 4 GB | Llama 3.2 Community |
| Qwen 2.5 1.5B | Chat | 1.1 GB | 6 GB | Apache 2.0 |
| Qwen3-VL 2B | Chat, photos | 1.6 GB | 8 GB | Apache 2.0 |
| Llama 3.2 3B | Chat | 2.0 GB | 8 GB | Llama 3.2 Community |
| SDXS 512 | Images | 683 MB | 4 GB | OpenRAIL++ |
| SD-Turbo | Images | 2.0 GB | 6 GB | Stability AI |
| Stable Diffusion 1.5 | Images | 1.6 GB | 6 GB | CreativeML OpenRAIL-M |

`lib/core/ai/model_catalog.dart` has the exact source of each file.

## Run

```sh
flutter pub get
dart run build_runner build      # after changing lib/core/db/database.dart
flutter run --release            # debug builds run the UI much more slowly
```

The first build for each platform downloads prebuilt llama.cpp and
stable-diffusion.cpp libraries. Run `flutter clean` once after changing the
`hooks:` section of `pubspec.yaml`.

To run on an iPhone, open `ios/Runner.xcworkspace` in Xcode and choose your own
team under Signing & Capabilities. Release builds for Android are signed with
the debug key, so set up your own key before publishing one.

## Photos in chat

Two text models can look at photos: SmolVLM2 500M and Qwen3-VL 2B. Each needs a
second file, the `photoReader` in `model_catalog.dart`, which downloads with it.

- `core/utils/photo.dart` turns photos upright, shrinks them and drops hidden
  data such as the GPS position. The chat keeps a 1024-pixel copy.
- The model gets a smaller copy, set by `maxEdge`. SmolVLM2 cuts anything above
  512 pixels into tiles, and each tile costs seconds on a phone.
- Only the newest photo goes to the model, because the engine reads it again
  for every reply.

## PDFs

A reply gets Save and Share buttons only when the message before it asks for a
PDF. The whole feature works offline.

- `features/chat/pdf_request.dart` decides what counts as asking, in English:
  something new ("a PDF about volcanoes"), the last answer ("save that as a
  PDF") or the whole chat. The model is asked for a "document", because small
  models refuse to make files.
- `core/utils/pdf_document.dart` lays Markdown out on A4 pages. The fonts in
  `assets/pdf` cover Latin, Greek and Cyrillic; other alphabets are refused
  with a message.
- `MainActivity.kt` opens Android's "save to" screen. On iPhone the share sheet
  has "Save to Files".

## The notice

`features/notice_screen.dart` says what the AI must not be used for: health,
legal, money, safety and emergencies. Everyone accepts it once. Raise
`AppSettings.noticeVersion` after changing the text to ask everyone again.

## Structure

| Path | Purpose |
| --- | --- |
| `lib/core/ai/memory_orchestrator.dart` | Keeps at most one engine in RAM |
| `lib/core/ai/llm_service.dart` | Text engine |
| `lib/core/ai/diffusion_service.dart` | Image engine |
| `lib/core/ai/model_catalog.dart` | Downloadable models, pinned by revision and SHA-256 |
| `lib/core/db/` | Drift tables and queries |
| `lib/core/design/` | Theme, rock layers, and the stone drawn from each chat or image seed |
| `lib/features/` | Onboarding, chat and its history, image studio, gallery and model hub |

Load models only through `MemoryOrchestrator`. Calling an engine's `load()`
directly can put two models in RAM and get the app killed.

## Changing the database

Raise `schemaVersion`, add a step to `onUpgrade`, and save the old layout in
`test/core/schemas/` for an upgrade test. Phones already hold version 2 data.

## Test

```sh
flutter test
GNEISSAI_E2E_DIR=/some/folder flutter test test/e2e   # real models, about 1 GB
```

On a Mac the image part of the end-to-end test is skipped, because the image
engine is linked only into the built app. If chat times out while starting
the engine, macOS's Metal shader compiler may be stuck. Set
`GGML_METAL_DEVICES=0` to run on the CPU, as Android does.

## Artwork

```sh
flutter test tool/render_brand_assets.dart    # icon and splash sources
dart run flutter_launcher_icons
dart run flutter_native_splash:create
SHOTS_DIR=/some/folder flutter test tool/render_screens.dart   # screenshots
```

## Known limits

- Downloads continue only while the app is alive. An interrupted download
  resumes from where it stopped.
- The app understands requests for a PDF only in English.

## Licence

Copyright 2026 Ammar Hameed

The code is available under the [Apache License 2.0](LICENSE). You may use,
change and share it, including commercially, if you keep the licence and
copyright notices and say what you changed. The licence gives no rights to the
Gneiss Ai name.

The AI models and the bundled fonts are not covered by it. The models' licences
are listed [above](#models), and the fonts' are next to them in `assets/`.
