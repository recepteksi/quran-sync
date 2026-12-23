@TestOn('mac-os')
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_sync/quran_sync.dart';

/// Not on Windows and Linux: there the call loads media_kit's native library,
/// which only a built app has.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a phone plays as music; a computer leaves the session alone', () async {
    final asked = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.ryanheise.audio_session'),
          (call) async {
            asked.add(call.method);
            return null;
          },
        );
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    initQuranSync();
    await pumpEventQueue();
    expect(asked, isNot(contains('setConfiguration')));
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    initQuranSync();
    await pumpEventQueue();
    expect(asked, contains('setConfiguration'));
  });
}
