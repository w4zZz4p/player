# Rezka – Flutter Android client

An Android app built on a Dart port of the Python library
[SuperZombi/HdRezkaApi](https://github.com/SuperZombi/HdRezkaApi).

## Build (Docker)

```bash
./build.sh
```

The APK is written to `app/dist/rezka.apk` (arm + arm64, release build signed with the debug key, for sideloading).
The build runs `flutter analyze`, the unit tests in `app/test/`, and then `flutter build apk` inside
`ghcr.io/cirruslabs/flutter` (amd64). Gradle and pub caches persist in the Docker volumes
`rezka-gradle-cache` and `rezka-pub-cache`.

> On Apple Silicon the amd64 toolchain runs under emulation, so the first build is slow.
> Give the Docker VM about 6 GB of RAM (Colima: `colima start --cpu 4 --memory 6`); with 2 GB the Gradle build gets killed.

## What was ported

| Python (`HdRezkaApi`)            | Dart (`app/lib/api/`)                         |
|----------------------------------|-----------------------------------------------|
| `HdRezkaApi(url)`                | `HdRezkaApi.load(client, url)` / `session.get(url)` |
| `id, name, names, origName(s), description, thumbnail, thumbnailHQ, releaseYear, type, category, rating` | same-named fields |
| `translators`, `translators_names`, `sort_translators` (priority / non-priority) | `translators`, `translatorsNames`, `sortTranslators` |
| `otherParts`                     | `otherParts`                                  |
| `seriesInfo`, `episodesInfo`, `getEpisodes` | `seriesInfo`, `episodesInfo`, `getEpisodes`, plus `seriesInfoFor(translatorId)` (one request) |
| `getStream(season, episode, translation)` | `getStream(season:, episode:, translation:)` |
| `getSeasonStreams(...)` generator | `getSeasonStreams(...)` `Stream<(episode, stream)>` |
| `clearTrash` (stream de-obfuscation) | `HdRezkaApi.clearTrash`                    |
| `HdRezkaStream`, `HdRezkaStreamSubtitles` | `RezkaStream`, `RezkaStreamSubtitles` (callable like in Python) |
| `HdRezkaRating`, `TVSeries/Movie`, `Film/Series/Cartoon/Anime` | `RezkaRating`, `RezkaFormat`, `RezkaCategory` |
| `HdRezkaSearch` fast + advanced (paged) | `fastSearch`, `searchPage`, `advancedSearch` |
| `HdRezkaSession` (origin, cookies, login, `make_cookies`) | `HdRezkaSession` |
| errors (`LoginRequiredError`, `CaptchaError`, …) | same names in `models.dart` |

Added for the app: category browsing (`browse('/films/', page)`), the info table, and detection of
today's protection pages (Anubis / Cloudflare check → `CaptchaError`, "Вход на HDrezka" → `LoginRequiredError`).

## App features

- Browse New / Films / Series / Cartoons / Anime (infinite scroll), and a watch history
- Search: live suggestions and full paged search
- Details: poster, rating, info, description, other parts, translations ordered by priority
- Series: seasons and episodes per translation, "continue watching", copy a whole season as an M3U playlist
- Player: quality switch, subtitles (VTT), previous / next episode, auto-next, resume position,
  open in an external player (VLC, MX…), copy the direct link
- Settings: mirror URL, login / account cookies, preferred quality, translator priorities
- Android TV: every card, button and field is reachable with the remote's D-pad (white focus ring);
  in the player, Left/Right seek while the controls are hidden and move between buttons while they are shown

### Mirrors, browser checks and login

Most HdRezka mirrors now show a browser check page (Anubis / Cloudflare) for HTML pages, and some
only work for logged-in users. The AJAX endpoints (quick search, episodes, streams) are open.
When a page is blocked, the app shows **Open in browser**. That opens the site in an in-app WebView,
where it loads like in any browser (and you can log in). Tap **DONE**, and the app reuses that
browser session's cookies, User-Agent and mirror address.

## Updates

The app checks the rolling `latest` GitHub release at startup (and from Settings → Updates).
When that release was built from a different commit, it offers to download the APK and open
Android's installer. CI writes the commit (`GIT_SHA`) and run number (`versionCode`) into each build.

Android only installs an update when it is signed with the same key as the installed app, so CI
signs with a fixed key from repository secrets:

```bash
keytool -genkeypair -keystore release.jks -alias rezka -keyalg RSA -keysize 2048 -validity 10000
base64 -w0 release.jks   # macOS: base64 -i release.jks
```

Add the secrets `RELEASE_KEYSTORE_B64` (the base64 text), `RELEASE_KEYSTORE_PASSWORD` and optionally
`RELEASE_KEY_ALIAS` (default `rezka`) under *Settings → Secrets and variables → Actions*. Without them
CI falls back to a random debug key, and updates can't install over the old app. Builds before this
change were signed with such a key, so uninstall the old app once before installing a build with the new key.
Locally, put the same values in `app/android/key.properties` (`storeFile`, `storePassword`, `keyPassword`, `keyAlias`).
