import 'package:flutter/material.dart';

import 'animated_press.dart';
import 'config.dart';
import 'services/device_registry.dart';
import 'theme.dart';
import 'widgets.dart' show cardDecoration;

Color _stateColor(DeviceState s, Palette p) => switch (s) {
      DeviceState.live => AppColors.good,
      DeviceState.waiting => AppColors.moderate,
      DeviceState.offline => p.muted,
    };

String _stateLabel(DeviceState s) => switch (s) {
      DeviceState.live => 'Live',
      DeviceState.waiting => 'Waiting',
      DeviceState.offline => 'Offline',
    };

String _ago(int? seconds) {
  if (seconds == null) return 'no data yet';
  if (seconds < 60) return '${seconds}s ago';
  if (seconds < 3600) return '${seconds ~/ 60} min ago';
  if (seconds < 86400) return '${seconds ~/ 3600} h ago';
  return '${seconds ~/ 86400} d ago';
}

/// "AirSense station 01" -> "station 01": the header only needs the short
/// form (the full name stays in the tooltip and the dropdown).
String _shortName(String name) =>
    name.replaceFirst(RegExp(r'^airsense\s+', caseSensitive: false), '');

class _StatusDot extends StatelessWidget {
  const _StatusDot(this.color, {this.glow = false});
  final Color color;
  final bool glow;

  @override
  Widget build(BuildContext context) => Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          boxShadow: glow
              ? [BoxShadow(color: color.withValues(alpha: 0.7), blurRadius: 8)]
              : null,
        ),
      );
}

/// Full-width "scan" screen shown in Live mode until a device is selected.
/// It is rebuilt every second by the dashboard, so "last seen" stays fresh.
class DevicePickerPanel extends StatelessWidget {
  const DevicePickerPanel({
    super.key,
    required this.devices,
    required this.loaded,
    required this.onSelect,
    this.error,
    this.compact = false,
  });

  final List<DeviceInfo> devices;
  final bool loaded; // first registry snapshot received
  final Object? error;
  final ValueChanged<String> onSelect;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final now = DateTime.now();
    final anyOnline = devices.any((d) => d.state(now) != DeviceState.offline);
    final searching = error == null && (!loaded || !anyOnline);

    final title = error != null
        ? 'Could not scan for devices'
        : !loaded
            ? 'Scanning for AirSense devices…'
            : anyOnline
                ? 'Select a device to connect'
                : 'Waiting for a device to come online…';

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Container(
          padding: EdgeInsets.all(compact ? 16 : 24),
          decoration: cardDecoration(p, deep: true),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                if (searching)
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2.5, color: AppColors.violet),
                  )
                else
                  const Icon(Icons.sensors, color: AppColors.violet),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(title,
                      style: TextStyle(
                          fontSize: AppType.title(compact),
                          fontWeight: FontWeight.w700)),
                ),
              ]),
              const SizedBox(height: 6),
              Text(
                error != null
                    ? '$error'
                    : 'Turn on your ESP32. It appears here as soon as it '
                        'connects to Wi-Fi and starts sending data.',
                style: TextStyle(color: p.muted, fontSize: AppType.body),
              ),
              const SizedBox(height: 16),
              for (final d in devices)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AnimatedPress(
                    child: _DeviceTile(
                      device: d,
                      now: now,
                      p: p,
                      onTap: () => onSelect(d.id),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({
    required this.device,
    required this.now,
    required this.p,
    required this.onTap,
  });
  final DeviceInfo device;
  final DateTime now;
  final Palette p;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = device.state(now);
    final color = _stateColor(s, p);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: p.dark
                ? Colors.white.withValues(alpha: 0.04)
                : Colors.black.withValues(alpha: 0.03),
            border: Border.all(
              color: s == DeviceState.live
                  ? AppColors.good.withValues(alpha: 0.55)
                  : AppColors.violet.withValues(alpha: 0.25),
            ),
          ),
          child: Row(children: [
            _StatusDot(color, glow: s == DeviceState.live),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(device.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: AppType.lead,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    '${device.id}  ·  ${_stateLabel(s)}  ·  '
                    '${_ago(device.ageSeconds(now))}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.muted, fontSize: AppType.caption),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: p.muted),
          ]),
        ),
      ),
    );
  }
}

/// Header pill that shows the connected device and lets you switch.
class DeviceMenuButton extends StatelessWidget {
  const DeviceMenuButton({
    super.key,
    required this.devices,
    required this.selectedId,
    required this.onSelect,
    required this.color,
  });

  final List<DeviceInfo> devices;
  final String? selectedId;
  final ValueChanged<String> onSelect;
  final Color color; // foreground color from the header

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final now = DateTime.now();
    final selected = devices.where((d) => d.id == selectedId).firstOrNull;
    final fullName = selected?.name ?? selectedId ?? 'Select device';
    final label = _shortName(fullName);
    final dot = selected == null
        ? p.muted
        : _stateColor(selected.state(now), p);

    return PopupMenuButton<String>(
      tooltip: selected == null ? 'Switch device' : '$fullName (switch device)',
      onSelected: onSelect,
      itemBuilder: (context) => [
        for (final d in devices)
          PopupMenuItem<String>(
            value: d.id,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              _StatusDot(_stateColor(d.state(now), p)),
              const SizedBox(width: 10),
              Flexible(child: Text(d.name, overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 10),
              Text(_stateLabel(d.state(now)),
                  style: TextStyle(color: p.muted, fontSize: AppType.caption)),
            ]),
          ),
      ],
      child: Container(
        // Same height as the Demo/Live toggle and the header icon buttons,
        // and a similar width.
        width: 136,
        height: 36,
        padding: const EdgeInsets.only(left: 12, right: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AppColors.violet.withValues(alpha: 0.6)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _StatusDot(dot, glow: selected?.state(now) == DeviceState.live),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: AppType.body,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Icon(Icons.arrow_drop_down, color: color, size: 20),
        ]),
      ),
    );
  }
}
