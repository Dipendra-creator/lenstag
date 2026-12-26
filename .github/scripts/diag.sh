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

echo "--- lines per second kinds around the stop"
grep -vE "DIAG|CXCP" out/logcat.txt | grep -iE "camera|imagereader|bufferqueue|gralloc|outofmemory|zone-error|flutter|soundpool|audio|lowmemory|trim|binder|fence|GC freed" | cut -c7-15,20- | sed -E 's/\( *[0-9]+\)//; s/[0-9a-f]{5,}/N/g; s/[0-9]+/n/g' | sort | uniq -c | sort -rn | head -60 | cut -c1-240
echo "--- error lines"
grep -E " [EF]/" out/logcat.txt | grep -vE "CXCP" | cut -c7-240 | head -80
