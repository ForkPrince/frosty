import 'dart:io';

import 'package:flutter/foundation.dart';

/// Platform capabilities used to keep mobile-only integrations (Firebase,
/// native video, PiP, WebView) from breaking desktop Linux builds.

/// Whether the current platform is a mobile one (Android or iOS).
bool get isMobilePlatform => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

/// Whether the current platform is Linux desktop.
bool get isLinuxDesktop => !kIsWeb && Platform.isLinux;

/// Firebase ships native plugins for Android, iOS, macOS, Windows and web,
/// but not for Linux. Telemetry is a no-op where this is false.
bool get supportsFirebase =>
    kIsWeb ||
    Platform.isAndroid ||
    Platform.isIOS ||
    Platform.isMacOS ||
    Platform.isWindows;

/// Whether `webview_all` has an implementation on this platform. Frosty only
/// targets Android, iOS and Linux, and all three are covered.
bool get supportsEmbeddedWebView => !kIsWeb;

/// Whether the embedded WebView login is the preferred flow. Phones and
/// tablets keep the WebView (it also links the Twitch web session used by the
/// native player); TVs and desktop use the device code flow instead.
bool get usesWebViewLogin =>
    _usesWebViewLoginOverride ??
    (!kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS));

bool? _usesWebViewLoginOverride;

/// Overrides the login flow in tests, which run on a desktop host regardless
/// of the platform the widget under test simulates.
@visibleForTesting
void setUsesWebViewLoginForTesting(bool? value) =>
    _usesWebViewLoginOverride = value;

/// The native video player, PiP, cookie extraction and in-app review plugins
/// only have mobile implementations.
bool get supportsMobilePlugins => isMobilePlatform;
