import 'package:flutter_test/flutter_test.dart';

import 'package:airsense_dashboard/analysis.dart';
import 'package:airsense_dashboard/forecast_model.dart';
import 'package:airsense_dashboard/models/reading.dart';

final _t0 = DateTime(2026, 1, 1).millisecondsSinceEpoch;

/// Readings every [stepSec] seconds starting at [startMs].
List<Reading> _series(
  List<double> values, {
  int stepSec = 15,
  int? startMs,
  bool pm25Available = true,
}) {
  final base = startMs ?? _t0;
  return [
    for (var i = 0; i < values.length; i++)
      Reading(
        pm25: values[i],
        pm25Available: pm25Available,
        timestamp: base + i * stepSec * 1000,
      ),
  ];
}

/// 30 minutes of readings (121 points at 15 s).
List<double> _flat(double v, {int n = 121}) => List<double>.filled(n, v);

ModelForecast _modelWithPath(List<double> path) => ModelForecast(
      projected: path.last,
      low: path.last,
      high: path.last,
      path: path,
      trend: Trend.stable,
      lastValue: path.first,
      startX: 0,
      trainedMinutes: 30,
    );

void main() {
  setUp(ForecastModel.clearCache);

  group('ForecastModel basics', () {
    test('returns null with under 20 minutes of data', () {
      final hist = _series(_flat(10, n: 61)); // 15 minutes
      expect(ForecastModel.forecast(hist), isNull);
    });

    test('returns null when PM2.5 is marked unavailable', () {
      final hist = _series(_flat(0), pm25Available: false);
      expect(ForecastModel.forecast(hist), isNull);
    });

    test('a pause longer than 2 minutes starts a new series', () {
      final first = _series(_flat(10)); // 30 min
      final resumeAt = first.last.timestamp + 10 * 60 * 1000; // 10 min gap
      final second = _series(_flat(10, n: 41), startMs: resumeAt); // 10 min
      expect(ForecastModel.forecast([...first, ...second]), isNull);
    });

    test('flat air gives a flat, stable forecast', () {
      final m = ForecastModel.forecast(_series(_flat(10)))!;
      expect(m.projected, closeTo(10, 0.01));
      expect(m.trend, Trend.stable);
      expect(m.fellBack, isFalse);
      expect(m.spikesRemoved, 0);
      // Both errors are ~0, so there is nothing to judge confidence on.
      expect(m.confidence, ForecastConfidence.unknown);
    });

    test('a steady ramp is detected as rising with good confidence', () {
      final ramp = [for (var i = 0; i <= 120; i++) 10 + 0.5 * i]; // 10 -> 70
      final m = ForecastModel.forecast(_series(ramp))!;
      expect(m.trend, Trend.rising);
      expect(m.projected, greaterThan(m.lastValue + 5));
      expect(m.fellBack, isFalse);
      expect(m.improvement, isNotNull);
      expect(m.improvement!, greaterThan(0.5));
      expect(m.confidence, isNot(ForecastConfidence.low));
      expect(m.low, lessThanOrEqualTo(m.projected));
      expect(m.high, greaterThanOrEqualTo(m.projected));
    });

    test('a steady fall is detected as falling and never goes below zero', () {
      final fall = [for (var i = 0; i <= 120; i++) 40 - 0.3 * i]; // 40 -> 4
      final m = ForecastModel.forecast(_series(fall))!;
      expect(m.trend, Trend.falling);
      expect(m.path.every((v) => v >= 0), isTrue);
      expect(m.low, greaterThanOrEqualTo(0));
    });
  });

  group('spike filter', () {
    test('a single mid-series spike is removed and does not move the forecast',
        () {
      final values = _flat(10);
      values[60] = 80;
      final m = ForecastModel.forecast(_series(values))!;
      expect(m.spikesRemoved, 1);
      expect(m.projected, closeTo(10, 0.5));
      expect(m.trend, Trend.stable);
    });

    test('several separate spikes are all removed', () {
      final values = _flat(10);
      values[30] = 90;
      values[60] = 70;
      values[85] = 0;
      final m = ForecastModel.forecast(_series(values))!;
      expect(m.spikesRemoved, 3);
      expect(m.projected, closeTo(10, 0.5));
    });

    test('the newest readings are left untouched so a real rise is not delayed',
        () {
      final values = _flat(10);
      values[120] = 80; // newest reading
      final m = ForecastModel.forecast(_series(values))!;
      expect(m.spikesRemoved, 0);
      expect(m.lastValue, 80);
    });

    test('a sustained step change is kept, not treated as spikes', () {
      final values = [for (var i = 0; i <= 120; i++) i < 60 ? 10.0 : 40.0];
      final m = ForecastModel.forecast(_series(values))!;
      expect(m.spikesRemoved, 0);
      expect(m.lastValue, 40);
    });

    test('small sensor noise is not flagged as spikes', () {
      final values = [for (var i = 0; i <= 120; i++) 10 + (i.isEven ? 0.4 : -0.4)];
      final m = ForecastModel.forecast(_series(values))!;
      expect(m.spikesRemoved, 0);
    });
  });

  group('confidence and fallback', () {
    test('improvement is unknown when the air is too flat to judge', () {
      expect(forecastImprovement(0.0, 0.0), isNull);
      expect(forecastImprovement(0.01, 0.04), isNull);
      expect(forecastImprovement(null, 1.0), isNull);
      expect(forecastImprovement(1.0, null), isNull);
    });

    test('improvement is 1 - modelError / naiveError', () {
      expect(forecastImprovement(0.5, 1.0), closeTo(0.5, 1e-9));
      expect(forecastImprovement(1.2, 1.0), closeTo(-0.2, 1e-9));
    });

    test('falls back only when clearly worse than "nothing changes"', () {
      expect(shouldFallBack(null), isFalse);
      expect(shouldFallBack(0.3), isFalse);
      expect(shouldFallBack(0.0), isFalse);
      expect(shouldFallBack(-0.04), isFalse);
      expect(shouldFallBack(-0.06), isTrue);
      expect(shouldFallBack(-1.0), isTrue);
    });

    test('confidence tiers', () {
      expect(confidenceFor(null, 30), ForecastConfidence.unknown);
      expect(confidenceFor(-0.3, 30), ForecastConfidence.low);
      expect(confidenceFor(0.05, 30), ForecastConfidence.low);
      expect(confidenceFor(0.15, 30), ForecastConfidence.medium);
      expect(confidenceFor(0.40, 30), ForecastConfidence.high);
    });

    test('a short test window can never earn high confidence', () {
      expect(confidenceFor(0.80, 10), ForecastConfidence.medium);
      expect(confidenceFor(0.80, 19), ForecastConfidence.medium);
      expect(confidenceFor(0.80, 20), ForecastConfidence.high);
    });
  });

  group('early warning', () {
    test('warns about High with the minutes until it is reached', () {
      final m = _modelWithPath(
          [10, 12, 15, 20, 26, 30, 34, 36, 38, 40]); // first >= 35 at index 7
      final a = forecastAlertFor(m, 10)!;
      expect(a.target, Level.high);
      expect(a.minutes, 4); // (7 + 1) steps * 30 s = 4 min
    });

    test('warns about Moderate when only Moderate is reached', () {
      final m = _modelWithPath(
          [10, 10.5, 11, 11.5, 12, 12.5, 13, 13, 13, 13]); // first >= 12 at 4
      final a = forecastAlertFor(m, 10)!;
      expect(a.target, Level.moderate);
      expect(a.minutes, 3); // ceil(5 * 30 s) = 3 min
    });

    test('no warning when no higher category is expected', () {
      final m = _modelWithPath(List<double>.filled(10, 10));
      expect(forecastAlertFor(m, 10), isNull);
    });

    test('no warning when already High', () {
      final m = _modelWithPath(List<double>.filled(10, 40));
      expect(forecastAlertFor(m, 40), isNull);
    });

    test('warns about High from Moderate but not about Moderate again', () {
      final m = _modelWithPath([20, 22, 25, 28, 31, 33, 35, 36, 37, 38]);
      final a = forecastAlertFor(m, 20)!;
      expect(a.target, Level.high);
    });
  });
}
