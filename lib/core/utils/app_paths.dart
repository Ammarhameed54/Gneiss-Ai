import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// App-private folders. Always rebuilt at launch, because iOS moves the app
/// container on update; the database stores only relative paths.
class AppPaths {
  const AppPaths({
    required this.models,
    required this.images,
    required this.photos,
  });

  final Directory models;

  /// Pictures the app made.
  final Directory images;

  /// Pictures the user showed the model in a chat.
  final Directory photos;

  static const _platform = MethodChannel('gneissai/platform');

  static Future<AppPaths> create() async {
    final root = await getApplicationSupportDirectory();
    final paths = AppPaths(
      models: Directory(p.join(root.path, 'models')),
      images: Directory(p.join(root.path, 'images')),
      photos: Directory(p.join(root.path, 'photos')),
    );
    await paths.models.create(recursive: true);
    await paths.images.create(recursive: true);
    await paths.photos.create(recursive: true);
    // Android excludes them through backup_rules.xml.
    if (Platform.isIOS) {
      for (final directory in [paths.models, paths.images, paths.photos]) {
        await _platform.invokeMethod<void>('excludeFromBackup', directory.path);
      }
    }
    return paths;
  }

  String modelPath(String relative) => p.join(models.path, relative);
  String imagePath(String name) => p.join(images.path, name);
  String photoPath(String name) => p.join(photos.path, name);
}
