#!/bin/sh
# The PL World picture tour on the plugged-in phone (PLWLaunch.tour). PL World must be open on the phone.
# Use: phone_plw.sh start <out folder> [links file]   then, once DONE shows:   phone_plw.sh pull <out folder>
# pull copies the pictures, plw-trace.txt and plw-bot.txt into one folder and runs plw_shot_check.py on it. Fails loud.
set -e
[ -n "$2" ] || { echo "use: phone_plw.sh start|pull <out folder> [links file]"; exit 1; }
OUT="$2"; HERE=$(dirname "$0")
BID=$(pymobiledevice3 apps list -t User 2>/dev/null | python -c "import sys,json; d=json.load(sys.stdin); print(next((k for k in d if k.startswith('com.psychedluxuries.dev') and not any(w in k.lower() for w in ('widgets', 'safari', 'share'))), ''))")
[ -n "$BID" ] || { echo "PL DEV not found on the phone (is it plugged in, unlocked and trusted?)"; exit 1; }
mkdir -p "$OUT"
case "$1" in
  start)
    if [ -n "$3" ]; then cp "$3" "$OUT/run.txt"; else printf '%s\n' p1/kintsugi p1/toon p1/fuzzy p1/hud/pause hub/pack p3 p4 p10 p11 > "$OUT/run.txt"; fi
    pymobiledevice3 apps push "$BID" "$OUT/run.txt" Documents/plw-shots/run.txt
    echo "asked the phone to start: $(wc -l < "$OUT/run.txt") screens, about 35 seconds each (a bot line: up to 25 minutes)" ;;
  pull)
    pymobiledevice3 apps pull "$BID" Documents/plw-shots "$OUT/shots"
    for f in plw-trace.txt plw-bot.txt; do pymobiledevice3 apps pull "$BID" "Documents/$f" "$OUT/shots/$f" 2>/dev/null || echo "no $f on the phone"; done
    [ -f "$OUT/shots/DONE" ] || echo "NOT FINISHED: no DONE file yet, these pictures are partial"
    python "$HERE/plw_shot_check.py" "$OUT/shots" ;;
  *) echo "start or pull"; exit 1 ;;
esac
