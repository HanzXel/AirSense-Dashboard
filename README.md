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
- **Light / dark:** sun/moon button in the header (light by default, using the exhibit's sky-blue, green, and purple palette).
- **Phone layout:** status card moves above the chart on narrow screens.
- **Assistant:** the floating AirSense assistant answers free-text questions with an AI model, using the live readings on screen as context. It needs the Cloud Function in `functions/` (see section 6); without it, it falls back to built-in answers written from the same live values and says so.
- **Airy, the air buddy (bottom-left):** a droplet mascot whose face follows the air quality (happy / worried / alert) and who goes to sleep when there is no data or the device is disconnected, so it never pretends to know. Its speech bubble gives short tips written from the live readings, the forecast and its confidence, and the early warning. Tap Airy or press "Next tip" for the next message. It is plain rules running in the browser: **no AI model, no server, no API key, no cost**, so call it a "smart assistant" or "air companion", not AI-powered. It works in Demo mode and when the Cloud Function is not deployed.
- **Unavailable air sensors:** ESP32 readings include `pm25_available` and `mq135_available` flags, so placeholder zeros are excluded from air-quality status and forecasts. Set the appropriate flag to `true` in firmware when a sensor is installed and returning valid readings.

## 4. Honest labels (keep these for the panel)

- The MQ-135 is shown as **Gas (relative)**, raw ADC, never CO₂ ppm.
- Low / Moderate / High are **prototype categories**, not an official AQI.
- The outlook is an **adaptive statistical forecast** (`lib/forecast_model.dart`): a damped-trend
  smoothing model that fits its own settings to the last 20-90 minutes of PM2.5 readings, forecasts
  5 minutes ahead with a likely range, and checks itself on newer readings it was not fitted to. It
  also drives the early-warning banner when PM2.5 is forecast to reach Moderate or High. It is not a
  neural network and not a validated air-quality forecast; it needs about 20 minutes of data before
  it activates (a simple straight-line estimate is shown until then). If your team later trains a
  separate AI model, show its output here and say what it was trained on.
- Forecast safeguards: isolated sensor spikes are smoothed out (Hampel filter) before fitting; if the
  model does clearly worse than "nothing will change" on readings it was not fitted to, the forecast
  is held at the latest value and marked low confidence; and the likely range is never narrower than
  the model's error on those unseen readings. The dashboard shows a confidence label and these notes.
- The assistant is AI-generated text. Its system prompt (in `functions/index.js`) repeats these
  honest labels, and every answer is built from the values on screen, but it can still be wrong.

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
| `lib/config.dart` | Paths, thresholds, timings, colors, assistant endpoint |
| `lib/forecast_model.dart` | Adaptive PM2.5 forecast, spike filter, confidence, early warning |
| `lib/assistant_panel.dart` | Floating assistant (chat UI, offline fallback) |
| `lib/mascot.dart` | Airy the mascot: droplet drawing, moods, animation, speech bubble |
| `lib/mascot_advisor.dart` | Rules that turn the live readings and forecast into Airy's mood and tips |
| `lib/services/assistant_service.dart` | Live-readings snapshot + call to the assistant function |
| `functions/index.js` | `askAirSense` Cloud Function (holds the AI key, limits, system prompt) |
| `test/forecast_model_test.dart` | Tests for the forecast, spike filter, confidence and early warning |
| `test/mascot_advisor_test.dart` | Tests for Airy's moods and tips (offline = sleepy, missing sensor is never "clean", hedged forecasts) |

## 6. AI assistant setup (one time)

The AI key must never go in the web app, so the dashboard calls a Cloud Function (`/api/ask`).

1. Upgrade the Firebase project to the Blaze (pay-as-you-go) plan; Cloud Functions need it.
2. Get an Anthropic API key and set a monthly spend limit on that account.
3. From this folder:

   ```bash
   cd functions && npm install && cd ..
   firebase functions:secrets:set ANTHROPIC_API_KEY   # paste the key when asked
   firebase deploy --only functions,hosting
   ```

4. Open the deployed site and ask the assistant something. If the AI service cannot be reached it
   says "AI service not reachable" and uses its built-in answers instead.

Notes: `flutter run -d chrome` has no `/api/ask`, so locally the assistant always uses the built-in
answers. To turn the live assistant off entirely, set `assistantEndpoint` to `''` in
`lib/config.dart`. The function limits requests per visitor and in total, and caps the answer length.
Change the model in `functions/index.js` (`MODEL`).
