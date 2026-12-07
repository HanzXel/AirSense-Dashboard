import 'package:web/web.dart' as web;

/// Browser fullscreen (hides the tab bar and address bar), same effect as F11
/// but triggered from a button. Must be called from a user click.
bool get isFullscreen => web.document.fullscreenElement != null;

void toggleFullscreen() {
  if (isFullscreen) {
    web.document.exitFullscreen();
  } else {
    web.document.documentElement?.requestFullscreen();
  }
}
