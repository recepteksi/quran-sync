# quran_meals (not published)

The Turkish (Diyanet İşleri Başkanlığı) and English (Saheeh International) meals that the
Kur'an-ı Kerim app and Prayer Times TV show offline. The translations are copyrighted, so they
are kept out of the published `quran_sync` package; the two apps use this folder by path:

```yaml
dependencies:
  quran_meals:
    path: ../quran_sync/meals
```

```dart
final text = await QuranText.load(meals: quranMeals);
```
