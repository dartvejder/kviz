#!/usr/bin/env bash
# Prolazi kroz prvo pokretanje (ime, uvod, dozvole) do Top liste i snimi ekran sa banerom.
# Traži dugmad po tekstu iz uiautomator-a (Flutter šalje tekst kao text/content-desc).
set +e
dump() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb shell cat /sdcard/ui.xml > /tmp/ui.xml; }
# tap "regex": dodirne sredinu prvog elementa čiji text ili content-desc odgovara regex-u.
tap() {
  local b
  b=$(python3 - "$1" <<'EOF'
import re, sys
s = open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
for m in re.finditer(r'<node [^>]*>', s):
    n = m.group(0)
    t = (re.search(r' text="([^"]*)"', n) or [None, ''])[1] + ' ' + (re.search(r'content-desc="([^"]*)"', n) or [None, ''])[1]
    if re.search(sys.argv[1], t):
        x1, y1, x2, y2 = map(int, re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n).groups())
        print((x1 + x2) // 2, (y1 + y2) // 2); break
EOF
)
  [ -n "$b" ] && adb shell input tap $b && echo "dodir '$1' na $b" && return 0
  return 1
}
ime_upisano=0
for i in $(seq 1 25); do
  sleep 3
  dump
  if tap '^Top lista|\nTop lista|Top lista$'; then
    sleep 15
    adb exec-out screencap -p > out/top-lista.png
    dump; echo "=== Top lista ==="; grep -o 'content-desc="[^"]\+"\|text="[^"]\+"' /tmp/ui.xml | head -30
    exit 0
  fi
  if [ $ime_upisano = 0 ] && tap 'Tvoje ime'; then
    sleep 1; adb shell input text Emulator; adb shell input keyevent 111; ime_upisano=1; continue
  fi
  tap '^(Allow|Dozvoli)$' && continue
  tap '^Kreni$' && continue
  tap 'Može kasnije' && continue
  tap 'Neka kviz počne' && continue
  tap '^Dalje$' && continue
  tap '^Preskoči$' && continue
  echo "--- korak $i: ništa poznato, tekstovi:"; grep -o 'content-desc="[^"]\+"\|text="[^"]\+"' /tmp/ui.xml | head -15
done
echo "Top lista nije pronađena"
