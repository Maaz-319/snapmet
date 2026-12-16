import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;

import 'domain.dart';
import 'segment_reader.dart';

// Keep file paths, customer details and recognised text out of Android logs.
void logScanFailure(String stage, Object error, StackTrace stack) {
  final code = error is PlatformException ? error.code : error.runtimeType;
  debugPrint('SnapMeter scan failed at $stage ($code)');
  if (kDebugMode) debugPrintStack(stackTrace: stack, maxFrames: 6);
}

typedef Frame = ({Uint8List bytes, Size preview, Rect guide});
typedef PreparedDisplay = ({Rect guide, img.Image? crop});

PreparedDisplay prepareDisplay(Frame frame) {
  final decoded = img.decodeImage(frame.bytes);
  if (decoded == null) throw const FormatException('Invalid photo');
  final source = img.bakeOrientation(decoded);
  // Mirror the preview's centred BoxFit.cover in upright image coordinates.
  final scale = max(
    frame.preview.width / source.width,
    frame.preview.height / source.height,
  );
  final offset = Offset(
    (frame.preview.width - source.width * scale) / 2,
    (frame.preview.height - source.height * scale) / 2,
  );
  final shown = frame.guide.shift(-offset);
  final guide =
      Rect.fromPoints(shown.topLeft / scale, shown.bottomRight / scale)
          .inflate(shown.height * .10 / scale)
          .intersect(
            Rect.fromLTWH(
              0,
              0,
              source.width.toDouble(),
              source.height.toDouble(),
            ),
          );
  if (guide.isEmpty) throw const FormatException('Empty display');
  try {
    final crop = img.copyCrop(
      source,
      x: guide.left.floor(),
      y: guide.top.floor(),
      width: guide.right.ceil() - guide.left.floor(),
      height: guide.bottom.ceil() - guide.top.floor(),
    );
    return (guide: guide, crop: crop);
  } catch (e, stack) {
    logScanFailure('display crop', e, stack);
    return (guide: guide, crop: null);
  }
}

/// Turns the display crop into clean dark-on-white digits for ML Kit.
/// Blurring first merges the gaps between LCD segments into solid strokes,
/// which ML Kit reads far more reliably than separate bars.
img.Image preprocessDisplay(img.Image crop) {
  if (crop.width < 1000 || crop.width > 1600) {
    crop = img.copyResize(
      crop,
      width: crop.width < 1000 ? min(1000, crop.width * 2) : 1600,
      interpolation: crop.width < 1000
          ? img.Interpolation.linear
          : img.Interpolation.average,
    );
  } else {
    crop = img.Image.from(crop);
  }
  img.adjustColor(crop, saturation: 0, contrast: 1.25);
  img.gaussianBlur(crop, radius: max(1, (crop.height * .012).round()));
  final w = crop.width, h = crop.height;
  final gray = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final p = crop.getPixel(x, y);
      gray[y * w + x] = (p.r * .299 + p.g * .587 + p.b * .114).round();
    }
  }
  final split = grayLevels(gray, w, 0, h).split;
  var dark = 0;
  for (final v in gray) {
    if (v <= split) dark++;
  }
  // Digits cover less area than the background. A mostly dark crop means a
  // backlit or inverted display, so the bright pixels are the digits.
  final digitsAreDark = dark <= gray.length / 2;
  final out = img.Image(width: w, height: h, numChannels: 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final isDigit = (gray[y * w + x] <= split) == digitsAreDark;
      final c = isDigit ? 0 : 255;
      out.setPixelRgba(x, y, c, c, c, 255);
    }
  }
  return out;
}

InputImage displayBitmap(img.Image crop) {
  final clean = preprocessDisplay(crop);
  return InputImage.fromBitmap(
    bitmap: clean.getBytes(order: img.ChannelOrder.rgba),
    width: clean.width,
    height: clean.height,
  );
}

List<TextRegion> textRegions(RecognizedText recognised, Rect? guide) => [
  for (final block in recognised.blocks)
    for (final line in block.lines)
      TextRegion(
        line.text,
        insideGuide: guide == null || guide.contains(line.boundingBox.center),
        area: line.boundingBox.width * line.boundingBox.height,
        bounds: Rectangle(
          line.boundingBox.left,
          line.boundingBox.top,
          line.boundingBox.width,
          line.boundingBox.height,
        ),
      ),
];

/// One native recognizer per scan flow. Discard failed instances before retries.
class MeterScanner {
  MeterScanner({this.ocrTimeout = const Duration(seconds: 12)});
  final Duration ocrTimeout;
  TextRecognizer? _recognizer;

  Future<void> close() async {
    final old = _recognizer;
    _recognizer = null;
    if (old == null) return;
    try {
      await old.close().timeout(const Duration(seconds: 1));
    } catch (e, stack) {
      logScanFailure('close', e, stack);
    }
  }

  Future<Extraction> readMeter(
    String path,
    Frame frame,
    List<Meter> meters,
  ) async {
    var timedOut = false;
    var processingFailed = false;
    Future<RecognizedText?> recognise(String stage, InputImage image) async {
      try {
        final recognizer = _recognizer ??= TextRecognizer();
        return await recognizer.processImage(image).timeout(ocrTimeout);
      } catch (e, stack) {
        timedOut |= e is TimeoutException;
        logScanFailure(stage, e, stack);
        await close();
        return null;
      }
    }

    final fullTask = recognise('photo OCR', InputImage.fromFilePath(path));
    final PreparedDisplay display;
    try {
      display = await compute(prepareDisplay, frame);
    } catch (e, stack) {
      logScanFailure('decode', e, stack);
      await fullTask;
      // Without the guide, a printed barcode could be mistaken for the reading.
      return const Extraction(
        null,
        null,
        null,
        0,
        issue: ScanIssue.photoUnavailable,
      );
    }
    final crop = display.crop;
    Future<SegmentResult?> segments() async {
      if (crop == null) return null;
      try {
        return await compute(readSevenSegment, crop);
      } catch (e, stack) {
        logScanFailure('segments', e, stack);
        processingFailed = true;
        return null;
      }
    }

    final segmentTask = segments();
    final full = await fullTask;
    final regions = full == null
        ? <TextRegion>[]
        : textRegions(full, display.guide);
    final first = extract(regions, meters);
    final segment = await segmentTask;
    var reading = first;
    final ocrValues = {...first.candidates};
    RecognizedText? cropText;
    if (first.tier == Tier.low && crop != null) {
      try {
        final bitmap = await compute(displayBitmap, crop);
        cropText = await recognise('display OCR', bitmap);
      } catch (e, stack) {
        logScanFailure('display bitmap', e, stack);
        processingFailed = true;
      }
      if (cropText != null) {
        final retry = extract([
          ...regions.map((r) => TextRegion(r.text, insideGuide: false)),
          ...textRegions(cropText, null),
        ], meters);
        ocrValues.addAll(retry.candidates);
        if (retry.tier != Tier.low) {
          reading = Extraction(retry.value, retry.serial, retry.meter, 4);
        }
      }
    }

    Extraction failed(ScanIssue issue) =>
        Extraction(null, reading.serial, reading.meter, 0, issue: issue);
    // The seven-segment reader only confirms an OCR reading. On its own it
    // can turn ordinary printed digits into a confident, wrong number. When
    // both independent readers land on the same digits, that is the strongest
    // evidence the app has, even if OCR alone was unsure.
    String plain(String v) => v.replaceAll('.', '');
    if (segment != null &&
        ocrValues.any((v) => plain(v) == plain(segment.digits))) {
      return Extraction(
        segment.digits,
        reading.serial,
        reading.meter,
        max(reading.score, Extraction.highThreshold),
        bounds: reading.bounds,
        fromSegments: true,
        candidates: [...ocrValues],
      );
    }
    if (reading.tier != Tier.low) {
      if (segment == null) return reading;
      // An angled photo can trip the segment reader on one digit. Keep the
      // OCR value but make the reader check it, rather than forcing a retake.
      // A different digit count means one reader missed part of the row.
      if (digitCount(reading.value!) != digitCount(segment.digits) &&
          reading.tier != Tier.high) {
        return failed(ScanIssue.conflictingReadings);
      }
      return Extraction(
        reading.value,
        reading.serial,
        reading.meter,
        Extraction.highThreshold - 1,
        bounds: reading.bounds,
        candidates: reading.candidates,
      );
    }
    if (processingFailed || crop == null) {
      return failed(ScanIssue.processingFailed);
    }
    if (full == null && cropText == null) {
      return failed(
        timedOut ? ScanIssue.timedOut : ScanIssue.engineUnavailable,
      );
    }
    final outside = extract([
      for (final r in regions.where((r) => !r.insideGuide))
        TextRegion(r.text, area: r.area, insideGuide: true),
    ], meters);
    if (outside.tier != Tier.low) return failed(ScanIssue.outsideFrame);
    if (segment != null) return failed(ScanIssue.segmentsUnconfirmed);
    final sawText =
        regions.any((r) => r.insideGuide && r.text.trim().isNotEmpty) ||
        (cropText?.text.trim().isNotEmpty ?? false);
    return failed(sawText ? ScanIssue.textOnly : ScanIssue.unreadable);
  }
}
