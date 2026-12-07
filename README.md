# AirSense AI Dashboard (Flutter web)

Live dashboard for the AirSense AI ESP32 station: four metric cards, trend chart with a dashed
estimate, prototype status, connection indicator, and a **Demo mode** that needs no hardware.

## 1. Set up (about 10 minutes)

```bash
flutter create airsense_dashboard --platforms=web
cd airsense_dashboard
```

Copy this folder's `lib/` and `pubspec.yaml` over the generated ones, then:

```bash
flutter pub get
flutter run -d chrome
```

It starts in **Demo mode** right away (Firebase isn't configured yet). Use the "Clean air /
Moderate / Poor air" chips to show the status and trend changing, and "Simulate sensor offline"
to show Live -> Waiting -> Disconnected.

## 2. Connect Firebase (Live mode)

```bash
dart pub global activate flutterfire_cli
flutterfire configure        # overwrites lib/firebase_options.dart
```

Then switch the header toggle from Demo to Live.

### Database rules

The dashboard reads without logging in; only authenticated devices can write. History queries
need an index on `timestamp`:

```json
{
  "rules": {
    "devices": {
      ".read": true,
      "$device": { ".write": "auth != null" }
    },
    "stations": {
      "$station": {
        ".read": true,
        "latest":  { ".write": "auth != null" },
        "history": { ".indexOn": ["timestamp"], ".write": "auth != null" }
      }
    }
  }
}
```

Do not leave test-mode rules (open write, expire after 30 days) on for the exhibit.

### Data format the ESP32 must write

Path `stations/station01/latest` (overwrite) and `stations/station01/history/<pushId>` (append):

```json
{ "pm25": 18.0, "temperature": 27.5, "humidity": 72.0, "mq135_raw": 1320, "timestamp": 1796659200000 }
```

- `timestamp` is Unix epoch **milliseconds** (seconds also accepted). The ESP32 must sync time via
  NTP. If it sends `millis()`, the dashboard shows a warning and stays "Disconnected".
- Upload every 5-10 s. Live means the newest reading is under 20 s old; Disconnected is over 60 s
  (change in `lib/config.dart`).
- Missing fields (for example a failed DHT read) show as `--` instead of crashing.
- **Several devices / device picker:** give each ESP32 its own ID (`station01`, `station02`, ...).
  It writes readings under `stations/<id>/...` and, on every upload, refreshes a small registry
  record at `devices/<id>`:

  ```json
  { "name": "Hall A sensor", "lastSeen": 1796659200000 }
  ```

  In Live mode the dashboard scans `devices/`, lists every device as Live / Waiting / Offline
  (same 20 s / 60 s thresholds as the header), and auto-connects when exactly one is online.
  Pick another from the pill in the header. `station01` is always listed so a single-device setup
  works before the registry exists. `lastSeen` is epoch ms (seconds also accepted).

## 3. What to tune

All in `lib/config.dart`:

- PM2.5 thresholds (Moderate 12, High 35 µg/m³) and MQ-135 raw thresholds (1800 / 2800).
  The gas numbers are placeholders: calibrate against your own clean-air reading after warm-up.
- Chart window (30 min / 1 hour / 24 hours chips), trend window, and how far ahead the dashed
  estimate extends. The history query compares against epoch **milliseconds**, so the ESP32 must
  write `timestamp` in ms for the 1 h / 24 h views to find data.
- Font: one line in `lib/theme.dart` (`GoogleFonts.ibmPlexSansTextTheme`). Fonts load from Google
  on first run, so open the page once with internet before the exhibit (the browser caches it).

## 3b. Exhibit features

- **Full screen:** the header button hides the browser chrome (same as F11).
- **High alert:** when status is High, the header, status card and screen edge pulse red.
- **Light / dark:** sun/moon button in the header (dark by default).
- **Phone layout:** status card moves above the chart on narrow screens.

## 4. Honest labels (keep these for the panel)

- The MQ-135 is shown as **Gas (relative)**, raw ADC, never CO₂ ppm.
- Low / Moderate / High are **prototype categories**, not an official AQI.
- The outlook is a straight-line trend of the last few minutes, labeled "Estimate". If your team
  presents an AI model, show that model's output here instead and say what it was trained on.

## 5. Exhibit checklist

- Run on your laptop with `flutter run -d chrome`, or build with `flutter build web` and serve it.
- Bring a phone hotspot for the ESP32 and laptop; exhibit Wi-Fi often has captive portals.
- Keep Demo mode as a fallback if the network or sensors misbehave, and say it's a demo when used.
- MQ-135 needs a long warm-up, the PMS5003 a short spin-up: power the station on early.

## Files

| File | Purpose |
|---|---|
| `lib/main.dart` | Firebase init (falls back to Demo if not configured) |
| `lib/dashboard_page.dart` | Layout, mode toggle, banners, stream wiring |
| `lib/widgets.dart` | Metric cards, status card, trend chart, connection indicator |
| `lib/analysis.dart` | Live/Waiting/Disconnected, categories, trend estimate |
| `lib/device_picker.dart` | Device scan screen and header device switcher |
| `lib/services/data_source.dart` | `FirebaseSource` and `DemoSource` |
| `lib/services/device_registry.dart` | Reads the `devices/` registry (Live / Waiting / Offline) |
| `lib/config.dart` | Paths, thresholds, timings, colors |
