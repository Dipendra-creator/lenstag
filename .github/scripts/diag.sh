#!/usr/bin/env bash
set -u
mkdir -p out
PKG=com.lenstag.lenstag
adb install -r -g app/build/app/outputs/flutter-apk/app-release.apk
adb logcat -c
adb logcat -v time > out/logcat.txt &
adb shell am start -W -n $PKG/.MainActivity
for i in $(seq 1 160); do
  sleep 5
  grep -q "DIAG END" out/logcat.txt && break
  timeout 10 adb shell pidof $PKG >/dev/null || { echo "app gone after $((i*5))s"; break; }
done
grep "DIAG" out/logcat.txt | sed 's/.*DIAG/DIAG/'
grep -E "FATAL|has died|OutOfMemory|ImageProxy|maxImages|CameraX|Camera2Camera" out/logcat.txt | tail -60
