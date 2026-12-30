## 0.4.2
- **The highlight goes from word to word without a gap**: in a breath between two words, and after
  the last one, the word just recited stays lit. It used to go out, and an ayah read in several
  pages (large text) jumped back to its first page each time. `AyahTiming.wordAt` is 0 only before
  the first word.

## 0.4.1
- An answer from quran.com that is not what was asked for (the service changed or is down) no longer
  stops the ayah or the reading: the app's own meal is shown, the text goes on without sound.
- Browsers: the last ayah of a quran.com recitation lights its words too.
- A translation chosen while a surah loads is the one shown; an ayah left before it was loaded no
  longer empties the screen.
- Browsers: after a refused start the touch really starts the sound (the sign went away, nothing was
  heard).
- A repeat's silence ends with ▶, a new range or a new reading; the text used to stand still while
  the sound was heard.
- After a refused sound and a visit to another app, later ranges are heard again.
- An empty queue ends the reading; closing the player while a file is fetched is no error, and
  `loading` is about the file now wanted.
- No error is hidden: what could not be fetched or closed is written to the log.
- Every line is run by tests, checked on every push.

## 0.4.0
- **A long meal is never cut off or tiny**: an ayah that does not fit at a readable size is read in
  pages, and its meal turns with the Arabic (cut at pause marks and punctuation). The meal is
  measured exactly as it is drawn (the app's font and letter spacing, bold text), and the system
  text scale no longer pushes it out of its box; `textScale` sizes it.
- `QuranReaderStyle(mealScale:)`: the meal's own size, beside `arabicScale`.
- `QuranReaderStyle(headerAtBottom:)`: the surah line under the text.
- `QuranReaderView(caption:)`: a short muted text in that line (the reciter);
  `QuranReaderView(page:)`: tells the host which page of the ayah is shown.
- `partBox` is now one box behind the Arabic and its meal together.
- Short ayahs are drawn larger, so the text uses the space it has.

## 0.3.3
- Braces on every `if` body (pub.dev static analysis: no lint notes left); `analysis_options.yaml`
  keeps that rule on.

## 0.3.2
- `QuranReaderStyle(partBox:)`: a see-through box behind each part of the reader on its own (the
  surah name, its Arabic name, the Arabic, the meal), hugging the text, so a photo behind the
  reader shows between them; the Arabic keeps room inside its box for the marks above the line
  and the highlight, at every size. Off by default; nothing changes without it.

## 0.3.1
- Interruptions handled like a music app: a phone call or another app's short sound pauses the
  recitation and it goes on when that ends (also when the next range starts during the call);
  another app taking the sound for good, or headphones unplugged, pause it until ▶; a navigation
  prompt only lowers the volume (by the system). `QuranPlayer(interruptions:, becomingNoisy:)`
  for tests.
- `initQuranSync` sets the audio session to music on Android too (it was iOS only).

## 0.3.0
First release on pub.dev.

- **Breaking**: no translation is bundled any more (the Turkish and English meals are
  copyrighted). Show any quran.com translation with `QuranText.translation`, or pass your own
  files: `QuranText.load(meals: 'assets/my_meals')`.
- **Breaking**: `QuranText.load` takes named arguments (`bundle:`, `meals:`).
- **Breaking**: Windows and Linux apps add the native audio libraries themselves
  (`media_kit_libs_windows_audio`, `media_kit_libs_linux`), so the package supports every
  platform on pub.dev. See *Installing* in the README.
- `QuranCom.reciters(except:)`: leave out readers an app hosts itself.
- The Tanzil Project's licence notice ships with the text (`assets/quran/TANZIL-LICENSE.txt`).
- The example shows Saheeh International from quran.com and runs on every platform.

## 0.2.0
- Readers out of the box: 12 quran.com chapter recitations with word timings
  (`QuranCom.reciters()`), timings cleaned and, for five readers, their gaps filled.
- Every quran.com translation on demand (`QuranTranslations`, `QuranText.translation`).
- Search in the Arabic and the meals (`QuranSearch`).
- Juz, hizb, rub and page lookups, sajdah ayahs (`QuranDivisions`).
- `QuranReaderStyle.highlight` and `highlightPill`.
- `AudioCatalog.withReciters`, `Reciter.prepare`.
- Example app.
- Renamed from `quran_kit`.

## 0.1.0
- Text, Turkish and English meals, the player and the reader view (used by Prayer Times TV
  and the Kur'an-i Kerim app).
