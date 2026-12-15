import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:snapmeter/segment_reader.dart';

const masks = [0x3f, 0x06, 0x5b, 0x4f, 0x66, 0x6d, 0x7d, 0x07, 0x7f, 0x6f];

img.Image screen(String value, {bool bright = false}) {
  final display = img.Image(width: 86 * value.length + 50, height: 137);
  final bg = bright ? img.ColorRgb8(23, 32, 28) : img.ColorRgb8(196, 221, 184);
  final ink = bright ? img.ColorRgb8(155, 254, 147) : img.ColorRgb8(26, 53, 47);
  img.fill(display, color: bg);
  const bars = [
    (9, 0, 42, 7),
    (44, 11, 52, 43),
    (44, 52, 52, 84),
    (9, 88, 42, 95),
    (0, 52, 8, 84),
    (0, 11, 8, 43),
    (9, 44, 42, 51),
  ];
  var x = 24;
  for (final character in value.split('')) {
    if (character == '.') {
      img.fillRect(
        display,
        x1: x - 11,
        y1: 105,
        x2: x - 4,
        y2: 112,
        color: ink,
      );
      x += 8;
      continue;
    }
    final mask = masks[int.parse(character)];
    for (var i = 0; i < 7; i++) {
      if ((mask & (1 << i)) == 0) continue;
      final (l, t, r, b) = bars[i];
      img.fillRect(
        display,
        x1: x + l,
        y1: 18 + t,
        x2: x + r,
        y2: 18 + b,
        color: ink,
      );
    }
    x += 86;
  }
  return display;
}

void main() {
  test('reads dark LCD segments and keeps leading zeroes', () {
    expect(readSevenSegment(screen('012347'))?.digits, '012347');
  });
  test('reads inverted displays and all remaining segment combinations', () {
    expect(readSevenSegment(screen('956808', bright: true))?.digits, '956808');
  });
  test('keeps a visible decimal point', () {
    expect(readSevenSegment(screen('0543.6'))?.digits, '0543.6');
  });
  test(
    'won’t manufacture an OCR value from a blank screen or three digits',
    () {
      expect(readSevenSegment(screen('')), isNull);
      expect(readSevenSegment(screen('863')), isNull);
    },
  );
  test('reads the 000007 LCD in a crop of a real blue-backlit meter', () {
    final photo = img.decodeImage(
      File('test/fixtures/lcd-000007.png').readAsBytesSync(),
    )!;
    expect(readSevenSegment(photo)?.digits, '000007');
  });
  test('the LCD border is not appended to the reading', () {
    final photo = img.decodeImage(
      File('test/fixtures/lcd-blue-wide.png').readAsBytesSync(),
    )!;
    expect(readSevenSegment(photo)?.digits, '000007');
  });
  test(
    'reads the faint 000010 LCD without interpreting the surrounding label',
    () {
      final photo = img.decodeImage(
        File('test/fixtures/lcd-000010.png').readAsBytesSync(),
      )!;
      expect(readSevenSegment(photo)?.digits, '000010');
    },
  );
}
