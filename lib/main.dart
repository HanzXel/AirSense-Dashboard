import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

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

class _AirSenseAppState extends State<AirSenseApp> {
  // Dark by default (best for a dim exhibit hall); toggled from the header.
  final _themeMode = ValueNotifier<ThemeMode>(ThemeMode.dark);
  late final _light = buildTheme(Brightness.light);
  late final _dark = buildTheme(Brightness.dark);

  @override
  void dispose() {
    _themeMode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: _themeMode,
      builder: (context, mode, _) => MaterialApp(
        title: 'AirSense AI',
        debugShowCheckedModeBanner: false,
        theme: _light,
        darkTheme: _dark,
        themeMode: mode,
        home: DashboardPage(
          themeMode: _themeMode,
          firebaseError: widget.firebaseError,
        ),
      ),
    );
  }
}
