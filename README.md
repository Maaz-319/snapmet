# SnapMeter

SnapMeter is an Android-first Flutter app for field workers who read digital utility meters. It follows the [product requirements](docs/my/PRD.md), replacing React Native and Expo with Flutter.

## Install and use the Android app

Build the signed-for-testing APK with `flutter build apk --release`. Do **not**
set `SNAPMETER_DEMO` when building the real app. It runs on Android 10+.

1. Open SnapMeter and go through or skip the short introduction. No account is required.
2. Tap **Scan Meter** and grant camera access. Fit the display digits inside the box and tap the shutter.
3. Confirm the recognised reading. If the serial is not detected, enter the number printed on the meter.
4. Tap **Submit reading**. The photo and reading stay in local SQLite storage, and a previous reading for the same serial is recalled on your next visit.

Location is optional. Unreadable photos must be retaken rather than replaced with a guessed reading. Without a Supabase project configured at build time, there is no cloud upload or utility account lookup.

### Reading digital displays

Frame the large digits, not the serial label. The Android app uses a dedicated
seven-segment detector as well as ML Kit for ordinary text. Check any recovered
value against the photo before saving. If the screen is too small, glared, or
partially hidden, follow the specific retake hint. A displayed register code
(such as `1.8.0`) is not the energy reading.

## Run the interface demo

Install Flutter 3.50 (or newer), then run:

```sh
flutter pub get
flutter run -d chrome --dart-define=SNAPMETER_DEMO=true
```

Log in with **E1001 / snapmeter**, or tap **Try demo**. In **Scan Meter**, use the sample picker to try a clear display, glare, an unreadable display, or an unknown serial. To test the queue, turn on **Profile → Simulate offline**, save a reading, open **History**, and turn the simulation off. Demo data stays on the device and sync is simulated; sample scans never use the real camera or OCR.

## Set up Android and Supabase

1. Install the Android SDK (API 36), Flutter, and a compatible JDK. The app targets Android 10+.
2. Run [schema.sql](supabase/schema.sql) in a fresh Supabase project's SQL editor. It creates the reading tables, reader-only access policies, and private photo bucket.
3. In Supabase Authentication, create confirmed users `e1001@snapmeter.app`, `e1002@snapmeter.app`, and `e1003@snapmeter.app` with your own passwords. Run [seed.sql](supabase/seed.sql) to link those accounts to fictional reader profiles and add example meters. Add or replace meter serials to match the displays you have permission to photograph.
4. Connect a physical Android device, then run:

```sh
flutter run -d <android-device-id> \
  --dart-define=SUPABASE_URL=https://YOUR-PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR-PUBLIC-KEY
```

Use the public anonymous/publishable key only. Never bundle a service-role key. On Android, leaving the project configuration unset enables real on-device capture and storage. Sample mode is available on the web or when explicitly requested with `SNAPMETER_DEMO=true`.

## How it works

- **Capture:** Live rear camera, framing guide, torch, one-shot GPS, and on-device Google ML Kit text recognition. No gallery import.
- **Review:** The OCR result is scored. Low-confidence photos can only be retaken. Medium confidence asks the reader to compare the number with the photo. Number edits, manual serial matches, duplicates, unusually high/low readings and missing GPS are flagged as applicable.
- **Save:** A JPEG with the capture time, coordinates, reader ID, and serial burned into it is saved with the record before a network request. Android uses SQLite; the browser demo uses browser storage.
- **Sync:** Retries are idempotent by reading ID. Sync runs while the app is open, including on reconnect and after a save. A failed attempt never deletes the saved reading. Submitted records are read-only in the app.
- **Scope:** The confidence rules are a heuristic, not proof against adversarial tampering. Tune with permitted photos from actual digital meters. The demo's duplicate check uses the calendar month and records saved on this device.

See the [HCI walkthrough](docs/HCI-walkthrough.md) for evaluator tasks and physical-device checks.

```sh
flutter analyze
flutter test
```
