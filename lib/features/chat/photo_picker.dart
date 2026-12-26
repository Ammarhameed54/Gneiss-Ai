import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Opens the camera or the photo library. Null means nothing was chosen.
final photoPickerProvider = Provider<Future<Uint8List?> Function(ImageSource)>(
  (ref) =>
      (source) async => _take(await ImagePicker().pickImage(source: source)),
);

/// Android may close the app while the camera is open. This is the photo that
/// was taken in that case.
final recoveredPhotoProvider = FutureProvider<Uint8List?>((ref) async {
  if (!Platform.isAndroid) return null;
  final lost = await ImagePicker().retrieveLostData();
  return _take(lost.files?.firstOrNull);
});

/// Reads the picture and removes the picker's temporary copy, which would
/// otherwise stay behind with its GPS position.
Future<Uint8List?> _take(XFile? picked) async {
  if (picked == null) return null;
  final bytes = await picked.readAsBytes();
  final temporary = [
    Directory.systemTemp.path,
    (await getTemporaryDirectory()).path,
  ];
  if (temporary.any((folder) => p.isWithin(folder, picked.path))) {
    await File(picked.path).delete();
  }
  return bytes;
}
