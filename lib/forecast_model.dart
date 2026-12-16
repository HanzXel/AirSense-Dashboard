import 'dart:math';

import 'analysis.dart';
import 'config.dart';
import 'models/reading.dart';

/// An early warning: PM2.5 is forecast to move into a higher category soon.
class ForecastAlert {
  const ForecastAlert({required this.target, required this.minutes});

  /// Level.moderate or Level.high.
  final Level target;

  /// Whole minutes until the forecast crosses the threshold (at least 1).
  final int minutes;
}

/// How much the forecast can be trusted, judged from how it did on recent
/// readings it was NOT fitted to.
enum ForecastConfidence {
  /// Not enough change in the air (or too little data) to judge.
  unknown,
  low,
  medium,
  high,
}

/// If the model's error on unseen data is worse than "nothing will change" by
/// more than this fraction, the forecast is held steady instead.
const forecastFallbackBelow = -0.05;

/// How much smaller the model's error is than "nothing will change"
/// (0.25 = 25% smaller, negative = worse). Null when it cannot be judged
/// (too little test data, or the air is so flat that both errors are ~0).
double? forecastImprovement(double? modelMae, double? naiveMae) {
  if (modelMae == null || naiveMae == null || naiveMae < 0.05) return null;
  return 1 - modelMae / naiveMae;
}

/// True when the model lost clearly to "nothing will change" on unseen data.
bool shouldFallBack(double? improvement) =>
    improvement != null && improvement < forecastFallbackBelow;

/// Confidence from the unseen-data improvement and how many test steps it
/// was measured on. A short test window can never earn "high".
ForecastConfidence confidenceFor(double? improvement, int testSteps) {
  if (improvement == null) return ForecastConfidence.unknown;
  if (improvement < 0.10) return ForecastConfidence.low;
  if (improvement >= 0.25 && testSteps >= 20) return ForecastConfidence.high;
  return ForecastConfidence.medium;
}

/// Output of the adaptive short-term PM2.5 model.
class ModelForecast {
  const ModelForecast({
    required this.projected,
    required this.low,
    required this.high,
    required this.path,
    required this.trend,
    required this.lastValue,
    required this.startX,
    required this.trainedMinutes,
    this.testMae,
    this.naiveMae,
    this.testMinutes = 0,
    this.confidence = ForecastConfidence.unknown,
    this.fellBack = false,
    this.spikesRemoved = 0,
  });

  /// Forecast PM2.5 at the end of the forecast window.
  final double projected;

  /// Rough 90% range around [projected].
  final double low;
  final double high;

  /// Forecast values one step (30 s) apart, up to the forecast window.
  final List<double> path;
  final Trend trend;

  /// Newest measured value and its time (minutes relative to the newest reading).
  final double lastValue;
  final double startX;

  /// How many minutes of readings the model was fitted on.
  final double trainedMinutes;

  /// Average 5-minute-ahead error on data the settings were NOT fitted to,
  /// and the same error for "nothing will change" (null if too little data).
  final double? testMae;
  final double? naiveMae;
  final double testMinutes;

  /// Trust level, from the unseen-data check.
  final ForecastConfidence confidence;

  /// True when the model lost to "nothing will change" on unseen data, so the
  /// forecast shown is simply the latest value held steady.
  final bool fellBack;

  /// Isolated sensor spikes replaced by the local median before fitting.
  final int spikesRemoved;

  /// How much smaller the model's error is than "nothing will change"
  /// (0.25 = 25% smaller, negative = worse). Null if unknown.
  double? get improvement => forecastImprovement(testMae, naiveMae);

  /// Same shape the chart already draws as its dashed estimate.
  Forecast get asForecast => Forecast(
        trend,
        [
          (startX, lastValue),
          (startX + AppConfig.forecastMinutes, projected),
        ],
        projected,
      );
}

Level _pmLevel(double v) => v >= AppConfig.pm25High
    ? Level.high
    : v >= AppConfig.pm25Moderate
        ? Level.moderate
        : Level.low;

/// Early warning if the forecast crosses into a higher category within the
/// forecast window. Returns null when no higher category is expected.
ForecastAlert? forecastAlertFor(ModelForecast m, double currentPm) {
  final now = _pmLevel(currentPm);
  int? firstHigh;
  int? firstModerate;
  for (var i = 0; i < m.path.length; i++) {
    final l = _pmLevel(m.path[i]);
    if (l == Level.high && firstHigh == null) firstHigh = i;
    if (l.index >= Level.moderate.index && firstModerate == null) {
      firstModerate = i;
    }
  }
  int minutesFor(int i) =>
      max(1, ((i + 1) * ForecastModel.stepSeconds / 60).ceil());
  if (now != Level.high && firstHigh != null) {
    return ForecastAlert(target: Level.high, minutes: minutesFor(firstHigh));
  }
  if (now == Level.low && firstModerate != null) {
    return ForecastAlert(
        target: Level.moderate, minutes: minutesFor(firstModerate));
  }
  return null;
}

/// Adaptive short-term forecast of PM2.5.
///
/// A damped-trend exponential smoothing model (Holt's method). Instead of
/// fixed settings, it learns its own settings from the recent readings: it
/// tries many combinations, keeps the one that would have predicted the
/// readings best, and then checks itself on the newest part of the data that
/// was not used to choose the settings.
///
/// Three safeguards keep it honest:
///  * Isolated spikes (a Hampel filter) are replaced by the local median
///    before fitting, so one bad sensor reading cannot drag the trend.
///  * If the model does clearly worse than "nothing will change" on the
///    unseen part, the forecast is held steady and marked low confidence.
///  * The likely range uses the larger of the in-sample and unseen-data
///    errors, so it is never narrower than the model's real track record.
///
/// This is a statistical model, not a neural network, and it only learns from
/// the readings shown on screen.
class ForecastModel {
  /// Readings are resampled to this spacing before modelling.
  static const stepSeconds = 30;

  /// A pause longer than this starts a new series (device was off).
  static const maxGapSeconds = 120;

  /// Most history the model uses.
  static const windowMinutes = 90;

  /// Needs 40 steps (20 minutes) before it will fit itself.
  static const minSteps = 40;

  /// Hampel spike filter: a reading is a spike if it is further from the
  /// median of its neighbours (this many on each side) than
  /// [hampelSigmas] robust standard deviations AND at least
  /// [hampelMinDeviation] µg/m³. The newest [hampelHalfWindow] readings are
  /// left untouched so a real, fast rise is never delayed; they get checked
  /// as soon as enough later readings arrive.
  static const hampelHalfWindow = 3;
  static const hampelSigmas = 3.0;
  static const hampelMinDeviation = 2.0;

  static const _alphas = [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9];
  static const _betas = [0.05, 0.1, 0.2, 0.3];
  static const _phis = [0.0, 0.8, 0.9, 0.95, 1.0];

  static String? _cacheKey;
  static ModelForecast? _cache;

  /// Forgets the cached fit (used by tests).
  static void clearCache() {
    _cacheKey = null;
    _cache = null;
  }

  /// Cached: the dashboard rebuilds every second but readings arrive every
  /// few seconds, so the fit only reruns when the data changes.
  static ModelForecast? forecast(List<Reading> hist) {
    if (hist.isEmpty) return null;
    final key =
        '${hist.length}:${hist.first.timestamp}:${hist.last.timestamp}';
    if (key == _cacheKey) return _cache;
    _cacheKey = key;
    _cache = _compute(hist);
    return _cache;
  }

  /// Replaces isolated spikes with the median of their neighbourhood.
  /// Returns the cleaned points and how many were replaced.
  static (List<(int, double)>, int) _despike(List<(int, double)> seg) {
    const k = hampelHalfWindow;
    final n = seg.length;
    if (n < 2 * k + 1) return (seg, 0);
    final out = List<(int, double)>.of(seg);
    var removed = 0;
    for (var i = k; i < n - k; i++) {
      final w = [for (var j = i - k; j <= i + k; j++) seg[j].$2]..sort();
      final med = w[k];
      final dev = [for (final v in w) (v - med).abs()]..sort();
      final mad = dev[k];
      final limit = max(hampelSigmas * 1.4826 * mad, hampelMinDeviation);
      if ((seg[i].$2 - med).abs() > limit) {
        out[i] = (seg[i].$1, med);
        removed++;
      }
    }
    return (out, removed);
  }

  /// Regular 30 s series ending exactly at the newest PM2.5 reading, built
  /// from the last unbroken stretch of data. Returns (values, newest ms,
  /// spikes removed).
  static (List<double>, int, int)? _resample(List<Reading> hist) {
    final pts = <(int, double)>[];
    for (final r in hist) {
      final v = r.pm25Available ? r.pm25 : null;
      if (v != null && v.isFinite) pts.add((r.timestamp, v));
    }
    if (pts.length < 2) return null;
    pts.sort((a, b) => a.$1.compareTo(b.$1));

    final oldest = pts.last.$1 - windowMinutes * 60000;
    var start = pts.length - 1;
    while (start > 0) {
      final gap = pts[start].$1 - pts[start - 1].$1;
      if (gap > maxGapSeconds * 1000 || pts[start - 1].$1 < oldest) break;
      start--;
    }
    final raw = pts.sublist(start);
    if (raw.length < 2) return null;
    final (seg, removed) = _despike(raw);

    const stepMs = stepSeconds * 1000;
    final out = <double>[];
    var j = seg.length - 1;
    for (var t = seg.last.$1; t >= seg.first.$1; t -= stepMs) {
      while (j > 0 && seg[j - 1].$1 >= t) {
        j--;
      }
      if (j == 0 || seg[j].$1 == t) {
        out.add(seg[j].$2);
      } else {
        final a = seg[j - 1];
        final b = seg[j];
        final frac = (t - a.$1) / (b.$1 - a.$1);
        out.add(a.$2 + frac * (b.$2 - a.$2));
      }
    }
    return (out.reversed.toList(), seg.last.$1, removed);
  }

  /// Sum of phi^1 .. phi^h.
  static double _damp(double phi, int h) {
    var sum = 0.0;
    var p = 1.0;
    for (var i = 0; i < h; i++) {
      p *= phi;
      sum += p;
    }
    return sum;
  }

  /// Runs the filter once over the series. f[t] is the forecast for step
  /// t + h made using only data up to step t. Also returns the final state.
  static (List<double>, double, double) _run(
      List<double> y, double a, double b, double phi, int h) {
    final k = min(4, y.length - 1);
    var level = y[0];
    var trend = k > 0 ? (y[k] - y[0]) / k : 0.0;
    final damp = _damp(phi, h);
    final f = List<double>.filled(y.length, 0);
    f[0] = level + damp * trend;
    for (var t = 1; t < y.length; t++) {
      final prevLevel = level;
      level = a * y[t] + (1 - a) * (prevLevel + phi * trend);
      trend = b * (level - prevLevel) + (1 - b) * phi * trend;
      f[t] = level + damp * trend;
    }
    return (f, level, trend);
  }

  /// Mean absolute error of f[t] against y[t + h] for origins from..to.
  static double _mae(List<double> y, List<double> f, int h, int from, int to) {
    var sum = 0.0;
    var count = 0;
    for (var t = from; t <= to && t + h < y.length; t++) {
      sum += (f[t] - y[t + h]).abs();
      count++;
    }
    return count == 0 ? double.infinity : sum / count;
  }

  /// Root-mean-square error of f[t] against y[t + h] for origins from..to
  /// (0 when there are no origins).
  static double _rmse(List<double> y, List<double> f, int h, int from, int to) {
    var sq = 0.0;
    var count = 0;
    for (var t = from; t <= to && t + h < y.length; t++) {
      final e = f[t] - y[t + h];
      sq += e * e;
      count++;
    }
    return count == 0 ? 0.0 : sqrt(sq / count);
  }

  static ModelForecast? _compute(List<Reading> hist) {
    final series = _resample(hist);
    if (series == null) return null;
    final y = series.$1;
    final newestMs = series.$2;
    final spikes = series.$3;
    final n = y.length;
    if (n < minSteps) return null;

    final h = max(1, (AppConfig.forecastMinutes * 60 / stepSeconds).round());
    const warm = 4;
    // Settings are chosen using only the first ~65% of the data...
    final split = (n * 0.65).floor();

    var bestErr = double.infinity;
    var bestA = 0.3, bestB = 0.1, bestPhi = 0.9;
    for (final a in _alphas) {
      for (final b in _betas) {
        for (final phi in _phis) {
          final (f, _, _) = _run(y, a, b, phi, h);
          final err = _mae(y, f, h, warm, split - h - 1);
          if (err < bestErr) {
            bestErr = err;
            bestA = a;
            bestB = b;
            bestPhi = phi;
          }
        }
      }
    }

    final (fBest, level, trend) = _run(y, bestA, bestB, bestPhi, h);

    // ...and checked on the newest part, whose targets it never saw.
    final testFrom = split - h;
    final testTo = n - 1 - h;
    final testCount = testTo - testFrom + 1;
    double? testMae;
    double? naiveMae;
    if (testCount >= 5) {
      testMae = _mae(y, fBest, h, testFrom, testTo);
      naiveMae = _mae(y, y, h, testFrom, testTo);
    }
    final improvement = forecastImprovement(testMae, naiveMae);
    final fellBack = shouldFallBack(improvement);
    final confidence = confidenceFor(improvement, max(0, testCount));

    final last = y.last;

    // Typical size of the 5-minute-ahead error, used for the likely range.
    // Take the larger of the whole-series error and the unseen-data error so
    // the range is never narrower than the model's real track record. If the
    // forecast was held steady, the relevant error is "nothing changes".
    final errSeries = fellBack ? y : fBest;
    var rmse = _rmse(y, errSeries, h, warm, n - 1 - h);
    if (testCount >= 5) {
      rmse = max(rmse, _rmse(y, errSeries, h, testFrom, testTo));
    }

    final path = <double>[];
    if (fellBack) {
      path.addAll(List<double>.filled(h, last));
    } else {
      var damped = 1.0;
      var cum = 0.0;
      for (var i = 1; i <= h; i++) {
        damped *= bestPhi;
        cum += damped;
        path.add(max(0.0, level + trend * cum));
      }
    }
    final projected = path.last;

    final Trend tr;
    if (fellBack) {
      tr = Trend.stable;
    } else {
      final tail = y.sublist(max(0, n - 10));
      final avg = tail.reduce((a, b) => a + b) / tail.length;
      final change = projected - last;
      final tol = max(Metric.pm25.minChange, avg.abs() * 0.1);
      tr = change > tol
          ? Trend.rising
          : change < -tol
              ? Trend.falling
              : Trend.stable;
    }

    final spread = 1.64 * rmse;
    return ModelForecast(
      projected: projected,
      low: max(0.0, projected - spread),
      high: projected + spread,
      path: path,
      trend: tr,
      lastValue: last,
      startX: (newestMs - hist.last.timestamp) / 60000.0,
      trainedMinutes: (n - 1) * stepSeconds / 60.0,
      testMae: testMae,
      naiveMae: naiveMae,
      testMinutes: testMae == null ? 0 : testCount * stepSeconds / 60.0,
      confidence: confidence,
      fellBack: fellBack,
      spikesRemoved: spikes,
    );
  }
}
