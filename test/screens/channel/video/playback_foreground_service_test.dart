import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/video/playback_foreground_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('frosty/playback_foreground_service_test');
  final calls = <MethodCall>[];
  var failStart = false;

  setUp(() {
    calls.clear();
    failStart = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (failStart && call.method == 'start') {
            throw PlatformException(code: 'start_not_allowed');
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  PlaybackForegroundService service({bool enabled = true}) =>
      PlaybackForegroundService(channel: channel, enabled: enabled);

  test('starts once per title and stops once', () async {
    final foreground = service();

    await foreground.start('Channel');
    await foreground.start('Channel');
    await foreground.stop();
    await foreground.stop();

    expect(calls.map((call) => call.method), ['start', 'stop']);
    expect(calls.first.arguments, {'title': 'Channel'});
  });

  test('a new title restarts, and start works again after stop', () async {
    final foreground = service();

    await foreground.start('One');
    await foreground.start('Two');
    await foreground.stop();
    await foreground.start('Two');

    expect(calls.map((call) => call.method), [
      'start',
      'start',
      'stop',
      'start',
    ]);
  });

  test('a refused start does not throw and is retried', () async {
    final foreground = service();
    failStart = true;

    await foreground.start('Channel');
    failStart = false;
    await foreground.start('Channel');

    expect(calls.map((call) => call.method), ['start', 'start']);
  });

  test('disabled service never calls the platform', () async {
    final foreground = service(enabled: false);

    await foreground.start('Channel');
    await foreground.stop();

    expect(calls, isEmpty);
  });
}
