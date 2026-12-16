import 'package:flutter/material.dart';

/// Everything you are likely to tune lives here.
class AppConfig {
  // --- Firebase layout (must match the ESP32 code) -----------------------
  /// Each ESP32 writes its readings under `stations/<deviceId>/...`.
  static const stationsRoot = 'stations';

  /// Small registry the dashboard scans to discover devices:
  /// `devices/<deviceId>` = { name, lastSeen }. The ESP32 refreshes it with
  /// every upload, so "online" simply means lastSeen is recent.
  static const devicesPath = 'devices';

  /// Always offered in the picker, so a single-device setup keeps working
  /// even before the ESP32 writes to `devices/`.
  static const defaultStationId = 'station01';

  /// Safety cap on how many history records are downloaded (the 24 h view
  /// needs ~8640 records at one reading every 10 s, so keep this high).
  static const historyMaxRecords = 9000;

  // --- Connection indicator ---------------------------------------------
  // Age of the newest reading -> Live / Waiting / Disconnected.
  // Keep the ESP32 upload interval well below liveSeconds (e.g. every 5-10 s).
  static const liveSeconds = 20;
  static const disconnectedSeconds = 60;

  // --- Chart / outlook ----------------------------------------------------
  static const chartMinutes = 30; // default chart window (minutes)
  static const trendWindowMinutes = 5; // data used for the straight-line trend
  static const forecastMinutes = 5.0; // how far the dashed estimate extends

  // --- AI assistant -------------------------------------------------------
  /// Where the assistant sends questions. `/api/ask` is a Firebase Hosting
  /// rewrite to the `askAirSense` Cloud Function (see `functions/`). Set it to
  /// '' to switch the live assistant off and use only the built-in answers.
  static const assistantEndpoint = '/api/ask';

  // --- PROTOTYPE category thresholds (NOT an official AQI) ---------------
  // PM2.5 in ug/m3. Starting values only; document whatever you choose.
  static const pm25Moderate = 12.0;
  static const pm25High = 35.0;
  // MQ-135 raw ADC (0-4095). Must be calibrated against your own clean-air
  // baseline after warm-up; these numbers are placeholders.
  static const gasModerate = 1800;
  static const gasHigh = 2800;
}

/// Accent colors shared by both themes. Colors that change between dark and
/// light mode (backgrounds, text, panels) live in `theme.dart` (Palette).
class AppColors {
  static const primary = Color(0xFF19864B); // leafy green
  static const violet = Color(0xFF39218A); // poster's deep purple
  static const violetLight = Color(0xFF7456C8);
  static const good = Color(0xFF24A857); // status green
  static const moderate = Color(0xFFF2B51D);
  static const poor = Color(0xFFE44742); // status red (matches the ESP32 LED)
}
