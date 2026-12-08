import bpy, sys, os, mathutils
src, dst = sys.argv[-2:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
for im in bpy.data.images:
    if im.size[0] and im.depth == 24: im.file_format = 'JPEG'
bpy.context.scene.render.image_settings.quality = 85
lo=[1e9]*3; hi=[-1e9]*3
for o in bpy.data.objects:
    if o.type=='MESH':
        for c in o.bound_box:
            w=o.matrix_world@mathutils.Vector(c)
            for i in range(3): lo[i]=min(lo[i],w[i]); hi[i]=max(hi[i],w[i])
bpy.ops.wm.usd_export(filepath=dst, export_textures_mode='NEW', export_materials=True, generate_preview_surface=True, root_prim_path="/root")
print("RESULT", os.path.basename(dst), os.path.getsize(dst)//1024, "KB size(w,d,h)", [round(hi[i]-lo[i],2) for i in range(3)])
