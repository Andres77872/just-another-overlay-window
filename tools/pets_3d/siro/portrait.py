"""An editable studio pose and lighting setup, added only after the T-pose VRM export."""

from math import radians

import bpy
from mathutils import Matrix, Vector


def stage(scene, rig, face):
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 24
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 1440
    scene.render.resolution_y = 1560
    scene.render.film_transparent = True
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.world = bpy.data.worlds.new("Siro · Aurora")
    scene.world.color = (0.42, 0.51, 0.75)

    def mount(data, pos, target=(0, 0, 0.91)):
        obj = bpy.data.objects.new(data.name, data)
        scene.collection.objects.link(obj)
        obj.location = pos
        obj.rotation_euler = (Vector(target) - Vector(pos)).to_track_quat("-Z", "Y").to_euler()
        obj.hide_set(True)
        return obj

    camera = bpy.data.cameras.new("Siro · Portrait")
    camera.lens = 77
    scene.camera = mount(camera, (0.89, -4.23, 1.52), (0.02, 0, 0.86))
    for name, loc, watts, size, color in [
        ("Dawn", (-2.4, -2.85, 3.4), 195, 2.2, (1, 0.82, 0.64)),
        ("Sky", (2.2, -2, 2.6), 98, 2.0, (0.63, 0.86, 1)),
        ("Eclipse", (0.7, 1.5, 2.8), 300, 1.8, (1, 0.51, 0.23)),
        ("Aquamarine", (-1.9, 0.8, 1.2), 135, 1.55, (0.31, 0.83, 1)),
    ]:
        light = bpy.data.lights.new("Siro · " + name, "AREA")
        light.energy, light.shape, light.size, light.color = watts, "DISK", size, color
        mount(light, loc)

    # Local deltas in the unposed armature frame. Object space here is Blender Z up.
    def posed(key, delta):
        b = rig.pose.bones[key]
        axes = b.bone.matrix_local.to_3x3().normalized()
        b.rotation_quaternion = (axes.inverted() @ delta @ axes).to_quaternion()

    def rot(x, y, z):
        return (
            Matrix.Rotation(radians(z), 3, "Z")
            @ Matrix.Rotation(radians(y), 3, "Y")
            @ Matrix.Rotation(radians(x), 3, "X")
        )

    posed("Head", rot(-4, -7, 5))
    posed("Chest", rot(2, 2, -5))
    posed("RightUpperArm", rot(6, -65, 9))
    posed("RightLowerArm", rot(0, -3, 21))
    posed("RightHand", rot(-6, 3, 10))
    upper = rot(0, 19, -23)
    lower = rot(0, -35, -34)
    hand = rot(-79, -53, -17)
    posed("LeftUpperArm", upper)
    posed("LeftLowerArm", upper.inverted() @ lower)
    posed("LeftHand", lower.inverted() @ hand)
    for i, suffix in enumerate(["Index", "Middle", "Ring", "Little"]):
        posed("Left" + suffix + "Proximal", rot(0, 2, (i - 1.5) * 9))
        for key in ["Proximal", "Intermediate", "Distal"]:
            posed("Right" + suffix + key, rot(0, 0, -1) @ rot(0, -18, 0))
    posed("LeftFoot", rot(0, 0, 9))
    posed("RightFoot", rot(0, 0, -10))
    face.data.shape_keys.key_blocks["happy"].value = 0.81
    bpy.context.view_layer.update()
