# CLAUDE.md

## Git

- Always commit and push directly to `main`. Don't create feature branches or pull requests
  unless asked.
- Every push to `main` triggers CI (`.github/workflows/build-apk.yml`), which builds the APK and
  publishes it to the rolling `latest` release that the app's updater installs from. Run
  `flutter analyze` and `flutter test` in `app/` before pushing.
