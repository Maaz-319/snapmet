# SnapMeter: Product Requirements Document (PRD)

| | |
|---|---|
| **Product** | SnapMeter: photo-based meter reading app for field meter readers |
| **Course** | Human-Computer Interaction: semester project |
| **Version** | 1.0 (draft for team review) |
| **Date** | 2026-12-11 |
| **Team** | 3 developers |
| **Timebox** | 2–3 days of development |
| **Primary focus** | Usability and interface quality (HCI), with fully working core features |

---

## 1. Overview and problem statement

### 1.1 Current process (Pakistan)
Electricity and gas utilities (e.g. WAPDA DISCOs, K-Electric, SNGPL/SSGC) send meter readers house to house every billing cycle. For each meter, the reader:

1. Takes a photo of the meter (this photo is later printed on the consumer's bill).
2. **Types in by hand** the current reading (units), the meter ID/serial number and the consumer reference.
3. Attaches the photo to the record and submits it.

### 1.2 Problems
| # | Problem | Impact |
|---|---|---|
| P1 | Each reader covers hundreds to thousands of meters a day, and each one needs repeated manual typing | Slow, tiring and repetitive |
| P2 | Typing errors (wrong digit, wrong meter ID) | Wrong bills, consumer complaints, correction costs |
| P3 | Readings can be typed without being on site ("desk readings") | Inflated or estimated bills; well-known forgery problem |
| P4 | Photo and typed value are not checked against each other | The photo on the bill can contradict the billed units |
| P5 | Weak mobile signal in many areas | Lost or delayed submissions |

### 1.3 Proposed solution
**SnapMeter** is a mobile app where the reader **takes one photo**, and the app:

- Uses **on-device OCR** to extract the **current reading (units)** and the **meter serial number**.
- **Looks up the meter serial** in the database and shows the linked **consumer details** for the reader to verify.
- **Stamps the photo** with date/time, GPS location, reader ID and meter serial (proof of presence).
- **Blocks submission** when the units cannot be reliably extracted from the photo (anti-forgery).
- Saves the reading **offline first** and **syncs automatically** to the server when online.

The reader's job goes from "type 3–4 fields per house" to "point, shoot, confirm".

---

## 2. Objectives and success metrics

| ID | Objective | Metric | Target |
|---|---|---|---|
| O1 | Faster readings | Median time from "Scan meter" tap to submit (happy path) | **≤ 20 s** (manual baseline estimated at 60–90 s; measure it, see §11.3) |
| O2 | Less manual input | % of readings submitted with **no manual edits** on clear digital meters | **≥ 80%** |
| O3 | Prevent forged readings | Readings submitted without OCR-extracted units | **0** |
| O4 | Reliable data | Readings lost when offline or when the app is killed | **0** |
| O5 | Learnable interface | A first-time user completes a reading without help | **Yes** for all evaluators/testers |
| O6 | Usability quality | Heuristic evaluation: no unresolved severity-3/4 problems at demo time | **0 open sev 3–4** |

---

## 3. Users and personas

### 3.1 Primary user: field meter reader
- **Context:** outdoors, often in **bright sunlight** or **dim corridors and basements**; walking all day; often holding the phone **in one hand**; meters mounted high, behind dusty glass, or in tight spaces.
- **Tech literacy:** low to medium; comfortable with WhatsApp and the camera, less so with forms. English reading ability may be limited (Urdu is a future item, see §12).
- **Device:** a low- to mid-range Android phone with limited mobile data and patchy signal.
- **Goals:** finish the assigned area quickly, avoid rework and complaints, and avoid being blamed for wrong readings.
- **Frustrations:** repetitive typing, apps that freeze or lose data, small buttons, unclear errors.

### 3.2 Secondary user: supervisor
- Reviews **flagged** readings (manually edited, serial not matched).
- **There is no dashboard in this version**; the supervisor uses the **Supabase table editor** to filter flagged records and view photos.

---

## 4. Scope

### 4.1 In scope (v1)
- Android app built with React Native + Expo (TypeScript), running as an Expo **development build**.
- Reader login (employee ID + password).
- In-app live camera capture with a framing guide and torch.
- On-device OCR (Google ML Kit text recognition) for **digital LCD/LED meters**.
- Extraction of **reading (units)** and **meter serial number**.
- A 3-tier confidence model; **submit is blocked** at low confidence.
- Meter serial → consumer lookup and verification.
- Manual serial entry/search when the serial isn't found (flagged).
- Photo stamping (time, GPS, reader ID, serial).
- An offline queue with auto-sync and visible sync status.
- Post-submit summary with a one-tap "Next meter".
- A "Today" history list.
- Supabase backend (Auth, Postgres, Storage) with seed data.
- A heuristic evaluation (Nielsen's 10 heuristics).

### 4.2 Out of scope (v1)
- Analog dial meters and mechanical drum/rolling counters.
- Admin or supervisor web dashboard.
- Urdu language / RTL layout.
- Bill generation, tariffs and payment.
- "Meter inaccessible" reporting (house locked, meter damaged, etc.); see the flags in §12.
- iOS-specific testing (Expo may work on iOS, but only Android is a target).
- Route planning, maps and assignment management.
- Cloud or LLM-based image recognition.

---

## 5. Functional requirements

Priority uses **MoSCoW**: **M** = Must, **S** = Should, **C** = Could.

### 5.1 Authentication
| ID | Requirement | Priority | Acceptance criteria |
|---|---|---|---|
| FR-1.1 | The reader logs in with **employee ID + password** | M | Valid credentials → Home. Invalid → inline error under the field; the password field is kept and not cleared. |
| FR-1.2 | The session persists across app restarts | M | Killing and reopening the app goes straight to Home while the token is valid. |
| FR-1.3 | Logout from the Profile screen | M | Asks for confirmation if unsynced readings exist ("3 readings not yet synced. Log out anyway?"). Unsynced data is **not** deleted. |
| FR-1.4 | Login works only online for the first time; later the cached session allows offline use | S | With airplane mode on after a previous login, the app opens to Home. |

> Implementation note: Supabase Auth uses email, so the employee ID can map to a synthetic email (e.g. `E1234@snapmeter.local`). The reader only ever sees "Employee ID".

### 5.2 Home
| ID | Requirement | Priority | Acceptance criteria |
|---|---|---|---|
| FR-2.1 | Home shows the reader's name, **today's submitted count** and the **pending sync count** | M | Counts update immediately after each submit and sync. |
| FR-2.2 | One dominant **"Scan Meter"** button in the lower half (thumb zone) | M | The button is ≥ 64 dp tall and full width, and is the main call to action. |
| FR-2.3 | Connectivity indicator (Online / Offline) | M | Changes within 2 s of a network change. |
| FR-2.4 | Shortcut to "Today's readings" history | M | One tap opens History. |

### 5.3 Capture (camera)
| ID | Requirement | Priority | Acceptance criteria |
|---|---|---|---|
| FR-3.1 | **Live camera only**; there is no option to import from the gallery | M | No gallery or file picker exists anywhere in the app. |
| FR-3.2 | A framing guide overlay (rectangle) with the hint "Fit the meter display inside the box" | M | The overlay is visible at all times on the camera screen. |
| FR-3.3 | Torch (flash) toggle | M | Toggling turns the flashlight on/off immediately; the state is shown by the icon. |
| FR-3.4 | Large shutter button at the bottom centre | M | ≥ 72 dp; haptic feedback on press. |
| FR-3.5 | GPS location captured at shutter time | M | Lat/long + accuracy are saved. If GPS isn't available within 5 s, save "location unavailable" + a flag (`no_gps`) rather than blocking. |
| FR-3.6 | Device timestamp captured at shutter time | M | Saved in ISO 8601 format; the server also records its own `received_at` time. |
| FR-3.7 | Processing indicator during OCR | M | A spinner with the text "Reading meter…" appears within 100 ms of capture. |
| FR-3.8 | Retake tips shown after a failed extraction | S | Tips include "Move closer", "Avoid glare: tilt the phone slightly", "Turn on torch", "Wipe the meter glass". |

### 5.4 Extraction and confidence
| ID | Requirement | Priority | Acceptance criteria |
|---|---|---|---|
| FR-4.1 | Run ML Kit text recognition **on the device** on the captured image | M | Works in airplane mode. |
| FR-4.2 | Parse the **reading**: the main numeric group in the display (digits, optional decimal), length 4–8 | M | Returns the candidate number + bounding box. |
| FR-4.3 | Parse the **meter serial**: an alphanumeric token matching the configured serial pattern(s) | M | Returns the candidate serial, or "not found". |
| FR-4.4 | Compute a **confidence tier** for the reading (see §5.4.1) | M | Every extraction returns HIGH, MEDIUM or LOW. |
| FR-4.5 | **LOW or no reading → submit is disabled**; only "Retake" is offered | M | No UI path leads from a LOW result to a submit. |
| FR-4.6 | MEDIUM → the reading field is highlighted (amber) with "Please check this number"; the reader may edit | M | Any change sets the `manually_edited` flag; both `ocr_value` and `final_value` are saved. |
| FR-4.7 | HIGH → the reading is pre-filled; the reader just confirms | M | Edits are still possible but set `manually_edited`. |
| FR-4.8 | The reader can tap the photo thumbnail to zoom in and compare it with the extracted value | S | Pinch-zoom on the full image. |
| FR-4.9 | A manually edited value must keep the **same number of digits** as the OCR value (±1) | S | Prevents typing a completely different number. |

#### 5.4.1 Confidence model (heuristic)
ML Kit wrappers for React Native don't reliably expose a per-character confidence, so confidence is **computed from signals**:

| Signal | Points |
|---|---|
| Exactly one strong numeric candidate inside the framing box | +2 |
| Digit count matches the meter's expected length (from the DB once the serial matches, otherwise 4–8) | +1 |
| No ambiguous characters were coerced (e.g. `O→0`, `I/l→1`, `S→5`, `B→8`) | +1 |
| Value ≥ the previous reading for this meter (after serial lookup) | +1 |
| Serial found and matched in the DB | +1 |

- **HIGH:** ≥ 5 points
- **MEDIUM:** 3–4 points
- **LOW:** ≤ 2 points, **or** no numeric candidate at all

Thresholds live in a single config file and are tuned on day 2 using the test photo set (§12, flag F3).

### 5.5 Meter → consumer match
| ID | Requirement | Priority | Acceptance criteria |
|---|---|---|---|
| FR-5.1 | The extracted serial is looked up in the `meters` table (cached locally for offline use) | M | A match returns the consumer name, address, consumer/reference no., meter type and previous reading. |
| FR-5.2 | The Review screen shows the **consumer card** for visual verification ("Is this the right house?") | M | Name, address, consumer no. and meter serial are visible without scrolling. |
| FR-5.3 | **Units consumed = current − previous** is shown | M | Displayed as "Consumed this cycle: 245 units". |
| FR-5.4 | **Serial not found / not extracted** → the reader can type or search the serial (search-as-you-type over the cached meter list) | M | Selecting a meter fills the consumer card; the record is flagged `serial_unmatched`. |
| FR-5.5 | If the reader picks an unregistered serial, they can submit it as "Unregistered meter" | S | Saved with a null consumer + flag `unregistered`. |
| FR-5.6 | **Abnormal reading warning**: current < previous, or consumption > 3× the meter's average | S | An amber warning plus a required confirmation tap; flag `abnormal`. |
| FR-5.7 | Duplicate warning: a reading already exists for this meter in the current cycle | S | "This meter was already read today at 10:42. Submit again?" |

### 5.6 Photo stamping
| ID | Requirement | Priority | Acceptance criteria |
|---|---|---|---|
| FR-6.1 | A text strip is burned onto the bottom of the saved image: **date/time, GPS lat/long, reader ID, meter serial** | M | The stamp is part of the image pixels (not metadata only) and readable when printed small. |
| FR-6.2 | The original (unstamped) image is **not** kept after stamping | S | Only the stamped image is uploaded. |
| FR-6.3 | The image is compressed before upload (≈ 1280 px long edge, JPEG ~70%) | M | Typical size ≤ 300 KB. |

### 5.7 Submit and sync
| ID | Requirement | Priority | Acceptance criteria |
|---|---|---|---|
| FR-7.1 | Submit saves the reading **locally first** (status `pending`), then tries to upload | M | Submit feels instant (< 300 ms to the Summary screen) regardless of network. |
| FR-7.2 | Background sync uploads the photo to Supabase Storage, then inserts the reading row | M | On success the status becomes `synced`; on failure it stays `pending` with a retry count. |
| FR-7.3 | Auto-sync triggers: app start, connectivity regained, after each submit, and a manual "Sync now" | M | Pending items sync within 10 s of connectivity returning (while the app is open). |
| FR-7.4 | Sync is idempotent: a client-generated UUID per reading prevents duplicates on retry | M | Retrying the same item never creates two rows. |
| FR-7.5 | Local data survives the app being killed or the phone restarting | M | Persisted storage (SQLite or AsyncStorage), not memory. |
| FR-7.6 | Per-item sync badge (✓ Synced / ⟳ Pending / ⚠ Failed) and a global pending counter | M | Visible on Home and History. |

### 5.8 Post-submit and history
| ID | Requirement | Priority | Acceptance criteria |
|---|---|---|---|
| FR-8.1 | The Summary screen shows: ✓ "Reading saved", consumer name, reading, units consumed, sync state | M | Shown right after submit. |
| FR-8.2 | A primary **"Next Meter"** button opens the camera directly | M | One tap from Summary to a live camera. |
| FR-8.3 | Secondary "Home" button | M | |
| FR-8.4 | The History screen lists today's readings (newest first): thumbnail, consumer, reading, time, flags, sync badge | M | Tapping an item shows its details + the full photo (read-only). |
| FR-8.5 | Readings can't be edited or deleted after submit | M | Prevents after-the-fact tampering; corrections are made by the supervisor in the backend. |

---

## 6. Non-functional requirements

| ID | Category | Requirement |
|---|---|---|
| NFR-1 | Performance | OCR + parsing ≤ 2 s on a mid-range Android (e.g. 4 GB RAM, 2021+). Camera opens ≤ 1 s from tapping "Scan Meter". |
| NFR-2 | Offline | Capture, OCR, review, submit and history all work with no network. Only first login and sync need the internet. |
| NFR-3 | Reliability | Zero data loss on app kill, low battery shutdown or network drop (local persistence before any network call). |
| NFR-4 | Security | Supabase Row Level Security: a reader can insert their own readings and read only their own readings; the meters/consumers tables are read-only to readers. The photo bucket is **private** (signed URLs). No secrets in the app beyond the public anon key. |
| NFR-5 | Integrity | Readings are append-only for readers (no update/delete policy). Server-side `received_at` timestamp. |
| NFR-6 | Platform | Android 10+ is the primary target. Expo development build (not Expo Go). |
| NFR-7 | Data usage | ≤ 300 KB per reading upload. |
| NFR-8 | Battery | No continuous GPS; location is fetched only at capture time. |
| NFR-9 | Privacy | Consumer personal data (name, address) and GPS photos are stored only in the project's Supabase instance; test data uses team members' own meters/consent or fictional consumers. |

---

## 7. UX and HCI requirements

### 7.1 Design principles
1. **One primary action per screen**: big, bottom-placed, obvious.
2. **Prevent errors rather than report them**: e.g. disable submit at LOW confidence instead of rejecting it after the fact.
3. **Recognition over recall**: show the consumer card and the photo next to the extracted values; no codes to remember.
4. **Minimal typing**: typing happens only in the exception paths (edit, serial search).
5. **Always show system status**: OCR progress, online/offline state, sync state per item.
6. **Designed for the field**: sunlight-readable, one-handed, gloved or sweaty fingers.

### 7.2 Concrete UI rules
| ID | Rule |
|---|---|
| UX-1 | Touch targets ≥ 48 × 48 dp; the primary buttons ≥ 64 dp tall. |
| UX-2 | **High-contrast** theme: dark text on a white/light background, WCAG AA contrast (≥ 4.5:1) at minimum, AAA (7:1) for the reading digits. |
| UX-3 | Reading digits displayed large (≥ 40 sp), in a monospaced font. |
| UX-4 | Primary actions in the bottom third of the screen (thumb reach). |
| UX-5 | Colour is never the only signal: status uses colour **+ icon + text** (e.g. amber + ⚠ + "Please check"). |
| UX-6 | Consistent colour semantics: green = OK/synced, amber = check/pending, red = blocked/failed. |
| UX-7 | Haptic feedback on shutter and on successful submit. |
| UX-8 | Plain-language messages with **no technical jargon** ("Couldn't read the numbers clearly", not "OCR failed: null"). Every error says **what to do next**. |
| UX-9 | Back navigation never loses a captured photo without confirmation. |
| UX-10 | Numeric keypad for reading edits; the serial search uses an uppercase alphanumeric keyboard. |
| UX-11 | Loading states use a skeleton or spinner with text; no blank screens. |

### 7.3 Nielsen heuristics → design mapping
| # | Heuristic | How SnapMeter applies it |
|---|---|---|
| H1 | Visibility of system status | "Reading meter…" indicator; online/offline pill; pending sync counter; per-item sync badges; today's count on Home. |
| H2 | Match between system and real world | Uses the readers' own terms ("units", "meter number", "consumer no."); the consumer card looks like the bill header; photo stamp like the bill photo. |
| H3 | User control and freedom | Retake at any point before submit; cancel from the camera; confirmation before discarding a captured photo; "Sync now" button. |
| H4 | Consistency and standards | Same bottom-button layout on all screens; consistent green/amber/red semantics; standard Android back behaviour. |
| H5 | Error prevention | Submit blocked at LOW confidence; no gallery import; edit limited to the same digit length; abnormal-reading and duplicate warnings; logout warns about unsynced data. |
| H6 | Recognition rather than recall | Consumer details are shown, not typed; photo thumbnail next to the extracted value; serial search-as-you-type over a list. |
| H7 | Flexibility and efficiency of use | "Next Meter" goes straight to the camera (continuous loop); HIGH-confidence results need only one confirm tap; torch remembered between captures. |
| H8 | Aesthetic and minimalist design | Each screen shows only what that step needs; the reading digits are the visual focus of Review. |
| H9 | Help users recognize, diagnose and recover from errors | Failed extraction shows specific retake tips; failed sync shows the reason + auto-retry; the serial-not-found path offers search. |
| H10 | Help and documentation | First-launch 3-card onboarding ("Frame the display → Check → Submit"); a "Tips for a good photo" link on the camera screen. |

---

## 8. User flows

### 8.1 Overall navigation
```mermaid
flowchart LR
    A[Splash] --> B{Session valid?}
    B -- No --> C[Login]
    C --> D[Home]
    B -- Yes --> D
    D -- Scan Meter --> E[Camera]
    E --> F[Processing]
    F --> G[Review & Confirm]
    G -- Submit --> H[Summary]
    H -- Next Meter --> E
    H -- Home --> D
    D --> I[History]
    I --> J[Reading Detail]
    D --> K[Profile / Logout]
```

### 8.2 Main capture loop (happy path, HIGH confidence)
1. The reader taps **Scan Meter** on Home.
2. The camera opens with a framing box; the reader aims at the meter display and taps the shutter.
3. The app captures the photo, GPS and timestamp → shows "Reading meter…".
4. OCR extracts reading `12,345` and serial `LT-0098812` → serial matched in the DB → confidence **HIGH**.
5. The Review screen shows: the photo thumbnail, the **reading (large)**, the consumer card (name, address, consumer no.), previous reading, **units consumed**, green ✓ "Looks good".
6. The reader checks the house/name and taps **Submit**.
7. The Summary screen shows ✓ "Reading saved", the sync state, and a **Next Meter** button.
8. **Next Meter** → back to step 2.

**Target: ≤ 20 s, 3 taps (Scan → Shutter → Submit) + 1 tap per extra meter.**

### 8.3 MEDIUM confidence: check and edit
```mermaid
flowchart TD
    A[OCR result: MEDIUM] --> B[Review: reading field highlighted amber<br/>'Please check this number']
    B --> C{Reader compares with photo}
    C -- Correct --> D[Submit]
    C -- Wrong digit --> E[Tap field → numeric keypad<br/>same digit count enforced]
    E --> F[Flag: manually_edited<br/>store ocr_value + final_value]
    F --> D
    C -- Photo bad --> G[Retake] --> H[Camera]
```

### 8.4 LOW confidence / no reading: blocked (anti-forgery)
```mermaid
flowchart TD
    A[OCR result: LOW or no digits] --> B[Blocked screen<br/>'Couldn't read the numbers clearly']
    B --> C[Show retake tips:<br/>move closer · avoid glare · torch · wipe glass]
    C --> D[Retake button only<br/>NO submit, NO manual entry]
    D --> E[Camera]
```

### 8.5 Serial not found
```mermaid
flowchart TD
    A[Serial not extracted or not in DB] --> B[Review shows reading normally<br/>+ consumer card replaced by 'Meter not recognised']
    B --> C[Search / type meter number<br/>search-as-you-type over cached meters]
    C -- Match selected --> D[Consumer card filled<br/>flag: serial_unmatched] --> F[Submit]
    C -- No match --> E[Submit as 'Unregistered meter'<br/>flag: unregistered] --> F
```
*The reading confidence rules still apply: if the reading is LOW, the serial path is never reached.*

### 8.6 Offline → sync
```mermaid
sequenceDiagram
    participant R as Reader
    participant App
    participant Q as Local queue (SQLite)
    participant S as Supabase
    R->>App: Submit
    App->>Q: Save reading (status=pending)
    App-->>R: Summary ("Saved - will sync when online")
    App->>S: Try upload
    S--xApp: No network
    Note over App: Pending counter shows 1
    App->>App: Connectivity regained
    App->>S: Upload photo → Storage
    App->>S: Insert reading (client UUID)
    S-->>App: OK
    App->>Q: status=synced
    App-->>R: Badge ✓ Synced, counter 0
```

---

## 9. Screen inventory

| # | Screen | Key contents | Primary action |
|---|---|---|---|
| S1 | Splash / Onboarding (first launch: 3 cards) | Logo; 3 illustrated steps | "Get started" |
| S2 | Login | Employee ID, password (show/hide), error area | "Log in" |
| S3 | Home | Greeting + name; today's count; pending sync count; online pill; "Today's readings" link | **"Scan Meter"** |
| S4 | Camera | Live preview, framing box, hint text, torch toggle, "Tips" link, cancel | **Shutter** |
| S5 | Processing | Frozen captured image + "Reading meter…" | (none) |
| S6 | Review & Confirm | Photo thumbnail (tap to zoom), reading (large, editable), confidence status, consumer card, previous reading, units consumed, warnings | **"Submit"**; secondary "Retake" |
| S6b | Blocked (LOW) | Captured image, clear message, tips | **"Retake"** only |
| S6c | Meter search | Search field, result list, "Submit as unregistered" | Select a meter |
| S7 | Summary | ✓ saved, consumer, reading, units, sync state | **"Next Meter"**; secondary "Home" |
| S8 | History | List of today's readings with badges; "Sync now" | Open an item |
| S9 | Reading detail | Full stamped photo, all values, flags, sync status (read-only) | Back |
| S10 | Profile | Name, employee ID, app version, unsynced count | "Log out" |

---

## 10. Data model (conceptual)

> The exact schema, RLS policies and storage layout belong in the Technical Architecture doc. This is the product-level view.

**readers**: `id` (auth user id), `employee_id`, `full_name`, `area`, `created_at`

**consumers**: `id`, `consumer_no` (reference no. as on the bill), `full_name`, `address`, `phone` (optional)

**meters**: `id`, `serial_no` (unique), `consumer_id → consumers`, `meter_type` (electricity/gas), `digit_count`, `last_reading`, `last_reading_at`, `avg_monthly_units`

**readings**:
| Field | Notes |
|---|---|
| `id` | UUID generated on the client (idempotent sync) |
| `reader_id` | → readers |
| `meter_id` | → meters (nullable if unregistered) |
| `serial_extracted` | What OCR read (nullable) |
| `serial_final` | What was submitted |
| `ocr_value` | Reading as extracted |
| `final_value` | Reading as submitted |
| `previous_value` | Snapshot of `meters.last_reading` at capture |
| `units_consumed` | `final_value − previous_value` |
| `confidence_tier` | HIGH / MEDIUM (LOW is never submitted) |
| `confidence_score` | Numeric score from §5.4.1 |
| `flags` | Array: `manually_edited`, `serial_unmatched`, `unregistered`, `abnormal`, `duplicate`, `no_gps` |
| `latitude`, `longitude`, `gps_accuracy_m` | |
| `captured_at` | Device time |
| `received_at` | Server time (default `now()`) |
| `photo_path` | Path in the private Storage bucket |

**Seed data needed:** 1 supervisor and 3–5 reader accounts, ~30 consumers/meters, including **the real meters the team photographs** (see F3).

---

## 11. Heuristic evaluation plan (HCI deliverable)

### 11.1 Method
- **Evaluators:** 3–5 people (the 3 team members cross-evaluating each other's screens + 1–2 classmates as independent evaluators, which is recommended because self-evaluation is biased).
- **When:** first pass at the end of **day 2** (on a working build), fix, then a short re-check on **day 3**.
- **How:** each evaluator works alone through the scripted tasks below, records problems against the 10 heuristics, then the findings are merged.

### 11.2 Tasks for evaluators
1. Log in as reader `E1001`.
2. Read a clear meter (HIGH path) and submit.
3. Read a meter whose display is partly glared (MEDIUM path) and correct a digit.
4. Try to submit a blurry/blank photo (LOW path; should be blocked).
5. Read a meter whose serial isn't in the DB and link it via search.
6. Turn on airplane mode, submit 2 readings, turn it off, and confirm they sync.
7. Find today's 3rd reading in History and view its photo.

### 11.3 Recording template
| # | Screen | Problem description | Heuristic(s) violated | Severity (0–4) | Suggested fix | Status |
|---|---|---|---|---|---|---|

**Severity scale (Nielsen):** 0 = not a problem · 1 = cosmetic · 2 = minor · 3 = major (fix before demo) · 4 = catastrophe (must fix).

### 11.4 Recommended add-on (optional, ~1 hour)
A **mini usability test** with 3–5 people outside the team: time each person on task 2 (SnapMeter) vs **typing the same data into a plain form** (simulating the manual process). This gives real numbers for O1/O2/O5, which heuristic evaluation alone cannot provide.

---

## 12. Assumptions, risks and flagged items

### 12.1 Assumptions
- A1: Target meters are **digital** with a clearly printed serial number on the meter face or nameplate.
- A2: Each meter serial maps to exactly one consumer.
- A3: One reading per meter per billing cycle is the norm.
- A4: Readers have an Android phone with a working camera and GPS.
- A5: Consumer and meter master data already exists (here: seeded by the team).

### 12.2 Flagged items: please review ⚠️
| ID | Flag | Why it matters | Proposed handling |
|---|---|---|---|
| **F1** | **Expo Go cannot run ML Kit** | On-device OCR needs a native module, which Expo Go doesn't include. | Use an **Expo development build** (`expo prebuild` + Android Studio, or EAS Build). **Set this up on day 1, first thing**, because it's the biggest setup risk. |
| **F2** | **OCR confidence isn't natively available** | RN ML Kit wrappers mostly return text without per-character confidence. | Use the **heuristic scoring** in §5.4.1; tune the thresholds with real photos. |
| **F3** | **Real test photos + matching seed data** | Without real meters whose serials exist in the DB, the end-to-end demo fails. | Each team member photographs **5–10 digital meters** (home, neighbours, campus, with permission) on day 1; their serials go into the seed data. Keep these as a test set. |
| **F4** | **The serial location varies by meter model** | The serial may be on a sticker or nameplate outside the LCD area, and may not fit in the same frame as the digits. | v1: the framing box covers the whole meter face; if the serial isn't captured, the **serial search path (FR-5.4)** handles it. Measure on the test set how often this happens. |
| **F5** | **Previous reading is required** | Units consumed = current − previous. | Seed `last_reading` for every meter; update it server-side (trigger) when a new reading syncs. |
| **F6** | **Abnormal reading check** (you didn't select it) | Cheap (~1 h) and strengthens anti-forgery and error prevention (H5). | Included as **Should** (FR-5.6). Drop it if time runs short. |
| **F7** | **"Meter inaccessible" isn't covered** | Very common in the field (locked gate, broken meter). Without it the reader has no way to record a visit. | Out of scope for v1; mention it as future work in the report and presentation. |
| **F8** | **Heuristic evaluation has no real users** | Examiners may ask "did real users find it easier?" | Add the optional mini usability test (§11.4). |
| **F9** | **Personal data** | Names, addresses and GPS-stamped photos of real homes. | Use fictional consumer names on real meter serials; private bucket; RLS. |
| **F10** | **Device clock can be changed** (forgery) | `captured_at` comes from the phone. | Store the server `received_at` too; supervisors can compare. (Fully solving this is out of scope.) |
| **F11** | **English-only UI vs real users** | Many Pakistani meter readers are more comfortable in Urdu. | Use icons + short words everywhere; keep all strings in one file so Urdu can be added later; mention it as future work. |
| **F12** | **"Edit allowed at MEDIUM" can still be abused** | A reader could keep editing digits. | Enforce the same digit count (FR-4.9), flag every edit, and store the OCR value alongside the final value for supervisor review. |

### 12.3 Risks
| Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|
| Native build setup eats day 1 | Medium | High | One person dedicated to the build on day 1; others work on UI with mock OCR output. |
| OCR accuracy poor on real meters (glare, 7-segment fonts) | Medium | High | Framing box + torch + tips; crop to the framing box before OCR; character coercion map (`O→0`, etc.); tune on the test set. |
| Sync bugs cause duplicates or loss | Low | High | Client UUIDs + upsert; local-first save. |
| Scope creep | High | Medium | Strict MoSCoW: build all **M** items first; **S** only on day 3 if they're done. |

---

## 13. Delivery plan (3 days, 3 people)

**Roles**
- **Dev A: UI/UX lead.** Navigation, all screens, theme, design system, onboarding, heuristic evaluation coordination.
- **Dev B: Camera and OCR.** Dev build setup, camera, ML Kit, parsing + confidence model, photo stamping, GPS.
- **Dev C: Backend and data.** Supabase project, schema, RLS, storage, seed data, auth, local queue, sync engine.

| Day | Dev A (UI) | Dev B (Camera/OCR) | Dev C (Backend/Sync) | End-of-day milestone |
|---|---|---|---|---|
| **1** | Expo app skeleton, navigation, theme; Login, Home, Review and Summary screens with mock data | **Dev build running on a phone**; camera screen + framing box + torch; ML Kit returning raw text | Supabase project, tables, RLS, bucket, seed data; auth working; **everyone collects meter photos (F3)** | Log in on a real phone, take a photo, see the raw OCR text |
| **2** | History, Detail, Profile, Blocked and Search screens; wire the Review screen to real extraction | Parser (reading + serial), confidence tiers, photo stamping, GPS | Local queue (SQLite), sync engine, meter cache for offline lookup, `last_reading` trigger | **Full happy path end to end**; first heuristic evaluation pass in the evening |
| **3** | Fix sev 3–4 heuristic issues, onboarding, polish, empty/error states | Tune thresholds on the test set; edge cases | Offline tests, duplicate/abnormal checks (S items), supervisor views (saved filters in Supabase) | Re-check, demo rehearsal, screenshots for the report |

---

## 14. Future work (post-course)
- Urdu UI with RTL layout; voice prompts.
- "Meter inaccessible" reasons with photo evidence.
- Supervisor web dashboard (review queue for flagged readings, map view).
- Route/assignment lists with progress tracking.
- Support for mechanical drum meters (custom-trained digit model).
- Server-side re-verification of the reading from the uploaded photo.
- Trusted time from the network/server to prevent clock tampering.

---

## 15. Glossary
| Term | Meaning |
|---|---|
| Reading / units | The cumulative kWh (or m³) number on the meter display |
| Units consumed | Current reading − previous reading |
| Meter serial | The unique manufacturer/utility number printed on the meter |
| Consumer no. | The utility's reference number for the customer (printed on the bill) |
| OCR | Optical character recognition: extracting text from an image |
| Confidence tier | HIGH / MEDIUM / LOW rating of how reliably the reading was extracted |
| Dev build | A custom Expo app binary that includes native modules (needed for ML Kit) |
| RLS | Row Level Security: Postgres rules that limit which rows a user can access |
