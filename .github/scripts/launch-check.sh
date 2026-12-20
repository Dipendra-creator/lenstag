#!/usr/bin/env bash
# Installs the APK on the running emulator, opens LensTag the way a player
# would, and fails if the app dies. Leaves a screenshot and the log in out/.
set -u
APK="$1"
OUT="${2:-out}"
PKG=com.lenstag.lenstag
mkdir -p "$OUT"
adb wait-for-device
adb shell getprop ro.build.version.sdk | tee "$OUT/sdk.txt"
adb shell getprop ro.product.cpu.abilist | tee "$OUT/abi.txt"
adb install -r "$APK" || { echo "::error::install failed"; exit 1; }
adb logcat -c
# Keep a live copy of the log too, in case the emulator goes away mid-check.
adb logcat -v time > "$OUT/logcat-live.txt" 2>/dev/null &
adb shell am start -W -n "$PKG/.MainActivity" | tee "$OUT/start.txt"
fail=0
# Every adb call below has a time limit: if the emulator itself dies (as a
# graphics driver crash can do) the check fails in minutes, not at the job
# timeout.
for i in 1 2 3 4 5 6; do
  sleep 5
  pid=$(timeout 20 adb shell pidof "$PKG" | tr -d '\r')
  echo "after $((i*5))s: pid=${pid:-none}"
  if [ -z "$pid" ]; then fail=1; break; fi
done
timeout 30 adb exec-out screencap -p > "$OUT/launch.png" || true
timeout 60 adb logcat -d -v time > "$OUT/logcat.txt" || cp "$OUT/logcat-live.txt" "$OUT/logcat.txt"
grep -nE "FATAL EXCEPTION|Fatal signal|AndroidRuntime|Abort message|DEBUG +: " "$OUT/logcat.txt" | head -80 > "$OUT/crash.txt" || true
if [ -s "$OUT/crash.txt" ]; then
  echo "::error::crash lines in logcat"
  cat "$OUT/crash.txt"
  grep -nA40 "FATAL EXCEPTION" "$OUT/logcat.txt" | head -80
  fail=1
fi
grep -nE "flutter|Flutter" "$OUT/logcat.txt" | tail -40
if [ "$fail" = 1 ]; then
  echo "--- last lines of the live log ---"
  tail -n 120 "$OUT/logcat-live.txt" 2>/dev/null || true
  echo "::error::LensTag did not stay open"
  exit 1
fi
echo "LensTag stayed open for 30 seconds"
