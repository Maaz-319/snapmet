import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

typedef SegmentResult = ({String digits, double quality});
typedef _Box = ({int x0, int y0, int x1, int y1});
typedef _Glyph = ({_Box box, String? value, double quality, bool dot});

const _segments = <int, String>{
  0x3f: '0',
  0x06: '1',
  0x5b: '2',
  0x4f: '3',
  0x66: '4',
  0x6d: '5',
  0x7d: '6',
  0x07: '7',
  0x7f: '8',
  0x6f: '9',
};

class _Ink {
  _Ink(this.w, this.h, this.data);
  final int w, h;
  final Uint8List data;
  int get(int x, int y) => data[y * w + x];
}

/// Robust dark/bright levels and an Otsu split for rows [y0, y1) of [gray].
({int low, int high, int split}) grayLevels(
  Uint8List gray,
  int w,
  int y0,
  int y1,
) {
  final hist = Uint32List(256);
  var total = 0, sum = 0;
  // The frame around a faint LCD can be much brighter than the digits.
  // Estimate contrast in the middle, but still classify the entire row.
  for (var y = y0; y < y1; y++) {
    for (var i = y * w + w ~/ 5; i < y * w + 4 * w ~/ 5; i += 2) {
      final v = gray[i];
      hist[v]++;
      sum += v;
      total++;
    }
  }
  var low = 0, high = 255, cum = 0;
  for (; low < 255; low++) {
    cum += hist[low];
    if (cum >= total * .035) break;
  }
  cum = 0;
  for (; high > 0; high--) {
    cum += hist[high];
    if (cum >= total * .035) break;
  }
  var left = 0, leftSum = 0, best = -1.0, split = (low + high) ~/ 2;
  for (var i = 0; i < high; i++) {
    left += hist[i];
    leftSum += i * hist[i];
    final right = total - left;
    if (i < low || left == 0 || right == 0) continue;
    final delta = leftSum / left - (sum - leftSum) / right;
    final score = left * right * delta * delta;
    if (score > best) {
      best = score;
      split = i;
    }
  }
  return (low: low, high: high, split: split);
}

_Glyph _classify(_Ink ink, _Box b) {
  final w = b.x1 - b.x0, h = b.y1 - b.y0;
  final dot = h <= ink.h * .21 && w <= ink.h * .20 && b.y0 >= ink.h * .60;
  if (dot) return (box: b, value: null, quality: .8, dot: true);
  if (h < ink.h * .40 || w > h * 1.10 || h < 12) {
    return (box: b, value: null, quality: 0.0, dot: false);
  }
  double region(double x0, double y0, double x1, double y1, bool horizontal) {
    final l = b.x0 + (x0 * w).floor(), r = b.x0 + (x1 * w).ceil();
    final t = b.y0 + (y0 * h).floor(), d = b.y0 + (y1 * h).ceil();
    // Look for a continuous stroke, not a single isolated dark pixel.
    double best = 0;
    if (horizontal) {
      for (var y = t; y < d; y++) {
        var n = 0;
        for (var x = l; x < r; x++) {
          n += ink.get(x, y);
        }
        best = math.max(best, n / (r - l));
      }
    } else {
      for (var x = l; x < r; x++) {
        var n = 0;
        for (var y = t; y < d; y++) {
          n += ink.get(x, y);
        }
        best = math.max(best, n / (d - t));
      }
    }
    return best;
  }

  if (w / h < .29) {
    final top = region(0, .07, 1, .43, false);
    final bot = region(0, .55, 1, .93, false);
    var gap = 0;
    for (var y = b.y0 + (h * .42).round(); y <= b.y0 + (h * .58).round(); y++) {
      var row = 0;
      for (var x = b.x0; x < b.x1; x++) {
        row += ink.get(x, y);
      }
      if (row <= w * .14) gap++;
    }
    // A display border is a continuous vertical stroke, not a digit one.
    if (math.min(top, bot) >= .53 && gap >= math.max(1, (h * .018).round())) {
      return (box: b, value: '1', quality: (top + bot) / 2, dot: false);
    }
    return (box: b, value: null, quality: 0.0, dot: false);
  }
  final strength = [
    region(.27, 0, .73, .20, true), // a, top
    region(.65, .18, 1, .41, false), // b, upper right
    region(.65, .59, 1, .83, false), // c, lower right
    region(.27, .81, .73, 1, true), // d, bottom
    region(0, .59, .35, .83, false), // e, lower left
    region(0, .18, .35, .41, false), // f, upper left
    region(.27, .40, .73, .61, true), // g, middle
  ];
  var mask = 0;
  for (var i = 0; i < 7; i++) {
    if (strength[i] >= (i == 0 || i == 3 || i == 6 ? .59 : .63)) mask |= 1 << i;
  }
  final value = _segments[mask];
  var confidence = 0.0;
  for (var i = 0; i < 7; i++) {
    confidence += (mask & (1 << i)) != 0 ? strength[i] : 1 - strength[i];
  }
  return (
    box: b,
    value: value != null && confidence >= 4.85 ? value : null,
    quality: confidence / 7,
    dot: false,
  );
}

SegmentResult? _readBand(_Ink ink, Int32List columns, int displayHeight) {
  final minInk = math.max(2, (ink.h * .043).round());
  final gap = math.max(1, (ink.h * .045).round());
  final glyphs = <_Glyph>[];
  var first = -1, last = -1;
  void end() {
    if (first < 0 || last < first) return;
    var y0 = ink.h, y1 = -1;
    final minRow = math.max(1, ((last - first + 1) * .13).round());
    for (var y = 0; y < ink.h; y++) {
      var n = 0;
      for (var x = first; x <= last; x++) {
        n += ink.get(x, y);
      }
      if (n >= minRow) {
        y0 = math.min(y0, y);
        y1 = y;
      }
    }
    if (y1 >= y0 && last > first) {
      glyphs.add(_classify(ink, (x0: first, y0: y0, x1: last + 1, y1: y1 + 1)));
    }
    first = -1;
    last = -1;
  }

  for (var x = 0; x < ink.w; x++) {
    if (columns[x] >= minInk) {
      if (first < 0) first = x;
      last = x;
    } else if (first >= 0 && x - last > gap) {
      end();
    }
  }
  end();
  SegmentResult? best;
  for (var start = 0; start < glyphs.length; start++) {
    if (glyphs[start].value == null) continue;
    var value = '', digits = 0, total = 0.0;
    var top = 0.0, height = 0.0;
    var sawSegmentShape = false;
    var prevRight = glyphs[start].box.x0;
    final positions = <int>[];
    for (var j = start; j < glyphs.length; j++) {
      final g = glyphs[j], b = g.box;
      final h = b.y1 - b.y0;
      // Reject a clipped row as a whole. Breaking here used to return the
      // first five zeroes of 000007 when the shorter 7 missed the cutoff.
      if (g.value != null &&
          (h < displayHeight * .24 ||
              b.y0 == 0 ||
              b.y1 == ink.h ||
              b.x0 == 0 ||
              b.x1 == ink.w)) {
        digits = 0;
        break;
      }
      if (j > start &&
          b.x0 - prevRight > height * (g.value == '1' ? 1.00 : .62)) {
        break;
      }
      if (g.dot &&
          digits > 0 &&
          !value.contains('.') &&
          b.y0 >= top + height * .70 &&
          b.y1 <= top + height * 1.18) {
        value += '.';
        prevRight = b.x1;
        continue;
      }
      if (g.value == null) {
        if (h < ink.h * .38) continue;
        // A narrow continuous bar spanning the entire band is the bezel.
        if (h == ink.h && b.x1 - b.x0 < height * .25) break;
        // Never submit a partial row of otherwise digit-shaped characters.
        if (digits >= 4 &&
            h >= height * .73 &&
            h <= height * 1.3 &&
            b.x1 - b.x0 <= height * 1.4) {
          digits = 0;
        }
        break;
      }
      if (digits > 0 &&
          ((b.y0 - top).abs() > height * .19 ||
              (h - height).abs() > height * .25)) {
        break;
      }
      if (g.value == '1' && positions.length >= 3) {
        final pitches = [
          for (var k = 1; k < positions.length; k++)
            positions[k] - positions[k - 1],
        ]..sort();
        if (b.x1 - positions.last < pitches[pitches.length ~/ 2] * .66) break;
      }
      positions.add(b.x1);
      prevRight = b.x1;
      if (g.value != '1') sawSegmentShape = true;
      top = (top * digits + b.y0) / (digits + 1);
      height = (height * digits + h) / (digits + 1);
      digits++;
      value += g.value!;
      total += g.quality;
    }
    if (digits < 4 ||
        digits > 8 ||
        !sawSegmentShape ||
        (prevRight - glyphs[start].box.x0) < ink.w * .115) {
      continue;
    }
    if (start > 0) {
      final prev = glyphs[start - 1];
      final h = prev.box.y1 - prev.box.y0;
      // Glare or a border can join earlier digits to the top of the band.
      // Reject suffixes even when only the bottom edges still line up.
      final aligned =
          (prev.box.y0 - top).abs() < height * .19 &&
          (h - height).abs() < height * .24;
      final joined =
          prev.box.y0 == 0 &&
          h >= height &&
          (prev.box.y1 - (top + height)).abs() < height * .24;
      if (glyphs[start].box.x0 - prev.box.x1 < height * .45 &&
          (aligned || joined)) {
        continue;
      }
    }
    if (value.endsWith('.')) value = value.substring(0, value.length - 1);
    final quality =
        total / digits +
        math.min(digits, 7) * .022 +
        (height / displayHeight) * .13;
    if (best == null || best.quality < quality) {
      best = (digits: value, quality: quality);
    }
  }
  return best;
}

/// Slope (dy per dx) of the text rows in [gray], or 0 when it looks level.
/// Picks the vertical shear that gives the sharpest row profile, which is
/// independent of display polarity. Covers roughly ±11 degrees.
double estimateSkew(Uint8List gray, int w, int h) {
  if (w < 40 || h < 24) return 0;
  final split = grayLevels(gray, w, 0, h).split;
  final x0 = w ~/ 8, x1 = w - w ~/ 8;
  final rows = Int32List(h);
  double sharpness(double t) {
    rows.fillRange(0, h, 0);
    for (var x = x0; x < x1; x += 2) {
      final dy = ((x - w / 2) * t).round();
      for (var y = 0; y < h; y++) {
        if (gray[(y + dy).clamp(0, h - 1) * w + x] <= split) rows[y]++;
      }
    }
    var s = 0.0;
    for (var y = 1; y < h; y++) {
      final d = rows[y] - rows[y - 1];
      s += d * d;
    }
    return s;
  }

  final level = sharpness(0);
  var best = 0.0, bestScore = level;
  for (var i = 1; i <= 8; i++) {
    for (final t in [i * .025, -i * .025]) {
      final s = sharpness(t);
      if (s > bestScore) {
        bestScore = s;
        best = t;
      }
    }
  }
  // Only correct a clear tilt, so level photos are processed exactly as before.
  return bestScore > level * 1.15 ? best : 0;
}

Uint8List _shear(Uint8List gray, int w, int h, double t) {
  final out = Uint8List(w * h);
  for (var x = 0; x < w; x++) {
    final dy = ((x - w / 2) * t).round();
    for (var y = 0; y < h; y++) {
      out[y * w + x] = gray[(y + dy).clamp(0, h - 1) * w + x];
    }
  }
  return out;
}

/// Reads horizontally framed digital displays. Works on pixels, without an OCR service.
SegmentResult? readSevenSegment(img.Image input) {
  final src = input.width > 620
      ? img.copyResize(
          input,
          width: 620,
          interpolation: img.Interpolation.average,
        )
      : input;
  final w = src.width, h = src.height;
  if (w < 60 || h < 24) return null;
  var gray = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final p = src.getPixel(x, y);
      gray[y * w + x] = (p.r * .299 + p.g * .587 + p.b * .114).round();
    }
  }
  // A phone held at a slight angle tilts the digit row. Level it first, or
  // the per-digit alignment checks below reject an otherwise clear display.
  final skew = estimateSkew(gray, w, h);
  if (skew != 0) gray = _shear(gray, w, h, skew);
  // A portrait preview includes space above and below the horizontal LCD.
  // Size the search bands from the display width, then slide over the full
  // guide so off-centre rows get the same treatment as centred ones.
  final displayHeight = math.min(h, math.max(24, (w * .42).round()));
  final bands = <(int, int)>{};
  for (final fraction in [.31, .4, .46, .55, .64, .84, 1.0]) {
    final span = math.max(24, (displayHeight * fraction).round());
    final step = math.max(8, (displayHeight * .115).round());
    final middle = (h - span) ~/ 2;
    bands.add((middle, middle + span));
    for (var y = 0; y + span <= h; y += step) {
      bands.add((y, y + span));
    }
    bands.add((h - span, h));
  }
  // A horizontal frame can join all digits into a single blob. Also try
  // bands just inside opposite edges, for either display polarity.
  final levels = grayLevels(gray, w, 0, h);
  for (final dark in [true, false]) {
    var last = -1;
    for (var y = 0; y < h; y++) {
      var count = 0;
      for (var x = w ~/ 5; x < 4 * w ~/ 5; x++) {
        if ((gray[y * w + x] <= levels.split) == dark) count++;
      }
      if (count < w * .56) continue;
      if (last >= 0 && y - last > w * .12 && y - last < w * .5) {
        for (final inset in [1, 3, 5]) {
          if (y - last - 2 * inset + 1 >= 24) {
            bands.add((last + inset, y - inset + 1));
          }
        }
      }
      last = y;
    }
  }
  final votes = <String, ({int count, double best})>{};
  for (final (y0, y1) in bands) {
    final height = y1 - y0;
    final l = grayLevels(gray, w, y0, y1);
    if (l.high - l.low < 14) continue;
    final step = math.max(5, ((l.high - l.low) * .09).round());
    final candidatesHere = <String, double>{};
    final mask = Uint8List(w * height);
    final columns = Int32List(w);
    for (final threshold in {l.split, l.split + step, l.split - step}) {
      for (final bright in [false, true]) {
        // A rotated row also leans its vertical strokes by the same angle.
        for (final slope in [0.0, .14, -.14, if (skew != 0) -skew]) {
          // Build the column projection in the same pass as the mask.
          mask.fillRange(0, mask.length, 0);
          columns.fillRange(0, w, 0);
          var fill = 0;
          for (var y = 0; y < height; y++) {
            final shift = ((y - height / 2) * slope).round();
            final end = math.min(w, w - shift);
            for (var x = math.max(0, -shift); x < end; x++) {
              final v = gray[(y0 + y) * w + x + shift];
              if (bright ? v > threshold : v <= threshold) {
                mask[y * w + x] = 1;
                columns[x]++;
                fill++;
              }
            }
          }
          if (fill < mask.length * .018 || fill > mask.length * .50) continue;
          final candidate = _readBand(
            _Ink(w, height, mask),
            columns,
            displayHeight,
          );
          if (candidate != null) {
            candidatesHere.update(
              candidate.digits,
              (v) => math.max(v, candidate.quality),
              ifAbsent: () => candidate.quality,
            );
          }
        }
      }
    }
    if (candidatesHere.isEmpty) continue;
    // Do not give weak variants of the same pixels an equal vote. A faint
    // top stroke can otherwise turn a 7 into a 1 at just one threshold.
    final bestQuality = candidatesHere.values.reduce(math.max);
    for (final entry in candidatesHere.entries) {
      if (entry.value < bestQuality - .035) continue;
      votes.update(
        entry.key,
        (v) => (count: v.count + 1, best: math.max(v.best, entry.value)),
        ifAbsent: () => (count: 1, best: entry.value),
      );
    }
  }
  if (votes.isEmpty) return null;
  final ranked =
      votes.entries
          .where(
            (e) => !votes.entries.any(
              (other) =>
                  other.key != e.key &&
                  other.value.best >= e.value.best - .035 &&
                  ((other.key.replaceAll('.', '') == e.key &&
                          other.key.contains('.')) ||
                      (other.key.startsWith(e.key) &&
                          other.key.length > e.key.length &&
                          other.key.length <= e.key.length + 1 &&
                          other.value.count >= e.value.count)),
            ),
          )
          .toList()
        ..sort((a, b) {
          double score(MapEntry<String, ({int count, double best})> e) =>
              e.value.best + math.min(e.value.count, 6) * .016;
          return score(b).compareTo(score(a));
        });
  final top = ranked.first;
  // A single hit in a large camera guide needs stronger evidence than one
  // from an already tightly framed LCD.
  final singleBandMinimum = h > displayHeight ? 1.13 : .90;
  if (top.value.count < 2 && top.value.best < singleBandMinimum) return null;
  if (ranked.length > 1) {
    final alt = ranked[1];
    if (!top.key.startsWith(alt.key) &&
        !top.key.endsWith(alt.key) &&
        top.value.count <= alt.value.count &&
        top.value.best - alt.value.best < .045) {
      return null;
    }
  }
  return (digits: top.key, quality: top.value.best);
}
