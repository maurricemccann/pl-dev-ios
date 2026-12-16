#!/usr/bin/env python3
"""Code lint for every section, the part of "does it work" a PC without Swift can prove (his rule 12-16):
every section type is registered, nothing stops the app on purpose outside the allowed places, every picture and
bundled file the code names by a fixed name is in the app, and no comment swallows the code after it on its line.
Use: python3 scripts/check_code.py"""
import glob, os, re, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
CODE = os.path.join(ROOT, "PLDev")
src = {os.path.relpath(p, ROOT).replace("\\", "/"): open(p, encoding="utf-8").read()
       for p in glob.glob(os.path.join(CODE, "**", "*.swift"), recursive=True)}
fail = []

# 1. every section type is in the registry, so none is built and never shown
reg = src["PLDev/Services/SectionRegistry.swift"]
for f, s in src.items():
    for name in re.findall(r"(?:enum|struct) (\w+): PLSection\b", s):
        if name + ".self" not in reg: fail.append(f"{name} ({f}) is not in SectionRegistry")

# 2. nothing stops the app on purpose: no try!, and fatalError only in init(coder:) (never called) or the allowed list
ALLOWED_FATAL = {"PLDev/Sections/CurvesLibrary/PackArt.swift"}   # callers pass fixed sizes; tinted() refuses zero (12-16)
for f, s in src.items():
    for i, line in enumerate(s.splitlines(), 1):
        code = line.split("//")[0] if '"' not in line.split("//")[0] else line
        if "try!" in code: fail.append(f"{f}:{i} try! stops the app when it throws")
        if "fatalError(" in code and "init?(coder" not in code and f not in ALLOWED_FATAL:
            fail.append(f"{f}:{i} fatalError outside init(coder:)")

# 3. fixed-name pictures exist in the asset catalog, fixed-name bundled files exist in the app
assets = os.path.join(CODE, "Resources", "Assets.xcassets")
sets = {os.path.relpath(p, assets).replace("\\", "/")[:-len(".imageset")] for p in glob.glob(os.path.join(assets, "**", "*.imageset"), recursive=True)}
# a folder with "provides namespace" puts its name in front; one without does not, so accept either form
short = {s.split("/")[-1] for s in sets}
files = {os.path.basename(p) for p in glob.glob(os.path.join(CODE, "**", "*.*"), recursive=True)}
for f, s in src.items():
    for name in re.findall(r'(?:\bImage|UIImage)\((?:named: )?"([^"\\]+)"', s):
        if name not in sets and name.split("/")[-1] not in short: fail.append(f"{f}: picture {name} is not in Assets.xcassets")
    for name, ext in re.findall(r'Bundle\.main\.url\(forResource: "([^"\\]+)", withExtension: "([^"\\]+)"', s):
        if f"{name}.{ext}" not in files: fail.append(f"{f}: bundled file {name}.{ext} is not in the app")

# 4. lore "Swallowed line": code after a trailing comment is not code. A comment ending in "; name = value;" (a statement) is suspect; prose like "nil = open" is not.
for f, s in src.items():
    for i, line in enumerate(s.splitlines(), 1):
        if "//" not in line or "://" in line: continue
        tail = line.split("//", 1)[1]
        if re.search(r";\s*[a-z_][\w.]*\s*(=|\+=|-=)\s*[^;]*[;)]\s*$", tail) and not tail.strip().startswith("/"):
            fail.append(f"{f}:{i} code after a comment on the same line is swallowed: {line.strip()[:90]}")

print(f"code: {len(src)} Swift files, {len(sets)} pictures, {len(files)} bundled files read")
if fail:
    print("CODE FAILED"); [print(" - " + x) for x in fail]; sys.exit(1)
print("CODE OK")
