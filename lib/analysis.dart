import 'dart:math';

import 'package:flutter/material.dart';

import 'config.dart';
import 'models/reading.dart';

enum Level { low, moderate, high }

enum Conn { live, waiting, disconnected }

enum Trend { rising, stable, falling }

/// The four quantities the dashboard can plot.
enum Metric {
  pm25('PM2.5', 'µg/m³', Color(0xFF8B5CF6), 2.0),
  temperature('Temperature', '°C', Color(0xFFF59E0B), 0.5),
  humidity('Humidity', '%', Color(0xFF3B82F6), 3.0),
  gas('Gas (relative)', 'raw ADC', Color(0xFF2CCA8A), 100.0);

  const Metric(this.label, this.unit, this.color, this.minChange);
  final String label;
  final String unit;
  final Color color;

  /// Smallest projected change that counts as Rising/Falling.
  final double minChange;

  double? valueOf(Reading r) => switch (this) {
        Metric.pm25 => r.pm25Available ? r.pm25 : null,
        Metric.temperature => r.temperature,
        Metric.humidity => r.humidity,
        Metric.gas => r.mq135Available ? r.mq135Raw?.toDouble() : null,
      };

  String format(double? v) {
    if (v == null) return '--';
    return switch (this) {
      Metric.pm25 || Metric.temperature => v.toStringAsFixed(1),
      Metric.humidity || Metric.gas => v.toStringAsFixed(0),
    };
  }
}

/// Live / Waiting / Disconnected from the age of the newest reading.
Conn connectionFor(Reading? r, Object? error, DateTime now) {
  if (error != null) return Conn.disconnected;
  if (r == null) return Conn.waiting;
  final age = now.difference(r.time).inSeconds;
  if (age <= AppConfig.liveSeconds) return Conn.live; // includes clock skew
  if (age <= AppConfig.disconnectedSeconds) return Conn.waiting;
  return Conn.disconnected;
}

/// Prototype category: the worse of the PM2.5 and gas categories.
Level levelFor(Reading r) {
  var level = Level.low;
  void bump(Level l) {
    if (l.index > level.index) level = l;
  }

  final pm = r.pm25Available ? r.pm25 : null;
  if (pm != null) {
    bump(pm >= AppConfig.pm25High
        ? Level.high
        : pm >= AppConfig.pm25Moderate
            ? Level.moderate
            : Level.low);
  }
  // MQ-135 is a relative raw response, not a calibrated concentration, so it
  // must not be compared with PM2.5 thresholds or used as an AQ category.
  return level;
}

class Forecast {
  const Forecast(this.trend, this.points, this.projected);
  final Trend trend;

  /// (minutes relative to the newest reading, value): start and end of the
  /// dashed estimate line.
  final List<(double, double)> points;
  final double projected;
}

/// Straight-line (least squares) trend over the last few minutes, extended
/// forward. A simple estimate, NOT a validated prediction.
Forecast? forecastFor(List<Reading> hist, Metric m) {
  if (hist.isEmpty) return null;
  final pts = <(double, double)>[]; // (epoch minutes, value)
  for (final r in hist) {
    final v = m.valueOf(r);
    if (v != null) pts.add((r.timestamp / 60000.0, v));
  }
  if (pts.length < 6) return null;

  final cutoff = pts.last.$1 - AppConfig.trendWindowMinutes;
  var w = pts.where((p) => p.$1 >= cutoff).toList();
  if (w.length < 6) w = pts.sublist(pts.length - 6);

  final t0 = w.first.$1;
  final n = w.length;
  double sx = 0, sy = 0, sxy = 0, sxx = 0;
  for (final p in w) {
    final x = p.$1 - t0;
    sx += x;
    sy += p.$2;
    sxy += x * p.$2;
    sxx += x * x;
  }
  final denom = n * sxx - sx * sx;
  final slope = denom.abs() < 1e-9 ? 0.0 : (n * sxy - sx * sy) / denom;

  final last = w.last;
  final refMin = hist.last.timestamp / 60000.0;
  final startX = last.$1 - refMin;
  var end = last.$2 + slope * AppConfig.forecastMinutes;
  if (m != Metric.temperature) end = max(0.0, end);

  final change = end - last.$2;
  final tol = max(m.minChange, (sy / n).abs() * 0.1);
  final trend = change > tol
      ? Trend.rising
      : change < -tol
          ? Trend.falling
          : Trend.stable;

  return Forecast(
    trend,
    [(startX, last.$2), (startX + AppConfig.forecastMinutes, end)],
    end,
  );
}
