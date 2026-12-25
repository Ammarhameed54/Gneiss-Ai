import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

@DataClassName('InstalledModel')
class Models extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get type => text().check(type.isIn(['llm', 'diffusion']))();

  /// Relative to the models directory: iOS moves the app container on update.
  TextColumn get filePath => text()();
  IntColumn get sizeBytes => integer()();
  TextColumn get sha256 => text()();
  TextColumn get quantization => text()();
  BoolColumn get isActive => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class Conversations extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text()();
  TextColumn get systemPrompt => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

class Messages extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get conversationId =>
      integer().references(Conversations, #id, onDelete: KeyAction.cascade)();
  TextColumn get role =>
      text().check(role.isIn(['user', 'assistant', 'system']))();
  TextColumn get content => text()();
  RealColumn get tokensPerSec => real().nullable()();
  IntColumn get ttftMs => integer().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class GeneratedImages extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get prompt => text()();
  TextColumn get negativePrompt => text()();

  /// File name inside the images directory.
  TextColumn get imagePath => text()();
  IntColumn get seed => integer()();
  IntColumn get steps => integer()();
  RealColumn get cfgScale => real()();
  IntColumn get width => integer()();
  IntColumn get height => integer()();

  /// Cleared when the model is deleted; [modelName] keeps the label.
  TextColumn get modelId => text().nullable().references(
    Models,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get modelName => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

@DriftDatabase(
  tables: [Models, Conversations, Messages, GeneratedImages, Settings],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'gneissai'));

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
  );

  // Models
  Stream<List<InstalledModel>> watchModels() => select(models).watch();

  Future<InstalledModel?> activeModel(String type) =>
      (select(models)
            ..where((m) => m.type.equals(type) & m.isActive.equals(true)))
          .getSingleOrNull();

  /// Registers a verified download, activating it if its slot is empty.
  Future<void> registerModel(ModelsCompanion model) => transaction(() async {
    final active = await activeModel(model.type.value);
    await into(models).insertOnConflictUpdate(
      model.copyWith(
        isActive: Value(active == null || active.id == model.id.value),
      ),
    );
  });

  Future<void> setActiveModel(InstalledModel model) => transaction(() async {
    await (update(models)..where((m) => m.type.equals(model.type))).write(
      const ModelsCompanion(isActive: Value(false)),
    );
    await (update(models)..where((m) => m.id.equals(model.id))).write(
      const ModelsCompanion(isActive: Value(true)),
    );
  });

  /// Removes a model and promotes another one of the same type if it was active.
  Future<void> removeModel(InstalledModel model) => transaction(() async {
    await (delete(models)..where((m) => m.id.equals(model.id))).go();
    if (await activeModel(model.type) != null) return;
    final next =
        await (select(models)
              ..where((m) => m.type.equals(model.type))
              ..limit(1))
            .getSingleOrNull();
    if (next != null) await setActiveModel(next);
  });

  // Conversations
  Stream<List<Conversation>> watchConversations() =>
      (select(conversations)..orderBy([
            (c) => OrderingTerm.desc(c.updatedAt),
            (c) => OrderingTerm.desc(c.id),
          ]))
          .watch();

  Future<int> createConversation(String title, String systemPrompt) =>
      into(conversations).insert(
        ConversationsCompanion.insert(title: title, systemPrompt: systemPrompt),
      );

  Future<Conversation> conversation(int id) =>
      (select(conversations)..where((c) => c.id.equals(id))).getSingle();

  Future<void> deleteConversation(int id) =>
      (delete(conversations)..where((c) => c.id.equals(id))).go();

  Stream<List<Message>> watchMessages(int conversationId) =>
      _messages(conversationId).watch();

  Future<List<Message>> messagesOf(int conversationId) =>
      _messages(conversationId).get();

  SimpleSelectStatement<$MessagesTable, Message> _messages(int id) =>
      select(messages)
        ..where((m) => m.conversationId.equals(id))
        ..orderBy([(m) => OrderingTerm.asc(m.id)]);

  Future<int> addMessage(
    int conversationId,
    String role,
    String content, {
    double? tokensPerSec,
    int? ttftMs,
  }) => transaction(() async {
    final id = await into(messages).insert(
      MessagesCompanion.insert(
        conversationId: conversationId,
        role: role,
        content: content,
        tokensPerSec: Value(tokensPerSec),
        ttftMs: Value(ttftMs),
      ),
    );
    await (update(conversations)..where((c) => c.id.equals(conversationId)))
        .write(ConversationsCompanion(updatedAt: Value(DateTime.now())));
    return id;
  });

  // Images
  Stream<List<GeneratedImage>> watchImages() =>
      (select(generatedImages)..orderBy([(i) => OrderingTerm.desc(i.id)]))
          .watch();

  Future<GeneratedImage> addImage(GeneratedImagesCompanion image) =>
      into(generatedImages).insertReturning(image);

  Future<void> removeImage(int id) =>
      (delete(generatedImages)..where((i) => i.id.equals(id))).go();

  // Settings
  Future<Map<String, String>> allSettings() async => {
    for (final row in await select(settings).get()) row.key: row.value,
  };

  Future<void> putSetting(String key, String value) => into(
    settings,
  ).insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));
}
