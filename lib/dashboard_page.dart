import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'analysis.dart';
import 'animated_press.dart';
import 'config.dart';
import 'device_picker.dart';
import 'models/reading.dart';
import 'services/data_source.dart';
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

  void _syncPulse() {
    if (_alerting) {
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
    final level = r == null ? null : levelFor(r);
    final alerting = _alerting;
    final loading = r == null && _error == null;
    final pmForecast = forecastFor(_history, Metric.pm25);
    final chartForecast =
        _metric == Metric.pm25 ? pmForecast : forecastFor(_history, _metric);
    final gap = compact ? 12.0 : 16.0;
    // Live mode with no device chosen yet: show the scan / picker screen.
    final needsPicker = !_demoMode && _stationId == null;
    final switchKey = '${_demoMode ? 'demo' : 'live'}:${_stationId ?? 'scan'}';

    final content = Column(
      children: [
        AnimatedBuilder(
          animation: _pulse,
          builder: (context, _) => _header(p, conn, alerting, compact),
        ),
        Expanded(
          child: AnimatedSwitcher(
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
                      ..._banners(r),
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
                            alerting, loading, compact, gap),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    return Scaffold(
      body: Stack(
        children: [
          AtmosphereBackground(child: content),
          // Soft red glow breathing in from the screen edges: visible from
          // far away without a hard frame.
          if (alerting) Positioned.fill(child: AlertGlow(pulse: _pulse)),
        ],
      ),
    );
  }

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
    final base1 = p.dark ? const Color(0xE611102B) : const Color(0xF2FFFFFF);
    final base2 = p.dark ? const Color(0xB3211A4E) : const Color(0xE6EDE9FE);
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
              Text.rich(
                TextSpan(children: [
                  const TextSpan(text: 'AirSense '),
                  TextSpan(
                      text: 'AI',
                      style: TextStyle(
                          color: alerting ? Colors.white : AppColors.violet)),
                ]),
                style: TextStyle(
                    color: fg,
                    fontSize: AppType.brand(compact),
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3),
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
  List<Widget> _banners(Reading? r) {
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
        value: Metric.pm25.format(r?.pm25),
        unit: 'µg/m³',
        footnote: 'Fine particles',
        loading: loading,
        compact: compact,
      ),
      MetricCard(
        icon: Icons.cloud,
        color: Metric.gas.color,
        label: 'Gas (relative)',
        value: Metric.gas.format(r?.mq135Raw?.toDouble()),
        unit: 'MQ-135 raw',
        footnote: 'Trend, not CO₂ ppm',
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

    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth >= 900 ? 4 : 2;
      final rows = <Widget>[];
      for (var i = 0; i < cards.length; i += cols) {
        final slice = cards.sublist(i, min(i + cols, cards.length));
        rows.add(Padding(
          padding: EdgeInsets.only(bottom: i + cols < cards.length ? gap : 0),
          // IntrinsicHeight + stretch = every card in a row is the same height.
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
    });
  }

  Widget _chartAndStatus(
      Palette p,
      Level? level,
      Reading? r,
      Forecast? pmForecast,
      Forecast? chartForecast,
      bool alerting,
      bool loading,
      bool compact,
      double gap) {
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
            rangeMinutes: _rangeMinutes,
            height: compact ? 200 : 260,
            loading: loading && _history.isEmpty,
          ),
          const SizedBox(height: 6),
          Text(
            _rangeMinutes <= 60
                ? 'Solid line: measured. Dashed line: simple estimate.'
                : 'Solid line: measured (averaged to fit the screen).',
            style: TextStyle(color: p.muted, fontSize: AppType.caption),
          ),
        ],
      ),
    );

    final status = StatusCard(
      level: level,
      reading: r,
      forecast: pmForecast,
      pulse: alerting ? _pulse : null,
      loading: loading,
      compact: compact,
    );

    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 900) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 3, child: chart),
            SizedBox(width: gap),
            Expanded(flex: 2, child: status),
          ],
        );
      }
      // Narrow screens: status first (it is what people look for), then chart.
      return Column(children: [status, SizedBox(height: gap), chart]);
    });
  }
}
