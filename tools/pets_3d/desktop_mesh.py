"""Generate smaller desktop VRMs from this project's exported masters.

Requires numpy and meshoptimizer 0.22 (libmeshoptimizer2d on Ubuntu).
Uses the original vertex, UV, joint and expression samples at every surviving
index. Only the known tightly packed export layout is accepted. Never rewrite
a master, its Blender scene, a user's library or an input package.
"""

import argparse
import ctypes as c
import ctypes.util
import json
import struct
from collections import Counter
from copy import deepcopy
from pathlib import Path

import numpy as np

DTYPE = {5120: "i1", 5121: "u1", 5122: "<i2", 5123: "<u2", 5125: "<u4", 5126: "<f4"}
WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}
MASTERS = {
    "mimi_3d": "mimi/mimi.vrm",
    "mimi_h35_atelier": "mimi/tripo_h35/polished/Mimi-H35-polished.vrm",
    "mimi_tripo_h35": "mimi/tripo_h35/Mimi-H35.vrm",
    "siro_ii_atlas": "siro_ii/atlas.vrm",
    "siro_sky_courier": "siro/siro.vrm",
}


# The masters name each component. Faces, fingers and the letter seal
# keep more geometry than large patches of hair and fabric. Larger values
# permit more error. Zero leaves a component untouched.
PART_LIMITS = {
    "Atlas 01": 0.0020,
    "Atlas 02": 0.0013,
    "Atlas 03": 0.022,
    "Atlas 04": 0.013,
    "Atlas 05": 0.008,
    "Atlas 06": 0.012,
    "Atlas 07": 0.0035,
    "Atlas 08": 0.018,
    "Atlas 09": 0.0065,
    "Atlas 10": 0.010,
    "Atlas 11": 0.014,
    "Atlas 12": 0.013,
    "Atlas 13": 0.009,
    "Atlas 14": 0.0,
    "Atlas 15": 0.012,
    "M01": 0.00185,
    "M02": 0.0013,
    "M03": 0.020,
    "M04": 0.0215,
    "M05": 0.017,
    "M06": 0.012,
    "M07": 0.0095,
    "M08": 0.0035,
    "M09": 0.015,
    "M10": 0.009,
    "M11": 0.018,
}


def surface_limit(name, material):
    if name.startswith("Atlas 09") and material.endswith("hide"):
        # Simplify the leather. Keep the compass engraved on the clasp.
        return 0.018
    if name.startswith("08 · Siro"):
        return 0.0
    if name.startswith("02 · Siro"):
        return 0.0013
    if name.startswith(("01 · Siro", "MimiH35")):
        return 0.0035
    return PART_LIMITS.get(name.split(" · ")[0], 0.008)


def simplifier(library):
    lib = c.CDLL(library or ctypes.util.find_library("meshoptimizer") or "libmeshoptimizer.so.2d")
    fn = lib.meshopt_simplifyWithAttributes
    ptr, size = c.c_void_p, c.c_size_t
    fn.argtypes = [
        ptr,
        ptr,
        size,
        ptr,
        size,
        size,
        ptr,
        size,
        ptr,
        size,
        ptr,
        size,
        c.c_float,
        c.c_uint,
        c.POINTER(c.c_float),
    ]
    fn.restype = size
    return fn


class Model:
    def __init__(self, data):
        header, version, total, length, chunk = struct.unpack_from("<4sIII4s", data)
        if (header, version, total, chunk) != (b"glTF", 2, len(data), b"JSON"):
            raise ValueError("Expected a GLB 2 VRM master")
        self.gltf = json.loads(data[20 : 20 + length])
        if self.gltf.get("animations") or len(self.gltf["buffers"]) != 1:
            raise ValueError("Use a project master with a single buffer and external clips")
        start = 28 + length
        self.views = self.gltf["bufferViews"]
        self.accessors = self.gltf["accessors"]
        self.blocks = []
        for view in self.views:
            if "byteStride" in view or view.get("buffer", 0):
                raise ValueError("Export tightly packed, embedded arrays first")
            offset = start + view.get("byteOffset", 0)
            self.blocks.append(data[offset : offset + view["byteLength"]])
        if any(a.get("byteOffset", 0) for a in self.accessors):
            raise ValueError("Shared/interleaved attribute data is not supported")
        used = Counter(a["bufferView"] for a in self.accessors if "bufferView" in a)
        if max(used.values()) != 1:
            raise ValueError("Expected independent vertex views")
        self.surfaces = [(mesh, part) for mesh in self.gltf["meshes"] for part in mesh["primitives"]]
        if any(part.get("mode", 4) != 4 for _, part in self.surfaces):
            raise ValueError("Triangulate the master first")
        self.indices = Counter(p["indices"] for _, p in self.surfaces)

    def array(self, idx):
        a = self.accessors[idx]
        return np.frombuffer(self.blocks[a["bufferView"]], DTYPE[a["componentType"]]).reshape(
            a["count"], WIDTH[a["type"]]
        )

    def step(self, mesh, part, target, simplify, tolerance):
        old_index = part["indices"]
        src = np.ascontiguousarray(self.array(old_index).flatten(), dtype=np.uint32)
        if len(src) <= target * 3:
            return len(src) // 3, 0
        attrs = part["attributes"]
        position = np.ascontiguousarray(self.array(attrs["POSITION"]), dtype=np.float32)
        if src.max() >= len(position) or not np.isfinite(position).all():
            raise ValueError("Invalid mesh")
        # A normal seam, a folded texture or a fast moving eyelid deserve
        # more detail than a flat patch of fabric at the same screen size.
        columns, weights = [], []
        for semantic, importance in (("NORMAL", 0.014), ("TEXCOORD_0", 0.026)):
            if semantic in attrs:
                values = self.array(attrs[semantic]).astype(np.float32)
                columns.append(values)
                weights.extend([importance] * values.shape[1])
        if "COLOR_0" in attrs:
            colors = self.array(attrs["COLOR_0"])[:, :3]
            maximum = np.iinfo(colors.dtype).max if colors.dtype.kind == "u" else 1.0
            columns.append(colors.astype(np.float32) / maximum)
            weights.extend([0.042] * 3)
        morphs = {idx for t in part.get("targets", []) for idx in t.values()}
        moving = np.zeros(len(position), np.float32)
        for t in part.get("targets", []):
            idx = t["POSITION"]
            a = self.accessors[idx]
            if "sparse" in a:
                spec = a["sparse"]
                keys = self.sparse_indices(spec)
                offset = np.frombuffer(self.blocks[spec["values"]["bufferView"]], "<f4").reshape(-1, 3)
                moving[keys] = np.maximum(moving[keys], np.linalg.norm(offset, axis=1))
            elif "bufferView" in a:
                moving = np.maximum(moving, np.linalg.norm(self.array(idx), axis=1))
        if np.any(moving):
            columns.append(moving[:, None])
            weights.append(1.7)
        if "WEIGHTS_0" in attrs:
            values = self.array(attrs["WEIGHTS_0"])
            if values.dtype.kind == "f":
                # Compare actual skin influences. Sorting weights alone
                # conflates rigid bindings to different bones.
                joints = self.array(attrs["JOINTS_0"]).astype(np.float32)
                binding = np.stack(
                    [np.sum(values * np.sin(joints * k), axis=1) for k in (1.7, 2.91, 5.38)], axis=1
                )
                columns.append(binding)
                weights.extend([0.018] * 3)
        attributes = np.ascontiguousarray(np.hstack(columns), np.float32)
        weights = np.asarray(weights, np.float32)
        out = np.empty_like(src)
        error = c.c_float()
        amount = simplify(
            out.ctypes.data,
            src.ctypes.data,
            len(src),
            position.ctypes.data,
            len(position),
            12,
            attributes.ctypes.data,
            attributes.strides[0],
            weights.ctypes.data,
            len(weights),
            None,
            target * 3,
            tolerance,
            0,
            c.byref(error),
        )
        if not amount or amount % 3:
            raise ValueError(f"Cannot simplify {mesh.get('name')}")
        kept, compact = np.unique(out[:amount], return_inverse=True)
        if len(kept) == len(position) and amount == len(src):
            return amount // 3, error.value
        # Several materials can share identical topology in the master.
        # Separate that index stream before changing it for this surface.
        if self.indices[old_index] > 1:
            self.indices[old_index] -= 1
            replacement = deepcopy(self.accessors[old_index])
            self.views.append(deepcopy(self.views[replacement["bufferView"]]))
            self.blocks.append(b"")
            replacement["bufferView"] = len(self.blocks) - 1
            part["indices"] = len(self.accessors)
            self.accessors.append(replacement)
        self.store(part["indices"], compact[:, None])
        for index in set(attrs.values()) | morphs:
            a = self.accessors[index]
            if a["count"] != len(position):
                raise ValueError("Attribute shared across incompatible surfaces")
            if "sparse" in a:
                spec = a["sparse"]
                keys = self.sparse_indices(spec)
                matched = np.isin(keys, kept)
                ids = np.searchsorted(kept, keys[matched])
                values = np.frombuffer(
                    self.blocks[spec["values"]["bufferView"]], DTYPE[a["componentType"]]
                ).reshape(spec["count"], WIDTH[a["type"]])[matched]
                if not len(ids):
                    ids = np.array([0])
                    values = np.zeros((1, WIDTH[a["type"]]), DTYPE[a["componentType"]])
                self.blocks[spec["values"]["bufferView"]] = values.tobytes()
                self.blocks[spec["indices"]["bufferView"]] = ids.astype(keys.dtype).tobytes()
                spec["count"] = len(ids)
                self.bounds(a, np.vstack([values, np.zeros((1, values.shape[1]))]))
            if "bufferView" in a:
                self.store(index, self.array(index)[kept])
            a["count"] = len(kept)
        return amount // 3, error.value

    def sparse_indices(self, spec):
        ref = spec["indices"]
        if ref.get("byteOffset") or spec["values"].get("byteOffset"):
            raise ValueError("Use tightly packed morph targets")
        return np.frombuffer(self.blocks[ref["bufferView"]], DTYPE[ref["componentType"]])

    @staticmethod
    def bounds(a, values):
        if "min" in a:
            a["min"] = values.min(axis=0).tolist()
            a["max"] = values.max(axis=0).tolist()

    def store(self, index, values):
        a = self.accessors[index]
        a["count"] = len(values)
        self.blocks[a["bufferView"]] = values.astype(DTYPE[a["componentType"]], copy=False).tobytes()
        self.bounds(a, values)

    def write(self):
        data = bytearray()
        for view, block in zip(self.views, self.blocks, strict=True):
            view["byteOffset"] = len(data)
            view["byteLength"] = len(block)
            data.extend(block)
            data.extend(b"\0" * (-len(data) % 4))
        self.gltf["buffers"][0]["byteLength"] = len(data)
        doc = json.dumps(self.gltf, ensure_ascii=False, separators=(",", ":")).encode()
        doc += b" " * (-len(doc) % 4)
        return (
            struct.pack("<4sIII4s", b"glTF", 2, 28 + len(doc) + len(data), len(doc), b"JSON")
            + doc
            + struct.pack("<I4s", len(data), b"BIN\0")
            + data
        )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--masters",
        type=Path,
        default=Path(__file__).resolve().parents[2] / "test_3d",
        help="Directory of full-resolution project VRMs",
    )
    parser.add_argument("--output", type=Path, required=True, help="New review directory")
    parser.add_argument("--triangles", type=int, help="Override the per-avatar triangle target")
    parser.add_argument(
        "--tolerance", type=float, help="Override all per-part budgets for a comparison build"
    )
    parser.add_argument("--library", help="Path to libmeshoptimizer.so.0.22")
    args = parser.parse_args()
    simplify = simplifier(args.library)
    args.output.mkdir(parents=True, exist_ok=False)
    log = {}
    for stem, relative in MASTERS.items():
        path = args.masters / relative
        if not path.is_file():
            continue
        vrm = Model(path.read_bytes())
        tally = [vrm.accessors[p["indices"]]["count"] // 3 for _, p in vrm.surfaces]
        target = (
            args.triangles
            if args.triangles is not None
            else (16800 if stem in {"mimi_3d", "siro_ii_atlas"} else 21000)
        )
        if sum(tally) <= target:
            raise ValueError("Start with a full-resolution master.")
        if stem == "mimi_h35_atelier":
            # An alternate fabric colour in the desktop edition. Leave skin,
            # textures and the separate H35 master untouched.
            for material in vrm.gltf["materials"]:
                if material.get("name") == "Linen · Ivory":
                    material["name"] = "Linen · Wisteria"
                    material["pbrMetallicRoughness"]["baseColorFactor"] = [0.52, 0.48, 0.96, 1]
        details = []
        for (mesh, part), n in zip(vrm.surfaces, tally, strict=True):
            # Preserve the small highlights, pupils and instrument details.
            goal = max(70, round(n * target / sum(tally)))
            material = vrm.gltf["materials"][part["material"]].get("name", "")
            tolerance = surface_limit(mesh["name"], material) if args.tolerance is None else args.tolerance
            count, error = vrm.step(mesh, part, goal if tolerance else n, simplify, tolerance)
            details.append({"mesh": mesh.get("name", ""), "before": n, "after": count, "error": error})
        total = sum(item["after"] for item in details)
        dest = args.output / (stem + ".vrm")
        dest.write_bytes(vrm.write())
        log[stem] = {"before": sum(tally), "after": total, "surfaces": details}
        print(stem, sum(tally), "→", total, flush=True)
    (args.output / "meshes.json").write_text(
        json.dumps(log, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )


if __name__ == "__main__":
    main()
