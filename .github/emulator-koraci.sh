#!/usr/bin/env bash
# Prvo pokretanje do Top liste po koordinatama (ekran 1080x2400, gustina 420 = 2.625 px po dp).
# uiautomator ne radi sa Kvizom (pozadina se stalno animira, ekran nikad nije "miran").
set +e
s() { adb exec-out screencap -p > "out/korak-$1.png"; }
sleep 5
s 1-profil
adb shell input tap 540 546; sleep 2          # polje "Tvoje ime"
adb shell input text Emulator; sleep 1
# Tastatura se sklanja sa "nazad" samo ako je zaista otvorena (inače "nazad" zatvori aplikaciju).
adb shell dumpsys input_method | grep -q "mInputShown=true" && adb shell input keyevent 4; sleep 2
s 2-ime
adb shell input tap 540 1475; sleep 8         # "Kreni"
s 3-posle-kreni
adb shell input keyevent 4; sleep 4           # preskoči uvod (nazad)
s 4-pocetna
TOP_X=${TOP_X:-809}; TOP_Y=${TOP_Y:-2079}
if [ -n "$TOP_X" ]; then
  adb shell input tap "$TOP_X" "$TOP_Y"; sleep 15
  s 5-top-lista
fi
adb shell input keyevent 4; sleep 3            # nazad na početnu
adb shell input tap 540 "${TOP_Y:-2079}"; sleep 12   # "Istorija" (srednje okruglo dugme)
s 6-istorija
