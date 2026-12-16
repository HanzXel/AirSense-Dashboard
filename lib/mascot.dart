import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'config.dart';
import 'mascot_advisor.dart';
import 'services/assistant_service.dart';
import 'theme.dart';

/// "Airy", the dashboard's air-quality buddy.
///
/// A little droplet in the corner whose face follows the air quality, with a
/// speech bubble that explains the conditions and the forecast in plain words.
/// Tap the droplet (or "Next tip") for the next message. Everything is written
/// from the live values on screen by [mascotAdviceFor]; there is no AI model,
/// server or API key involved.
class AirMascot extends StatefulWidget {
  const AirMascot({
    super.key,
    this.snapshot = const AssistantSnapshot(),
    this.alignLeft = false,
  });

  /// What the dashboard is showing right now.
  final AssistantSnapshot snapshot;

  /// Sit in the bottom-left corner instead of the bottom-right, so Airy does
  /// not cover the "Ask AirSense" button.
  final bool alignLeft;

  @override
  State<AirMascot> createState() => _AirMascotState();
}

class _AirMascotState extends State<AirMascot>
    with SingleTickerProviderStateMixin {
  /// Idle animation (gentle bobbing and blinking). One loop = 4 seconds.
  late final AnimationController _life =
      AnimationController(vsync: this, duration: const Duration(seconds: 4));

  bool _bubbleOpen = true;
  int _index = 0;
  String? _headlineId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Respect "reduce motion": keep the mascot still.
    if (MediaQuery.disableAnimationsOf(context)) {
      _life.stop();
    } else if (!_life.isAnimating) {
      _life.repeat();
    }
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  static Color _moodColor(MascotMood m) => switch (m) {
        MascotMood.happy => AppColors.good,
        MascotMood.neutral => const Color(0xFF39B5A6),
        MascotMood.worried => AppColors.moderate,
        MascotMood.alert => AppColors.poor,
        MascotMood.sleepy => const Color(0xFF8AA6A8),
      };

  void _next(int count) => setState(() => _index = (_index + 1) % count);

  void _onMascotTap(int count) {
    setState(() {
      if (!_bubbleOpen) {
        _bubbleOpen = true;
      } else {
        _index = (_index + 1) % count;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final advice = mascotAdviceFor(widget.snapshot);

    // A new situation (say, Moderate -> High) goes back to the headline and
    // pops the bubble open, so important changes are not missed.
    if (advice.headlineId != _headlineId) {
      _headlineId = advice.headlineId;
      _index = 0;
      _bubbleOpen = true;
    }

    final tips = advice.tips;
    final i = math.min(_index, tips.length - 1);
    final tip = tips[i];
    final mood = advice.mood;
    final color = _moodColor(mood);

    return LayoutBuilder(builder: (context, c) {
      final compact = c.maxWidth < 520;
      final edge = compact ? 12.0 : 24.0;
      final size = compact ? 64.0 : 78.0;
      final bubbleMax = math.max(160.0, math.min(300.0, c.maxWidth - edge * 2));

      return Stack(children: [
        Positioned(
          left: widget.alignLeft ? edge : null,
          right: widget.alignLeft ? null : edge,
          bottom: edge,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: widget.alignLeft
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.end,
              children: [
                if (_bubbleOpen) ...[
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: KeyedSubtree(
                      key: ValueKey('tip-$i'),
                      child: _bubble(
                          p, color, tip, i, tips.length, bubbleMax, size),
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Semantics(
                  button: true,
                  label: 'Airy, the air-quality buddy. ${tip.text}',
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () => _onMascotTap(tips.length),
                      child: AnimatedBuilder(
                        animation: _life,
                        builder: (context, _) {
                          final t = _life.value;
                          final alert = mood == MascotMood.alert;
                          final dy =
                              -math.sin(t * 2 * math.pi) * (alert ? 4.0 : 2.5);
                          final dx =
                              alert ? math.sin(t * 2 * math.pi * 8) * 1.5 : 0.0;
                          return Transform.translate(
                            offset: Offset(dx, dy),
                            child: CustomPaint(
                              size: Size(size, size * 1.12),
                              painter: _MascotPainter(
                                  mood: mood, color: color, t: t),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ]);
    });
  }

  Widget _bubble(Palette p, Color color, MascotTip tip, int i, int count,
      double maxWidth, double mascotSize) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          widget.alignLeft ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(AppRadius.panel),
              border: Border.all(color: color.withValues(alpha: 0.7), width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.22),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(children: [
                  Expanded(
                    child: Text('AIRY · AIR BUDDY',
                        style: TextStyle(
                            color: p.muted,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7)),
                  ),
                  IconButton(
                    tooltip: 'Hide message',
                    onPressed: () => setState(() => _bubbleOpen = false),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    constraints:
                        const BoxConstraints.tightFor(width: 28, height: 28),
                    iconSize: 18,
                    icon: Icon(Icons.close_rounded, color: p.muted),
                  ),
                ]),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(tip.text,
                      style: TextStyle(
                          color: p.text,
                          fontSize: AppType.body,
                          height: 1.4)),
                ),
                const SizedBox(height: 6),
                Row(children: [
                  Text('${i + 1} of $count',
                      style: TextStyle(color: p.muted, fontSize: 11)),
                  const Spacer(),
                  if (count > 1)
                    TextButton(
                      onPressed: () => _next(count),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        minimumSize: const Size(0, 28),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        foregroundColor: AppColors.primary,
                      ),
                      child: const Text('Next tip',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700)),
                    ),
                ]),
              ],
            ),
          ),
        ),
        // Tail pointing down at the mascot.
        Padding(
          padding: widget.alignLeft
              ? EdgeInsets.only(left: mascotSize * 0.36)
              : EdgeInsets.only(right: mascotSize * 0.36),
          child: Transform.translate(
            offset: const Offset(0, -1.5),
            child: CustomPaint(
              size: const Size(16, 9),
              painter: _TailPainter(fill: p.surface, border: color),
            ),
          ),
        ),
      ],
    );
  }
}

/// Little triangle under the speech bubble.
class _TailPainter extends CustomPainter {
  _TailPainter({required this.fill, required this.border});
  final Color fill;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    final edges = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, 0);
    canvas.drawPath(Path.from(edges)..close(), Paint()..color = fill);
    canvas.drawPath(
        edges,
        Paint()
          ..color = border.withValues(alpha: 0.7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(_TailPainter old) =>
      old.fill != fill || old.border != border;
}

/// Draws the droplet body and a face that matches [mood].
class _MascotPainter extends CustomPainter {
  _MascotPainter({required this.mood, required this.color, required this.t});

  final MascotMood mood;
  final Color color;

  /// Position in the 4-second idle loop, 0..1 (used for blinking).
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final r = w * 0.48;
    final cx = w / 2;
    final top = h * 0.03;
    final cy = h - r - h * 0.03;
    final span = cy - top;

    // Droplet: a pointed top blending into a round bottom.
    final body = Path()
      ..moveTo(cx, top)
      ..cubicTo(cx + r * 0.1, top + span * 0.35, cx + r, cy - span * 0.35,
          cx + r, cy)
      ..arcToPoint(Offset(cx - r, cy),
          radius: Radius.circular(r), clockwise: true)
      ..cubicTo(cx - r, cy - span * 0.35, cx - r * 0.1, top + span * 0.35, cx,
          top)
      ..close();

    canvas.drawShadow(body, Colors.black, 3, false);
    canvas.drawPath(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(color, Colors.white, 0.4)!, color],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );

    // Shine.
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(cx - r * 0.5, cy - r * 0.55),
          width: r * 0.2,
          height: r * 0.38),
      Paint()..color = Colors.white.withValues(alpha: 0.4),
    );

    // Face.
    const inkColor = Color(0xFF12334A);
    final ink = Paint()..color = inkColor;
    final line = Paint()
      ..color = inkColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.07
      ..strokeCap = StrokeCap.round;

    final eyeY = cy - r * 0.02;
    final eyeDx = r * 0.36;
    final eyeR = r * 0.13;
    final blinking = t > 0.93 && t < 0.97;
    final eyesClosed = mood == MascotMood.sleepy || blinking;

    for (final side in const [-1.0, 1.0]) {
      final ex = cx + side * eyeDx;
      if (eyesClosed) {
        canvas.drawArc(
          Rect.fromCenter(
              center: Offset(ex, eyeY), width: eyeR * 2, height: eyeR * 1.6),
          0,
          math.pi,
          false,
          line,
        );
      } else {
        final big = mood == MascotMood.alert;
        canvas.drawCircle(Offset(ex, eyeY), big ? eyeR * 1.25 : eyeR, ink);
        canvas.drawCircle(Offset(ex + eyeR * 0.3, eyeY - eyeR * 0.3),
            eyeR * 0.35, Paint()..color = Colors.white);
      }
      // Raised inner brows look worried.
      if (mood == MascotMood.worried || mood == MascotMood.alert) {
        final outerX = ex + side * eyeR * 1.1;
        final innerX = ex - side * eyeR * 1.1;
        canvas.drawLine(Offset(outerX, eyeY - eyeR * 1.9),
            Offset(innerX, eyeY - eyeR * 2.8), line);
      }
    }

    final mouthY = cy + r * 0.38;
    final mouthW = r * 0.5;
    switch (mood) {
      case MascotMood.happy:
        canvas.drawArc(
          Rect.fromCenter(
              center: Offset(cx, mouthY - r * 0.08),
              width: mouthW,
              height: r * 0.34),
          0,
          math.pi,
          false,
          line,
        );
        final cheek = Paint()..color = const Color(0x55FF6B81);
        canvas.drawCircle(Offset(cx - r * 0.62, mouthY - r * 0.12), r * 0.1, cheek);
        canvas.drawCircle(Offset(cx + r * 0.62, mouthY - r * 0.12), r * 0.1, cheek);
      case MascotMood.neutral:
      case MascotMood.sleepy:
        canvas.drawLine(Offset(cx - mouthW * 0.3, mouthY),
            Offset(cx + mouthW * 0.3, mouthY), line);
      case MascotMood.worried:
        canvas.drawArc(
          Rect.fromCenter(
              center: Offset(cx, mouthY + r * 0.1),
              width: mouthW * 0.8,
              height: r * 0.26),
          math.pi,
          math.pi,
          false,
          line,
        );
      case MascotMood.alert:
        canvas.drawOval(
          Rect.fromCenter(
              center: Offset(cx, mouthY),
              width: r * 0.22,
              height: r * 0.3),
          ink,
        );
    }

    if (mood == MascotMood.sleepy) {
      final z = TextPainter(
        text: TextSpan(
          text: 'z',
          style: TextStyle(
              color: inkColor.withValues(alpha: 0.6),
              fontSize: r * 0.45,
              fontWeight: FontWeight.w800),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      z.paint(canvas, Offset(cx + r * 0.55, top + span * 0.1));
    }
  }

  @override
  bool shouldRepaint(_MascotPainter old) =>
      old.mood != mood || old.color != color || old.t != t;
}
