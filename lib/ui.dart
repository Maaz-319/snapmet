import 'dart:typed_data';

// Keep compatibility with Flutter SDKs that bundle Material.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'domain.dart';

const ink = Color(0xff142e27);
const forest = Color(0xff123e33);
const green = Color(0xff205c49);
const mint = Color(0xffe4f2e8);
const lime = Color(0xffdcf289);
const canvas = Color(0xfff5f7f2);
const line = Color(0xffd9e3db);
const muted = Color(0xff52665d);
const amber = Color(0xff704305);
const sand = Color(0xffffedcb);
const danger = Color(0xff902d2a);
const blush = Color(0xffffe7e2);

ThemeData snapTheme() => ThemeData(
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(seedColor: green).copyWith(
    primary: forest,
    onPrimary: Colors.white,
    surface: canvas,
    onSurface: ink,
    error: danger,
  ),
  scaffoldBackgroundColor: canvas,
  appBarTheme: const AppBarTheme(
    backgroundColor: canvas,
    foregroundColor: ink,
    scrolledUnderElevation: 0,
    centerTitle: false,
    titleTextStyle: TextStyle(
      fontSize: 19,
      fontWeight: FontWeight.w800,
      color: ink,
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: Colors.white,
    labelStyle: const TextStyle(color: muted),
    contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 16),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(15),
      borderSide: const BorderSide(color: line),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(15),
      borderSide: const BorderSide(color: line),
    ),
  ),
  textTheme: ThemeData.light().textTheme.apply(
    bodyColor: ink,
    displayColor: ink,
  ),
  iconButtonTheme: IconButtonThemeData(
    style: IconButton.styleFrom(
      minimumSize: const Size(48, 48),
      foregroundColor: forest,
    ),
  ),
);

Widget eyebrow(String label, {Color color = muted}) => Text(
  label,
  style: TextStyle(
    color: color,
    fontSize: 12,
    fontWeight: FontWeight.w800,
    letterSpacing: 1.65,
  ),
);
Widget title(String label, {double size = 32, Color color = ink}) => Text(
  label,
  style: TextStyle(
    color: color,
    fontSize: size,
    fontWeight: FontWeight.w900,
    letterSpacing: -0.9,
    height: 1.08,
  ),
);
Widget copy(String label, {Color color = muted}) =>
    Text(label, style: TextStyle(color: color, fontSize: 15, height: 1.38));

String formatNumber(num n) => n == n.roundToDouble()
    ? n.toInt().toString()
    : n.toStringAsFixed(7).replaceFirst(RegExp(r'\.?0+$'), '');
String readingText(String value) {
  final parts = value.split('.');
  final integer = parts.first;
  final spaced = integer.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]},',
  );
  return parts.length == 1 ? spaced : '$spaced.${parts.last}';
}

class Brand extends StatelessWidget {
  const Brand({super.key, this.onDark = false, this.compact = false});
  final bool onDark, compact;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: compact ? 36 : 44,
        height: compact ? 36 : 44,
        decoration: BoxDecoration(
          color: onDark ? lime : forest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(
          Icons.document_scanner_outlined,
          color: onDark ? ink : lime,
          size: compact ? 21 : 25,
        ),
      ),
      const SizedBox(width: 10),
      Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            'SnapMeter',
            style: TextStyle(
              color: onDark ? Colors.white : ink,
              fontSize: compact ? 21 : 25,
              fontWeight: FontWeight.w900,
              letterSpacing: -.65,
            ),
          ),
        ),
      ),
    ],
  );
}

class Primary extends StatelessWidget {
  const Primary(
    this.label,
    this.onTap, {
    super.key,
    this.icon,
    this.highlight = false,
    this.busy = false,
  });
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool highlight, busy;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FilledButton(
      onPressed: busy ? null : onTap,
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 64),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
        backgroundColor: highlight ? lime : forest,
        foregroundColor: highlight ? ink : Colors.white,
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (busy)
            const Padding(
              padding: EdgeInsets.only(right: 10),
              child: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (icon != null)
            Padding(
              padding: const EdgeInsets.only(right: 9),
              child: Icon(icon),
            ),
          Flexible(child: Text(label, textAlign: TextAlign.center)),
        ],
      ),
    ),
  );
}

class Secondary extends StatelessWidget {
  const Secondary(this.label, this.onTap, {super.key, this.icon});
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: forest,
        minimumSize: const Size(0, 50),
        side: const BorderSide(color: Color(0xffafc3b7)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[Icon(icon, size: 19), const SizedBox(width: 8)],
          Flexible(child: Text(label, textAlign: TextAlign.center)),
        ],
      ),
    ),
  );
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.color = Colors.white,
    this.padding = const EdgeInsets.all(16),
    this.borderColor = line,
  });
  final Widget child;
  final Color color, borderColor;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding,
    decoration: BoxDecoration(
      color: color,
      border: Border.all(color: borderColor),
      borderRadius: BorderRadius.circular(19),
    ),
    child: child,
  );
}

class Status extends StatelessWidget {
  const Status(
    this.label,
    this.icon, {
    super.key,
    this.foreground = green,
    this.background = mint,
  });
  final String label;
  final IconData icon;
  final Color foreground, background;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(24),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: foreground),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              color: foreground,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    ),
  );
}

Widget syncBadge(SyncState state) => switch (state) {
  SyncState.local => const Status('Saved on device', Icons.phone_android),
  SyncState.synced => const Status('Synced', Icons.cloud_done_outlined),
  SyncState.pending => const Status(
    'Pending',
    Icons.schedule,
    foreground: amber,
    background: sand,
  ),
  SyncState.failed => const Status(
    'Failed · tap Sync now',
    Icons.error_outline,
    foreground: danger,
    background: blush,
  ),
};
Widget connectionBadge(bool online) => online
    ? const Status('Online', Icons.wifi)
    : const Status(
        'Offline',
        Icons.wifi_off,
        foreground: amber,
        background: sand,
      );

class Notice extends StatelessWidget {
  const Notice(
    this.heading,
    this.message,
    this.icon, {
    super.key,
    this.error = false,
    this.warning = false,
  });
  final String heading, message;
  final IconData icon;
  final bool error, warning;
  @override
  Widget build(BuildContext context) {
    final fg = error
        ? danger
        : warning
        ? amber
        : forest;
    final bg = error
        ? blush
        : warning
        ? sand
        : mint;
    return Panel(
      color: bg,
      borderColor: bg,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: fg),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  heading,
                  style: TextStyle(
                    color: fg,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                copy(message, color: fg),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class FramePage extends StatelessWidget {
  const FramePage({
    super.key,
    this.heading,
    this.appActions,
    required this.content,
    this.footer,
    this.canGoBack = true,
    this.bottomNav,
    this.padding = const EdgeInsets.fromLTRB(20, 12, 20, 16),
  });
  final String? heading;
  final List<Widget>? appActions;
  final Widget content;
  final Widget? footer, bottomNav;
  final bool canGoBack;
  final EdgeInsets padding;

  static Widget bound(Widget child, {double width = 510}) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: child,
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: heading == null
        ? null
        : AppBar(
            automaticallyImplyLeading: canGoBack,
            title: Text(heading!),
            actions: appActions,
          ),
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: bound(Padding(padding: padding, child: content)),
            ),
          ),
          if (footer != null)
            Material(
              color: canvas,
              child: bound(
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
                  child: SafeArea(
                    top: false,
                    bottom: bottomNav == null,
                    child: footer!,
                  ),
                ),
              ),
            ),
          if (bottomNav == null && footer == null)
            SizedBox(height: MediaQuery.paddingOf(context).bottom),
        ],
      ),
    ),
    bottomNavigationBar: bottomNav,
  );
}

class PhotoThumb extends StatelessWidget {
  const PhotoThumb(this.bytes, {super.key, this.size = 57, this.onTap});
  final Uint8List bytes;
  final double size;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final tile = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox.square(
        dimension: size,
        child: Image.memory(
          bytes,
          fit: BoxFit.cover,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) =>
              const ColoredBox(color: mint, child: Icon(Icons.image_outlined)),
        ),
      ),
    );
    if (onTap == null) return tile;
    return Semantics(
      button: true,
      label: 'Zoom meter photo',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: tile,
      ),
    );
  }
}

class DashArt extends StatelessWidget {
  const DashArt({super.key});
  @override
  Widget build(BuildContext context) =>
      const CustomPaint(size: Size(113, 86), painter: _DashPainter());
}

class _DashPainter extends CustomPainter {
  const _DashPainter();
  @override
  void paint(Canvas c, Size s) {
    final grid = Paint()
      ..color = const Color(0xff3c6859)
      ..strokeWidth = 1;
    for (var x = 0.0; x < s.width; x += 12) {
      for (var y = 3.0; y < s.height; y += 12) {
        c.drawCircle(Offset(x, y), 1, grid);
      }
    }
    final stroke = Paint()
      ..color = lime
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final body = RRect.fromRectAndRadius(
      const Rect.fromLTWH(25, 11, 64, 64),
      const Radius.circular(13),
    );
    c.drawRRect(body, Paint()..color = forest);
    c.drawRRect(body, stroke);
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(36, 23, 42, 25),
        const Radius.circular(5),
      ),
      stroke,
    );
    for (var i = 0; i < 3; i++) {
      c.drawLine(Offset(42 + i * 11, 33), Offset(48 + i * 11, 33), stroke);
      c.drawLine(Offset(42 + i * 11, 38), Offset(48 + i * 11, 38), stroke);
    }
    c.drawCircle(const Offset(57, 62), 4, stroke);
    c.drawLine(const Offset(7, 31), const Offset(14, 31), stroke);
    c.drawLine(const Offset(100, 62), const Offset(107, 62), stroke);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

Future<bool> confirm(
  BuildContext context,
  String heading,
  String text,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(heading),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

String timeLabel(BuildContext context, DateTime value) =>
    MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(TimeOfDay.fromDateTime(value.toLocal()));
