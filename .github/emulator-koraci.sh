#!/usr/bin/env bash
# Prvo pokretanje do Top liste i Istorije po koordinatama (prirodan ekran emulatora 1080x1920;
# "wm size 1080x2400" se nije primenjivao, pa su dodiri promašivali).
# uiautomator ne radi sa Kvizom (pozadina se stalno animira, ekran nikad nije "miran").
set +e
s() { adb exec-out screencap -p > "out/korak-$1.png"; }
sleep 5
s 1-profil
adb shell input tap 540 630; sleep 2          # polje "Tvoje ime"
adb shell input text Emulator; sleep 1
# Tastatura se sklanja sa "nazad" samo ako je zaista otvorena (inače "nazad" zatvori aplikaciju).
adb shell dumpsys input_method | grep -q "mInputShown=true" && adb shell input keyevent 4; sleep 2
s 2-ime
adb shell input tap 540 1895; sleep 8         # "Kreni"
s 3-posle-kreni
adb shell input keyevent 4; sleep 4           # preskoči uvod (nazad)
s 4-pocetna
TOP_X=${TOP_X:-809}; TOP_Y=${TOP_Y:-1599}
if [ -n "$TOP_X" ]; then
  adb shell input tap "$TOP_X" "$TOP_Y"; sleep 15
  s 5-top-lista
fi
adb shell input keyevent 4; sleep 3            # nazad na početnu
adb shell input tap 540 "$TOP_Y"; sleep 12   # "Istorija" (srednje okruglo dugme)
s 6-istorija
