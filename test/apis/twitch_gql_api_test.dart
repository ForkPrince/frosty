import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/apis/twitch_gql_api.dart';
import 'package:frosty/models/playback_access_token.dart';

void main() {
  final api = TwitchGqlApi(Dio());
  const token = PlaybackAccessToken(value: 'value', signature: 'sig');

  group('TwitchGqlApi.buildHlsUrl', () {
    test('builds a direct Usher URL when no proxy is set', () {
      final url = Uri.parse(api.buildHlsUrl(login: 'xqc', token: token));
      expect(url.host, 'usher.ttvnw.net');
      expect(url.path, '/api/v2/channel/hls/xqc.m3u8');
      expect(url.queryParameters['sig'], 'sig');
      expect(url.queryParameters['allow_source'], 'true');
    });

    test('v1 proxy rewrites the URL to its playlist endpoint', () {
      // The v1 proxy gets the channel and params as one encoded path
      // segment: <proxy>/playlist/<channel>.m3u8%3F<params>.
      final url = api.buildHlsUrl(
        login: 'xqc',
        token: token,
        proxy: 'https://proxy.example.com',
      );
      expect(
        url,
        'https://proxy.example.com/playlist/xqc.m3u8'
        '%3Fallow_source%3Dtrue'
        '%26allow_audio_only%3Dtrue'
        '%26fast_bread%3Dtrue',
      );
    });
  });
}
