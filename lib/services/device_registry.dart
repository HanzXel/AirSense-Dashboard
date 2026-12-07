import 'dart:math';

import 'package:firebase_database/firebase_database.dart';

import '../config.dart';

enum DeviceState { live, waiting, offline }

/// One ESP32 listed in the Firebase device registry (`devices/<id>`).
class DeviceInfo {
  const DeviceInfo({required this.id, required this.name, this.lastSeen});

  /// Key under `stations/` where this device writes its readings.
  final String id;

  /// Friendly name shown in the picker (falls back to [id]).
  final String name;

  /// Epoch milliseconds of the device's last upload, or null if unknown.
  final int? lastSeen;

  int? ageSeconds(DateTime now) {
    final seen = lastSeen;
    if (seen == null) return null;
    return max(0, (now.millisecondsSinceEpoch - seen) ~/ 1000);
  }

  /// Same thresholds as the header's connection indicator.
  DeviceState state(DateTime now) {
    final age = ageSeconds(now);
    if (age == null) return DeviceState.offline;
    if (age <= AppConfig.liveSeconds) return DeviceState.live;
    if (age <= AppConfig.disconnectedSeconds) return DeviceState.waiting;
    return DeviceState.offline;
  }
}

int? _toInt(dynamic v) {
  if (v is num) return v.isFinite ? v.toInt() : null;
  if (v is String) {
    final n = num.tryParse(v);
    return (n != null && n.isFinite) ? n.toInt() : null;
  }
  return null;
}

/// Streams the device registry. The registry is tiny (one small record per
/// ESP32), so it is cheap to keep open, unlike scanning `stations/` itself,
/// which would download every device's history.
Stream<List<DeviceInfo>> watchDevices() {
  final ref = FirebaseDatabase.instance.ref(AppConfig.devicesPath);
  return ref.onValue.map((event) {
    final list = <DeviceInfo>[];
    for (final child in event.snapshot.children) {
      final id = child.key;
      final v = child.value;
      if (id == null || v is! Map) continue;
      var seen = _toInt(v['lastSeen']);
      // Accept seconds as well as milliseconds (same rule as Reading).
      if (seen != null && seen < 100000000000) seen *= 1000;
      final rawName = v['name'];
      final name = (rawName is String && rawName.trim().isNotEmpty)
          ? rawName.trim()
          : id;
      list.add(DeviceInfo(id: id, name: name, lastSeen: seen));
    }
    // Keeps a single-device setup working before the ESP32 writes to
    // `devices/` (it just shows as having no data yet).
    if (!list.any((d) => d.id == AppConfig.defaultStationId)) {
      list.add(const DeviceInfo(
          id: AppConfig.defaultStationId, name: 'AirSense station 01'));
    }
    list.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  });
}
