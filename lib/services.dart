import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
// Keep compatibility with Flutter SDKs that bundle Material.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'domain.dart';

const projectUrl = String.fromEnvironment('SUPABASE_URL');
const projectKey = String.fromEnvironment('SUPABASE_ANON_KEY');

class LocalStore {
  LocalStore(this.prefs);
  final SharedPreferencesAsync prefs;
  Database? _db;
  Future<void> _writes = Future<void>.value();

  Future<void> open() async {
    if (kIsWeb) return;
    _db = await openDatabase(
      '${await getDatabasesPath()}/snapmeter.db',
      version: 1,
      onCreate: (db, _) => db.execute('''
        CREATE TABLE queue (
          id TEXT PRIMARY KEY, owner TEXT NOT NULL, body TEXT NOT NULL,
          photo BLOB NOT NULL
        )
      '''),
    );
  }

  Future<List<Reading>> list(String owner) async {
    final db = _db;
    if (db != null) {
      final rows = await db.query(
        'queue',
        where: 'owner = ?',
        whereArgs: [owner],
      );
      return rows
          .map(
            (r) => _decode(
              jsonDecode(r['body'] as String),
              r['photo'] as Uint8List,
            ),
          )
          .toList();
    }
    final values = await prefs.getStringList('queue_$owner') ?? [];
    return values.map((v) {
      final j = jsonDecode(v) as Map<String, dynamic>;
      return _decode(j, base64Decode(j['photo']));
    }).toList();
  }

  Future<void> save(Reading reading) {
    final write = _writes.then((_) => _save(reading));
    _writes = write.catchError((Object _) {});
    return write;
  }

  Future<void> _save(Reading reading) async {
    final body = {
      ...reading.toRemote(),
      'meter': reading.meter?.toJson(),
      'state': reading.state.name,
      'attempts': reading.attempts,
      'sample': reading.capture.sampleLabel,
    };
    final db = _db;
    if (db != null) {
      await db.insert('queue', {
        'id': reading.id,
        'owner': reading.readerId,
        'body': jsonEncode(body),
        'photo': reading.photo,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      return;
    }
    final key = 'queue_${reading.readerId}';
    final entries = await prefs.getStringList(key) ?? [];
    body['photo'] = base64Encode(reading.photo);
    await prefs.setStringList(key, [
      ...entries.where((v) => jsonDecode(v)['id'] != reading.id),
      jsonEncode(body),
    ]);
  }

  Reading _decode(Map<String, dynamic> j, Uint8List photo) {
    final meter = j['meter'] == null ? null : Meter.fromJson(j['meter']);
    return Reading(
      id: j['id'],
      readerId: j['reader_id'],
      serial: j['serial_final'],
      capture: Capture(
        Uint8List(0),
        DateTime.parse(j['captured_at']),
        Extraction(
          j['ocr_value'],
          j['serial_extracted'],
          null,
          j['confidence_score'],
        ),
        lat: j['latitude'],
        lng: j['longitude'],
        accuracy: j['gps_accuracy_m'],
        sampleLabel: j['sample'],
      ),
      finalValue: j['final_value'],
      photo: photo,
      meter: meter,
      flags: List<String>.from(j['flags']),
      state: SyncState.values.byName(j['state']),
      attempts: j['attempts'],
    );
  }
}

class AppState extends ChangeNotifier {
  AppState({required this.demo, required this.client});
  final bool demo;
  final SupabaseClient? client;
  bool get local => !demo && client == null;
  final prefs = SharedPreferencesAsync();
  late final store = LocalStore(prefs);
  final _network = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _networkSub;
  Timer? _retry;
  bool ready = false, onboarded = false, online = true, syncing = false;
  bool torch = false;
  String? bootError;
  Reader? reader;
  List<Meter> meters = [];
  List<Reading> readings = [];
  final _uuid = const Uuid();

  List<Reading> get today {
    final now = DateTime.now();
    return readings
        .where((item) => DateUtils.isSameDay(item.capture.at.toLocal(), now))
        .toList()
      ..sort((a, b) => b.capture.at.compareTo(a.capture.at));
  }

  List<Reading> get history => local
      ? (readings.toList()
          ..sort((a, b) => b.capture.at.compareTo(a.capture.at)))
      : today;

  int get pending => readings
      .where((r) => r.state == SyncState.pending || r.state == SyncState.failed)
      .length;

  Future<void> init() async {
    try {
      await store.open();
      onboarded = await prefs.getBool('onboarded') ?? false;
      if (local) {
        await _activate(
          const Reader(
            'offline-device',
            'LOCAL',
            'Local reader',
            'Live camera · No account needed',
          ),
        );
        return;
      }
      if (demo) {
        online = await prefs.getBool('demo_online') ?? true;
      } else {
        online = !(await _network.checkConnectivity()).contains(
          ConnectivityResult.none,
        );
        _networkSub = _network.onConnectivityChanged.listen((results) {
          online = !results.contains(ConnectivityResult.none);
          notifyListeners();
          if (online) {
            unawaited(sync());
            unawaited(refreshMeters());
          }
        });
      }
      _retry = Timer.periodic(
        const Duration(seconds: 25),
        (_) => unawaited(sync()),
      );
      final id = demo
          ? await prefs.getString('demo_session')
          : client?.auth.currentUser?.id;
      if (id != null) {
        final cached = await prefs.getString('reader_$id');
        if (cached != null) {
          await _activate(Reader.fromJson(jsonDecode(cached)));
        } else if (!demo && online) {
          try {
            await _activate(await _loadReader(id));
          } catch (_) {
            // Leave the reader signed out so login can be retried.
          }
        }
      }
    } catch (_) {
      bootError =
          'Could not open your saved readings. Close the app and try again.';
    } finally {
      ready = true;
      notifyListeners();
    }
  }

  Future<void> finishOnboarding() async {
    await prefs.setBool('onboarded', true);
    onboarded = true;
    notifyListeners();
  }

  Future<Reader> _loadReader(String id) async {
    final row = await client!
        .from('readers')
        .select()
        .eq('id', id)
        .single()
        .timeout(const Duration(seconds: 8));
    return Reader.fromJson(row);
  }

  Future<void> _activate(Reader value) async {
    final loadedReadings = await store.list(value.id);
    final cached = await prefs.getString('meters_${value.id}');
    final loadedMeters = demo
        ? demoMeters
        : local
        ? Reading.localDirectory(loadedReadings)
        : cached == null
        ? <Meter>[]
        : (jsonDecode(cached) as List)
              .map((row) => Meter.fromJson(row))
              .toList();
    await prefs.setString('reader_${value.id}', jsonEncode(value.toJson()));
    readings = loadedReadings;
    meters = loadedMeters;
    reader = value;
    notifyListeners();
    if (client != null && online) unawaited(refreshMeters());
    unawaited(sync());
  }

  Future<void> refreshMeters() async {
    final id = reader?.id;
    if (client == null || id == null || !online) return;
    try {
      final results = await client!
          .from('meter_directory')
          .select()
          .timeout(const Duration(seconds: 7));
      final loaded = results.map(Meter.fromJson).toList();
      await prefs.setString(
        'meters_$id',
        jsonEncode(loaded.map((m) => m.toJson()).toList()),
      );
      if (reader?.id == id) {
        meters = loaded;
        notifyListeners();
      }
    } catch (_) {
      // Keep the last verified cache when the directory is unavailable.
    }
  }

  Future<String?> login(String employee, String password) async {
    final e = employee.trim().toUpperCase();
    if (!RegExp(r'^[A-Z0-9]{3,20}$').hasMatch(e) || password.isEmpty) {
      return 'Enter your employee ID and password.';
    }
    if (demo) {
      if (e != 'E1001' || password != 'snapmeter') {
        return 'Use E1001 and snapmeter for the demo.';
      }
      const value = Reader('demo-e1001', 'E1001', 'Ali Raza', 'Gulberg North');
      await _activate(value);
      await prefs.setString('demo_session', value.id);
      return null;
    }
    if (!online) return 'Connect to the internet to log in.';
    try {
      final result = await client!.auth
          .signInWithPassword(
            email: '${e.toLowerCase()}@snapmeter.app',
            password: password,
          )
          .timeout(const Duration(seconds: 12));
      final u = result.user;
      if (u == null) return 'Could not log in. Try again.';
      await _activate(await _loadReader(u.id));
      return null;
    } on AuthException catch (e) {
      return e.statusCode == '400' || e.statusCode == '401'
          ? 'Employee ID or password is incorrect. Check both and try again.'
          : 'Could not log in. Check your connection and try again.';
    } catch (_) {
      return 'Could not open your reader profile. Try again.';
    }
  }

  Future<void> logout() async {
    await prefs.remove('demo_session');
    if (client != null) await client!.auth.signOut(scope: SignOutScope.local);
    reader = null;
    readings = [];
    meters = [];
    notifyListeners();
  }

  Future<void> setDemoOnline(bool value) async {
    if (!demo) return;
    await prefs.setBool('demo_online', value);
    online = value;
    notifyListeners();
    if (online) unawaited(sync());
  }

  bool duplicate(String serial, DateTime at) => readings.any((r) {
    final a = at.toLocal(), b = r.capture.at.toLocal();
    return a.year == b.year &&
        a.month == b.month &&
        normalizeSerial(r.serial) == normalizeSerial(serial);
  });

  Future<Reading> submit(
    Capture c,
    String finalValue,
    String serial,
    Meter? meter, {
    required bool reviewedWarnings,
  }) async {
    final owner = reader;
    final extracted = c.extraction;
    if (owner == null ||
        extracted.tier == Tier.low ||
        extracted.value == null ||
        !validEdit(finalValue, extracted.value!) ||
        !validSerial(serial) ||
        c.bytes.isEmpty ||
        (meter != null &&
            normalizeSerial(serial) != normalizeSerial(meter.serial))) {
      throw StateError('Reading is not eligible to save');
    }
    final previous = meter?.previous;
    final current = double.parse(finalValue);
    final abnormal =
        previous != null &&
        (current < previous ||
            (meter!.average > 0 && current - previous > 3 * meter.average));
    final repeated = duplicate(serial, c.at);
    if ((repeated || abnormal) && !reviewedWarnings) {
      throw StateError('Review warnings first');
    }
    final flags = [
      if (finalValue != extracted.value) 'manually_edited',
      if (extracted.meter?.serial != meter?.serial || extracted.meter == null)
        'serial_unmatched',
      if (meter == null) 'unregistered',
      if (abnormal) 'abnormal',
      if (repeated) 'duplicate',
      if (c.lat == null || c.lng == null) 'no_gps',
    ];
    final photo = await compute(stampPhoto, (
      bytes: c.bytes,
      when: c.at
          .toLocal()
          .toIso8601String()
          .substring(0, 19)
          .replaceFirst('T', ' '),
      location: c.lat == null || c.lng == null
          ? 'Location unavailable'
          : '${c.lat!.toStringAsFixed(5)}, ${c.lng!.toStringAsFixed(5)}  (+/- ${c.accuracy?.round() ?? 0} m)',
      employee: owner.employee,
      serial: serial,
    ));
    final item = Reading(
      id: _uuid.v4(),
      readerId: owner.id,
      serial: serial,
      capture: c,
      finalValue: finalValue,
      photo: photo,
      flags: flags,
      meter: meter,
      state: local ? SyncState.local : SyncState.pending,
    );
    await store.save(item);
    if (reader?.id == owner.id) {
      readings.add(item);
      if (local) meters = Reading.localDirectory(readings);
      notifyListeners();
      unawaited(sync());
    }
    return item;
  }

  Future<void> sync() async {
    final id = reader?.id;
    if (local || syncing || !online || id == null) return;
    if (pending == 0) return;
    syncing = true;
    notifyListeners();
    try {
      for (final item
          in readings
              .where(
                (r) =>
                    r.state == SyncState.pending || r.state == SyncState.failed,
              )
              .toList()) {
        if (!online || reader?.id != id) break;
        final priorState = item.state, priorAttempts = item.attempts;
        try {
          if (demo) {
            await Future<void>.delayed(const Duration(milliseconds: 650));
            if (!online || reader?.id != id) break;
          } else {
            final path = '$id/${item.id}.jpg';
            try {
              await client!.storage
                  .from('meter-photos')
                  .uploadBinary(
                    path,
                    item.photo,
                    fileOptions: const FileOptions(contentType: 'image/jpeg'),
                  )
                  .timeout(const Duration(seconds: 12));
            } on StorageException catch (e) {
              if (e.statusCode != '409' && e.error != 'Duplicate') rethrow;
            }
            if (reader?.id != id) break;
            try {
              await client!
                  .from('readings')
                  .insert(item.toRemote())
                  .timeout(const Duration(seconds: 12));
            } on PostgrestException catch (e) {
              if (e.code != '23505') rethrow;
              final existing = await client!
                  .from('readings')
                  .select('id')
                  .eq('id', item.id)
                  .maybeSingle()
                  .timeout(const Duration(seconds: 8));
              if (existing == null) rethrow;
            }
          }
          item.state = SyncState.synced;
        } catch (_) {
          item.attempts++;
          item.state = item.attempts >= 3
              ? SyncState.failed
              : SyncState.pending;
        }
        try {
          await store.save(item);
        } catch (_) {
          item.state = priorState;
          item.attempts = priorAttempts;
        }
        notifyListeners();
      }
      if (!demo) unawaited(refreshMeters());
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _retry?.cancel();
    _networkSub?.cancel();
    super.dispose();
  }
}

typedef StampArgs = ({
  Uint8List bytes,
  String when,
  String location,
  String employee,
  String serial,
});

Uint8List stampPhoto(StampArgs a) {
  final source = img.decodeImage(a.bytes);
  if (source == null) throw const FormatException('Invalid photo');
  final oriented = img.bakeOrientation(source);
  final width = max(
    460,
    (oriented.width * 1170 / max(oriented.width, oriented.height)).round(),
  );
  final photo = img.copyResize(
    oriented,
    width: width,
    interpolation: img.Interpolation.average,
  );
  // Preserve the photo aspect ratio for unusually narrow images, too.
  final resized = photo.height > 1170
      ? img.copyResize(oriented, height: 1170)
      : photo;
  final w = max(420, resized.width);
  final stampFont = w >= 610 ? img.arial24 : img.arial14;
  final strip = w >= 610 ? 108 : 80;
  final step = w >= 610 ? 29 : 20;
  final output = img.Image(width: w, height: resized.height + strip);
  img.fill(output, color: img.ColorRgb8(12, 30, 26));
  img.compositeImage(output, resized, dstX: (w - resized.width) ~/ 2);
  final white = img.ColorRgb8(255, 255, 255);
  img.drawString(
    output,
    'SNAPMETER  |  ${a.when}',
    font: stampFont,
    x: 12,
    y: resized.height + 10,
    color: white,
  );
  img.drawString(
    output,
    'GPS  ${a.location}',
    font: stampFont,
    x: 12,
    y: resized.height + 10 + step,
    color: white,
  );
  img.drawString(
    output,
    '${a.employee}  |  ${a.serial}',
    font: stampFont,
    x: 12,
    y: resized.height + 10 + 2 * step,
    color: white,
  );
  Uint8List result = img.encodeJpg(output, quality: 72);
  for (final quality in [64, 55, 45, 35]) {
    if (result.length <= 300000) break;
    result = img.encodeJpg(output, quality: quality);
  }
  if (result.length > 300000) {
    final smaller = img.copyResize(output, width: (w * .8).round());
    result = img.encodeJpg(smaller, quality: 40);
  }
  return result;
}

Future<Position?> capturePosition() async {
  try {
    return await (() async {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }
      return Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
    })().timeout(const Duration(seconds: 5));
  } catch (_) {
    return null;
  }
}

Future<Uint8List> samplePhoto(
  String value,
  String serial, {
  bool blurred = false,
}) async {
  final recorder = ui.PictureRecorder();
  final c = Canvas(recorder);
  const bounds = Rect.fromLTWH(0, 0, 800, 900);
  c.drawRect(
    bounds,
    Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xff42564e), Color(0xff172e29)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(bounds),
  );
  c.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(105, 110, 590, 650),
      const Radius.circular(48),
    ),
    Paint()..color = const Color(0xffb8c4b5),
  );
  c.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(149, 234, 502, 279),
      const Radius.circular(25),
    ),
    Paint()..color = const Color(0xff203930),
  );
  c.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(184, 267, 432, 213),
      const Radius.circular(17),
    ),
    Paint()..color = const Color(0xffbdca9c),
  );
  void label(
    String text,
    double top,
    double size,
    Color color, {
    bool mono = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: size,
          fontWeight: FontWeight.w800,
          letterSpacing: mono ? 7 : 2,
          fontFamily: mono ? 'monospace' : null,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, Offset((800 - tp.width) / 2, top));
  }

  label('DIGITAL ENERGY METER', 153, 23, const Color(0xff1d332b));
  label(
    blurred ? '— — —' : value,
    314,
    74,
    const Color(0xff102b21),
    mono: true,
  );
  label('kWh', 428, 23, const Color(0xff304636));
  label(serial, 573, 30, const Color(0xff22362f), mono: true);
  for (var x = 233; x < 570; x += 9) {
    c.drawRect(
      Rect.fromLTWH(x.toDouble(), 631, x % 3 == 0 ? 5 : 2, 37),
      Paint()..color = const Color(0xff42554e),
    );
  }
  final picture = recorder.endRecording();
  final frame = await picture.toImage(800, 900);
  final data = await frame.toByteData(format: ui.ImageByteFormat.png);
  frame.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}
