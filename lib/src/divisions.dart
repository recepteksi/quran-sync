import 'dart:convert';

import 'package:flutter/services.dart';

/// An ayah's address: ayah `ayah` of surah `surah` (both 1-based).
typedef AyahRef = ({int surah, int ayah});

/// Where each juz, hizb, hizb quarter (rub) and Madani mushaf page starts, and which ayahs
/// carry a sajdah. Bundled (`assets/quran/divisions.json`, from quran.com).
///
/// ```dart
/// final d = await QuranDivisions.load();
/// d.juzOf(2, 142);      // 2
/// d.juzStart(30);       // (surah: 78, ayah: 1)
/// d.pageOf(18, 10);     // 294
/// ```
class QuranDivisions {
  QuranDivisions._(this._juz, this._rub, this._page, this.sajdahs);

  /// From the JSON text of `divisions.json`.
  factory QuranDivisions.parse(String json) {
    final j = jsonDecode(json) as Map<String, Object?>;
    List<AyahRef> refs(String key) => [
      for (final p in (j[key] as List).cast<List<dynamic>>())
        (surah: p[0] as int, ayah: p[1] as int),
    ];
    return QuranDivisions._(
      refs('juz'),
      refs('rub'),
      refs('page'),
      refs('sajdah'),
    );
  }

  static const _path = 'packages/quran_sync/assets/quran/divisions.json';

  final List<AyahRef> _juz;
  final List<AyahRef> _rub;
  final List<AyahRef> _page;

  /// The ayahs with a sajdah (prostration), in order.
  final List<AyahRef> sajdahs;

  /// Number of juz (30).
  int get juzCount => _juz.length;

  /// Number of hizb quarters (240).
  int get rubCount => _rub.length;

  /// Number of mushaf pages (604).
  int get pageCount => _page.length;

  /// Number of hizbs (60).
  int get hizbCount => _rub.length ~/ 4;

  /// Loads the bundled divisions.
  static Future<QuranDivisions> load([AssetBundle? bundle]) async =>
      QuranDivisions.parse(await (bundle ?? rootBundle).loadString(_path));

  /// First ayah of juz [n] (1–30).
  AyahRef juzStart(int n) => _juz[n - 1];

  /// First ayah of hizb [n] (1–60).
  AyahRef hizbStart(int n) => _rub[(n - 1) * 4];

  /// First ayah of hizb quarter [n] (1–240).
  AyahRef rubStart(int n) => _rub[n - 1];

  /// First ayah of mushaf page [n] (1–604).
  AyahRef pageStart(int n) => _page[n - 1];

  /// The juz (1–30) holding ayah [ayah] of [surah].
  int juzOf(int surah, int ayah) => _indexOf(_juz, surah, ayah) + 1;

  /// The hizb (1–60) holding the ayah.
  int hizbOf(int surah, int ayah) => _indexOf(_rub, surah, ayah) ~/ 4 + 1;

  /// The hizb quarter (1–240) holding the ayah.
  int rubOf(int surah, int ayah) => _indexOf(_rub, surah, ayah) + 1;

  /// The mushaf page (1–604) holding the ayah.
  int pageOf(int surah, int ayah) => _indexOf(_page, surah, ayah) + 1;

  /// Whether the ayah carries a sajdah.
  bool isSajdah(int surah, int ayah) =>
      sajdahs.any((r) => r.surah == surah && r.ayah == ayah);

  /// Last start at or before (surah, ayah): binary search over the ordered starts.
  static int _indexOf(List<AyahRef> starts, int surah, int ayah) {
    var lo = 0, hi = starts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      final s = starts[mid];
      if (s.surah < surah || (s.surah == surah && s.ayah <= ayah)) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }
}
