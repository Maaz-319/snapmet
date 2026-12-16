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

  test('a seven-segment read alone is never accepted as the reading', () async {
    respond = (_) => {'text': '', 'blocks': []};
    for (final (lcd, width) in [
      ('000007', 574),
      ('000010', 638),
      ('blue-wide', 574),
    ]) {
      final result = await scanner.readMeter(
        'test.jpg',
        photo(lcd: lcd, width: width),
        [],
      );
      expect(result.value, isNull, reason: '$lcd width $width');
      expect(result.tier, Tier.low);
      expect(result.issue, ScanIssue.segmentsUnconfirmed);
    }
  });

  test('engine failure is reported even when segments were seen', () async {
    final result = await scanner.readMeter(
      'test.jpg',
      photo(lcd: '000007', width: 574),
      [],
    );
    expect(result.value, isNull);
    expect(result.issue, ScanIssue.engineUnavailable);
  });

  test('pre-processed OCR that agrees with the segments is accepted', () async {
    respond = (image) => image['type'] == 'bitmap'
        ? recognised('000007', top: 160)
        : {'text': '', 'blocks': []};
    final result = await scanner.readMeter(
      'test.jpg',
      photo(lcd: '000007', width: 574),
      [],
    );
    expect(inputs, ['file', 'bitmap']);
    expect(result.value, '000007');
    expect(result.fromSegments, isTrue);
    // Two independent readers agreeing is enough for HIGH.
    expect(result.tier, Tier.high);
  });

  test('a same-length disagreement is kept for the reader to check', () async {
    respond = (_) => recognised('000001');
    final result = await scanner.readMeter(
      'test.jpg',
      photo(lcd: '000007', width: 574),
      [],
    );
    expect(result.issue, isNull);
    expect(result.value, '000001');
    expect(result.tier, Tier.medium);
  });

  test('OCR that finds the segment digits among other numbers is accepted',
      () async {
    respond = (image) => image['type'] == 'bitmap'
        ? {
            'text': '',
            'blocks': [
              recognised('000007', top: 160)['blocks'],
              recognised('4521', top: 260)['blocks'],
            ].expand((b) => b as List).toList(),
          }
        : {'text': '', 'blocks': []};
    final result = await scanner.readMeter(
      'test.jpg',
      photo(lcd: '000007', width: 574),
      [],
    );
    expect(result.value, '000007');
    expect(result.tier, Tier.high);
  });

  group('preprocessDisplay', () {
    img.Image fixture() =>
        img.decodePng(File('test/fixtures/lcd-000007.png').readAsBytesSync())!;
    double whiteShare(img.Image image) {
      var white = 0;
      for (final p in image) {
        expect(p.r == 0 || p.r == 255, isTrue);
        if (p.r == 255) white++;
      }
      return white / (image.width * image.height);
    }

    test('outputs pure black and white at OCR width', () {
      final out = preprocessDisplay(fixture());
      expect(out.width, inInclusiveRange(1000, 1600));
      expect(whiteShare(out), greaterThan(.5));
    });

    test('inverted displays come out as dark digits on white', () {
      final out = preprocessDisplay(img.invert(fixture()));
      expect(whiteShare(out), greaterThan(.5));
    });
  });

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
