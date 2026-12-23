# CLAUDE.md

Two published Dart packages in one repository:

- `quran_sync` (root) — Flutter package: word-by-word Quran recitation following, player, readers, translations, search.
- `ogg_opus_mp4/` — pure Dart: repackages Ogg Opus as MP4 for exact seeking in Safari.

`example/` is the demo app; `meals/` is data tooling (`publish_to: none`).

## Commands

- Root: `flutter pub get`, `flutter analyze --fatal-infos`, `flutter test`, `dart format lib test`.
- `ogg_opus_mp4/`: `dart pub get`, `dart analyze --fatal-infos`, `dart test`.
- Before a release: `dart pub publish --dry-run` in the package folder must report no warnings.

CI (`.github/workflows/ci.yml`) runs exactly these for both packages and analyzes the example.

## Rules

- Lints: `flutter_lints` + analyzer strict modes (root); `lints/recommended` + `public_member_api_docs` (ogg_opus_mp4).
  A finding is fixed, not ignored; an `// ignore:` needs a reason on the line above.
- `lib/src/` is private; the public API is what `lib/quran_sync.dart` exports. Package imports only.
- Every behaviour change ships a test; every release a CHANGELOG entry.
- Dart tooling only — no Node scripts in this repo.

## Releasing

Bump the package's `pubspec.yaml` and `CHANGELOG.md`, merge to `main`, then push a tag
`quran_sync-v<version>`. (`ogg_opus_mp4` is hidden by the root `.pubignore` and is published from a copy outside the repo.) `publish.yml` runs CI and publishes through pub.dev's
automated publishing (switched on per package by the owner on pub.dev). Never publish from a machine.
