import 'dart:math' as math;
import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import 'package:quran_sync/src/audio_catalog.dart';
import 'package:quran_sync/src/model.dart';

/// Where a range's sound comes from.
enum QuranAudioSource {
  /// Inside the app (works offline).
  bundled,

  /// Downloaded earlier and kept on the device (works offline).
  downloaded,

  /// Streamed (needs the internet).
  online,

  /// No sound: the text moves at a reading pace.
  none,
}

/// Plays a queue of ayah ranges with one reciter and tells where the recitation is.
///
/// It owns no timer: call [tick] whenever you like (the host's single timer) and arm
/// that timer again within the returned delay, so the highlight moves word by word.
/// Ranges the reciter has no audio for are shown at a calm reading pace instead.
/// Seeking to the exact second. The source MP3s are constant-bitrate but carry a seek
/// table that players trust over the bitrate (Chrome was 2.6 s off at Haşr 18):
/// Android uses the bitrate always, Apple decodes precisely. No effect on Opus.
const _exactSeeking = ProgressiveAudioSourceOptions(
  androidExtractorOptions: AndroidExtractorOptions(
    constantBitrateSeekingAlwaysEnabled: true,
  ),
  darwinAssetOptions: DarwinAssetOptions(preferPreciseDurationAndTiming: true),
);

/// What the repeater loops.
enum QuranRepeatMode {
  /// No repeat: the reading stops at the end of the queue.
  off,

  /// The current ayah; with [QuranRepeat.times] each ayah that many times, then the next.
  ayah,

  /// Ayahs [QuranRepeat.from]..[QuranRepeat.to] of [QuranRepeat.surah].
  range,

  /// The whole queue, from the start again.
  all,
}

/// The repeater's setting: [mode], how many times in all ([times]; 0 = no end) and
/// a silence of [gapMs] before each ayah or range repeat (time to recite it back).
class QuranRepeat {
  /// A repeater setting; [surah], [from] and [to] matter for [QuranRepeatMode.range].
  const QuranRepeat(
    this.mode, {
    this.surah = 0,
    this.from = 0,
    this.to = 0,
    this.times = 0,
    this.gapMs = 0,
  });

  /// What is repeated.
  final QuranRepeatMode mode;

  /// Surah of a range repeat.
  final int surah;

  /// First ayah of a range repeat.
  final int from;

  /// Last ayah of a range repeat.
  final int to;

  /// How many times in all (0 = without end).
  final int times;

  /// Silence before each repeat, in ms.
  final int gapMs;

  @override
  bool operator ==(Object other) =>
      other is QuranRepeat &&
      other.mode == mode &&
      other.surah == surah &&
      other.from == from &&
      other.to == to &&
      other.times == times &&
      other.gapMs == gapMs;

  @override
  int get hashCode => Object.hash(mode, surah, from, to, times, gapMs);
}

/// Plays ayah ranges with one reader and reports the word being recited; see the library docs.
class QuranPlayer {
  /// A player for [catalog]. [freshPlayerPerRange]: a new audio player for every range (default on the web).
  ///
  /// Interruptions are handled like a music app: a phone call or another app's
  /// short sound pauses the recitation and it goes on when that ends; another
  /// app taking the sound for good, or headphones unplugged, pause it as if the
  /// user had pressed pause. [interruptions] and [becomingNoisy] default to the
  /// device's audio session (none on the web); tests pass their own.
  QuranPlayer(
    this.catalog, {
    bool? freshPlayerPerRange,
    Stream<AudioInterruptionEvent>? interruptions,
    Stream<void>? becomingNoisy,
  }) : freshPlayerPerRange = freshPlayerPerRange ?? kIsWeb {
    if (interruptions != null || becomingNoisy != null) {
      _listen(interruptions, becomingNoisy);
    } else if (!kIsWeb) {
      unawaited(
        AudioSession.instance.then((s) {
          if (!_disposed) {
            _listen(s.interruptionEventStream, s.becomingNoisyEventStream);
          }
        }),
      );
    }
  }

  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  StreamSubscription<void>? _noisySub;
  bool _disposed = false;

  /// Held by a phone call or another app's short sound; goes on when it ends.
  bool _interrupted = false;

  void _listen(
    Stream<AudioInterruptionEvent>? interruptions,
    Stream<void>? becomingNoisy,
  ) {
    _interruptionSub = interruptions?.listen(_onInterruption);
    _noisySub = becomingNoisy?.listen((_) {
      if (isActive && !userPaused.value) _holdByUser();
    });
  }

  /// A duck (a navigation prompt, a notification) is left to the system, which
  /// lowers our volume itself. A pause (a call) holds the recitation until its
  /// end; a loss for good ("unknown": another app plays music) becomes a user
  /// pause, so ▶ brings it back and nothing starts by surprise.
  void _onInterruption(AudioInterruptionEvent e) {
    if (e.type == AudioInterruptionType.duck) return;
    if (e.begin) {
      if (!isActive || userPaused.value || _interrupted) return;
      if (e.type == AudioInterruptionType.pause) {
        _interrupted = true;
        _player?.pause();
        _silent.stop();
      } else {
        _holdByUser();
      }
      return;
    }
    if (!_interrupted) return;
    _interrupted = false;
    if (e.type == AudioInterruptionType.pause) {
      _go();
    } else {
      userPaused.value = true;
    }
  }

  void _holdByUser() {
    _interrupted = false;
    userPaused.value = true;
    _player?.pause();
    _silent.stop();
  }

  /// Where the readers and clips come from.
  final AudioCatalog catalog;

  /// A new audio player for every range, the old one disposed. On by default on the
  /// web: there one audio element switching files could keep playing the old file
  /// (2026-12-05: Bakara's sound under Fâtiha's text).
  final bool freshPlayerPerRange;

  /// Where the reading is; null = stopped.
  final ValueNotifier<ReadingPosition?> position = ValueNotifier(null);

  /// Index in the queue of the range being read (the host may save it to resume).
  final ValueNotifier<int> rangeIndex = ValueNotifier(0);

  /// True while the current range has real audio (false = text only).
  final ValueNotifier<bool> hasAudio = ValueNotifier(false);

  /// True when the platform refused to start sound until the user interacts
  /// (browsers' autoplay rule); call [resume] from a key press or tap.
  final ValueNotifier<bool> needsGesture = ValueNotifier(false);

  /// Paused by the user (pause / resume key); survives the app going to the background.
  final ValueNotifier<bool> userPaused = ValueNotifier(false);

  /// The recitation's own volume, 0–1 (on top of the device's volume).
  final ValueNotifier<double> volume = ValueNotifier(1);

  /// Volume 0–1, kept for later ranges.
  void setVolume(double v) {
    volume.value = v.clamp(0.0, 1.0);
    _player?.setVolume(volume.value);
  }

  /// Recitation speed (1 = as recorded). The highlight follows the audio's own
  /// position, so it stays on the word being heard at any speed; the text-only pace
  /// and [tick]'s waits are scaled to match.
  final ValueNotifier<double> speed = ValueNotifier(1);

  /// Speed (0.5–2), kept for later ranges.
  void setSpeed(double v) {
    v = v.clamp(0.5, 2.0);
    if (v == speed.value) return;
    // Text only: keep the reading where it is, only the pace changes from here.
    final now = _silentMs;
    speed.value = v;
    _silentShift = now - (_silent.elapsedMilliseconds * v).round();
    _player?.setSpeed(v);
  }

  /// Text-only reading clock, in reading-pace ms (sped up with [speed]).
  int get _silentMs =>
      (_silent.elapsedMilliseconds * speed.value).round() + _silentShift;

  /// Reading time [ms] as wall-clock time at the current [speed].
  Duration _real(int ms) => Duration(milliseconds: (ms / speed.value).round());

  /// The repeater; null = the `loop` given to [play] decides what happens at the end.
  final ValueNotifier<QuranRepeat?> repeat = ValueNotifier(null);

  int _anchor = 1; // ayah mode: the ayah being repeated
  int _plays = 1; // how many times the ayah / range has started
  int _queuePlays = 1; // all mode: how many times the queue has started
  bool _rangeDone = false; // range mode: played its times, reading went on
  int?
  _awaitBelow; // after a repeat jump: positions from here up are the old ones
  final _gap = Stopwatch();

  /// Sets the repeater. An ayah repeat holds the current ayah; a range repeat starts
  /// at its first ayah when the reading is outside it.
  void setRepeat(QuranRepeat? r) {
    if (r == repeat.value) return; // the same setting keeps its counts
    repeat.value = r;
    _plays = 1;
    _queuePlays = 1;
    _rangeDone = false;
    _awaitBelow = null;
    if (_gap.isRunning) {
      _gap
        ..stop()
        ..reset();
      _go();
    }
    final p = position.value;
    if (p == null || _queue.isEmpty) return;
    if (r?.mode == QuranRepeatMode.ayah) _anchor = p.ayah;
    if (r != null &&
        r.mode == QuranRepeatMode.range &&
        p.surah == r.surah &&
        (p.ayah < r.from || p.ayah > r.to)) {
      _seekToAyah(r.from, manual: false);
    }
  }

  /// The queue entry being read (its ayahs are what a range repeat can choose from).
  AyahRange? get currentRange => isActive ? _queue[rangeIndex.value] : null;

  /// Play was pressed but the sound has not come yet (stream loading).
  final ValueNotifier<bool> loading = ValueNotifier(false);

  bool _soundBegan =
      false; // this range's sound has really started (a word may light up)

  /// Where the current range's sound comes from.
  final ValueNotifier<QuranAudioSource> source = ValueNotifier(
    QuranAudioSource.none,
  );

  /// The local copy of a downloaded clip, or null (set by the host's downloader).
  String? Function(Reciter reciter, Clip clip)? localFile;

  /// Whether streaming can work now (the host asks the device); null = always try.
  /// Without it and without a local copy, the text moves on silently and the screen
  /// says to connect or download, instead of waiting for a stream that never comes.
  Future<bool> Function()? canStream;

  /// Turns an online clip into what the player should open (e.g. a browser fetches our
  /// Opus file into memory: exact seeking, and hosts that refuse `<audio src>`).
  /// Null result or no hook = the clip's own link ([Clip.webUrl] first on the web).
  Future<String?> Function(Clip clip)? resolveOnline;

  /// Reading pace without audio, per word.
  static const silentWordMs = 800;

  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _stateSub;
  List<AyahRange> _queue = const [];
  bool _loop = false;
  Reciter? _reciter;

  /// Reciter used for parts the chosen one has not recorded (e.g. İsmail Biçer: 66 of
  /// 114 surahs). Null = such parts show the text only.
  String? fallbackReciterId;

  /// Who is heard now: the chosen reciter, or [fallbackReciterId]'s for a part the
  /// chosen one lacks.
  final playingReciter = ValueNotifier<Reciter?>(null);
  Clip? _clip;
  int _startMs = 0; // chapter ms where the playing clip region begins
  int _endMs = 0; // chapter ms where it ends
  int _posBase = 0; // added to the player's position to get chapter ms
  bool _streamed =
      false; // whole online chapter, no clipping: the end is watched in tick()
  int _session = 0; // bumps on every play/stop so late callbacks are ignored
  final _silent = Stopwatch();
  List<int> _silentAyahEnds =
      const []; // cumulative ms per ayah of the current range
  bool _paused = false; // held while another app is in front
  int _silentShift =
      0; // text-only mode: ms added to the stopwatch after a seek

  bool get _held => _paused || userPaused.value || _interrupted;

  /// Whether a reading is going on.
  bool get isActive => position.value != null;

  /// Starts reading [queue] from [start] with [reciterId]; with [loop] it starts over at the end.
  /// With [paused] it only shows the first ayah and waits for [togglePause].
  Future<void> play(
    List<AyahRange> queue, {
    required String reciterId,
    int start = 0,
    bool loop = true,
    bool paused = false,
  }) async {
    _queue = queue;
    _loop = loop;
    _reciter = catalog.reciter(reciterId);
    _paused = false;
    _interrupted = false;
    userPaused.value = paused;
    _queuePlays = 1;
    if (queue.isEmpty) return stop();
    await _startRange(start.clamp(0, queue.length - 1), ++_session);
  }

  /// Stops the reading; [position] becomes null.
  Future<void> stop() async {
    _session++;
    _interrupted = false;
    _clip = null;
    needsGesture.value = false;
    loading.value = false;
    _gap
      ..stop()
      ..reset();
    _silent
      ..stop()
      ..reset();
    position.value = null;
    await _player?.stop();
  }

  /// Another app came to the front: hold the recitation.
  void pause() {
    if (!isActive || _paused) return;
    _paused = true;
    _player?.pause();
    _silent.stop();
  }

  /// Continues after a pause.
  void resume() {
    if (!_paused && !needsGesture.value) return;
    _paused = false;
    _go();
  }

  /// Pause / resume by the user.
  void togglePause() {
    if (!isActive) return;
    if (_interrupted) {
      _interrupted = false;
      userPaused.value = false;
      _go();
      return;
    }
    userPaused.value = !userPaused.value;
    if (userPaused.value) {
      _player?.pause();
      _silent.stop();
    } else {
      _go();
    }
  }

  /// Reads the current ayah again from its start.
  void replayAyah() {
    final p = position.value;
    if (p != null) {
      _seekToAyah(p.basmala ? _queue[rangeIndex.value].from : p.ayah);
    }
  }

  /// Next ayah (into the next range at the end of this one).
  void nextAyah() {
    final p = position.value;
    if (p == null) return;
    final r = _queue[rangeIndex.value];
    if (p.ayah < r.to) {
      _seekToAyah(p.ayah + 1);
    } else {
      _next();
    }
  }

  /// Previous ayah (back into the previous range at the start of this one).
  void previousAyah() {
    final p = position.value;
    if (p == null) return;
    final r = _queue[rangeIndex.value];
    if (p.ayah > r.from && !p.basmala) {
      _seekToAyah(p.ayah - 1);
    } else if (rangeIndex.value > 0) {
      jumpTo(rangeIndex.value - 1);
    } else {
      _seekToAyah(r.from);
    }
  }

  /// Starts queue entry [i] from its beginning (e.g. "read the passage again").
  Future<void> jumpTo(int i) async {
    if (_queue.isEmpty) return;
    await _startRange(i.clamp(0, _queue.length - 1), ++_session);
  }

  void _go() {
    if (_held || !isActive) return;
    // Going on now also ends the silence between two repeats; it used to run on
    // and hold the text while the sound was already heard.
    _gap
      ..stop()
      ..reset();
    if (_clip != null) {
      _startSound(_player!);
    } else {
      _silent.start();
    }
  }

  void _seekToAyah(int ayah, {bool manual = true}) {
    final r = _queue[rangeIndex.value];
    ayah = ayah.clamp(r.from, r.to);
    if (manual) {
      // The listener moved: an ayah repeat follows, the counts start again.
      _anchor = ayah;
      _plays = 1;
      _rangeDone = false;
      _awaitBelow = null;
    }
    final clip = _clip;
    if (clip != null) {
      final target = ayah == r.from ? _startMs : clip.timing(ayah).start;
      _player?.seek(Duration(milliseconds: target - _posBase));
    } else {
      final target = ayah == r.from ? 0 : _silentAyahEnds[ayah - r.from - 1];
      _silentShift =
          target - (_silent.elapsedMilliseconds * speed.value).round();
    }
    position.value = ReadingPosition(
      r.surah,
      ayah,
      basmala: clip != null && ayah == r.from && _withBasmala(clip, r),
    );
  }

  /// Releases the audio player; the player is not used again.
  Future<void> dispose() async {
    _session++;
    _disposed = true;
    await _interruptionSub?.cancel();
    await _noisySub?.cancel();
    await _stateSub?.cancel();
    await _player?.dispose();
    position.dispose();
    rangeIndex.dispose();
    hasAudio.dispose();
    needsGesture.dispose();
    userPaused.dispose();
    volume.dispose();
    speed.dispose();
    repeat.dispose();
    loading.dispose();
    source.dispose();
  }

  Future<void> _startRange(int i, int session) async {
    if (session != _session) return;
    needsGesture.value = false;
    loading.value = false;
    _gap
      ..stop()
      ..reset();
    rangeIndex.value = i;
    final r = _queue[i];
    // The text shows at once; fetching the sound may take a while (web, first time).
    if (position.value?.surah != r.surah || position.value?.ayah != r.from) {
      position.value = ReadingPosition(r.surah, r.from);
    }
    // The previous range's clip and plan must not outlive it: a tick while the
    // sound is fetched would read this range's ayahs against them.
    _clip = null;
    _silentAyahEnds = const [];
    final pick = await _pick(r, session);
    if (session != _session) return;
    final clip = pick?.clip;
    _soundBegan = false;
    _silentShift = 0;
    _anchor = r.from;
    _plays = 1;
    _rangeDone = false;
    _awaitBelow = null;
    _silentAyahEnds = const [];
    _silent
      ..stop()
      ..reset();
    position.value = ReadingPosition(
      r.surah,
      r.from,
      basmala: clip == null ? false : _withBasmala(clip, r),
    );
    if (clip != null) {
      try {
        if (freshPlayerPerRange && _player != null) {
          final old = _player!;
          _player = null;
          await _stateSub?.cancel();
          _stateSub = null;
          old.dispose().catchError(_notDisposed);
          if (session != _session) return;
        }
        final p = _player ??= _newPlayer();
        final useFile = pick!.kind == QuranAudioSource.bundled;
        final base = useFile ? clip.offset : 0;
        _startMs = r.from == clip.from
            ? clip.offset
            : clip.timing(r.from).start;
        _endMs = clip.timing(r.to).end + 250;
        if (useFile) {
          await p.setAudioSource(
            ClippingAudioSource(
              child: AudioSource.asset('${catalog.dir}/${clip.file}'),
              start: Duration(milliseconds: _startMs - base),
              end: Duration(milliseconds: _endMs - base),
            ),
          );
          _posBase = _startMs;
          _streamed = false;
        } else {
          // Downloaded or online: the whole chapter file from the right second
          // (clipping a stream is unreliable in browsers: the old file kept playing).
          await p.setAudioSource(
            ProgressiveAudioSource(
              pick.kind == QuranAudioSource.downloaded
                  ? Uri.file(pick.path)
                  : Uri.parse(pick.path),
              options: _exactSeeking,
            ),
            initialPosition: Duration(milliseconds: _startMs - clip.offset),
          );
          _posBase = clip.offset;
          _streamed = true;
        }
        if (session != _session) return;
        debugPrint(
          'quran_sync: playing $r from ${pick.kind.name} ${pick.path} at $_startMs ms',
        );
        _clip = clip;
        source.value = pick.kind;
        hasAudio.value = true;
        if (!_held) _startSound(p);
        return;
      } catch (e) {
        debugPrint('quran_sync: audio failed for $r: $e');
        // A player that failed may be unusable: drop it, the next range makes a fresh one.
        final broken = _player;
        _player = null;
        await _stateSub?.cancel();
        _stateSub = null;
        broken?.dispose().catchError(_notDisposed);
        if (session != _session) return;
      }
    }
    // Text only: ayah by ayah at a reading pace.
    hasAudio.value = false;
    source.value = QuranAudioSource.none;
    _silentAyahEnds = await _silentPlan(r);
    if (session != _session) return;
    if (!_held) _silent.start();
  }

  void _notDisposed(Object e) =>
      debugPrint('quran_sync: old player not disposed: $e');

  /// play() completes only when playback stops, so it is not awaited; a refusal
  /// (autoplay) is reported through [needsGesture].
  void _startSound(AudioPlayer p) {
    needsGesture.value = false;
    final start = ++_starts;
    p.play().catchError((Object e) {
      debugPrint('quran_sync: play refused: $e');
      // Only the last start counts: a pause or another file also ends a play().
      if (start != _starts || p != _player || _held || !isActive) return;
      needsGesture.value = true;
      // A refused player believes that it plays, and the next play() would do
      // nothing: the touch it waits for brought no sound.
      unawaited(p.pause());
    });
  }

  int _starts = 0;

  /// Bundled (not on the web, whose build carries no audio) → downloaded → online.
  Future<({Clip clip, QuranAudioSource kind, String path})?> _pick(
    AyahRange r,
    int session,
  ) async {
    var reciter = _reciter;
    if (reciter == null) return null;
    await reciter.prepare(r.surah);
    var clips = reciter.clipsFor(r);
    final fb = fallbackReciterId == null
        ? null
        : catalog.reciter(fallbackReciterId!);
    if (clips.isEmpty && fb != null && fb.id != reciter.id) {
      reciter = fb;
      await fb.prepare(r.surah);
      clips = fb.clipsFor(r);
    }
    playingReciter.value = clips.isEmpty ? _reciter : reciter;
    for (final c in clips) {
      if (c.file != null && !catalog.useUrls) {
        return (
          clip: c,
          kind: QuranAudioSource.bundled,
          path: '${catalog.dir}/${c.file}',
        );
      }
    }
    for (final c in clips) {
      final local = c.download ? localFile?.call(reciter, c) : null;
      if (local != null) {
        return (clip: c, kind: QuranAudioSource.downloaded, path: local);
      }
    }
    final online = clips.where((c) => c.url != null).firstOrNull;
    if (online == null) return null;
    if (canStream != null && !await canStream!()) return null;
    if (session != _session) return null; // stopped, closed or another range
    String? url;
    final resolve = resolveOnline;
    if (resolve != null) {
      loading.value = true; // fetching the file can take a few seconds
      try {
        url = await resolve(online);
      } catch (e) {
        debugPrint('quran_sync: could not fetch ${online.url}: $e');
      }
      if (session != _session) return null;
      loading.value = false;
    }
    url ??= kIsWeb ? online.webUrl ?? online.url! : online.url!;
    return (clip: online, kind: QuranAudioSource.online, path: url);
  }

  bool _withBasmala(Clip clip, AyahRange r) =>
      r.from == 1 && clip.from == 1 && clip.basmalaEnd != null;

  AudioPlayer _newPlayer() {
    final p = AudioPlayer(handleInterruptions: false)
      ..setVolume(volume.value)
      ..setSpeed(speed.value);
    _stateSub = p.playerStateStream.listen((s) {
      if (s.processingState != ProcessingState.completed) return;
      final clip = _clip;
      if (clip == null) return;
      // Only a real end counts: a stray "completed" (e.g. from the file before) would skip a range.
      final ms = p.position.inMilliseconds + _posBase;
      final r = _queue[rangeIndex.value];
      if (ms < clip.timing(r.to).start) return;
      final back = _repeatTarget(
        r,
        clip.timing(r.to).end,
        (a) => clip.timing(a).end,
      );
      if (back != null) return _restartAt(back);
      _next();
    });
    return p;
  }

  void _next() {
    final session = _session;
    final n = rangeIndex.value + 1;
    if (n < _queue.length) {
      _startRange(n, session);
    } else if (_loopsAtEnd()) {
      _queuePlays++;
      _startRange(0, session);
    } else {
      stop();
    }
  }

  /// At the end of the queue: the repeater decides, or [play]'s `loop` without one.
  bool _loopsAtEnd() {
    final rep = repeat.value;
    if (rep == null) return _loop;
    if (rep.mode != QuranRepeatMode.all) return false;
    return rep.times == 0 || _queuePlays < rep.times;
  }

  /// Ayah or range repeat: the ayah to go back to when [now] has reached the end of
  /// what repeats ([endOf] gives an ayah's end on the same clock), else null.
  /// Counts the plays; an ayah repeat that has played its times moves on to the next ayah.
  int? _repeatTarget(AyahRange r, int now, int Function(int ayah) endOf) {
    final rep = repeat.value;
    if (rep == null || _gap.isRunning) return null;
    final awaited = _awaitBelow;
    if (awaited != null) {
      if (now >= awaited) return null; // the jump back is not reported yet
      _awaitBelow = null;
    }
    switch (rep.mode) {
      case QuranRepeatMode.ayah:
        final a = _anchor;
        if (a < r.from || a > r.to || now < endOf(a)) return null;
        if (rep.times == 0 || _plays < rep.times) {
          _plays++;
          _awaitBelow = endOf(a);
          return a;
        }
        _anchor = a + 1;
        _plays = 1;
        return null;
      case QuranRepeatMode.range:
        if (_rangeDone || rep.surah != r.surah) return null;
        final from = math.max(rep.from, r.from);
        final to = math.min(rep.to, r.to);
        if (from > to || now < endOf(to)) return null;
        if (rep.times == 0 || _plays < rep.times) {
          _plays++;
          _awaitBelow = endOf(to);
          return from;
        }
        _rangeDone = true;
        return null;
      case QuranRepeatMode.off:
      case QuranRepeatMode.all:
        return null;
    }
  }

  /// Back to [ayah] for a repeat, after the repeater's silence if it has one.
  void _restartAt(int ayah) {
    _seekToAyah(ayah, manual: false);
    if ((repeat.value?.gapMs ?? 0) > 0) {
      _gap
        ..reset()
        ..start();
      _player?.pause();
      _silent.stop();
    } else if (_clip != null && !_held && !_player!.playing) {
      _startSound(_player!);
    }
  }

  /// Word count is enough for a pace: the host passes the ayah lengths via [silentWordCounts].
  Future<List<int>> _silentPlan(AyahRange r) async {
    final counts =
        await silentWordCounts?.call(r) ?? List.filled(r.to - r.from + 1, 12);
    var t = 0;
    return [for (final c in counts) t += 1500 + c * silentWordMs];
  }

  /// Word counts per ayah of a range, for the pace without audio (set by the reader).
  Future<List<int>> Function(AyahRange r)? silentWordCounts;

  /// Updates [position] and returns how soon to call again (null = nothing playing).
  Duration? tick() {
    if (!isActive || _queue.isEmpty) return null;
    final r = _queue[rangeIndex.value];
    final clip = _clip;
    if (_gap.isRunning) {
      final left = (repeat.value?.gapMs ?? 0) - _gap.elapsedMilliseconds;
      if (left > 0) return Duration(milliseconds: left.clamp(40, 1000));
      _gap
        ..stop()
        ..reset();
      _go();
    }
    if (clip != null) {
      final p = _player!;
      final ms = p.position.inMilliseconds + _posBase;
      if (p.playing) {
        final back = _repeatTarget(r, ms, (a) => clip.timing(a).end);
        if (back != null) {
          _restartAt(back);
          return const Duration(milliseconds: 60);
        }
      }
      if (_streamed && p.playing && ms >= _endMs) {
        _next(); // end of the range inside the chapter file
        return const Duration(milliseconds: 200);
      }
      var ayah = r.from;
      for (var a = r.from; a <= r.to; a++) {
        if (clip.timing(a).start <= ms) ayah = a;
      }
      final t = clip.timing(ayah);
      final basmala = _withBasmala(clip, r) && ms < clip.timing(1).start;
      final buffering =
          p.processingState == ProcessingState.loading ||
          p.processingState == ProcessingState.buffering;
      if (p.playing && !buffering) _soundBegan = true;
      loading.value = p.playing && buffering;
      // No word lights up before the sound really starts: pressing ▶ shows at once
      // that it plays (Bakara's first word alone lasts 7.6 s).
      position.value = ReadingPosition(
        r.surah,
        ayah,
        word: basmala || !_soundBegan ? 0 : t.wordAt(ms),
        basmala: basmala,
      );
      if (p.playing && !_soundBegan) return const Duration(milliseconds: 100);
      if (!p.playing) return const Duration(milliseconds: 500);
      final next = basmala ? clip.timing(1).start : t.nextChangeAfter(ms);
      // Audio ms pass faster than real ones above 1×: wake up in real time.
      final wait = _real((next ?? ms + 1000) - ms);
      return Duration(milliseconds: wait.inMilliseconds.clamp(40, 1000));
    }
    // Text only.
    if (_silentAyahEnds.isEmpty) {
      return const Duration(milliseconds: 500); // plan still loading
    }
    final ms = _silentMs;
    if (_silent.isRunning) {
      final back = _repeatTarget(r, ms, (a) => _silentAyahEnds[a - r.from]);
      if (back != null) {
        _restartAt(back);
        return const Duration(milliseconds: 60);
      }
    }
    var i = 0;
    while (i < _silentAyahEnds.length - 1 && ms >= _silentAyahEnds[i]) {
      i++;
    }
    if (_silentAyahEnds.isNotEmpty && ms >= _silentAyahEnds.last) {
      _next();
      return const Duration(milliseconds: 200);
    }
    // Words at the reading pace, after a short pause at the ayah's start.
    final ayahStart = i == 0 ? 0 : _silentAyahEnds[i - 1];
    final into = ms - ayahStart - 700;
    final word = into < 0 ? 0 : into ~/ silentWordMs + 1;
    final words = (_silentAyahEnds[i] - ayahStart - 1500) ~/ silentWordMs;
    position.value = ReadingPosition(
      r.surah,
      r.from + i,
      // The last word stays lit until the next ayah.
      word: word.clamp(0, words < 0 ? 0 : words),
    );
    return _real(into < 0 ? -into : silentWordMs - into % silentWordMs);
  }
}
