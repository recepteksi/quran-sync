// The player must load the right recording for every range it moves to.
//
// Regression (2026-12-05, web, "Tüm Kur'an"): after Fâtiha the text went on to
// Bakara and Âl-i İmrân while the sound kept repeating Fâtiha. These tests drive
// QuranPlayer against a fake audio backend that records every load and can end a
// recording on demand, and check that each range plays its own chapter file.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:quran_sync/quran_sync.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeAudio audio;

  setUp(() => JustAudioPlatform.instance = audio = _FakeAudio());

  group('interruptions', () => interruptionTests(() => audio));

  // Bundled clips are copied to a temp file by just_audio: give it a folder and bytes.
  final tmp = Directory.systemTemp.createTempSync('quran_sync_test');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
    ..setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => tmp.path,
    )
    ..setMockMessageHandler('flutter/assets', (key) async {
      final name = utf8.decode(key!.buffer.asUint8List());
      return name.endsWith('.opus') ? ByteData(8) : null;
    });

  test(
    'whole Quran: every surah plays its own online file, in order',
    () async {
      final player = QuranPlayer(_catalog());
      await player.play([
        const AyahRange(1, 1, 7),
        const AyahRange(2, 1, 286),
        const AyahRange(3, 1, 200),
      ], reciterId: 'r');
      expect(
        audio.loads.last.uri,
        endsWith('r/001_001_007.opus'),
        reason: 'bundled copy first (plays offline)',
      );

      await audio.player.finish(); // Fâtiha's recording ends
      expect(player.position.value?.surah, 2);
      expect(
        audio.loads.last.uri,
        endsWith('/2.mp3'),
        reason: 'Bakara must load its own file, not replay Fâtiha',
      );
      expect(audio.loads.last.start, Duration.zero);

      await audio.player.finish();
      expect(player.position.value?.surah, 3);
      expect(audio.loads.last.uri, endsWith('/3.mp3'));
      expect(audio.loads.map((l) => l.uri.split('/').last), [
        '001_001_007.opus',
        '2.mp3',
        '3.mp3',
      ], reason: 'one load per surah, none skipped or repeated');
      await player.stop();
    },
  );

  test('a passage inside an online chapter starts at its ayah and moves on at its end', () async {
    final player = QuranPlayer(_catalog());
    await player.play([
      const AyahRange(2, 3, 5),
      const AyahRange(3, 1, 200),
    ], reciterId: 'r');
    final first = audio.loads.last;
    expect(first.uri, endsWith('/2.mp3'));
    expect(
      first.start,
      const Duration(milliseconds: 2000),
      reason: 'starts at ayah 3 of the chapter file',
    );
    expect(
      first.clipped,
      isFalse,
      reason: 'online files are not clipped (unreliable in browsers)',
    );

    // Ayah 5 of Bakara ends at 6000 ms: the board's timer (tick) moves on.
    audio.player.at(const Duration(milliseconds: 6300));
    await pumpEventQueue();
    player.tick();
    await pumpEventQueue();
    expect(player.position.value?.surah, 3);
    expect(audio.loads.last.uri, endsWith('/3.mp3'));
    // Late ticks or a late "completed" from the old file must not skip a range.
    player.tick();
    await audio.player.emitCompletedFromOldFile();
    expect(player.position.value?.surah, 3);
    expect(audio.loads.length, 2);
    await player.stop();
  });

  test(
    'web: every range gets a fresh audio player, the old one is disposed',
    () async {
      final player = QuranPlayer(_catalog(), freshPlayerPerRange: true);
      await player.play([
        const AyahRange(2, 1, 286),
        const AyahRange(1, 1, 7),
        const AyahRange(2, 1, 286),
      ], reciterId: 'r');
      final first = audio.player;
      await first.finish();
      final second = audio.player;
      expect(second, isNot(same(first)), reason: 'a new player for Fâtiha');
      expect(
        audio.disposed,
        contains(first.id),
        reason: "Bakara's player must be gone, it cannot keep playing",
      );
      expect(second.loaded.single, endsWith('r/001_001_007.opus'));
      await second.finish();
      expect(audio.disposed, contains(second.id));
      expect(audio.player.loaded.single, endsWith('/2.mp3'));
      expect(
        audio.players.where((p) => !audio.disposed.contains(p.id)).length,
        1,
        reason: 'only one player alive',
      );
      await player.stop();
    },
  );

  test('source order: inside the app, then downloaded, then online, then text only', () async {
    final player = QuranPlayer(_catalog(download: true));
    final kept = <int>{};
    player.localFile = (r, c) =>
        kept.contains(c.surah) ? '/data/quran/${r.id}/${c.surah}.opus' : null;

    await player.play([const AyahRange(1, 1, 7)], reciterId: 'r');
    expect(
      player.source.value,
      QuranAudioSource.bundled,
      reason: 'Fâtiha is inside the app',
    );

    await player.play([const AyahRange(2, 1, 5)], reciterId: 'r');
    expect(
      player.source.value,
      QuranAudioSource.online,
      reason: 'not downloaded yet: stream',
    );
    expect(audio.loads.last.uri, endsWith('/2.mp3'));

    kept.add(2);
    await player.play([const AyahRange(2, 1, 5)], reciterId: 'r');
    expect(
      player.source.value,
      QuranAudioSource.downloaded,
      reason: 'downloaded copies play offline',
    );
    expect(audio.loads.last.uri, contains('/data/quran/r/2.opus'));

    kept.clear();
    player.canStream = () async => false;
    await player.play([const AyahRange(2, 1, 5)], reciterId: 'r');
    expect(
      player.source.value,
      QuranAudioSource.none,
      reason: 'no internet, not downloaded: text only, no waiting',
    );
    expect(player.hasAudio.value, isFalse);
    kept.add(2);
    await player.play([const AyahRange(2, 1, 5)], reciterId: 'r');
    expect(
      player.source.value,
      QuranAudioSource.downloaded,
      reason: 'downloaded copies need no internet',
    );
    player.canStream = null;

    await player.play([const AyahRange(5, 1, 3)], reciterId: 'r');
    expect(
      player.source.value,
      QuranAudioSource.none,
      reason: 'no audio at all: text at a reading pace',
    );
    expect(player.hasAudio.value, isFalse);
    await player.stop();
  });

  // Owner's recordings (2026-12-05): browsers refused the Drive files and seeking in the
  // MP3 was 2.6 s off; the web now fetches our Opus file and plays it from memory.
  test('online clips go through resolveOnline; a failed fetch falls back to the link', () async {
    final player = QuranPlayer(_catalog());
    player.resolveOnline = (c) async => 'blob:local/${c.surah}';
    await player.play([const AyahRange(2, 3, 5)], reciterId: 'r');
    expect(audio.loads.last.uri, 'blob:local/2');
    expect(
      audio.loads.last.start,
      const Duration(milliseconds: 2000),
      reason: 'exact start inside the file',
    );
    expect(player.loading.value, isFalse);
    player.resolveOnline = (c) async => throw 'offline';
    await player.play([const AyahRange(3, 1, 5)], reciterId: 'r');
    expect(audio.loads.last.uri, endsWith('/3.mp3'));
    await player.stop();
  });

  test('a reciter without a surah: the default one reads it, and the screen names him', () async {
    final player = QuranPlayer(_catalog())..fallbackReciterId = 'r';
    await player.play([
      const AyahRange(2, 1, 5),
      const AyahRange(3, 1, 200),
    ], reciterId: 'p');
    expect(audio.loads.last.uri, 'https://audio.test/p/2.mp3');
    expect(player.playingReciter.value?.id, 'p');
    await audio.player.finish();
    expect(
      audio.loads.last.uri,
      'https://audio.test/r/3.mp3',
      reason: 'Âl-i İmrân by the default reciter',
    );
    expect(player.playingReciter.value?.id, 'r');
    await player.stop();
  });

  test(
    'opened paused: the file is ready but nothing plays until play is pressed',
    () async {
      final player = QuranPlayer(_catalog());
      await player.play(
        [const AyahRange(2, 1, 286)],
        reciterId: 'r',
        paused: true,
      );
      expect(audio.loads.last.uri, endsWith('/2.mp3'));
      expect(player.position.value?.ayah, 1, reason: 'the first ayah is shown');
      expect(player.userPaused.value, isTrue);
      expect(
        audio.player.plays,
        0,
        reason: 'opening the Quran screen must not start the sound',
      );
      player.togglePause();
      await pumpEventQueue();
      expect(audio.player.plays, 1);
      await player.stop();
    },
  );

  // Owner's recording (2026-12-05): ▶ pressed on Bakara, the first word was already lit
  // while paused and stays lit 7.6 s, so nothing seemed to happen and ▶ was pressed again.
  test('no word is lit before the sound starts; the first word lights up once it plays', () async {
    final player = QuranPlayer(_catalog());
    await player.play(
      [const AyahRange(2, 1, 286)],
      reciterId: 'r',
      paused: true,
    );
    player.tick();
    expect(
      player.position.value?.word,
      0,
      reason: 'paused at the start: nothing lit',
    );
    player.togglePause();
    await pumpEventQueue();
    audio.player.at(const Duration(milliseconds: 10));
    await pumpEventQueue();
    player.tick();
    expect(
      player.position.value?.word,
      1,
      reason: 'playing: the first word lights up',
    );
    expect(player.loading.value, isFalse);
    await player.stop();
  });

  // Owner (2026-12-08): 1.5× speed, and the highlight must stay on the word heard.
  test('1.5x: the audio plays faster, the lit word follows it, the next tick comes sooner', () async {
    final player = QuranPlayer(_catalog());
    player.setSpeed(1.5);
    await player.play([const AyahRange(2, 1, 286)], reciterId: 'r');
    await pumpEventQueue();
    expect(audio.player.speed, 1.5, reason: 'the audio itself is sped up');
    final late = Stopwatch()..start(); // a busy computer asks late
    audio.player.at(
      const Duration(milliseconds: 2400),
    ); // ayah 3, 600 ms before ayah 4
    await pumpEventQueue();
    final wait = player.tick()!;
    expect(
      player.position.value?.ayah,
      3,
      reason: 'the word lit is the one heard',
    );
    expect(player.position.value?.word, 1);
    expect(
      wait.inMilliseconds,
      inInclusiveRange(390 - late.elapsedMilliseconds, 410),
      reason: '600 audio ms = 400 real ms',
    );
    player.setSpeed(1);
    await pumpEventQueue();
    expect(audio.player.speed, 1, reason: 'back to normal at once');
    await player.stop();
  });

  // Repeater (owner, 2026-12-08): an ayah, a range or everything, N times, with a pause.
  group('repeater', () {
    Future<QuranPlayer> reading(AyahRange r) async {
      final player = QuranPlayer(_catalog());
      await player.play([r], reciterId: 'r');
      await pumpEventQueue();
      return player;
    }

    Future<void> reach(QuranPlayer player, int ms) async {
      audio.player.at(Duration(milliseconds: ms));
      await pumpEventQueue();
      player.tick();
      await pumpEventQueue();
    }

    test('ayah, twice each: the ayah again, then the next one twice', () async {
      final player = await reading(const AyahRange(2, 1, 10));
      player.nextAyah();
      player.nextAyah(); // ayah 3 (2000–3000 ms)
      player.setRepeat(const QuranRepeat(QuranRepeatMode.ayah, times: 2));
      await reach(player, 2500);
      expect(player.position.value?.ayah, 3);
      await reach(player, 3000);
      expect(
        player.position.value?.ayah,
        3,
        reason: 'end of ayah 3: back to its start',
      );
      expect(audio.player.position, const Duration(milliseconds: 2000));
      await reach(player, 2600); // second time through
      await reach(player, 3010);
      expect(
        player.position.value?.ayah,
        4,
        reason: 'played twice: on to ayah 4',
      );
      await reach(player, 4000);
      expect(
        audio.player.position,
        const Duration(milliseconds: 3000),
        reason: 'ayah 4 repeats too',
      );
      await player.stop();
    });

    test(
      'range 2–4 without end: back to ayah 2 after ayah 4, never beyond',
      () async {
        final player = await reading(const AyahRange(2, 1, 10));
        player.setRepeat(
          const QuranRepeat(QuranRepeatMode.range, surah: 2, from: 2, to: 4),
        );
        expect(
          player.position.value?.ayah,
          2,
          reason: 'outside the range: jumps to its start',
        );
        for (var round = 0; round < 3; round++) {
          await reach(player, 3500);
          await reach(player, 4000);
          expect(player.position.value?.ayah, 2);
        }
        await player.stop();
      },
    );

    test(
      'a pause between repeats: silent first, then the ayah again',
      () async {
        final player = await reading(const AyahRange(2, 1, 10));
        player.setRepeat(const QuranRepeat(QuranRepeatMode.ayah, gapMs: 300));
        final playsBefore = audio.player.plays;
        final late = Stopwatch()..start(); // a busy computer asks late
        await reach(player, 1000);
        expect(player.position.value?.ayah, 1);
        final wait = player.tick()!;
        expect(
          wait.inMilliseconds,
          inInclusiveRange(290 - late.elapsedMilliseconds, 300),
          reason: 'waiting out the pause',
        );
        await Future<void>.delayed(const Duration(milliseconds: 320));
        player.tick();
        await pumpEventQueue();
        expect(
          audio.player.plays,
          greaterThan(playsBefore),
          reason: 'sound again after the pause',
        );
        await player.stop();
      },
    );

    test('no repeat: the reading stops at the end; all twice: once more, then stops', () async {
      final off = await reading(const AyahRange(2, 1, 2));
      off.setRepeat(const QuranRepeat(QuranRepeatMode.off));
      await reach(off, 2300);
      expect(off.isActive, isFalse);

      final all = await reading(const AyahRange(2, 1, 2));
      all.setRepeat(const QuranRepeat(QuranRepeatMode.all, times: 2));
      await reach(all, 2300);
      expect(all.isActive, isTrue, reason: 'second time');
      expect(all.position.value?.ayah, 1);
      await reach(all, 2300);
      expect(all.isActive, isFalse, reason: 'played twice');
    });
  });

  group('the keys', () {
    test(
      'next and previous ayah cross from one range into the other',
      () async {
        final player = QuranPlayer(_catalog());
        await player.play([
          const AyahRange(2, 1, 2),
          const AyahRange(3, 1, 2),
        ], reciterId: 'r');
        expect(player.currentRange, const AyahRange(2, 1, 2));
        player
          ..nextAyah()
          ..nextAyah();
        await pumpEventQueue();
        expect(player.position.value?.surah, 3);
        player.previousAyah();
        await pumpEventQueue();
        expect(player.position.value?.surah, 2);
        player.previousAyah();
        expect(player.position.value?.ayah, 1, reason: 'nothing before it');
        await player.jumpTo(9);
        expect(player.rangeIndex.value, 1, reason: 'the last one there is');
        await player.stop();
        expect(player.currentRange, isNull);
      },
    );

    test('the volume stays between 0 and 1 and reaches the sound', () async {
      final player = QuranPlayer(_catalog());
      await player.play([const AyahRange(2, 1, 5)], reciterId: 'r');
      player.setVolume(.25);
      await pumpEventQueue();
      expect(audio.player.volume, .25);
      player.setVolume(7);
      expect(player.volume.value, 1);
      await player.stop();
    });

    test('dispose lets go of the sound', () async {
      final calls = StreamController<AudioInterruptionEvent>();
      final noisy = StreamController<void>();
      final player = QuranPlayer(
        _catalog(),
        interruptions: calls.stream,
        becomingNoisy: noisy.stream,
      );
      await player.play([const AyahRange(2, 1, 5)], reciterId: 'r');
      final fake = audio.player;
      await player.dispose();
      await pumpEventQueue();
      expect(audio.disposed, contains(fake.id));
      expect((calls.hasListener, noisy.hasListener), (false, false));
    });
  });

  group('when the sound fails', () {
    test('the text goes on, and the next range is tried anew', () async {
      final player = QuranPlayer(_catalog());
      audio.broken = true;
      await player.play([
        const AyahRange(2, 1, 5),
        const AyahRange(3, 1, 5),
      ], reciterId: 'r');
      expect(player.hasAudio.value, isFalse);
      expect(player.source.value, QuranAudioSource.none);
      expect(player.position.value?.surah, 2);
      audio.broken = false;
      await player.jumpTo(1);
      expect(player.hasAudio.value, isTrue);
      expect(audio.players, hasLength(2), reason: 'not the player that failed');
      await player.stop();
    });

    test(
      'an old player that does not close does not stop the reading',
      () async {
        final player = QuranPlayer(_catalog(), freshPlayerPerRange: true);
        audio.clings = true;
        await player.play([
          const AyahRange(2, 1, 5),
          const AyahRange(3, 1, 5),
        ], reciterId: 'r');
        await player.jumpTo(1);
        await pumpEventQueue();
        expect(audio.loads.last.uri, endsWith('/3.mp3'));
        audio.clings = false;
        await player.stop();
      },
    );

    test('no player from the system: the text goes on', () async {
      final player = QuranPlayer(_catalog());
      audio.none = true;
      await player.play([const AyahRange(2, 1, 5)], reciterId: 'r');
      await pumpEventQueue();
      expect(player.hasAudio.value, isFalse);
      expect(player.position.value?.surah, 2);
      await player.stop();
    });

    test('stopped meanwhile: it stays stopped', () async {
      final player = QuranPlayer(_catalog());
      audio
        ..broken = true
        ..onLoad = () => unawaited(player.stop());
      await player.play([const AyahRange(2, 1, 5)], reciterId: 'r');
      expect(player.isActive, isFalse);
    });

    test(
      'a browser that wants a touch first is told apart, and resumes',
      () async {
        final player = QuranPlayer(_catalog());
        audio.refuses = true;
        await player.play([const AyahRange(2, 1, 5)], reciterId: 'r');
        await pumpEventQueue();
        expect(player.needsGesture.value, isTrue);
        audio.refuses = false;
        final plays = audio.player.plays;
        player.resume();
        await pumpEventQueue();
        expect(player.needsGesture.value, isFalse);
        expect(audio.player.plays, plays + 1, reason: 'the touch is heard');
        await player.stop();
      },
    );
  });

  group('repeats at the edges', () {
    test('a recording that ends during a repeat starts over, also when the '
        'system had stopped it', () async {
      final player = QuranPlayer(_catalog());
      await player.play([const AyahRange(1, 1, 7)], reciterId: 'r');
      await pumpEventQueue();
      player.setRepeat(
        const QuranRepeat(QuranRepeatMode.range, surah: 1, from: 1, to: 7),
      );
      audio.player.stoppedBySystem();
      await pumpEventQueue();
      final plays = audio.player.plays;
      await audio.player.finish();
      expect(player.position.value, const ReadingPosition(1, 1));
      expect(audio.player.plays, greaterThan(plays));
      await player.stop();
    });

    test('a range played its times: the reading goes on after it', () async {
      final player = QuranPlayer(_catalog());
      await player.play([const AyahRange(2, 1, 10)], reciterId: 'r');
      await pumpEventQueue();
      player.setRepeat(
        const QuranRepeat(
          QuranRepeatMode.range,
          surah: 2,
          from: 1,
          to: 2,
          times: 1,
        ),
      );
      audio.player.at(const Duration(milliseconds: 2100));
      await pumpEventQueue();
      player.tick();
      expect(player.position.value?.ayah, 3);
      await player.stop();
    });

    test(
      'changed during the silence between two repeats: reads on at once',
      () async {
        final player = QuranPlayer(_catalog());
        await player.play([const AyahRange(2, 1, 10)], reciterId: 'r');
        await pumpEventQueue();
        player.setRepeat(const QuranRepeat(QuranRepeatMode.ayah, gapMs: 60000));
        audio.player.at(const Duration(milliseconds: 1000));
        await pumpEventQueue();
        player.tick();
        await pumpEventQueue();
        final plays = audio.player.plays;
        player.setRepeat(null);
        await pumpEventQueue();
        expect(audio.player.plays, greaterThan(plays));
        await player.stop();
      },
    );

    test('without a repeater "loop" decides at the end', () async {
      for (final loop in [true, false]) {
        final player = QuranPlayer(_catalog());
        await player.play(
          [const AyahRange(1, 1, 7)],
          reciterId: 'r',
          loop: loop,
        );
        await audio.player.finish();
        expect(player.isActive, loop);
        await player.stop();
      }
    });
  });

  // Found by reading the player against deliberate faults (2026-12-23).
  group('at the wrong moment', () {
    const long = QuranRepeat(QuranRepeatMode.ayah, gapMs: 60000);

    /// Reading Bakara, in the silence between two repeats.
    Future<QuranPlayer> inTheGap() async {
      final player = QuranPlayer(_catalog());
      await player.play([
        const AyahRange(2, 1, 10),
        const AyahRange(3, 1, 10),
      ], reciterId: 'r');
      await pumpEventQueue();
      player.setRepeat(long);
      audio.player.at(const Duration(milliseconds: 1000));
      await pumpEventQueue();
      player.tick();
      await pumpEventQueue();
      expect(player.tick()!.inMilliseconds, 1000, reason: 'waiting');
      return player;
    }

    test('an empty queue reads nothing, and ends what was read', () async {
      final player = QuranPlayer(_catalog());
      await player.jumpTo(0);
      await player.play([const AyahRange(2, 1, 5)], reciterId: 'r');
      await player.play([], reciterId: 'r');
      expect(player.isActive, isFalse);
      await player.jumpTo(1);
      expect(player.isActive, isFalse);
    });

    test('the next range does not wait out the silence of the last', () async {
      final player = await inTheGap();
      await player.jumpTo(1);
      await pumpEventQueue();
      audio.player.at(const Duration(milliseconds: 500));
      await pumpEventQueue();
      player.tick();
      expect(player.position.value?.word, 1, reason: 'the text follows');
      await player.stop();
    });

    test('▶ in the silence reads on, and the text follows', () async {
      final player = await inTheGap();
      player
        ..togglePause()
        ..togglePause();
      await pumpEventQueue();
      audio.player.at(const Duration(milliseconds: 500));
      await pumpEventQueue();
      player.tick();
      expect(player.position.value?.word, 1);
      await player.stop();
    });

    test('a refused sound does not start after the reading was stopped or '
        'moved on without sound', () async {
      final player = QuranPlayer(_catalog());
      audio.refuses = true;
      await player.play([
        const AyahRange(2, 1, 5),
        const AyahRange(5, 1, 5),
      ], reciterId: 'r');
      await pumpEventQueue();
      expect(player.needsGesture.value, isTrue);
      audio.refuses = false;
      await player.jumpTo(1); // nobody has recorded it
      player.resume();
      await pumpEventQueue();
      expect(audio.player.plays, 0, reason: "the old range's sound");

      audio.refuses = true;
      await player.jumpTo(0);
      await pumpEventQueue();
      audio.refuses = false;
      await player.stop();
      player.resume();
      await pumpEventQueue();
      expect(audio.player.plays, 0, reason: 'stopped');
    });

    test(
      'a refused sound, the app away and back: later ranges sound too',
      () async {
        int sounds() => audio.players.fold(0, (n, p) => n + p.plays);
        final player = QuranPlayer(_catalog());
        audio.refuses = true;
        await player.play([
          const AyahRange(2, 1, 5),
          const AyahRange(3, 1, 5),
        ], reciterId: 'r');
        await pumpEventQueue();
        audio.refuses = false;
        player
          ..pause()
          ..resume();
        await pumpEventQueue();
        final plays = sounds();
        expect(plays, 1);
        await player.stop();
        await player.jumpTo(1);
        await pumpEventQueue();
        expect(sounds(), greaterThan(plays));
        await player.stop();
      },
    );

    test('"loading" is about the file now wanted, not an older one', () async {
      final files = <int, Completer<String?>>{};
      final player = QuranPlayer(_catalog())
        ..resolveOnline = (c) => (files[c.surah] = Completer()).future;
      unawaited(player.play([const AyahRange(2, 1, 5)], reciterId: 'r'));
      await pumpEventQueue();
      expect(player.loading.value, isTrue);
      unawaited(player.play([const AyahRange(3, 1, 5)], reciterId: 'r'));
      await pumpEventQueue();
      files[2]!.complete('blob:2');
      await pumpEventQueue();
      expect(player.loading.value, isTrue, reason: 'surah 3 is still coming');
      await player.stop();
      expect(player.loading.value, isFalse);
      files[3]!.complete('blob:3');
      await pumpEventQueue();
      expect(audio.loads, isEmpty);
    });

    test('closed while a file is fetched: no error', () async {
      final file = Completer<String?>();
      final player = QuranPlayer(_catalog())
        ..resolveOnline = (_) => file.future;
      final playing = player.play([const AyahRange(2, 1, 5)], reciterId: 'r');
      await pumpEventQueue();
      await player.dispose();
      file.complete('blob:2');
      await expectLater(playing, completes);
    });

    test('closed while asking for a network: no error', () async {
      final net = Completer<bool>();
      final player = QuranPlayer(_catalog())
        ..canStream = (() => net.future)
        ..resolveOnline = (_) async => 'blob:2';
      final playing = player.play([const AyahRange(2, 1, 5)], reciterId: 'r');
      await pumpEventQueue();
      await player.dispose();
      net.complete(true);
      await expectLater(playing, completes);
    });
  });

  // A file may hold a part of a surah: its first second is then the tenth of
  // the surah, and every jump and every lit word has to count that in.
  group('a file that begins inside the surah', () {
    for (final inside in [true, false]) {
      test(inside ? 'in the app' : 'online', () async {
        final player = QuranPlayer(_part(inside: inside));
        await player.play([
          const AyahRange(2, 13, 15),
          const AyahRange(2, 11, 12),
        ], reciterId: 'r');
        await pumpEventQueue();
        final load = audio.loads.single;
        expect(load.start, const Duration(seconds: 2));
        expect(load.end, inside ? const Duration(milliseconds: 5250) : null);
        final zero = inside ? 0 : 2000; // where the player begins to count
        Future<Duration> heard(int ms) async {
          audio.player.at(Duration(milliseconds: zero + ms));
          await pumpEventQueue();
          return player.tick()!;
        }

        await heard(100);
        expect(player.position.value, const ReadingPosition(2, 13, word: 1));
        expect((await heard(1900)).inMilliseconds, inInclusiveRange(40, 100));
        expect(player.position.value?.ayah, 14);
        player.nextAyah();
        await pumpEventQueue();
        expect(audio.player.position, Duration(milliseconds: zero + 2000));
        player.replayAyah();
        await pumpEventQueue();
        expect(audio.player.position, Duration(milliseconds: zero + 2000));
        await heard(3100);
        expect(player.rangeIndex.value, 0, reason: 'the last word fades out');
        if (inside) {
          await audio.player.finish();
        } else {
          await heard(3260);
          await pumpEventQueue();
        }
        expect(player.rangeIndex.value, 1);
        expect(audio.loads.last.start, Duration.zero);
        await player.stop();
      });
    }
  });

  test('the basmala before the first ayah, and only there', () async {
    final player = QuranPlayer(_part(inside: false, basmala: true));
    await player.play([const AyahRange(2, 1, 5)], reciterId: 'r');
    await pumpEventQueue();
    expect(player.position.value, const ReadingPosition(2, 1, basmala: true));
    Future<void> heard(int ms) async {
      audio.player.at(Duration(milliseconds: ms));
      await pumpEventQueue();
      player.tick();
    }

    await heard(300);
    expect(player.position.value, const ReadingPosition(2, 1, basmala: true));
    await heard(900);
    expect(player.position.value, const ReadingPosition(2, 1, word: 1));
    player.nextAyah();
    expect(player.position.value, const ReadingPosition(2, 2));
    player.previousAyah();
    expect(player.position.value, const ReadingPosition(2, 1, basmala: true));
    await pumpEventQueue();
    expect(audio.player.position, Duration.zero);
    player.replayAyah();
    expect(player.position.value?.basmala, isTrue);
    await player.play([const AyahRange(2, 2, 5)], reciterId: 'r');
    expect(player.position.value, const ReadingPosition(2, 2));
    await player.stop();
  });

  group('without sound', () {
    Future<QuranPlayer> silent() async {
      final player = QuranPlayer(_catalog());
      await player.play([const AyahRange(5, 1, 3)], reciterId: 'r');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return player;
    }

    // A word lights 700 ms after its ayah began; tick() says how long until it.
    test('a jump begins the ayah at its beginning', () async {
      final late = Stopwatch()..start(); // a busy computer asks late
      final player = await silent();
      var wait = player.tick()!.inMilliseconds;
      expect(wait, inInclusiveRange(690 - late.elapsedMilliseconds, 400));
      late.reset();
      player.nextAyah();
      wait = player.tick()!.inMilliseconds;
      expect(wait, inInclusiveRange(690 - late.elapsedMilliseconds, 700));
      expect(player.position.value, const ReadingPosition(5, 2));
      await player.stop();
    });

    test('another speed changes the pace, not the place', () async {
      final player = await silent();
      player.setSpeed(2);
      expect(player.tick()!.inMilliseconds, inInclusiveRange(100, 200));
      await player.stop();
    });
  });

  test('without sound the words light at the reading pace', () async {
    final player = QuranPlayer(_catalog())
      ..silentWordCounts = ((r) async => [2, 2])
      ..setSpeed(2);
    // 700 ms of rest, 800 ms a word, 800 ms of rest; twice as fast.
    (int, int) due(Stopwatch real) => switch (real.elapsedMilliseconds * 2) {
      < 700 => (1, 0),
      < 1500 => (1, 1),
      < 2300 => (1, 2),
      < 3100 => (1, 2), // the last word stays lit
      < 3800 => (2, 0),
      _ => (2, 1),
    };
    // The player's own clock started between these two.
    final before = Stopwatch()..start();
    await player.play([const AyahRange(5, 1, 2)], reciterId: 'r');
    final after = Stopwatch()..start();
    var checked = 0;
    while (before.elapsedMilliseconds < 2100) {
      final least = due(after);
      final wait = player.tick()!.inMilliseconds;
      final at = player.position.value!;
      // On a busy computer the two may differ: then nothing can be said.
      if (due(before) == least) {
        expect((at.ayah, at.word), least);
        checked++;
      }
      expect(wait, inInclusiveRange(1, 400));
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(checked, greaterThan(0));
    await player.stop();
  });

  test('an ayah begins with its first millisecond', () async {
    final player = QuranPlayer(_part(inside: false, basmala: true));
    await player.play([const AyahRange(2, 1, 5)], reciterId: 'r');
    await pumpEventQueue();
    player.tick();
    player.pause(); // playing, the position runs on with the clock
    await pumpEventQueue();
    for (final (ms, at) in const [
      (799, ReadingPosition(2, 1, basmala: true)),
      (800, ReadingPosition(2, 1, word: 1)),
      (999, ReadingPosition(2, 1, word: 1)),
      (1000, ReadingPosition(2, 2, word: 1)),
      (4999, ReadingPosition(2, 5, word: 1)),
      (5249, ReadingPosition(2, 5, word: 1)), // stays until the end
    ]) {
      audio.player.at(Duration(milliseconds: ms));
      await pumpEventQueue();
      expect(player.tick()!.inMilliseconds, inInclusiveRange(40, 1000));
      expect(player.position.value, at, reason: '$ms ms');
    }
    await player.stop();
  });

  group('counts of a repeat', () {
    const twice = QuranRepeat(
      QuranRepeatMode.range,
      surah: 2,
      from: 1,
      to: 2,
      times: 2,
    );
    late QuranPlayer player;

    setUp(() async {
      player = QuranPlayer(_catalog());
      await player.play([
        const AyahRange(2, 1, 10),
        const AyahRange(3, 1, 10),
      ], reciterId: 'r');
      await pumpEventQueue();
    });
    tearDown(() => player.stop());

    Future<int> reach(int ms) async {
      audio.player.at(Duration(milliseconds: ms));
      await pumpEventQueue();
      player.tick();
      await pumpEventQueue();
      return player.position.value!.ayah;
    }

    test('a listener who goes back hears the range twice again', () async {
      player.setRepeat(twice);
      expect(await reach(2000), 1);
      expect(await reach(500), 1);
      expect(await reach(2000), 3, reason: 'played twice');
      player
        ..previousAyah()
        ..previousAyah();
      await pumpEventQueue();
      expect(await reach(2000), 1, reason: 'counted anew');
    });

    test('a range of another surah is not repeated here', () async {
      await player.jumpTo(1);
      player.setRepeat(twice);
      expect(await reach(2000), 3);
    });

    test('a range of a single ayah', () async {
      player.setRepeat(
        const QuranRepeat(QuranRepeatMode.range, surah: 2, from: 2, to: 2),
      );
      expect(await reach(2000), 2);
    });

    test('the last ayah of a range repeats too', () async {
      for (var i = 0; i < 9; i++) {
        player.nextAyah();
      }
      player.setRepeat(const QuranRepeat(QuranRepeatMode.ayah));
      expect(await reach(10000), 10);
      expect(audio.player.position, const Duration(seconds: 9));
      expect(player.rangeIndex.value, 0);
    });
  });

  test('a new player says nothing that is not so', () {
    final p = QuranPlayer(_catalog());
    expect(
      [p.hasAudio, p.needsGesture, p.userPaused, p.loading].map((v) => v.value),
      everyElement(isFalse),
    );
    expect((p.isActive, p.tick(), p.currentRange), (false, null, null));
    p
      ..togglePause()
      ..pause()
      ..resume()
      ..replayAyah()
      ..nextAyah()
      ..previousAyah();
    expect((p.isActive, p.userPaused.value), (false, false));
  });

  test('read again from the start unless told otherwise', () async {
    final player = QuranPlayer(_catalog());
    await player.play([const AyahRange(1, 1, 7)], reciterId: 'r');
    await audio.player.finish();
    expect(player.isActive, isTrue);
    await player.stop();
  });

  test(
    'back at the very first ayah reads it again, without a new load',
    () async {
      final player = QuranPlayer(_catalog());
      await player.play([const AyahRange(2, 1, 5)], reciterId: 'r');
      await pumpEventQueue();
      player.previousAyah();
      await pumpEventQueue();
      expect(audio.loads, hasLength(1));
      await player.stop();
    },
  );

  test('a range repeat leaves a reading inside it where it is', () async {
    final player = QuranPlayer(_catalog());
    await player.play([const AyahRange(2, 1, 10)], reciterId: 'r');
    await pumpEventQueue();
    player
      ..nextAyah()
      ..nextAyah()
      ..setRepeat(
        const QuranRepeat(QuranRepeatMode.range, surah: 2, from: 1, to: 3),
      );
    expect(player.position.value?.ayah, 3);
    player.setRepeat(
      const QuranRepeat(QuranRepeatMode.range, surah: 3, from: 5, to: 6),
    );
    expect(player.position.value?.ayah, 3, reason: 'about another surah');
    await player.stop();
  });

  test('the app away: silent until it is back, also over ranges', () async {
    final player = QuranPlayer(_catalog());
    int sounds() => audio.players.fold(0, (n, p) => n + p.plays);
    await player.play([
      const AyahRange(2, 1, 5),
      const AyahRange(3, 1, 5),
    ], reciterId: 'r');
    await pumpEventQueue();
    final before = sounds();
    player.pause();
    await pumpEventQueue();
    expect(audio.player.pauses, 1);
    player.pause();
    await player.jumpTo(1);
    await pumpEventQueue();
    expect(sounds(), before);
    player.resume();
    await pumpEventQueue();
    expect(sounds(), before + 1);
    await player.stop();
  });

  // Regression (2026-12-09, iOS): choosing a new reading while one played froze it:
  // a tick during the fetch read Bakara 200 against Fâtiha's 7-ayah clip (RangeError).
  test(
    'a tick while the next range loads never reads it against the old clip',
    () async {
      final player = QuranPlayer(_catalog());
      await player.play([const AyahRange(1, 1, 7)], reciterId: 'r');
      final switching = player.play([
        const AyahRange(2, 200, 202),
      ], reciterId: 'r');
      expect(player.tick, returnsNormally);
      await switching;
      expect(audio.loads.last.uri, endsWith('/2.mp3'));
      player.tick();
      expect(player.position.value?.ayah, 200);
      await player.stop();
    },
  );

  test(
    'bundled passages play their own clipped file, then the next one',
    () async {
      final player = QuranPlayer(_catalog());
      await player.play([
        const AyahRange(1, 1, 7),
        const AyahRange(112, 1, 4),
      ], reciterId: 'r');
      expect(audio.loads.last.uri, contains('r/001_001_007.opus'));
      expect(audio.loads.last.clipped, isTrue);
      await audio.player.finish();
      // just_audio writes the asset to a real file before it loads it.
      for (var i = 0; i < 1000 && audio.loads.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(audio.loads.last.uri, contains('r/112_001_004.opus'));
      await player.stop();
    },
  );

  test('a quran.com reader: its surah is fetched before it plays, then its file loads', () async {
    final reader = QuranCom.reciters(
      only: [7],
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'audio_file': {
              'audio_url': 'https://cdn.test/7/112.mp3',
              'timestamps': [
                for (var a = 1; a <= 4; a++)
                  {
                    'verse_key': '112:$a',
                    'timestamp_from': (a - 1) * 1000,
                    'timestamp_to': a * 1000,
                    'segments': [
                      [1, (a - 1) * 1000, a * 1000],
                    ],
                  },
              ],
            },
          }),
          200,
        ),
      ),
    );
    final player = QuranPlayer(AudioCatalog.empty.withReciters(reader));
    await player.play([const AyahRange(112, 1, 4)], reciterId: 'qurancom_7');
    expect(audio.loads.last.uri, 'https://cdn.test/7/112.mp3');
    expect(player.source.value, QuranAudioSource.online);
    await player.stop();
  });
}

/// Fâtiha and İhlâs bundled; Fâtiha, Bakara and Âl-i İmrân online. One second per ayah.
AudioCatalog _catalog({bool download = false}) {
  List<List<Object>> ayahs(int n) => [
    for (var a = 1; a <= n; a++)
      [
        a,
        (a - 1) * 1000,
        a * 1000,
        <int>[1, (a - 1) * 1000, a * 1000],
      ],
  ];
  Map<String, Object?> online(int s, int n) => {
    's': s,
    'from': 1,
    'to': n,
    'file': null,
    'offset': 0,
    'basmalaEnd': null,
    'ayahs': ayahs(n),
    'url': 'https://audio.test/r/$s.mp3',
    'download': download,
  };
  Map<String, Object?> bundled(int s, int n) => {
    's': s,
    'from': 1,
    'to': n,
    'offset': 0,
    'basmalaEnd': null,
    'ayahs': ayahs(n),
    'file':
        'r/${s.toString().padLeft(3, '0')}_001_${n.toString().padLeft(3, '0')}.opus',
    'url': 'https://audio.test/r/$s.mp3',
  };
  return AudioCatalog.parse(
    'assets/quran_audio',
    jsonEncode({
      'reciters': [
        {
          'id': 'r',
          'tr': 'Okuyan',
          'en': 'Reciter',
          'clips': [
            bundled(1, 7),
            bundled(112, 4),
            online(1, 7),
            online(2, 286),
            online(3, 200),
          ],
        },
        // Records only Bakara (like İsmail Biçer: part of the Quran).
        {
          'id': 'p',
          'tr': 'Kısmi',
          'en': 'Partial',
          'clips': [
            {...online(2, 286), 'url': 'https://audio.test/p/2.mp3'},
          ],
        },
      ],
    }),
  );
}

/// Bakara's ayahs 11–20 in a file of their own, inside the app or online; with
/// [basmala] its first ten, the first ayah 800 ms after the start.
AudioCatalog _part({required bool inside, bool basmala = false}) {
  final from = basmala ? 1 : 11;
  return AudioCatalog.parse(
    'assets/quran_audio',
    jsonEncode({
      'reciters': [
        {
          'id': 'r',
          'tr': 'Okuyan',
          'en': 'Reciter',
          'clips': [
            {
              's': 2,
              'from': from,
              'to': from + 9,
              'offset': (from - 1) * 1000,
              'basmalaEnd': basmala ? 800 : null,
              'ayahs': [
                for (var a = from; a < from + 10; a++)
                  [
                    a,
                    a == 1 ? 800 : (a - 1) * 1000,
                    a * 1000,
                    <int>[1, a == 1 ? 800 : (a - 1) * 1000, a * 1000],
                  ],
              ],
              'file': inside ? 'r/002_011_020.opus' : null,
              'url': 'https://audio.test/r/2-part.mp3',
            },
          ],
        },
      ],
    }),
  );
}

// Interruptions (owner, 2026-12-12): a call must stop the recitation and it
// must go on when the call ends, like a music app; another app taking the
// sound for good or unplugged headphones leave it paused until ▶.
// ignore: library_private_types_in_public_api
void interruptionTests(_FakeAudio Function() audio) {
  AudioInterruptionEvent begin(AudioInterruptionType t) =>
      AudioInterruptionEvent(true, t);
  AudioInterruptionEvent end(AudioInterruptionType t) =>
      AudioInterruptionEvent(false, t);

  test(
    'a call pauses; the next range waits; the call ends → goes on',
    () async {
      final calls = StreamController<AudioInterruptionEvent>();
      final player = QuranPlayer(_catalog(), interruptions: calls.stream);
      await player.play([
        const AyahRange(1, 1, 7),
        const AyahRange(2, 1, 286),
      ], reciterId: 'r');
      await pumpEventQueue();
      final fake = audio().player;
      final pauses = fake.pauses;
      calls.add(begin(AudioInterruptionType.pause));
      await pumpEventQueue();
      expect(fake.pauses, greaterThan(pauses), reason: 'the call pauses');
      final plays = audio().players.fold<int>(0, (n, p) => n + p.plays);
      await fake.finish();
      expect(
        player.position.value?.surah,
        2,
        reason: 'moved to the next range',
      );
      expect(
        audio().players.fold<int>(0, (n, p) => n + p.plays),
        plays,
        reason: 'no sound during the call',
      );
      calls.add(end(AudioInterruptionType.pause));
      await pumpEventQueue();
      expect(
        audio().players.fold<int>(0, (n, p) => n + p.plays),
        greaterThan(plays),
        reason: 'the call ended: the recitation goes on',
      );
      expect(player.userPaused.value, isFalse);
      await player.stop();
      await calls.close();
    },
  );

  test('paused by hand, a call changes nothing, nor do headphones', () async {
    final calls = StreamController<AudioInterruptionEvent>();
    final noisy = StreamController<void>();
    final player = QuranPlayer(
      _catalog(),
      interruptions: calls.stream,
      becomingNoisy: noisy.stream,
    );
    noisy.add(null);
    calls.add(begin(AudioInterruptionType.pause));
    await pumpEventQueue();
    expect(player.userPaused.value, isFalse, reason: 'nothing was read');
    await player.play([const AyahRange(2, 1, 286)], reciterId: 'r');
    await pumpEventQueue();
    player.togglePause();
    await pumpEventQueue();
    final plays = audio().player.plays;
    calls
      ..add(begin(AudioInterruptionType.pause))
      ..add(end(AudioInterruptionType.pause));
    await pumpEventQueue();
    expect(audio().player.plays, plays, reason: 'it was silent before');
    expect(player.userPaused.value, isTrue);
    player.togglePause();
    await pumpEventQueue();
    expect(audio().player.plays, plays + 1);
    await player.stop();
    await calls.close();
    await noisy.close();
  });

  test(
    '▶ after another app took the sound plays, and a call still pauses',
    () async {
      final calls = StreamController<AudioInterruptionEvent>();
      final player = QuranPlayer(_catalog(), interruptions: calls.stream);
      await player.play([const AyahRange(2, 1, 286)], reciterId: 'r');
      await pumpEventQueue();
      calls.add(begin(AudioInterruptionType.unknown));
      await pumpEventQueue();
      final (plays, pauses) = (audio().player.plays, audio().player.pauses);
      player.togglePause();
      await pumpEventQueue();
      expect(audio().player.plays, plays + 1);
      calls.add(begin(AudioInterruptionType.pause));
      await pumpEventQueue();
      expect(audio().player.pauses, pauses + 1);
      await player.stop();
      await calls.close();
    },
  );

  test('another app takes the sound for good: paused until ▶', () async {
    final calls = StreamController<AudioInterruptionEvent>();
    final player = QuranPlayer(_catalog(), interruptions: calls.stream);
    await player.play([const AyahRange(2, 1, 286)], reciterId: 'r');
    calls.add(begin(AudioInterruptionType.unknown));
    await pumpEventQueue();
    expect(player.userPaused.value, isTrue, reason: 'shown as paused');
    await player.stop();
    await calls.close();
  });

  test('a duck is left to the system; headphones out pause', () async {
    final calls = StreamController<AudioInterruptionEvent>();
    final noisy = StreamController<void>();
    final player = QuranPlayer(
      _catalog(),
      interruptions: calls.stream,
      becomingNoisy: noisy.stream,
    );
    await player.play([const AyahRange(2, 1, 286)], reciterId: 'r');
    await pumpEventQueue();
    final pauses = audio().player.pauses;
    calls.add(begin(AudioInterruptionType.duck));
    await pumpEventQueue();
    expect(audio().player.pauses, pauses, reason: 'a navigation prompt');
    expect(player.userPaused.value, isFalse);
    noisy.add(null);
    await pumpEventQueue();
    expect(player.userPaused.value, isTrue, reason: 'no sudden loudspeaker');
    await player.stop();
    await calls.close();
    await noisy.close();
  });

  test(
    'a call that ends with the sound given to another app: paused',
    () async {
      final calls = StreamController<AudioInterruptionEvent>();
      final player = QuranPlayer(_catalog(), interruptions: calls.stream);
      await player.play([const AyahRange(2, 1, 286)], reciterId: 'r');
      calls.add(begin(AudioInterruptionType.pause));
      await pumpEventQueue();
      expect(player.userPaused.value, isFalse);
      calls.add(end(AudioInterruptionType.unknown));
      await pumpEventQueue();
      expect(player.userPaused.value, isTrue, reason: '▶ brings it back');
      await player.stop();
      await calls.close();
    },
  );

  test(
    '▶ during a call plays at once; a later call end changes nothing',
    () async {
      final calls = StreamController<AudioInterruptionEvent>();
      final player = QuranPlayer(_catalog(), interruptions: calls.stream);
      await player.play([const AyahRange(2, 1, 286)], reciterId: 'r');
      calls.add(begin(AudioInterruptionType.pause));
      await pumpEventQueue();
      final plays = audio().player.plays;
      player.togglePause();
      await pumpEventQueue();
      expect(audio().player.plays, greaterThan(plays));
      expect(player.userPaused.value, isFalse);
      calls.add(end(AudioInterruptionType.unknown));
      await pumpEventQueue();
      expect(player.userPaused.value, isFalse);
      await player.stop();
      await calls.close();
    },
  );
}

class _Load {
  _Load(this.uri, this.start, this.end, this.clipped);
  final String uri;
  final Duration start;
  final Duration? end;
  final bool clipped;
}

class _FakeAudio extends JustAudioPlatform {
  final loads = <_Load>[];
  final players = <_FakePlayer>[];
  final disposed = <String>{};
  _FakePlayer get player => players.last;

  /// Loading fails, as without internet or with a damaged file.
  bool broken = false;

  /// play() is refused, as by a browser before the first touch.
  bool refuses = false;
  void Function()? onLoad;

  /// The system gives no player at all.
  bool none = false;

  /// The system does not let go of a player.
  bool clings = false;

  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async {
    if (none) throw PlatformException(code: '2', message: 'no player');
    final p = _FakePlayer(request.id, this);
    players.add(p);
    return p;
  }

  @override
  Future<DisposePlayerResponse> disposePlayer(
    DisposePlayerRequest request,
  ) async {
    if (clings) throw PlatformException(code: '1', message: 'busy');
    disposed.add(request.id);
    return DisposePlayerResponse();
  }

  @override
  Future<DisposeAllPlayersResponse> disposeAllPlayers(
    DisposeAllPlayersRequest request,
  ) async => DisposeAllPlayersResponse();
}

class _FakePlayer extends AudioPlayerPlatform {
  _FakePlayer(super.id, this.audio);

  final _FakeAudio audio;
  final loaded = <String>[];
  final _events = StreamController<PlaybackEventMessage>.broadcast();
  final _data = StreamController<PlayerDataMessage>.broadcast();
  Duration _pos = Duration.zero;
  ProcessingStateMessage _state = ProcessingStateMessage.idle;

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;

  @override
  Stream<PlayerDataMessage> get playerDataMessageStream => _data.stream;

  void _emit() => _events.add(
    PlaybackEventMessage(
      processingState: _state,
      updateTime: DateTime.now(),
      updatePosition: _pos,
      bufferedPosition: _pos,
      duration: const Duration(hours: 3),
      icyMetadata: null,
      currentIndex: 0,
      androidAudioSessionId: null,
    ),
  );

  Duration get position => _pos;

  /// Jumps the playback position (as if the recording had played that far).
  void at(Duration d) {
    _pos = d;
    _emit();
  }

  /// The system stopped the sound without asking us.
  void stoppedBySystem() => _data.add(PlayerDataMessage(playing: false));

  /// The loaded recording plays to its end.
  Future<void> finish() async {
    _pos = const Duration(hours: 3);
    _state = ProcessingStateMessage.completed;
    _emit();
    await pumpEventQueue();
  }

  /// A stray "completed" while the new file has only just started (position unchanged).
  Future<void> emitCompletedFromOldFile() async {
    _state = ProcessingStateMessage.completed;
    _emit();
    await pumpEventQueue();
  }

  @override
  Future<LoadResponse> load(LoadRequest request) async {
    audio.onLoad?.call();
    if (audio.broken) throw PlatformException(code: '0', message: 'broken');
    var m = request.audioSourceMessage;
    if (m is ConcatenatingAudioSourceMessage) {
      m = m.children.single; // just_audio's one-item playlist
    }
    final clipped = m is ClippingAudioSourceMessage;
    final uri = clipped ? m.child.uri : (m as UriAudioSourceMessage).uri;
    loaded.add(uri);
    audio.loads.add(
      _Load(
        uri,
        clipped
            ? (m.start ?? Duration.zero)
            : (request.initialPosition ?? Duration.zero),
        clipped ? m.end : null,
        clipped,
      ),
    );
    _pos = clipped ? Duration.zero : (request.initialPosition ?? Duration.zero);
    _state = ProcessingStateMessage.ready;
    _emit();
    return LoadResponse(duration: const Duration(hours: 3));
  }

  int plays = 0;

  @override
  Future<PlayResponse> play(PlayRequest request) async {
    if (audio.refuses) throw PlatformException(code: 'NotAllowedError');
    plays++;
    return PlayResponse();
  }

  int pauses = 0;

  @override
  Future<PauseResponse> pause(PauseRequest request) async {
    pauses++;
    return PauseResponse();
  }

  @override
  Future<SeekResponse> seek(SeekRequest request) async {
    _pos = request.position ?? Duration.zero;
    _emit();
    return SeekResponse();
  }

  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest request) async {
    volume = request.volume;
    return SetVolumeResponse();
  }

  double volume = 1;
  double speed = 1;

  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest request) async {
    speed = request.speed;
    return SetSpeedResponse();
  }

  @override
  Future<SetLoopModeResponse> setLoopMode(SetLoopModeRequest request) async =>
      SetLoopModeResponse();
  @override
  Future<SetShuffleModeResponse> setShuffleMode(
    SetShuffleModeRequest request,
  ) async => SetShuffleModeResponse();
  @override
  Future<DisposeResponse> dispose(DisposeRequest request) async {
    if (audio.clings) throw PlatformException(code: '1', message: 'busy');
    return DisposeResponse();
  }
}
