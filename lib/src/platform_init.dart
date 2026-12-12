import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';

/// Call once before playing (e.g. in main). Android, iOS, macOS and the web play
/// through just_audio's own backends; Windows and Linux through media_kit's, whose
/// native libraries the app adds (`media_kit_libs_windows_audio`,
/// `media_kit_libs_linux`; see the README).
/// On iOS and Android the audio session is set to music: on iOS the
/// recitation goes on with the screen locked and the silent switch on (with
/// `UIBackgroundModes` `audio` in the app's Info.plist); on both, playing takes
/// the device's audio focus, so calls and other apps pause it (see
/// `QuranPlayer`).
void initQuranSync() {
  JustAudioMediaKit.ensureInitialized(
    linux: true,
    windows: true,
    android: false,
    iOS: false,
    macOS: false,
  );
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android)) {
    unawaited(
      AudioSession.instance.then(
        (AudioSession s) =>
            s.configure(const AudioSessionConfiguration.music()),
      ),
    );
  }
}
