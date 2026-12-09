import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/widgets.dart';
import 'package:frosty/firebase_options.dart';
import 'package:frosty/utils/platform.dart';

/// Thin wrapper around Firebase so the rest of the app can report telemetry
/// unconditionally. Linux has no Firebase plugin, so every call is a no-op
/// there instead of throwing `MissingPluginException`.

Future<void> initFirebase() async {
  if (!supportsFirebase) return;
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}

void setTelemetryCollectionEnabled(bool enabled) {
  if (!supportsFirebase) return;
  try {
    FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(enabled);
    FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(enabled);
    FirebasePerformance.instance.setPerformanceCollectionEnabled(enabled);
  } catch (e) {
    debugPrint('Telemetry unavailable: $e');
  }
}

void recordFlutterError(FlutterErrorDetails details, {required bool fatal}) {
  if (!supportsFirebase) return;
  try {
    if (fatal) {
      FirebaseCrashlytics.instance.recordFlutterFatalError(details);
    } else {
      FirebaseCrashlytics.instance.recordFlutterError(details);
    }
  } catch (e) {
    debugPrint('Telemetry unavailable: $e');
  }
}

void recordError(
  Object error,
  StackTrace stackTrace, {
  String? reason,
  List<Object> information = const [],
  bool fatal = false,
}) {
  if (!supportsFirebase) return;
  try {
    FirebaseCrashlytics.instance.recordError(
      error,
      stackTrace,
      reason: reason,
      information: information,
      fatal: fatal,
    );
  } catch (e) {
    debugPrint('Telemetry unavailable: $e');
  }
}

void logMessage(String message) {
  if (!supportsFirebase) return;
  try {
    FirebaseCrashlytics.instance.log(message);
  } catch (e) {
    debugPrint('Telemetry unavailable: $e');
  }
}

void setCustomKey(String key, Object value) {
  if (!supportsFirebase) return;
  try {
    FirebaseCrashlytics.instance.setCustomKey(key, value);
  } catch (e) {
    debugPrint('Telemetry unavailable: $e');
  }
}

void setUserIdentifier(String userId) {
  if (!supportsFirebase) return;
  try {
    FirebaseCrashlytics.instance.setUserIdentifier(userId);
  } catch (e) {
    debugPrint('Telemetry unavailable: $e');
  }
}

/// Navigator observer for Firebase Analytics, or null where unsupported.
NavigatorObserver? firebaseAnalyticsObserver() {
  if (!supportsFirebase) return null;
  try {
    return FirebaseAnalyticsObserver(analytics: FirebaseAnalytics.instance);
  } catch (e) {
    debugPrint('Telemetry unavailable: $e');
    return null;
  }
}
