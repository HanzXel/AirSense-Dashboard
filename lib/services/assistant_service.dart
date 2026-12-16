import 'dart:convert';

import 'package:http/http.dart' as http;

import '../analysis.dart';
import '../config.dart';
import '../forecast_model.dart';
import '../models/reading.dart';

/// Thrown when the assistant service cannot give an answer.
class AssistantException implements Exception {
  const AssistantException(this.message);
  final String message;
  @override
  String toString() => 'AssistantException: $message';
}

/// One earlier message sent along so follow-up questions make sense.
class ChatTurn {
  const ChatTurn(this.role, this.text);

  /// 'user' or 'assistant'.
  final String role;
  final String text;

  Map<String, dynamic> toJson() => {'role': role, 'text': text};
}

/// What the dashboard is showing right now. Sent with every question so the
/// assistant answers from the live readings instead of guessing, and also used
/// to write the offline fallback answer.
///
/// Only values the dashboard itself treats as real are included: readings from
/// a sensor that is marked unavailable are left out, never sent as zeros.
class AssistantSnapshot {
  const AssistantSnapshot({
    this.demoMode = false,
    this.deviceId,
    this.hasReading = false,
    this.connection = 'waiting',
    this.readingAgeSeconds,
    this.pm25,
    this.pm25Available = true,
    this.temperature,
    this.humidity,
    this.gasRaw,
    this.gasAvailable = true,
    this.category,
    this.forecastPm25,
    this.forecastLow,
    this.forecastHigh,
    this.trend,
    this.forecastSource,
    this.confidence,
    this.fellBack = false,
    this.spikesRemoved = 0,
    this.earlyWarningTarget,
    this.earlyWarningMinutes,
  });

  final bool demoMode;
  final String? deviceId;
  final bool hasReading;

  /// 'live', 'waiting' or 'disconnected'.
  final String connection;
  final int? readingAgeSeconds;

  final double? pm25;
  final bool pm25Available;
  final double? temperature;
  final double? humidity;
  final int? gasRaw;
  final bool gasAvailable;

  /// 'low', 'moderate' or 'high' (prototype PM2.5 category), if PM2.5 is real.
  final String? category;

  final double? forecastPm25;
  final double? forecastLow;
  final double? forecastHigh;

  /// 'rising', 'stable' or 'falling'.
  final String? trend;

  /// 'model' (adaptive forecast) or 'simple' (straight-line estimate).
  final String? forecastSource;

  /// 'unknown', 'low', 'medium' or 'high' (adaptive model only).
  final String? confidence;
  final bool fellBack;
  final int spikesRemoved;

  /// 'moderate' or 'high', and in how many minutes.
  final String? earlyWarningTarget;
  final int? earlyWarningMinutes;

  factory AssistantSnapshot.from({
    required bool demoMode,
    String? deviceId,
    required Reading? reading,
    required Conn conn,
    required Level? level,
    required ModelForecast? model,
    required Forecast? forecast,
    required ForecastAlert? earlyWarning,
    DateTime? now,
  }) {
    final r = reading;
    final pmReal = r != null && r.pm25Available && r.pm25 != null;
    final gasReal = r != null && r.mq135Available && r.mq135Raw != null;
    return AssistantSnapshot(
      demoMode: demoMode,
      deviceId: deviceId,
      hasReading: r != null,
      connection: conn.name,
      readingAgeSeconds:
          r == null ? null : (now ?? DateTime.now()).difference(r.time).inSeconds,
      pm25: pmReal ? r.pm25 : null,
      pm25Available: r?.pm25Available ?? true,
      temperature: r?.temperature,
      humidity: r?.humidity,
      gasRaw: gasReal ? r.mq135Raw : null,
      gasAvailable: r?.mq135Available ?? true,
      category: pmReal ? level?.name : null,
      forecastPm25: forecast?.projected,
      forecastLow: model?.low,
      forecastHigh: model?.high,
      trend: forecast?.trend.name,
      forecastSource: model != null
          ? 'model'
          : forecast != null
              ? 'simple'
              : null,
      confidence: model?.confidence.name,
      fellBack: model?.fellBack ?? false,
      spikesRemoved: model?.spikesRemoved ?? 0,
      earlyWarningTarget: earlyWarning?.target.name,
      earlyWarningMinutes: earlyWarning?.minutes,
    );
  }

  static double _r1(double v) => (v * 10).roundToDouble() / 10;

  /// Only non-null values are sent. Field names are mirrored (and checked) by
  /// `functions/index.js`.
  Map<String, dynamic> toJson() => {
        'demoMode': demoMode,
        'hasReading': hasReading,
        'connection': connection,
        'pm25Available': pm25Available,
        'gasAvailable': gasAvailable,
        'fellBack': fellBack,
        'spikesRemoved': spikesRemoved,
        if (deviceId != null) 'deviceId': deviceId,
        if (readingAgeSeconds != null) 'readingAgeSeconds': readingAgeSeconds,
        if (pm25 != null) 'pm25': _r1(pm25!),
        if (temperature != null) 'temperature': _r1(temperature!),
        if (humidity != null) 'humidity': _r1(humidity!),
        if (gasRaw != null) 'gasRaw': gasRaw,
        if (category != null) 'category': category,
        if (forecastPm25 != null) 'forecastPm25': _r1(forecastPm25!),
        if (forecastLow != null) 'forecastLow': _r1(forecastLow!),
        if (forecastHigh != null) 'forecastHigh': _r1(forecastHigh!),
        if (trend != null) 'trend': trend,
        if (forecastSource != null) 'forecastSource': forecastSource,
        if (confidence != null) 'confidence': confidence,
        if (earlyWarningTarget != null) 'earlyWarningTarget': earlyWarningTarget,
        if (earlyWarningMinutes != null)
          'earlyWarningMinutes': earlyWarningMinutes,
      };

  String _f1(double v) => v.toStringAsFixed(1);

  /// Plain-language summary built only from the values above. Used when the
  /// AI service cannot be reached, so the answer is still correct.
  String describe() {
    final b = StringBuffer();
    if (demoMode) {
      b.write('This is simulated demo data, not real sensor readings. ');
    }
    if (!hasReading) {
      b.write('No reading has arrived yet, so there is nothing to explain.');
      return b.toString();
    }
    if (connection == 'disconnected') {
      b.write('The device looks disconnected, so these are the last values '
          'received. ');
    }

    final parts = <String>[];
    if (pm25 != null) {
      parts.add('PM2.5 is ${_f1(pm25!)} µg/m³'
          '${category == null ? '' : ' ($category on the prototype scale)'}');
    } else {
      parts.add(pm25Available
          ? 'PM2.5 has no value right now'
          : 'PM2.5 is not available (that sensor is not connected, so a zero '
              'would not mean clean air)');
    }
    if (temperature != null) parts.add('temperature is ${_f1(temperature!)} °C');
    if (humidity != null) {
      parts.add('humidity is ${humidity!.toStringAsFixed(0)}%');
    }
    if (gasRaw != null) {
      parts.add('the gas sensor reads $gasRaw raw (a relative value, not a '
          'CO₂ measurement)');
    } else if (!gasAvailable) {
      parts.add('the gas sensor is not available');
    }
    b.write('${parts.join('; ')}. ');

    if (forecastPm25 != null) {
      final src = forecastSource == 'model'
          ? 'The adaptive model'
          : 'A simple straight-line estimate';
      b.write('$src expects PM2.5 around ${_f1(forecastPm25!)} µg/m³ in about '
          '5 minutes');
      if (trend != null) b.write(' (trend: $trend)');
      b.write('. ');
      if (fellBack) {
        b.write('The model was not beating "nothing changes" on recent data, '
            'so that value is just the latest reading held steady. ');
      } else if (confidence == 'low') {
        b.write('Treat that forecast as low confidence. ');
      }
    }
    if (earlyWarningTarget != null && earlyWarningMinutes != null) {
      b.write('Early warning: PM2.5 may reach $earlyWarningTarget in about '
          '$earlyWarningMinutes min. ');
    }
    b.write('Categories are prototype thresholds, not an official AQI.');
    return b.toString();
  }
}

/// Talks to the `askAirSense` Cloud Function. The API key lives only on the
/// server, never in this web app.
class AssistantService {
  const AssistantService([this.endpoint = AppConfig.assistantEndpoint]);

  /// Absolute URL, or a path on the same site such as `/api/ask`.
  final String endpoint;

  bool get configured => endpoint.isNotEmpty;

  Future<String> ask({
    required String question,
    required List<ChatTurn> history,
    required AssistantSnapshot snapshot,
  }) async {
    if (!configured) throw const AssistantException('not configured');
    final uri = Uri.base.resolve(endpoint);
    final http.Response res;
    try {
      res = await http
          .post(
            uri,
            headers: const {'content-type': 'application/json'},
            body: jsonEncode({
              'question': question,
              'history': [for (final t in history) t.toJson()],
              'context': snapshot.toJson(),
            }),
          )
          .timeout(const Duration(seconds: 25));
    } catch (e) {
      throw AssistantException('request failed: $e');
    }
    if (res.statusCode != 200) {
      throw AssistantException('HTTP ${res.statusCode}');
    }
    final Object? data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      // e.g. a dev server answering with an HTML page instead of the API.
      throw const AssistantException('unexpected response');
    }
    final answer = data is Map ? data['answer'] : null;
    if (answer is! String || answer.trim().isEmpty) {
      throw const AssistantException('empty answer');
    }
    return answer.trim();
  }
}
