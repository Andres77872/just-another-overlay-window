"""The studio action is produced from the same normalized keys as the Pet Studio package."""

import json
from pathlib import Path

import bpy
from mathutils import Quaternion, Vector

FPS = 30


def animate(scene, rig, face, motion):
    poses = json.loads(Path(motion).read_text(encoding="utf-8"))
    bones = rig.pose.bones
    forms = face.data.shape_keys.key_blocks
    axes = {b.name: b.bone.matrix_local.to_quaternion() for b in bones}

    def rotation(name, raw):
        x, y, z, w = raw
        r = axes[name]
        return r.inverted() @ Quaternion((w, x, -z, y)) @ r

    def setkey(b, prop, t, x):
        setattr(b, prop, x)
        b.keyframe_insert(data_path=prop, frame=t)

    def neutral(t, bind=False):
        for b in bones:
            b.rotation_mode = "QUATERNION"
            item = poses["idle"]["keys"]["bones"].get(b.name, {})
            rest = Quaternion()
            if not bind and "rotation_quat" in item:
                rest = rotation(b.name, item["rotation_quat"][0][1])
                if rest.dot(b.rotation_quaternion) < 0:
                    rest.negate()
            setkey(b, "rotation_quaternion", t, rest)
            if b.name in ("Letter", "Hips", "Lucero"):
                setkey(b, "location", t, (0, 0, 0))
                setkey(b, "scale", t, (1, 1, 1))
        for form in list(forms)[1:]:
            setkey(form, "value", t, 0.0)

    scene.render.fps = FPS
    scene.frame_start = 0
    scene.timeline_markers.new("T · Export", frame=0)
    neutral(0, True)
    frame = 14
    for key, title in [
        ("idle", "Wind"),
        ("wave_left", "Greeting"),
        ("letter", "Mail"),
        ("cuddles", "Cuddles"),
        ("orbit", "Lucero"),
        ("twirl", "Twirl"),
        ("heading", "North"),
    ]:
        clip = poses[key]
        scene.timeline_markers.new(title, frame=frame)
        neutral(frame)
        if key == "wave_left":
            scene["greeting"] = frame + 27
        if key == "letter":
            scene["envelope"] = frame + 45
            scene["wink"] = frame + 54
        for name, channels in clip["keys"]["bones"].items():
            b = bones[name]
            prev = b.rotation_quaternion.copy()
            for t, data in channels.get("rotation_quat", []):
                q = rotation(name, data)
                if prev.dot(q) < 0:
                    q.negate()
                setkey(b, "rotation_quaternion", frame + FPS * t, q)
                prev = q
            for t, data in channels.get("position_3d", []):
                delta = axes[name].inverted() @ Vector((data[0], -data[2], data[1]))
                setkey(b, "location", frame + FPS * t, delta)
            for t, data in channels.get("scale_3d", []):
                setkey(b, "scale", frame + FPS * t, data)
        for name, keys in clip["keys"]["expressions"].items():
            if name in forms:
                for t, value in keys:
                    setkey(forms[name], "value", frame + FPS * t, value)
        frame += round(FPS * clip["duration"])
        neutral(frame + 9)
        frame += 14
    scene.frame_end = frame - 5
    scene.frame_set(scene["greeting"])
    rig.animation_data.action.name = "Atlas · Delivery Flight"
    face.data.shape_keys.animation_data.action.name = "Atlas · Gestures"


def studio(scene, rig, face, group, motion=None):
    if motion:
        animate(scene, rig, face, motion)
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 36
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 1728
    scene.render.resolution_y = 1920
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.world = bpy.data.worlds.new("West")
    scene.world.color = (0.55, 0.66, 0.92)

    def mount(data, pos, target):
        obj = bpy.data.objects.new(data.name, data)
        group.objects.link(obj)
        obj.location = pos
        obj.rotation_euler = (Vector(target) - obj.location).to_track_quat("-Z", "Y").to_euler()
        obj.hide_set(True)
        return obj

    camera = bpy.data.cameras.new("Atlas · Postcard")
    camera.lens = 70
    scene.camera = mount(camera, (1.13, -4.38, 1.51), (0.01, 0, 0.911))
    for label, pos, size, power, color in [
        ("Sun", (-2.45, -2.36, 3.8), 2.28, 231, (1, 0.755, 0.518)),
        ("Sky", (1.93, -2.12, 2.29), 2.6, 134, (0.66, 0.87, 1)),
        ("Sunset", (1.23, 1.61, 2.64), 1.4, 284, (1, 0.493, 0.19)),
        ("Frost", (-1.74, 1.41, 1.59), 1.83, 166, (0.29, 0.76, 1)),
        ("Window", (-0.34, -2.9, 1.12), 1.54, 42, (1, 0.86, 0.78)),
    ]:
        data = bpy.data.lights.new("Atlas · " + label, "AREA")
        data.shape = "DISK"
        data.energy = power
        data.color = color
        data.size = size
        mount(data, pos, (0, 0, 1.02))
    # An opening angle for the saved source, without changing the interactive user's UI.
    if bpy.app.background:
        for area in bpy.context.screen.areas:
            if area.type == "VIEW_3D":
                view = area.spaces.active
                view.region_3d.view_rotation = scene.camera.rotation_euler.to_quaternion()
                view.region_3d.view_location = (0.035, 0, 0.917)
                view.region_3d.view_distance = 3.72
                view.overlay.show_overlays = False
                view.shading.type = "MATERIAL"
