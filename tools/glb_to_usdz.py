import bpy, sys, os
src, dst, maxpx, swap_from, swap_to, drop = sys.argv[-6:]
maxpx = int(maxpx)
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
mats = {m.name: m for m in bpy.data.materials}
for o in list(bpy.data.objects):
    if o.type != 'MESH': continue
    names = [s.material.name for s in o.material_slots if s.material]
    if drop != '-' and (drop in o.name or any(drop == n for n in names)):
        bpy.data.objects.remove(o, do_unlink=True); continue
    for s in o.material_slots:
        if swap_from != '-' and s.material and swap_from in s.material.name and swap_to in mats:
            s.material = mats[swap_to]
if 'GlamVelvetSofa' in src:
    for m in bpy.data.materials:
        if m.name == 'GlamVelvetSofa_fabric_gray' and m.node_tree:
            for n in m.node_tree.nodes:
                if n.type == 'BSDF_PRINCIPLED':
                    n.inputs['Base Color'].default_value = (0.47, 0.46, 0.43, 1)
                    n.inputs['Roughness'].default_value = 0.9
for im in bpy.data.images:
    if not im.size[0]: continue
    if max(im.size) > maxpx:
        k = maxpx / max(im.size); im.scale(max(1, int(im.size[0]*k)), max(1, int(im.size[1]*k)))
    if im.depth == 24:
        im.file_format = 'JPEG'
bpy.context.scene.render.image_settings.quality = 85
bpy.ops.wm.usd_export(filepath=dst, export_textures_mode='NEW', export_materials=True, generate_preview_surface=True, root_prim_path="/root")
print("RESULT", os.path.basename(dst), os.path.getsize(dst), [(o.name, [s.material.name for s in o.material_slots]) for o in bpy.data.objects if o.type=='MESH'])
