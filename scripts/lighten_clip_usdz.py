# Blender headless: a heavy clip usdz (the whole GlyphGuy plus one move) made light, as glyph_clip_usdz.py --light does from a glb.
# Run: blender --factory-startup -b --python lighten_clip_usdz.py -- in.usdz out.usdz
# Made the bundled clip-idle, clip-walking and clip-jump (12-16); joints, timing and every rotation sample matched the originals.
import bpy, sys
a = sys.argv[sys.argv.index("--") + 1:]
src, dst = a[0], a[1]
bpy.ops.wm.read_homefile(use_empty=True)
bpy.ops.wm.usd_import(filepath=src)
arms = [o for o in bpy.data.objects if o.type == "ARMATURE"]
acts = [x.name for x in bpy.data.actions]
f0, f1 = bpy.context.scene.frame_start, bpy.context.scene.frame_end
print("RESULT in", src.split("/")[-1], "armatures", len(arms), "bones", [len(x.data.bones) for x in arms], "actions", acts, "frames", f0, f1)
if not arms or not acts: sys.exit("lighten: no rig or no motion in " + src)
for o in [o for o in bpy.data.objects if o.type == "MESH"]:
    o.data.materials.clear()
    m = o.modifiers.new("light", "DECIMATE"); m.ratio = 0.02
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.modifier_apply(modifier=m.name)
# Import makes an empty "Armature" (the SkelRoot) holding the rig "Armature.001"; exported as is, the skeleton lands at
# /root/Armature/Armature_001/Armature and RealityKit cannot bind the move to his model's /root/Armature/Armature (12-16: he stood in bind pose).
arm = arms[0]; holder = arm.parent
if holder is not None and holder.type == "EMPTY":
    for o in list(holder.children):
        if o is not arm: mw = o.matrix_world.copy(); o.parent = arm; o.matrix_world = mw
    mw = arm.matrix_world.copy(); arm.parent = None; arm.matrix_world = mw
    bpy.data.objects.remove(holder)
arm.name = "Armature"
bpy.ops.wm.usd_export(filepath=dst, export_animation=True, export_materials=False)
print("RESULT wrote", dst)
