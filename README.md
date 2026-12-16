# quran_sync

[![pub package](https://img.shields.io/pub/v/quran_sync.svg)](https://pub.dev/packages/quran_sync)
[![likes](https://img.shields.io/pub/likes/quran_sync)](https://pub.dev/packages/quran_sync/score)
[![pub points](https://img.shields.io/pub/points/quran_sync)](https://pub.dev/packages/quran_sync/score)
[![license: MIT](https://img.shields.io/badge/license-MIT-purple.svg)](LICENSE)
[![platforms](https://img.shields.io/badge/platforms-android%20%7C%20ios%20%7C%20linux%20%7C%20macos%20%7C%20web%20%7C%20windows-blue.svg)](#installing)

**Follow a Quran recitation word by word.** The Uthmani text with the word being recited
highlighted, a player that knows which word that is, and readers that work out of the box.

Other Quran packages show the text, or play audio, or highlight a word you tell them to.
quran_sync connects the two: real per-word timings drive the highlight while the reciter reads.

- **Readers out of the box**: 12 complete quran.com recitations with word timings
  (Alafasy, Husary, Abdul Basit, Minshawi, Sudais, Shuraym, Shatri, Dossary …), or your own
  recordings through an `index.json` catalog.
- **Player**: speed 0.5×–2×, ayah / range / whole-queue repeat with a pause to recite back,
  bundled → downloaded → streamed sources, a stand-in reader for parts one has not recorded.
  It owns **no timer**: you call `tick()` (or wrap the view in `QuranTicker`), so it is easy
  to test and to drive from one app-wide timer.
- **Reader view**: the ayah in Arabic with the word being recited on a soft pill, the meal
  below; long ayahs split into pages that fit any box (a car screen, a phone, a TV).
- **Text**: all 6236 ayahs bundled (Uthmani, word by word, from the Tanzil Project);
  **every quran.com translation** on demand, or your own translation files offline.
- **Search** in the Arabic (vowel marks ignored) and the meals (case and accents ignored).
- **Juz, hizb, rub and page** lookups, sajdah ayahs.
- Light: just_audio, audio_session, just_audio_media_kit and http. Android, iOS, macOS,
  Windows, Linux and the web.

## Installing
```sh
flutter pub add quran_sync
```
Per platform:
- **Android**: streaming needs `<uses-permission android:name="android.permission.INTERNET"/>`
  in `AndroidManifest.xml` (present in debug builds only by default).
- **iOS**: to keep reciting with the screen locked, add `audio` to `UIBackgroundModes` in
  `Info.plist`.
- **macOS**: allow outgoing connections (`com.apple.security.network.client`) in both
  entitlements files.
- **Windows / Linux**: add the native audio libraries to your app:
  ```sh
  flutter pub add media_kit_libs_windows_audio media_kit_libs_linux
  ```
  (Linux also needs `libmpv`: `sudo apt install libmpv-dev`.)
- **Web**: nothing to add; audio streams from quran.com.

Then call `initQuranSync()` once in `main` (below).

## Quick start
```dart
import 'package:quran_sync/quran_sync.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  initQuranSync(); // audio backends for every platform
  runApp(const MyApp());
}

// Somewhere in your state:
final text = await QuranText.load();
final player = QuranPlayer(AudioCatalog.empty.withReciters(QuranCom.reciters()));
await player.play([AyahRange(36, 1, 83)], reciterId: 'qurancom_7'); // Yasin, Alafasy

// In build():
QuranTicker(
  player: player,
  child: QuranReaderView(text: text, position: player.position, lang: QuranLang.en),
);
```
A full app is in [`example/`](example/lib/main.dart).

## More
```dart
// A translation under the Arabic, from quran.com (20 = Saheeh International,
// 131 = The Clear Quran); QuranTranslations().list() gives them all:
text.translation = (id: 20, source: QuranTranslations());

// Or your own translation files, bundled in your app for offline use
// (one sNNN.json per surah: {"tr": [...], "en": [...]}, one entry per ayah):
final withMeals = await QuranText.load(meals: 'assets/my_meals');

// Search:
final hits = await QuranSearch(text).search('الرحمن علم القرآن'); // [55:1 …]

// Divisions:
final d = await QuranDivisions.load();
d.juzOf(2, 142);   // 2
d.pageStart(604);  // (surah: 112, ayah: 1)

// Look:
const QuranReaderStyle(highlight: Colors.teal, highlightPill: false, arabicScale: 1.2, mealScale: 1.5);

// Offline: fetch all timings, then download the files your way.
final r = catalog.reciter('qurancom_7') as QuranComReciter;
await r.prepareAll();
for (final clip in r.downloads) { /* clip.url, clip.bytes */ }
player.localFile = (reciter, clip) => /* path of the downloaded file, or null */;
```

### Your own recordings
List them in an `index.json` (reciters → clips; a clip is ayahs `from..to` of one surah with
word timings in ms) and load it with `AudioCatalog.load('assets/quran_audio')`. A clip plays
from a bundled asset (`file`), a downloaded file, or its online `url`. The tools that build
such catalogs (forced alignment of any recording to the text, Meta's MMS model) live in the
Prayer Times TV project (`tool/quran/`).

## Data and licences
- Code: [MIT](LICENSE).
- Quran text: the **Tanzil Quran Text** (Uthmani), © Tanzil Project, CC BY 3.0, shipped
  verbatim. Its terms ask you to name the source and link to [tanzil.net](https://tanzil.net)
  in your app; the full notice is in `assets/quran/TANZIL-LICENSE.txt`.
- Translations and word timings: [quran.com](https://quran.com) / Quran Foundation, fetched
  at run time (none is bundled); please credit them and the translators in your app.
- Recitations stream from quran.com's CDN; the rights stay with the readers and publishers.
- Amiri Quran font: SIL Open Font License 1.1 (`assets/fonts/OFL-AmiriQuran.txt`).

Used by the Kur'an-i Kerim app and Prayer Times TV. Issues and pull requests welcome.
