/// Languages the meal (translation) is available in. Arabic is always shown.
enum QuranLang { tr, en }

/// One surah's fixed facts.
class SurahInfo {
  const SurahInfo({
    required this.number,
    required this.ayahCount,
    required this.arabic,
    required this.turkish,
    required this.english,
  });

  factory SurahInfo.fromJson(Map<String, Object?> j) => SurahInfo(
    number: j['n'] as int,
    ayahCount: j['ayahs'] as int,
    arabic: j['ar'] as String,
    turkish: j['tr'] as String,
    english: j['en'] as String,
  );

  final int number;
  final int ayahCount;
  final String arabic; // "البقرة"
  final String turkish; // "Bakara"
  final String english; // "Al-Baqarah"

  String name(QuranLang lang) => lang == QuranLang.tr ? turkish : english;

  /// Every surah but Fatiha (whose first ayah is the basmala) and Tevbe starts with a recited basmala.
  bool get hasBasmala => number != 1 && number != 9;
}

/// Ayahs [from]..[to] (inclusive, 1-based) of surah [surah].
class AyahRange {
  const AyahRange(this.surah, this.from, this.to);

  final int surah;
  final int from;
  final int to;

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

  final List<AyahRange> ranges;

  String get spec => ranges.map((r) => r.toString()).join(',');
}

/// Where the reading is: ayah [ayah] of [surah]; [word] is the 1-based word being recited
/// (0 = none yet, e.g. between ayahs). [basmala] = the recited basmala before ayah 1.
class ReadingPosition {
  const ReadingPosition(
    this.surah,
    this.ayah, {
    this.word = 0,
    this.basmala = false,
  });

  final int surah;
  final int ayah;
  final int word;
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
