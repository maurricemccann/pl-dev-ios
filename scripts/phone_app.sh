#!/bin/sh
# The whole-app picture tour on the plugged-in phone (AppTour in PLDevApp.swift). PL DEV must be open on the phone.
# Use: phone_app.sh start <out folder> [links file]   then, once DONE shows:   phone_app.sh pull <out folder>
# With no links file it walks the same screens as the screens workflow. Fails loud.
set -e
[ -n "$2" ] || { echo "use: phone_app.sh start|pull <out folder> [links file]"; exit 1; }
OUT="$2"; HERE=$(dirname "$0")
BID=$(pymobiledevice3 apps list -t User 2>/dev/null | python -c "import sys,json; d=json.load(sys.stdin); print(next((k for k in d if k.startswith('com.psychedluxuries.dev') and not any(w in k.lower() for w in ('widgets', 'safari', 'share'))), ''))")
[ -n "$BID" ] || { echo "PL DEV not found on the phone (is it plugged in, unlocked and trusted?)"; exit 1; }
mkdir -p "$OUT"
case "$1" in
  start)
    if [ -n "$3" ]; then cp "$3" "$OUT/run.txt"; else grep -o 'LINKS="home[^"]*"' "$HERE/../.github/workflows/screens.yml" | sed 's/^LINKS="//; s/"$//' | tr ' ' '\n' > "$OUT/run.txt"; fi
    [ -s "$OUT/run.txt" ] || { echo "no links to send"; exit 1; }
    pymobiledevice3 apps push "$BID" "$OUT/run.txt" Documents/app-shots/run.txt
    echo "asked the phone to start: $(wc -l < "$OUT/run.txt") screens, about 8 seconds each" ;;
  pull)
    pymobiledevice3 apps pull "$BID" Documents/app-shots "$OUT/shots"
    [ -f "$OUT/shots/DONE" ] || { echo "NOT FINISHED: no DONE file yet, these pictures are partial"; exit 1; }
    cat "$OUT/shots/DONE"; ! grep -q FAILED "$OUT/shots/DONE" ;;
  *) echo "start or pull"; exit 1 ;;
esac
