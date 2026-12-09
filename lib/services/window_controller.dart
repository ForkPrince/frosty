import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:frosty/utils/platform.dart';

/// Controls the desktop window chrome.
///
/// The Linux runner exposes a `frosty/window` method channel backed by GTK.
/// Calls are no-ops on platforms without a desktop runner.
class WindowController {
  static const _channel = MethodChannel('frosty/window');

  /// Enters or leaves fullscreen. Fullscreen also hides the title bar.
  static Future<void> setFullscreen(bool fullscreen) async {
    if (!isLinuxDesktop) return;

    try {
      await _channel.invokeMethod<void>('setFullscreen', fullscreen);
    } catch (e) {
      debugPrint('Window fullscreen unavailable: $e');
    }
  }
}
