import 'dart:async';
import 'dart:math';

import 'package:firebase_database/firebase_database.dart';

import '../config.dart';
import '../models/reading.dart';

/// Where readings come from. The UI only talks to this interface.
abstract class DataSource {
  Stream<Reading?> get latest;

  /// Readings from the last [range], oldest first.
  Stream<List<Reading>> history(Duration range);
  void dispose();
}

// ---------------------------------------------------------------------------
// Firebase Realtime Database
// ---------------------------------------------------------------------------
class FirebaseSource implements DataSource {
  FirebaseSource(this.stationPath);
  final String stationPath;

  @override
  Stream<Reading?> get latest {
    final ref = FirebaseDatabase.instance.ref('$stationPath/latest');
    return ref.onValue.map((event) {
      final v = event.snapshot.value;
      return v is Map ? Reading.fromMap(v) : null;
    });
  }

  @override
  Stream<List<Reading>> history(Duration range) {
    // Needs ".indexOn": ["timestamp"] on the history node (see README).
    // The query compares against epoch MILLISECONDS, so the ESP32 should
    // write `timestamp` in milliseconds.
    final cutoff = DateTime.now().subtract(range).millisecondsSinceEpoch;
    final query = FirebaseDatabase.instance
        .ref('$stationPath/history')
        .orderByChild('timestamp')
        .startAt(cutoff)
        .limitToLast(AppConfig.historyMaxRecords);
    return query.onValue.map((event) {
      final list = <Reading>[];
      for (final child in event.snapshot.children) {
        final v = child.value;
        if (v is Map) {
          final r = Reading.fromMap(v);
          if (r != null) list.add(r);
        }
      }
      list.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      return list;
    });
  }

  @override
  void dispose() {}
}

// ---------------------------------------------------------------------------
// Demo / simulation (no hardware or Wi-Fi needed)
// ---------------------------------------------------------------------------
enum Scenario { good, moderate, poor }

class DemoSource implements DataSource {
  DemoSource() {
    _seed();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _emit());
  }

  final _rng = Random();
  final _hist = <Reading>[];
  final _latestCtrl = StreamController<Reading?>.broadcast();
  final _histCtrl = StreamController<void>.broadcast();
  late final Timer _timer;

  Scenario _scenario = Scenario.good;
  bool _offline = false;
  double _bias = 0; // only used while seeding the 24 h demo history
  double _pm = 8, _temp = 27.5, _hum = 70, _gas = 1200;

  Scenario get scenario => _scenario;
  bool get offline => _offline;

  void setScenario(Scenario s) => _scenario = s;

  /// Stops emitting so the Live -> Waiting -> Disconnected states can be shown.
  void setOffline(bool v) => _offline = v;

  double get _pmTarget {
    final base = switch (_scenario) {
      Scenario.good => 8.0,
      Scenario.moderate => 22.0,
      Scenario.poor => 55.0,
    };
    return base + _bias;
  }

  double get _gasTarget {
    final base = switch (_scenario) {
      Scenario.good => 1200.0,
      Scenario.moderate => 2100.0,
      Scenario.poor => 3100.0,
    };
    return base + _bias * 40;
  }

  Reading _next(int ts) {
    _pm += (_pmTarget - _pm) * 0.08 + (_rng.nextDouble() - .5) * 2;
    _pm = _pm.clamp(1.0, 150.0).toDouble();
    _temp = (_temp + (_rng.nextDouble() - .5) * 0.2).clamp(24.0, 32.0).toDouble();
    _hum = (_hum + (_rng.nextDouble() - .5) * 0.6).clamp(55.0, 85.0).toDouble();
    _gas += (_gasTarget - _gas) * 0.06 + (_rng.nextDouble() - .5) * 40;
    _gas = _gas.clamp(300.0, 4000.0).toDouble();
    return Reading(
      pm25: double.parse(_pm.toStringAsFixed(1)),
      temperature: double.parse(_temp.toStringAsFixed(1)),
      humidity: double.parse(_hum.toStringAsFixed(1)),
      mq135Raw: _gas.round(),
      timestamp: ts,
    );
  }

  /// 24 h of history (one reading per minute, with two gentle pollution
  /// "rush hour" bumps) followed by the last few minutes at 3 s resolution.
  void _seed() {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (var m = 1440; m > 6; m--) {
      final ts = now - m * 60000;
      final hours = ts / 3600000.0;
      _bias = 16 * max(0.0, sin(hours / 24 * 2 * pi * 2));
      _hist.add(_next(ts));
    }
    _bias = 0;
    for (var i = 119; i >= 0; i--) {
      _hist.add(_next(now - i * 3000));
    }
  }

  void _emit() {
    if (_offline) return;
    final r = _next(DateTime.now().millisecondsSinceEpoch);
    _hist.add(r);
    if (_hist.length > AppConfig.historyMaxRecords) _hist.removeAt(0);
    _latestCtrl.add(r);
    _histCtrl.add(null);
  }

  @override
  Stream<Reading?> get latest async* {
    yield _hist.last;
    yield* _latestCtrl.stream;
  }

  @override
  Stream<List<Reading>> history(Duration range) async* {
    List<Reading> slice() {
      final cutoff = DateTime.now().subtract(range).millisecondsSinceEpoch;
      return _hist.where((r) => r.timestamp >= cutoff).toList();
    }

    yield slice();
    yield* _histCtrl.stream.map((_) => slice());
  }

  @override
  void dispose() {
    _timer.cancel();
    _latestCtrl.close();
    _histCtrl.close();
  }
}
