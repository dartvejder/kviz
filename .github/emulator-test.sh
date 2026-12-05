#!/usr/bin/env bash
# Instalira Kviz na emulator, pokrene ga, snimi ekran i sačuva logcat i snimke ekrana u out/.
set -x
mkdir -p out
adb shell wm size 1080x2400
adb shell wm density 420
# GMS na svežem emulatoru se smiruje; pre toga ume da ubije i aplikaciju.
sleep 45
adb install -r app/build/app/outputs/flutter-apk/app-release.apk
adb shell pm grant rs.kviz.app android.permission.POST_NOTIFICATIONS
adb logcat -c
adb shell screenrecord --time-limit 120 /sdcard/snimak.mp4 &
REC=$!
# Google test uređaj: Kviz napravi nalog kao robot (ne vidi se na listama).
adb shell settings put system firebase.test.lab true
adb shell monkey -p rs.kviz.app -c android.intent.category.LAUNCHER 1
for i in 1 2; do
  sleep 10
  adb exec-out screencap -p > "out/ekran-$((i*10))s.png"
  adb shell pidof rs.kviz.app > /dev/null && echo "radi posle $((i*10)) s" || echo "NE RADI posle $((i*10)) s"
done
# Prođi kroz ekrane: ako postoji uvod/prijava, pokušaj da dođeš do Top liste (koordinate se popravljaju po snimcima).
if [ -f .github/emulator-koraci.sh ]; then bash .github/emulator-koraci.sh; fi
sleep 5
adb exec-out screencap -p > out/ekran-kraj.png
kill $REC 2>/dev/null; sleep 3
adb pull /sdcard/snimak.mp4 out/snimak.mp4 || true
adb logcat -d > out/logcat.txt
grep -n -A90 "FATAL EXCEPTION" out/logcat.txt > out/pad.txt || echo "nema FATAL EXCEPTION" > out/pad.txt
cat out/pad.txt | head -80
# Snimci ekrana u logu (base64, umanjeni), jer Claude ne može da preuzme artifact (blob host je blokiran).
for f in out/korak-*.png out/ekran-kraj.png; do
  [ -f "$f" ] || continue
  if command -v ffmpeg >/dev/null; then ffmpeg -loglevel error -y -i "$f" -vf scale=360:-1 -q:v 5 /tmp/mali.jpg; else cp "$f" /tmp/mali.jpg; fi
  echo "SLIKA-POCETAK $(basename "$f")"; base64 -w0 /tmp/mali.jpg; echo; echo "SLIKA-KRAJ"
done
exit 0
