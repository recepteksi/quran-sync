/// Languages the meal (translation) is bundled in: Turkish and English. Arabic is always shown.
enum QuranLang {
  /// Turkish (the Diyanet meal).
  tr,

  /// English (Saheeh International).
  en,
}

/// One surah's fixed facts.
class SurahInfo {
  /// Facts of one surah.
  const SurahInfo({
    required this.number,
    required this.ayahCount,
    required this.arabic,
    required this.turkish,
    required this.english,
  });

  /// From an entry of the bundled `surahs.json`.
  factory SurahInfo.fromJson(Map<String, Object?> j) => SurahInfo(
    number: j['n'] as int,
    ayahCount: j['ayahs'] as int,
    arabic: j['ar'] as String,
    turkish: j['tr'] as String,
    english: j['en'] as String,
  );

  /// Surah number (1–114).
  final int number;

  /// How many ayahs it has.
  final int ayahCount;

  /// Arabic name ("البقرة").
  final String arabic; // "البقرة"
  /// Turkish name ("Bakara").
  final String turkish; // "Bakara"
  /// English name ("Al-Baqarah").
  final String english; // "Al-Baqarah"

  /// The name in [lang].
  String name(QuranLang lang) => lang == QuranLang.tr ? turkish : english;

  /// Every surah but Fatiha (whose first ayah is the basmala) and Tevbe starts with a recited basmala.
  bool get hasBasmala => number != 1 && number != 9;
}

/// Ayahs [from]..[to] (inclusive, 1-based) of surah [surah].
class AyahRange {
  /// Ayahs [from]..[to] of [surah].
  const AyahRange(this.surah, this.from, this.to);

  /// Surah number.
  final int surah;

  /// First ayah (1-based).
  final int from;

  /// Last ayah (inclusive).
  final int to;

  /// Whether ayah [a] of surah [s] is in the range.
  bool contains(int s, int a) => s == surah && a >= from && a <= to;

  /// "2:1-5", "17:82".
  @override
  String toString() => from == to ? '$surah:$from' : '$surah:$from-$to';

  @override
  bool operator ==(Object other) =>
      other is AyahRange &&
      other.surah == surah &&
      other.from == from &&
      other.to == to;

  @override
  int get hashCode => Object.hash(surah, from, to);
}

/// What gets read: a passage of one or more ranges ("Taha 124-132 + Lokman 1-5").
class Passage {
  /// A passage of [ranges].
  const Passage(this.ranges);

  /// Parses "2:1-5", "17:31-40,17:78-84", "62:-" (whole surah needs [ayahCount]).
  factory Passage.parse(String spec, int Function(int surah) ayahCount) =>
      Passage([
        for (final part in spec.split(','))
          () {
            final [s, r] = part.trim().split(':');
            final surah = int.parse(s);
            if (r == '-') return AyahRange(surah, 1, ayahCount(surah));
            final bounds = r.split('-').map(int.parse).toList();
            return AyahRange(surah, bounds.first, bounds.last);
          }(),
      ]);

  /// The ranges, in reading order.
  final List<AyahRange> ranges;

  /// The passage as text ("2:1-5,3:1").
  String get spec => ranges.map((r) => r.toString()).join(',');
}

/// Where the reading is: ayah [ayah] of [surah]; [word] is the 1-based word being recited
/// (0 = none yet: before an ayah's first word). [basmala] = the recited basmala before ayah 1.
class ReadingPosition {
  /// Ayah [ayah] of [surah], at [word], before it the [basmala].
  const ReadingPosition(
    this.surah,
    this.ayah, {
    this.word = 0,
    this.basmala = false,
  });

  /// Surah number.
  final int surah;

  /// Ayah number (1-based).
  final int ayah;

  /// The word being recited (1-based; 0 = none).
  final int word;

  /// The recited basmala before ayah 1 is playing.
  final bool basmala;

  @override
  bool operator ==(Object other) =>
      other is ReadingPosition &&
      other.surah == surah &&
      other.ayah == ayah &&
      other.word == word &&
      other.basmala == basmala;

  @override
  int get hashCode => Object.hash(surah, ayah, word, basmala);
}
