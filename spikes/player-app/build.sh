#!/bin/sh
# Build the test app in a container: ./build.sh  ->  app/build/outputs/apk/debug/app-debug.apk
set -e
cd "$(dirname "$0")"
run() { docker run --rm --memory 4g --cpus 10 -v "$PWD":/src -v rsscast-gradle:/cache/gradle -v rsscast-m2:/root/.m2 rsscast-android-build:0.1 "$@"; }
[ -f spike.keystore ] || run keytool -genkeypair -keystore spike.keystore -storepass android -keypass android -alias spike -keyalg RSA -validity 3650 -dname CN=rsscast-spike
run gradle --no-daemon --console=plain "${@:-assembleDebug}"
