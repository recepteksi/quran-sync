import 'dart:convert';

import 'package:flutter/services.dart';

import 'package:quran_sync/src/model.dart';
import 'package:quran_sync/src/translations.dart';

/// One ayah: Uthmani words (pause marks stay attached to their word) and, when the
/// app supplies one, the meal.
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

  /// The meal by language, from the files given to [QuranText.load] (empty without).
  final Map<QuranLang, String> meal;

  /// The [QuranText.translation] chosen, when one is set and could be fetched.
  final String? translation;

  /// The meal in [lang] ('' when none was loaded).
  String mealIn(QuranLang lang) => meal[lang] ?? meal[QuranLang.tr] ?? '';

  /// What to show under the Arabic: the chosen translation, else the meal.
  String shownMeal(QuranLang lang) => translation ?? mealIn(lang);
}

/// The Quran text bundled in this package (Uthmani, from the Tanzil Project:
/// tanzil.net, CC BY 3.0, see `assets/quran/TANZIL-LICENSE.txt`). Surah files are
/// read on demand and only a few are kept, so memory stays small on a 1 GB TV.
///
/// No translation is bundled (they are copyrighted). Show one from quran.com with
/// [translation], or give [load] a folder of your own meal files (`meals`): one
/// `sNNN.json` per surah, `{"tr": [...], "en": [...]}` with one entry per ayah.
class QuranText {
  QuranText._(this.surahs, this._bundle, this._meals);

  static const _dir = 'packages/quran_sync/assets/quran';

  /// The basmala, word by word.
  static const basmala = ['بِسْمِ', 'ٱللَّهِ', 'ٱلرَّحْمَـٰنِ', 'ٱلرَّحِيمِ'];

  /// All 114 surahs.
  final List<SurahInfo> surahs;
  final AssetBundle _bundle;
  final String? _meals;
  final _cache = <int, List<Ayah>>{};

  /// Loads the surah list (the ayahs load per surah, on demand). [meals] is an
  /// asset folder of meal files (see the class), read with the text.
  static Future<QuranText> load({AssetBundle? bundle, String? meals}) async {
    final b = bundle ?? rootBundle;
    final list = (jsonDecode(await b.loadString('$_dir/surahs.json')) as List)
        .cast<Map<String, Object?>>();
    return QuranText._([for (final j in list) SurahInfo.fromJson(j)], b, meals);
  }

  ({int id, QuranTranslations source})? _translation;

  /// A quran.com translation shown in place of the meal (null = the meal given to
  /// [load], if any). Changing it drops the cached surahs.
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
    final name = 's${surah.toString().padLeft(3, '0')}.json';
    final j = jsonDecode(await _bundle.loadString('$_dir/$name')) as Map;
    final m = _meals == null
        ? null
        : jsonDecode(await _bundle.loadString('$_meals/$name')) as Map;
    String mealOf(String lang, int ayah) {
      final l = m?[lang] as List?;
      return l == null || ayah > l.length ? '' : l[ayah - 1] as String;
    }

    final t = _translation;
    final extra = t == null ? null : await t.source.surah(t.id, surah);
    final list = [
      for (final a in (j['ayahs'] as List).cast<Map<String, Object?>>())
        Ayah(
          surah: surah,
          number: a['a'] as int,
          words: (a['w'] as List).cast<String>(),
          meal: {
            QuranLang.tr: mealOf('tr', a['a'] as int),
            QuranLang.en: mealOf('en', a['a'] as int),
          },
          translation: extra == null || (a['a'] as int) > extra.length
              ? null
              : extra[(a['a'] as int) - 1],
        ),
    ];
    // Another one was chosen meanwhile: this list must not be kept, nor shown.
    if (t != _translation) return ayahs(surah);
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
