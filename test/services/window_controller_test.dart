import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/services/window_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('frosty/window');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  // The desktop window channel only exists on Linux.
  test(
    'sends the fullscreen request to the desktop window channel',
    () async {
      await WindowController.setFullscreen(true);

      expect(calls, hasLength(1));
      expect(calls.single.method, 'setFullscreen');
      expect(calls.single.arguments, isTrue);
    },
    skip: !Platform.isLinux,
  );

  test('sends the exit-fullscreen request', () async {
    await WindowController.setFullscreen(false);

    expect(calls.single.arguments, isFalse);
  }, skip: !Platform.isLinux);
}
