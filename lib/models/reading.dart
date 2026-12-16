/// One sensor reading. Any field can be null (e.g. the DHT sensor failed).
class Reading {
  const Reading({
    this.pm25,
    this.temperature,
    this.humidity,
    this.mq135Raw,
    this.pm25Available = true,
    this.mq135Available = true,
    required this.timestamp,
  });

  final double? pm25;
  final double? temperature;
  final double? humidity;
  final int? mq135Raw;
  /// False when firmware is sending a placeholder because the sensor is absent.
  final bool pm25Available;
  final bool mq135Available;

  /// Milliseconds since the Unix epoch.
  final int timestamp;

  DateTime get time => DateTime.fromMillisecondsSinceEpoch(timestamp);

  static num? _num(dynamic v) {
    if (v is num) return v.isNaN ? null : v;
    if (v is String) return num.tryParse(v);
    return null;
  }

  /// Parses a Firebase map. Returns null if there is no usable timestamp.
  static Reading? fromMap(Map<dynamic, dynamic> m) {
    final ts = _num(m['timestamp']);
    if (ts == null) return null;
    var ms = ts.toInt();
    // Accept seconds as well as milliseconds.
    if (ms < 100000000000) ms *= 1000;
    return Reading(
      pm25: _num(m['pm25'])?.toDouble(),
      temperature: _num(m['temperature'])?.toDouble(),
      humidity: _num(m['humidity'])?.toDouble(),
      mq135Raw: _num(m['mq135_raw'])?.toInt(),
      pm25Available: m['pm25_available'] != false,
      mq135Available: m['mq135_available'] != false,
      timestamp: ms,
    );
  }
}
