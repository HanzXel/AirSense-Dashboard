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
  // Dark by default (best for a dim exhibit hall); toggled from the header.
  final _themeMode = ValueNotifier<ThemeMode>(ThemeMode.dark);
  late final _light = buildTheme(Brightness.light);
  late final _dark = buildTheme(Brightness.dark);
  final _appBoundaryKey = GlobalKey();
  late final _themeReveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
  );
  ui.Image? _oldThemeImage;
  Offset _themeRevealOrigin = Offset.zero;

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
  void dispose() {
    _themeReveal.dispose();
    _oldThemeImage?.dispose();
    _themeMode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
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
                    progress: _themeReveal.value,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _OldThemeRevealPainter extends CustomPainter {
  const _OldThemeRevealPainter({
    required this.image,
    required this.origin,
    required this.progress,
  });

  final ui.Image image;
  final Offset origin;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final farthestCorner = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ].map((point) => (point - origin).distance).reduce(
          (a, b) => a > b ? a : b,
        );
    final reveal = Path()
      ..addOval(Rect.fromCircle(
        center: origin,
        radius: farthestCorner * progress,
      ));
    final oldFrame = Path.combine(
      PathOperation.difference,
      Path()..addRect(rect),
      reveal,
    );

    canvas.save();
    canvas.clipPath(oldFrame);
    paintImage(
      canvas: canvas,
      rect: rect,
      image: image,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OldThemeRevealPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.origin != origin ||
      oldDelegate.progress != progress;
}
