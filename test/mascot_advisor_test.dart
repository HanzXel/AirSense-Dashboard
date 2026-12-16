import 'package:flutter_test/flutter_test.dart';

import 'package:airsense_dashboard/mascot_advisor.dart';
import 'package:airsense_dashboard/services/assistant_service.dart';

/// A connected device with a real PM2.5 reading, plus whatever [extra] changes.
AssistantSnapshot _live({
  double? pm25 = 8.0,
  String? category = 'low',
  String connection = 'live',
  bool pm25Available = true,
  double? humidity,
  double? temperature,
  int? gasRaw,
  double? forecastPm25,
  double? forecastLow,
  double? forecastHigh,
  String? trend,
  String? forecastSource,
  String? confidence,
  bool fellBack = false,
  int spikesRemoved = 0,
  String? earlyWarningTarget,
  int? earlyWarningMinutes,
  bool demoMode = false,
}) =>
    AssistantSnapshot(
      demoMode: demoMode,
      hasReading: true,
      connection: connection,
      pm25: pm25,
      pm25Available: pm25Available,
      humidity: humidity,
      temperature: temperature,
      gasRaw: gasRaw,
      category: category,
      forecastPm25: forecastPm25,
      forecastLow: forecastLow,
      forecastHigh: forecastHigh,
      trend: trend,
      forecastSource: forecastSource,
      confidence: confidence,
      fellBack: fellBack,
      spikesRemoved: spikesRemoved,
      earlyWarningTarget: earlyWarningTarget,
      earlyWarningMinutes: earlyWarningMinutes,
    );

MascotTip? _tip(MascotAdvice a, String id) {
  for (final t in a.tips) {
    if (t.id == id) return t;
  }
  return null;
}

void main() {
  group('no usable data: the mascot sleeps instead of guessing', () {
    test('no reading yet', () {
      final a = mascotAdviceFor(const AssistantSnapshot());
      expect(a.mood, MascotMood.sleepy);
      expect(a.headlineId, 'waiting');
    });

    test('device disconnected', () {
      final a = mascotAdviceFor(_live(connection: 'disconnected'));
      expect(a.mood, MascotMood.sleepy);
      expect(a.headlineId, 'disconnected');
      // It must not comment on air quality from stale values.
      expect(_tip(a, 'forecast'), isNull);
      expect(a.tips.any((t) => t.id.startsWith('category-')), isFalse);
    });

    test('demo mode is called out even with no data', () {
      final a = mascotAdviceFor(const AssistantSnapshot(demoMode: true));
      expect(_tip(a, 'demo'), isNotNull);
    });
  });

  group('mood follows the prototype PM2.5 category', () {
    test('low is happy', () {
      final a = mascotAdviceFor(_live(pm25: 5.0, category: 'low'));
      expect(a.mood, MascotMood.happy);
      expect(a.headlineId, 'category-low');
      expect(a.tips.first.text, contains('5.0'));
    });

    test('moderate is worried', () {
      final a = mascotAdviceFor(_live(pm25: 20.0, category: 'moderate'));
      expect(a.mood, MascotMood.worried);
      expect(a.headlineId, 'category-moderate');
    });

    test('high is alert', () {
      final a = mascotAdviceFor(_live(pm25: 50.0, category: 'high'));
      expect(a.mood, MascotMood.alert);
      expect(a.headlineId, 'category-high');
    });
  });

  group('missing PM2.5 is never treated as clean air', () {
    test('sensor not connected', () {
      final a = mascotAdviceFor(
          _live(pm25: null, category: null, pm25Available: false));
      expect(a.mood, isNot(MascotMood.happy));
      expect(a.headlineId, 'no-pm');
      expect(a.tips.first.text, contains('zero'));
    });

    test('sensor connected but no value right now', () {
      final a = mascotAdviceFor(_live(pm25: null, category: null));
      expect(a.mood, isNot(MascotMood.happy));
      expect(a.headlineId, 'no-pm');
    });
  });

  group('early warning', () {
    test('leads with a heads-up and takes the warning mood', () {
      final a = mascotAdviceFor(_live(
        pm25: 20.0,
        category: 'moderate',
        earlyWarningTarget: 'high',
        earlyWarningMinutes: 4,
      ));
      expect(a.mood, MascotMood.alert);
      expect(a.headlineId, 'warn-high');
      expect(a.tips.first.text, contains('about 4 min'));
      // The current category is still given, right after the warning.
      expect(a.tips[1].id, 'category-moderate');
    });

    test('a Moderate warning is worried, not alert', () {
      final a = mascotAdviceFor(_live(
        pm25: 9.0,
        category: 'low',
        earlyWarningTarget: 'moderate',
        earlyWarningMinutes: 3,
      ));
      expect(a.mood, MascotMood.worried);
      expect(a.headlineId, 'warn-moderate');
    });
  });

  group('forecast tips stay honest about confidence', () {
    test('low confidence is hedged and shows the range', () {
      final a = mascotAdviceFor(_live(
        forecastPm25: 9.0,
        forecastLow: 7.0,
        forecastHigh: 11.0,
        trend: 'rising',
        forecastSource: 'model',
        confidence: 'low',
      ));
      final t = _tip(a, 'forecast')!;
      expect(t.text, contains('rising'));
      expect(t.text, contains('7.0'));
      expect(t.text, contains('11.0'));
      expect(t.text, contains('not very sure'));
    });

    test('a simple straight-line estimate says so and shows no range', () {
      final a = mascotAdviceFor(_live(
        forecastPm25: 9.0,
        forecastLow: 7.0,
        forecastHigh: 11.0,
        trend: 'stable',
        forecastSource: 'simple',
      ));
      final t = _tip(a, 'forecast')!;
      expect(t.text, contains('simple straight-line'));
      expect(t.text, isNot(contains('likely')));
    });

    test('a held forecast does not claim a trend', () {
      final a = mascotAdviceFor(_live(
        forecastPm25: 8.0,
        trend: 'stable',
        forecastSource: 'model',
        confidence: 'low',
        fellBack: true,
      ));
      expect(_tip(a, 'forecast-held'), isNotNull);
      expect(_tip(a, 'forecast'), isNull);
    });
  });

  group('other tips', () {
    test('gas is described as a relative value', () {
      final a = mascotAdviceFor(_live(gasRaw: 1500));
      final t = _tip(a, 'gas')!;
      expect(t.text, contains('relative'));
      expect(t.text, contains('1500'));
    });

    test('no gas tip when the gas sensor has no value', () {
      expect(_tip(mascotAdviceFor(_live()), 'gas'), isNull);
    });

    test('humidity and heat tips only appear at the extremes', () {
      expect(_tip(mascotAdviceFor(_live(humidity: 50, temperature: 28)), 'humid'),
          isNull);
      expect(_tip(mascotAdviceFor(_live(humidity: 80)), 'humid'), isNotNull);
      expect(_tip(mascotAdviceFor(_live(humidity: 20)), 'dry'), isNotNull);
      expect(_tip(mascotAdviceFor(_live(temperature: 35)), 'hot'), isNotNull);
    });

    test('spike smoothing is mentioned with correct plurals', () {
      expect(
          _tip(mascotAdviceFor(_live(spikesRemoved: 1)), 'spikes')!.text,
          contains('1 odd sensor spike '));
      expect(
          _tip(mascotAdviceFor(_live(spikesRemoved: 3)), 'spikes')!.text,
          contains('3 odd sensor spikes'));
    });

    test('demo data is flagged', () {
      expect(_tip(mascotAdviceFor(_live(demoMode: true)), 'demo'), isNotNull);
      expect(_tip(mascotAdviceFor(_live()), 'demo'), isNull);
    });
  });

  test('a live reading always ends with the prototype disclaimer', () {
    final a = mascotAdviceFor(_live());
    expect(a.tips, isNotEmpty);
    expect(a.tips.last.id, 'disclaimer');
    expect(a.tips.last.text, contains('not an official AQI'));
  });
}
