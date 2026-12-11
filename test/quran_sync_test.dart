import 'dart:io';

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
          () => Future.delayed(const Duration(milliseconds: 20)),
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
        () => Future.delayed(const Duration(milliseconds: 20)),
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
}
