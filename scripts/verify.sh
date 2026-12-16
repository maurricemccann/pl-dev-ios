#!/usr/bin/env bash
# The gate before any PL DEV build (his rule 12-16: "check the code works first", then build, then verify, then publish).
# Runs every check this PC can run and stops at the first failure. Swift tests run in CI (logic workflow): no Swift here.
# Use: bash scripts/verify.sh            Prints GATE PASSED only when every check passed.
set -u
cd "$(dirname "$0")/.."
BLENDER="${BLENDER:-/c/Program Files/Blender Foundation/Blender 5.1/blender.exe}"
run() { local label="$1"; shift; printf '%-22s' "$label"; local out; out=$("$@" 2>&1); local rc=$?
  if [ $rc -ne 0 ]; then echo "FAIL"; echo "$out" | tail -8; echo "GATE FAILED at: $label"; exit 1; fi
  echo "ok  $(echo "$out" | tail -1 | cut -c1-110)"; }
run "project file"   python scripts/check_pbxproj.py
run "daily contrast" python scripts/check_contrast.py
run "toolkit shape"  python scripts/check_toolkit.py
run "themes"         python scripts/check_themes.py
run "code lint"      python scripts/check_code.py
run "tour checker"   python scripts/plw_shot_check.py --selftest
if [ -x "$BLENDER" ]; then run "assets + rigs" python scripts/check_assets.py --live --rigs "$BLENDER"
else run "assets" python scripts/check_assets.py --live; echo "  (no Blender here: move skeletons not checked)"; fi
run "privacy (tree)" bash scripts/scan.sh --tree
echo "GATE PASSED"
