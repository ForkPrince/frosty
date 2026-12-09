import 'dart:convert';

/// A selectable HLS variant parsed from a master playlist.
class HlsQualityOption {
  /// Human-readable label, e.g. `1080p60`, `720p` or `audio_only`.
  final String label;

  /// Absolute variant playlist URL.
  final Uri uri;

  const HlsQualityOption(this.label, this.uri);
}

final _resolutionRe = RegExp(r'RESOLUTION=(\d+)x(\d+)');
final _frameRateRe = RegExp(r'FRAME-RATE=([\d.]+)');

/// Parses the `EXT-X-STREAM-INF` variants of an HLS master playlist.
///
/// Labels follow the native player's naming (`{height}p{fps}`, or
/// `audio_only` for variants without a video resolution). Duplicate labels are
/// dropped and the list is returned highest-quality-first, matching the
/// ordering used by the native player's quality menu. Never throws: malformed
/// lines are skipped.
List<HlsQualityOption> parseHlsQualityOptions(String playlist, Uri masterUrl) {
  final options = <HlsQualityOption>[];
  final seen = <String>{};
  String? streamInfo;

  for (final line in const LineSplitter().convert(playlist)) {
    if (line.startsWith('#EXT-X-STREAM-INF:')) {
      streamInfo = line;
      continue;
    }
    if (streamInfo == null || line.isEmpty || line.startsWith('#')) {
      continue;
    }

    final resolution = _resolutionRe.firstMatch(streamInfo);
    final frameRate = _frameRateRe.firstMatch(streamInfo);
    final String label;
    if (resolution == null || resolution.group(2) == '0') {
      label = 'audio_only';
    } else {
      final height = resolution.group(2);
      final fps = frameRate == null
          ? null
          : double.tryParse(frameRate.group(1)!)?.round();
      label = fps == null ? '${height}p' : '${height}p$fps';
    }

    streamInfo = null;
    if (!seen.add(label)) continue;

    try {
      options.add(HlsQualityOption(label, masterUrl.resolve(line.trim())));
    } catch (_) {
      // Skip unparseable variant URIs.
    }
  }

  // Highest quality first, matching the native player's ordering.
  return options.reversed.toList();
}
