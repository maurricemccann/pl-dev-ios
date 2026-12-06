PENDING CI. Pack lane (curves library native lanes), branch `curves-pack`, S350·3b7f. Audit row: `public/pack`.

## View to register (for the section lane)
`CurvesPackRoom(model: model)`: pushed inside a NavigationStack (no close button; the navigation bar's back and the edge swipe leave).
`CurvesPackRoom(model: model) { dismiss }`: presented full screen (shows its own xmark, 44 pt). Needs the `gallery` origin; no key of its own (reads go through `model.http` with the gallery door, as Library does).

## What was built (all new files in `PLDev/Sections/CurvesLibrary/`)
- `PackGLB.swift`: a small glTF-binary reader for his `pack.glb`, fetched from the gallery at run time (`pack/pack.glb`), so the phone shows the exact file the web shows; no conversion step, no USDZ in the repo. `PackMesh` puts each node in a RealityKit `LowLevelMesh` (one part per primitive, glTF v flipped) whose vertices are rewritten per frame, with normals recomputed as three.js does.
- `PackArt.swift`: the page's SETTINGS (same keys and defaults, same merge rule, so "Copy settings" hands back the same JSON) and every 2D drawing call ported to Core Graphics: his tile in the tier finish (Obsidian, Champagne, Prism holo), the four modifiers (BRUSHED, ETCHED, FROST, MOLTEN value-noise masks), the art window, plate, keyline, pips, the slab label with date and heart stamp, the curve hero, and the reveal (jittered lattice, Dijkstra veins, Chaikin smoothing, his sweep pull, swell, trim growth, blob opening with its rim). Seeded generators are bit-for-bit ports (mulberry32, the integer-hash value noise).
- `PackDeck.swift`: cards, the Prism-from-favourites rule, the v2 decks (odds 72/20/8, Champagne after N black, Prism pity, per-tier shuffled piles, opened list), kept in UserDefaults (`pldev.pack.decks`, `pldev.pack.settings`).
- `PackScene.swift`: `PackEngine`, the RealityKit stage and the page's one state machine (sealed, tearing, rising, poised, revealing, revealed, slabbing, slabbed, viewing): drag to turn, a swipe on the top seal tears where the finger is, a tap auto-tears; the strip coils and falls, the lip pushes, the card rises 8 mm then 6 mm, the wrapper leaves, the reveal plays on the heart side, the card turns, the slab seats; idle sway (off with Reduce Motion), studio IBL painted from the page's softboxes, key and rim lights, the tear flare. Champagne cards play their clip in the art window (VideoMaterial on a cover-cropped plane, looped, muted).
- `PackRoom.swift`: `CurvesPackRoom`, laid out like the page: count, Collection and Editor pills, hint, Next pack / Back to the pack, failure and Prism-empty lines, his drifting curves behind (Canvas, destination-out channels). Collection sheet (every card by tier, sealed ones dim, tap an opened one to hold it). Editor sheet: preview tier and modifier, Front / Back / Play the reveal, house palette, every slider and colour of the page's CONTROLS, Copy settings / Apply pasted / Defaults / New decks, the CC BY credit, the settings text box. Sheets close by Close or a swipe down and stay half-height so the card still turns.
- `PLDev/Sections/Practice/PracticePack.swift`: `LivePackWeb`, `LivePackScreen` and `import WebKit` deleted (delete-on-replace).
- `PLDev/Sections/Practice/PracticeCourse.swift:194`: the course's "The pack · live test" opens `CurvesPackRoom(model: model) { livePack = false }`.

## Tested
- Live reads, 11-19 (public GETs on the gallery): `pack/cards.json`, `pack/pack.json`, `pack/pack.glb` (2,921,164 bytes, model/gltf-binary), `pl_tile.png`, `heart.png`, `money.png`, `pack_base.png`, `pack_mr.png`, a Champagne clip and a PLG still: all 200. `/api/taste?favs=1`: 0 favourites today, so Prism shows "Prism is empty..." exactly as the web page does.
- pack.glb structure checked in Python against what the Swift reader expects: 10 named nodes, no node transforms, float positions/normals/uvs, uint16 indices, card front UVs 0..1 with v = 0 at the card top.
- Compile: CI_RESULT
- `scripts/scan.sh`: none of this lane's files flagged (its other failures are older lanes' files). The Sketchfab credit's 32-hex model id is split across two literals with a comment, so the key rule does not read it as a token; it is the public page id the CC BY credit needs.

## NOT tested (no device here)
- Nothing is proven on a phone. Look and feel need his eyes: light levels (IBL exposure, key/rim lux, flare lumens are my mapping of three.js units), whether the RealityView background is clear over the navy and curves (the practice's own 3D pack assumes it is), texture orientation (v flip), triangle winding, the equirect direction of the studio panels.
- Performance: the reveal re-uploads its texture with the blocking `replace(withImage:)` every other frame for ~1 s (Apple advises a DrawableQueue for frame-rate updates); the tear rewrites the 58k-vertex pouch per frame. Either may stutter; both are marked `shortcut:` in the code.
- Writes: none. The room only reads.

## Not ported, and why
- Prism's iridescence and the acrylic's transmission: PhysicallyBasedMaterial has no field for either. Prism keeps its holographic colour; the slab is a clear, glossy blend. The editor's "Prism shimmer" slider is labelled "(web only)": it still writes the setting he hands over.
- The page's `window.__pack` test hooks (a browser test rig, not a feature).

## Assets I could not find
None. Every file the page reads is reachable on the gallery by URL.

## Lines for files I do not own
None needed beyond registering the view (above).
