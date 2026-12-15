import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:snapmeter/domain.dart';
import 'package:snapmeter/meter_scanner.dart';

Frame photo({String? lcd, int width = 638}) {
  final image = img.Image(width: 720, height: 1280);
  img.fill(image, color: img.ColorRgb8(180, 180, 180));
  if (lcd != null) {
    final source = img.decodePng(
      File('test/fixtures/lcd-$lcd.png').readAsBytesSync(),
    )!;
    final display = img.copyResize(
      source,
      width: width,
      interpolation: img.Interpolation.average,
    );
    img.compositeImage(
      image,
      display,
      dstX: 360 - width ~/ 2,
      dstY: 635 - display.height ~/ 2,
    );
  }
  return (
    bytes: img.encodeJpg(image, quality: 92),
    preview: const Size(360, 520),
    guide: const Rect.fromLTWH(39.6, 161.2, 280.8, 192.4),
  );
}

// Exercise the actual Flutter plugin's method-channel serialisation. Only the
// Android response is mocked. Decode, orientation, cropping and pixels are real.
Map<String, Object> recognised(String text, {int top = 580}) {
  final region = {
    'text': text,
    'rect': {'left': 100, 'top': top, 'right': 400, 'bottom': top + 50},
    'points': [],
    'recognizedLanguages': ['en'],
  };
  return {
    'text': text,
    'blocks': [
      {
        ...region,
        'lines': [
          {...region, 'elements': []},
        ],
      },
    ],
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('google_mlkit_text_recognizer');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final blank = photo();
  late MeterScanner scanner;
  late Object Function(Map image) respond;
  late List<String> inputs;

  setUp(() {
    scanner = MeterScanner();
    inputs = [];
    respond = (_) => throw PlatformException(code: 'TextRecognizerError');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'vision#closeTextRecognizer') return null;
      final image = call.arguments['imageData'] as Map;
      inputs.add(image['type'] as String);
      return respond(image);
    });
  });
  tearDown(() async {
    await scanner.close();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('a good full photo OCR result needs no retry', () async {
    respond = (_) => recognised('12345kWh');
    final result = await scanner.readMeter('test.jpg', blank, []);
    expect(inputs, ['file']);
    expect(result.value, '12345');
  });

  test('file failure retries with an upright RGBA crop', () async {
    respond = (image) {
      if (image['type'] == 'file') {
        throw PlatformException(code: 'InputImageConverterError');
      }
      final meta = image['metadata'];
      expect(image['rotation'], 0);
      expect(meta['width'], 1000);
      expect(image['bitmapData'].length, meta['width'] * meta['height'] * 4);
      return recognised('001 234', top: 160);
    };
    final result = await scanner.readMeter('missing.jpg', blank, []);
    expect(inputs, ['file', 'bitmap']);
    expect(result.value, '001234');
    expect(result.tier, Tier.medium);
  });

  test('outside numbers cannot become the display reading', () async {
    respond = (image) => image['type'] == 'file'
        ? recognised('54321', top: 50)
        : {'text': '', 'blocks': []};
    final result = await scanner.readMeter('test.jpg', blank, []);
    expect(result.issue, ScanIssue.outsideFrame);
    expect(result.value, isNull);
  });

  test('separates native errors, timeouts and corrupt images', () async {
    expect(
      (await scanner.readMeter('test.jpg', blank, [])).issue,
      ScanIssue.engineUnavailable,
    );
    await scanner.close();
    scanner = MeterScanner(ocrTimeout: const Duration(milliseconds: 20));
    final pending = Completer<Object>();
    respond = (_) => pending.future;
    expect(
      (await scanner.readMeter('test.jpg', blank, [])).issue,
      ScanIssue.timedOut,
    );
    pending.complete({'text': '', 'blocks': []});
    final broken = (
      bytes: Uint8List(0),
      preview: blank.preview,
      guide: blank.guide,
    );
    expect(
      (await scanner.readMeter('test.jpg', broken, [])).issue,
      ScanIssue.photoUnavailable,
    );
  });

  test(
    'reads real LCDs inside a portrait JPEG even when both OCR calls fail',
    () async {
      for (final (lcd, width, expected) in [
        ('000007', 574, '000007'),
        ('000007', 510, '000007'),
        ('000010', 638, '000010'),
        ('blue-wide', 574, '000007'),
      ]) {
        final result = await scanner.readMeter(
          'test.jpg',
          photo(lcd: lcd, width: width),
          [],
        );
        expect(result.value, expected, reason: '$lcd width $width');
        expect(result.fromSegments, isTrue);
        expect(result.tier, Tier.medium);
      }
    },
  );

  test('faint display cannot be accepted as a four-digit suffix', () async {
    final result = await scanner.readMeter(
      'test.jpg',
      photo(lcd: '000010', width: 574),
      [],
    );
    expect(result.value, anyOf('000010', isNull));
  });

  test('an OCR and segment disagreement requires a retake', () async {
    respond = (_) => recognised('00000');
    final result = await scanner.readMeter(
      'test.jpg',
      photo(lcd: '000007', width: 574),
      [],
    );
    expect(result.issue, ScanIssue.conflictingReadings);
    expect(result.tier, Tier.low);
    expect(result.value, isNull);
  });
}
