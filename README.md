# quran_sync

Reusable Quran building blocks (Flutter, Android + web):

- **Text**: Uthmani Arabic word by word (quran.com / Tanzil), meal in Turkish (Diyanet İşleri, quran.com id 77)
  and English (Saheeh International, id 20). `assets/quran/` — `surahs.json` + one `sNNN.json` per surah,
  loaded lazily by `QuranText`.
- **Recitations**: `AudioCatalog` reads a manifest (`index.json`) that lists reciters and audio *clips*
  (a clip = ayahs `from..to` of one surah, with word timings in ms). A clip plays from a bundled asset
  (`file`) or, on the web, from its online chapter `url` (same timeline, no re-cut).
  The app that uses the kit ships its own audio and manifest (see `tool/quran/build_audio.py`).
- **Player**: `QuranPlayer` plays a `Program` (list of `AyahRange`s), exposes `position`
  (surah, ayah, word) as a `ValueListenable`, and has **no timer of its own**: the host calls
  `tick()` and re-arms its one timer with the returned delay (or uses `QuranTicker`).
- **Widget**: `QuranReaderView` shows the current ayah in Arabic, the word being recited highlighted,
  and the meal below; long ayahs are paged so only the needed part is on screen.

Licences: Amiri Quran font — SIL OFL 1.1 (`assets/fonts/OFL-AmiriQuran.txt`). Text, meal and timings:
quran.com / Quran Foundation (non-commercial use with credit). Recitations: QuranicAudio / QDC.

## License
Code: [MIT](LICENSE). The bundled data keeps its own terms: Amiri Quran font (SIL OFL 1.1),
Quran text, meals and timings from quran.com / Quran Foundation (credit the source).
Used by the Kur'an-ı Kerim app (`quran-app`) and Prayer Times TV.
