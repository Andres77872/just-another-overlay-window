"""Siro II: closed lofts, swept profiles, articulated surfaces and per-vertex pigments.
Studio coordinates are in metres, x toward the viewer's right, y up, z toward the lens.
"""

from collections import defaultdict
from functools import lru_cache
from math import cos, pi, sin, sqrt, tau

import bpy
import numpy as np
from mathutils import Vector as V
from mathutils.bvhtree import BVHTree

X, Y, Z = V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1))
FRONT = (X, Y, Z)
TOP = (X, -Z, Y)
SIDES = ((-1, "Right"), (1, "Left"))


def blender(p):
    return (p[0], -p[2], p[1])


def sp(x, e):
    return abs(x) ** e if x >= 0 else -(abs(x) ** e)


def clamp(t):
    return max(0, min(t, 1))


def smooth(t):
    t = clamp(t)
    return t * t * (3 - 2 * t)


def weights(a, b, t):
    t = clamp(t)
    return {a: 1 - t, b: t}


def curve(data, t):
    pos = clamp(t) * (len(data) - 1)
    i = min(int(pos), len(data) - 2)
    f = pos - i
    a, b, c, d = [data[max(0, min(len(data) - 1, i + j))] for j in (-1, 0, 1, 2)]
    return b + 0.5 * f * (c - a + f * (2 * a - 5 * b + 4 * c - d + f * (3 * (b - c) + d - a)))


def facing(normal):
    n = V(normal).normalized()
    right = (Y if abs(n.y) < 0.96 else -Z).cross(n).normalized()
    return right, n.cross(right), n


def linear(t):
    return t / 12.92 if t <= 0.04045 else ((t + 0.055) / 1.055) ** 2.4


@lru_cache(None)
def rgb(hexcode):
    return V(tuple(linear(k / 255) for k in bytes.fromhex(hexcode)))


def pigment(spec, t):
    if isinstance(spec, str):
        stops = spec.split()
        if len(stops) == 1:
            return rgb(spec)
        i = clamp(t) * (len(stops) - 1)
        n = min(len(stops) - 2, int(i))
        return rgb(stops[n]).lerp(rgb(stops[n + 1]), i - n)
    return V(spec)


class Part:
    def __init__(self, name, bone, finish="satin"):
        self.name = name
        self.default = bone
        self.finish = finish
        self.pos = []
        self.tint = []
        self.faces = []
        self.uv = []
        self.bones = defaultdict(lambda: defaultdict(list))
        self.shapes = defaultdict(dict)
        self.surfaces = []
        self.slots = []

    def vertex(self, point, tint, weight, deltas):
        index = len(self.pos)
        self.pos.append(blender(point))
        self.tint.append(tuple(tint))
        groups = {weight: 1.0} if isinstance(weight, str) else weight
        for bone, w in groups.items():
            if w > 0:
                self.bones[bone][w].append(index)
        if deltas:
            for key, value in deltas.items():
                self.shapes[key][index] = blender(value)
        return index

    def surface(
        self, n, m, fn, color, bone=None, mat=None, paint=None, uv=None, morph=None, loop=False, flip=False
    ):
        # Sweep n samples around a closed circumference. End rings may collapse
        # to true poles, with per-corner UV coordinates on the meridian.
        mat = mat or self.finish
        if mat not in self.slots:
            self.slots.append(mat)
        slot = self.slots.index(mat)
        rows = []
        for j in range(m if loop else m + 1):
            v = j / m
            row = []
            coords = [V(fn(i / n, v)) for i in range(n)]
            pole = not loop and j in (0, m) and all((q - coords[0]).length < 1e-7 for q in coords)
            for i, p in enumerate(coords[:1] if pole else coords):
                u = i / n
                w = bone or self.default
                if callable(w):
                    w = w(u, v, p)
                ink = paint(u, v, p) if paint else v
                tint = pigment(color, ink) if isinstance(ink, (float, int)) else ink
                row.append(self.vertex(p, tint, w, morph(u, v, p) if morph else None))
            rows.append(row * n if pole else row)
        for j in range(m):
            for i in range(n):
                corners = ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1))
                poly = []
                tex = []
                for a, b in reversed(corners) if flip else corners:
                    vtx = rows[b % len(rows)][a % n]
                    if vtx not in poly:
                        poly.append(vtx)
                        tex.extend(uv(a / n, b / m) if uv else (a / n, b / m))
                if len(poly) < 3:
                    raise ValueError(self.name)
                self.faces.append(poly)
                self.surfaces.append(slot)
                self.uv.extend(tex)

    def pebble(self, p, rad, c, bone=None, mat=None, *, ax=FRONT, detail=(16, 10), power=1.0, **kw):
        a, b, d = [v * t for v, t in zip(ax, rad)]
        p = V(p)

        def f(u, v):
            lat = (v - 0.5) * pi
            if v in (0, 1):
                return p + b * (2 * v - 1)
            return (
                p
                + b * sp(sin(lat), power)
                + cos(lat) ** power * (a * sp(sin(tau * u), power) + d * sp(cos(tau * u), power))
            )

        self.surface(*detail, f, c, bone, mat, **kw)

    def path(
        self,
        pts,
        r,
        c,
        bone=None,
        mat=None,
        *,
        depth=1,
        n=10,
        m=None,
        ref=Z,
        roll=None,
        modify=None,
        power=1,
        **kw,
    ):
        centers = list(map(V, pts))
        seg = m or (len(pts) - 1) * 3
        frames = []
        for j in range(seg + 1):
            v = j / seg
            tangent = (curve(centers, v + 0.0001) - curve(centers, v - 0.0001)).normalized()
            normal = ref if not callable(ref) else ref(v)
            if not tangent.length:
                raise ValueError((self.name, pts))
            a = tangent.cross(normal).normalized()
            if not a.length:
                a = tangent.orthogonal().normalized()
            d = a.cross(tangent)
            if roll:
                t = roll(v)
                a, d = a * cos(t) + d * sin(t), d * cos(t) - a * sin(t)
            w = max(0.00015, curve(r, v)) if isinstance(r, list) else r
            thick = max(0.00015, curve(depth, v)) if isinstance(depth, list) else depth * w
            frames.append((curve(centers, v), a * w, d * thick))

        def f(u, v):
            j = round(v * (seg + 2)) - 1
            if j < 0 or j > seg:
                return centers[0 if j < 0 else -1]
            p, a, d = frames[j]
            q = p + a * sp(sin(tau * u), power) + d * sp(cos(tau * u), power)
            return modify(u, j / seg, q) if modify else q

        self.surface(n, seg + 2, f, c, bone, mat, **kw)

    def hoop(self, p, rad, tube, c, bone=None, mat="metal", *, ax=FRONT, n=32, m=8, power=1.0, **kw):
        p = V(p)
        a, b, d = ax

        def tor(u, v):
            t = tube * sin(tau * u)
            return (
                p
                + a * ((rad[0] + t) * sp(cos(tau * v), power))
                + b * ((rad[1] + t) * sp(sin(tau * v), power))
                + d * (tube * cos(tau * u))
            )

        kw.setdefault("paint", lambda u, v, q: 0.5 + 0.32 * cos(tau * u) + 0.17 * sin(tau * v))
        self.surface(m, n, tor, c, bone, mat, loop=True, **kw)

    def lathe(self, sections, c, bone=None, mat=None, *, n=36, segments=None, power=1, warp=None, **kw):
        # Cubic vertical cross sections (height, half width, half depth, depth offset).
        sec = [V(row) for row in sections]
        m = segments or (len(sec) - 1) * 3

        def shape(u, v):
            j = round(v * (m + 2)) - 1
            h, a, d, z = curve(sec, j / m)
            if j < 0 or j > m:
                return V((0, h, z))
            point = V((a * sp(sin(tau * u), power), h, z + d * sp(cos(tau * u), power)))
            return warp(u, j / m, point) if warp else point

        self.surface(n, m + 2, shape, c, bone, mat, **kw)

    def pin(self, p, r, c, bone=None, mat="metal", *, ax=FRONT):
        self.pebble(p, (r, r, 0.62 * r), c, bone, mat, ax=ax, detail=(8, 5))

    def rose(self, p, r, c, bone=None, mat="metal", *, ax=FRONT, phase=0, count=4, notch=0.38):
        p = V(p)
        a, b, d = ax

        def star(u, v):
            theta = u * tau + phase
            amp = 1 if round(u * count * 2) % 2 == 0 else notch
            i = round(v * 5)
            return (
                p
                + (a * (r[0] * cos(theta)) + b * (r[1] * sin(theta))) * amp * (0, 0.92, 1, 0.985, 0.88, 0)[i]
                + d * r[2] * (-0.45, -0.45, -0.27, 0.22, 0.47, 1)[i]
            )

        self.surface(
            count * 2, 5, star, c, bone, mat, paint=lambda u, v, p: 0.45 + v * 0.36 + 0.21 * cos(tau * (u + v))
        )

    def commit(self, rig, mats, collection):
        mesh = bpy.data.meshes.new(self.name)
        mesh.from_pydata(self.pos, [], self.faces)
        mesh.update()
        for name in self.slots:
            mesh.materials.append(mats[name])
        mesh.polygons.foreach_set("material_index", self.surfaces)
        mesh.polygons.foreach_set("use_smooth", [True] * len(self.faces))
        mesh.uv_layers.new(name="Pattern").uv.foreach_set("vector", self.uv)
        rgba = np.ones((len(self.tint), 4), np.float32)
        rgba[:, :3] = self.tint
        attr = mesh.color_attributes.new("Dye", "BYTE_COLOR", "POINT")
        attr.data.foreach_set("color", rgba.ravel())
        obj = bpy.data.objects.new(self.name, mesh)
        collection.objects.link(obj)
        obj.parent = rig
        for name, weights_by_value in self.bones.items():
            assert name in rig.data.bones, name
            group = obj.vertex_groups.new(name=name)
            for value, verts in weights_by_value.items():
                group.add(verts, value, "REPLACE")
        obj.modifiers.new("Atlas", "ARMATURE").object = rig
        if self.shapes:
            obj.shape_key_add(name="Basis")
            for name, edits in self.shapes.items():
                key = obj.shape_key_add(name=name, from_mix=False)
                key.value = 0.0
                for i, p in edits.items():
                    key.data[i].co = p
        return obj


def occlusion(objects, samples=16):
    # Short hemispherical rays tint recesses, without baking a light direction.
    # Moving parts that don't share a stable neighbourhood are treated separately.
    verts, polygons = [], []
    for obj in objects:
        start = len(verts)
        verts.extend(v.co.copy() for v in obj.data.vertices)
        polygons.extend([i + start for i in f.vertices] for f in obj.data.polygons)
    tree = BVHTree.FromPolygons(verts, polygons)
    rays = []
    for i in range(samples):
        t = (i + 0.5) / samples
        phi = 2.39996323 * i
        rays.append(V((cos(phi) * sqrt(t), sin(phi) * sqrt(t), sqrt(1 - t))))
    for obj in objects:
        data = obj.data
        channel = data.color_attributes["Dye"].data
        rgba = np.empty(4 * len(channel), np.float32)
        channel.foreach_get("color", rgba)
        rgba = rgba.reshape((-1, 4))
        for i, vert in enumerate(data.vertices):
            no = vert.normal
            rot = Z.rotation_difference(no)
            origin = vert.co + no * 0.0006
            shade = 0.0
            for direction in rays:
                _, _, index, d = tree.ray_cast(origin, rot @ direction, 0.052)
                if index is not None:
                    shade += 1 - d / 0.052
            f = 1 - min(0.69, shade / samples * 0.88)
            rgba[i, 0] *= f
            rgba[i, 1] *= f**1.1
            rgba[i, 2] *= f**0.81
        channel.foreach_set("color", rgba.ravel())
