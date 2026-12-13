import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:frosty/apis/twitch_gql_api.dart';
import 'package:frosty/screens/channel/video/hls_playlist_rewriter.dart';

/// TTVLOLv2 support that keeps the current native players untouched.
///
/// Why this exists: a v2 proxy (e.g. `twitch-al.nadeko.net:2023`) is a plain
/// HTTP forward proxy, not a playlist URL service like v1. The ad-blocking
/// works by making Twitch *itself* serve an ad-free playlist: the Usher
/// (master) playlist request and the video-weaver (media) playlist requests
/// must originate from the proxy's IP, in a region where Twitch serves no
/// ads. The player cannot be told to use a proxy — `loadUrl` only takes a
/// URL, headers, and DRM config — so instead this class runs a tiny
/// loopback HTTP server inside the app:
///
/// ```
/// ExoPlayer/AVPlayer ──► http://127.0.0.1:<port>/p/<upstream>.m3u8
///                        (master + media playlists only)
///   local server ──CONNECT──► v2 proxy ──► usher.ttvnw.net / video-weaver.*
///   player ──direct──► Twitch CDN (video segments, keys, init segments)
/// ```
///
/// The `.m3u8` suffix on the loopback URL is load-bearing, not cosmetic:
/// the native player's `isHlsUrl` check treats a URL as HLS only when it
/// contains `.m3u8` (or `/hls/`). A bare `/p/<base64>` URL was therefore
/// loaded as a progressive (MP4) source and never played at all — the
/// reason v2 playback failed outright while v1 (whose rewritten URL still
/// contains `.m3u8`) worked. The suffix is stripped again on decode.
///
/// Segments stay direct on purpose: the public v2 proxies do not forward
/// segment hosts (a direct probe of nadeko's Squid gets a connection
/// refusal for video-weaver segment hosts), and they do not need to be
/// proxied — once the playlist is ad-free, its segments are the clean
/// stream. Routing segments through Dart would also double-copy every
/// video byte through the app for no benefit.
///
/// Security notes:
/// * The server binds loopback only and uses an ephemeral port, so it is
///   not reachable from other devices on the network.
/// * Upstream fetches use HTTPS through the proxy via CONNECT, so the
///   proxy sees only the destination host, not the playlist URL, token, or
///   headers — the same exposure as the TTV LOL PRO browser extension.
/// * The upstream URL (which contains the playback token) is base64url
///   encoded into the loopback path. It never leaves the device, but it is
///   deliberately never logged.
///
/// Failure behaviour: if the v2 fetch fails (proxy down, rate-limited,
/// non-2xx), that request is retried directly and the proxy is skipped
/// for [proxyRetryCooldown] so a dead proxy cannot stall playback. After
/// the cooldown the proxy is tried again; a new stream load ([urlFor])
/// retries it immediately. A dead proxy therefore degrades to "stream
/// with ads" instead of "no stream". A genuinely broken upstream (e.g.
/// expired token) is not masked: the direct retry fails too and the
/// player sees the upstream status, so the existing 4xx auto-refresh
/// still fires.
class TtvLolV2LocalProxy {
  /// [v2Endpoint] must be a canonical `host:port` address (see
  /// `StreamProxyConfig.parseV2Endpoint`); all call sites parse first, so
  /// a malformed value here can only degrade to a failed proxy fetch,
  /// which the direct fallback then covers.
  ///
  /// [clock] is injectable for tests; production callers use the default.
  TtvLolV2LocalProxy({
    required this.v2Endpoint,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// Canonical `host:port` of the v2 forward proxy.
  final String v2Endpoint;

  final DateTime Function() _clock;

  /// How long to fetch directly after a proxy failure before trying the
  /// proxy again. Long enough that a dead proxy does not add a timeout to
  /// every playlist poll, short enough that a transient failure does not
  /// leave ads on for the rest of the stream.
  static const proxyRetryCooldown = Duration(minutes: 1);

  HttpServer? _server;
  HttpClient? _client;
  Future<void>? _startFuture;

  /// When set and in the future, fetches go direct instead of through the
  /// v2 proxy (a recent proxy attempt failed).
  DateTime? _proxyRetryAt;

  bool get _useProxy =>
      _proxyRetryAt == null || !_clock().isBefore(_proxyRetryAt!);

  /// The loopback base URL the player is pointed at, e.g.
  /// `http://127.0.0.1:54321`. Starts the server on first call.
  Future<Uri> get baseUrl async {
    await _ensureStarted();
    final server = _server;
    if (server == null) {
      throw StateError('TTVLOLv2 local proxy failed to start');
    }
    return Uri.parse('http://127.0.0.1:${server.port}');
  }

  /// Maps an absolute upstream playlist URL to the loopback URL the
  /// player should load. The player then polls that URL for live
  /// playlist updates, and every poll re-enters [_handleRequest].
  ///
  /// Called once per stream load, so this also retries the proxy
  /// immediately after a previous failure instead of waiting out
  /// [proxyRetryCooldown].
  Future<Uri> urlFor(String upstreamPlaylistUrl) async {
    _proxyRetryAt = null;
    final base = await baseUrl;
    return _localUrl(base.port, upstreamPlaylistUrl);
  }

  Future<void> _ensureStarted() async {
    if (_server != null) return;
    final existing = _startFuture;
    if (existing != null) return existing;
    final future = _start();
    _startFuture = future;
    try {
      await future;
    } finally {
      // A failed start must be retryable on the next load, not latched.
      if (_server == null) _startFuture = null;
    }
  }

  Future<void> _start() async {
    _client ??= HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      // All upstream requests from this client are playlists, and they
      // must either go through the v2 proxy or (after a failure latch)
      // direct. Never fall back to a system-wide proxy: that could route
      // Twitch traffic somewhere the user did not choose.
      ..findProxy = (Uri uri) => _useProxy ? 'PROXY $v2Endpoint' : 'DIRECT';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    // Don't await the listen loop; requests are handled as they arrive.
    unawaited(_serve(server));
    debugPrint('TTVLOLv2: local proxy listening on 127.0.0.1:${server.port}');
  }

  Future<void> _serve(HttpServer server) async {
    await for (final request in server) {
      // Fire-and-forget per request; a slow playlist fetch must not block
      // the next poll. Errors are answered inside [_handleRequest].
      unawaited(_handleRequest(request));
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      if (request.method != 'GET') {
        _respond(request, HttpStatus.methodNotAllowed, 'Method not allowed');
        return;
      }
      final upstream = _upstreamFromRequest(request.uri);
      if (upstream == null) {
        debugPrint('TTVLOLv2: bad loopback request');
        _respond(request, HttpStatus.badRequest, 'Bad request');
        return;
      }
      final fetch = await _fetchPlaylist(upstream);
      final body = fetch.body;
      if (body == null) {
        // Log the host and status only: the upstream URL carries the
        // playback token in its query string.
        debugPrint('TTVLOLv2: ${upstream.host} -> ${fetch.statusCode}');
        _respond(
          request,
          fetch.statusCode ?? HttpStatus.badGateway,
          'TTVLOLv2 proxy unavailable and direct fetch failed',
        );
        return;
      }
      final rewritten = rewriteHlsPlaylist(
        playlist: body,
        upstreamUrl: upstream,
        toLocalPlaylistUrl: _localUrlFor,
      );
      request.response
        ..statusCode = fetch.statusCode!
        ..headers.contentType = ContentType(
          'application',
          'vnd.apple.mpegurl',
          charset: 'utf-8',
        )
        ..headers.set(HttpHeaders.cacheControlHeader, 'no-cache')
        ..write(rewritten);
      await request.response.close();
    } catch (e) {
      debugPrint('TTVLOLv2: local proxy request failed: $e');
      try {
        _respond(request, HttpStatus.badGateway, 'Proxy error');
      } catch (_) {
        // The client went away; nothing left to do.
      }
    }
  }

  /// Decodes the upstream playlist URL from a `/p/<base64url>.m3u8` path.
  /// The suffix-less form is also accepted, for robustness.
  /// Returns null for anything else (probes, favicons, stale URLs).
  Uri? _upstreamFromRequest(Uri uri) {
    final segments = uri.pathSegments;
    if (segments.length != 2 || segments[0] != 'p') return null;
    var encoded = segments[1];
    if (encoded.endsWith('.m3u8')) {
      encoded = encoded.substring(0, encoded.length - '.m3u8'.length);
    }
    try {
      final decoded = utf8.decode(
        base64Url.decode(_addBase64Padding(encoded)),
      );
      final parsed = Uri.parse(decoded);
      if (!parsed.isAbsolute || parsed.scheme != 'https') return null;
      return parsed;
    } catch (_) {
      return null;
    }
  }

  /// The loopback URL for an upstream playlist, without starting the
  /// server (the server is already running when a playlist is rewritten).
  Uri _localUrlFor(Uri upstreamPlaylistUrl) {
    final server = _server;
    if (server == null) return upstreamPlaylistUrl;
    return _localUrl(server.port, upstreamPlaylistUrl.toString());
  }

  /// Fetches [upstream] through the v2 proxy, falling back to a direct
  /// fetch on failure and pausing proxy attempts for
  /// [proxyRetryCooldown]. [body] is null only when both fail.
  Future<_Fetch> _fetchPlaylist(Uri upstream) async {
    if (!_useProxy) return _fetchOnce(upstream);

    final viaProxy = await _fetchOnce(upstream);
    if (viaProxy.body != null) {
      _proxyRetryAt = null;
      return viaProxy;
    }

    _proxyRetryAt = _clock().add(proxyRetryCooldown);
    debugPrint(
      'TTVLOLv2: proxy $v2Endpoint failed, fetching direct for '
      '${proxyRetryCooldown.inSeconds}s',
    );
    final direct = await _fetchOnce(upstream);
    if (direct.body != null) return direct;
    // Keep whichever status Twitch returned so the player's 4xx
    // auto-refresh still fires instead of seeing a blanket 502.
    return (body: null, statusCode: direct.statusCode ?? viaProxy.statusCode);
  }

  /// One upstream fetch. [body] is null on any transport error or non-2xx
  /// status (the caller decides whether to retry direct); [statusCode] is
  /// the upstream response status when there was one.
  Future<_Fetch> _fetchOnce(Uri upstream) async {
    final client = _client;
    if (client == null) return (body: null, statusCode: null);
    HttpClientRequest httpRequest;
    try {
      httpRequest = await client.getUrl(upstream);
    } catch (_) {
      return (body: null, statusCode: null);
    }
    for (final entry in TwitchGqlApi.playbackHttpHeaders.entries) {
      httpRequest.headers.set(entry.key, entry.value);
    }
    HttpClientResponse response;
    try {
      response = await httpRequest
          .close()
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      return (body: null, statusCode: null);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      // Drain so the connection can be reused, then report failure.
      try {
        await response.drain<void>();
      } catch (_) {
        // The connection is already gone; failure is reported below.
      }
      return (body: null, statusCode: response.statusCode);
    }
    try {
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 15));
      return (body: body, statusCode: response.statusCode);
    } catch (_) {
      return (body: null, statusCode: response.statusCode);
    }
  }

  void _respond(HttpRequest request, int statusCode, String body) {
    request.response
      ..statusCode = statusCode
      ..headers.contentType = ContentType.text
      ..write(body);
    unawaited(request.response.close());
  }

  /// Stops the server and closes the upstream client. Safe to call
  /// repeatedly and after a failed start.
  Future<void> stop() async {
    final server = _server;
    _server = null;
    _startFuture = null;
    _proxyRetryAt = null;
    await server?.close(force: true);
    _client?.close(force: true);
    _client = null;
  }
}

typedef _Fetch = ({String? body, int? statusCode});

/// The loopback URL the player loads for [upstreamUrl].
Uri _localUrl(int port, String upstreamUrl) => Uri.parse(
      'http://127.0.0.1:$port${_localPath(_encodeUpstream(upstreamUrl))}',
    );

/// Loopback path for an encoded upstream URL. The `.m3u8` suffix makes
/// the native player treat the URL as HLS (see the class doc comment).
String _localPath(String encodedUpstream) => '/p/$encodedUpstream.m3u8';

/// Base64url-encodes an upstream URL for the loopback path, with padding
/// stripped: `=` at the end of a path segment is legal but some players
/// re-encode it, which would break decoding on the server side.
String _encodeUpstream(String url) =>
    base64Url.encode(utf8.encode(url)).replaceAll('=', '');

String _addBase64Padding(String input) {
  final remainder = input.length % 4;
  if (remainder == 0) return input;
  return input + ('=' * (4 - remainder));
}
