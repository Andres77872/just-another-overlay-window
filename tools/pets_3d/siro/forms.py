"""Parametric surfaces. Author in the VRM reference frame, in metres, +Y up, +Z forward."""

from math import cos, pi, sin, tau

import bpy
from mathutils import Vector as V

from paint import PIGMENTS

X, Y, Z = V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1))
ROW = {name: (i + 0.5) / 32 for i, name in enumerate(PIGMENTS)}


def xyz(point):
    return point[0], -point[2], point[1]


def power(x, e):
    return abs(x) ** e * (-1 if x < 0 else 1)


def blend(a, b, t):
    t = max(0, min(1, t))
    return {a: 1 - t, b: t}


def spline(values, t):
    """Catmull-Rom with clamped endpoints. Keep scalar and vector paths in phase."""
    n = len(values) - 1
    p = n * min(1, max(0, t))
    i = min(n - 1, int(p))
    s = p - i
    a, b, c, d = (values[min(n, max(0, i + j))] for j in (-1, 0, 1, 2))
    return b + 0.5 * s * ((c - a) + s * ((2 * a - 5 * b + 4 * c - d) + s * (3 * b - 3 * c + d - a)))


class Mesh:
    def __init__(self, name, bone):
        self.name, self.bone = name, bone
        self.vertices, self.faces, self.uvs, self.weights = [], [], [], []
        self.materials, self.ids, self.morphs = [], [], {}

    def grid(
        self, n, m, color, point, weight=None, shade=None, texture=None, morph=None, flip=False, wrap=True
    ):
        """Rows share vertices. Texture coordinates are per corner so seams stay smooth."""
        start = len(self.vertices)
        cols = n if wrap else n + 1
        if callable(color):
            mat = "cloth"
        elif color in ("gold", "lightgold", "copper"):
            mat = "metal"
        elif color in ("spark", "mint"):
            mat = "shine"
        elif color in ROW:
            mat = "cloth"
        else:
            mat = color
        if mat not in self.materials:
            self.materials.append(mat)
        mid = self.materials.index(mat)
        weight = weight or self.bone
        for j in range(m + 1):
            v = j / m
            w = weight(v) if callable(weight) else weight
            for i in range(cols):
                u = i / n
                p = point(u, v)
                if morph:
                    for shape, q in morph(u, v, p).items():
                        self.morphs.setdefault(shape, {})[len(self.vertices)] = xyz(q)
                self.vertices.append(xyz(p))
                self.weights.append(w)
        for j in range(m):
            for i in range(n):
                coords = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
                if flip:
                    coords.reverse()
                self.faces.append(tuple(start + y * cols + x % cols for x, y in coords))
                self.ids.append(mid)
                tint = color((i + 0.5) / n, (j + 0.5) / m) if callable(color) else color
                for x, y in coords:
                    u, v = x / n, y / m
                    if texture:
                        self.uvs.extend(texture(u, v))
                    elif tint in ROW:
                        lum = shade(u, v) if shade else v
                        self.uvs.extend((0.04 + 0.92 * max(0, min(1, lum)), ROW[tint]))
                    else:
                        self.uvs.extend((u, v))

    def egg(self, c, r, color, weight=None, n=20, m=12, axes=(X, Y, Z), e=1, morph=None, shade=None):
        c = V(c)
        a, b, d = [axis * k for axis, k in zip(axes, r)]

        def surface(u, v):
            t = (v - 0.5) * (pi - 0.001)
            h = cos(t) ** e
            return c + h * (a * power(sin(tau * u), e) + d * power(cos(tau * u), e)) + b * power(sin(t), e)

        self.grid(n, m, color, surface, weight, shade, morph=morph)

    def sweep(
        self,
        path,
        radii,
        color,
        weight=None,
        depth=1,
        n=16,
        m=None,
        up=Z,
        shade=None,
        morph=None,
        exponent=1,
        twist=None,
        warp=None,
    ):
        """Loft variable elliptical sections. Local x runs across a ribbon, z toward the viewer."""
        centers = [V(p) for p in path]
        m = m or (len(path) - 1) * 4
        rings = []
        for j in range(m + 1):
            t = j / m
            center = spline(centers, t)
            tangent = (spline(centers, t + 0.0001) - spline(centers, t - 0.0001)).normalized()
            ahead = up(t) if callable(up) else up
            if abs(tangent.dot(ahead)) > 0.999:
                ahead = Y if abs(tangent.y) < 0.88 else X
            a = tangent.cross(ahead).normalized()
            b = a.cross(tangent)
            if twist:
                angle = twist(t)
                a, b = a * cos(angle) + b * sin(angle), b * cos(angle) - a * sin(angle)
            r = max(0.0001, spline(radii, t)) if isinstance(radii, list) else radii
            z = max(0.0001, spline(depth, t)) if isinstance(depth, list) else depth * r
            rings.append((center, a * r, b * z))

        def surface(u, v):
            c, a, b = rings[round(v * m)]
            p = c + a * power(sin(tau * u), exponent) + b * power(cos(tau * u), exponent)
            return warp(u, v, p) if warp else p

        self.grid(n, m, color, surface, weight, shade, morph=morph)

    def loop(self, c, r, tube, color, weight=None, axes=(X, Y, Z), n=36, m=8, e=1):
        c = V(c)
        a, b, d = axes

        def torus(u, v):
            x, y = power(cos(tau * v), e), power(sin(tau * v), e)
            return (
                c
                + a * x * (r[0] + tube * sin(tau * u))
                + b * y * (r[1] + tube * sin(tau * u))
                + d * (tube * cos(tau * u))
            )

        self.grid(m, n, color, torus, weight, lambda u, v: 0.51 + 0.28 * sin(tau * u) + 0.21 * sin(tau * v))

    def gem(self, c, r, thick, color, weight=None, axes=(X, Y, Z), points=4, ratio=0.38, phase=0):
        """Bevelled compass rose."""
        c = V(c)
        a, b, d = axes

        def surface(u, v):
            t = tau * u + phase
            s = (1 if round(u * points * 2) % 2 == 0 else ratio) * [0.92, 1, 0.93, 0.002][round(v * 3)]
            return (
                c + (a * cos(t) * r[0] + b * sin(t) * r[1]) * s + d * thick * [-0.48, 0, 0.41, 1][round(v * 3)]
            )

        self.grid(
            points * 2, 3, color, surface, weight, lambda u, v: 0.51 + 0.4 * sin(tau * u) + 0.3 * (v - 0.5)
        )

    def create(self, rig, materials):
        data = bpy.data.meshes.new(self.name)
        data.from_pydata(self.vertices, [], self.faces)
        data.update()
        for key in self.materials:
            data.materials.append(materials[key])
        data.polygons.foreach_set("material_index", self.ids)
        data.polygons.foreach_set("use_smooth", [True] * len(self.faces))
        data.uv_layers.new(name="UV").uv.foreach_set("vector", self.uvs)
        obj = bpy.data.objects.new(self.name, data)
        bpy.context.scene.collection.objects.link(obj)
        obj.parent = rig
        by_weight = {}
        for i, entry in enumerate(self.weights):
            pairs = {entry: 1.0} if isinstance(entry, str) else entry
            for key, w in pairs.items():
                if w > 0:
                    by_weight.setdefault(key, {}).setdefault(w, []).append(i)
        for name, group in by_weight.items():
            assert name in rig.data.bones, name
            vg = obj.vertex_groups.new(name=name)
            for amount, indices in group.items():
                vg.add(indices, amount, "REPLACE")
        obj.modifiers.new("Siro", "ARMATURE").object = rig
        if self.morphs:
            obj.shape_key_add(name="Basis")
            for name, edits in self.morphs.items():
                sk = obj.shape_key_add(name=name, from_mix=False)
                for i, p in edits.items():
                    sk.data[i].co = p
        return obj
