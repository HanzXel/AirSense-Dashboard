import 'dart:math';
import 'dart:ui' as ui;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'analysis.dart';
import 'config.dart';
import 'models/reading.dart';
import 'theme.dart';

double _a(double v) => v.clamp(0.0, 1.0).toDouble();

/// Glass-style panel tinted by [accent]. [deep] gives a flatter panel (the
/// chart). [glow] (0..1) boosts the border and shadow; used for the alert pulse.
BoxDecoration cardDecoration(
  Palette p, {
  Color accent = AppColors.violet,
  bool deep = false,
  bool hover = false,
  double glow = 0,
}) {
  final base = deep ? p.surfaceDeep : p.surface;
  final t1 = p.dark ? (deep ? 0.10 : 0.24) : (deep ? 0.03 : 0.09);
  final t2 = p.dark ? (deep ? 0.22 : 0.55) : (deep ? 0.18 : 0.50);
  final c1 = Color.alphaBlend(accent.withValues(alpha: t1), base)
      .withValues(alpha: 0.94);
  final c2 = Color.alphaBlend(p.panelTop.withValues(alpha: t2), base)
      .withValues(alpha: 0.94);
  final borderAlpha = (p.dark ? 0.42 : 0.32) + (hover ? 0.38 : 0) + 0.5 * glow;
  final glowAlpha = (hover ? 0.34 : 0.18) * (p.dark ? 1 : 0.6) + 0.45 * glow;
  return BoxDecoration(
    borderRadius: BorderRadius.circular(AppRadius.panel),
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [c1, c2],
    ),
    border: Border.all(
      color: accent.withValues(alpha: _a(borderAlpha)),
      width: 1 + 2 * glow,
    ),
    boxShadow: [
      BoxShadow(
        color: accent.withValues(alpha: _a(glowAlpha)),
        blurRadius: (hover ? 38 : 28) + 26 * glow,
        offset: const Offset(0, 8),
      ),
      BoxShadow(
        color: Colors.black.withValues(alpha: p.dark ? 0.40 : 0.07),
        blurRadius: 18,
        offset: const Offset(0, 6),
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
/// Page background: soft gradient with violet lighting around the top and
/// edges, plus faint waves. Follows the dark / light theme.
class AtmosphereBackground extends StatelessWidget {
  const AtmosphereBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: CustomPaint(
          painter: _AtmospherePainter(Palette.of(context)), child: child),
    );
  }
}

class _AtmospherePainter extends CustomPainter {
  const _AtmospherePainter(this.p);
  final Palette p;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final k = p.dark ? 1.0 : 0.35; // lighting is subtler in light mode

    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: p.bgGradient,
        ).createShader(rect),
    );

    void glow(Offset center, double radius, Color color) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    glow(Offset(size.width * 0.80, -size.height * 0.04), size.width * 0.50,
        AppColors.primary.withValues(alpha: 0.34 * k));
    glow(Offset(size.width * 0.15, -size.height * 0.06), size.width * 0.35,
        AppColors.violet.withValues(alpha: 0.10 * k));
    glow(Offset(-size.width * 0.04, size.height * 0.75), size.width * 0.32,
        AppColors.primary.withValues(alpha: 0.20 * k));
    glow(Offset(size.width * 1.03, size.height * 0.85), size.width * 0.32,
        AppColors.primary.withValues(alpha: 0.18 * k));

    for (var i = 0; i < 4; i++) {
      final y = size.height * (0.05 + i * 0.04);
      final path = Path()
        ..moveTo(0, y + 30)
        ..cubicTo(size.width * 0.25, y - 50 + i * 8, size.width * 0.5, y + 70,
            size.width * 0.75, y - 10)
        ..cubicTo(size.width * 0.88, y - 45, size.width * 0.96, y - 20,
            size.width, y - 60);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = AppColors.violet.withValues(alpha: (0.09 - i * 0.018) * k),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AtmospherePainter old) => old.p != p;
}

// ---------------------------------------------------------------------------
/// Soft curved accent in the lower-right corner of a panel.
class _CurvePainter extends CustomPainter {
  const _CurvePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final curve = Path()
      ..moveTo(w * 0.30, h)
      ..cubicTo(w * 0.55, h * 0.60, w * 0.78, h * 1.00, w, h * 0.52);

    final fill = Path.from(curve)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [color.withValues(alpha: 0.0), color.withValues(alpha: 0.26)],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );
    canvas.drawPath(
      curve,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = color.withValues(alpha: 0.50),
    );
  }

  @override
  bool shouldRepaint(covariant _CurvePainter old) => old.color != color;
}

/// A [cardDecoration] panel with the curved accent and a smooth hover lift.
/// Pass [pulse] (0..1, repeating) to make the border and glow throb in
/// [pulseColor]; used for the High alert.
class GlassPanel extends StatefulWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.accent = AppColors.violet,
    this.padding = const EdgeInsets.all(20),
    this.pulse,
    this.pulseColor,
  });

  final Widget child;
  final Color accent;
  final EdgeInsets padding;
  final Animation<double>? pulse;
  final Color? pulseColor;

  @override
  State<GlassPanel> createState() => _GlassPanelState();
}

class _GlassPanelState extends State<GlassPanel> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final pulsing = widget.pulse != null;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedBuilder(
        animation: widget.pulse ?? kAlwaysDismissedAnimation,
        builder: (context, _) {
          final glow = pulsing ? widget.pulse!.value : 0.0;
          final accent =
              pulsing ? (widget.pulseColor ?? widget.accent) : widget.accent;
          return AnimatedContainer(
            // No implicit animation while pulsing, or the two would fight.
            duration:
                pulsing ? Duration.zero : const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            transform: Matrix4.translationValues(0, _hover ? -3 : 0, 0),
            decoration:
                cardDecoration(p, accent: accent, hover: _hover, glow: glow),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.panel - 1),
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  Positioned.fill(
                    child: CustomPaint(painter: _CurvePainter(accent)),
                  ),
                  Padding(padding: widget.padding, child: widget.child),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
/// Shimmering placeholder shown while the first data is loading.
class SkeletonBox extends StatefulWidget {
  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = AppRadius.inner,
  });
  final double? width;
  final double height;
  final double radius;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final base = p.text.withValues(alpha: 0.07);
    final hi = p.text.withValues(alpha: 0.17);
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              begin: Alignment(-2 + 4 * t, 0),
              end: Alignment(-1 + 4 * t, 0),
              colors: [base, hi, base],
              stops: const [0.0, 0.5, 1.0],
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
/// Soft red glow that breathes in from the screen edges while the High alert
/// is active. [pulse] is 0..1 and repeating; there is no hard border, the red
/// simply fades out toward the middle of the screen.
class AlertGlow extends StatelessWidget {
  const AlertGlow({super.key, required this.pulse});
  final Animation<double> pulse;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: pulse,
          builder: (context, _) => CustomPaint(
            size: Size.infinite,
            painter: _AlertGlowPainter(pulse.value),
          ),
        ),
      );
}

class _AlertGlowPainter extends CustomPainter {
  const _AlertGlowPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // Strength at the corners; the edges are softer, the middle is clear.
    final a = 0.14 + 0.34 * t;
    final red = AppColors.poor;
    // An ellipse that passes through the corners, so the glow follows the
    // screen shape instead of being a circle.
    final matrix = Matrix4.diagonal3Values(
        size.width / 2 * 1.42, size.height / 2 * 1.42, 1)
      ..setTranslationRaw(size.width / 2, size.height / 2, 0);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          1,
          [
            red.withValues(alpha: 0),
            red.withValues(alpha: 0),
            red.withValues(alpha: a * 0.35),
            red.withValues(alpha: a),
          ],
          const [0.0, 0.50, 0.78, 1.0],
          ui.TileMode.clamp,
          matrix.storage,
        ),
    );
  }

  @override
  bool shouldRepaint(covariant _AlertGlowPainter old) => old.t != t;
}

/// Width of the header's connection indicator. It never changes, so the
/// buttons beside it stay put as the label changes between "Live",
/// "Waiting" and "Disconnected".
const double kConnectionWidth = 120;

class ConnectionIndicator extends StatelessWidget {
  const ConnectionIndicator(this.conn, {super.key, this.color});
  final Conn conn;

  /// Text color override (the header turns white during an alert).
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final (dot, label) = switch (conn) {
      Conn.live => (AppColors.good, 'Live'),
      Conn.waiting => (AppColors.moderate, 'Waiting'),
      Conn.disconnected => (AppColors.poor, 'Disconnected'),
    };
    return SizedBox(
      width: kConnectionWidth,
      height: 24,
      child: Row(children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: dot,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(color: dot.withValues(alpha: 0.85), blurRadius: 12),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.centerLeft,
              children: [...previous, if (current != null) current],
            ),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.18),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: FittedBox(
              key: ValueKey(conn),
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  color: color ?? p.text,
                  fontWeight: FontWeight.w600,
                  fontSize: AppType.body,
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
class MetricCard extends StatelessWidget {
  const MetricCard({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.unit,
    this.footnote,
    this.loading = false,
    this.compact = false,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final String unit;
  final String? footnote;
  final bool loading;

  /// Phone-sized layout: smaller type and padding.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final box = compact ? 40.0 : 46.0;
    final iconColor = p.dark
        ? Color.lerp(color, Colors.white, 0.28)!
        : Color.lerp(color, Colors.black, 0.15)!;
    return GlassPanel(
      accent: color,
      padding: EdgeInsets.symmetric(
          vertical: compact ? 14 : 18, horizontal: compact ? 10 : 14),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: box,
              height: box,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadius.inner),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    color.withValues(alpha: 0.38),
                    color.withValues(alpha: 0.10),
                  ],
                ),
                border: Border.all(color: color.withValues(alpha: 0.55)),
                boxShadow: [
                  BoxShadow(
                      color: color.withValues(alpha: p.dark ? 0.38 : 0.20),
                      blurRadius: 20),
                ],
              ),
              child: Icon(icon, color: iconColor, size: compact ? 22 : 24),
            ),
            SizedBox(height: compact ? 8 : 10),
            Text(label,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: p.text,
                    fontSize: compact ? AppType.body : AppType.lead,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2)),
            const SizedBox(height: 4),
            if (loading)
              SkeletonBox(
                  width: compact ? 80 : 100, height: compact ? 34 : 40)
            else
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(value,
                    style: TextStyle(
                        fontSize: AppType.value(compact),
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                        height: 1.05,
                        fontFeatures: AppType.tabular,
                        color: p.text)),
              ),
            const SizedBox(height: 2),
            Text(unit,
                style: TextStyle(
                    color: p.muted,
                    fontSize: compact ? AppType.caption : AppType.body)),
            if (footnote != null) ...[
              const SizedBox(height: 6),
              Text(footnote!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.muted, fontSize: AppType.caption)),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
class StatusCard extends StatelessWidget {
  const StatusCard({
    super.key,
    required this.level,
    required this.reading,
    required this.forecast,
    this.pulse,
    this.loading = false,
    this.compact = false,
  });

  final Level? level;
  final Reading? reading;
  final Forecast? forecast;

  /// Non-null only while the High alert is active.
  final Animation<double>? pulse;
  final bool loading;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final (color, label, blurb, icon) = switch (level) {
      Level.low => (
          AppColors.good,
          'LOW',
          "Readings are in the prototype's low range.",
          Icons.check_circle_rounded
        ),
      Level.moderate => (
          AppColors.moderate,
          'MODERATE',
          'Readings are elevated. Keep an eye on them.',
          Icons.warning_amber_rounded
        ),
      Level.high => (
          AppColors.poor,
          'HIGH',
          'Readings are high. Ventilate the area.',
          Icons.warning_rounded
        ),
      null => (
          const Color(0xFF6E6A91),
          'NO DATA',
          'Waiting for sensor data...',
          Icons.hourglass_empty_rounded
        ),
    };

    final f = forecast;
    final (trendIcon, trendText) = switch (f?.trend) {
      Trend.rising => (Icons.trending_up, 'Rising'),
      Trend.falling => (Icons.trending_down, 'Falling'),
      Trend.stable => (Icons.trending_flat, 'Stable'),
      null => (Icons.hourglass_empty, 'Not enough data yet'),
    };

    final divider = Divider(height: 30, color: p.line);

    Widget pill(double glow) => Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(
              vertical: compact ? 14 : 18, horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.inner),
            gradient: LinearGradient(colors: [
              Color.lerp(color, Colors.black, 0.35)!,
              color,
              Color.lerp(color, Colors.white, 0.10 + 0.12 * glow)!,
            ]),
            border: Border.all(
                color: Colors.white.withValues(alpha: _a(0.22 + 0.4 * glow)),
                width: 1 + 2 * glow),
            boxShadow: [
              BoxShadow(
                  color: color.withValues(alpha: _a(0.50 + 0.4 * glow)),
                  blurRadius: 28 + 36 * glow,
                  spreadRadius: 6 * glow,
                  offset: const Offset(0, 6)),
            ],
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, color: Colors.white, size: compact ? 22 : 26),
              SizedBox(width: compact ? 10 : 14),
              Text(label,
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: AppType.status(compact),
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5)),
            ]),
          ),
        );

    return GlassPanel(
      accent: AppColors.violet,
      pulse: pulse,
      pulseColor: AppColors.poor,
      padding: EdgeInsets.all(compact ? 16 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Status',
              style: TextStyle(
                  fontSize: AppType.title(compact),
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                  color: p.text)),
          const SizedBox(height: 12),
          if (loading)
            SkeletonBox(height: compact ? 56 : 64)
          else
            AnimatedBuilder(
              animation: pulse ?? kAlwaysDismissedAnimation,
              builder: (context, _) => pill(pulse?.value ?? 0.0),
            ),
          const SizedBox(height: 12),
          Text(blurb,
              style: TextStyle(color: p.muted, fontSize: AppType.body)),
          divider,
          // Outlook: inset panel.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.inner),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  p.panelTop.withValues(alpha: p.dark ? 0.55 : 0.70),
                  p.surfaceDeep.withValues(alpha: 0.85),
                ],
              ),
              border:
                  Border.all(color: AppColors.violet.withValues(alpha: 0.28)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    'Outlook (next ${AppConfig.forecastMinutes.toStringAsFixed(0)} min)',
                    style: TextStyle(
                        fontSize: AppType.lead,
                        fontWeight: FontWeight.w700,
                        color: p.text)),
                const SizedBox(height: 8),
                Row(children: [
                  Icon(trendIcon,
                      color: p.dark ? AppColors.violetLight : AppColors.primary,
                      size: 24),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      f == null
                          ? trendText
                          : '$trendText  ·  est. ${Metric.pm25.format(f.projected)} µg/m³',
                      style: TextStyle(
                          fontSize: AppType.lead,
                          fontWeight: FontWeight.w600,
                          fontFeatures: AppType.tabular,
                          color: p.text),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                Text(
                  'Estimate from a straight-line trend of recent PM2.5 readings. '
                  'Not a validated forecast.',
                  style: TextStyle(color: p.muted, fontSize: AppType.caption),
                ),
              ],
            ),
          ),
          divider,
          Text(
            'Prototype categories, not an official air-quality rating. '
            'PM2.5: Moderate ≥ ${AppConfig.pm25Moderate.toStringAsFixed(0)}, '
            'High ≥ ${AppConfig.pm25High.toStringAsFixed(0)} µg/m³.',
            style: TextStyle(color: p.muted, fontSize: AppType.caption),
          ),
          if (reading != null) ...[
            const SizedBox(height: 8),
            Text(
              'Last update: ${DateFormat('HH:mm:ss').format(reading!.time)}',
              style: TextStyle(
                  color: p.muted,
                  fontSize: AppType.caption,
                  fontFeatures: AppType.tabular),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
/// Averages neighbouring points so long ranges (24 h) stay light to draw.
List<FlSpot> _downsample(List<FlSpot> pts, int maxPoints) {
  if (pts.length <= maxPoints) return pts;
  final size = (pts.length / maxPoints).ceil();
  final out = <FlSpot>[];
  for (var i = 0; i < pts.length; i += size) {
    final end = min(i + size, pts.length);
    var sx = 0.0, sy = 0.0;
    for (var j = i; j < end; j++) {
      sx += pts[j].x;
      sy += pts[j].y;
    }
    final n = end - i;
    out.add(FlSpot(sx / n, sy / n));
  }
  return out;
}

class TrendChart extends StatelessWidget {
  const TrendChart({
    super.key,
    required this.history,
    required this.metric,
    required this.forecast,
    required this.rangeMinutes,
    this.height = 300,
    this.loading = false,
  });

  final List<Reading> history;
  final Metric metric;
  final Forecast? forecast;

  /// How much history to show, in minutes (30, 60, 1440...).
  final int rangeMinutes;
  final double height;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);

    if (loading) {
      return SkeletonBox(height: height);
    }

    final refMs = history.isEmpty ? 0 : history.last.timestamp;
    final raw = <FlSpot>[];
    for (final r in history) {
      final v = metric.valueOf(r);
      if (v == null) continue;
      final x = (r.timestamp - refMs) / 60000.0;
      if (x < -rangeMinutes) continue;
      raw.add(FlSpot(x, v));
    }
    final spots = _downsample(raw, 240);

    if (spots.length < 2) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text('No history yet for this time range.',
              style: TextStyle(color: p.muted, fontSize: AppType.lead)),
        ),
      );
    }

    // The dashed estimate only makes sense on the short views.
    final f = rangeMinutes <= 60 ? forecast : null;
    final estSpots = f == null
        ? <FlSpot>[]
        : f.points.map((pt) => FlSpot(pt.$1, pt.$2)).toList();

    final minX = spots.first.x;
    final maxX = estSpots.isEmpty ? 0.0 : estSpots.last.x;
    final span = maxX - minX;
    final interval = span <= 0 ? 1.0 : span / 5;

    String timeLabel(double x) => DateFormat('HH:mm').format(
        DateTime.fromMillisecondsSinceEpoch(refMs + (x * 60000).round()));

    final lineColor =
        Color.lerp(metric.color, p.dark ? Colors.white : Colors.black, 0.12)!;
    final glowLine = Shadow(
      color: metric.color.withValues(alpha: p.dark ? 0.75 : 0.35),
      blurRadius: 14,
      offset: const Offset(0, 4),
    );
    final axisStyle = Theme.of(context).textTheme.labelSmall!.copyWith(
        fontSize: AppType.caption,
        color: p.muted,
        fontWeight: FontWeight.w500,
        fontFeatures: AppType.tabular);

    return SizedBox(
      height: height,
      child: LineChart(
        LineChartData(
          minX: minX,
          maxX: maxX,
          minY: metric == Metric.temperature ? null : 0.0,
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => p.tooltip,
            ),
          ),
          gridData: FlGridData(
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) =>
                FlLine(color: p.line, strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 44,
                getTitlesWidget: (v, meta) => SideTitleWidget(
                  axisSide: meta.axisSide,
                  child: Text(meta.formattedValue, style: axisStyle),
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 32,
                interval: interval,
                getTitlesWidget: (v, meta) => SideTitleWidget(
                  axisSide: meta.axisSide,
                  child: Text(timeLabel(v), style: axisStyle),
                ),
              ),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              curveSmoothness: 0.15,
              preventCurveOverShooting: true,
              color: lineColor,
              barWidth: 3.5,
              shadow: glowLine,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    metric.color.withValues(alpha: 0.45),
                    metric.color.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
            if (estSpots.length == 2)
              LineChartBarData(
                spots: estSpots,
                color: lineColor,
                barWidth: 3.5,
                shadow: glowLine,
                dashArray: [6, 5],
                dotData: const FlDotData(show: false),
              ),
          ],
        ),
      ),
    );
  }
}
