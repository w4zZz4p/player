#!/usr/bin/env bash
# Build the Android APK inside Docker. Output: app/dist/rezka.apk
set -euo pipefail
cd "$(dirname "$0")"
IMAGE=rezka-flutter-builder

docker build --platform linux/amd64 -t "$IMAGE" docker/

# Named volumes cache Gradle, pub and the Android NDK between builds.
docker run --rm --platform linux/amd64 \
  -v "$PWD/app:/app" \
  -v rezka-gradle-cache:/cache/gradle \
  -v rezka-pub-cache:/cache/pub \
  -v rezka-android-ndk:/opt/android-sdk-linux/ndk \
  "$IMAGE" bash /app/tool/docker_build.sh "$@"
