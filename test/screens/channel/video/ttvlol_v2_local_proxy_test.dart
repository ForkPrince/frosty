import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/video/ttvlol_v2_local_proxy.dart';

/// Regression test for the reason v2 playback failed outright: the
/// native player's `isHlsUrl` treats a URL as HLS only when it contains
/// `.m3u8` (or `/hls/`). A loopback URL without that suffix was loaded
/// as a progressive source and never played. These tests only start the
/// loopback server and inspect the URL it hands out — no upstream fetch
/// is performed, so they do not touch the network.
void main() {
  group('TtvLolV2LocalProxy.urlFor', () {
    test(
      'loopback URL contains .m3u8 so the player treats it as HLS',
      () async {
        final proxy = TtvLolV2LocalProxy(v2Endpoint: 'proxy.example.com:2023');
        try {
          final url = await proxy.urlFor(
            'https://usher.ttvnw.net/api/v2/channel/hls/xqc.m3u8?sig=s&token=t',
          );
          expect(url.scheme, 'http');
          expect(url.host, '127.0.0.1');
          expect(url.toString(), contains('.m3u8'));
          expect(url.path, endsWith('.m3u8'));
          expect(url.pathSegments.first, 'p');
        } finally {
          await proxy.stop();
        }
      },
    );

    test('different upstream URLs give different loopback URLs', () async {
      final proxy = TtvLolV2LocalProxy(v2Endpoint: 'proxy.example.com:2023');
      try {
        final first = await proxy.urlFor(
          'https://usher.ttvnw.net/api/v2/channel/hls/xqc.m3u8?token=one',
        );
        final second = await proxy.urlFor(
          'https://usher.ttvnw.net/api/v2/channel/hls/xqc.m3u8?token=two',
        );
        expect(first, isNot(equals(second)));
        // Same server (and port) is reused across loads.
        expect(first.port, second.port);
      } finally {
        await proxy.stop();
      }
    });
  });

  group('TtvLolV2LocalProxy playlist routing', () {
    late _FakeForwardProxy forwardProxy;
    late int closedPort;

    setUp(() async {
      forwardProxy = await _FakeForwardProxy.start();
      closedPort = await _closedPort();
    });

    tearDown(() async {
      await forwardProxy.close();
    });

    test('playlist requests go through the v2 forward proxy', () async {
      final proxy = TtvLolV2LocalProxy(
        v2Endpoint: '127.0.0.1:${forwardProxy.port}',
      );
      try {
        final url = await proxy.urlFor(
          'https://127.0.0.1:$closedPort/v1/playlist/master.m3u8',
        );
        // The upstream is unreachable, so the local server answers 502,
        // but only after trying the proxy first.
        expect(await _get(url), HttpStatus.badGateway);
        expect(forwardProxy.connects, [
          'CONNECT 127.0.0.1:$closedPort HTTP/1.1',
        ]);
      } finally {
        await proxy.stop();
      }
    });

    test('a failed proxy fetch is not retried until the cooldown', () async {
      var now = DateTime(2026);
      final proxy = TtvLolV2LocalProxy(
        v2Endpoint: '127.0.0.1:${forwardProxy.port}',
        clock: () => now,
      );
      try {
        final url = await proxy.urlFor(
          'https://127.0.0.1:$closedPort/v1/playlist/media.m3u8',
        );
        await _get(url);
        expect(forwardProxy.connects, hasLength(1));

        // Inside the cooldown the fetch goes direct: no proxy attempt.
        await _get(url);
        expect(forwardProxy.connects, hasLength(1));

        now = now.add(TtvLolV2LocalProxy.proxyRetryCooldown);
        await _get(url);
        expect(forwardProxy.connects, hasLength(2));
      } finally {
        await proxy.stop();
      }
    });

    test('a new stream load retries the proxy immediately', () async {
      final proxy = TtvLolV2LocalProxy(
        v2Endpoint: '127.0.0.1:${forwardProxy.port}',
        clock: () => DateTime(2026),
      );
      try {
        final first = await proxy.urlFor(
          'https://127.0.0.1:$closedPort/v1/playlist/one.m3u8',
        );
        await _get(first);
        await _get(first);
        expect(forwardProxy.connects, hasLength(1));

        // A refresh calls urlFor again on the same proxy instance; it must
        // not keep fetching direct just because of one earlier failure.
        final second = await proxy.urlFor(
          'https://127.0.0.1:$closedPort/v1/playlist/two.m3u8',
        );
        await _get(second);
        expect(forwardProxy.connects, hasLength(2));
      } finally {
        await proxy.stop();
      }
    });
  });
}

/// Minimal HTTP forward proxy: records each `CONNECT` line and refuses the
/// tunnel, which is all the local proxy needs to see a proxy failure.
class _FakeForwardProxy {
  _FakeForwardProxy._(this._server) {
    _server.listen(_handle);
  }

  static Future<_FakeForwardProxy> start() async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    return _FakeForwardProxy._(server);
  }

  final ServerSocket _server;
  final _sockets = <Socket>[];
  final connects = <String>[];

  int get port => _server.port;

  Future<void> _handle(Socket socket) async {
    _sockets.add(socket);
    final buffer = StringBuffer();
    await for (final chunk in socket) {
      buffer.write(latin1.decode(chunk));
      if (buffer.toString().contains('\r\n\r\n')) break;
    }
    final requestLine = buffer.toString().split('\r\n').first;
    connects.add(requestLine);
    socket.write('HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n');
    await socket.flush();
    await socket.close();
  }

  Future<void> close() async {
    for (final socket in _sockets) {
      socket.destroy();
    }
    await _server.close();
  }
}

/// A port that was just released, so connections to it are refused fast.
Future<int> _closedPort() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = server.port;
  await server.close();
  return port;
}

Future<int> _get(Uri url) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(url);
    final response = await request.close();
    await response.drain<void>();
    return response.statusCode;
  } finally {
    client.close(force: true);
  }
}
