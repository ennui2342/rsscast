# Android build tools, so nothing is installed on the Mac. Runs natively on arm64; only
# aapt2 (which Google ships for x86-64 Linux alone) goes through Docker's emulation.
FROM debian:bookworm-slim
RUN dpkg --add-architecture amd64 && apt-get update && apt-get install -y --no-install-recommends \
    openjdk-17-jdk-headless unzip curl ca-certificates libc6:amd64 libstdc++6:amd64 zlib1g:amd64 && rm -rf /var/lib/apt/lists/*
ENV ANDROID_HOME=/opt/android GRADLE_USER_HOME=/cache/gradle
RUN mkdir -p $ANDROID_HOME/cmdline-tools && curl -fsSL -o /tmp/t.zip https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip \
 && unzip -q /tmp/t.zip -d $ANDROID_HOME/cmdline-tools && mv $ANDROID_HOME/cmdline-tools/cmdline-tools $ANDROID_HOME/cmdline-tools/latest && rm /tmp/t.zip
RUN yes | $ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager --licenses >/dev/null && $ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager "platform-tools" "platforms;android-35" "build-tools;34.0.0" >/dev/null
RUN curl -fsSL -o /tmp/g.zip https://services.gradle.org/distributions/gradle-8.9-bin.zip && unzip -q /tmp/g.zip -d /opt && rm /tmp/g.zip
ENV PATH=/opt/gradle-8.9/bin:$ANDROID_HOME/build-tools/34.0.0:$PATH
# The debug key lives with the cache, so that a new debug build can update an installed one.
ENV ANDROID_USER_HOME=/cache/gradle/android
WORKDIR /src
