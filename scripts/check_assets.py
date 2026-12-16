#!/usr/bin/env python3
"""Every 3D model and move the code asks for by name exists: shipped in the app, or on the remote list and live on the
asset server. With Blender's USD present (--rigs), every shipped move also has the hero model's skeleton path and joints,
or RealityKit binds it to nothing and he stands in his rest pose (12-16: build 627's light clips did exactly that).
Use: python3 scripts/check_assets.py [--live] [--rigs <blender.exe>]"""
import glob, os, re, subprocess, sys, tempfile, urllib.request

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
CODE = os.path.join(ROOT, "PLDev")
src = {p: open(p, encoding="utf-8").read() for p in glob.glob(os.path.join(CODE, "**", "*.swift"), recursive=True)}
allcode = "\n".join(src.values())

bundled = {os.path.splitext(os.path.basename(p))[0]: p for p in glob.glob(os.path.join(CODE, "Resources", "**", "*.usdz"), recursive=True)}
kit = open(os.path.join(CODE, "Sections", "ThreeD", "ThreeDKit.swift"), encoding="utf-8").read()
remote = set(re.findall(r'"([\w-]+)"', re.search(r"static let remote: Set<String> = \[([^\]]*)\]", kit).group(1)))

asked = {}  # name -> where
def ask(name, where): asked.setdefault(name, where)
for p, s in src.items():
    rel = os.path.relpath(p, ROOT)
    for pat in (r'ThreeDModels\.load\("([\w-]+)"', r'ModelStore\.(?:fetch|local)\("([\w-]+)"\)', r'\bproto\("([\w-]+)"', r'"(glyph\w+-v4(?:-world)?)"'):
        for n in re.findall(pat, s): ask(n, rel)
moves = re.search(r"static let moves: \[\(Pose, String\)\] = \[(.*?)\]\n", allcode, re.S)
assert moves, "PLWHeroFigure.moves not found: the check no longer matches the code"
for n in re.findall(r'"([\w-]+)"\)', moves.group(1)): ask("clip-" + n, "PLWHeroFigure.moves")
clips = re.search(r"enum GlyphClip: String, CaseIterable, Identifiable \{(.*?)var id", allcode, re.S)
assert clips, "GlyphClip not found: the check no longer matches the code"
for case in re.findall(r"case ([^\n]+)", clips.group(1)):
    for part in case.split(","):
        part = part.strip(); m = re.match(r'(\w+)(?: = "([\w-]+)")?$', part)
        assert m, "unreadable GlyphClip case: " + part
        ask("clip-" + (m.group(2) or m.group(1)), "GlyphClip")

fail = []
for n, where in sorted(asked.items()):
    if n not in bundled and n not in remote: fail.append(f"{n} (asked in {where}) is neither shipped nor on the remote list")
for n in sorted(remote & set(bundled)): fail.append(f"{n} is both shipped and remote: drop it from the remote list")
for n in sorted(remote - set(asked)): print(f"note: remote {n} is not asked for by name anywhere the check reads")

if "--live" in sys.argv:
    for n in sorted(remote):
        u = "https://assets.psychedluxuries.com/pldev/models/" + n + ".usdz"
        try:
            r = urllib.request.urlopen(urllib.request.Request(u, method="HEAD", headers={"User-Agent": "pldev-check"}), timeout=20)
            ok = r.status == 200
        except Exception as e:
            ok = False
        if not ok: fail.append(f"remote {n} does not answer 200 at the asset server")

if "--rigs" in sys.argv:
    blender = sys.argv[sys.argv.index("--rigs") + 1]
    probe = tempfile.NamedTemporaryFile("w", suffix=".py", delete=False)
    probe.write("import sys\nfrom pxr import Usd, UsdSkel\nfor f in sys.argv[sys.argv.index('--') + 1:]:\n"
                "    st = Usd.Stage.Open(f); sk = [p for p in st.Traverse() if p.IsA(UsdSkel.Skeleton)]\n"
                "    print('RIG', f, sk[0].GetPath() if sk else None, '|'.join(UsdSkel.Skeleton(sk[0]).GetJointsAttr().Get()) if sk else '')\n")
    probe.close()
    files = [bundled[n] for n in sorted(bundled) if n.startswith("clip-") or n.endswith("-v4-world")]
    out = subprocess.run([blender, "-b", "--python", probe.name, "--"] + files, capture_output=True, text=True).stdout
    os.unlink(probe.name)
    rigs = {os.path.splitext(os.path.basename(l.split(" ")[1]))[0]: l.split(" ", 3)[2:] for l in out.splitlines() if l.startswith("RIG ")}
    assert len(rigs) == len(files), f"Blender read {len(rigs)} of {len(files)} rigs"
    model = rigs["glyphguy-v4-world"]
    for n, rig in sorted(rigs.items()):
        if rig[0] != model[0]: fail.append(f"{n}: skeleton at {rig[0]}, his model's at {model[0]} (the move binds to nothing)")
        elif rig[1] != model[1]: fail.append(f"{n}: joint list differs from his model's")
    print(f"rigs: {len(rigs)} files read, skeleton {model[0]}, {model[1].count('|') + 1} joints")

print(f"assets: {len(asked)} names asked, {len(bundled)} shipped, {len(remote)} remote")
if fail:
    print("ASSETS FAILED"); [print(" - " + f) for f in fail]; sys.exit(1)
print("ASSETS OK")
