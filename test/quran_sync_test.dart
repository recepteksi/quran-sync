import 'dart:math' as math;
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_sync/quran_sync.dart';

import 'meals_bundle.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('passage specs', () {
    int count(int s) => s == 62 ? 11 : 286;
    expect(Passage.parse('2:1-5', count).ranges, [const AyahRange(2, 1, 5)]);
    expect(Passage.parse('17:31-40,17:78-84', count).ranges.length, 2);
    expect(
      Passage.parse('62:-', count).ranges.single,
      const AyahRange(62, 1, 11),
    );
    expect(
      Passage.parse('17:82', count).ranges.single,
      const AyahRange(17, 82, 82),
    );
  });

  test('word at a time, next change', () {
    const t = AyahTiming(1, 1000, 4000, [
      1,
      1000,
      1500,
      2,
      1500,
      2600,
      1,
      2600,
      3000,
      3,
      3000,
      3900,
    ]);
    expect(t.wordAt(999), 0);
    expect(t.wordAt(1200), 1);
    expect(t.wordAt(2000), 2);
    expect(t.wordAt(2700), 1); // repeated word
    expect(t.nextChangeAfter(1200), 1500);
    expect(t.nextChangeAfter(3950), 4000);
  });

  // A user's video (2026-12-30, text at 200 %): in every breath between two words
  // the highlight went out and an ayah of two pages jumped to its first page.
  test('the highlight never goes out in a breath between two words', () {
    const t = AyahTiming(29, 0, 5000, [
      1, 100, 500, //
      2, 900, 1400, // a breath before and after it
      1, 2000, 2400, // read again
      3, 2300, 3000, // overlaps the word before
    ]);
    expect(t.wordAt(99), 0, reason: 'nothing is recited yet');
    expect([500, 899].map(t.wordAt), [1, 1]);
    expect([1400, 1999].map(t.wordAt), [2, 2]);
    expect(t.wordAt(2000), 1);
    expect(t.wordAt(2300), 3);
    expect([3000, 4999].map(t.wordAt), [3, 3], reason: 'until the next ayah');
  });

  test('text: all 114 surahs, 6236 ayahs, meal in both languages', () async {
    final q = await QuranText.load(bundle: MealsBundle(), meals: testMeals);
    expect(q.surahs.length, 114);
    var ayahs = 0;
    for (final s in q.surahs) {
      final list = await q.ayahs(s.number);
      expect(list.length, s.ayahCount);
      for (final a in list) {
        expect(a.words, isNotEmpty);
        expect(a.mealIn(QuranLang.tr), isNotEmpty);
        expect(a.mealIn(QuranLang.en), isNotEmpty);
        // No leftovers of the source's HTML (seen on screen: &quot;).
        for (final m in [a.mealIn(QuranLang.tr), a.mealIn(QuranLang.en)]) {
          expect(
            RegExp(r'&[#a-zA-Z0-9]+;|<[^>]+>').hasMatch(m),
            isFalse,
            reason: '${s.number}:${a.number} $m',
          );
        }
      }
      ayahs += list.length;
    }
    expect(ayahs, 6236);
    // Without meal files the text has none (the package bundles no translation).
    expect(
      (await (await QuranText.load()).ayah(1, 1)).mealIn(QuranLang.tr),
      '',
    );
    expect(q.surah(2).turkish, 'Bakara');
  });

  // The reader fits any screen: phone portrait, tablet, desktop, TV; the longest ayah (2:282) pages.
  testWidgets('reader is responsive, long ayahs page', (tester) async {
    await tester.runAsync(
      () =>
          (FontLoader('packages/quran_sync/AmiriQuran')..addFont(
                File('assets/fonts/AmiriQuran-Regular.ttf')
                    .readAsBytes()
                    .then(ByteData.sublistView),
              ))
              .load(),
    );
    final q = (await tester.runAsync(QuranText.load))!;
    await tester.runAsync(() => Future.wait([q.ayahs(1), q.ayahs(2)]));
    for (final size in const [
      Size(360, 640),
      Size(360, 740),
      Size(844, 390),
      Size(1024, 600),
      Size(800, 1280),
      Size(1440, 900),
      Size(2560, 1440),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      for (final (ayah, word, style) in [
        (255, 10, const QuranReaderStyle()),
        (282, 1, const QuranReaderStyle(textScale: 1.6)),
        (282, 120, const QuranReaderStyle(textScale: 0.8, followWords: false)),
        (2, 3, const QuranReaderStyle(textScale: 1.6, showMeal: false)),
        (282, 1, const QuranReaderStyle(arabicScale: 1.5)),
        (255, 10, const QuranReaderStyle(arabicScale: 0.8)),
      ]) {
        final pos = ValueNotifier<ReadingPosition?>(
          ReadingPosition(2, ayah, word: word),
        );
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: QuranReaderView(
              text: q,
              position: pos,
              lang: QuranLang.tr,
              style: style,
              key: UniqueKey(),
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$size 2:$ayah');
        expect(find.byType(RichText), findsWidgets);
      }
    }
    tester.view.reset();
  });

  // The Arabic's own size: it grows or shrinks, the meal keeps its size.
  testWidgets('arabicScale sizes the Arabic only', (tester) async {
    await tester.runAsync(
      () =>
          (FontLoader('packages/quran_sync/AmiriQuran')..addFont(
                File('assets/fonts/AmiriQuran-Regular.ttf')
                    .readAsBytes()
                    .then(ByteData.sublistView),
              ))
              .load(),
    );
    final q = (await tester.runAsync(
      () => QuranText.load(bundle: MealsBundle(), meals: testMeals),
    ))!;
    await tester.runAsync(() => q.ayahs(1));
    tester.view.physicalSize = const Size(1024, 600);
    tester.view.devicePixelRatio = 1;
    Future<(double, double)> sizes(double arabicScale) async {
      final pos = ValueNotifier<ReadingPosition?>(const ReadingPosition(1, 2));
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: QuranReaderView(
            text: q,
            position: pos,
            lang: QuranLang.tr,
            style: QuranReaderStyle(textScale: 0.8, arabicScale: arabicScale),
            key: UniqueKey(),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      // The Arabic line's height follows its font size; the meal is a plain Text.
      final arabic = tester
          .getSize(
            find.byWidgetPredicate((w) => '${w.runtimeType}' == '_AyahLine'),
          )
          .height;
      final meal = tester
          .widget<Text>(
            find.byWidgetPredicate(
              (w) => w is Text && (w.data ?? '').length > 20,
            ),
          )
          .style!
          .fontSize!;
      return (arabic, meal);
    }

    final (a1, m1) = await sizes(1);
    final (a2, m2) = await sizes(1.3);
    expect(a2, greaterThan(a1 * 1.2), reason: 'the Arabic grows');
    expect(m2, closeTo(m1, 0.01), reason: 'the meal keeps its size');
    tester.view.reset();
  });

  /// What the reader shows at [word] of [ayah]: its meal, the meal's size,
  /// and by how much the passage is higher than the room it has.
  Future<(String, double, double)> shown(
    WidgetTester tester,
    QuranText q,
    int ayah,
    int word,
    QuranReaderStyle style, {
    ValueNotifier<(int, int)>? page,
  }) async {
    await tester.pumpWidget(
      // A phone set to large, bold text, in an app whose theme spaces its
      // letters, must not push the meal out of its box.
      MediaQuery(
        data: const MediaQueryData(
          textScaler: TextScaler.linear(1.6),
          boldText: true,
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: DefaultTextStyle(
            style: const TextStyle(letterSpacing: .25),
            child: QuranReaderView(
              text: q,
              position: ValueNotifier(ReadingPosition(2, ayah, word: word)),
              lang: QuranLang.tr,
              style: style,
              page: page,
              key: UniqueKey(),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    final meal = tester.widget<Text>(
      find.descendant(of: find.byType(FittedBox), matching: find.byType(Text)),
    );
    final fitted = tester.renderObject<RenderBox>(find.byType(FittedBox));
    final column = tester.renderObject<RenderBox>(
      find
          .descendant(
            of: find.byType(FittedBox),
            matching: find.byType(SizedBox),
          )
          .first,
    );
    final room = tester.renderObject<RenderBox>(
      find.ancestor(of: find.byType(FittedBox), matching: find.byType(Center)),
    );
    expect(fitted.size.height, lessThanOrEqualTo(room.size.height + .01));
    return (
      meal.data!,
      meal.style!.fontSize!,
      column.size.height - room.size.height,
    );
  }

  Future<QuranText> bakara(WidgetTester tester) async =>
      (await tester.runAsync(() async {
        await (FontLoader('packages/quran_sync/AmiriQuran')..addFont(
              File('assets/fonts/AmiriQuran-Regular.ttf')
                  .readAsBytes()
                  .then(ByteData.sublistView),
            ))
            .load();
        final q = await QuranText.load(bundle: MealsBundle(), meals: testMeals);
        await q.ayahs(1);
        await q.ayahs(2);
        return q;
      }))!;

  // A user's report (2026-12-16, a car screen): the text of long meals was not
  // visible. It shrank to 10 px and was then cut off.
  testWidgets('the whole meal of a long ayah is shown, at a readable size', (
    tester,
  ) async {
    final q = await bakara(tester);
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    for (final size in const [
      Size(360, 560),
      Size(844, 300),
      Size(1024, 500),
      Size(1600, 900),
    ]) {
      tester.view.physicalSize = size;
      for (final (ayah, style) in [
        (282, const QuranReaderStyle()),
        (282, const QuranReaderStyle(mealScale: 2, headerAtBottom: true)),
        (255, const QuranReaderStyle(arabicScale: 2, mealScale: .8)),
        (102, const QuranReaderStyle(partBox: Color(0x99000000))),
        (286, const QuranReaderStyle()),
      ]) {
        final why = '$size 2:$ayah';
        final a = (await tester.runAsync(() => q.ayah(2, ayah)))!;
        final page = ValueNotifier((0, 0));
        final pages = <String>[];
        for (var word = 1; word <= a.words.length; word++) {
          final (meal, mealSize, over) = await shown(
            tester,
            q,
            ayah,
            word,
            style,
            page: page,
          );
          expect(over, lessThanOrEqualTo(.5), reason: '$why does not fit');
          expect(mealSize, greaterThanOrEqualTo(9.5), reason: why);
          if (pages.isEmpty || pages.last != meal) pages.add(meal);
          expect(page.value.$1, pages.length, reason: '$why page $page');
        }
        expect(page.value.$2, pages.length, reason: why);
        // Every page was seen and nothing is missing between them.
        expect(pages.join(' '), a.shownMeal(QuranLang.tr), reason: why);
      }
    }
  });

  testWidgets('the Arabic and the meal each have their own size', (
    tester,
  ) async {
    final q = await bakara(tester);
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1600, 1000);
    Future<(double, double)> sizes(QuranReaderStyle style) async {
      final (_, meal, _) = await shown(tester, q, 3, 1, style);
      final arabic = tester
          .getSize(
            find.byWidgetPredicate((w) => '${w.runtimeType}' == '_AyahLine'),
          )
          .height;
      return (arabic, meal);
    }

    final (a, m) = await sizes(const QuranReaderStyle(textScale: .4));
    final (a2, m2) = await sizes(
      const QuranReaderStyle(textScale: .4, mealScale: 1.3),
    );
    expect(m2, closeTo(m * 1.3, .01), reason: 'the meal grows');
    expect(a2, a, reason: 'the Arabic keeps its size');
  });

  testWidgets('the surah line goes to the bottom when asked', (tester) async {
    final q = await bakara(tester);
    for (final bottom in [false, true]) {
      await shown(tester, q, 255, 1, QuranReaderStyle(headerAtBottom: bottom));
      final line = tester
          .getCenter(find.textContaining('Bakara', findRichText: true).first)
          .dy;
      final text = tester.getCenter(find.byType(FittedBox)).dy;
      expect(line > text, bottom);
    }
  });

  test(
    'pause holds the reading; replay, next and previous move by ayah',
    () async {
      final player = QuranPlayer(AudioCatalog.empty)
        ..silentWordCounts = (r) async => List.filled(r.to - r.from + 1, 1);
      await player.play([const AyahRange(2, 1, 5)], reciterId: '');
      expect(player.position.value?.ayah, 1);
      player.nextAyah();
      player.nextAyah();
      player.tick();
      expect(player.position.value?.ayah, 3);
      player.previousAyah();
      player.tick();
      expect(player.position.value?.ayah, 2);
      player.togglePause();
      expect(player.userPaused.value, isTrue);
      await Future<void>.delayed(
        const Duration(milliseconds: 2600),
      ); // longer than one ayah
      player.tick();
      expect(player.position.value?.ayah, 2, reason: 'paused: no progress');
      player.pause(); // app to the background and back must not undo the user's pause
      player.resume();
      expect(player.userPaused.value, isTrue);
      player.togglePause();
      player.replayAyah();
      player.tick();
      expect(player.position.value?.ayah, 2);
      await player.stop();
    },
  );

  test(
    'text only: a speed change keeps the place and speeds up the pace',
    () async {
      final player = QuranPlayer(AudioCatalog.empty)
        ..silentWordCounts = (r) async => List.filled(r.to - r.from + 1, 1);
      await player.play([const AyahRange(2, 1, 5)], reciterId: '');
      player.nextAyah();
      player.tick();
      expect(player.position.value?.ayah, 2);
      final normal = player.tick()!;
      player.setSpeed(1.5);
      final fast = player.tick()!;
      expect(
        player.position.value?.ayah,
        2,
        reason: 'no jump when the speed changes',
      );
      expect(
        fast.inMilliseconds,
        lessThan(normal.inMilliseconds),
        reason: 'the next step comes sooner',
      );
      await player.stop();
    },
  );

  test('text only: an ayah repeat goes back to the ayah at its end', () async {
    final player = QuranPlayer(AudioCatalog.empty)
      ..silentWordCounts = (r) async => List.filled(r.to - r.from + 1, 1);
    await player.play([const AyahRange(2, 1, 5)], reciterId: '');
    player.setSpeed(2); // one ayah = 2300 reading ms = 1150 ms here
    player.setRepeat(const QuranRepeat(QuranRepeatMode.ayah));
    await Future<void>.delayed(const Duration(milliseconds: 1250));
    player.tick();
    expect(player.position.value?.ayah, 1, reason: 'ayah 1 again, not ayah 2');
    await player.stop();
  });

  test('surahs, ranges and places compare by what they say', () async {
    final q = await QuranText.load();
    expect(
      [
        for (final n in [1, 2, 9]) q.surah(n).hasBasmala,
      ],
      [false, true, false],
    );
    final range = AyahRange(2, 1, 5);
    expect(
      [range.contains(2, 5), range.contains(2, 6), range.contains(3, 1)],
      [true, false, false],
    );
    expect({range, AyahRange(2, 1, 5), AyahRange(2, 1, 4)}, hasLength(2));
    expect(Passage([range, AyahRange(3, 1, 1)]).spec, '2:1-5,3:1');
    expect({
      ReadingPosition(1, 1),
      ReadingPosition(1, 1),
      ReadingPosition(1, 1, basmala: true),
    }, hasLength(2));
    expect({
      QuranRepeat(QuranRepeatMode.ayah, times: 2),
      QuranRepeat(QuranRepeatMode.ayah, times: 2),
      QuranRepeat(QuranRepeatMode.ayah, times: 3),
    }, hasLength(2));
  });

  test(
    'a word is lit from its first millisecond until the next one starts',
    () {
      const t = AyahTiming(1, 0, 1000, [1, 100, 200, 2, 200, 300]);
      expect([99, 100, 199, 200, 299, 300].map(t.wordAt), [0, 1, 1, 2, 2, 2]);
      expect([0, 99, 100, 199, 200, 299].map(t.nextChangeAfter), [
        100,
        100,
        200,
        200,
        300,
        300,
      ], reason: 'never the moment itself, or the reading would not move on');
    },
  );

  test('only files meant for it are downloads, each once', () {
    Clip clip(int s, {String? url, bool? download}) => Clip.fromJson({
      's': s,
      'from': 1,
      'to': 3,
      'url': url,
      'download': download,
      'ayahs': const <Object?>[],
    });
    expect(clip(1, url: 'a').download, isFalse);
    final r = Reciter(
      id: 'r',
      names: const {},
      clips: [
        clip(1, url: 'a'),
        clip(2, url: 'b', download: true),
        clip(3, download: true),
        clip(4, url: 'b', download: true),
        clip(5, url: 'c', download: true),
      ],
    );
    expect(r.downloads.map((c) => c.surah), [2, 5]);
  });

  test('a range holds its first and its last ayah, and no other surah', () {
    const r = AyahRange(2, 3, 5);
    expect(
      [for (var a = 2; a <= 6; a++) r.contains(2, a)],
      [false, true, true, true, false],
    );
    expect(r.contains(3, 4), isFalse);
  });

  test('a catalog from the assets, with other readers after its own', () async {
    final c = await AudioCatalog.load('audio', _Index());
    expect(c.reciters.single.id, 'own');
    final more = c.withReciters([
      Reciter(id: 'x', names: const {}, clips: const []),
    ]);
    expect(more.reciters.map((r) => r.id), ['own', 'x']);
    expect(more.dir, 'audio');
    expect(more.useUrls, isFalse);
    const none = AudioCatalog.empty;
    expect(none.reciters, isEmpty);
    expect((none.dir, none.reciter('x'), none.useUrls), ('', null, false));
  });

  test('without sound the text goes on to the next range by itself', () async {
    final player = QuranPlayer(AudioCatalog.empty)
      ..silentWordCounts = (r) async => List.filled(r.to - r.from + 1, 0);
    await player.play([
      const AyahRange(112, 1, 1),
      const AyahRange(113, 1, 5),
    ], reciterId: '');
    player.setSpeed(2); // an ayah without words = 750 ms
    await Future<void>.delayed(const Duration(milliseconds: 800));
    player.tick();
    await pumpEventQueue();
    expect(player.position.value?.surah, 113);
    await player.stop();
  });

  testWidgets('QuranTicker moves the reading while it is on screen', (
    tester,
  ) async {
    final player = _Counting();
    await tester.pumpWidget(
      QuranTicker(player: player, child: const SizedBox()),
    );
    expect(player.ticks, 1);
    await tester.pump(const Duration(milliseconds: 500));
    expect(player.ticks, 2, reason: 'nothing plays: looked at twice a second');
    player.wait = const Duration(milliseconds: 40);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 40));
    expect(player.ticks, 4);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    expect(player.ticks, 4, reason: 'gone from the screen');
  });

  group('reader view', () {
    Future<void> show(
      WidgetTester tester,
      QuranText q,
      ValueNotifier<ReadingPosition?> at, {
      QuranReaderStyle style = const QuranReaderStyle(),
      Size size = const Size(800, 600),
      String? caption,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(
            child: QuranReaderView(
              text: q,
              position: at,
              lang: QuranLang.tr,
              style: style,
              caption: caption,
              idle: const Text('idle'),
            ),
          ),
        ),
      );
      await settle(tester);
    }

    testWidgets('follows the word, the basmala, the end and a new player', (
      tester,
    ) async {
      final q = (await tester.runAsync(
        () => QuranText.load(bundle: MealsBundle(), meals: testMeals),
      ))!;
      await tester.runAsync(() => Future.wait([q.ayahs(1), q.ayahs(112)]));
      final at = ValueNotifier<ReadingPosition?>(
        const ReadingPosition(112, 1, basmala: true),
      );
      await show(tester, q, at);
      final name = q.surah(112).name(QuranLang.tr);
      expect(find.text(name), findsOneWidget, reason: 'no ayah number yet');
      at.value = const ReadingPosition(112, 1, word: 1);
      await tester.pump();
      expect(find.text('$name · 1'), findsOneWidget);
      at.value = const ReadingPosition(112, 1, word: 2);
      await tester.pump();
      expect(tester.takeException(), isNull);
      at.value = null;
      await tester.pump();
      expect(find.text('idle'), findsOneWidget);

      final other = ValueNotifier<ReadingPosition?>(
        const ReadingPosition(112, 3),
      );
      await show(tester, q, other);
      expect(find.text('$name · 3'), findsOneWidget);
      at.value = const ReadingPosition(1, 1); // the old player is not heard
      await tester.pump();
      expect(find.text('$name · 3'), findsOneWidget);
    });

    // Bakara 282, the longest ayah: its pages hold every word once, in order,
    // and break where a reader would take a breath.
    testWidgets('the pages of a long ayah lose nothing and break at a stop', (
      tester,
    ) async {
      final q = (await tester.runAsync(
        () => QuranText.load(bundle: MealsBundle(), meals: testMeals),
      ))!;
      await tester.runAsync(() => Future.wait([q.ayahs(1), q.ayahs(2)]));
      final ayah = (await tester.runAsync(() => q.ayah(2, 282)))!;
      final whole = ayah.mealIn(QuranLang.tr);
      final at = ValueNotifier<ReadingPosition?>(const ReadingPosition(2, 282));
      await show(tester, q, at, size: const Size(700, 420));
      final arabic = <String>[];
      final meals = <String>[];
      var signs = 0;
      for (var word = 1; word <= ayah.words.length; word++) {
        at.value = ReadingPosition(2, 282, word: word);
        await tester.pump();
        final dynamic line = tester.widget(
          find.byWidgetPredicate((w) => '${w.runtimeType}' == '_AyahLine'),
        );
        final words = line.words as List<String>;
        expect(words[line.current as int], ayah.words[word - 1]);
        final meal = tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data ?? '')
            .firstWhere((t) => t.isNotEmpty && whole.contains(t));
        if (line.current == 0) {
          arabic.addAll(words);
          meals.add(meal);
          if (line.end != null) signs++;
        }
      }
      expect(arabic, ayah.words);
      expect(meals.length, greaterThan(3));
      expect(meals.join(' '), whole.trim());
      expect(signs, 1, reason: 'the ayah sign on the last page only');
      final stops = meals.where((m) => RegExp(r'[.;:!?,)”"]$').hasMatch(m));
      expect(stops.length, greaterThan(meals.length ~/ 2), reason: '$meals');
      final lengths = meals.map((m) => m.length).toList()..sort();
      expect(lengths.last, lessThan(lengths.first * 3), reason: 'even pages');
    });

    testWidgets('a window too small for any text shows it scaled', (
      tester,
    ) async {
      final q = (await tester.runAsync(
        () => QuranText.load(bundle: MealsBundle(), meals: testMeals),
      ))!;
      await tester.runAsync(() => Future.wait([q.ayahs(1), q.ayahs(112)]));
      final at = ValueNotifier<ReadingPosition?>(const ReadingPosition(112, 1));
      await show(
        tester,
        q,
        at,
        size: const Size(40, 12),
        style: const QuranReaderStyle(showHeader: false),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(FittedBox), findsWidgets);
    });

    testWidgets('the basmala has no meal; the header is over the text', (
      tester,
    ) async {
      final q = (await tester.runAsync(
        () => QuranText.load(bundle: MealsBundle(), meals: testMeals),
      ))!;
      await tester.runAsync(() => Future.wait([q.ayahs(1), q.ayahs(112)]));
      final meal = (await tester.runAsync(() => q.ayah(112, 1)))!
          .mealIn(QuranLang.tr);
      final at = ValueNotifier<ReadingPosition?>(
        const ReadingPosition(112, 1, basmala: true),
      );
      await show(tester, q, at);
      expect(find.text(meal), findsNothing);
      at.value = const ReadingPosition(112, 1);
      await tester.pump();
      expect(
        tester.getCenter(find.textContaining('· 1')).dy,
        lessThan(tester.getCenter(find.text(meal)).dy),
      );
    });

    testWidgets('the host puts its own words in the header line', (
      tester,
    ) async {
      final q = (await tester.runAsync(QuranText.load))!;
      await tester.runAsync(() => Future.wait([q.ayahs(1), q.ayahs(112)]));
      final at = ValueNotifier<ReadingPosition?>(const ReadingPosition(112, 1));
      await show(tester, q, at, caption: 'Reader');
      expect(find.textContaining('Reader'), findsOneWidget);
    });

    // The size of one ayah was remembered under its word count and first word,
    // so another ayah that shares them was drawn at that size, and cut.
    testWidgets('an ayah like another one is measured for itself', (
      tester,
    ) async {
      final q = (await tester.runAsync(
        () => QuranText.load(bundle: _Twins()),
      ))!;
      await tester.runAsync(() => Future.wait([q.ayahs(1), q.ayahs(2)]));
      const size = Size(500, 300);
      final at = ValueNotifier<ReadingPosition?>(const ReadingPosition(1, 1));
      await show(tester, q, at, size: size);
      at.value = const ReadingPosition(1, 2);
      await settle(tester);
      expect(
        find.textContaining('(1/'),
        findsOneWidget,
        reason: 'the long twin needs pages of its own',
      );
    });

    // What is seen, by the colour of its pixels: ink 1 = read, 2 = the word now
    // recited, 3 = still to come, 4 = the end sign, 5 = the pill behind the word.
    Future<Map<int, ({int left, int right})>> drawn(WidgetTester tester) async {
      final line = find.byWidgetPredicate(
        (w) => '${w.runtimeType}' == '_AyahLine',
      );
      final box = tester.renderObject<RenderRepaintBoundary>(
        find.ancestor(of: line, matching: find.byType(RepaintBoundary)).first,
      );
      return (await tester.runAsync(() async {
        final image = await box.toImage();
        final data = (await image.toByteData())!;
        int ink(int x, int y) {
          if (x >= image.width || y >= image.height) return 0;
          final at = (y * image.width + x) * 4;
          return switch ((
            data.getUint8(at),
            data.getUint8(at + 1),
            data.getUint8(at + 2),
          )) {
            (255, 255, 255) => 1,
            (255, 0, 0) => 2,
            (> 125 && < 130, > 125 && < 130, > 125 && < 130) => 3,
            (0, 0, 255) => 4,
            (> 38 && < 44, 0, 0) => 5,
            _ => 0,
          };
        }

        final seen = <int, ({int left, int right})>{};
        for (var y = 0; y < image.height; y++) {
          for (var x = 0; x < image.width; x++) {
            // Not the soft edge of a letter, which is one pixel of any shade.
            final here = ink(x, y);
            if (here == 0 || ink(x + 2, y) != here || ink(x, y + 2) != here) {
              continue;
            }
            final was = seen[here] ?? (left: x, right: x);
            seen[here] = (
              left: math.min(was.left, x),
              right: math.max(was.right, x),
            );
          }
        }
        image.dispose();
        return seen;
      }))!;
    }

    const inks = QuranReaderStyle(
      text: Color(0xFFFFFFFF),
      highlight: Color(0xFFFF0000),
      muted: Color(0xFF0000FF),
      showHeader: false,
      showMeal: false,
    );

    Future<ValueNotifier<ReadingPosition?>> ikhlas(
      WidgetTester tester, {
      QuranReaderStyle style = inks,
    }) async {
      final q = (await tester.runAsync(QuranText.load))!;
      await tester.runAsync(() => Future.wait([q.ayahs(1), q.ayahs(112)]));
      final at = ValueNotifier<ReadingPosition?>(const ReadingPosition(112, 1));
      await show(tester, q, at, style: style);
      return at;
    }

    testWidgets('the word being recited is lit, from right to left', (
      tester,
    ) async {
      final at = await ikhlas(tester);
      expect((await drawn(tester)).keys.toSet(), {1, 4}, reason: 'not begun');

      at.value = const ReadingPosition(112, 1, word: 1);
      await tester.pump();
      final first = await drawn(tester);
      expect(first.keys.toSet(), {2, 3, 4, 5});
      expect(first[2]!.left, greaterThan(first[3]!.right));
      expect(first[5]!.left, lessThan(first[2]!.left), reason: 'around it');
      expect(first[5]!.right, greaterThan(first[2]!.right));
      expect(first[4]!.right, lessThan(first[3]!.left), reason: 'the end');

      at.value = const ReadingPosition(112, 1, word: 2);
      await tester.pump();
      final second = await drawn(tester);
      expect(second.keys.toSet(), {1, 2, 3, 4, 5});
      expect(second[1]!.left, greaterThan(second[2]!.right));
      expect(second[2]!.left, greaterThan(second[3]!.right));
      expect(second[5]!.left, lessThan(second[2]!.left));
      expect(second[5]!.right, lessThan(second[1]!.right));

      at.value = const ReadingPosition(112, 1, word: 4);
      await tester.pump();
      expect((await drawn(tester)).keys.toSet(), {1, 2, 4, 5}, reason: 'last');

      // In the middle of its line, whatever its length.
      final whole = await drawn(tester);
      final right = 800 - whole.values.map((v) => v.right).reduce(math.max);
      final left = whole.values.map((v) => v.left).reduce(math.min);
      expect((right - left).abs(), lessThan(60));
    });

    testWidgets('the basmala has no lit word and no ayah sign', (tester) async {
      final at = await ikhlas(tester);
      at.value = const ReadingPosition(112, 1, basmala: true);
      await tester.pump();
      expect((await drawn(tester)).keys.toSet(), {1});
    });

    testWidgets('without the pill, and without following at all', (
      tester,
    ) async {
      final at = await ikhlas(
        tester,
        style: const QuranReaderStyle(
          text: Color(0xFFFFFFFF),
          highlight: Color(0xFFFF0000),
          muted: Color(0xFF0000FF),
          showHeader: false,
          showMeal: false,
          highlightPill: false,
        ),
      );
      at.value = const ReadingPosition(112, 1, word: 1);
      await tester.pump();
      expect((await drawn(tester)).keys.toSet(), {2, 3, 4});

      final still = await ikhlas(
        tester,
        style: const QuranReaderStyle(
          text: Color(0xFFFFFFFF),
          highlight: Color(0xFFFF0000),
          muted: Color(0xFF0000FF),
          showHeader: false,
          showMeal: false,
          followWords: false,
        ),
      );
      still.value = const ReadingPosition(112, 1, word: 2);
      await tester.pump();
      expect((await drawn(tester)).keys.toSet(), {1, 4});
    });

    // Next and back again while paused: the ayah in between came late, took
    // the place of the one wanted, and the screen stayed empty.
    testWidgets('back before the other ayah was loaded: still shown', (
      tester,
    ) async {
      final bundle = _Slow();
      final q = (await tester.runAsync(() => QuranText.load(bundle: bundle)))!;
      await tester.runAsync(() => Future.wait([q.ayahs(1), q.ayahs(112)]));
      final at = ValueNotifier<ReadingPosition?>(const ReadingPosition(112, 1));
      await show(tester, q, at);
      final name = q.surah(112).name(QuranLang.tr);
      expect(find.text('$name · 1'), findsOneWidget);
      bundle.gate = Completer<void>();
      at.value = const ReadingPosition(113, 1);
      await tester.pump();
      at.value = const ReadingPosition(112, 1);
      await tester.pump();
      bundle.gate!.complete();
      await settle(tester);
      await settle(tester);
      expect(find.text('$name · 1'), findsOneWidget);
    });
  });
}

/// Lets the asset files be read, then draws.
Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 20)),
  );
  await tester.pump();
}

/// Two ayahs with the same first word, last word and count; one much longer.
class _Twins extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    if (!key.endsWith('s001.json')) return rootBundle.load(key);
    final middle = List.filled(20, 'ب');
    final long = List.filled(20, 'ب' * 24);
    return ByteData.sublistView(
      utf8.encode(
        jsonEncode({
          'ayahs': [
            {
              'a': 1,
              'w': ['قل', ...middle, 'احد'],
            },
            {
              'a': 2,
              'w': ['قل', ...long, 'احد'],
            },
          ],
        }),
      ),
    );
  }
}

class _Index extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    expect(key, 'audio/index.json');
    return ByteData.sublistView(
      utf8.encode('{"reciters":[{"id":"own","tr":"a","en":"b","clips":[]}]}'),
    );
  }
}

class _Counting extends QuranPlayer {
  _Counting() : super(AudioCatalog.empty);

  int ticks = 0;
  Duration? wait;

  @override
  Duration? tick() {
    ticks++;
    return wait;
  }
}

/// The files of surah 113 wait for [gate].
class _Slow extends CachingAssetBundle {
  Completer<void>? gate;

  @override
  Future<ByteData> load(String key) async {
    if (key.endsWith('s113.json')) await gate?.future;
    return rootBundle.load(key);
  }
}
