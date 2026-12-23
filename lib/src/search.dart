import 'package:quran_sync/src/model.dart';
import 'package:quran_sync/src/quran_text.dart';

/// Where a [SearchHit] matched: the Arabic text, or the meal in [lang].
class SearchHit {
  /// A match in ayah [ayah] of [surah].
  const SearchHit(this.surah, this.ayah, {this.lang});

  /// Surah number.
  final int surah;

  /// Ayah number.
  final int ayah;

  /// The meal language that matched; null = the Arabic text.
  final QuranLang? lang;

  /// Whether the Arabic text matched.
  bool get inArabic => lang == null;

  @override
  bool operator ==(Object other) =>
      other is SearchHit &&
      other.surah == surah &&
      other.ayah == ayah &&
      other.lang == lang;

  @override
  int get hashCode => Object.hash(surah, ayah, lang);

  @override
  String toString() => '$surah:$ayah${lang == null ? '' : ' (${lang!.name})'}';
}

/// Finds ayahs by their words, in the Arabic (vowel marks, Quranic signs and letter
/// variants ignored: "الرحمن" finds "ٱلرَّحْمَـٰنِ") or in a meal (case and accents
/// ignored: "rahman" finds "Rahmân").
///
/// The first search reads the whole Quran once (about 4 MB) and keeps a compact index;
/// later searches are instant.
class QuranSearch {
  /// A search over [text].
  QuranSearch(this.text);

  /// The text searched.
  final QuranText text;
  List<_Entry>? _index;

  /// Ayahs whose Arabic or meal contains every word of [query]: those holding the
  /// words as one phrase first, then the rest, each in mushaf order.
  /// [meals]: which meal languages to search (empty = Arabic only).
  Future<List<SearchHit>> search(
    String query, {
    bool arabic = true,
    Set<QuranLang> meals = const {QuranLang.tr, QuranLang.en},
    int limit = 200,
  }) async {
    final index = _index ??= await _build();
    final ar = normalizeArabic(query);
    final latin = normalizeLatin(query);
    final arWords = _words(ar);
    final latinWords = _words(latin);
    final phrase = <SearchHit>[];
    final words = <SearchHit>[];
    for (final e in index) {
      if (phrase.length >= limit) break;
      if (arabic && arWords.isNotEmpty && arWords.every(e.arabic.contains)) {
        (e.arabic.contains(ar) ? phrase : words).add(
          SearchHit(e.surah, e.ayah),
        );
        continue;
      }
      if (latinWords.isEmpty) continue;
      for (final lang in meals) {
        final m = e.meal[lang];
        if (m != null && latinWords.every(m.contains)) {
          (m.contains(latin) ? phrase : words).add(
            SearchHit(e.surah, e.ayah, lang: lang),
          );
          break;
        }
      }
    }
    return [...phrase, ...words].take(limit).toList();
  }

  Future<List<_Entry>> _build() async {
    final out = <_Entry>[];
    for (final s in text.surahs) {
      for (final a in await text.ayahs(s.number)) {
        out.add(
          _Entry(s.number, a.number, normalizeArabic(a.words.join(' ')), {
            for (final l in QuranLang.values) l: normalizeLatin(a.mealIn(l)),
          }),
        );
      }
    }
    return out;
  }

  static List<String> _words(String s) =>
      s.split(' ').where((w) => w.isNotEmpty).toList();

  /// Arabic without vowel marks, Quranic signs or tatweel; alef, yeh, teh marbuta and
  /// hamza carriers unified.
  static String normalizeArabic(String s) {
    final b = StringBuffer();
    for (final r in s.runes) {
      if ((r >= 0x064B && r <= 0x065F) || // harakat
          r == 0x0670 || // superscript alef
          r == 0x0640 || // tatweel
          (r >= 0x06D6 && r <= 0x06ED) || // Quranic annotation signs
          (r >= 0x08D3 && r <= 0x08FF)) {
        continue;
      }
      b.writeCharCode(switch (r) {
        0x0671 || 0x0622 || 0x0623 || 0x0625 => 0x0627, // ٱ آ أ إ → ا
        0x0649 => 0x064A, // ى → ي
        0x0629 => 0x0647, // ة → ه
        0x0624 => 0x0648, // ؤ → و
        0x0626 => 0x064A, // ئ → ي
        _ => r,
      });
    }
    return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Lower case, Turkish and transliteration accents folded (ı İ â î û ş ğ ç ö ü ā ḥ …),
  /// punctuation as spaces.
  static String normalizeLatin(String s) {
    final b = StringBuffer();
    for (final ch in s.split('')) {
      final f = _fold[ch] ?? ch.toLowerCase();
      if (f.isEmpty) continue; // apostrophes join: "Kur'an" → "kuran"
      b.write(_letter.hasMatch(f) ? f : ' ');
    }
    return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);

  static const _fold = {
    'I': 'i', 'ı': 'i', 'İ': 'i', 'â': 'a', 'Â': 'a', 'î': 'i', 'Î': 'i', //
    'û': 'u', 'Û': 'u', 'ş': 's', 'Ş': 's', 'ğ': 'g', 'Ğ': 'g', 'ç': 'c',
    'Ç': 'c', 'ö': 'o', 'Ö': 'o', 'ü': 'u', 'Ü': 'u', 'ā': 'a', 'Ā': 'a',
    'ī': 'i', 'Ī': 'i', 'ū': 'u', 'Ū': 'u', 'ḥ': 'h', 'Ḥ': 'h', 'ṣ': 's',
    'Ṣ': 's', 'ḍ': 'd', 'Ḍ': 'd', 'ṭ': 't', 'Ṭ': 't', 'ẓ': 'z', 'Ẓ': 'z',
    'é': 'e', 'è': 'e', 'á': 'a', 'à': 'a', 'ó': 'o', 'ú': 'u', 'í': 'i',
    'ʿ': '', 'ʾ': '', '’': '', "'": '',
  };
}

class _Entry {
  _Entry(this.surah, this.ayah, this.arabic, this.meal);

  final int surah;
  final int ayah;
  final String arabic;
  final Map<QuranLang, String> meal;
}
