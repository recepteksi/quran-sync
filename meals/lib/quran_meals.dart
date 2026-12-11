/// The Turkish (Diyanet) and English (Saheeh International) meals, bundled for
/// offline reading. Pass [quranMeals] to `QuranText.load(meals: quranMeals)`.
///
/// This package is not published on pub.dev: the translations are copyrighted
/// and are used by the owner's apps only. Other apps can show any quran.com
/// translation online (`QuranText.translation`).
library;

/// Where the meal files are: `sNNN.json` = `{"tr": [...], "en": [...]}`, one
/// entry per ayah.
const String quranMeals = 'packages/quran_meals/assets/meals';
