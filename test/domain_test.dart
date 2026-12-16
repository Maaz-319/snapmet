import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:snapmeter/domain.dart';

void main() {
  const reading = TextRegion('12,345 kWh', insideGuide: true, area: 300);
  const serial = TextRegion('SERIAL: LT-0098812', insideGuide: false);
  test('a clear matched display is high confidence', () {
    final result = extract([reading, serial], demoMeters);
    expect(result.value, '12345');
    expect(result.meter?.serial, 'LT-0098812');
    expect(result.score, 6);
    expect(result.tier, Tier.high);
  });

  test('a decimal is preserved and an unknown serial is not a reading', () {
    final result = extract([
      const TextRegion('0123.4', insideGuide: true),
      const TextRegion('UT-0009911', insideGuide: true),
    ], demoMeters);
    expect(result.tier, Tier.medium);
    expect(result.value, '0123.4');
    expect(result.meter, isNull);
    expect(result.serial, 'UT-0009911');
  });

  test('a serial alone does not qualify as a reading', () {
    for (final line in ['LT-0098812', 'SERIAL NO: 4749645', 'VOLTAGE 10000']) {
      final result = extract([TextRegion(line, insideGuide: true)], demoMeters);
      expect(result.tier, Tier.low);
      expect(result.value, isNull);
    }
  });

  test(
    'digits outside the guide are ignored and ambiguous unlabeled text is blocked',
    () {
      expect(
        extract([
          const TextRegion('12345', insideGuide: false),
          serial,
        ], demoMeters).tier,
        Tier.low,
      );
      expect(
        extract([
          const TextRegion('O1532', insideGuide: true),
          const TextRegion('97964', insideGuide: true),
        ], demoMeters).tier,
        Tier.low,
      );
    },
  );

  test('only closely sized numeric edits and valid serials are allowed', () {
    expect(validEdit('12346', '12345'), isTrue);
    expect(validEdit('123.4', '12345'), isTrue);
    for (final value in [
      '12',
      '.12345',
      '12345.',
      '123e45',
      '-12345',
      '1234.5.6',
    ]) {
      expect(validEdit(value, '12345'), isFalse);
    }
    expect(validSerial('LT-0098812'), isTrue);
    expect(validSerial('BAD'), isFalse);
    expect(matchMeter('lt 0098812', demoMeters)?.name, 'Ayesha Malik');
  });
  test('ordinary Android installs use the live camera without a project', () {
    expect(
      resolveMode(demoRequested: false, android: true, url: '', key: ''),
      AppMode.local,
    );
    expect(
      resolveMode(demoRequested: true, android: true, url: '', key: ''),
      AppMode.demo,
    );
    expect(
      resolveMode(demoRequested: false, android: false, url: '', key: ''),
      AppMode.demo,
    );
    expect(
      resolveMode(
        demoRequested: false,
        android: true,
        url: 'configured',
        key: 'public-key',
      ),
      AppMode.cloud,
    );
  });

  test('reads units first and spaced LCD digits without guessing a serial', () {
    for (final text in ['kWh 012345', 'TOTAL 012345', '0 1 2 3 4 5 kWh']) {
      final r = extract([TextRegion(text, insideGuide: true)], const []);
      expect(r.value, '012345', reason: text);
      expect(r.serial, isNull, reason: text);
      expect(r.tier, Tier.medium);
    }
  });

  test('recognises attached units and grouped readings inside the display', () {
    for (final text in ['012345kWh', '012 345', '012 345 kWh', 'O12345']) {
      final result = extract([TextRegion(text, insideGuide: true)], const []);
      expect(result.value, '012345', reason: text);
      expect(result.serial, isNull, reason: text);
      expect(result.tier, Tier.medium);
    }
    expect(
      extract([
        const TextRegion('12345.6kWh', insideGuide: true),
      ], const []).value,
      '12345.6',
    );
  });

  test('a known or labelled O-prefixed serial is never a leading zero', () {
    const meter = Meter('1', 'O12345', '', '', '', 'electricity', 6, 0, 0);
    for (final r in [
      extract([const TextRegion('O12345', insideGuide: true)], [meter]),
      extract([
        const TextRegion('Serial: O12345', insideGuide: true),
      ], const []),
      extract([const TextRegion('O12345', insideGuide: false)], const []),
    ]) {
      expect(r.value, isNull);
      expect(r.serial, 'O12345');
    }
  });

  test('repeated evidence for one value is not a second reading', () {
    const other = TextRegion('54321', insideGuide: true);
    expect(extract([reading, reading], const []).tier, Tier.medium);
    expect(extract([reading, reading, other], const []).tier, Tier.low);
  });

  group('angled photos', () {
    test('a row ML Kit split into pieces is rejoined', () {
      final result = extract(const [
        TextRegion(
          '0012',
          insideGuide: true,
          area: 6000,
          bounds: Rectangle(100, 100, 120, 50),
        ),
        // Slightly lower, as on a tilted display.
        TextRegion(
          '345',
          insideGuide: true,
          area: 4500,
          bounds: Rectangle(232, 109, 90, 50),
        ),
      ], const []);
      expect(result.value, '0012345');
      expect(result.tier, Tier.medium);
    });

    test('pieces on different rows are not joined', () {
      final result = extract(const [
        TextRegion(
          '0012',
          insideGuide: true,
          area: 6000,
          bounds: Rectangle(100, 100, 120, 50),
        ),
        TextRegion(
          '345',
          insideGuide: true,
          area: 4500,
          bounds: Rectangle(232, 190, 90, 50),
        ),
      ], const []);
      expect(result.value, isNot('0012345'));
    });

    test('a fragment of the reading does not make it LOW', () {
      final result = extract(const [
        TextRegion('12345', insideGuide: true, area: 9000),
        TextRegion('2345', insideGuide: true, area: 2000),
      ], const []);
      expect(result.value, '12345');
      expect(result.tier, Tier.medium);
    });

    test('a much smaller second number only costs one point', () {
      final result = extract(const [
        TextRegion('12345', insideGuide: true, area: 9000),
        TextRegion('7788', insideGuide: true, area: 1500),
      ], const []);
      expect(result.value, '12345');
      expect(result.score, 3);
      expect(result.candidates, ['12345', '7788']);
    });

    test('spaces ML Kit adds inside a row are removed', () {
      for (final text in ['00 1234', '001 234 5', '0 0 1 2 3 4']) {
        expect(
          extract([TextRegion(text, insideGuide: true)], const []).value,
          text.replaceAll(' ', ''),
          reason: text,
        );
      }
      // Two long groups are two separate numbers.
      expect(
        extract(const [
          TextRegion('2024 0512', insideGuide: true),
        ], const []).value,
        isNot('20240512'),
      );
    });
  });
}
