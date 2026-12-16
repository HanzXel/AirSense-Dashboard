import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'analysis.dart';
import 'assistant_panel.dart';
import 'animated_press.dart';
import 'config.dart';
import 'device_picker.dart';
import 'forecast_model.dart';
import 'mascot.dart';
import 'models/reading.dart';
import 'services/data_source.dart';
import 'services/assistant_service.dart';
import 'services/device_registry.dart';
import 'services/fullscreen.dart' as fs;
import 'theme.dart';
import 'widgets.dart';

/// Chart time ranges: (minutes, label).
const _ranges = [(30, '30 min'), (60, '1 hour'), (1440, '24 hours')];

/// Height shared by every control in the header (toggle, device pill, icons).
const _ctrlH = 36.0;

class DashboardPage extends StatefulWidget {
  const DashboardPage({
    super.key,
    required this.onThemeChange,
    this.firebaseError,
  });
  final void Function(ThemeMode mode, Offset origin) onThemeChange;
  final String? firebaseError;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage>
    with SingleTickerProviderStateMixin {
  final _themeToggleKey = GlobalKey();
  late bool _demoMode = widget.firebaseError != null;
  DataSource? _source;
  StreamSubscription<Reading?>? _latestSub;
  StreamSubscription<List<Reading>>? _histSub;
  Timer? _tick;

  // Live mode: ESP32 stations found in Firebase, and the one being viewed.
  StreamSubscription<List<DeviceInfo>>? _devicesSub;
  List<DeviceInfo> _devices = const [];
  bool _devicesLoaded = false;
  Object? _devicesError;
  String? _stationId;
  bool _autoConnectEnabled = true;

  /// Direction of the content slide: +1 moves forward (Demo -> Live, picking a
  /// device), -1 moves back (Live -> Demo, disconnecting).
  int _slideDir = 1;

  /// Drives the High-alert pulse (header, status card, screen edge).
  late final AnimationController _pulseCtrl = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1300));
  late final Animation<double> _pulse =
      _pulseCtrl.drive(CurveTween(curve: Curves.easeInOut));

  Reading? _latest;
  List<Reading> _history = const [];
  Object? _error;
  Metric _metric = Metric.pm25;
  int _rangeMinutes = AppConfig.chartMinutes;

  @override
  void initState() {
    super.initState();
    _connect();
    // Re-evaluate "Live / Waiting / Disconnected" every second.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _syncPulse();
      setState(() {});
    });
  }

  void _connect() {
    _latestSub?.cancel();
    _histSub?.cancel();
    _source?.dispose();
    _latest = null;
    _history = const [];
    _error = null;
    _source = null;

    if (_demoMode) {
      _devicesSub?.cancel();
      _devicesSub = null;
      _startSource(DemoSource());
    } else {
      _watchDevices();
      final id = _stationId;
      if (id != null) {
        _startSource(FirebaseSource('${AppConfig.stationsRoot}/$id'));
      }
    }
  }

  /// Scans the Firebase device registry. If exactly one device is online and
  /// none has been chosen yet, it connects to it automatically.
  void _watchDevices() {
    if (_devicesSub != null) return;
    _devicesSub = watchDevices().listen(
      (list) {
        if (!mounted) return;
        setState(() {
          _devices = list;
          _devicesLoaded = true;
          _devicesError = null;
        });
        if (_autoConnectEnabled && _stationId == null) {
          final now = DateTime.now();
          final online = list
              .where((d) => d.state(now) != DeviceState.offline)
              .toList();
          if (online.length == 1) _selectStation(online.first.id);
        }
      },
      onError: (Object e) {
        if (mounted) setState(() => _devicesError = e);
      },
    );
  }

  void _selectStation(String id) {
    setState(() {
      _slideDir = 1;
      _stationId = id;
    });
    _connect();
  }

  void _disconnectStation() {
    // Keep the live device list open, but don't immediately auto-select the
    // same station again when its registry update arrives.
    _autoConnectEnabled = false;
    setState(() {
      _slideDir = -1;
      _stationId = null;
    });
    _connect();
  }

  void _toggleTheme(Palette palette) {
    final box = _themeToggleKey.currentContext?.findRenderObject() as RenderBox?;
    final origin = box == null
        ? Offset.zero
        : box.localToGlobal(box.size.center(Offset.zero));
    widget.onThemeChange(
      palette.dark ? ThemeMode.light : ThemeMode.dark,
      origin,
    );
  }

  void _startSource(DataSource src) {
    _source = src;

    _latestSub = src.latest.listen(
      (r) {
        if (!mounted) return;
        setState(() {
          _latest = r;
          _error = null;
        });
        _syncPulse();
      },
      onError: (Object e) {
        if (mounted) setState(() => _error = e);
      },
    );
    _listenHistory();
  }

  void _listenHistory() {
    _histSub?.cancel();
    final src = _source;
    if (src == null) return;
    _histSub = src.history(Duration(minutes: _rangeMinutes)).listen(
      (h) {
        if (mounted) setState(() => _history = h);
      },
      onError: (Object e) {
        if (mounted) setState(() => _error = e);
      },
    );
  }

  /// The High alert is active while the newest reading is High and the sensor
  /// is not disconnected (a stale High should not keep flashing).
  bool get _alerting {
    final r = _latest;
    if (r == null) return false;
    if (connectionFor(r, _error, DateTime.now()) == Conn.disconnected) {
      return false;
    }
    return levelFor(r) == Level.high;
  }

  bool get _glowActive {
    final r = _latest;
    if (r == null || !r.pm25Available || r.pm25 == null) return false;
    return connectionFor(r, _error, DateTime.now()) != Conn.disconnected;
  }

  void _syncPulse() {
    if (_glowActive) {
      if (!_pulseCtrl.isAnimating) _pulseCtrl.repeat(reverse: true);
    } else if (_pulseCtrl.isAnimating || _pulseCtrl.value != 0) {
      _pulseCtrl.stop();
      _pulseCtrl.value = 0;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _latestSub?.cancel();
    _histSub?.cancel();
    _devicesSub?.cancel();
    _source?.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final compact = MediaQuery.sizeOf(context).width < 600;
    final r = _latest;
    final conn = connectionFor(r, _error, DateTime.now());
    final hasPmReading = r != null && r.pm25Available && r.pm25 != null;
    final level = !hasPmReading ? null : levelFor(r);
    final alerting = _alerting;
    // Green / yellow glow for Low / Moderate. High uses the red alert glow.
    // All colors pulse only with a connected sensor and valid PM2.5 reading.
    final calmGlow = (!alerting && hasPmReading && conn != Conn.disconnected)
        ? switch (level) {
            Level.low => AppColors.good,
            Level.moderate => AppColors.moderate,
            _ => null,
          }
        : null;
    final loading = r == null && _error == null;
    final model = ForecastModel.forecast(_history);
    final pmForecast = model?.asForecast ?? forecastFor(_history, Metric.pm25);
    final chartForecast =
        _metric == Metric.pm25 ? pmForecast : forecastFor(_history, _metric);
    // Early warning only while the sensor is connected and a model exists.
    final earlyWarning =
        (model != null && hasPmReading && conn != Conn.disconnected)
            ? forecastAlertFor(model, r.pm25!)
            : null;
    final gap = compact ? 12.0 : 16.0;
    // Live mode with no device chosen yet: show the scan / picker screen.
    final needsPicker = !_demoMode && _stationId == null;
    final switchKey = '${_demoMode ? 'demo' : 'live'}:${_stationId ?? 'scan'}';

    // One snapshot of what is on screen, shared by the mascot and the assistant.
    final snapshot = AssistantSnapshot.from(
      demoMode: _demoMode,
      deviceId: _demoMode ? null : _stationId,
      reading: r,
      conn: conn,
      level: level,
      model: model,
      forecast: pmForecast,
      earlyWarning: earlyWarning,
    );

    final content = Column(
      children: [
        AnimatedBuilder(
          animation: _pulse,
          builder: (context, _) => _header(p, conn, alerting, compact),
        ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Draw the air-quality glow behind the scrollable dashboard,
              // below the fixed header and underneath all cards.
              if (alerting)
                Positioned.fill(child: AlertGlow(pulse: _pulse)),
              if (calmGlow != null)
                Positioned.fill(
                  child: AlertGlow(
                    pulse: _pulse,
                    color: calmGlow,
                  ),
                ),
              AnimatedSwitcher(
            duration: const Duration(milliseconds: 520),
            reverseDuration: const Duration(milliseconds: 520),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            // New content slides in from the side you are moving towards while
            // the old content slides out the other way, both fading.
            transitionBuilder: (child, animation) {
              final dir = _slideDir.toDouble();
              return AnimatedBuilder(
                animation: animation,
                child: child,
                builder: (context, child) {
                  final t = 1 - animation.value;
                  final exiting = animation.status == AnimationStatus.reverse;
                  final width = MediaQuery.sizeOf(context).width;
                  return Opacity(
                    opacity: animation.value,
                    child: Transform.translate(
                      offset: Offset(t * width * 0.12 * dir * (exiting ? -1 : 1), 0),
                      child: child,
                    ),
                  );
                },
              );
            },
            layoutBuilder: (currentChild, previousChildren) => Stack(
              fit: StackFit.expand,
              alignment: Alignment.topCenter,
              children: [
                ...previousChildren,
                if (currentChild != null) currentChild,
              ],
            ),
            child: SingleChildScrollView(
              key: ValueKey(switchKey),
              // Two of these overlap during the transition, so neither may
              // claim the page's primary scroll controller.
              primary: false,
              padding: EdgeInsets.all(compact ? 12 : 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _pageIntro(compact),
                      SizedBox(height: gap),
                      _deviceStrip(p, conn, compact),
                      SizedBox(height: gap),
                      ..._banners(r, earlyWarning),
                      if (needsPicker)
                        DevicePickerPanel(
                          devices: _devices,
                          loaded: _devicesLoaded,
                          error: _devicesError,
                          onSelect: _selectStation,
                          compact: compact,
                        )
                      else ...[
                        _cards(r, loading, compact, gap),
                        SizedBox(height: gap),
                        _chartAndStatus(p, level, r, pmForecast, chartForecast,
                            model, earlyWarning, alerting, loading, compact, gap),
                        SizedBox(height: gap),
                        _prototypeStatusPanel(p, level, r, compact),
                      ],
                    ],
                  ),
                ),
              ),
            ),
              ),
            ],
          ),
        ),
      ],
    );

    return Scaffold(
      body: Stack(
        children: [
          AtmosphereBackground(child: content),
          // Airy, the rule-based air buddy (bottom-left). Declared before the
          // assistant so the assistant's chat panel opens on top of her.
          // Hidden while choosing a device: there are no readings to talk about.
          if (!needsPicker)
            Positioned.fill(
              child: AirMascot(snapshot: snapshot, alignLeft: true),
            ),
          Positioned.fill(
            child: AirSenseAssistant(snapshot: snapshot),
          ),
        ],
      ),
    );
  }

  Widget _pageIntro(bool compact) {
    final p = Palette.of(context);
    final dark = p.dark;
    return Container(
        padding: EdgeInsets.symmetric(
            horizontal: compact ? 18 : 26, vertical: compact ? 18 : 22),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: dark
                ? const [Color(0xF41A3A50), Color(0xE8244944)]
                : const [Color(0xF4FFFFFF), Color(0xE8E5F7EE)],
          ),
          border: Border.all(
              color: dark ? const Color(0xFF397B70) : const Color(0xFFB8E4D3)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF318A88).withValues(alpha: dark ? 0.18 : 0.08),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('MONITORING  /  OVERVIEW',
                    style: TextStyle(
                        color: dark
                            ? const Color(0xFF70D6A3)
                            : const Color(0xFF24855F),
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8)),
                const SizedBox(height: 5),
                Text('Air quality dashboard',
                    style: TextStyle(
                        color: p.text,
                        fontSize: compact ? 23 : 30,
                        height: 1.08,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.7)),
                const SizedBox(height: 5),
                Text('A clearer view of the air around your device.',
                    style: TextStyle(
                        color: p.muted,
                        fontSize: compact ? 13 : 14)),
              ],
            ),
          ),
          if (!compact) ...[
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              decoration: BoxDecoration(
                color: dark
                    ? const Color(0xFF24564C)
                    : const Color(0xFFDDF3E6),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.circle, size: 8, color: Color(0xFF2A9A63)),
                const SizedBox(width: 8),
                Text('Student prototype',
                    style: TextStyle(
                        color: dark
                            ? const Color(0xFFB2F0D0)
                            : const Color(0xFF287653),
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
              ]),
            ),
          ],
        ]),
      );
  }

  Widget _deviceStrip(Palette p, Conn conn, bool compact) {
    final id = _demoMode ? 'Demo device' : (_stationId ?? 'Choose a device');
    final connColor = switch (conn) {
      Conn.live => AppColors.good,
      Conn.waiting => AppColors.moderate,
      Conn.disconnected => p.muted,
    };
    final connLabel = _demoMode
        ? 'Connected · demo stream'
        : switch (conn) {
            Conn.live => 'Connected · live data',
            Conn.waiting => 'Waiting for a new reading',
            Conn.disconnected => 'Disconnected',
          };
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: compact ? 14 : 18, vertical: compact ? 12 : 14),
      decoration: BoxDecoration(
        color: const Color(0x6639B5A6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x4D3BAFA4)),
      ),
      child: compact
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('DEVICE',
                  style: TextStyle(
                      color: p.muted,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7)),
              const SizedBox(height: 4),
              Text(id,
                  style: TextStyle(
                      color: p.text,
                      fontSize: 14,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              _connectionLabel(connLabel, connColor),
            ])
          : Row(children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('DEVICE',
                    style: TextStyle(
                        color: p.muted,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7)),
                const SizedBox(height: 5),
                Text(id,
                    style: TextStyle(
                        color: p.text,
                        fontSize: 14,
                        fontWeight: FontWeight.w700)),
              ]),
              // Right-aligned group that scales down instead of overflowing
              // when the window is only a little wider than the compact cut-off.
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      _connectionLabel(connLabel, connColor),
                      const SizedBox(width: 24),
                      Text(
                          _demoMode
                              ? 'Demo values shown where available'
                              : 'Firebase Realtime Database',
                          style: TextStyle(color: p.muted, fontSize: 12)),
                    ]),
                  ),
                ),
              ),
            ]),
    );
  }

  Widget _connectionLabel(String label, Color color) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 8, color: color),
          const SizedBox(width: 8),
          Text(label,
              style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w700)),
        ],
      );

  /// Plain icon button used in the header: same size, icon size and hover
  /// behaviour every time.
  Widget _headerIcon({
    Key? key,
    required String tooltip,
    required IconData icon,
    required Color color,
    required VoidCallback onPressed,
  }) =>
      AnimatedPress(
        child: IconButton(
          key: key,
          tooltip: tooltip,
          onPressed: onPressed,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: _ctrlH, height: _ctrlH),
          icon: Icon(icon, color: color, size: 22),
        ),
      );

  Widget _header(Palette p, Conn conn, bool alerting, bool compact) {
    final glow = alerting ? _pulse.value : 0.0;
    final base1 = p.dark ? const Color(0xE611102B) : const Color(0xF4F9FFFC);
    final base2 = p.dark ? const Color(0xB3211A4E) : const Color(0xE8E3F7EF);
    final tint = alerting ? 0.35 + 0.35 * glow : 0.0;
    final fg = alerting ? Colors.white : p.text;
    final borderColor = alerting
        ? AppColors.poor.withValues(alpha: 0.6 + 0.4 * glow)
        : AppColors.violet.withValues(alpha: 0.30);

    final toggle = AnimatedPress(
      child: SizedBox(
        height: _ctrlH,
        child: SegmentedButton<bool>(
          showSelectedIcon: false,
          style: ButtonStyle(
            animationDuration: const Duration(milliseconds: 180),
            // Each segment is exactly as tall as the outline (_ctrlH), so the
            // selected purple fill reaches the bottom edge with no gap.
            visualDensity: VisualDensity.standard,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            minimumSize: const WidgetStatePropertyAll(Size(0, _ctrlH)),
            fixedSize: const WidgetStatePropertyAll(Size.fromHeight(_ctrlH)),
            padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 10)),
            textStyle: const WidgetStatePropertyAll(TextStyle(
                fontSize: AppType.body, fontWeight: FontWeight.w600)),
            foregroundColor: WidgetStateProperty.resolveWith((s) =>
                s.contains(WidgetState.selected) ? Colors.white : p.muted),
            backgroundColor: WidgetStateProperty.resolveWith((s) =>
                s.contains(WidgetState.selected)
                    ? AppColors.primary
                    : Colors.transparent),
            // The selected half's outline matches its fill, so no lighter
            // ring shows around the purple.
            side: WidgetStateProperty.resolveWith((s) => BorderSide(
                color: s.contains(WidgetState.selected)
                    ? AppColors.primary
                    : AppColors.violet.withValues(alpha: 0.6))),
          ),
          segments: [
            const ButtonSegment(
                value: true,
                label: SizedBox(
                    width: 42,
                    child: Text('Demo',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        softWrap: false))),
            ButtonSegment(
                value: false,
                label: const SizedBox(
                    width: 42,
                    child: Text('Live',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        softWrap: false)),
                enabled: widget.firebaseError == null),
          ],
          selected: {_demoMode},
          onSelectionChanged: (s) {
            setState(() {
              _slideDir = s.first ? -1 : 1; // Demo is left, Live is right
              _demoMode = s.first;
            });
            _connect();
          },
        ),
      ),
    );

    // Device pill + disconnect only exist in Live mode with a device chosen.
    // They grow in next to the toggle (animated) so nothing jumps.
    final showDevice = !_demoMode && _stationId != null;
    final deviceGroup = showDevice
        ? Padding(
            key: const ValueKey('device-group'),
            padding: const EdgeInsets.only(left: 12),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              AnimatedPress(
                child: DeviceMenuButton(
                  devices: _devices,
                  selectedId: _stationId,
                  onSelect: _selectStation,
                  color: fg,
                ),
              ),
              const SizedBox(width: 4),
              _headerIcon(
                tooltip: 'Disconnect device',
                icon: Icons.link_off,
                color: fg,
                onPressed: _disconnectStation,
              ),
            ]),
          )
        : const SizedBox.shrink(key: ValueKey('no-device'));

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
          horizontal: compact ? 14 : 20, vertical: compact ? 10 : 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [
          Color.lerp(base1, AppColors.poor, tint)!,
          Color.lerp(base2, AppColors.poor, tint)!,
        ]),
        border: Border(
            bottom: BorderSide(color: borderColor, width: alerting ? 3 : 1)),
        boxShadow: [
          BoxShadow(
              color: (alerting ? AppColors.poor : AppColors.violet)
                  .withValues(alpha: p.dark ? 0.16 + 0.3 * glow : 0.10),
              blurRadius: 28,
              offset: const Offset(0, 6)),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          runSpacing: 10,
          children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.eco,
                  color: alerting
                      ? Colors.white
                      : (p.dark ? AppColors.violetLight : AppColors.primary),
                  size: compact ? 24 : 26),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(children: [
                      const TextSpan(text: 'AirSense '),
                      TextSpan(
                          text: 'AI',
                          style: TextStyle(
                              color: alerting ? Colors.white : AppColors.primary)),
                    ]),
                    style: TextStyle(
                        color: fg,
                        fontSize: AppType.brand(compact),
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3),
                  ),
                  if (!compact)
                    Text('STUDENT AIR-QUALITY MONITORING PROTOTYPE',
                        style: TextStyle(
                            color: p.muted,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.55)),
                ],
              ),
            ]),
            if (alerting)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.20),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.6)),
                ),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.warning_rounded, color: Colors.white, size: 20),
                  SizedBox(width: 8),
                  Text('HIGH READINGS',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: AppType.body,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2)),
                ]),
              ),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  toggle,
                  AnimatedSize(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.centerLeft,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: deviceGroup,
                    ),
                  ),
                ]),
                _headerIcon(
                  tooltip: fs.isFullscreen
                      ? 'Exit full screen'
                      : 'Full screen (kiosk view)',
                  // The browser flips state a moment later; the 1 s tick
                  // refreshes the icon.
                  onPressed: fs.toggleFullscreen,
                  icon: fs.isFullscreen
                      ? Icons.fullscreen_exit
                      : Icons.fullscreen,
                  color: fg,
                ),
                _headerIcon(
                  key: _themeToggleKey,
                  tooltip:
                      p.dark ? 'Switch to light mode' : 'Switch to dark mode',
                  onPressed: () => _toggleTheme(p),
                  icon: p.dark ? Icons.light_mode : Icons.dark_mode,
                  color: fg,
                ),
                // Fixed width: the label changing between Live / Waiting /
                // Disconnected never moves the buttons next to it.
                SizedBox(
                  width: 120,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: ConnectionIndicator(conn, color: fg),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  List<Widget> _banners(Reading? r, ForecastAlert? alert) {
    Widget banner(IconData icon, Color color, Widget child) => Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(AppRadius.inner),
            border: Border.all(color: color.withValues(alpha: 0.5)),
          ),
          child: Row(children: [
            Icon(icon, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: DefaultTextStyle.merge(
                style: const TextStyle(fontSize: AppType.body),
                child: child,
              ),
            ),
          ]),
        );

    final out = <Widget>[];

    if (widget.firebaseError != null) {
      out.add(banner(
        Icons.cloud_off,
        AppColors.moderate,
        const Text(
            'Firebase is not configured, so only Demo mode is available. '
            'Run `flutterfire configure` to enable Live mode.'),
      ));
    }

    if (_demoMode) {
      final demo = _source as DemoSource;
      out.add(banner(
        Icons.science,
        AppColors.violet,
        Wrap(
          spacing: 10,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('DEMO DATA: simulated, not from sensors.',
                style: TextStyle(fontWeight: FontWeight.w700)),
            for (final s in Scenario.values)
              AnimatedPress(
                child: ChoiceChip(
                  label: Text(switch (s) {
                    Scenario.good => 'Clean air',
                    Scenario.moderate => 'Moderate',
                    Scenario.poor => 'Poor air',
                  }),
                  selected: demo.scenario == s,
                  onSelected: (_) => setState(() => demo.setScenario(s)),
                ),
              ),
            AnimatedPress(
              child: FilterChip(
                label: const Text('Simulate sensor offline'),
                selected: demo.offline,
                onSelected: (v) => setState(() => demo.setOffline(v)),
              ),
            ),
          ],
        ),
      ));
    }

    if (_error != null) {
      out.add(banner(
        Icons.error_outline,
        AppColors.poor,
        Text('Could not read from Firebase: $_error'),
      ));
    }

    if (alert != null) {
      final high = alert.target == Level.high;
      out.add(banner(
        Icons.notifications_active,
        high ? AppColors.poor : AppColors.moderate,
        Text(
            'Early warning: PM2.5 is forecast to reach ${high ? 'High' : 'Moderate'} '
            '(≥ ${(high ? AppConfig.pm25High : AppConfig.pm25Moderate).toStringAsFixed(0)} µg/m³) '
            'in about ${alert.minutes} min.',
            style: const TextStyle(fontWeight: FontWeight.w700)),
      ));
    }

    if (r != null && r.time.year < 2020) {
      out.add(banner(
        Icons.schedule,
        AppColors.moderate,
        const Text(
            'The newest timestamp is not real time (the ESP32 may be sending '
            'millis() instead of NTP time), so the status will show '
            'Disconnected.'),
      ));
    }
    return out;
  }

  Widget _cards(Reading? r, bool loading, bool compact, double gap) {
    final cards = <Widget>[
      MetricCard(
        icon: Icons.grain,
        color: Metric.pm25.color,
        label: 'PM2.5',
        value: Metric.pm25.format(r == null ? null : Metric.pm25.valueOf(r)),
        unit: 'µg/m³',
        footnote: r?.pm25Available == false
            ? 'Placeholder · sensor not connected'
            : 'Fine particles',
        loading: loading,
        compact: compact,
      ),
      MetricCard(
        icon: Icons.cloud,
        color: Metric.gas.color,
        label: 'Gas (relative)',
        value: Metric.gas.format(r == null ? null : Metric.gas.valueOf(r)),
        unit: 'MQ-135 raw',
        footnote: r?.mq135Available == false
            ? 'Placeholder · sensor not connected'
            : 'Relative raw response · not CO₂ ppm',
        loading: loading,
        compact: compact,
      ),
      MetricCard(
        icon: Icons.thermostat,
        color: Metric.temperature.color,
        label: 'Temperature',
        value: Metric.temperature.format(r?.temperature),
        unit: '°C',
        footnote: 'Air temperature',
        loading: loading,
        compact: compact,
      ),
      MetricCard(
        icon: Icons.water_drop,
        color: Metric.humidity.color,
        label: 'Humidity',
        value: Metric.humidity.format(r?.humidity),
        unit: '%',
        footnote: 'Relative humidity',
        loading: loading,
        compact: compact,
      ),
    ];

    return Column(children: [
      Row(children: [
        Expanded(
          child: Text('Sensor readings',
              style: TextStyle(
                  color: Palette.of(context).text,
                  fontSize: AppType.title(compact),
                  fontWeight: FontWeight.w800)),
        ),
        Text(_demoMode ? 'DEMO MODE' : 'LIVE DEVICE',
            style: TextStyle(
                color: Palette.of(context).muted,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6)),
      ]),
      SizedBox(height: gap * 0.7),
      LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= 900 ? 4 : 2;
        final rows = <Widget>[];
        for (var i = 0; i < cards.length; i += cols) {
          final slice = cards.sublist(i, min(i + cols, cards.length));
          rows.add(Padding(
            padding: EdgeInsets.only(bottom: i + cols < cards.length ? gap : 0),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = 0; j < slice.length; j++) ...[
                    if (j > 0) SizedBox(width: gap),
                    Expanded(child: slice[j]),
                  ],
                ],
              ),
            ),
          ));
        }
        return Column(children: rows);
      }),
      if (r?.pm25Available == false || r?.mq135Available == false) ...[
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(children: [
              if (r?.mq135Available == false) ...[
                const TextSpan(
                    text: 'MQ-135',
                    style: TextStyle(
                        color: Color(0xFF23845D), fontWeight: FontWeight.w800)),
                const TextSpan(text: ' reports relative/raw gas data, not CO₂ ppm.  '),
              ],
              const TextSpan(
                  text: 'Zero values marked as placeholders are not measured readings.',
                  style: TextStyle(color: Color(0xFFAD6A13))),
            ]),
            style: TextStyle(
                color: Palette.of(context).muted,
                fontSize: AppType.caption),
          ),
        ),
      ],
    ]);
  }

  Widget _chartAndStatus(
      Palette p,
      Level? level,
      Reading? r,
      Forecast? pmForecast,
      Forecast? chartForecast,
      ModelForecast? model,
      ForecastAlert? earlyWarning,
      bool alerting,
      bool loading,
      bool compact,
      double gap) {
    final forecastKind = _metric == Metric.pm25 && model != null
        ? 'Forecast'
        : 'Estimate';
    final chart = Container(
      padding: EdgeInsets.all(compact ? 14 : 20),
      decoration: cardDecoration(p, deep: true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text('Air Quality Trend',
                  style: TextStyle(
                      fontSize: AppType.title(compact),
                      fontWeight: FontWeight.w700)),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final (minutes, label) in _ranges)
                  AnimatedPress(
                    child: ChoiceChip(
                      label: Text(label),
                      selected: _rangeMinutes == minutes,
                      onSelected: (_) {
                        setState(() => _rangeMinutes = minutes);
                        _listenHistory();
                      },
                    ),
                  ),
              ]),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final m in Metric.values)
              AnimatedPress(
                child: ChoiceChip(
                  label: Text(m.label),
                  selected: _metric == m,
                  onSelected: (_) => setState(() => _metric = m),
                ),
              ),
          ]),
          const SizedBox(height: 16),
          TrendChart(
            history: _history,
            metric: _metric,
            forecast: chartForecast,
            forecastLow: _metric == Metric.pm25 ? model?.low : null,
            forecastHigh: _metric == Metric.pm25 ? model?.high : null,
            forecastLabel:
                '$forecastKind (next ${AppConfig.forecastMinutes.round()} min)',
            rangeMinutes: _rangeMinutes,
            height: compact ? 200 : 260,
            loading: loading && _history.isEmpty,
          ),
          // On the short views the chart labels its own lines; only the
          // 24 h view needs a note.
          if (_rangeMinutes > 60) ...[
            const SizedBox(height: 6),
            Text(
              'Solid line: measured (averaged to fit the screen).',
              style: TextStyle(color: p.muted, fontSize: AppType.caption),
            ),
          ],
        ],
      ),
    );

    final outlook =
        _aiOutlookCard(p, model, pmForecast, earlyWarning, compact);

    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 900) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 3, child: chart),
            SizedBox(width: gap),
            Expanded(flex: 2, child: outlook),
          ],
        );
      }
      return Column(children: [chart, SizedBox(height: gap), outlook]);
    });
  }

  Widget _aiOutlookCard(Palette p, ModelForecast? model, Forecast? forecast,
      ForecastAlert? alert, bool compact) {
    final trendLabel = switch (forecast?.trend) {
      Trend.rising => 'Rising',
      Trend.falling => 'Falling',
      Trend.stable => 'Stable',
      null => 'Waiting for recent PM2.5 readings',
    };
    // The card has its own tinted background, so its accent colors follow the
    // theme too (otherwise light text lands on a pale card in dark mode).
    final dark = p.dark;
    final titleColor = dark ? const Color(0xFF7FE0CB) : const Color(0xFF13596A);
    final chipBg = dark ? const Color(0xFF1F5A4D) : const Color(0xFFD0EEE0);
    final chipFg = dark ? const Color(0xFF9CEFD6) : const Color(0xFF28785E);
    final boxBg = dark ? p.surfaceDeep : const Color(0xF8FFFFFF);
    final boxBorder = dark ? const Color(0xFF2F746E) : const Color(0xFFB9E4D9);
    final boxLabel = dark ? const Color(0xFF63D2E2) : const Color(0xFF17869A);
    return Container(
      padding: EdgeInsets.all(compact ? 16 : 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.panel),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xF2183F48), Color(0xE5112D3A)]
              : const [Color(0xF2E8F8F1), Color(0xE5DDF3ED)],
        ),
        border: Border.all(
            color: dark ? const Color(0xFF2E7F78) : const Color(0xFF86D0BC)),
        boxShadow: [
          BoxShadow(
              color: const Color(0xFF278978).withValues(alpha: 0.12),
              blurRadius: 24,
              offset: const Offset(0, 8)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text('AI Outlook',
                  style: TextStyle(
                      color: titleColor,
                      fontSize: AppType.title(compact),
                      fontWeight: FontWeight.w800)),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                  color: chipBg,
                  borderRadius: BorderRadius.circular(99)),
              child: Text('5-MIN OUTLOOK',
                  style: TextStyle(
                      color: chipFg,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4)),
            ),
          ]),
          const SizedBox(height: 10),
          _verdictLine(p, forecast, model),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: boxBg,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: boxBorder)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    model == null
                        ? 'TREND ESTIMATE  ·  PM2.5'
                        : 'FORECAST  ·  PM2.5  ·  NEXT 5 MIN',
                    style: TextStyle(
                        color: boxLabel,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.45)),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      forecast == null
                          ? '—'
                          : Metric.pm25.format(forecast.projected),
                      style: TextStyle(
                          color: p.text,
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.8),
                    ),
                    const SizedBox(width: 7),
                    Text('µg/m³',
                        style: TextStyle(color: p.muted, fontSize: 14)),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                    forecast == null
                        ? trendLabel
                        : model == null
                            ? '$trendLabel · simple estimate'
                            : '$trendLabel · likely ${Metric.pm25.format(model.low)}–${Metric.pm25.format(model.high)} µg/m³',
                    style: TextStyle(color: p.muted, fontSize: 14)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _earlyWarningRow(p, model, alert),
          const SizedBox(height: 14),
          _confidenceRow(
              p, model?.confidence ?? ForecastConfidence.unknown),
          const SizedBox(height: 8),
          Divider(
              color: (dark ? const Color(0xFF3C8C84) : const Color(0xFF9EDACB))
                  .withValues(alpha: 0.75)),
          _howItWorks(p, model, dark),
        ],
      ),
    );
  }

  Level _pmLevelOf(double v) => v >= AppConfig.pm25High
      ? Level.high
      : v >= AppConfig.pm25Moderate
          ? Level.moderate
          : Level.low;

  /// One plain sentence that leads the card: where PM2.5 is heading.
  Widget _verdictLine(Palette p, Forecast? f, ModelForecast? model) {
    if (f == null) {
      return Text('Waiting for recent PM2.5 readings.',
          style: TextStyle(
              color: p.muted, fontSize: 16, fontWeight: FontWeight.w700));
    }
    String name(Level l) => switch (l) {
          Level.low => 'Low',
          Level.moderate => 'Moderate',
          Level.high => 'High',
        };
    final now = _pmLevelOf(f.points.first.$2);
    final then = _pmLevelOf(f.projected);
    final levelText =
        now == then ? 'still ${name(then)}' : 'heading to ${name(then)}';
    final (icon, word) = switch (f.trend) {
      Trend.rising => (Icons.trending_up, 'rising'),
      Trend.falling => (Icons.trending_down, 'falling'),
      Trend.stable => (Icons.trending_flat, 'stable'),
    };
    final minutes = AppConfig.forecastMinutes.round();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 26, color: p.text),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
              'In $minutes minutes: PM2.5 about ${Metric.pm25.format(f.projected)} µg/m³, '
              '$levelText, trend $word${model == null ? ' (simple estimate)' : ''}.',
              style: TextStyle(
                  color: p.text,
                  fontSize: 17,
                  height: 1.3,
                  fontWeight: FontWeight.w800)),
        ),
      ],
    );
  }

  /// The explanations, kept out of sight until someone asks for them.
  Widget _howItWorks(Palette p, ModelForecast? model, bool dark) {
    final body = TextStyle(color: p.muted, fontSize: 14, height: 1.45);
    final notes = <String>[
      if (model != null && model.testMae != null) _selfCheckText(model),
      if (model != null && model.fellBack)
        'Held steady: the model was not beating "nothing changes" on recent data.',
      if (model != null && model.spikesRemoved > 0)
        '${model.spikesRemoved} isolated sensor spike${model.spikesRemoved == 1 ? '' : 's'} smoothed out before fitting.',
    ];
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: const ValueKey('ai-how-it-works'),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 4),
        expandedAlignment: Alignment.centerLeft,
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: p.text,
        collapsedIconColor: p.muted,
        title: Text('How does this work?',
            style: TextStyle(
                color: p.text, fontSize: 15, fontWeight: FontWeight.w800)),
        children: [
          Text(
              model == null
                  ? 'Showing a simple straight-line estimate until about 20 minutes of PM2.5 readings are available for the model to learn from.'
                  : 'The model fits a damped-trend forecast to the last ${model.trainedMinutes.round()} minutes of PM2.5 readings. It tries many settings, keeps the one that would have predicted best, then checks itself on newer readings it was not fitted to.',
              style: body),
          for (final n in notes) ...[
            const SizedBox(height: 8),
            Text(n, style: body),
          ],
          const SizedBox(height: 10),
          Text('MODEL STATUS',
              style: TextStyle(
                  color: p.muted,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6)),
          const SizedBox(height: 4),
          Text(
              model == null
                  ? 'Learning · simple trend shown for now.'
                  : 'Active · adaptive statistical model, not a neural network.',
              style: TextStyle(
                  color: dark ? const Color(0xFF7FE0BA) : const Color(0xFF176A57),
                  fontSize: 13,
                  fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _earlyWarningRow(Palette p, ModelForecast? model, ForecastAlert? alert) {
    if (model == null) return const SizedBox.shrink();
    final a = alert;
    final color = a == null
        ? AppColors.good
        : a.target == Level.high
            ? AppColors.poor
            : AppColors.moderate;
    // Status only: the details are in the banner at the top of the page.
    final text = a == null
        ? 'No category change expected in the next 5 minutes.'
        : 'Early warning active (see the banner above).';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(children: [
        Icon(a == null ? Icons.check_circle_outline : Icons.notifications_active,
            color: color, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text,
              style: TextStyle(
                  color: p.text, fontSize: 13, fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }

  /// How far the forecast can be trusted, as a 3-step meter (Low / Medium /
  /// High). The notes about what the model did to protect itself live under
  /// "How does this work?".
  Widget _confidenceRow(Palette p, ForecastConfidence confidence) {
    final (step, color) = switch (confidence) {
      ForecastConfidence.high => (3, AppColors.good),
      ForecastConfidence.medium => (2, AppColors.moderate),
      ForecastConfidence.low => (1, AppColors.poor),
      ForecastConfidence.unknown => (0, p.muted),
    };
    const labels = ['Low', 'Medium', 'High'];
    final empty = p.muted.withValues(alpha: 0.28);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('FORECAST CONFIDENCE',
            style: TextStyle(
                color: p.muted,
                fontSize: 13,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6)),
        const SizedBox(height: 8),
        Row(children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 8,
                    decoration: BoxDecoration(
                      color: i < step ? color : empty,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(labels[i],
                      style: TextStyle(
                          color: i == step - 1 ? p.text : p.muted,
                          fontSize: 13,
                          fontWeight:
                              i == step - 1 ? FontWeight.w800 : FontWeight.w500)),
                ],
              ),
            ),
          ],
        ]),
        if (step == 0) ...[
          const SizedBox(height: 6),
          Text('Not enough change to judge',
              style: TextStyle(color: p.muted, fontSize: 13)),
        ],
      ],
    );
  }

  /// Plain-language result of the model's check on data it was not fitted to.
  String _selfCheckText(ModelForecast m) {
    final imp = m.improvement;
    final base =
        'Self-check on the last ${m.testMinutes.round()} min: forecasts were off by about ±${Metric.pm25.format(m.testMae)} µg/m³';
    if (imp == null) return '$base.';
    if (imp > 0.05) {
      return '$base, ${(imp * 100).round()}% closer than assuming nothing changes.';
    }
    if (imp < -0.05) {
      return '$base, worse than assuming nothing changes, so the forecast is held at the latest value.';
    }
    return '$base, about the same as assuming nothing changes.';
  }

  Widget _prototypeStatusPanel(
      Palette p, Level? level, Reading? reading, bool compact) {
    final hasPm = reading?.pm25Available == true && reading?.pm25 != null;
    final available = hasPm;
    final selected = level;
    final rows = <(String, String, Level, Color)>[
      ('Low', 'Below 12 µg/m³', Level.low, AppColors.good),
      ('Moderate', '12 to below 35 µg/m³', Level.moderate, AppColors.moderate),
      ('High', '35 µg/m³ and above', Level.high, AppColors.violet),
    ];
    return Container(
      padding: EdgeInsets.all(compact ? 16 : 20),
      decoration: cardDecoration(p, accent: AppColors.primary, deep: true),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('Prototype status',
                style: TextStyle(
                    color: p.text,
                    fontSize: AppType.title(compact),
                    fontWeight: FontWeight.w800)),
          ),
          Text(
              available
                  ? 'CURRENT CATEGORY · ${selected?.name.toUpperCase() ?? '—'}'
                  : 'UNAVAILABLE · PM2.5 SENSOR NOT CONNECTED',
              textAlign: TextAlign.right,
              style: TextStyle(
                  color: available ? AppColors.primary : const Color(0xFFAD6A13),
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.35)),
        ]),
        const SizedBox(height: 7),
        Text('PM2.5 prototype thresholds only. Not an official AQI or safety rating.',
            style: TextStyle(color: p.muted, fontSize: AppType.caption)),
        const SizedBox(height: 12),
        LayoutBuilder(builder: (context, constraints) {
          final columns = constraints.maxWidth > 620 ? 3 : 1;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final row in rows)
                SizedBox(
                  width: columns == 3
                      ? (constraints.maxWidth - 16) / 3
                      : constraints.maxWidth,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 11),
                    decoration: BoxDecoration(
                      color: row.$3 == selected
                          ? row.$4.withValues(alpha: 0.13)
                          : p.dark
                              ? p.surface
                              : const Color(0xFFF2F8F7),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: row.$3 == selected
                              ? row.$4.withValues(alpha: 0.40)
                              : p.line),
                    ),
                    child: Row(children: [
                      Icon(Icons.circle, size: 8, color: row.$4),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(row.$1,
                                  style: TextStyle(
                                      color: p.text,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800)),
                              Text(row.$2,
                                  style: TextStyle(
                                      color: p.muted, fontSize: 11)),
                            ]),
                      ),
                    ]),
                  ),
                ),
            ],
          );
        }),
      ]),
    );
  }
}
