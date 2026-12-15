#!/usr/bin/env python3
"""The PL World run judges itself: read what a screens run left in a folder and fail on what a person would
otherwise have to spot. Usage: plw_shot_check.py <shots folder>   |   plw_shot_check.py --selftest

Checks (each only when its file is there, so a run with no PL World link passes):
  plw-bot.txt   the bot must reach BOT END, with no FELL, no STUCK and no page left "NOT done"
  plw-trace.txt no "FAILED" line (a look, texture or model that did not load)
  *plworld*.png no flat frame, four frames for every link, and the app's own log beside them
Then it prints the pictures a reader still has to open at full size, with what to look for.
"""
import sys, pathlib, tempfile

# shortcut: a flat frame is judged by file size (a black or one-colour phone screenshot compresses far under this;
# the launch frame, mostly one colour, is 74 KB), upgrade to reading pixels if a real frame is ever this small.
FLAT_BYTES = 100_000
LOOK_FOR = "black or missing hero, empty HUD, hero not in frame, a look that reads as plain grey"


def check(folder: pathlib.Path) -> list[str]:
    bad = []
    bot = folder / "plw-bot.txt"
    if bot.exists():
        text = bot.read_text(encoding="utf-8", errors="replace")
        for word in ("FELL", "STUCK", "NOT done"):
            bad += [f"bot: {l.strip()}" for l in text.splitlines() if word in l]
        if "BOT END" not in text:
            bad.append("bot: never reached BOT END")
    log = folder / "plw-trace.txt"   # the simulator's own log is redacted; the app writes this one itself
    if log.exists():
        bad += [f"log: {l.strip()[:160]}" for l in log.read_text(encoding="utf-8", errors="replace").splitlines() if "FAILED" in l]
    for png in sorted(folder.glob("*plworld*.png")):
        if png.stat().st_size < FLAT_BYTES:
            bad.append(f"flat frame: {png.name} ({png.stat().st_size} bytes)")
    # S368: a run passed with the phone's home screen for one link and a lone loading card for another
    frames = {}
    for png in folder.glob("*plworld*.png"):
        key = png.name.rsplit("-", 1)[0]; frames[key] = frames.get(key, 0) + 1
    bad += [f"missing frames: {k} has {n} of 4 (the screenshot calls timed out)" for k, n in sorted(frames.items()) if n < 4]
    if frames and not log.exists():
        bad.append("no plw-trace.txt beside the pictures: the app never wrote its log, or the run ended before the copy")
    return bad


def selftest() -> None:
    with tempfile.TemporaryDirectory() as d:
        f = pathlib.Path(d)
        assert check(f) == []                                   # nothing from PL World: passes
        (f / "plw-bot.txt").write_text("p1 entered\np1 moment done at 40 s\nBOT END\n")
        for k in "1234":
            (f / f"01-section-plworld-p1-{k}.png").write_bytes(b"x" * 200_000)
        assert len(check(f)) == 1, check(f)                     # pictures with no log beside them
        (f / "plw-trace.txt").write_text("1.0 world built\n")
        assert check(f) == []
        (f / "plw-bot.txt").write_text("p1 entered\np1 STUCK at 1.0 0.0 2.0\np1 left after 120 s, moment NOT done\n")
        (f / "plw-trace.txt").write_text("1.0 FAILED look plwKintsugi: no shader library\n")
        (f / "02-section-plworld-home-1.png").write_bytes(b"x" * 500)
        assert len(check(f)) == 6, check(f)                     # stuck, not done, no end, failed look, flat frame, 1 of 4 frames
    print("selftest ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["--selftest"]:
        selftest(); sys.exit(0)
    folder = pathlib.Path(sys.argv[1])
    if not folder.is_dir():
        sys.exit(f"no such folder: {folder}")
    bad = check(folder)
    shots = sorted(p.name for p in folder.glob("*plworld*.png"))
    print(f"PL World check: {len(shots)} pictures, {len(bad)} problems")
    for b in bad:
        print("  FAIL " + b)
    if shots:
        print(f"Still open at full size ({LOOK_FOR}):")
        seen = set()
        for s in shots:                                         # one of each link's four shots is enough to list
            key = s.rsplit("-", 1)[0]
            if key not in seen:
                seen.add(key); print("  " + s)
    sys.exit(1 if bad else 0)
