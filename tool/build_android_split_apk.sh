#!/usr/bin/env bash
set -euo pipefail

# Builds release split APKs for ARMv7 (armeabi-v7a) and ARMv8 (arm64-v8a).
# Sets ZANGETSU_NO_DISCORD=1 unless the proprietary Discord AAR is installed.
if [ ! -f "android/discord-sdk/discord_partner_sdk.aar" ]; then
  export ZANGETSU_NO_DISCORD=1
fi

flutter pub get
flutter build apk --release --split-per-abi --target-platform android-arm,android-arm64

echo "Built split APKs:"
ls -lh build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
