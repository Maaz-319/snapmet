// Keep compatibility with Flutter SDKs that bundle Material.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:snapmeter/domain.dart';
import 'package:snapmeter/main.dart';
import 'package:snapmeter/reading_screens.dart';
import 'package:snapmeter/services.dart';
import 'package:snapmeter/ui.dart';

void main() {
  setUp(
    () => SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty(),
  );

  testWidgets(
    'field home works at narrow width with large text and labelled targets',
    (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final state = AppState(demo: true, client: null)
        ..ready = true
        ..onboarded = true
        ..reader = const Reader('demo', 'E1001', 'Ali Raza', 'Gulberg North');
      addTearDown(state.dispose);
      await tester.pumpWidget(SnapMeter(state: state));
      await tester.pumpAndSettle();
      expect(find.text('Scan Meter'), findsOneWidget);
      expect(
        tester.getSize(find.widgetWithText(FilledButton, 'Scan Meter')).height,
        greaterThanOrEqualTo(64),
      );
      final semantics = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      semantics.dispose();
    },
  );

  testWidgets('unreadable photo exposes retake, not edit or submit', (
    tester,
  ) async {
    final state = AppState(demo: true, client: null);
    addTearDown(state.dispose);
    final photo = await tester.runAsync(
      () => samplePhoto('—', 'LT-0098812', blurred: true),
    );
    final capture = Capture(
      photo!,
      DateTime(2026, 12, 15),
      const Extraction(null, null, null, 0),
    );
    var retook = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: snapTheme(),
        home: ReviewPage(
          capture: capture,
          state: state,
          onRetake: () => retook = true,
          onBack: () {},
          onSave: (_, _, _, _) async => fail('An unreadable scan cannot save'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Couldn’t read the numbers clearly'), findsOneWidget);
    expect(find.text('Submit reading'), findsNothing);
    expect(find.text('Edit reading'), findsNothing);
    await tester.tap(find.text('Retake'));
    expect(retook, isTrue);
  });

  test(
    'domain rejects a low-confidence submission independently of the screen',
    () async {
      final state = AppState(demo: true, client: null)
        ..reader = const Reader('demo', 'E1001', 'Ali Raza', 'Gulberg North');
      addTearDown(state.dispose);
      final photo = await samplePhoto('12345', 'LT-0098812');
      final capture = Capture(
        photo,
        DateTime(2026, 12, 15),
        const Extraction('12345', 'LT-0098812', null, 2),
      );
      await expectLater(
        state.submit(
          capture,
          '12345',
          'LT-0098812',
          demoMeters.first,
          reviewedWarnings: false,
        ),
        throwsStateError,
      );
    },
  );
  test(
    'a real-mode reading saves locally, does not queue sync and is remembered',
    () async {
      final app = AppState(demo: false, client: null)
        ..reader = const Reader(
          'offline-device',
          'LOCAL',
          'Local reader',
          'Live camera',
        );
      addTearDown(app.dispose);
      final photo = await samplePhoto('12345', 'LT-0098812');
      final capture = Capture(
        photo,
        DateTime.now(),
        const Extraction('12345', 'LT-0098812', null, 4),
      );
      final item = await app.submit(
        capture,
        '12345',
        'LT-0098812',
        null,
        reviewedWarnings: false,
      );
      expect(item.state, SyncState.local);
      expect(app.pending, 0);
      expect(item.photo.length, greaterThan(100));
      expect(app.meters.single.previous, 12345);
      await app.sync();
      final reopened = await LocalStore(app.prefs).list('offline-device');
      expect(reopened.single.state, SyncState.local);
      expect(reopened.single.serial, 'LT-0098812');
    },
  );
}
