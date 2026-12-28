import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android media-playback foreground service, driven from Dart.
///
/// Without it, locking the phone in picture-in-picture leaves the app in
/// background importance: after a while Android cuts its network or
/// freezes the process, playback dies with "Source error", and it only
/// recovers on unlock. The service keeps the process in foreground
/// importance for as long as a stream is playing.
///
/// Start it while the app is still visible (first play, resume) —
/// Android 12+ refuses most foreground-service starts from the
/// background. Keep it running across buffering, stalls, and error
/// recovery; stop it on a user pause, a terminal error, chat-only mode,
/// and dispose.
class PlaybackForegroundService {
  PlaybackForegroundService({MethodChannel? channel, bool? enabled})
    : _channel =
          channel ?? const MethodChannel('frosty/playback_foreground_service'),
      _enabled = enabled ?? Platform.isAndroid;

  static final instance = PlaybackForegroundService();

  final MethodChannel _channel;
  final bool _enabled;

  String? _runningTitle;

  Future<void> start(String title) async {
    if (!_enabled || _runningTitle == title) return;
    _runningTitle = title;
    try {
      await _channel.invokeMethod<void>('start', {'title': title});
    } catch (e) {
      // A refused start (background restrictions, missing permission)
      // must not break playback — it just loses the protection. Clear
      // the title so the next play event retries.
      _runningTitle = null;
      debugPrint('PlaybackForegroundService: start failed: $e');
    }
  }

  Future<void> stop() async {
    if (!_enabled || _runningTitle == null) return;
    _runningTitle = null;
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (e) {
      debugPrint('PlaybackForegroundService: stop failed: $e');
    }
  }
}
