// Keep compatibility with Flutter SDKs that bundle Material.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'camera_screen.dart' show Tips;
import 'domain.dart';
import 'services.dart';
import 'ui.dart';

void zoomPhoto(BuildContext context, Uint8List photo) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: const Color(0xff0c231c),
        appBar: AppBar(
          backgroundColor: const Color(0xff0c231c),
          foregroundColor: Colors.white,
          title: const Text(
            'Meter photo',
            style: TextStyle(color: Colors.white),
          ),
        ),
        body: SafeArea(
          child: Center(
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 5,
              child: Image.memory(photo, semanticLabel: 'Meter photo'),
            ),
          ),
        ),
      ),
    ),
  );
}

Widget fieldLabel(String caption, String value) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    eyebrow(caption),
    const SizedBox(height: 4),
    Text(
      value,
      style: const TextStyle(
        color: ink,
        fontSize: 16,
        fontWeight: FontWeight.w800,
      ),
    ),
  ],
);

class ReviewPage extends StatefulWidget {
  const ReviewPage({
    super.key,
    required this.capture,
    required this.state,
    required this.onRetake,
    required this.onBack,
    required this.onSave,
  });
  final Capture capture;
  final AppState state;
  final VoidCallback onRetake, onBack;
  final Future<void> Function(String, String, Meter?, bool) onSave;
  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  late final Extraction ocr = widget.capture.extraction;
  late String value = ocr.value ?? '';
  late Meter? meter = ocr.meter;
  late String serial =
      meter?.serial ??
      (widget.state.local && validSerial(ocr.serial ?? '') ? ocr.serial! : '');
  bool busy = false;
  String? saveError;
  double? get consumption =>
      meter == null ? null : double.parse(value) - meter!.previous;
  bool get abnormal =>
      consumption != null &&
      (consumption! < 0 ||
          (meter!.average > 0 && consumption! > 3 * meter!.average));
  bool get duplicate =>
      serial.isNotEmpty && widget.state.duplicate(serial, widget.capture.at);

  List<Widget> back() => [
    IconButton(
      onPressed: busy ? null : widget.onBack,
      tooltip: 'Close review',
      icon: const Icon(Icons.close),
    ),
  ];

  Future<void> edit() async {
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => EditPage(initial: value, ocr: ocr.value!),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        value = result;
        saveError = null;
      });
    }
  }

  Future<void> search() async {
    final selected = await Navigator.of(context)
        .push<({String serial, Meter? meter})>(
          MaterialPageRoute(
            builder: (_) => MeterSearch(
              meters: widget.state.meters,
              initial: serial.isEmpty ? (ocr.serial ?? '') : serial,
              local: widget.state.local,
            ),
          ),
        );
    if (selected != null && mounted) {
      setState(() {
        serial = selected.serial;
        meter = selected.meter;
        saveError = null;
      });
    }
  }

  Future<void> retake() async {
    if (busy) return;
    if (ocr.tier == Tier.low ||
        await confirm(
          context,
          'Retake this photo?',
          'The current photo and any changes will be discarded.',
          'Retake',
        )) {
      widget.onRetake();
    }
  }

  Future<void> submit() async {
    if (busy || serial.isEmpty || ocr.tier == Tier.low) return;
    final needsConfirm = abnormal || duplicate;
    setState(() {
      busy = true;
      saveError = null;
    });
    try {
      if (needsConfirm) {
        final warn = [
          if (abnormal) 'This reading falls outside the usual range.',
          if (duplicate) 'This meter already has a reading this billing month.',
        ].join(' ');
        if (!await confirm(
          context,
          'Submit anyway?',
          '$warn Check the photo and reading before you continue.',
          'Submit reading',
        )) {
          return;
        }
      }
      await widget.onSave(value, serial, meter, needsConfirm);
    } catch (_) {
      if (mounted) {
        setState(
          () => saveError =
              'The reading wasn’t saved. Keep this screen open and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ocr.tier == Tier.low) {
      final (heading, message) = switch (ocr.issue) {
        ScanIssue.photoUnavailable => (
          'Photo could not be opened',
          'Take another photo. If the camera keeps failing, reopen SnapMeter.',
        ),
        ScanIssue.engineUnavailable => (
          'Text scanner unavailable',
          'Both scan attempts failed. Reopen SnapMeter. If this continues, report the scanner error to support.',
        ),
        ScanIssue.timedOut => (
          'Text scanner timed out',
          'Try another scan. If the scanner keeps timing out, reopen SnapMeter.',
        ),
        ScanIssue.processingFailed => (
          'Couldn’t process the meter photo',
          'Take another photo. If this continues, report the photo processing error to support.',
        ),
        ScanIssue.conflictingReadings => (
          'The readings don’t match',
          'Fit only the full row of display digits in the box, including any decimal point. Take another photo.',
        ),
        ScanIssue.outsideFrame => (
          'Numbers may be outside the box',
          'Move the large display digits into the frame. Keep barcodes and printed labels out of it.',
        ),
        ScanIssue.segmentsUnconfirmed => (
          'Digits seen but not confirmed',
          'Move closer, avoid glare and fill the box with the display digits. Then take another photo.',
        ),
        ScanIssue.textOnly => (
          'No complete meter reading found',
          'The scanner saw text, but not a full reading. Move closer and fit all display digits inside the box.',
        ),
        _ => (
          'Couldn’t read the numbers clearly',
          'Move closer and tilt the phone to cut reflections. Keep all display digits in the box.',
        ),
      };
      return FramePage(
        heading: 'Retake photo',
        canGoBack: false,
        appActions: back(),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Notice(heading, message, Icons.error_outline, error: true),
            const SizedBox(height: 15),
            Row(
              children: [
                PhotoThumb(
                  widget.capture.bytes,
                  size: 82,
                  onTap: () => zoomPhoto(context, widget.capture.bytes),
                ),
                const SizedBox(width: 12),
                Expanded(child: copy('Tap to check the captured photo.')),
              ],
            ),
            const SizedBox(height: 18),
            const Panel(child: Tips()),
          ],
        ),
        footer: Primary('Retake', retake, icon: Icons.camera_alt_outlined),
      );
    }
    final check = ocr.tier == Tier.medium;
    return FramePage(
      heading: 'Review reading',
      canGoBack: false,
      appActions: back(),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: eyebrow('01  CHECK THE NUMBER', color: green)),
              Flexible(
                child: check
                    ? const Status(
                        'Please check',
                        Icons.warning_amber_rounded,
                        foreground: amber,
                        background: sand,
                      )
                    : const Status('Looks good', Icons.check_circle_outline),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Panel(
            color: check ? sand : Colors.white,
            borderColor: check ? const Color(0xffd6ad64) : line,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          eyebrow('METER READING'),
                          Text(
                            readingText(value),
                            style: const TextStyle(
                              color: ink,
                              fontSize: 41,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w800,
                              letterSpacing: -2,
                              height: 1.14,
                            ),
                          ),
                          copy(meter?.unit ?? 'units'),
                        ],
                      ),
                    ),
                    PhotoThumb(
                      widget.capture.bytes,
                      size: 63,
                      onTap: () => zoomPhoto(context, widget.capture.bytes),
                    ),
                  ],
                ),
                if (check)
                  Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: copy(
                      ocr.fromSegments
                          ? 'Read from the seven-segment display. Check every digit against the photo.'
                          : 'Please check this number against the photo.',
                      color: amber,
                    ),
                  ),
                TextButton.icon(
                  onPressed: busy ? null : edit,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  label: Text(
                    value == ocr.value
                        ? 'Edit reading'
                        : 'Reading edited · Edit',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 15),
          eyebrow(
            widget.state.local
                ? '02  CHECK THE METER SERIAL'
                : '02  CHECK THE HOUSE',
            color: green,
          ),
          const SizedBox(height: 8),
          if (widget.state.local)
            Panel(
              padding: const EdgeInsets.all(13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title(
                    serial.isEmpty ? 'Meter serial needed' : serial,
                    size: 21,
                  ),
                  const SizedBox(height: 5),
                  copy(
                    serial.isEmpty
                        ? 'Enter the serial printed on the meter. It is different from the changing display reading.'
                        : 'Check this against the serial printed on the meter.',
                  ),
                  const SizedBox(height: 8),
                  Secondary(
                    serial.isEmpty ? 'Enter meter serial' : 'Change serial',
                    busy ? null : search,
                    icon: Icons.edit_outlined,
                  ),
                ],
              ),
            )
          else if (meter case final Meter found)
            Panel(
              padding: const EdgeInsets.all(13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.home_outlined, color: forest),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            title(found.name, size: 20),
                            const SizedBox(height: 4),
                            copy(found.address),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 20,
                    runSpacing: 9,
                    children: [
                      fieldLabel('CONSUMER NO.', found.reference),
                      fieldLabel('METER SERIAL', found.serial),
                    ],
                  ),
                ],
              ),
            )
          else
            Panel(
              padding: const EdgeInsets.all(13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title(
                    serial.isEmpty
                        ? 'Meter not recognised'
                        : 'Unregistered meter',
                    size: 20,
                  ),
                  const SizedBox(height: 5),
                  copy(
                    serial.isEmpty
                        ? 'Search for the meter number to check the house.'
                        : '$serial · This reading will be flagged for review.',
                  ),
                  const SizedBox(height: 8),
                  Secondary(
                    serial.isEmpty
                        ? 'Search meter number'
                        : 'Change meter number',
                    busy ? null : search,
                    icon: Icons.search,
                  ),
                ],
              ),
            ),
          if (meter case final Meter found) ...[
            const SizedBox(height: 9),
            Panel(
              color: mint,
              borderColor: mint,
              child: Wrap(
                spacing: 21,
                runSpacing: 10,
                children: [
                  fieldLabel(
                    'PREVIOUS READING',
                    readingText(formatNumber(found.previous)),
                  ),
                  fieldLabel(
                    widget.state.local
                        ? 'SINCE LAST READING'
                        : 'CONSUMED THIS CYCLE',
                    '${readingText(formatNumber(consumption!))} ${found.unit}',
                  ),
                ],
              ),
            ),
          ],
          if (abnormal || duplicate) ...[
            const SizedBox(height: 10),
            Notice(
              'Check before submitting',
              [
                if (abnormal) 'This reading is outside the usual range.',
                if (duplicate)
                  'This meter was already read this billing month.',
              ].join(' '),
              Icons.warning_amber_rounded,
              warning: true,
            ),
          ],
          if (saveError != null) ...[
            const SizedBox(height: 10),
            Notice(
              'Couldn’t save',
              saveError!,
              Icons.error_outline,
              error: true,
            ),
          ],
        ],
      ),
      footer: Column(
        children: [
          Primary(
            'Submit reading',
            serial.isEmpty ? null : submit,
            icon: Icons.check,
            busy: busy,
          ),
          TextButton.icon(
            onPressed: busy ? null : retake,
            icon: const Icon(Icons.camera_alt_outlined, size: 19),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            label: const Text('Retake photo'),
          ),
        ],
      ),
    );
  }
}

class EditPage extends StatefulWidget {
  const EditPage({super.key, required this.initial, required this.ocr});
  final String initial, ocr;
  @override
  State<EditPage> createState() => _EditPageState();
}

class _EditPageState extends State<EditPage> {
  late final controller = TextEditingController(text: widget.initial);
  String? error;

  void apply() {
    final proposed = controller.text.trim();
    if (!validEdit(proposed, widget.ocr)) {
      final count = digitCount(widget.ocr);
      setState(
        () => error =
            'Enter ${count - 1}–${count + 1} digits to match the photo.',
      );
      return;
    }
    Navigator.of(context).pop(proposed);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FramePage(
    heading: 'Edit reading',
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        copy(
          'Enter the number shown in the photo. The original scan will be kept for review.',
        ),
        const SizedBox(height: 13),
        TextField(
          autofocus: true,
          controller: controller,
          onSubmitted: (_) => apply(),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
            LengthLimitingTextInputFormatter(10),
          ],
          decoration: InputDecoration(
            labelText: 'Meter reading',
            errorText: error,
            errorMaxLines: 3,
          ),
        ),
      ],
    ),
    footer: Primary('Apply reading', apply, icon: Icons.check),
  );
}

class MeterSearch extends StatefulWidget {
  const MeterSearch({
    super.key,
    required this.meters,
    required this.initial,
    this.local = false,
  });
  final List<Meter> meters;
  final String initial;
  final bool local;
  @override
  State<MeterSearch> createState() => _MeterSearchState();
}

class _MeterSearchState extends State<MeterSearch> {
  late final search = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = search.text.trim().toUpperCase();
    final query = normalizeSerial(text);
    final matches = widget.meters
        .where((m) => normalizeSerial(m.serial).contains(query))
        .toList();
    final canRegister =
        validSerial(text) && matchMeter(text, widget.meters) == null;
    return FramePage(
      heading: widget.local ? 'Meter serial' : 'Find meter',
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          copy('Enter the meter number printed on the face.'),
          const SizedBox(height: 12),
          TextField(
            controller: search,
            onChanged: (_) => setState(() {}),
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            inputFormatters: [LengthLimitingTextInputFormatter(25)],
            decoration: const InputDecoration(
              labelText: 'Meter serial',
              prefixIcon: Icon(Icons.search),
            ),
          ),
          const SizedBox(height: 14),
          if (!widget.local && matches.isEmpty)
            const Notice(
              'No matching meter',
              'Check the number, or use it as an unregistered meter.',
              Icons.search_off_outlined,
              warning: true,
            ),
          for (final meter in matches.take(40))
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Panel(
                padding: EdgeInsets.zero,
                child: ListTile(
                  title: Text(
                    meter.serial,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text('${meter.name} · ${meter.address}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(
                    context,
                  ).pop((serial: meter.serial, meter: meter)),
                ),
              ),
            ),
        ],
      ),
      footer: widget.local
          ? Primary(
              'Use this serial',
              validSerial(text)
                  ? () {
                      final meter = matchMeter(text, widget.meters);
                      Navigator.of(
                        context,
                      ).pop((serial: meter?.serial ?? text, meter: meter));
                    }
                  : null,
              icon: Icons.check,
            )
          : canRegister
          ? Primary('Use as unregistered', () async {
              if (!await confirm(
                    context,
                    'Use an unregistered meter?',
                    '$text is not in the saved meter list. A supervisor can review it later.',
                    'Use this number',
                  ) ||
                  !context.mounted) {
                return;
              }
              Navigator.of(context).pop((serial: text, meter: null as Meter?));
            }, icon: Icons.flag_outlined)
          : null,
    );
  }
}

class SummaryPage extends StatelessWidget {
  const SummaryPage({
    super.key,
    required this.reading,
    required this.state,
    required this.onNext,
    required this.onHome,
  });
  final Reading reading;
  final AppState state;
  final VoidCallback onNext, onHome;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: state,
    builder: (context, _) => FramePage(
      heading: 'Reading complete',
      canGoBack: false,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          Panel(
            color: forest,
            borderColor: forest,
            padding: const EdgeInsets.all(21),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: lime,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(Icons.check, color: ink, size: 32),
                ),
                const SizedBox(height: 16),
                eyebrow('SAVED ON THIS DEVICE', color: lime),
                const SizedBox(height: 6),
                title('Reading saved', color: Colors.white),
                const SizedBox(height: 8),
                copy(
                  state.local ? 'Meter ${reading.serial}' : reading.consumer,
                  color: const Color(0xffdceee3),
                ),
              ],
            ),
          ),
          const SizedBox(height: 11),
          ReadingFacts(reading),
          const SizedBox(height: 11),
          if (state.local)
            const Notice(
              'Saved on this phone',
              'You can open the reading and its photo in History, even without internet.',
              Icons.phone_android,
            )
          else
            Notice(
              reading.state == SyncState.synced
                  ? (state.demo ? 'Demo sync complete' : 'Synced')
                  : reading.state == SyncState.failed
                  ? 'Sync needs another try'
                  : 'Waiting to sync',
              reading.state == SyncState.synced
                  ? (state.demo
                        ? 'No data was sent. This was a demo reading.'
                        : 'Your reading and photo have been sent.')
                  : reading.state == SyncState.failed
                  ? 'The reading is safe on this device. Use Sync now in History to retry.'
                  : 'Your reading will sync when a connection is available.',
              reading.state == SyncState.synced
                  ? Icons.cloud_done_outlined
                  : Icons.schedule,
              error: reading.state == SyncState.failed,
              warning: reading.state == SyncState.pending,
            ),
        ],
      ),
      footer: Column(
        children: [
          Primary('Next Meter', onNext, icon: Icons.document_scanner_outlined),
          const SizedBox(height: 6),
          Secondary('Home', onHome, icon: Icons.home_outlined),
        ],
      ),
    ),
  );
}

class ReadingFacts extends StatelessWidget {
  const ReadingFacts(this.reading, {super.key});
  final Reading reading;
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        eyebrow('METER READING'),
        Text(
          readingText(reading.finalValue),
          style: const TextStyle(
            color: ink,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w800,
            fontSize: 41,
            height: 1.15,
            letterSpacing: -2,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 20,
          runSpacing: 9,
          children: [
            fieldLabel('METER SERIAL', reading.serial),
            if (reading.consumed case final double v)
              fieldLabel(
                'CONSUMED THIS CYCLE',
                '${readingText(formatNumber(v))} ${reading.meter!.unit}',
              ),
          ],
        ),
      ],
    ),
  );
}

class HistoryPage extends StatelessWidget {
  const HistoryPage({
    super.key,
    required this.state,
    required this.nav,
    required this.onScan,
  });
  final AppState state;
  final Widget nav;
  final VoidCallback onScan;
  @override
  Widget build(BuildContext context) => FramePage(
    heading: state.local ? 'Reading history' : 'Today’s readings',
    canGoBack: false,
    bottomNav: nav,
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 7,
          children: [
            if (state.local)
              const Status('Saved on device', Icons.phone_android)
            else
              connectionBadge(state.online),
            if (!state.local)
              Status(
                '${state.pending} pending sync',
                Icons.cloud_upload_outlined,
                foreground: state.pending == 0 ? forest : amber,
                background: state.pending == 0 ? mint : sand,
              ),
          ],
        ),
        const SizedBox(height: 13),
        if (state.history.isEmpty)
          const Notice(
            'No readings yet',
            'Your saved meter readings will appear here. Scan a meter to get started.',
            Icons.history,
          )
        else
          for (final item in state.history)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                padding: EdgeInsets.zero,
                child: ListTile(
                  minVerticalPadding: 10,
                  contentPadding: const EdgeInsets.fromLTRB(9, 0, 8, 0),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  leading: PhotoThumb(item.photo, size: 49),
                  title: Text(
                    state.local ? 'Meter ${item.serial}' : item.consumer,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      copy(
                        '${readingText(item.finalValue)}  ·  ${state.local ? '${MaterialLocalizations.of(context).formatShortDate(item.capture.at.toLocal())} · ' : ''}${timeLabel(context, item.capture.at)}',
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          syncBadge(item.state),
                          if (item.flags.isNotEmpty)
                            const Status(
                              'Flagged',
                              Icons.flag_outlined,
                              foreground: amber,
                              background: sand,
                            ),
                        ],
                      ),
                    ],
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          ReadingDetail(reading: item, state: state),
                    ),
                  ),
                ),
              ),
            ),
      ],
    ),
    footer: state.local || (state.history.isEmpty && state.pending == 0)
        ? Primary('Scan Meter', onScan, icon: Icons.document_scanner_outlined)
        : Secondary(
            state.syncing ? 'Syncing…' : 'Sync now',
            !state.online || state.syncing || state.pending == 0
                ? null
                : state.sync,
            icon: Icons.sync,
          ),
  );
}

class ReadingDetail extends StatelessWidget {
  const ReadingDetail({super.key, required this.reading, required this.state});
  final Reading reading;
  final AppState state;
  static const flags = {
    'manually_edited': 'Reading edited',
    'serial_unmatched': 'Meter number entered manually',
    'unregistered': 'Unregistered meter',
    'abnormal': 'Unusual reading',
    'duplicate': 'Repeat reading',
    'no_gps': 'Location unavailable',
  };
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: state,
    builder: (context, _) => FramePage(
      heading: 'Reading details',
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 7,
            runSpacing: 6,
            children: [
              syncBadge(reading.state),
              if (state.demo) const Status('Demo', Icons.science_outlined),
            ],
          ),
          const SizedBox(height: 10),
          title(
            state.local ? 'Meter ${reading.serial}' : reading.consumer,
            size: 25,
          ),
          const SizedBox(height: 5),
          copy(
            '${MaterialLocalizations.of(context).formatMediumDate(reading.capture.at.toLocal())} · ${timeLabel(context, reading.capture.at)}',
          ),
          if (!state.local && reading.meter != null) ...[
            const SizedBox(height: 5),
            copy('${reading.meter!.address} · ${reading.meter!.reference}'),
          ],
          const SizedBox(height: 12),
          ReadingFacts(reading),
          const SizedBox(height: 10),
          Panel(
            child: Wrap(
              spacing: 20,
              runSpacing: 12,
              children: [
                fieldLabel(
                  'PHOTO READING',
                  readingText(reading.capture.extraction.value ?? ''),
                ),
                if (reading.meter case final Meter m)
                  fieldLabel(
                    'PREVIOUS READING',
                    readingText(formatNumber(m.previous)),
                  ),
                fieldLabel(
                  'LOCATION',
                  reading.capture.lat == null
                      ? 'Unavailable'
                      : '${reading.capture.lat!.toStringAsFixed(5)}, ${reading.capture.lng!.toStringAsFixed(5)}',
                ),
              ],
            ),
          ),
          if (reading.flags.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final f in reading.flags)
                  Status(
                    flags[f] ?? f,
                    Icons.flag_outlined,
                    foreground: amber,
                    background: sand,
                  ),
              ],
            ),
          ],
          const SizedBox(height: 11),
          Semantics(
            button: true,
            label: 'Open full stamped meter photo',
            child: InkWell(
              onTap: () => zoomPhoto(context, reading.photo),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(17),
                child: Image.memory(
                  reading.photo,
                  width: double.infinity,
                  height: 270,
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                ),
              ),
            ),
          ),
        ],
      ),
      footer: Secondary(
        'View full photo',
        () => zoomPhoto(context, reading.photo),
        icon: Icons.zoom_in,
      ),
    ),
  );
}
