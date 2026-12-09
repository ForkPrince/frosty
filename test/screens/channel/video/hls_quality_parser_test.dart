import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/video/hls_quality_parser.dart';

void main() {
  final masterUrl = Uri.parse(
    'https://usher.ttvnw.net/api/channel/hls/channel.m3u8?sig=abc&token=def',
  );

  test('parses variants with resolution and frame rate', () {
    const playlist = '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=6000000,RESOLUTION=1920x1080,FRAME-RATE=60.000
https://video.example/1080p60/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=3000000,RESOLUTION=1280x720,FRAME-RATE=30.000
https://video.example/720p30/index.m3u8
''';

    final options = parseHlsQualityOptions(playlist, masterUrl);

    expect(options.map((o) => o.label), ['720p30', '1080p60']);
    expect(
      options.last.uri,
      Uri.parse('https://video.example/1080p60/index.m3u8'),
    );
  });

  test('labels variants without resolution as audio_only', () {
    const playlist = '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=160000,CODECS="mp4a.40.2"
audio_only/index.m3u8
''';

    final options = parseHlsQualityOptions(playlist, masterUrl);

    expect(options.single.label, 'audio_only');
    expect(options.single.uri, masterUrl.resolve('audio_only/index.m3u8'));
  });

  test('drops duplicate labels and skips malformed entries', () {
    const playlist = '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=3000000,RESOLUTION=1280x720
720p/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2800000,RESOLUTION=1280x720
720p/index-2.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=100000
''';

    final options = parseHlsQualityOptions(playlist, masterUrl);

    expect(options.map((o) => o.label), ['720p']);
  });

  test('returns an empty list for a media playlist', () {
    const playlist = '''
#EXTM3U
#EXT-X-TARGETDURATION:4
#EXTINF:4.0,
segment1.ts
''';

    expect(parseHlsQualityOptions(playlist, masterUrl), isEmpty);
  });
}
