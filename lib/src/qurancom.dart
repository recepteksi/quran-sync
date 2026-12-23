import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'package:quran_sync/src/audio_catalog.dart';
import 'package:quran_sync/src/model.dart';

/// A quran.com chapter recitation with word timings: [recitationId] and its names.
class QuranComReader {
  /// A reader with its quran.com [recitationId] and names.
  const QuranComReader(this.recitationId, this.turkish, this.english);

  /// quran.com chapter recitation id.
  final int recitationId;

  /// Name in Turkish.
  final String turkish;

  /// Name in English.
  final String english;

  /// The id the reader has in an [AudioCatalog] ("qurancom_7").
  String get id => 'qurancom_$recitationId';
}

/// Readers that work out of the box: quran.com's complete chapter recitations that come
/// with word timings. Add them to a catalog with [AudioCatalog.withReciters]:
///
/// ```dart
/// final catalog = AudioCatalog.empty.withReciters(QuranCom.reciters());
/// ```
///
/// Each surah's timings are fetched from quran.com the first time it plays (about
/// 30–200 KB) and kept for the session; the audio streams from quran.com's CDN, or plays
/// from a file the app downloaded ([Reciter.downloads], after [QuranComReciter.prepareAll]).
abstract final class QuranCom {
  /// The complete chapter recitations quran.com has word timings for.
  static const readers = <QuranComReader>[
    QuranComReader(7, 'Mişârî Râşid el-Afâsî', 'Mishary Rashid Alafasy'),
    QuranComReader(
      2,
      'Abdulbâsıt Abdussamed (Murattal)',
      'AbdulBaset AbdulSamad (Murattal)',
    ),
    QuranComReader(
      1,
      'Abdulbâsıt Abdussamed (Mücevved)',
      'AbdulBaset AbdulSamad (Mujawwad)',
    ),
    QuranComReader(6, 'Mahmûd Halîl el-Husarî', 'Mahmoud Khalil Al-Husary'),
    QuranComReader(
      12,
      'Mahmûd Halîl el-Husarî (Muallim)',
      'Mahmoud Khalil Al-Husary (Muallim)',
    ),
    QuranComReader(
      9,
      'Muhammed Sıddîk el-Minşâvî',
      'Mohamed Siddiq al-Minshawi',
    ),
    QuranComReader(3, 'Abdurrahman es-Sudeys', 'Abdur-Rahman as-Sudais'),
    QuranComReader(10, 'Suûd eş-Şüreym', "Sa'ud ash-Shuraym"),
    QuranComReader(4, 'Ebû Bekir eş-Şâtırî', 'Abu Bakr al-Shatri'),
    QuranComReader(5, 'Hânî er-Rifâî', 'Hani ar-Rifai'),
    QuranComReader(97, 'Yâsir ed-Devserî', 'Yasser ad-Dossary'),
    QuranComReader(161, 'Halîfe et-Tunaycî', 'Khalifah Al Tunaiji'),
  ];

  /// One [QuranComReciter] per reader in [readers] (or the ones in [only]), less
  /// the recitation ids in [except] (readers the app hosts itself), sharing one
  /// HTTP client.
  static List<QuranComReciter> reciters({
    Iterable<int>? only,
    Iterable<int> except = const [],
    http.Client? client,
    String api = 'https://api.quran.com/api/v4',
    AssetBundle? bundle,
  }) {
    final c = client ?? http.Client();
    return [
      for (final r in readers)
        if ((only == null || only.contains(r.recitationId)) &&
            !except.contains(r.recitationId))
          QuranComReciter(r, client: c, api: api, bundle: bundle),
    ];
  }
}

/// A [Reciter] whose clips come from quran.com, one surah at a time ([prepare]).
class QuranComReciter extends Reciter {
  /// A reciter for [reader]; [client] and [api] can be replaced (tests, a mirror).
  QuranComReciter(
    this.reader, {
    http.Client? client,
    this.api = 'https://api.quran.com/api/v4',
    AssetBundle? bundle,
  }) : _client = client ?? http.Client(),
       _bundle = bundle ?? rootBundle,
       super(
         id: reader.id,
         names: {QuranLang.tr: reader.turkish, QuranLang.en: reader.english},
         clips: <Clip>[],
       );

  /// Which quran.com recitation.
  final QuranComReader reader;

  /// The quran.com API base URL.
  final String api;
  final http.Client _client;
  final AssetBundle _bundle;
  final _loading = <int, Future<void>>{};
  Map<String, Object?>? _patches;

  /// Surahs whose clip is ready.
  Set<int> get prepared => {for (final c in clips) c.surah};

  /// Fetches [surah]'s audio link and word timings once; later calls return at once.
  /// Without internet nothing is added (the player then shows the text at a reading pace).
  @override
  Future<void> prepare(int surah) {
    if (prepared.contains(surah)) return Future.value();
    // The block body matters: returning the removed future would make it wait on itself.
    return _loading[surah] ??= _load(surah).whenComplete(() {
      _loading.remove(surah);
    });
  }

  /// Prepares every surah, one request at a time with [pause] between them (be gentle
  /// with quran.com); afterwards [downloads] lists all 114 files.
  Future<void> prepareAll({
    Duration pause = const Duration(milliseconds: 300),
  }) async {
    for (var s = 1; s <= 114; s++) {
      if (prepared.contains(s)) continue;
      await prepare(s);
      await Future<void>.delayed(pause);
    }
  }

  /// Offline, or an answer that is not a recitation: no clip (and a line in the
  /// log), and the text moves at a reading pace.
  Future<void> _load(int surah) async {
    try {
      await _fetch(surah);
    } catch (e) {
      debugPrint('quran_sync: no recitation ${reader.id} of surah $surah: $e');
    }
  }

  Future<void> _fetch(int surah) async {
    final r = await _client
        .get(
          Uri.parse(
            '$api/chapter_recitations/${reader.recitationId}/$surah?segments=true',
          ),
        )
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw http.ClientException('${r.statusCode}');
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, Object?>;
    final af = j['audio_file'] as Map<String, Object?>?;
    final ts = (af?['timestamps'] as List?)?.cast<Map<String, Object?>>();
    if (af == null || ts == null || ts.isEmpty) return;
    final timings = cleanTimings(ts);
    final fixes = ((await _fixes())[surah.toString()] as Map?)
        ?.cast<String, Object?>();
    for (final e in (fixes ?? const {}).entries) {
      final v = e.value as List;
      timings[int.parse(e.key)] = (
        start: v[0] as int,
        end: v[1] as int,
        words: (v[2] as List).cast<int>(),
      );
    }
    final ayahs = timings.keys.toList()..sort();
    if (prepared.contains(surah)) return;
    clips.add(
      Clip(
        surah: surah,
        from: ayahs.first,
        to: ayahs.last,
        file: null,
        url: af['audio_url'] as String,
        offset: 0,
        basmalaEnd: null,
        download: true,
        bytes: (af['file_size'] as num?)?.toInt(),
        ayahs: [
          for (final a in ayahs)
            AyahTiming(
              a,
              timings[a]!.start,
              timings[a]!.end,
              timings[a]!.words,
            ),
        ],
      ),
    );
  }

  /// Timing gaps filled by our aligner, bundled for some readers
  /// (`assets/qurancom/<recitation id>.json`).
  Future<Map<String, Object?>> _fixes() async {
    final hit = _patches;
    if (hit != null) return hit;
    try {
      final s = await _bundle.loadString(
        'packages/quran_sync/assets/qurancom/${reader.recitationId}.json',
      );
      final p = (jsonDecode(s) as Map)['patches'] as Map;
      return _patches = p.cast<String, Object?>();
    } catch (e) {
      // Most readers have none (a FlutterError: no such asset).
      if (e is! FlutterError) debugPrint('quran_sync: broken fixes: $e');
      return _patches = const {};
    }
  }

  /// Later than any recording. Not `1 << 40`: that is 0 in a browser, and the last
  /// ayah of every surah lost its words there.
  static const _never = 0x10000000000;

  /// Makes a chapter's ayah times and word segments agree. quran.com's data has slips:
  /// an ayah listed as 0.1 s long, words timed inside the neighbouring ayah. Segments
  /// outside the gap between the neighbours are dropped; each ayah then spans its own
  /// words and ends where the next one starts. All times rounded to whole ms.
  static Map<int, ({int start, int end, List<int> words})> cleanTimings(
    List<Map<String, Object?>> timestamps,
  ) {
    int ayahOf(Map<String, Object?> t) =>
        int.parse((t['verse_key'] as String).split(':')[1]);
    final ts = {for (final t in timestamps) ayahOf(t): t};
    final ns = ts.keys.toList()..sort();
    int ms(Object? v) => (v as num).round();
    List<List<int>> segsOf(int n) {
      final segs = [
        for (final x in (ts[n]!['segments'] as List?) ?? const [])
          if (x is List && x.length == 3 && (x[2] as num) >= (x[1] as num))
            [ms(x[0]), ms(x[1]), ms(x[2])],
      ]..sort((a, b) => a[1].compareTo(b[1]));
      return segs;
    }

    final out = <int, ({int start, int end, List<int> words})>{};
    for (var i = 0; i < ns.length; i++) {
      final t = ts[ns[i]]!;
      final prev = i > 0 ? segsOf(ns[i - 1]) : const <List<int>>[];
      final next = i + 1 < ns.length ? segsOf(ns[i + 1]) : const <List<int>>[];
      final lo = i == 0
          ? 0
          : (prev.isNotEmpty
                    ? prev.map((x) => x[2]).reduce((a, b) => a > b ? a : b)
                    : ms(ts[ns[i - 1]]!['timestamp_to'])) -
                300;
      final hi = i + 1 == ns.length
          ? _never
          : (next.isNotEmpty
                    ? next.first[1]
                    : ms(ts[ns[i + 1]]!['timestamp_from'])) +
                300;
      final segs = [
        for (final x in segsOf(ns[i]))
          if (x[1] >= lo && x[2] <= hi) x,
      ];
      var start = ms(t['timestamp_from']);
      var end = ms(t['timestamp_to']);
      if (segs.isNotEmpty) {
        start = [
          lo,
          [start, segs.first[1]].reduce((a, b) => a < b ? a : b),
        ].reduce((a, b) => a > b ? a : b);
        end = [end, ...segs.map((x) => x[2])].reduce((a, b) => a > b ? a : b);
      }
      out[ns[i]] = (
        start: start,
        end: end > start ? end : start + 1,
        words: [for (final x in segs) ...x],
      );
    }
    for (var i = 0; i + 1 < ns.length; i++) {
      final cur = out[ns[i]]!;
      final nextStart = out[ns[i + 1]]!.start;
      if (nextStart > cur.start && nextStart < cur.end) {
        out[ns[i]] = (start: cur.start, end: nextStart, words: cur.words);
      }
    }
    return out;
  }
}
