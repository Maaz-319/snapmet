import 'dart:async';

import 'package:flutter/foundation.dart';
// Keep compatibility with Flutter SDKs that bundle Material.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'camera_screen.dart';
import 'domain.dart';
import 'reading_screens.dart';
import 'services.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final mode = resolveMode(
    demoRequested: const bool.fromEnvironment('SNAPMETER_DEMO'),
    android: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
    url: projectUrl,
    key: projectKey,
  );
  try {
    if (mode == AppMode.cloud) {
      if (projectUrl.isEmpty || projectKey.isEmpty) {
        throw StateError('Both Supabase settings are required.');
      }
      await Supabase.initialize(url: projectUrl, publishableKey: projectKey);
    }
    final state = AppState(
      demo: mode == AppMode.demo,
      client: mode == AppMode.cloud ? Supabase.instance.client : null,
    );
    runApp(SnapMeter(state: state));
    unawaited(state.init());
  } catch (_) {
    runApp(
      MaterialApp(
        theme: snapTheme(),
        home: const FramePage(
          content: Notice(
            'Setup incomplete',
            'Check the SnapMeter project URL and public key, then reopen the app.',
            Icons.settings_outlined,
            error: true,
          ),
        ),
      ),
    );
  }
}

class SnapMeter extends StatelessWidget {
  const SnapMeter({super.key, required this.state});
  final AppState state;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'SnapMeter',
    debugShowCheckedModeBanner: false,
    theme: snapTheme(),
    home: AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        if (!state.ready) {
          return const Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Brand(),
                  SizedBox(height: 28),
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('Opening SnapMeter…'),
                ],
              ),
            ),
          );
        }
        if (state.bootError case final String error) {
          return FramePage(
            content: Notice(
              'Could not start',
              error,
              Icons.error_outline,
              error: true,
            ),
          );
        }
        if (!state.onboarded) return Onboarding(onDone: state.finishOnboarding);
        if (state.reader == null) return Login(state: state);
        return Workspace(state: state);
      },
    ),
  );
}

class Onboarding extends StatefulWidget {
  const Onboarding({super.key, required this.onDone});
  final VoidCallback onDone;
  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> {
  int step = 0;
  static const steps = [
    (
      'Frame the display',
      'Fit the meter display inside the box. Keep the photo sharp and use the torch in dark spaces.',
      Icons.document_scanner_outlined,
    ),
    (
      'Check the reading',
      'Compare the number with the photo and make sure the consumer details match the house.',
      Icons.fact_check_outlined,
    ),
    (
      'Save and keep moving',
      'Readings are saved on this device first. SnapMeter syncs them when a connection is available.',
      Icons.cloud_done_outlined,
    ),
  ];
  @override
  Widget build(BuildContext context) => FramePage(
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(child: Brand(compact: true)),
            TextButton(
              onPressed: widget.onDone,
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              child: const Text('Skip'),
            ),
          ],
        ),
        const SizedBox(height: 30),
        Container(
          height: 232,
          width: double.infinity,
          decoration: BoxDecoration(
            color: forest,
            borderRadius: BorderRadius.circular(26),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Positioned.fill(child: CustomPaint(painter: DotPattern())),
              Container(
                width: 116,
                height: 116,
                decoration: BoxDecoration(
                  color: lime,
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: const [
                    BoxShadow(color: Color(0x383d6d55), spreadRadius: 12),
                  ],
                ),
                child: Icon(steps[step].$3, color: ink, size: 57),
              ),
              Positioned(
                left: 17,
                top: 17,
                child: eyebrow('FIELD GUIDE', color: const Color(0xffcce2d2)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        eyebrow('STEP ${step + 1} OF 3', color: green),
        const SizedBox(height: 8),
        title(steps[step].$1, size: 38),
        const SizedBox(height: 11),
        copy(steps[step].$2),
        const SizedBox(height: 24),
        Row(
          children: List.generate(
            3,
            (i) => AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: i == step ? 30 : 8,
              height: 8,
              margin: const EdgeInsets.only(right: 6),
              decoration: BoxDecoration(
                color: i == step ? forest : line,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ),
      ],
    ),
    footer: Column(
      children: [
        Primary(
          step == 2 ? 'Get started' : 'Continue',
          step == 2 ? widget.onDone : () => setState(() => step++),
          icon: Icons.arrow_forward,
        ),
        if (step > 0)
          TextButton(
            onPressed: () => setState(() => step--),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            child: const Text('Previous step'),
          ),
      ],
    ),
  );
}

class DotPattern extends CustomPainter {
  const DotPattern();
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xff437161);
    for (double x = 16; x < size.width; x += 16) {
      for (double y = 16; y < size.height; y += 16) {
        canvas.drawCircle(Offset(x, y), 1, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant DotPattern oldDelegate) => false;
}

class Login extends StatefulWidget {
  const Login({super.key, required this.state});
  final AppState state;
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final employee = TextEditingController();
  final password = TextEditingController();
  bool show = false, busy = false;
  String? error;

  Future<void> submit() async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    String? result;
    try {
      result = await widget.state.login(employee.text, password.text);
    } catch (_) {
      result = 'Could not log in. Close the app and try again.';
    }
    if (mounted) {
      setState(() {
        error = result;
        busy = false;
      });
    }
  }

  @override
  void dispose() {
    employee.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FramePage(
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        const Brand(),
        const SizedBox(height: 24),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(19),
          decoration: BoxDecoration(
            color: forest,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    eyebrow('FIELD WORKSPACE', color: lime),
                    const SizedBox(height: 9),
                    title(
                      'Point. Check.\nKeep moving.',
                      size: 28,
                      color: Colors.white,
                    ),
                  ],
                ),
              ),
              const DashArt(),
            ],
          ),
        ),
        const SizedBox(height: 26),
        title('Log in'),
        const SizedBox(height: 7),
        copy('Use your employee details to start reading meters.'),
        const SizedBox(height: 20),
        AutofillGroup(
          child: Column(
            children: [
              TextField(
                controller: employee,
                enabled: !busy,
                textCapitalization: TextCapitalization.characters,
                autofillHints: const [AutofillHints.username],
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Employee ID',
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: password,
                enabled: !busy,
                obscureText: !show,
                onSubmitted: (_) => submit(),
                autofillHints: const [AutofillHints.password],
                decoration: InputDecoration(
                  labelText: 'Password',
                  errorText: error,
                  errorMaxLines: 3,
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    tooltip: show ? 'Hide password' : 'Show password',
                    onPressed: () => setState(() => show = !show),
                    icon: Icon(
                      show
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (widget.state.demo) ...[
          const SizedBox(height: 13),
          Panel(
            color: mint,
            borderColor: mint,
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
            child: Row(
              children: [
                const Icon(Icons.science_outlined, color: forest, size: 19),
                const SizedBox(width: 8),
                Expanded(child: copy('Demo: E1001 / snapmeter', color: forest)),
                TextButton(
                  onPressed: busy
                      ? null
                      : () {
                          employee.text = 'E1001';
                          password.text = 'snapmeter';
                          submit();
                        },
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  child: const Text('Try demo'),
                ),
              ],
            ),
          ),
        ],
      ],
    ),
    footer: Primary('Log in', submit, icon: Icons.arrow_forward, busy: busy),
  );
}

class Workspace extends StatefulWidget {
  const Workspace({super.key, required this.state});
  final AppState state;
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> with WidgetsBindingObserver {
  int page = 0;
  AppState get state => widget.state;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if (lifecycle == AppLifecycleState.resumed) unawaited(state.sync());
  }

  void openCamera() => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => ScanFlow(state: state)));

  Widget nav() => NavigationBar(
    selectedIndex: page,
    backgroundColor: Colors.white,
    indicatorColor: mint,
    onDestinationSelected: (value) => setState(() => page = value),
    destinations: const [
      NavigationDestination(
        icon: Icon(Icons.home_outlined),
        selectedIcon: Icon(Icons.home),
        label: 'Home',
      ),
      NavigationDestination(icon: Icon(Icons.history), label: 'History'),
      NavigationDestination(
        icon: Icon(Icons.person_outline),
        selectedIcon: Icon(Icons.person),
        label: 'Profile',
      ),
      NavigationDestination(
        icon: Icon(Icons.info_outline),
        selectedIcon: Icon(Icons.info),
        label: 'About',
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => switch (page) {
    1 => HistoryPage(state: state, nav: nav(), onScan: openCamera),
    2 => ProfilePage(state: state, nav: nav()),
    3 => AboutPage(nav: nav()),
    _ => FramePage(
      bottomNav: nav(),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: Brand(compact: true)),
              if (!state.local) connectionBadge(state.online),
            ],
          ),
          const SizedBox(height: 28),
          title(
            state.local
                ? 'Ready to scan'
                : 'Hi, ${state.reader!.name.split(' ').first}.',
            size: 38,
          ),
          if (state.reader!.area.isNotEmpty || state.demo) ...[
            const SizedBox(height: 5),
            Row(
              children: [
                if (state.reader!.area.isNotEmpty) ...[
                  const Icon(Icons.place_outlined, color: muted, size: 17),
                  const SizedBox(width: 5),
                  Flexible(child: copy(state.reader!.area)),
                  const SizedBox(width: 8),
                ],
                if (state.demo) const Status('Demo', Icons.science_outlined),
              ],
            ),
          ],
          const SizedBox(height: 24),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: metric(
                  '${state.today.length}',
                  'Saved today',
                  Icons.check_circle_outline,
                  mint,
                  forest,
                ),
              ),
              if (!state.local) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: metric(
                    '${state.pending}',
                    'Pending sync',
                    Icons.cloud_upload_outlined,
                    state.pending > 0 ? sand : mint,
                    state.pending > 0 ? amber : forest,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: () => setState(() => page = 1),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            icon: const Icon(Icons.history),
            label: Text(
              state.local ? 'View reading history' : 'View today’s readings',
            ),
          ),
          if (!state.online && !state.local)
            const Notice(
              'You can keep working',
              'Readings save here and sync when you’re back online.',
              Icons.wifi_off,
              warning: true,
            ),
        ],
      ),
      footer: Primary(
        'Scan Meter',
        openCamera,
        icon: Icons.document_scanner_outlined,
      ),
    ),
  };

  Widget metric(
    String amount,
    String label,
    IconData icon,
    Color bg,
    Color fg,
  ) => Panel(
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 35,
          height: 35,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: fg, size: 19),
        ),
        const SizedBox(height: 8),
        title(amount, size: 29),
        const SizedBox(height: 4),
        copy(label),
      ],
    ),
  );
}

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key, required this.state, required this.nav});
  final AppState state;
  final Widget nav;
  @override
  Widget build(BuildContext context) {
    final reader = state.reader!;
    return FramePage(
      heading: 'Profile',
      canGoBack: false,
      bottomNav: nav,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CircleAvatar(
                  radius: 27,
                  backgroundColor: mint,
                  foregroundColor: forest,
                  child: Icon(Icons.person_outline, size: 29),
                ),
                const SizedBox(height: 12),
                title(reader.name, size: 27),
                const SizedBox(height: 5),
                copy(
                  reader.area.isEmpty
                      ? reader.employee
                      : '${reader.employee}  ·  ${reader.area}',
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (state.local)
            const Notice(
              'Local storage',
              'Photos and readings stay in SnapMeter on this phone.',
              Icons.phone_android,
            )
          else
            Notice(
              '${state.pending} pending sync',
              'Saved readings stay on this device when you log out.',
              Icons.cloud_upload_outlined,
              warning: state.pending > 0,
            ),
          if (state.demo) ...[
            const SizedBox(height: 12),
            Panel(
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Simulate offline'),
                subtitle: const Text(
                  'Demo only. Try saving and syncing a reading.',
                ),
                value: !state.online,
                onChanged: (v) => state.setDemoOnline(!v),
              ),
            ),
          ],
          if (kIsWeb && !state.demo) ...[
            const SizedBox(height: 10),
            copy('Use the Android app for live meter capture.'),
          ],
          const SizedBox(height: 16),
          eyebrow('SNAPMETER 1.2'),
        ],
      ),
      footer: state.local
          ? null
          : Secondary('Log out', () async {
              if (state.pending > 0 &&
                  !await confirm(
                    context,
                    'Log out with unsynced readings?',
                    '${state.pending} reading(s) have not synced. They will stay on this device.',
                    'Log out',
                  )) {
                return;
              }
              if (!context.mounted) return;
              try {
                await state.logout();
              } catch (_) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Could not log out. Try again.'),
                    ),
                  );
                }
              }
            }, icon: Icons.logout),
    );
  }
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key, required this.nav});
  final Widget nav;

  static const team = [
    ('Maaz Bin Asif', 'BCSF24M007'),
    ('Hafiz ABD', 'BCSF24M021'),
    ('Ahmed Raza', 'BCSF24M033'),
  ];

  @override
  Widget build(BuildContext context) => FramePage(
    heading: 'About',
    canGoBack: false,
    bottomNav: nav,
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        copy(
          'SnapMeter is our HCI course project. '
          'Meter readers in Pakistan take a photo of every meter and then type the reading in by hand, which is slow and easy to get wrong. '
          'With SnapMeter you take one photo and the app reads the units and the meter number for you. '
          'You check it, save it, and move on to the next house. '
          'It works offline too and syncs when you are back online.',
        ),
        const SizedBox(height: 24),
        eyebrow('MADE BY'),
        const SizedBox(height: 8),
        Panel(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              for (final (name, roll) in team)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(name),
                  trailing: Text(roll),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
