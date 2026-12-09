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

## Before 1.0
Done 2026-12-09 (0.2.0):
1. ~~Name~~: `quran_kit` (taken on pub.dev) is now `quran_sync` everywhere.
2. ~~Readers out of the box~~: `QuranCom.reciters()`, 12 quran.com recitations with word
   timings, cleaned; gaps filled for 5 readers (`assets/qurancom/`, from
   `prayer-times-tv/tool/quran/build_qurancom_fixes.py`).
3. ~~Example app~~: `example/`.
4. ~~API docs~~: every public member documented; README with a quick start.
5. ~~More translations~~: `QuranTranslations` + `QuranText.translation`.
6. ~~Search, and page / juz / hizb lookups~~: `QuranSearch`, `QuranDivisions`.
7. ~~Theming~~: `QuranReaderStyle.highlight`, `highlightPill` (beside the colours, fonts and
   sizes it had).
8. ~~Publish checks~~: `flutter pub publish --dry-run`: 0 warnings, 1 MB.

Still open:
- A GIF of the highlight for the README (record the example app).
- Basmala in quran.com recordings: ayah 1 starts at 0 ms; the recited basmala is not
  marked (no reliable pause found, 2026-12-09).
- Owner: remove `publish_to: 'none'` and run `flutter pub publish` (needs a pub.dev login).

## Not planned
- A printed-mushaf page view: `qcf_quran` / `qcf_quran_plus` do it well.
- Recitation checking with the microphone: `recite_quran` and `quran_library` do it.
