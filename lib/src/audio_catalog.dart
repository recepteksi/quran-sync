import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import 'model.dart';

/// Word timings of one ayah inside a clip, in ms on the clip's chapter timeline.
class AyahTiming {
  const AyahTiming(this.ayah, this.start, this.end, this.words);

  final int ayah;
  final int start;
  final int end;

  /// Flat triples: word number, start ms, end ms (in recitation order; a word may repeat).
  final List<int> words;

  /// Word being recited at [ms], or 0 between words.
  int wordAt(int ms) {
    for (var i = 0; i + 2 < words.length; i += 3) {
      if (ms >= words[i + 1] && ms < words[i + 2]) return words[i];
    }
    return 0;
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
      for (final a in (j['ayahs'] as List).cast<List>())
        AyahTiming(
          a[0] as int,
          a[1] as int,
          a[2] as int,
          (a[3] as List).cast<int>(),
        ),
    ],
  );

  final int surah;
  final int from;
  final int to;
  final String? file; // asset path, relative to the catalog's folder
  final String?
  url; // the whole chapter online (devices download it, or stream it)

  /// The same recording for browsers, when [url]'s format may not play in all of them.
  final String? webUrl;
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
  final List<AyahTiming> ayahs;

  bool covers(AyahRange r) => r.surah == surah && r.from >= from && r.to <= to;

  AyahTiming timing(int ayah) => ayahs[ayah - from];
}

class Reciter {
  const Reciter({required this.id, required this.names, required this.clips});

  final String id;
  final Map<QuranLang, String> names;
  final List<Clip> clips;

  String name(QuranLang lang) => names[lang] ?? names.values.first;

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

  final String dir;
  final List<Reciter> reciters;

  static const empty = _EmptyCatalog();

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

  Reciter? reciter(String id) =>
      reciters.where((r) => r.id == id).firstOrNull ?? reciters.firstOrNull;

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
}
