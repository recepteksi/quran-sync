import 'dart:convert';

import 'package:flutter/services.dart';

import 'model.dart';

/// One ayah: Uthmani words (pause marks stay attached to their word) and the meal.
class Ayah {
  const Ayah({
    required this.surah,
    required this.number,
    required this.words,
    required this.meal,
  });

  final int surah;
  final int number;
  final List<String> words;
  final Map<QuranLang, String> meal;

  String mealIn(QuranLang lang) => meal[lang] ?? meal[QuranLang.tr] ?? '';
}

/// The Quran text bundled in this package. Surah files are read on demand and only
/// a few are kept, so memory stays small on a 1 GB TV.
class QuranText {
  QuranText._(this.surahs, this._bundle);

  static const _dir = 'packages/quran_sync/assets/quran';
  static const basmala = ['بِسْمِ', 'ٱللَّهِ', 'ٱلرَّحْمَـٰنِ', 'ٱلرَّحِيمِ'];

  final List<SurahInfo> surahs;
  final AssetBundle _bundle;
  final _cache = <int, List<Ayah>>{};

  static Future<QuranText> load([AssetBundle? bundle]) async {
    final b = bundle ?? rootBundle;
    final list = (jsonDecode(await b.loadString('$_dir/surahs.json')) as List)
        .cast<Map<String, Object?>>();
    return QuranText._([for (final j in list) SurahInfo.fromJson(j)], b);
  }

  SurahInfo surah(int n) => surahs[n - 1];

  int ayahCount(int surah) => surahs[surah - 1].ayahCount;

  /// All ayahs of [surah], cached (the last four surahs read).
  Future<List<Ayah>> ayahs(int surah) async {
    final hit = _cache.remove(surah);
    if (hit != null) return _cache[surah] = hit;
    final j = jsonDecode(
      await _bundle.loadString(
        '$_dir/s${surah.toString().padLeft(3, '0')}.json',
      ),
    ) as Map;
    final list = [
      for (final a in (j['ayahs'] as List).cast<Map<String, Object?>>())
        Ayah(
          surah: surah,
          number: a['a'] as int,
          words: (a['w'] as List).cast<String>(),
          meal: {
            QuranLang.tr: a['tr'] as String? ?? '',
            QuranLang.en: a['en'] as String? ?? '',
          },
        ),
    ];
    while (_cache.length >= 4) {
      _cache.remove(_cache.keys.first);
    }
    return _cache[surah] = list;
  }

  Future<Ayah> ayah(int surah, int number) async =>
      (await ayahs(surah))[number - 1];
}
