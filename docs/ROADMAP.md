# Roadmap: before publishing to pub.dev

Goal: the Flutter package for **following a recitation word by word**. Compared on
2026-12-09 with the main Quran packages on pub.dev (`quran`, `quran_library`,
`qcf_quran_plus`, `qcf_quran`, `quran_data_kit`, `quran_flutter`, `flutter_quran`,
`recite_quran`, `alfurqan`, `quran_with_tafsir`, `al_quran`, `quran_controller`).

## Where we stand
- **Ours alone**: word highlighting driven by the recitation itself (real per-word timings
  and a player that knows the word being recited). `qcf_quran_plus` and `quran_data_kit`
  can highlight a word, but the app must tell them which one; `quran_library` highlights
  whole ayahs during playback and plays single words on tap.
- **Also ours**: a player with speed and ranges and no timer of its own (testable), long
  ayahs split into pages (car screens), light dependencies (audio only).
- **Behind**: no example or API docs, two translations, no search or page / juz / hizb data,
  recitations only through our own `index.json`.

## Before 1.0 (in order)
1. ~~**Name**~~: done 2026-12-09, `quran_kit` (taken on pub.dev) became `quran_sync`
   everywhere (package, main file, imports in quran-app and Prayer Times TV, folder, CI).
2. **Readers out of the box**: a `QuranComRecitations` source for quran.com's 14 complete
   chapter recitations with word timings (fill the timing gaps as `tool/quran/patch_qdc.py`
   does), beside the current `index.json` catalog.
3. **Example app** (`example/`): pick a reader and a surah, play, see the words follow.
4. **API docs**: dartdoc on every public type; README with a GIF and a 10-line quick start.
5. **More translations**: the quran.com translations, downloaded on demand (the bundle keeps
   Turkish and English).
6. **Search, and page / juz / hizb lookups.**
7. **Theming**: highlight colour, fonts and sizes through one style object.
8. **Publish checks**: `dart pub publish --dry-run` clean, 160/160 pub points, the
   licences stated (code MIT; text and timings from quran.com with credit; Amiri Quran OFL).

## Not planned
- A printed-mushaf page view: `qcf_quran` / `qcf_quran_plus` do it well.
- Recitation checking with the microphone: `recite_quran` and `quran_library` do it.
