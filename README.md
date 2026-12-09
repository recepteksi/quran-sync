# quran_sync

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
- **Text**: all 6236 ayahs bundled (Uthmani, word by word) with the Turkish (Diyanet) and
  English (Saheeh International) meals; **every quran.com translation** on demand.
- **Search** in the Arabic (vowel marks ignored) and the meals (case and accents ignored).
- **Juz, hizb, rub and page** lookups, sajdah ayahs.
- Light: depends on just_audio, audio_session and http only. Android, iOS, macOS, Windows,
  Linux, web.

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
// Any quran.com translation in place of the bundled meal (131 = The Clear Quran):
text.translation = (id: 131, source: QuranTranslations());

// Search:
final hits = await QuranSearch(text).search('الرحمن علم القرآن'); // [55:1 …]

// Divisions:
final d = await QuranDivisions.load();
d.juzOf(2, 142);   // 2
d.pageStart(604);  // (surah: 112, ayah: 1)

// Look:
const QuranReaderStyle(highlight: Colors.teal, highlightPill: false, arabicScale: 1.2);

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
- Quran text, meals, translations and quran.com timings: quran.com / Quran Foundation
  (Uthmani text from Tanzil); please credit them in your app.
- Recitations stream from quran.com's CDN; the rights stay with the readers and publishers.
- Amiri Quran font: SIL Open Font License 1.1 (`assets/fonts/OFL-AmiriQuran.txt`).

Used by the Kur'an-i Kerim app and Prayer Times TV. Issues and pull requests welcome.
