import 'config.dart';
import 'services/assistant_service.dart';

/// How the mascot looks. Picked from the most important thing happening.
enum MascotMood { happy, neutral, worried, alert, sleepy }

/// One thing the mascot can say. [id] names the situation (not the numbers),
/// so the widget can tell when the situation itself has changed.
class MascotTip {
  const MascotTip(this.id, this.text);
  final String id;
  final String text;
}

/// The mascot's mood plus its tips, most important first.
class MascotAdvice {
  const MascotAdvice(this.mood, this.tips);

  /// Mood of the headline (the first tip).
  final MascotMood mood;

  /// Never empty. `tips.first` is the headline.
  final List<MascotTip> tips;

  String get headlineId => tips.first.id;
}

String _f1(double v) => v.toStringAsFixed(1);

/// Turns what the dashboard is showing into short, friendly messages.
///
/// This is plain rules over the live values, with no AI model and no network.
/// It follows the same honesty rules as the rest of the dashboard: a sensor
/// that is unavailable is never treated as zero, gas is a relative value, the
/// categories are prototype thresholds, and the forecast is an estimate.
MascotAdvice mascotAdviceFor(AssistantSnapshot s) {
  final tips = <MascotTip>[];
  void add(String id, String text) => tips.add(MascotTip(id, text));
  void addDemo() => add('demo',
      'You’re looking at simulated demo data, not real sensor readings.');

  // --- No usable data: say so and stop. -----------------------------------
  if (!s.hasReading) {
    add('waiting',
        'Waiting for the first reading from your device. I’ll have something to say as soon as data arrives.');
    if (s.demoMode) addDemo();
    return MascotAdvice(MascotMood.sleepy, tips);
  }
  if (s.connection == 'disconnected') {
    add('disconnected',
        'I haven’t heard from the device for a while, so I can’t tell what the air is like right now. Check its power and Wi-Fi.');
    if (s.demoMode) addDemo();
    return MascotAdvice(MascotMood.sleepy, tips);
  }

  // --- Headline: the most important thing right now. ----------------------
  var mood = MascotMood.neutral;
  final pm = s.pm25;
  if (pm == null) {
    add(
        'no-pm',
        s.pm25Available
            ? 'PM2.5 has no value right now, so I can’t judge the air yet.'
            : 'The PM2.5 sensor isn’t connected, so I can’t judge particle levels. A zero here would not mean clean air.');
  } else {
    final cat = s.category;
    final catMood = switch (cat) {
      'high' => MascotMood.alert,
      'moderate' => MascotMood.worried,
      'low' => MascotMood.happy,
      _ => MascotMood.neutral,
    };
    final catText = switch (cat) {
      'high' =>
        'PM2.5 is ${_f1(pm)} µg/m³, which is High on this prototype’s scale. Consider limiting time near the source.',
      'moderate' =>
        'PM2.5 is ${_f1(pm)} µg/m³, Moderate on the prototype scale. Worth keeping an eye on.',
      'low' =>
        'Air looks good! PM2.5 is ${_f1(pm)} µg/m³, Low on the prototype scale.',
      _ => 'PM2.5 is ${_f1(pm)} µg/m³.',
    };
    final warn = s.earlyWarningTarget;
    final mins = s.earlyWarningMinutes;
    if (warn != null && mins != null) {
      final high = warn == 'high';
      mood = high ? MascotMood.alert : MascotMood.worried;
      add(
          high ? 'warn-high' : 'warn-moderate',
          'Heads-up: PM2.5 may reach ${high ? 'High' : 'Moderate'} in about $mins min. It’s ${_f1(pm)} µg/m³ right now.');
      add('category-${cat ?? 'unknown'}', catText);
    } else {
      mood = catMood;
      add('category-${cat ?? 'unknown'}', catText);
    }
  }

  // --- Extra tips. ---------------------------------------------------------
  if (s.demoMode) addDemo();

  final fc = s.forecastPm25;
  if (pm != null && fc != null) {
    if (s.fellBack) {
      add('forecast-held',
          'I can’t beat “nothing changes” on recent data right now, so I’m assuming PM2.5 stays near ${_f1(fc)} µg/m³.');
    } else {
      final lead = switch (s.trend) {
        'rising' => 'PM2.5 looks to be rising.',
        'falling' => 'PM2.5 looks to be falling.',
        _ => 'PM2.5 looks steady.',
      };
      final low = s.forecastLow;
      final high = s.forecastHigh;
      final range = (s.forecastSource == 'model' && low != null && high != null)
          ? ' (likely ${_f1(low)}–${_f1(high)})'
          : '';
      final basis = s.forecastSource == 'simple'
          ? ' That’s only a simple straight-line estimate.'
          : switch (s.confidence) {
              'low' => ' I’m not very sure about this one.',
              'high' => ' I’m fairly confident about this.',
              _ => '',
            };
      add('forecast',
          '$lead In about ${AppConfig.forecastMinutes.round()} minutes I expect around ${_f1(fc)} µg/m³$range.$basis');
    }
  }

  if (pm != null && s.spikesRemoved > 0) {
    final n = s.spikesRemoved;
    add('spikes',
        'I smoothed out $n odd sensor spike${n == 1 ? '' : 's'} so ${n == 1 ? 'it' : 'they'} wouldn’t throw off the forecast.');
  }

  final h = s.humidity;
  if (h != null) {
    if (h >= 70) {
      add('humid',
          'Humidity is ${h.toStringAsFixed(0)}%. Very humid air can make dust sensors read a little high, so take PM2.5 with a grain of salt.');
    } else if (h <= 30) {
      add('dry',
          'Humidity is ${h.toStringAsFixed(0)}%, which is fairly dry.');
    }
  }

  final t = s.temperature;
  if (t != null && t >= 33) {
    add('hot', 'It’s warm at ${_f1(t)} °C. Keep some water nearby!');
  }

  if (s.gasRaw != null) {
    add('gas',
        'The gas sensor reads ${s.gasRaw}. That’s a relative value: good for spotting changes, not for naming a gas or measuring CO₂.');
  }

  add('disclaimer',
      'Quick reminder: the categories and forecasts here are prototype estimates, not an official AQI or health advice.');

  return MascotAdvice(mood, tips);
}
