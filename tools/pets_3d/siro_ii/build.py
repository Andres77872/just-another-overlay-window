"""Build Siro II from an empty scene. Blender 5.3, VRM Add-on 4.10.
From Blender MCP use runpy.run_path(absolute_file)["build"](empty_output_directory).
For background builds open a fresh Blender using --factory-startup.
"""

import importlib
import sys
from pathlib import Path
from types import ModuleType

import bpy


def modules(names):
    ns = "siro_west_workshop"
    package = ModuleType(ns)
    package.__path__ = [str(Path(__file__).resolve().parent)]
    sys.modules[ns] = package
    try:
        return [importlib.import_module(ns + "." + name) for name in names]
    finally:
        for key in list(sys.modules):
            if key == ns or key.startswith(ns + "."):
                del sys.modules[key]


def build(folder, study=False, rays=16, display=False, motion=None):
    root = Path(folder).resolve()
    root.mkdir(exist_ok=True, parents=True)
    if (root / "atlas.vrm").exists() or (root / "atlas.blend").exists():
        raise FileExistsError("Use a new revision directory")
    if not study and "vrm" not in dir(bpy.ops.export_scene):
        raise RuntimeError("Enable VRM Add-on for Blender first")
    art, rigging, hues, face, flight, coat, post, stage = modules(
        ["atelier", "rig", "pigments", "portrait", "flight", "habits", "post", "stage"]
    )
    win = bpy.context.window
    previous = win.scene
    scene = bpy.data.scenes.new("Atlas · Trial" if study else "Siro II · Atlas of the West")
    win.scene = scene
    try:

        def group(name):
            layer = bpy.data.collections.new(name)
            scene.collection.children.link(layer)
            return layer

        rig = rigging.bind(group("00 · Skeleton"), not study)
        mats = hues.make()
        parts = []

        def assemble(name, fns):
            layer = group(name)
            objects = [f().commit(rig, mats, layer) for f in fns]
            parts.extend(objects)
            return objects

        head = assemble("01 · Face", [face.skull, face.gaze, face.mane, face.ears])
        head += assemble("02 · Optics", [flight.goggles])
        body = assemble("03 · Uniform", [coat.coat, coat.sleeves, coat.boots])
        body += assemble("04 · Expedition", [post.pack, post.satchel, post.collar])
        moving = assemble("05 · Wind and mail", [post.tail, post.letter, post.star, post.scarf])
        if rays:
            for obj in moving:
                art.occlusion([obj], rays)
            art.occlusion(body, rays)
            # The eyelids close completely. A fixed shadow from the open eye would be visible through the blink.
            art.occlusion([item for item in head if item != head[1]], rays)
        for obj in parts + [rig]:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = rig
        bpy.context.view_layer.update()
        if not study:
            rigging.map_shapes(rig, head[1])
            result = bpy.ops.export_scene.vrm(
                filepath=str(root / "atlas.vrm"),
                use_addon_preferences=False,
                export_only_selections=True,
                export_try_sparse_sk=True,
                export_gltf_animations=False,
                armature_object_name=rig.name,
                ignore_warning=True,
            )
            if result != {"FINISHED"}:
                raise RuntimeError(result)
        for obj in parts + [rig]:
            obj.select_set(False)
        bpy.context.view_layer.objects.active = None
        stage.studio(scene, rig, head[1], group("06 · Portrait"), motion)
        bpy.context.view_layer.update()
        if bpy.app.background:
            # Write the independent studio scene only, without the startup cube.
            for sc in list(bpy.data.scenes):
                if sc != scene and sc == previous and not bpy.data.filepath and len(sc.objects) == 3:
                    bpy.data.scenes.remove(sc)
            if len(bpy.data.scenes) != 1:
                raise RuntimeError("Background build needs --factory-startup and no existing file")
            bpy.ops.wm.save_as_mainfile(filepath=str(root / "atlas.blend"), compress=True, copy=True)
        else:
            bpy.data.libraries.write(str(root / "atlas.blend"), {scene}, compress=True)
        return {
            "folder": str(root),
            "scene": scene.name,
            "objects": len(parts),
            "bones": len(rig.data.bones),
            "triangles": sum(len(p.data.loop_triangles) for p in parts),
        }
    finally:
        if not bpy.app.background and not display:
            win.scene = previous


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1 :]
    print(
        build(
            args[0],
            "--study" in args,
            int(args[1]) if len(args) > 1 else 16,
            motion=args[args.index("--motion") + 1] if "--motion" in args else None,
        )
    )
