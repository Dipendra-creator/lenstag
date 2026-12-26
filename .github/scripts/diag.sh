set -u
mkdir -p out
PKG=com.lenstag.lenstag
adb root; sleep 3; adb wait-for-device
adb install -r -g app/build/app/outputs/flutter-apk/app-release.apk
adb logcat -c
adb logcat -v time > out/logcat.txt &
grab() { adb shell log -t DIAGSHOT "$1"; timeout 30 adb exec-out screencap -p > out/$1.png; timeout 20 adb exec-out cat /data/data/$PKG/files/look.jpg > out/$1-look.jpg; }
adb shell am start -W -n $PKG/.MainActivity
sleep 20
adb shell settings put system accelerometer_rotation 0
for r in 1 3 1; do adb shell settings put system user_rotation $r; sleep 7; adb shell dumpsys display | grep -m1 -oE "mCurrentOrientation=[0-9]" ; grab "turn-$r-$RANDOM"; done
adb shell settings put system accelerometer_rotation 1
M=$(find $ANDROID_HOME/emulator -name Walk_to_image_room | head -1); echo "macro $M"
adb emu rotate; sleep 5; grab rotated1
adb emu virtualscene-image table /tmp/person.png
adb emu virtualscene-image wall /tmp/person.png
echo "== walk"; adb emu automation play "$M"
for i in $(seq 1 16); do sleep 2; grab walk$i; done
adb emu rotate; sleep 5; grab rot2; adb emu rotate; sleep 5; grab rot3
grep -E "DIAG|LensTagCamera" out/logcat.txt | sed -E 's/^[0-9-]+ //; s/\( *[0-9]+\)//' | cut -c1-330
true
