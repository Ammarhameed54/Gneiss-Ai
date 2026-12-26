import 'dart:convert';
import 'dart:typed_data';

const _signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

/// Adds UTF-8 text entries (PNG iTXt chunks) straight after the header.
Uint8List embedPngText(Uint8List png, Map<String, String> entries) {
  _checkSignature(png);
  final headerEnd = 8 + 12 + ByteData.sublistView(png, 8, 12).getUint32(0);
  final out = BytesBuilder(copy: false)
    ..add(Uint8List.sublistView(png, 0, headerEnd));
  for (final MapEntry(:key, :value) in entries.entries) {
    // keyword, NUL, compression flag + method, empty language and translation.
    out.add(
      _chunk('iTXt', [
        ...latin1.encode(key),
        0,
        0,
        0,
        0,
        0,
        ...utf8.encode(value),
      ]),
    );
  }
  out.add(Uint8List.sublistView(png, headerEnd));
  return out.takeBytes();
}

/// Reads the entries written by [embedPngText].
Map<String, String> readPngText(Uint8List png) {
  _checkSignature(png);
  final entries = <String, String>{};
  final data = ByteData.sublistView(png);
  var offset = 8;
  while (offset + 12 <= png.length) {
    final length = data.getUint32(offset);
    final type = latin1.decode(png.sublist(offset + 4, offset + 8));
    if (type == 'iTXt') {
      final body = png.sublist(offset + 8, offset + 8 + length);
      final end = body.indexOf(0);
      entries[latin1.decode(body.sublist(0, end))] = utf8.decode(
        body.sublist(end + 5),
      );
    }
    offset += 12 + length;
  }
  return entries;
}

void _checkSignature(Uint8List png) {
  for (var i = 0; i < _signature.length; i++) {
    if (png.length <= i || png[i] != _signature[i]) {
      throw const FormatException('Not a PNG file.');
    }
  }
}

Uint8List _chunk(String type, List<int> body) {
  final typed = Uint8List.fromList([...latin1.encode(type), ...body]);
  final chunk = Uint8List(typed.length + 8);
  ByteData.sublistView(chunk)
    ..setUint32(0, body.length)
    ..setUint32(4 + typed.length, _crc32(typed));
  chunk.setRange(4, 4 + typed.length, typed);
  return chunk;
}

int _crc32(Uint8List bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}
