import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'dashboard_page.dart';
import 'firebase_options.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String? firebaseError;
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    // Not configured yet (or offline): the dashboard still runs in Demo mode.
    firebaseError = e.toString();
  }
  runApp(AirSenseApp(firebaseError: firebaseError));
}

class AirSenseApp extends StatefulWidget {
  const AirSenseApp({super.key, this.firebaseError});
  final String? firebaseError;

  @override
  State<AirSenseApp> createState() => _AirSenseAppState();
}

class _AirSenseAppState extends State<AirSenseApp>
    with SingleTickerProviderStateMixin {
  // The poster's bright sky and leafy greens are the default; dark mode
  // remains available from the header.
  final _themeMode = ValueNotifier<ThemeMode>(ThemeMode.light);
  late final _light = buildTheme(Brightness.light);
  late final _dark = buildTheme(Brightness.dark);
  final _appBoundaryKey = GlobalKey();
  // Created in initState (not lazily): a `late final` initializer would first
  // run inside dispose() when the theme was never switched, and creating a
  // ticker on a deactivated element throws.
  late final AnimationController _themeReveal;
  ui.Image? _oldThemeImage;
  Offset _themeRevealOrigin = Offset.zero;
  bool _themeRevealToDark = true;

  Future<void> _changeTheme(ThemeMode mode, Offset origin) async {
    if (_themeReveal.isAnimating || mode == _themeMode.value) return;

    ui.Image? oldImage;
    try {
      final boundary = _appBoundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary != null) {
        oldImage = await boundary.toImage(
          pixelRatio: View.of(context).devicePixelRatio,
        );
      }
    } catch (_) {
      // Theme switching still works if a browser cannot capture the old frame.
    }
    if (!mounted) {
      oldImage?.dispose();
      return;
    }

    _themeRevealOrigin = origin;
    _themeRevealToDark = mode == ThemeMode.dark;
    _themeMode.value = mode;
    if (oldImage == null) return;

    setState(() => _oldThemeImage = oldImage);
    await _themeReveal.forward(from: 0);
    if (!mounted) {
      oldImage.dispose();
      return;
    }
    setState(() => _oldThemeImage = null);
    oldImage.dispose();
  }

  @override
  void initState() {
    super.initState();
    _themeReveal = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    );
  }

  @override
  void dispose() {
    _themeReveal.dispose();
    _oldThemeImage?.dispose();
    _themeMode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // This Stack sits above MaterialApp, so there is no Directionality yet:
    // give it an explicit text direction.
    return Stack(
      textDirection: TextDirection.ltr,
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          key: _appBoundaryKey,
          child: ValueListenableBuilder<ThemeMode>(
            valueListenable: _themeMode,
            builder: (context, mode, _) => MaterialApp(
              title: 'AirSense AI',
              debugShowCheckedModeBanner: false,
              theme: _light,
              darkTheme: _dark,
              themeMode: mode,
              // No cross-fade: the reveal below is the transition, so the
              // area it uncovers must already be the finished new theme.
              themeAnimationDuration: Duration.zero,
              home: DashboardPage(
                onThemeChange: _changeTheme,
                firebaseError: widget.firebaseError,
              ),
            ),
          ),
        ),
        if (_oldThemeImage case final image?)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _themeReveal,
                builder: (context, _) => CustomPaint(
                  painter: _OldThemeRevealPainter(
                    image: image,
                    origin: _themeRevealOrigin,
                    progress:
                        Curves.easeInOutCubic.transform(_themeReveal.value),
                    toDark: _themeRevealToDark,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Paints the OLD theme (a snapshot) over the live, already-switched app and
/// melts a soft-edged hole in it that grows from the theme button. A glowing
/// ring rides the edge of the hole (violet going to dark, warm amber going to
/// light), and a short flash blooms at the button when it starts.
class _OldThemeRevealPainter extends CustomPainter {
  const _OldThemeRevealPainter({
    required this.image,
    required this.origin,
    required this.progress,
    required this.toDark,
  });

  final ui.Image image;
  final Offset origin;
  final double progress; // 0..1, already eased
  final bool toDark;

  /// Width of the soft edge, in logical pixels.
  static const _feather = 140.0;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final farthest = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ].map((corner) => (corner - origin).distance).reduce(math.max);

    // The hole grows past the farthest corner so the soft edge leaves the
    // screen completely by the end.
    final radius = (farthest + _feather) * progress;
    final glow = toDark ? const Color(0xFF8B5CF6) : const Color(0xFFFFB84D);

    // 1. Old theme with a feathered hole: dstOut removes the old pixels where
    //    the gradient is opaque and keeps them where it is transparent.
    canvas.saveLayer(rect, Paint());
    paintImage(
      canvas: canvas,
      rect: rect,
      image: image,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
    );
    if (radius > 0) {
      final solid = ((radius - _feather) / radius).clamp(0.0, 1.0);
      canvas.drawRect(
        rect,
        Paint()
          ..blendMode = BlendMode.dstOut
          ..shader = ui.Gradient.radial(
            origin,
            radius,
            const [Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
            [0.0, solid, 1.0],
          ),
      );
    }
    canvas.restore();

    if (progress <= 0 || progress >= 1) return;
    final fade = 1 - progress;

    // 2. Glowing ring riding the middle of the soft edge.
    final ringRadius = radius - _feather * 0.45;
    if (ringRadius > 0) {
      canvas.drawCircle(
        origin,
        ringRadius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14
          ..color = glow.withValues(alpha: 0.38 * fade)
          ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 18),
      );
      canvas.drawCircle(
        origin,
        ringRadius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white.withValues(alpha: 0.5 * fade)
          ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 1.5),
      );
    }

    // 3. Short bloom at the button right as the reveal starts.
    final burst = (1 - progress / 0.35).clamp(0.0, 1.0);
    if (burst > 0) {
      canvas.drawCircle(
        origin,
        26 + 90 * (1 - burst),
        Paint()
          ..color = glow.withValues(alpha: 0.6 * burst)
          ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 24),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _OldThemeRevealPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.origin != origin ||
      oldDelegate.progress != progress ||
      oldDelegate.toDark != toDark;
}
