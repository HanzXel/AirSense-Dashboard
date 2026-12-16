// Browser fullscreen. The real implementation needs package:web, which only
// compiles for the browser, so other platforms (such as `flutter test` on the
// Dart VM) get a no-op stub instead.
export 'fullscreen_stub.dart'
    if (dart.library.js_interop) 'fullscreen_web.dart';
