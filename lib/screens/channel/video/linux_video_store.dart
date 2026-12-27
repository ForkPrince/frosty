import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/apis/twitch_gql_api.dart';
import 'package:frosty/models/channel.dart';
import 'package:frosty/models/playback_access_token.dart';
import 'package:frosty/models/stream.dart';
import 'package:frosty/screens/channel/video/hls_quality_parser.dart';
import 'package:frosty/screens/channel/video/stream_info_poller.dart';
import 'package:frosty/screens/channel/video/stream_proxy_config.dart';
import 'package:frosty/screens/channel/video/ttvlol_v2_local_proxy.dart';
import 'package:frosty/screens/channel/video/video_player_interface.dart';
import 'package:frosty/screens/channel/video/video_timing_constants.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:mobx/mobx.dart';

part 'linux_video_store.g.dart';

/// Native video player for Linux desktop, backed by libmpv through
/// `package:media_kit`.
///
/// This mirrors the essential behaviour of [NativeVideoStore] (Twitch HLS URL
/// resolution, quality selection, stall recovery, overlay handling) without
/// the Android/iOS-specific PiP and audio-session machinery. ExoPlayer/AVPlayer
/// have no Linux implementation; libmpv is the platform's native media engine.
class LinuxVideoStore = LinuxVideoStoreBase with _$LinuxVideoStore;

abstract class LinuxVideoStoreBase with Store implements VideoPlayerInterface {
  @override
  final String userLogin;
  final String userId;
  final String displayName;
  final TwitchApi twitchApi;
  final TwitchGqlApi twitchGqlApi;
  final AuthStore authStore;

  @override
  final SettingsStore settingsStore;

  final Player _player = Player();
  late final VideoController videoController = VideoController(_player);

  late final StreamInfoPoller _streamInfoPoller = StreamInfoPoller(
    twitchApi: twitchApi,
    userLogin: userLogin,
    userId: userId,
  );

  final _subscriptions = <StreamSubscription<Object?>>[];
  Timer? _overlayTimer;
  Timer? _streamInfoTimer;
  Timer? _stallTimer;
  var _stallRecoveries = 0;
  var _disposed = false;
  var _userPaused = false;
  var _hasPlayedOnce = false;
  var _loadGeneration = 0;
  TtvLolV2LocalProxy? _v2Proxy;
  String? _masterUrl;
  List<HlsQualityOption> _qualityOptions = [];

  @readonly
  var _loading = true;

  @readonly
  var _paused = true;

  @readonly
  var _overlayVisible = true;

  @readonly
  StreamTwitch? _streamInfo;

  @readonly
  Channel? _offlineChannelInfo;

  @readonly
  var _availableStreamQualities = <String>[];

  @readonly
  var _restrictedStreamQualities = <String>[];

  @readonly
  var _streamQualityIndex = 0;

  @readonly
  String? _latency;

  @readonly
  var _isInPipMode = false;

  @readonly
  String? _error;

  @override
  @computed
  String get streamQuality =>
      _availableStreamQualities.elementAtOrNull(_streamQualityIndex) ?? 'Auto';

  LinuxVideoStoreBase({
    required this.userLogin,
    required this.userId,
    required this.displayName,
    required this.twitchApi,
    required this.twitchGqlApi,
    required this.authStore,
    required this.settingsStore,
  }) {
    _listenToPlayer();
    _scheduleOverlayHide();
    updateStreamInfo();
    _startStreamInfoTimer();
    _loadStream();
    _startStallWatchdog();
  }

  void _listenToPlayer() {
    _subscriptions.add(
      _player.stream.playing.listen((playing) {
        if (_disposed) return;
        runInAction(() {
          _paused = !playing;
          if (playing) {
            _loading = false;
            _hasPlayedOnce = true;
            _stallTimer?.cancel();
            _stallRecoveries = 0;
          }
        });
      }),
    );

    _subscriptions.add(
      _player.stream.buffering.listen((buffering) {
        if (_disposed) return;
        runInAction(() {
          if (buffering) {
            _loading = true;
          } else if (!_paused) {
            _loading = false;
          }
        });
      }),
    );

    _subscriptions.add(
      _player.stream.error.listen((error) {
        if (_disposed) return;
        debugPrint('LinuxVideoStore: player error: $error');
        runInAction(() {
          _loading = false;
          _paused = true;
          _error = 'Playback error. Try refreshing.';
        });
      }),
    );

    _subscriptions.add(
      _player.stream.completed.listen((completed) {
        if (_disposed || !completed) return;
        // A live HLS stream ending means the channel went offline or the
        // playback session expired - fetch fresh info and reload if still live.
        updateStreamInfo(forceUpdate: true).then((_) {
          if (_disposed || _streamInfo == null || _userPaused) return;
          handleRefresh();
        });
      }),
    );
  }

  /// Fetches a playback token, preferring the linked Twitch web session.
  Future<PlaybackAccessToken> _fetchToken() async {
    final authToken = authStore.gqlToken;
    try {
      return await twitchGqlApi.getPlaybackAccessToken(
        login: userLogin,
        authToken: authToken,
      );
    } catch (e) {
      if (authToken == null) rethrow;
      debugPrint('LinuxVideoStore: auth token failed, retrying without: $e');
      if (e is UnauthorizedException) authStore.invalidateGqlToken();
      return twitchGqlApi.getPlaybackAccessToken(login: userLogin);
    }
  }

  Future<void> _loadStream() async {
    if (_disposed) return;
    final generation = ++_loadGeneration;
    try {
      final token = await _fetchToken();
      if (_disposed || generation != _loadGeneration) return;
      runInAction(() => _restrictedStreamQualities = token.restrictedQualities);

      final proxyConfig = StreamProxyConfig.parse(
        streamProxy: settingsStore.streamProxy,
        customStreamProxy: settingsStore.customStreamProxy,
      );

      final String hlsUrl;
      if (proxyConfig.isV2) {
        if (_v2Proxy?.v2Endpoint != proxyConfig.endpoint) {
          await _v2Proxy?.stop();
          _v2Proxy = TtvLolV2LocalProxy(v2Endpoint: proxyConfig.endpoint);
        }
        final usherUrl = twitchGqlApi.buildHlsUrl(
          login: userLogin,
          token: token,
        );
        hlsUrl = (await _v2Proxy!.urlFor(usherUrl)).toString();
      } else {
        _stopV2Proxy();
        hlsUrl = twitchGqlApi.buildHlsUrl(
          login: userLogin,
          token: token,
          proxy: proxyConfig.isV1 ? proxyConfig.endpoint : null,
        );
      }

      _masterUrl = hlsUrl;
      await _updateQualities(hlsUrl);
      if (_disposed || generation != _loadGeneration) return;
      await _openUrl(_urlForQualityIndex(_streamQualityIndex));
    } catch (e, stackTrace) {
      if (_disposed || generation != _loadGeneration) return;
      debugPrint('LinuxVideoStore: failed to load stream: $e\n$stackTrace');
      runInAction(() {
        _loading = false;
        _paused = true;
        _error = 'Unable to load the stream. Try refreshing.';
      });
    }
  }

  String _urlForQualityIndex(int index) {
    final master = _masterUrl;
    if (master == null) return '';
    if (index == 0 || index - 1 >= _qualityOptions.length) return master;
    return _qualityOptions[index - 1].uri.toString();
  }

  Future<void> _openUrl(String url) async {
    if (url.isEmpty || _disposed) return;
    runInAction(() {
      _loading = true;
      _error = null;
    });
    await _player.open(
      Media(url, httpHeaders: TwitchGqlApi.playbackHttpHeaders),
      play: !_userPaused,
    );
  }

  /// Reads the HLS master playlist and exposes its variants as qualities.
  ///
  /// Goes through the same URL (and proxy) as playback, so the variant URIs
  /// are already resolved the way the player would resolve them.
  Future<void> _updateQualities(String masterUrl) async {
    try {
      final client = HttpClient();
      final request = await client.getUrl(Uri.parse(masterUrl));
      TwitchGqlApi.playbackHttpHeaders.forEach(request.headers.set);
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      client.close();

      if (response.statusCode != HttpStatus.ok) return;

      final options = parseHlsQualityOptions(body, Uri.parse(masterUrl));
      if (_disposed || options.isEmpty) return;
      runInAction(() {
        _qualityOptions = options;
        _availableStreamQualities = [
          'Auto',
          ...options.map((option) => option.label),
        ];
        // Keep the selection if the variant still exists.
        if (_streamQualityIndex >= _availableStreamQualities.length) {
          _streamQualityIndex = 0;
        }
      });
    } catch (e) {
      debugPrint('LinuxVideoStore: failed to read qualities: $e');
    }
  }

  void _startStreamInfoTimer() {
    _streamInfoTimer?.cancel();
    _streamInfoTimer = Timer.periodic(
      VideoTimingConstants.nativeStreamInfoInterval,
      (_) => _pollStreamInfo(),
    );
  }

  Future<void> _pollStreamInfo() async {
    if (_disposed) return;
    final wasOffline = _streamInfo == null;
    await updateStreamInfo(forceUpdate: true);
    if (_disposed) return;
    if (wasOffline && _streamInfo != null && !_userPaused) {
      handleRefresh();
    }
  }

  void _startStallWatchdog() {
    _stallTimer?.cancel();
    _stallTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_disposed ||
          _userPaused ||
          !_hasPlayedOnce ||
          !_loading ||
          _streamInfo == null) {
        return;
      }
      _stallRecoveries++;
      if (_stallRecoveries > VideoTimingConstants.maxRefreshAttempts) return;
      debugPrint(
        'LinuxVideoStore: stalled, reloading '
        '(attempt $_stallRecoveries/${VideoTimingConstants.maxRefreshAttempts})',
      );
      _loadStream();
    });
  }

  @override
  void handleVideoTap() {
    _overlayTimer?.cancel();
    if (_overlayVisible) {
      runInAction(() => _overlayVisible = false);
    } else {
      updateStreamInfo(forceUpdate: true);
      runInAction(() => _overlayVisible = true);
      _scheduleOverlayHide();
    }
  }

  @override
  void keepOverlayVisible() {
    if (_overlayVisible) _scheduleOverlayHide();
  }

  @override
  void handlePausePlay() {
    if (_paused) {
      _userPaused = false;
      _player.play();
    } else {
      _userPaused = true;
      _player.pause();
    }
  }

  @override
  void handleToggleOverlay() {
    if (settingsStore.toggleableOverlay) {
      HapticFeedback.mediumImpact();
      settingsStore.showOverlay = !settingsStore.showOverlay;

      if (settingsStore.showOverlay) {
        runInAction(() => _overlayVisible = true);
        _scheduleOverlayHide(VideoTimingConstants.overlayQuickHide);
      }
    }
  }

  @override
  Future<void> handleRefresh() async {
    HapticFeedback.lightImpact();
    _overlayTimer?.cancel();
    _scheduleOverlayHide();
    _stallRecoveries = 0;
    await updateStreamInfo(forceUpdate: true);
    if (_disposed) return;
    await _loadStream();
  }

  @override
  void requestPictureInPicture() {}

  @override
  void togglePictureInPicture() {}

  @override
  Future<void> updateStreamQualities() async {}

  @override
  Future<void> setStreamQuality(String quality) async {
    final index = _availableStreamQualities.indexOf(quality);
    if (index == -1) return;
    runInAction(() => _streamQualityIndex = index);
    await _openUrl(_urlForQualityIndex(index));
  }

  @override
  Future<void> updateStreamInfo({bool forceUpdate = false}) async {
    final result = await _streamInfoPoller.fetch(forceUpdate: forceUpdate);
    if (_disposed || result == null) return;
    runInAction(() {
      if (result.stream != null) {
        _streamInfo = result.stream;
        _offlineChannelInfo = null;
        return;
      }
      if (result.offlineChannel == null) return;
      _streamInfo = null;
      _offlineChannelInfo = result.offlineChannel;
      _loading = false;
      _latency = null;
    });
  }

  @override
  void handleAppResume() {
    updateStreamInfo(forceUpdate: true);
    if (!_userPaused) _player.play();
  }

  @override
  void handleAndroidPipChanged(bool isInPip) {
    runInAction(() => _isInPipMode = isInPip);
  }

  void _scheduleOverlayHide([
    Duration delay = VideoTimingConstants.overlayAutoHide,
  ]) {
    _overlayTimer?.cancel();
    _overlayTimer = Timer(delay, () {
      if (_isInPipMode) return;
      runInAction(() => _overlayVisible = false);
    });
  }

  void _stopV2Proxy() {
    final proxy = _v2Proxy;
    _v2Proxy = null;
    if (proxy != null) unawaited(proxy.stop());
  }

  @override
  void dispose() {
    _disposed = true;
    _overlayTimer?.cancel();
    _streamInfoTimer?.cancel();
    _stallTimer?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _stopV2Proxy();
    unawaited(_player.dispose());
  }
}
