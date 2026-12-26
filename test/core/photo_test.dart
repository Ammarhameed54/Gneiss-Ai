import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:gneissai/core/utils/photo.dart';

/// 48×24 pixels, marked “rotate 90° to view” the way phone cameras do.
final _sideways = base64Decode(
  '/9j/4QAiRXhpZgAASUkqAAgAAAABABIBAwABAAAABgAAAAAAAAD/wAARCAAYADADASIAAhEB'
  'AxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQA'
  'AAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0'
  'NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZ'
  'mqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3'
  '+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQA'
  'AQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygp'
  'KjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaX'
  'mJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3'
  '+Pn6/9sAQwACAgICAgIDAgIDBQMDAwUGBQUFBQYIBgYGBgYICggICAgICAoKCgoKCgoKDAwM'
  'DAwMDg4ODg4PDw8PDw8PDw8P/9sAQwECAgIEBAQHBAQHEAsJCxAQEBAQEBAQEBAQEBAQEBAQ'
  'EBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQ/90ABAAD/9oADAMBAAIRAxEAPwD8'
  '6/itq3h/UtUs7rTLkC4t1Mfkx5ZIxu3cE4xkk4UDA9q9/wDhx43lstGWS7kkKeWOUBLFh/CV'
  'BByRUUHhLwrZpPe6kEgKbXJLRq21jyxBycDByayNV8VfCnS0Js9ftbi9EqrEgmG/bng+3pwa'
  '/KJ4uhWwyw8Iykl8z9hnldejifb1ZRi38r/15HjGo6f4ku/EV5q0Ol3EaXE7yhWXkBm3D8a9'
  'u+LXjjWda8K6VoVpZ3MwWKO4umaN9qBPkAPHHzZyemeOtdZ4P/aD0jQLO6ubywtX8gN5YZUV'
  'GVerliCWAPXGa39L+L+keMdU0/xXovi7w9peqraSWZjhlurZ5Yp5PMNrJCLeQSDdyO+TWdCr'
  'PGTU3h23S+Hbfpf/ADMMflscHG0cRH95vfTTrb/I818E6fqB8M2l5f8A7xrg5XI4UE4VR6Hj'
  '610/iK01HTfD1xqWoWLQWFkTKzYA2noOOCGJwBnv71714J8Yzaab7xlrelWBvIY2h0+R1nlV'
  'nZMb0hMY8tjnBcAZXOWUZr5w8aaN40+IWU1rWLm7t5J8ukSrgzMT8xwoDY9DjHbNeNTwlGrN'
  'zxMeRt7eXk1ufXYbiTOMGoxwNdyjCz76+aez033a02P/0PljV/Di2UFrFq9+8EeqoMpPGzux'
  'I6+WgbaDjknIxkgmorv9nPQbm20/xNo2pW8d+u11S3VIGZpR8uzzAgkBXocdc8V2XxT/AOQt'
  '4e/69Yf/AEW9dxpv/IP8Lf8AXKw/9BNfytWznF0MPCtSqNN3utLPddj+36uUYSvVlCpSTs1Z'
  '9Vs9PmfLHjz4Iat4xuIZb2/VNWtgYU+1SgQrFHJkozIuMyM2FwM+pPAGrqnw61641Tw9LZxa'
  'dpN94fmknWGIO6LhVyBJbxZB44BBwcDjNe7eJf8AkKT/APXwn/pQtNh/5Gu8/wB+b/2WvfwH'
  'EuL5YR5vhTa02vuvT+u9/OxHAmX1nKco61Lc23R6Pa6fpv1vZWsx2moiU6Q832e/uZo5gMZa'
  'RJIyVKZCSMNw2qSpAwB1zVmG6gks2vXaE2bTbZzu/coFIMokUr8hQqCcrwT15rV1T/krPh3/'
  'AK8tO/8ARklefw/8k+8Vf9fWqf8AoYryYLmbv0t+KOjGyVOXJFK2v5n/2Q==',
);

Future<(int, int)> _sizeOf(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  final image = (await codec.getNextFrame()).image;
  return (image.width, image.height);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('turns a sideways camera photo upright', () async {
    final png = await shrinkPhoto(_sideways, 1000);
    expect(png.sublist(1, 4), 'PNG'.codeUnits);
    expect(await _sizeOf(png), (24, 48));
  });

  test('shrinks to the longest side and keeps the shape', () async {
    expect(await _sizeOf(await shrinkPhoto(_sideways, 24)), (12, 24));
  });

  test('refuses a file that is not a picture', () {
    expect(shrinkPhoto(Uint8List.fromList([1, 2, 3]), 10), throwsException);
  });
}
