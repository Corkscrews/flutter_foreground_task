#!/usr/bin/env bash
set -euo pipefail

BOOT_TIMEOUT=180
POLL_INTERVAL=2
PACKAGE="com.pravera.flutter_foreground_task_example"

echo "==> Starting Android emulator (headless)…"
emulator -avd test_avd \
    -no-window \
    -no-audio \
    -no-boot-anim \
    -gpu swiftshader_indirect \
    -no-snapshot \
    -wipe-data &
EMULATOR_PID=$!

cleanup() {
    echo "==> Shutting down emulator (pid ${EMULATOR_PID})…"
    kill "${EMULATOR_PID}" 2>/dev/null || true
    wait "${EMULATOR_PID}" 2>/dev/null || true
    return 0
}
trap cleanup EXIT

echo "==> Waiting for device…"
adb wait-for-device

echo "==> Waiting for boot_completed (timeout ${BOOT_TIMEOUT}s)…"
elapsed=0
while true; do
    boot_flag=$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || echo "")
    if [[ "$boot_flag" = "1" ]]; then
        echo "    Boot completed after ~${elapsed}s."
        break
    fi
    if [[ "$elapsed" -ge "$BOOT_TIMEOUT" ]]; then
        echo "ERROR: Emulator did not finish booting within ${BOOT_TIMEOUT}s." >&2
        exit 1
    fi
    sleep "$POLL_INTERVAL"
    elapsed=$((elapsed + POLL_INTERVAL))
done

adb shell input keyevent 82  # dismiss lock-screen

echo "==> Resolving Flutter dependencies…"
cd /app
flutter pub get
cd /app/example
flutter pub get

echo "==> Running connectedAndroidTest…"
cd /app/example/android
./gradlew :app:connectedAndroidTest --stacktrace

echo "==> Integration tests finished successfully."
