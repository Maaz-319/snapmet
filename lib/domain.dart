import 'dart:math';
import 'dart:typed_data';

enum Tier { high, medium, low }

enum SyncState { pending, synced, failed, local }

enum AppMode { demo, local, cloud }

AppMode resolveMode({
  required bool demoRequested,
  required bool android,
  required String url,
  required String key,
}) {
  if (demoRequested) return AppMode.demo;
  if (url.isNotEmpty || key.isNotEmpty) return AppMode.cloud;
  return android ? AppMode.local : AppMode.demo;
}

class Meter {
  const Meter(
    this.id,
    this.serial,
    this.name,
    this.address,
    this.reference,
    this.type,
    this.digits,
    this.previous,
    this.average,
  );
  final String id, serial, name, address, reference, type;
  final int digits;
  final double previous, average;

  factory Meter.fromJson(Map<String, dynamic> j) => Meter(
    j['id'],
    j['serial_no'],
    j['name'],
    j['address'],
    j['consumer_no'],
    j['meter_type'],
    j['digit_count'],
    (j['last_reading'] as num).toDouble(),
    (j['avg_monthly_units'] as num).toDouble(),
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'serial_no': serial,
    'name': name,
    'address': address,
    'consumer_no': reference,
    'meter_type': type,
    'digit_count': digits,
    'last_reading': previous,
    'avg_monthly_units': average,
  };

  String get unit => switch (type) {
    'gas' => 'm³',
    'electricity' => 'kWh',
    _ => 'units',
  };
}

const demoMeters = [
  Meter(
    'demo-1',
    'LT-0098812',
    'Ayesha Malik',
    '24 Jasmine Lane, Gulberg',
    '15 30428 0192014',
    'electricity',
    5,
    12100,
    210,
  ),
  Meter(
    'demo-2',
    'LT-0098825',
    'Hamza Ali',
    '26 Jasmine Lane, Gulberg',
    '15 30428 0192046',
    'electricity',
    5,
    8300,
    170,
  ),
  Meter(
    'demo-3',
    'GS-0087321',
    'Sara Iqbal',
    '11 Park Road, Gulberg',
    '25 30428 0562001',
    'gas',
    5,
    5120,
    95,
  ),
];

class TextRegion {
  const TextRegion(
    this.text, {
    required this.insideGuide,
    this.area = 0,
    this.bounds,
  });
  final String text;
  final bool insideGuide;
  final double area;
  final Rectangle<double>? bounds;
}

enum ScanIssue {
  unreadable,
  outsideFrame,
  textOnly,
  segmentsUnconfirmed,
  engineUnavailable,
  timedOut,
  processingFailed,
  conflictingReadings,
  photoUnavailable,
}

class Extraction {
  const Extraction(
    this.value,
    this.serial,
    this.meter,
    this.score, {
    this.bounds,
    this.issue,
    this.fromSegments = false,
    this.candidates = const [],
  });
  final String? value, serial;
  /// Every plausible reading OCR found inside the guide, best first.
  final List<String> candidates;
  final Meter? meter;
  final int score;
  final ScanIssue? issue;
  final bool fromSegments;
  final Rectangle<double>? bounds;
  static const highThreshold = 5;
  static const mediumThreshold = 3;
  Tier get tier => value == null
      ? Tier.low
      : score >= highThreshold
      ? Tier.high
      : score >= mediumThreshold
      ? Tier.medium
      : Tier.low;
}

String normalizeSerial(String s) =>
    s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

bool validSerial(String s) =>
    RegExp(r'^[A-Z0-9]+(?:[ -][A-Z0-9]+)*$').hasMatch(s) &&
    normalizeSerial(s).length >= 5 &&
    normalizeSerial(s).length <= 20 &&
    RegExp(r'[0-9]').hasMatch(s);

int digitCount(String s) => RegExp(r'[0-9]').allMatches(s).length;

bool validEdit(String edited, String original) =>
    RegExp(r'^\d+(?:\.\d+)?$').hasMatch(edited) &&
    (digitCount(edited) - digitCount(original)).abs() <= 1 &&
    double.tryParse(edited)?.isFinite == true;

Meter? matchMeter(String serial, Iterable<Meter> meters) {
  final normalized = normalizeSerial(serial);
  for (final meter in meters) {
    if (normalizeSerial(meter.serial) == normalized) return meter;
  }
  return null;
}

final _digitish = RegExp(r'^[0-9OILSB]+(?:[.,][0-9OILSB]+)?$');

/// ML Kit often splits a tilted or widely spaced LCD row into several lines
/// ("0012" and "345"). Rebuild rows from pieces of similar height that sit
/// side by side, so the full reading is a candidate of its own.
List<TextRegion> joinRowPieces(Iterable<TextRegion> regions) {
  String clean(TextRegion r) => r.text.toUpperCase().replaceAll(RegExp(r'\s'), '');
  final pieces = [
    for (final r in regions)
      if (r.insideGuide && r.bounds != null && _digitish.hasMatch(clean(r))) r,
  ]..sort((a, b) => a.bounds!.left.compareTo(b.bounds!.left));
  final rows = <TextRegion>[];
  for (var i = 0; i < pieces.length; i++) {
    var last = pieces[i].bounds!;
    var box = last;
    var text = clean(pieces[i]);
    var area = pieces[i].area;
    var parts = 1;
    for (var j = i + 1; j < pieces.length; j++) {
      final next = pieces[j].bounds!;
      final tall = max(last.height, next.height);
      final sameRow =
          min(last.height, next.height) >= tall * .6 &&
          ((last.top + last.height / 2) - (next.top + next.height / 2)).abs() <=
              tall * .5;
      if (!sameRow) continue;
      final gap = next.left - (last.left + last.width);
      if (next.left < last.left + last.width * .5 || gap > tall * 1.2) break;
      text += clean(pieces[j]);
      box = box.boundingBox(next);
      area += pieces[j].area;
      last = next;
      parts++;
    }
    final count = RegExp(r'[0-9OILSB]').allMatches(text).length;
    if (parts > 1 && count >= 4 && count <= 8 && _digitish.hasMatch(text)) {
      rows.add(TextRegion(text, insideGuide: true, area: area, bounds: box));
    }
  }
  return rows;
}

Extraction extract(Iterable<TextRegion> regions, Iterable<Meter> meters) {
  regions = [...regions, ...joinRowPieces(regions)];
  String? serial;
  Meter? meter;
  final allText = regions.map((r) => r.text.toUpperCase()).join('\n');
  final tokens = RegExp(r'\b[A-Z]{1,5}-?\d{5,14}\b');
  // A leading LCD zero is often recognised as O. A known or explicitly
  // labelled serial still takes priority over a corrected display value.
  final leadingZero = RegExp(r'^O\d{5,7}$');
  for (final token in tokens.allMatches(allText)) {
    final s = token.group(0)!;
    if (RegExp(r'^(?:KWH|KVAH|KVARH|TOTAL|RATE)\d').hasMatch(s)) continue;
    if (matchMeter(s, meters) case final Meter found) {
      serial = found.serial;
      meter = found;
      break;
    }
    if (!leadingZero.hasMatch(s) ||
        !regions.any(
          (r) => r.insideGuide && r.text.toUpperCase().contains(s),
        )) {
      serial ??= s;
    }
  }
  // Some utilities use numbers only; require a label before interpreting one as a serial.
  final explicitlyLabelled = RegExp(
    r'\b(?:SERIAL(?:\s+(?:NO|NUMBER))?|S/N|METER\s+(?:NO|NUMBER))\.?[:# ]+([A-Z]{0,5}[ -]?\d{5,14})\b',
  ).firstMatch(allText)?.group(1);
  final labelledMeter = explicitlyLabelled == null
      ? null
      : matchMeter(explicitlyLabelled, meters);
  if (meter == null && (serial == null || labelledMeter != null)) {
    serial = labelledMeter?.serial ?? explicitlyLabelled ?? serial;
    meter = labelledMeter;
  }
  final values =
      <({String value, bool clean, double area, Rectangle<double>? bounds})>[];
  final pattern = RegExp(
    r'(?<![A-Z0-9.,-])[0-9OILSB]{1,8}(?:(?:[.,])[0-9OILSB]{1,8})*(?![A-Z0-9.,-])',
  );
  for (final region in regions.where((r) => r.insideGuide)) {
    var line = region.text.toUpperCase();
    if (RegExp(
      r'\b(SERIAL|S/N|METER\s+(NO|NUMBER)|VOLTAGE|MODEL)\b',
    ).hasMatch(line)) {
      continue;
    }
    line = line.replaceAll(RegExp(r'(?<=\d)(?:KWH|KVAH|KVARH)\b'), ' ');
    line = line.replaceAll(
      RegExp(r'\b(?:KWH|KVAH|KVARH|TOTAL|RATE)\s*[:=]?'),
      ' ',
    );
    line = line.replaceAllMapped(tokens, (m) {
      final token = m[0]!;
      return leadingZero.hasMatch(token) && matchMeter(token, meters) == null
          ? token
          : ' ';
    });
    final spaced = line.trim();
    // ML Kit adds spaces inside LCD rows, mostly around a narrow 1.
    if ((RegExp(r'^[0-9OILSB]+(?:[ \u00a0]+[0-9OILSB]+){1,7}$').hasMatch(spaced) &&
            spaced.replaceAll(RegExp(r'\s'), '').length <= 8 &&
            // Two long groups are two numbers, not one spaced-out row.
            spaced.split(RegExp(r'\s+')).where((g) => g.length >= 4).length <=
                1) ||
        RegExp(r'^\d{1,3}[ \u00a0]+\d{3}(?:\.\d+)?$').hasMatch(spaced)) {
      line = spaced.replaceAll(RegExp(r'\s+'), '');
    }
    for (final match in pattern.allMatches(line)) {
      final raw = match.group(0)!;
      if (digitCount(raw) < 3 ||
          (serial != null && normalizeSerial(raw) == normalizeSerial(serial))) {
        continue;
      }
      final fixed = raw
          .replaceAll(',', '')
          .replaceAllMapped(
            RegExp(r'[OILSB]'),
            (m) =>
                const {'O': '0', 'I': '1', 'L': '1', 'S': '5', 'B': '8'}[m[0]]!,
          );
      if (digitCount(fixed) < 4 ||
          digitCount(fixed) > 8 ||
          double.tryParse(fixed) == null) {
        continue;
      }
      if (raw.contains(',') &&
          !RegExp(r'^\d{1,3}(,\d{3})+(\.\d+)?$').hasMatch(raw)) {
        continue;
      }
      final duplicate = values.indexWhere((v) => v.value == fixed);
      if (duplicate >= 0) {
        if (values[duplicate].area >= region.area) continue;
        values.removeAt(duplicate);
      }
      values.add((
        value: fixed,
        clean: fixed == raw.replaceAll(',', ''),
        area: region.area,
        bounds: region.bounds,
      ));
    }
  }
  if (values.isEmpty) return Extraction(null, serial, meter, 0);
  values.sort((a, b) {
    final aCount = meter?.digits == digitCount(a.value);
    final bCount = meter?.digits == digitCount(b.value);
    if (aCount != bCount) return aCount ? -1 : 1;
    return b.area.compareTo(a.area);
  });
  final best = values.first;
  // Pieces of the best reading (an angled row read twice) are not rivals.
  final rivals = [
    for (final v in values.skip(1))
      if (!best.value.replaceAll('.', '').contains(v.value.replaceAll('.', '')))
        v,
  ];
  final dominance = rivals.isEmpty
      ? 2
      : rivals.every((v) => v.area > 0 && v.area * 2 <= best.area)
      ? 1
      : 0;
  final score =
      dominance +
      ((meter == null || meter.digits == digitCount(best.value)) ? 1 : 0) +
      (best.clean ? 1 : 0) +
      (meter != null && double.parse(best.value) >= meter.previous ? 1 : 0) +
      (meter != null ? 1 : 0);
  return Extraction(
    best.value,
    serial,
    meter,
    score,
    bounds: best.bounds,
    candidates: [for (final v in values) v.value],
  );
}

class Reader {
  const Reader(this.id, this.employee, this.name, this.area);
  final String id, employee, name, area;
  factory Reader.fromJson(Map<String, dynamic> j) =>
      Reader(j['id'], j['employee_id'], j['full_name'], j['area']);
  Map<String, dynamic> toJson() => {
    'id': id,
    'employee_id': employee,
    'full_name': name,
    'area': area,
  };
}

class Capture {
  const Capture(
    this.bytes,
    this.at,
    this.extraction, {
    this.lat,
    this.lng,
    this.accuracy,
    this.sampleLabel,
  });
  final Uint8List bytes;
  final DateTime at;
  final Extraction extraction;
  final double? lat, lng, accuracy;
  final String? sampleLabel;
}

class Reading {
  Reading({
    required this.id,
    required this.readerId,
    required this.serial,
    required this.capture,
    required this.finalValue,
    required this.photo,
    required this.flags,
    this.meter,
    this.state = SyncState.pending,
    this.attempts = 0,
  });
  final String id, readerId, serial, finalValue;
  final Capture capture;
  final Uint8List photo;
  final List<String> flags;
  final Meter? meter;
  SyncState state;
  int attempts;

  static List<Meter> localDirectory(Iterable<Reading> readings) {
    final newest = <String, Reading>{};
    for (final reading in readings) {
      if (reading.state != SyncState.local) continue;
      final key = normalizeSerial(reading.serial);
      final old = newest[key];
      if (old == null || reading.capture.at.isAfter(old.capture.at)) {
        newest[key] = reading;
      }
    }
    return newest.values
        .map(
          (r) => Meter(
            'local-${normalizeSerial(r.serial)}',
            r.serial,
            'Meter ${r.serial}',
            'Previously read on this device',
            r.serial,
            'local',
            digitCount(r.finalValue).clamp(4, 8),
            double.parse(r.finalValue),
            0,
          ),
        )
        .toList();
  }

  double? get consumed =>
      meter == null ? null : double.parse(finalValue) - meter!.previous;
  String get consumer => meter?.name ?? 'Unregistered meter';

  Map<String, dynamic> toRemote() => {
    'id': id,
    'reader_id': readerId,
    'meter_id': meter?.id,
    'serial_extracted': capture.extraction.serial,
    'serial_final': serial,
    'ocr_value': capture.extraction.value,
    'final_value': finalValue,
    'previous_value': meter?.previous,
    'units_consumed': consumed,
    'confidence_tier': capture.extraction.tier.name.toUpperCase(),
    'confidence_score': capture.extraction.score,
    'flags': flags,
    'latitude': capture.lat,
    'longitude': capture.lng,
    'gps_accuracy_m': capture.accuracy,
    'captured_at': capture.at.toUtc().toIso8601String(),
    'photo_path': '$readerId/$id.jpg',
  };
}
