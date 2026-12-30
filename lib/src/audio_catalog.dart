import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import 'package:quran_sync/src/model.dart';

/// Word timings of one ayah inside a clip, in ms on the clip's chapter timeline.
class AyahTiming {
  /// Timings of [ayah]: it spans [start]..[end] ms, its words are in [words].
  const AyahTiming(this.ayah, this.start, this.end, this.words);

  /// The ayah number (1-based).
  final int ayah;

  /// Where the ayah starts, in ms on the chapter timeline.
  final int start;

  /// Where the ayah ends (the next one starts), in ms.
  final int end;

  /// Flat triples: word number, start ms, end ms (in recitation order; a word may repeat).
  final List<int> words;

  /// Word being recited at [ms]; 0 before the first one. In a breath between two
  /// words, and after the last one, the word just recited stays: the highlight goes
  /// from word to word without going out, and a long ayah stays on its page.
  int wordAt(int ms) {
    var word = 0;
    var since = -1;
    for (var i = 0; i + 2 < words.length; i += 3) {
      final start = words[i + 1];
      if (start <= ms && start >= since) {
        word = words[i];
        since = start;
      }
    }
    return word;
  }

  /// Next time after [ms] at which the highlighted word may change.
  int? nextChangeAfter(int ms) {
    int? best;
    for (var i = 0; i + 2 < words.length; i += 3) {
      for (final t in [words[i + 1], words[i + 2]]) {
        if (t > ms && (best == null || t < best)) best = t;
      }
    }
    if (end > ms && (best == null || end < best)) best = end;
    return best;
  }
}

/// Ayahs [from]..[to] of one surah as one audio file. Timings are on the original
/// chapter recording's timeline; the bundled [file] starts at [offset] ms of it.
class Clip {
  /// A clip; see the fields for what each one means.
  const Clip({
    required this.surah,
    required this.from,
    required this.to,
    required this.file,
    required this.url,
    this.webUrl,
    required this.offset,
    required this.basmalaEnd,
    required this.ayahs,
    this.download = false,
    this.bytes,
    this.passage,
  });

  /// A clip from its `index.json` entry.
  factory Clip.fromJson(Map<String, Object?> j) => Clip(
    surah: j['s'] as int,
    from: j['from'] as int,
    to: j['to'] as int,
    file: j['file'] as String?,
    url: j['url'] as String?,
    webUrl: j['webUrl'] as String?,
    offset: j['offset'] as int? ?? 0,
    basmalaEnd: j['basmalaEnd'] as int?,
    download: j['download'] as bool? ?? false,
    bytes: j['bytes'] as int?,
    passage: j['passage'] as String?,
    ayahs: [
      for (final a in (j['ayahs'] as List).cast<List<dynamic>>())
        AyahTiming(
          a[0] as int,
          a[1] as int,
          a[2] as int,
          (a[3] as List).cast<int>(),
        ),
    ],
  );

  /// The surah the clip belongs to.
  final int surah;

  /// First ayah in the clip.
  final int from;

  /// Last ayah in the clip.
  final int to;

  /// Asset path of a bundled file, relative to the catalog folder; null = not bundled.
  final String? file; // asset path, relative to the catalog's folder
  /// The whole chapter online (devices download it, or stream it).
  final String?
  url; // the whole chapter online (devices download it, or stream it)

  /// The same recording for browsers, when [url]'s format may not play in all of them.
  final String? webUrl;

  /// Where the bundled [file] starts on the chapter timeline, in ms.
  final int offset;

  /// The whole surah, meant to be downloaded and kept on the device (plays offline
  /// once downloaded; streams from [url] until then).
  final bool download;

  /// A recording of a passage only (an aşr), not of the whole surah: its file name
  /// ("asr_059_018_024"). Several clips may share one (a passage over two surahs).
  final String? passage;

  /// Size of the file at [url], when known (to verify a download).
  final int? bytes;

  /// Where the recited basmala before ayah 1 ends (chapter ms); null = not in this clip.
  final int? basmalaEnd;

  /// Word timings of each ayah, [from] first.
  final List<AyahTiming> ayahs;

  /// Whether the clip holds every ayah of [r].
  bool covers(AyahRange r) => r.surah == surah && r.from >= from && r.to <= to;

  /// Timings of [ayah] (between [from] and [to]).
  AyahTiming timing(int ayah) => ayahs[ayah - from];
}

/// One reader and the recordings ([clips]) the app can play of them.
class Reciter {
  /// A reader with all [clips] known up front.
  const Reciter({required this.id, required this.names, required this.clips});

  /// Stable id ("altikulac", "qurancom_7").
  final String id;

  /// Display names by language.
  final Map<QuranLang, String> names;

  /// Everything recorded by this reader.
  final List<Clip> clips;

  /// The name in [lang], else the first one given.
  String name(QuranLang lang) => names[lang] ?? names.values.first;

  /// Makes the clips of [surah] available. Readers whose clips are all known up front
  /// (an `index.json` catalog) have nothing to do; [QuranComReciter] fetches them.
  /// The player calls it before it looks for a range's clip.
  Future<void> prepare(int surah) => Future.value();

  /// The clip that holds all of [r]: a bundled one first (plays offline), else one
  /// that streams online; null = no audio for it with this reciter.
  Clip? clipFor(AyahRange r) => clipsFor(r).firstOrNull;

  /// Every clip that holds all of [r], bundled ones first.
  List<Clip> clipsFor(AyahRange r) => [
    for (final c in clips)
      if (c.covers(r) && c.file != null) c,
    for (final c in clips)
      if (c.covers(r) && c.file == null) c,
  ];

  /// The files to download for offline use (whole surahs and aşr recordings), one clip
  /// per file.
  List<Clip> get downloads {
    final seen = <String>{};
    return [
      for (final c in clips)
        if (c.download && c.url != null && seen.add(c.url!)) c,
    ];
  }
}

/// Reciters and their clips, from `<dir>/index.json` in the app's assets.
class AudioCatalog {
  AudioCatalog._(this.dir, this.reciters);

  /// Asset folder of the catalog (bundled clip files are relative to it).
  final String dir;

  /// The readers, in display order.
  final List<Reciter> reciters;

  /// A catalog without readers; add some with [withReciters].
  static const empty = _EmptyCatalog();

  /// Reads `<dir>/index.json` from the app assets.
  static Future<AudioCatalog> load(String dir, [AssetBundle? bundle]) async =>
      parse(dir, await (bundle ?? rootBundle).loadString('$dir/index.json'));

  /// From the text of an `index.json` already loaded.
  static AudioCatalog parse(String dir, String indexJson) {
    final j = jsonDecode(indexJson) as Map;
    return AudioCatalog._(dir, [
      for (final r in (j['reciters'] as List).cast<Map<String, Object?>>())
        Reciter(
          id: r['id'] as String,
          names: {
            QuranLang.tr: r['tr'] as String,
            QuranLang.en: r['en'] as String,
          },
          clips: [
            for (final c in (r['clips'] as List).cast<Map<String, Object?>>())
              Clip.fromJson(c),
          ],
        ),
    ]);
  }

  /// The reader with [id], else the first one (null when there are none).
  Reciter? reciter(String id) =>
      reciters.where((r) => r.id == id).firstOrNull ?? reciters.firstOrNull;

  /// This catalog with [extra] readers after its own (e.g. [QuranCom.reciters]).
  AudioCatalog withReciters(Iterable<Reciter> extra) =>
      AudioCatalog._(dir, [...reciters, ...extra]);

  /// Bundled file on Android; on the web the online chapter (the web build carries no audio).
  bool get useUrls => kIsWeb;
}

class _EmptyCatalog implements AudioCatalog {
  const _EmptyCatalog();
  @override
  String get dir => '';
  @override
  List<Reciter> get reciters => const [];
  @override
  Reciter? reciter(String id) => null;
  @override
  bool get useUrls => kIsWeb;
  @override
  AudioCatalog withReciters(Iterable<Reciter> extra) =>
      AudioCatalog._('', [...extra]);
}
