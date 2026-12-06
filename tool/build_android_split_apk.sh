#!/usr/bin/env bash
set -euo pipefail

# Builds release split APKs for ARMv7 (armeabi-v7a) and ARM64 (arm64-v8a),
# or a single target platform when passed as $1 (e.g. android-arm64).
TARGET_PLATFORM="${1:-android-arm,android-arm64}"

# Sets ZANGETSU_NO_DISCORD=1 unless the proprietary Discord AAR is installed.
if [ ! -f "android/discord-sdk/discord_partner_sdk.aar" ]; then
  export ZANGETSU_NO_DISCORD=1
fi

# Prevent stale dev_dependency plugin entries (e.g. integration_test) from
# breaking release compilation when GeneratedPluginRegistrant.java was cached.
rm -f android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java

# Cap Gradle/Kotlin memory on CI runners to avoid OOM kills.
if [ "${CI:-false}" = "true" ] && [ -f "android/gradle.properties" ]; then
  sed -i 's/-Xmx8G -XX:MaxMetaspaceSize=4G/-Xmx3G -XX:MaxMetaspaceSize=1G/' android/gradle.properties
  sed -i 's/org.gradle.daemon=true/org.gradle.daemon=false/' android/gradle.properties
  if ! grep -q '^org\.gradle\.workers\.max=' android/gradle.properties; then
    echo "org.gradle.workers.max=2" >> android/gradle.properties
  fi
  if ! grep -q '^kotlin\.daemon\.jvm\.options=' android/gradle.properties; then
    echo "kotlin.daemon.jvm.options=-Xmx1536m" >> android/gradle.properties
  fi
fi

flutter pub get
flutter build apk \
  --release \
  --split-per-abi \
  --target-platform "$TARGET_PLATFORM"

echo "Built split APK(s):"
APK_DIR="build/app/outputs/flutter-apk"
if [[ "$TARGET_PLATFORM" == *"android-arm64"* ]]; then
  ls -lh "$APK_DIR/app-arm64-v8a-release.apk"
fi
if [[ "$TARGET_PLATFORM" == *"android-arm,"* || "$TARGET_PLATFORM" == "android-arm" ]]; then
  ls -lh "$APK_DIR/app-armeabi-v7a-release.apk"
fi
