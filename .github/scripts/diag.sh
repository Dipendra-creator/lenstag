#!/usr/bin/env bash
set -u
mkdir -p out
PKG=com.lenstag.lenstag
adb root; sleep 3; adb wait-for-device
adb install -r -g app/build/app/outputs/flutter-apk/app-release.apk
adb logcat -c
adb logcat -v time > out/logcat.txt &
adb shell am start -W -n $PKG/.MainActivity
shot() { timeout 30 adb exec-out screencap -p > out/$1.png; }
seen() { for i in $(seq 1 $2); do grep -q "DIAG $1" out/logcat.txt && return 0; sleep 2; done; echo "never saw: $1"; }
seen "photos done" 60
seen "back open" 60; sleep 8; shot back
seen "turn it" 90
adb shell settings put system accelerometer_rotation 0; adb shell settings put system user_rotation 3; sleep 6; shot back-turned
adb shell settings put system user_rotation 1; sleep 4; shot back-again
seen "round start" 90; sleep 60
echo "== killing the camera service"; adb shell 'pkill cameraserver || killall cameraserver'; sleep 25; shot after-kill
echo "== leaving the app and coming back"; adb shell input keyevent HOME; sleep 6; adb shell am start -n $PKG/.MainActivity; sleep 12; shot after-home
for i in $(seq 1 120); do
  grep -q "DIAG END" out/logcat.txt && break
  timeout 10 adb shell pidof $PKG >/dev/null || { echo "app gone"; break; }
  sleep 5
done
grep -E "DIAG|LensTagCamera" out/logcat.txt | sed -E 's/^[0-9-]+ //; s/\( *[0-9]+\)//' | cut -c1-330
grep -E "FATAL|has died|OutOfMemory|AndroidRuntime" out/logcat.txt | grep -v gms | tail -40
true
