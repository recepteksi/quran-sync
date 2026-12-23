// Divisions, search, quran.com translations and readers (network faked).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quran_sync/quran_sync.dart';

import 'meals_bundle.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('divisions', () {
    late QuranDivisions d;
    setUpAll(() async => d = await QuranDivisions.load());

    test('counts and starts', () {
      expect(
        (d.juzCount, d.hizbCount, d.rubCount, d.pageCount),
        (30, 60, 240, 604),
      );
      expect(d.juzStart(1), (surah: 1, ayah: 1));
      expect(d.juzStart(2), (surah: 2, ayah: 142));
      expect(d.juzStart(30), (surah: 78, ayah: 1));
      expect(d.pageStart(604).surah, 112);
      expect(d.hizbStart(2), d.rubStart(5));
    });

    test('lookups', () {
      expect(d.juzOf(1, 1), 1);
      expect(d.juzOf(2, 141), 1);
      expect(d.juzOf(2, 142), 2);
      expect(d.juzOf(114, 6), 30);
      expect(d.pageOf(1, 7), 1);
      expect(d.pageOf(2, 1), 2);
      expect(d.pageOf(114, 6), 604);
      expect(d.rubOf(114, 6), 240);
      expect(d.hizbOf(114, 6), 60);
    });

    test('sajdahs: 14 places, Alak 19 the last', () {
      expect(d.sajdahs.length, 14);
      expect(d.isSajdah(96, 19), isTrue);
      expect(d.isSajdah(96, 18), isFalse);
    });
  });

  group('search', () {
    late QuranSearch search;
    setUpAll(
      () async => search = QuranSearch(
        await QuranText.load(bundle: MealsBundle(), meals: testMeals),
      ),
    );

    test('Arabic without vowel marks finds the Uthmani text', () async {
      final hits = await search.search('قل هو الله احد', meals: const {});
      expect(hits.first, const SearchHit(112, 1));
    });

    test('meal: case and Turkish letters ignored', () async {
      final tr = await search.search(
        "O, Allah'tır, tektir",
        arabic: false,
        meals: const {QuranLang.tr},
      );
      expect(tr, contains(const SearchHit(112, 1, lang: QuranLang.tr)));
      final en = await search.search(
        'SAY HE IS ALLAH',
        arabic: false,
        meals: const {QuranLang.en},
      );
      expect(en.first.surah, 112);
    });

    test('limit and empty queries', () async {
      expect(await search.search('allah', limit: 5), hasLength(5));
      expect(await search.search('   '), isEmpty);
    });

    test('normalizers', () {
      expect(QuranSearch.normalizeArabic('ٱلرَّحْمَـٰنِ'), 'الرحمن');
      expect(
        QuranSearch.normalizeLatin("Kur'ân-ı Kerîm, İhlâs!"),
        'kuran i kerim ihlas',
      );
    });
  });

  group('translations', () {
    test('a surah from quran.com, footnotes removed, kept in memory', () async {
      var calls = 0;
      final t = QuranTranslations(
        client: MockClient((r) async {
          calls++;
          expect(r.url.path, endsWith('/quran/translations/131'));
          expect(r.url.queryParameters['chapter_number'], '112');
          return _json({
            'translations': [
              {'text': 'Say, “He is Allah—One<sup foot_note=1>1</sup>.'},
              {'text': 'Allah—the Sustainer &amp; Lord.'},
            ],
          });
        }),
      );
      expect(await t.surah(131, 112), [
        'Say, “He is Allah—One.',
        'Allah—the Sustainer & Lord.',
      ]);
      await t.surah(131, 112);
      expect(calls, 1);
    });

    test("offline: null, and the text falls back to the app's meal", () async {
      final t = QuranTranslations(
        client: MockClient((_) async => throw http.ClientException('offline')),
      );
      expect(await t.surah(131, 1), isNull);
      final q = await QuranText.load(bundle: MealsBundle(), meals: testMeals)
        ..translation = (id: 131, source: t);
      final a = await q.ayah(112, 1);
      expect(a.translation, isNull);
      expect(a.shownMeal(QuranLang.en), a.mealIn(QuranLang.en));
      expect(a.shownMeal(QuranLang.en), isNotEmpty);
    });

    test('shown in place of the meal when chosen', () async {
      final t = QuranTranslations(
        client: MockClient(
          (_) async => _json({
            'translations': [
              for (var i = 1; i <= 4; i++) {'text': 'line $i'},
            ],
          }),
        ),
      );
      final q = await QuranText.load()
        ..translation = (id: 131, source: t);
      expect((await q.ayah(112, 2)).shownMeal(QuranLang.tr), 'line 2');
      q.translation = null;
      expect((await q.ayah(112, 2)).translation, isNull);
    });

    test('the list of translations', () async {
      final t = QuranTranslations(
        client: MockClient(
          (_) async => _json({
            'translations': [
              {
                'id': 131,
                'name': 'Dr. Mustafa Khattab',
                'author_name': 'Khattab',
                'language_name': 'english',
                'translated_name': {'name': 'The Clear Quran'},
              },
            ],
          }),
        ),
      );
      final list = await t.list();
      expect(list.single.id, 131);
      expect(list.single.name, 'The Clear Quran');
    });
  });

  group('quran.com readers', () {
    Map<String, Object?> chapter(int s) => {
      'audio_file': {
        'audio_url': 'https://cdn.test/$s.mp3',
        'file_size': 12345.0,
        'timestamps': [
          {
            'verse_key': '$s:1',
            'timestamp_from': 0,
            'timestamp_to': 3000,
            'segments': [
              [1, 0, 1000],
              [2, 1000, 2900],
            ],
          },
          // A slip in the source: a word timed inside the next ayah, an ayah listed too long.
          {
            'verse_key': '$s:2',
            'timestamp_from': 3000,
            'timestamp_to': 9000,
            'segments': [
              [1, 3000, 4000],
              [2, 9500, 9900],
            ],
          },
          {
            'verse_key': '$s:3',
            'timestamp_from': 6000,
            'timestamp_to': 8000.4,
            'segments': [
              [1, 6000, 7999.6],
            ],
          },
        ],
      },
    };

    test('readers: ids, both names, twelve of them', () {
      expect(QuranCom.readers, hasLength(12));
      final r = QuranCom.reciters(
        only: [7],
        client: MockClient((_) async => _json({})),
      ).single;
      expect(r.id, 'qurancom_7');
      expect(r.name(QuranLang.tr), contains('Afâsî'));
      expect(r.clips, isEmpty);
    });

    test('prepare fetches a surah once, with clean timings', () async {
      var calls = 0;
      final r = QuranCom.reciters(
        only: [7],
        client: MockClient((req) async {
          calls++;
          expect(
            req.url.toString(),
            contains('/chapter_recitations/7/112?segments=true'),
          );
          return _json(chapter(112));
        }),
      ).single;
      await Future.wait([r.prepare(112), r.prepare(112)]);
      await r.prepare(112);
      expect(calls, 1);
      final c = r.clipFor(const AyahRange(112, 1, 3))!;
      expect(
        (c.url, c.bytes, c.download),
        ('https://cdn.test/112.mp3', 12345, true),
      );
      expect(c.timing(2).words, [
        1,
        3000,
        4000,
      ], reason: 'the word timed in the next ayah is dropped');
      expect(
        c.timing(2).end,
        6000,
        reason: 'an ayah ends where the next starts',
      );
      expect(c.timing(3).end, 8000, reason: 'whole milliseconds');
      expect(r.downloads.single.surah, 112);
    });

    test('offline: no clip, no error; a later try works', () async {
      var online = false;
      final r = QuranCom.reciters(
        only: [7],
        client: MockClient(
          (_) async => online
              ? _json(chapter(1))
              : throw http.ClientException('offline'),
        ),
      ).single;
      await r.prepare(1);
      expect(r.clips, isEmpty);
      online = true;
      await r.prepare(1);
      expect(r.prepared, {1});
    });

    test(
      'bundled fixes replace the gaps of a reader (Afâsî, Bakara 200)',
      () async {
        final r = QuranCom.reciters(
          only: [7],
          client: MockClient(
            (_) async => _json({
              'audio_file': {
                'audio_url': 'https://cdn.test/2.mp3',
                'timestamps': [
                  for (var a = 1; a <= 286; a++)
                    {
                      'verse_key': '2:$a',
                      'timestamp_from': a * 100000,
                      'timestamp_to': a * 100000 + 50000,
                      'segments': <dynamic>[],
                    },
                ],
              },
            }),
          ),
        ).single;
        await r.prepare(2);
        expect(
          r.clipFor(const AyahRange(2, 200, 200))!.timing(200).words,
          isNotEmpty,
        );
      },
    );

    test('a catalog with the readers added after its own', () {
      final c = AudioCatalog.empty.withReciters(
        QuranCom.reciters(client: MockClient((_) async => _json({}))),
      );
      expect(c.reciters.first.id, 'qurancom_7');
      expect(c.reciter('qurancom_97')?.name(QuranLang.en), 'Yasser ad-Dossary');
    });

    test('readers an app hosts itself can be left out', () {
      final ids = QuranCom.reciters(
        except: const [7, 6, 9],
        client: MockClient((_) async => _json({})),
      ).map((r) => r.id);
      expect(ids, hasLength(QuranCom.readers.length - 3));
      expect(ids, isNot(contains('qurancom_7')));
      expect(ids.first, 'qurancom_2');
    });
  });
}

http.Response _json(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: {'content-type': 'application/json'},
);
