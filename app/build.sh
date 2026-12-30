#!/usr/bin/env bash
# Runs Gradle in a container: ./build.sh  tests the app and builds a debug APK, in
# build/outputs/apk/debug/. Any arguments replace those tasks.
set -euo pipefail
cd "$(dirname "$0")"
docker build -q -t rsscast-android-build:local - < Dockerfile >/dev/null
[ $# -gt 0 ] || set -- testDebugUnitTest assembleDebug
# The limit protects whatever else shares Docker on the Mac. The signing settings are passed on
# only if they're set (README, "Releases").
exec docker run --rm --memory "${MEMORY:-3g}" --memory-swap "${MEMORY:-3g}" -v "$PWD":/src -v "${GRADLE_CACHE:-rsscast-gradle}":/cache/gradle \
  -e RSSCAST_VERSION -e RSSCAST_KEYSTORE -e RSSCAST_KEYSTORE_PASSWORD -e RSSCAST_KEY_ALIAS -e RSSCAST_KEY_PASSWORD \
  rsscast-android-build:local gradle --no-daemon --console=plain "$@"
