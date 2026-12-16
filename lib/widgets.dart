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
  final t1 = p.dark ? (deep ? 0.10 : 0.24) : (deep ? 0.01 : 0.025);
  final t2 = p.dark ? (deep ? 0.22 : 0.55) : (deep ? 0.06 : 0.10);
  final c1 = Color.alphaBlend(accent.withValues(alpha: t1), base)
      .withValues(alpha: p.dark ? 0.94 : 0.97);
  final c2 = Color.alphaBlend(p.panelTop.withValues(alpha: t2), base)
      .withValues(alpha: p.dark ? 0.94 : 0.97);
  final borderAlpha = (p.dark ? 0.42 : 0.24) + (hover ? 0.38 : 0) + 0.5 * glow;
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
/// Page background: airy blue-to-green gradient with soft organic waves.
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
    final k = p.dark ? 0.42 : 0.72;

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
        const Color(0xFF35B968).withValues(alpha: 0.24 * k));
    glow(Offset(size.width * 0.15, -size.height * 0.06), size.width * 0.35,
        const Color(0xFF62BDE8).withValues(alpha: 0.27 * k));
    glow(Offset(-size.width * 0.04, size.height * 0.75), size.width * 0.32,
        const Color(0xFF42B96A).withValues(alpha: 0.20 * k));
    glow(Offset(size.width * 1.03, size.height * 0.85), size.width * 0.32,
        const Color(0xFF78CFEA).withValues(alpha: 0.22 * k));

    // Broad, translucent leaf-like sweeps add depth without competing with
    // the charts and readings.
    final organic = Paint()
      ..color = const Color(0xFF38AE85).withValues(alpha: 0.055 * k);
    final sweep = Path()
      ..moveTo(size.width * 0.62, size.height)
      ..cubicTo(size.width * 0.76, size.height * 0.78,
          size.width * 0.76, size.height * 0.60, size.width, size.height * 0.50)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(sweep, organic);

    final sweep2 = Path()
      ..moveTo(0, size.height * 0.12)
      ..cubicTo(size.width * 0.20, size.height * 0.20,
          size.width * 0.23, size.height * 0.34, 0, size.height * 0.48)
      ..close();
    canvas.drawPath(sweep2, organic);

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
/// A restrained, pulsing edge glow for the current air-quality level.
/// [pulse] is 0..1 and repeating. The glow hugs the edge and does not wash
/// across the dashboard cards.
class AlertGlow extends StatelessWidget {
  const AlertGlow({super.key, required this.pulse, this.color = AppColors.poor});
  final Animation<double> pulse;
  final Color color;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: pulse,
          builder: (context, _) => CustomPaint(
            size: Size.infinite,
            painter: _AlertGlowPainter(pulse.value, color),
          ),
        ),
      );
}

class _AlertGlowPainter extends CustomPainter {
  const _AlertGlowPainter(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // Keep a clearly visible color band at the edge, with a soft falloff that
    // reaches only a short distance into the page.
    final alpha = 0.50 + 0.34 * t;
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRect(rect);

    // Radial blooms stay in the four outer corners and fade quickly inward.
    final radius = 112.0;
    final cornerAlpha = 0.22 + 0.14 * t;
    final corners = <(Offset, Rect)>[
      (Offset.zero, Rect.fromLTWH(0, 0, radius, radius)),
      (Offset(size.width, 0), Rect.fromLTWH(size.width - radius, 0, radius, radius)),
      (Offset(0, size.height), Rect.fromLTWH(0, size.height - radius, radius, radius)),
      (Offset(size.width, size.height), Rect.fromLTWH(size.width - radius, size.height - radius, radius, radius)),
    ];
    for (final (center, bounds) in corners) {
      canvas.save();
      canvas.clipRect(bounds);
      canvas.drawRect(
        bounds,
        Paint()
          ..shader = ui.Gradient.radial(
            center,
            radius,
            [
              color.withValues(alpha: cornerAlpha),
              color.withValues(alpha: cornerAlpha * 0.32),
              color.withValues(alpha: 0),
            ],
            const [0, 0.42, 1],
            ui.TileMode.clamp,
          ),
      );
      canvas.restore();
    }

    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(4), const Radius.circular(22)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 16
        ..color = color.withValues(alpha: alpha)
        ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 18),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AlertGlowPainter old) =>
      old.t != t || old.color != color;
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
    this.forecastLow,
    this.forecastHigh,
    this.forecastLabel = 'Forecast (next 5 min)',
    required this.rangeMinutes,
    this.height = 300,
    this.loading = false,
  });

  final List<Reading> history;
  final Metric metric;
  final Forecast? forecast;

  /// Likely range at the end of the forecast (draws a shaded band), and the
  /// label shown for the dashed line.
  final double? forecastLow;
  final double? forecastHigh;
  final String forecastLabel;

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

    final hasBand = estSpots.length == 2 &&
        forecastLow != null &&
        forecastHigh != null;
    final bandStart = hasBand ? estSpots.first : FlSpot.nullSpot;
    final bandEndX = hasBand ? estSpots.last.x : 0.0;

    final chart = SizedBox(
      height: height,
      child: LineChart(
        LineChartData(
          minX: minX,
          maxX: maxX,
          minY: metric == Metric.temperature ? null : 0.0,
          betweenBarsData: [
            if (hasBand)
              BetweenBarsData(
                fromIndex: 2,
                toIndex: 3,
                color: lineColor.withValues(alpha: p.dark ? 0.28 : 0.2),
              ),
          ],
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => p.tooltip,
              // The two invisible band edges should not show a tooltip.
              getTooltipItems: (touched) => [
                for (final s in touched)
                  s.barIndex >= 2 && hasBand
                      ? null
                      : LineTooltipItem(
                          s.y.toStringAsFixed(1),
                          TextStyle(
                              color: s.bar.color ?? Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 14),
                        ),
              ],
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
            // Invisible edges of the shaded "likely range" band (indexes 2, 3).
            if (hasBand) ...[
              LineChartBarData(
                spots: [
                  bandStart,
                  FlSpot(bandEndX, max(0.0, forecastLow!)),
                ],
                color: Colors.transparent,
                barWidth: 0,
                dotData: const FlDotData(show: false),
              ),
              LineChartBarData(
                spots: [
                  bandStart,
                  FlSpot(bandEndX, forecastHigh!),
                ],
                color: Colors.transparent,
                barWidth: 0,
                dotData: const FlDotData(show: false),
              ),
            ],
          ],
        ),
      ),
    );

    // Label the lines on the chart itself instead of in small caption text.
    if (estSpots.length != 2) return chart;
    final legendStyle = TextStyle(
        color: p.text, fontSize: 14, fontWeight: FontWeight.w600);
    Widget dashed() => Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            Container(
                width: 6,
                height: 3,
                decoration: BoxDecoration(
                    color: lineColor, borderRadius: BorderRadius.circular(2))),
          ],
        ]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(spacing: 18, runSpacing: 6, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 20,
                height: 3,
                decoration: BoxDecoration(
                    color: lineColor, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 7),
            Text('Measured', style: legendStyle),
          ]),
          Row(mainAxisSize: MainAxisSize.min, children: [
            dashed(),
            const SizedBox(width: 7),
            Text(forecastLabel, style: legendStyle),
          ]),
          if (hasBand)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                  width: 20,
                  height: 10,
                  decoration: BoxDecoration(
                      color: lineColor.withValues(alpha: p.dark ? 0.4 : 0.3),
                      borderRadius: BorderRadius.circular(3))),
              const SizedBox(width: 7),
              Text('Likely range', style: legendStyle),
            ]),
        ]),
        const SizedBox(height: 10),
        chart,
      ],
    );
  }
}
