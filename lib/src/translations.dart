import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// One translation (meal) quran.com offers.
class TranslationInfo {
  /// A translation; see the fields.
  const TranslationInfo({
    required this.id,
    required this.name,
    required this.author,
    required this.language,
  });

  /// quran.com's resource id (77 = Diyanet, 20 = Saheeh International, 131 = Clear Quran …).
  final int id;

  /// Display name.
  final String name;

  /// Author or translator.
  final String author;

  /// English name of the language ("turkish", "english", "german" …).
  final String language;
}

/// Translations from quran.com, fetched a surah at a time and kept in memory.
///
/// The package bundles no translation (they are copyrighted); this brings every
/// translation quran.com has. Set one on [QuranText.translation] and the reader view
/// shows it under the Arabic. Without internet the app's own meal files (if it gave
/// [QuranText.load] any) are shown, else the Arabic alone.
class QuranTranslations {
  /// Translations from [api] (quran.com by default) through [client].
  QuranTranslations({
    http.Client? client,
    this.api = 'https://api.quran.com/api/v4',
  }) : _client = client ?? http.Client();

  final http.Client _client;

  /// The quran.com API base URL.
  final String api;
  final _cache = <(int, int), List<String>>{};

  /// Every translation quran.com offers, names in [language] where translated.
  /// Empty when offline.
  Future<List<TranslationInfo>> list({String language = 'en'}) async {
    final all = await _get('$api/resources/translations?language=$language');
    if (all == null) return const [];
    return [
      for (final t in all)
        TranslationInfo(
          id: t['id'] as int,
          name:
              ((t['translated_name'] as Map?)?['name'] as String?) ??
              t['name'] as String,
          author: t['author_name'] as String? ?? '',
          language: t['language_name'] as String? ?? '',
        ),
    ];
  }

  /// The translation [id] of every ayah of [surah] (index 0 = ayah 1), footnote marks
  /// removed; null when it cannot be fetched. The last 8 surahs fetched are kept.
  Future<List<String>?> surah(int id, int surah) async {
    final key = (id, surah);
    final hit = _cache.remove(key);
    if (hit != null) return _cache[key] = hit;
    final all = await _get('$api/quran/translations/$id?chapter_number=$surah');
    if (all == null) return null;
    final texts = [for (final t in all) clean(t['text'] as String? ?? '')];
    while (_cache.length >= 8) {
      _cache.remove(_cache.keys.first);
    }
    return _cache[key] = texts;
  }

  /// Text without footnote numbers (`<sup …>1</sup>`) or other markup.
  static String clean(String html) => html
      .replaceAll(RegExp(r'<sup[^>]*>.*?</sup>', dotAll: true), '')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// The answer's `translations`; null (and a line in the log) without them:
  /// offline, the service down or changed. Callers fall back to the app's meal.
  Future<List<Map<String, Object?>>?> _get(String url) async {
    try {
      final r = await _client
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) throw http.ClientException('${r.statusCode}');
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, Object?>;
      return [
        for (final t in j['translations'] as List) t as Map<String, Object?>,
      ];
    } catch (e) {
      debugPrint('quran_sync: no translations from $url: $e');
      return null;
    }
  }
}
