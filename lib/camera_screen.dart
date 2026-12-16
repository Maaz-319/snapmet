import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
// Keep compatibility with Flutter SDKs that bundle Material.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'domain.dart';
import 'meter_scanner.dart';
import 'reading_screens.dart';
import 'services.dart';
import 'ui.dart';
import 'temp_stub.dart' if (dart.library.io) 'temp_native.dart';

enum _Stage { camera, processing, review, summary }

enum _Sample {
  clear('Clear display', '12345', 'LT-0098812'),
  glare('Glare on display', 'O8457', 'LT-0098825'),
  unreadable('Unreadable display', '—', 'LT-0098812'),
  unknown('Unknown serial', '05275', 'UT-0009911');

  const _Sample(this.label, this.reading, this.serial);
  final String label, reading, serial;
}

class ScanFlow extends StatefulWidget {
  const ScanFlow({super.key, required this.state});
  final AppState state;
  @override
  State<ScanFlow> createState() => _ScanFlowState();
}

class _ScanFlowState extends State<ScanFlow> with WidgetsBindingObserver {
  AppState get state => widget.state;
  bool get isDemo => state.demo;
  bool get canUseNative =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  _Stage stage = _Stage.camera;
  CameraController? camera;
  final scanner = MeterScanner();
  bool opening = true, capturing = false, saving = false, closing = false;
  String? cameraError;
  _Sample sample = _Sample.clear;
  Uint8List? preview, frozen;
  Capture? captured;
  Reading? saved;
  Size viewSize = const Size(350, 430);
  int generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(open());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(scanner.close());
    generation++;
    final c = camera;
    camera = null;
    if (c != null) unawaited(c.dispose().catchError((Object _) {}));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if (stage != _Stage.camera || capturing || isDemo) return;
    if (lifecycle == AppLifecycleState.inactive && camera != null) {
      unawaited(stopCamera());
    } else if (lifecycle == AppLifecycleState.resumed &&
        camera == null &&
        !opening &&
        cameraError == null) {
      unawaited(open());
    }
  }

  Future<void> stopCamera() async {
    final old = camera;
    generation++;
    if (mounted) {
      setState(() {
        camera = null;
        opening = false;
      });
    }
    try {
      await old?.dispose();
    } catch (_) {}
  }

  Future<void> open() async {
    if (isDemo) {
      await setSample(sample);
      return;
    }
    if (!canUseNative) {
      setState(() {
        opening = false;
        cameraError = 'Open SnapMeter on Android for live meter capture.';
      });
      return;
    }
    final request = ++generation;
    setState(() {
      opening = true;
      cameraError = null;
    });
    CameraController? created;
    try {
      final devices = await availableCameras();
      if (devices.isEmpty) throw CameraException('NoCamera', null);
      final back = devices.where(
        (d) => d.lensDirection == CameraLensDirection.back,
      );
      created = CameraController(
        back.isEmpty ? devices.first : back.first,
        ResolutionPreset.veryHigh,
        enableAudio: false,
      );
      await created.initialize();
      await created.lockCaptureOrientation(DeviceOrientation.portraitUp);
      if (state.torch) {
        try {
          await created.setFlashMode(FlashMode.torch);
        } catch (_) {
          state.torch = false;
        }
      }
      if (!mounted || request != generation) {
        await created.dispose();
        return;
      }
      setState(() {
        camera = created;
        opening = false;
      });
    } catch (e) {
      try {
        await created?.dispose();
      } catch (_) {}
      if (!mounted || request != generation) return;
      setState(() {
        opening = false;
        cameraError =
            e is CameraException && e.code.toLowerCase().contains('access')
            ? 'Allow camera access in Android Settings, then try again.'
            : 'The camera couldn’t open. Close other camera apps and try again.';
      });
    }
  }

  Future<void> setSample(_Sample next) async {
    final request = ++generation;
    setState(() {
      sample = next;
      opening = true;
    });
    try {
      final image = await samplePhoto(
        next.reading,
        next.serial,
        blurred: next == _Sample.unreadable,
      );
      if (!mounted || request != generation) return;
      setState(() {
        preview = image;
        opening = false;
      });
    } catch (_) {
      if (mounted && request == generation) {
        setState(() {
          opening = false;
          cameraError = 'Could not load the sample. Try again.';
        });
      }
    }
  }

  Rect guide(Size s) => Rect.fromLTWH(
    s.width * .11,
    s.height * .31,
    s.width * .78,
    s.height * .37,
  );

  Future<void> takePhoto() async {
    if (capturing || opening || (isDemo ? preview == null : camera == null)) {
      return;
    }
    final at = DateTime.now();
    final visibleSize = viewSize;
    final shown = guide(visibleSize);
    final chosen = sample;
    final currentPreview = preview;
    setState(() {
      capturing = true;
      stage = _Stage.processing;
      frozen = currentPreview;
    });
    unawaited(HapticFeedback.mediumImpact());
    XFile? file;
    try {
      late final Capture result;
      if (isDemo) {
        await Future<void>.delayed(const Duration(milliseconds: 380));
        final regions = [
          if (chosen != _Sample.unreadable)
            TextRegion(chosen.reading, insideGuide: true, area: 400),
          if (chosen == _Sample.glare)
            const TextRegion('8451', insideGuide: true, area: 80),
          TextRegion('Serial: ${chosen.serial}', insideGuide: false),
        ];
        result = Capture(
          currentPreview!,
          at,
          extract(regions, state.meters),
          sampleLabel: chosen.label,
        );
      } else {
        file = await camera!.takePicture();
        final position = capturePosition();
        final bytes = await file.readAsBytes();
        if (mounted) setState(() => frozen = bytes);
        // Reading happens in parallel with this one-shot location lookup.
        final extraction = await scanner.readMeter(file.path, (
          bytes: bytes,
          preview: visibleSize,
          guide: shown,
        ), state.meters);
        final gps = await position;
        result = Capture(
          bytes,
          at,
          extraction,
          lat: gps?.latitude,
          lng: gps?.longitude,
          accuracy: gps?.accuracy,
        );
      }
      await stopCamera();
      if (!mounted) return;
      setState(() {
        captured = result;
        stage = _Stage.review;
      });
    } catch (e, stack) {
      logScanFailure('capture', e, stack);
      await stopCamera();
      if (!mounted) return;
      if (frozen case final Uint8List photo) {
        setState(() {
          captured = Capture(
            photo,
            at,
            const Extraction(
              null,
              null,
              null,
              0,
              issue: ScanIssue.processingFailed,
            ),
          );
          stage = _Stage.review;
        });
      } else {
        setState(() {
          stage = _Stage.camera;
          cameraError =
              'Could not take the photo. Reopen the camera and try again.';
        });
      }
    } finally {
      if (file != null) {
        try {
          // The JPEG used by ML Kit is temporary, not part of the reading.
          await removeTemporaryCapture(file.path);
        } catch (_) {}
      }
      capturing = false;
    }
  }

  Future<void> toggleTorch() async {
    if (camera == null || capturing) return;
    final want = !state.torch;
    try {
      await camera!.setFlashMode(want ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => state.torch = want);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Torch isn’t available. Try moving into better light.',
            ),
          ),
        );
      }
    }
  }

  Future<void> tips() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => const SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Tips(),
      ),
    ),
  );

  Future<void> fresh() async {
    if (!mounted) return;
    setState(() {
      captured = null;
      frozen = null;
      saved = null;
      cameraError = null;
      stage = _Stage.camera;
    });
    await open();
  }

  Future<void> exit() async {
    if (saving || capturing || closing) return;
    if (stage == _Stage.review &&
        !await confirm(
          context,
          'Discard this photo?',
          'This reading hasn’t been saved. Leave without it?',
          'Discard photo',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => closing = true);
    await Future<void>.delayed(Duration.zero);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> save(
    String value,
    String serial,
    Meter? meter,
    bool reviewed,
  ) async {
    setState(() => saving = true);
    try {
      final item = await state.submit(
        captured!,
        value,
        serial,
        meter,
        reviewedWarnings: reviewed,
      );
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      setState(() {
        saved = item;
        stage = _Stage.summary;
      });
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  AppBar bar(String title) => AppBar(
    title: Text(title),
    leading: IconButton(
      onPressed: capturing || saving ? null : exit,
      tooltip: 'Back',
      icon: const Icon(Icons.arrow_back),
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: closing || (!capturing && !saving && stage != _Stage.review),
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(exit());
    },
    child: switch (stage) {
      _Stage.camera => cameraPage(),
      _Stage.processing => Scaffold(
        appBar: bar('Reading meter'),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (frozen case final Uint8List photo) ...[
                PhotoThumb(photo, size: 154),
                const SizedBox(height: 20),
              ],
              const CircularProgressIndicator(),
              const SizedBox(height: 15),
              Semantics(
                liveRegion: true,
                child: title('Reading meter…', size: 24),
              ),
              const SizedBox(height: 6),
              copy('Keep this screen open.'),
            ],
          ),
        ),
      ),
      _Stage.review => ReviewPage(
        capture: captured!,
        state: state,
        onRetake: fresh,
        onBack: exit,
        onSave: save,
      ),
      _Stage.summary => SummaryPage(
        reading: saved!,
        state: state,
        onNext: fresh,
        onHome: exit,
      ),
    },
  );

  Widget cameraPage() => Scaffold(
    backgroundColor: const Color(0xff0c231c),
    appBar: AppBar(
      backgroundColor: const Color(0xff0c231c),
      foregroundColor: Colors.white,
      leading: IconButton(
        tooltip: 'Cancel scan',
        onPressed: exit,
        icon: const Icon(Icons.close, color: Colors.white),
      ),
      title: const Text('Scan Meter', style: TextStyle(color: Colors.white)),
      actions: [
        if (!isDemo)
          IconButton(
            tooltip: state.torch ? 'Turn torch off' : 'Turn torch on',
            onPressed: camera == null ? null : toggleTorch,
            icon: Icon(
              state.torch ? Icons.flashlight_on : Icons.flashlight_off_outlined,
              color: lime,
            ),
          ),
        IconButton(
          tooltip: 'Tips for a good photo',
          onPressed: tips,
          icon: const Icon(Icons.help_outline, color: Colors.white),
        ),
      ],
    ),
    body: SafeArea(
      child: FramePage.bound(
        Column(
          children: [
            if (isDemo)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 3, 16, 9),
                child: Row(
                  children: [
                    const Status('Demo', Icons.science_outlined),
                    const SizedBox(width: 9),
                    Expanded(
                      child: PopupMenuButton<_Sample>(
                        tooltip: 'Choose sample meter',
                        initialValue: sample,
                        onSelected: setSample,
                        itemBuilder: (_) => [
                          for (final s in _Sample.values)
                            PopupMenuItem(value: s, child: Text(s.label)),
                        ],
                        child: Container(
                          alignment: Alignment.centerLeft,
                          constraints: const BoxConstraints(minHeight: 48),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xff254238),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  sample.label,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const Icon(
                                Icons.expand_more,
                                color: Colors.white,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: LayoutBuilder(
                    builder: (context, c) {
                      viewSize = c.biggest;
                      final controller = camera;
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          const ColoredBox(color: Color(0xff1a352c)),
                          if (isDemo && preview != null)
                            Image.memory(
                              preview!,
                              fit: BoxFit.cover,
                              excludeFromSemantics: true,
                            ),
                          if (controller != null &&
                              controller.value.isInitialized)
                            FittedBox(
                              fit: BoxFit.cover,
                              child: SizedBox(
                                width: controller.value.previewSize!.height,
                                height: controller.value.previewSize!.width,
                                child: CameraPreview(controller),
                              ),
                            ),
                          if (cameraError == null)
                            IgnorePointer(
                              child: CustomPaint(
                                painter: _Guide(guide(viewSize)),
                              ),
                            ),
                          if (opening)
                            const Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircularProgressIndicator(color: lime),
                                  SizedBox(height: 12),
                                  Text(
                                    'Opening camera…',
                                    style: TextStyle(color: Colors.white),
                                  ),
                                ],
                              ),
                            ),
                          if (cameraError case final String message)
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Notice(
                                      'Camera unavailable',
                                      message,
                                      Icons.no_photography_outlined,
                                      error: true,
                                    ),
                                    if (canUseNative || isDemo) ...[
                                      const SizedBox(height: 12),
                                      Primary(
                                        'Try again',
                                        open,
                                        highlight: true,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          if (!opening && cameraError == null)
                            const Positioned(
                              left: 12,
                              right: 12,
                              bottom: 12,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: Color(0xe5122d24),
                                  borderRadius: BorderRadius.all(
                                    Radius.circular(12),
                                  ),
                                ),
                                child: Padding(
                                  padding: EdgeInsets.all(9),
                                  child: Text(
                                    'Fit the meter display inside the box',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 13, 16, 12),
              child: Column(
                children: [
                  SizedBox.square(
                    dimension: 76,
                    child: IconButton.filled(
                      tooltip: 'Take photo',
                      style: IconButton.styleFrom(
                        backgroundColor: lime,
                        foregroundColor: ink,
                        disabledBackgroundColor: const Color(0xff506057),
                        side: const BorderSide(color: Colors.white, width: 3),
                      ),
                      onPressed: opening || cameraError != null
                          ? null
                          : takePhoto,
                      icon: const Icon(Icons.camera_alt_outlined, size: 32),
                    ),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'Take photo',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Guide extends CustomPainter {
  const _Guide(this.rect);
  final Rect rect;
  @override
  void paint(Canvas c, Size s) {
    final box = RRect.fromRectAndRadius(rect, const Radius.circular(12));
    c.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & s),
        Path()..addRRect(box),
      ),
      Paint()..color = const Color(0x66051711),
    );
    c.drawRRect(
      box,
      Paint()
        ..color = const Color(0xaadef28a)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    final p = Paint()
      ..color = lime
      ..strokeWidth = 3.4
      ..strokeCap = StrokeCap.round;
    for (final (pt, dx, dy) in [
      (rect.topLeft, 1, 1),
      (rect.topRight, -1, 1),
      (rect.bottomLeft, 1, -1),
      (rect.bottomRight, -1, -1),
    ]) {
      c.drawLine(pt + Offset(dx * 10.0, 0), pt + Offset(dx * 27.0, 0), p);
      c.drawLine(pt + Offset(0, dy * 10.0), pt + Offset(0, dy * 27.0), p);
    }
  }

  @override
  bool shouldRepaint(covariant _Guide oldDelegate) => rect != oldDelegate.rect;
}

class Tips extends StatelessWidget {
  const Tips({super.key});
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      title('Tips for a good photo', size: 22),
      const SizedBox(height: 12),
      for (final (icon, tip) in const [
        (Icons.center_focus_strong, 'Move closer so the digits fill the box.'),
        (Icons.wb_sunny_outlined, 'Tilt the phone slightly to avoid glare.'),
        (Icons.flashlight_on_outlined, 'Turn on the torch if it’s dark.'),
        (
          Icons.cleaning_services_outlined,
          'Wipe the glass if it’s safe to do so.',
        ),
      ])
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Icon(icon, color: forest, size: 20),
              const SizedBox(width: 10),
              Expanded(child: copy(tip)),
            ],
          ),
        ),
    ],
  );
}
