import 'dart:convert';

import 'package:flutter/services.dart';

import 'model.dart';
import 'translations.dart';

/// One ayah: Uthmani words (pause marks stay attached to their word) and the meal.
class Ayah {
  /// An ayah; see the fields.
  const Ayah({
    required this.surah,
    required this.number,
    required this.words,
    required this.meal,
    this.translation,
  });

  /// Surah number.
  final int surah;

  /// Ayah number (1-based).
  final int number;

  /// Uthmani words; pause marks stay attached to their word.
  final List<String> words;

  /// The bundled meal by language.
  final Map<QuranLang, String> meal;

  /// The [QuranText.translation] chosen, when one is set and could be fetched.
  final String? translation;

  /// The bundled meal in [lang].
  String mealIn(QuranLang lang) => meal[lang] ?? meal[QuranLang.tr] ?? '';

  /// What to show under the Arabic: the chosen translation, else the bundled meal.
  String shownMeal(QuranLang lang) => translation ?? mealIn(lang);
}

/// The Quran text bundled in this package. Surah files are read on demand and only
/// a few are kept, so memory stays small on a 1 GB TV.
class QuranText {
  QuranText._(this.surahs, this._bundle);

  static const _dir = 'packages/quran_sync/assets/quran';

  /// The basmala, word by word.
  static const basmala = ['بِسْمِ', 'ٱللَّهِ', 'ٱلرَّحْمَـٰنِ', 'ٱلرَّحِيمِ'];

  /// All 114 surahs.
  final List<SurahInfo> surahs;
  final AssetBundle _bundle;
  final _cache = <int, List<Ayah>>{};

  /// Loads the surah list (the ayahs load per surah, on demand).
  static Future<QuranText> load([AssetBundle? bundle]) async {
    final b = bundle ?? rootBundle;
    final list = (jsonDecode(await b.loadString('$_dir/surahs.json')) as List)
        .cast<Map<String, Object?>>();
    return QuranText._([for (final j in list) SurahInfo.fromJson(j)], b);
  }

  ({int id, QuranTranslations source})? _translation;

  /// A quran.com translation shown in place of the bundled meal (null = the bundled
  /// Turkish / English meal). Changing it drops the cached surahs.
  ({int id, QuranTranslations source})? get translation => _translation;
  set translation(({int id, QuranTranslations source})? t) {
    if (t?.id == _translation?.id && t?.source == _translation?.source) return;
    _translation = t;
    _cache.clear();
  }

  /// Surah [n] (1–114).
  SurahInfo surah(int n) => surahs[n - 1];

  /// How many ayahs [surah] has.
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
    final t = _translation;
    final extra = t == null ? null : await t.source.surah(t.id, surah);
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
          translation: extra == null || (a['a'] as int) > extra.length
              ? null
              : extra[(a['a'] as int) - 1],
        ),
    ];
    // A translation that could not be fetched (offline) is tried again next time.
    if (t != null && extra == null) return list;
    while (_cache.length >= 4) {
      _cache.remove(_cache.keys.first);
    }
    return _cache[surah] = list;
  }

  /// Ayah [number] of [surah].
  Future<Ayah> ayah(int surah, int number) async =>
      (await ayahs(surah))[number - 1];
}
