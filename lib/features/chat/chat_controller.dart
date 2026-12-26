import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/engines.dart';
import '../../core/ai/model_catalog.dart';
import '../../core/ai/prompts.dart';
import '../../core/db/database.dart';
import '../../core/providers.dart';
import '../../core/utils/photo.dart';
import '../image_studio/image_studio_controller.dart';
import 'pdf_request.dart';

class ChatState {
  const ChatState({
    this.conversationId,
    this.preset,
    this.isBusy = false,
    this.isLoadingModel = false,
    this.isReadingPhoto = false,
    this.streaming = '',
    this.error,
  });

  final int? conversationId;
  final ChatPreset? preset;
  final bool isBusy;
  final bool isLoadingModel;

  /// Whether the model is looking at a photo, which takes a while.
  final bool isReadingPhoto;

  /// The reply so far, until it is saved.
  final String streaming;
  final String? error;

  ChatState copyWith({
    int? conversationId,
    bool? isBusy,
    bool? isLoadingModel,
    bool? isReadingPhoto,
    String? streaming,
    String? error,
  }) => ChatState(
    conversationId: conversationId ?? this.conversationId,
    preset: preset,
    isBusy: isBusy ?? this.isBusy,
    isLoadingModel: isLoadingModel ?? this.isLoadingModel,
    isReadingPhoto: isReadingPhoto ?? this.isReadingPhoto,
    streaming: streaming ?? this.streaming,
    error: error,
  );
}

class ChatController extends Notifier<ChatState> {
  LlmEngine? _running;
  bool _stopRequested = false;

  /// Smallest context that fits a photo, a question and an answer.
  static const _photoContext = 2048;

  /// Documents may be longer than a normal reply.
  static const _documentTokens = 1024;

  @override
  ChatState build() => const ChatState();

  void newChat() {
    if (!state.isBusy) state = ChatState(preset: state.preset);
  }

  void open(Conversation conversation) {
    if (state.isBusy) return;
    state = ChatState(
      conversationId: conversation.id,
      preset: ChatPreset.values
          .where((p) => p.systemPrompt == conversation.systemPrompt)
          .firstOrNull,
    );
  }

  /// Presets change the system prompt, so switching starts a new conversation.
  void selectPreset(ChatPreset? preset) {
    if (!state.isBusy) state = ChatState(preset: preset);
  }

  Future<void> deleteConversation(int id) async {
    if (state.isBusy && state.conversationId == id) return;
    final photos = await ref.read(databaseProvider).deleteConversation(id);
    for (final photo in photos) {
      final file = File(ref.read(pathsProvider).photoPath(photo));
      if (await file.exists()) await file.delete();
    }
    if (state.conversationId == id) state = ChatState(preset: state.preset);
  }

  void stop() {
    _stopRequested = true;
    _running?.stop();
  }

  /// Sends [text], about [photo] if there is one. Returns false when the
  /// message was not accepted and should stay in the input box.
  Future<bool> send(String text, {Uint8List? photo}) async {
    final message = text.trim().isEmpty && photo != null
        ? 'What is in this photo?'
        : text.trim();
    if (message.isEmpty || state.isBusy) return false;
    if (ref.read(imageStudioProvider).isBusy) {
      state = state.copyWith(
        error: 'An image is being made. Wait for it or cancel it first.',
      );
      return false;
    }
    _stopRequested = false;
    state = state.copyWith(isBusy: true, isLoadingModel: true, streaming: '');

    final db = ref.read(databaseProvider);
    final model = await db.activeModel('llm');
    if (model == null) {
      state = state.copyWith(
        isBusy: false,
        isLoadingModel: false,
        error: 'Download a text model in the Models tab to start chatting.',
      );
      return false;
    }
    if (photo != null && model.photoReaderPath == null) {
      state = state.copyWith(
        isBusy: false,
        isLoadingModel: false,
        error: '${model.name} can\'t see photos. Pick one that can in Models.',
      );
      return false;
    }
    String? photoName;
    if (photo != null) {
      photoName = '${DateTime.now().microsecondsSinceEpoch}.png';
      await File(ref.read(pathsProvider).photoPath(photoName))
          .writeAsBytes(photo);
    }

    final conversationId =
        state.conversationId ??
        await db.createConversation(
          message.length > 48 ? '${message.substring(0, 48)}…' : message,
          state.preset?.systemPrompt ?? defaultSystemPrompt,
        );
    await db.addMessage(conversationId, 'user', message, photo: photoName);
    state = state.copyWith(conversationId: conversationId);
    unawaited(_reply(conversationId, model));
    return true;
  }

  Future<void> _reply(int conversationId, InstalledModel model) async {
    final db = ref.read(databaseProvider);
    var settings = ref.read(settingsProvider).llm;
    final reply = StringBuffer();
    final clock = Stopwatch();
    Duration? firstToken;
    Timer? flush;
    String? error;
    try {
      final conversation = await db.conversation(conversationId);
      final history = await db.messagesOf(conversationId);
      if (appReplyTo(history) case final text?) {
        await db.addMessage(conversationId, 'assistant', text);
        return;
      }
      final wantsPdf = pdfRequestAt(history, history.length - 1) != null;
      if (wantsPdf) {
        settings = LlmSettings(
          contextSize: settings.contextSize,
          temperature: settings.temperature,
          maxTokens: math.max(
            settings.maxTokens,
            math.min(_documentTokens, settings.contextSize ~/ 2),
          ),
        );
      }
      final engine = await ref
          .read(orchestratorProvider)
          .acquireLlm(
            ref.read(pathsProvider).modelPath(model.filePath),
            contextSize: model.photoReaderPath == null
                ? settings.contextSize
                : math.max(settings.contextSize, _photoContext),
            photoReaderPath: switch (model.photoReaderPath) {
              null => null,
              final path => ref.read(pathsProvider).modelPath(path),
            },
          );
      if (_stopRequested) return;
      _running = engine;
      final turns = await _turns(withoutPdfTalk(history), model);
      if (wantsPdf) {
        final last = turns.removeLast();
        turns.add(
          ChatTurn(
            last.role,
            asDocumentRequest(last.content),
            photo: last.photo,
          ),
        );
      }
      state = state.copyWith(
        isLoadingModel: false,
        isReadingPhoto: turns.any((turn) => turn.photo != null),
      );
      clock.start();
      final stream = engine.chat([
        ChatTurn(
          'system',
          wantsPdf && conversation.systemPrompt == defaultSystemPrompt
              ? documentSystemPrompt
              : conversation.systemPrompt,
        ),
        ...turns,
      ], settings);
      await for (final text in stream) {
        firstToken ??= clock.elapsed;
        reply.write(text);
        // Repaint at a steady rate rather than once per token.
        flush ??= Timer(const Duration(milliseconds: 50), () {
          flush = null;
          if (ref.mounted) state = state.copyWith(streaming: reply.toString());
        });
      }
    } catch (failure) {
      if (!_stopRequested) error = 'The model stopped: $failure';
    } finally {
      clock.stop();
      flush?.cancel();
      _running = null;
      await _save(conversationId, reply.toString(), clock.elapsed, firstToken);
      if (ref.mounted) {
        state = state.copyWith(
          isBusy: false,
          isLoadingModel: false,
          isReadingPhoto: false,
          streaming: '',
          error: error,
        );
      }
    }
  }

  /// The conversation as the model gets it. Photos are read again for every
  /// reply, so only the newest one is shown to the model.
  Future<List<ChatTurn>> _turns(
    List<Message> history,
    InstalledModel model,
  ) async {
    final reader = model.photoReaderPath == null
        ? null
        : catalogModelById(model.id)?.photoReader;
    final newest = reader == null
        ? null
        : history.where((message) => message.photo != null).lastOrNull;
    final turns = <ChatTurn>[];
    for (final message in history) {
      if (message.photo == null) {
        turns.add(ChatTurn(message.role, message.content));
        continue;
      }
      final file = File(ref.read(pathsProvider).photoPath(message.photo!));
      if (message.id == newest?.id && await file.exists()) {
        final bytes = await file.readAsBytes();
        turns.add(
          ChatTurn(
            message.role,
            message.content,
            photo: await shrinkPhoto(bytes, reader!.maxEdge),
          ),
        );
      } else {
        // Without this the model makes up what the photo showed.
        turns.add(
          ChatTurn(
            message.role,
            '${message.content}\n(This was about a photo you can no longer see.)',
          ),
        );
      }
    }
    return turns;
  }

  Future<void> _save(
    int conversationId,
    String reply,
    Duration total,
    Duration? firstToken,
  ) async {
    final text = reply.trim();
    if (text.isEmpty || firstToken == null) return;
    double? speed;
    try {
      final tokens = await ref.read(orchestratorProvider).llm.countTokens(text);
      final decoding = (total - firstToken).inMilliseconds;
      if (tokens > 1 && decoding > 0) speed = (tokens - 1) * 1000 / decoding;
    } catch (_) {
      // Telemetry is optional; the reply itself must still be saved.
    }
    await ref
        .read(databaseProvider)
        .addMessage(
          conversationId,
          'assistant',
          text,
          tokensPerSec: speed,
          ttftMs: firstToken.inMilliseconds,
        );
  }
}

final chatProvider = NotifierProvider<ChatController, ChatState>(
  ChatController.new,
);

/// Conversations matching a search; an empty search lists all of them.
final conversationsProvider = StreamProvider.autoDispose
    .family<List<Conversation>, String>(
      (ref, search) =>
          ref.watch(databaseProvider).watchConversations(search: search),
    );

final messagesProvider = StreamProvider.autoDispose.family<List<Message>, int>(
  (ref, id) => ref.watch(databaseProvider).watchMessages(id),
);
