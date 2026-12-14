#!/usr/bin/env bash
# Build the Android APK inside Docker. Output: app/dist/rezka.apk
set -euo pipefail
cd "$(dirname "$0")"
IMAGE=rezka-flutter-builder

docker build --platform linux/amd64 -t "$IMAGE" docker/

# Named volumes cache Gradle, pub and the Android NDK between builds.
# With REZKA_CACHE_DIR set (CI), Gradle and pub use folders there instead,
# so the workflow can keep them between runs with actions/cache.
if [[ -n "${REZKA_CACHE_DIR:-}" ]]; then
  mkdir -p "$REZKA_CACHE_DIR/gradle" "$REZKA_CACHE_DIR/pub"
  GRADLE_CACHE="$REZKA_CACHE_DIR/gradle"
  PUB_CACHE_DIR="$REZKA_CACHE_DIR/pub"
else
  GRADLE_CACHE=rezka-gradle-cache
  PUB_CACHE_DIR=rezka-pub-cache
fi

docker run --rm --platform linux/amd64 \
  -v "$PWD/app:/app" \
  -v "$GRADLE_CACHE:/cache/gradle" \
  -v "$PUB_CACHE_DIR:/cache/pub" \
  -v rezka-android-ndk:/opt/android-sdk-linux/ndk \
  "$IMAGE" bash /app/tool/docker_build.sh "$@"
