@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:quran_sync/src/qurancom.dart';

void main() {
  // A browser counts bits in 32: "no end" was written as 1 << 40, which is 0
  // there, and the last ayah of every surah lost its words (2026-12-23).
  test('the last ayah keeps its words in a browser too', () {
    final t = QuranComReciter.cleanTimings([
      for (var a = 1; a <= 3; a++)
        {
          'verse_key': '112:$a',
          'timestamp_from': a * 1000,
          'timestamp_to': a * 1000 + 1000,
          'segments': [
            [1, a * 1000, a * 1000 + 900],
          ],
        },
    ]);
    expect(t[2]!.words, [1, 2000, 2900]);
    expect(t[3]!.words, [1, 3000, 3900]);
  });
}
