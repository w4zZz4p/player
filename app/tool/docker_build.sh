#!/usr/bin/env bash
# Runs inside the container (see ../build.sh).
set -euo pipefail
cd /app
flutter --version
flutter pub get
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm,android-arm64 "$@"
mkdir -p /app/dist
cp build/app/outputs/flutter-apk/app-release.apk /app/dist/rezka.apk
ls -lh /app/dist/rezka.apk
