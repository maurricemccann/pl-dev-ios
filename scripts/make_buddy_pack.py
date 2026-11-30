# Packs Buddy's blend frames (buddy-st-*-to-*.png) into the one file the app downloads once (BuddyBlends in PracticeBuddy.swift).
# Run: python scripts/make_buddy_pack.py <folder of frames> <out.pack>   then upload to pl-archive pldev/models/ and read it back.
# Layout: index length in digits, newline, JSON {name: [offset, length]}, then the frames. A changed pack needs a new file name.
import json, os, sys
src, out = sys.argv[1], sys.argv[2]
files = sorted(f for f in os.listdir(src) if f.startswith("buddy-st-") and "-to-" in f and f.endswith(".png"))
assert files, "no blend frames in " + src
idx, blobs, off = {}, [], 0
for f in files:
    b = open(os.path.join(src, f), "rb").read(); idx[f] = [off, len(b)]; blobs.append(b); off += len(b)
h = json.dumps(idx, separators=(",", ":")).encode()
with open(out, "wb") as o:
    o.write(str(len(h)).encode() + b"\n" + h)
    for b in blobs: o.write(b)
print(len(files), "frames,", os.path.getsize(out), "bytes")
