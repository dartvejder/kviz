#!/usr/bin/env bash
# Instalira Kviz na emulator, pokrene ga, snimi ekran i sačuva logcat i snimke ekrana u out/.
set -x
mkdir -p out
adb install -r app/build/app/outputs/flutter-apk/app-release.apk
adb logcat -c
adb shell screenrecord --time-limit 170 /sdcard/snimak.mp4 &
REC=$!
# Google test uređaj: Kviz napravi nalog kao robot (ne vidi se na listama).
adb shell settings put system firebase.test.lab true
adb shell monkey -p rs.kviz.app -c android.intent.category.LAUNCHER 1
for i in 1 2 3 4 5 6; do
  sleep 10
  adb exec-out screencap -p > "out/ekran-$((i*10))s.png"
  adb shell pidof rs.kviz.app > /dev/null && echo "radi posle $((i*10)) s" || echo "NE RADI posle $((i*10)) s"
done
ui() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb shell cat /sdcard/ui.xml | grep -o '\(text\|content-desc\)="[^"]\+"[^>]*bounds="[^"]*"' | sed 's/ resource-id[^b]*//' | head -60; }
echo "=== UI posle pokretanja ==="; ui
# Prođi kroz ekrane: ako postoji uvod/prijava, pokušaj da dođeš do Top liste (koordinate se popravljaju po snimcima).
if [ -f .github/emulator-koraci.sh ]; then bash .github/emulator-koraci.sh; fi
sleep 5
adb exec-out screencap -p > out/ekran-kraj.png
echo "=== UI na kraju ==="; ui
kill $REC 2>/dev/null; sleep 3
adb pull /sdcard/snimak.mp4 out/snimak.mp4 || true
adb logcat -d > out/logcat.txt
grep -n -A90 "FATAL EXCEPTION" out/logcat.txt > out/pad.txt || echo "nema FATAL EXCEPTION" > out/pad.txt
cat out/pad.txt | head -80
exit 0
