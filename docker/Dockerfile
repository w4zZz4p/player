# Flutter + Android SDK toolchain for building the APK.
# amd64 image: Android's aapt2 / Flutter's gen_snapshot ship as x86_64 Linux
# binaries only, so on Apple Silicon this runs under emulation (build.sh passes
# --platform linux/amd64).
FROM ghcr.io/cirruslabs/flutter:3.44.0

ENV PUB_CACHE=/cache/pub \
    GRADLE_USER_HOME=/cache/gradle \
    FLUTTER_SUPPRESS_ANALYTICS=true \
    CI=true

RUN flutter config --no-analytics >/dev/null 2>&1 || true \
 && git config --global --add safe.directory '*'

WORKDIR /app
CMD ["bash", "/app/tool/docker_build.sh"]
