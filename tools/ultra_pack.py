"""Bakes Ultra Space's riders, Solgaleo and Lunala, from their glTF binaries (.glb) into Lua data.

    python tools/ultra_pack.py solgaleo=<solgaleo.glb> lunala=<lunala.glb>

The models are Galanodel's (sketchfab.com/Galanodel, CC BY 4.0; the credit is in each file's
asset.extras, copied into the data): blocky pieces moved by node animations, no skinning. Writes
assets/ultra/<key>.png (the model's one texture, as stored) and data/ultra_models.lua:

  [key] = {
    texture = "assets/ultra/<key>.png", credit = { title, author, license, source },
    nodes   = { { parent = i | 0, m = { 16, row-major } | nil, t = {x,y,z}, r = {x,y,z,w}, s = {x,y,z},
                  mesh = k | nil }, ... }   (1-based; parents come before their children)
    meshes  = { { x,y,z, u,v, nx,ny,nz,  ... per triangle corner }, ... }
    anims   = { [name] = { len = seconds, ch = { { node = i, path = "t"|"r"|"s",
                  times = { ... }, values = { ... } }, ... } } }   (linear keys)
  }

An animation's name drops the model's own prefix ("solgaleo_run" -> "run"). glTF is Y-up, as our 3D.
"""
import json
import os
import shutil
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
COMP = {5126: ("f", 4), 5125: ("I", 4), 5123: ("H", 2), 5121: ("B", 1)}
WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


def read_glb(path):
    b = open(path, "rb").read()
    magic, _, _ = struct.unpack_from("<4sII", b, 0)
    if magic != b"glTF":
        raise SystemExit("%s: not a glTF binary" % path)
    jlen = struct.unpack_from("<I", b, 12)[0]
    j = json.loads(b[20:20 + jlen])
    blen = struct.unpack_from("<I", b, 20 + jlen)[0]
    binc = b[28 + jlen:28 + jlen + blen]
    return j, binc


def accessor(j, binc, i):
    a = j["accessors"][i]
    if "sparse" in a:
        raise SystemExit("sparse accessors are not handled")
    bv = j["bufferViews"][a["bufferView"]]
    fmt, size = COMP[a["componentType"]]
    n = WIDTH[a["type"]]
    stride = bv.get("byteStride") or size * n
    base = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    out = []
    for k in range(a["count"]):
        out.extend(struct.unpack_from("<" + fmt * n, binc, base + k * stride))
    return out, n


def num(x):
    if abs(x) < 1e-7:
        return "0"
    s = "%.5g" % x
    return s


def lua_list(xs):
    return "{ " + ", ".join(num(x) for x in xs) + " }"


def bake(key, path):
    j, binc = read_glb(path)
    extras = (j.get("asset") or {}).get("extras") or {}
    nodes = j["nodes"]
    # parents first: a walk from the scene's roots
    parent = {}
    for i, n in enumerate(nodes):
        for c in n.get("children", []):
            parent[c] = i
    order = []

    def walk(i):
        order.append(i)
        for c in nodes[i].get("children", []):
            walk(c)

    for r in j["scenes"][j.get("scene", 0)]["nodes"]:
        walk(r)
    newi = {old: k + 1 for k, old in enumerate(order)}

    meshes, meshOf = [], {}
    for mi, m in enumerate(j["meshes"]):
        v = []
        for p in m["primitives"]:
            if p.get("mode", 4) != 4:
                raise SystemExit("%s: only triangle lists are handled" % path)
            pos, _ = accessor(j, binc, p["attributes"]["POSITION"])
            nor, _ = accessor(j, binc, p["attributes"]["NORMAL"])
            uv, _ = accessor(j, binc, p["attributes"]["TEXCOORD_0"])
            idx, _ = accessor(j, binc, p["indices"])
            for ix in idx:
                v += pos[ix * 3:ix * 3 + 3] + uv[ix * 2:ix * 2 + 2] + nor[ix * 3:ix * 3 + 3]
        meshOf[mi] = len(meshes) + 1
        meshes.append(v)

    out_nodes = []
    for old in order:
        n = nodes[old]
        row = {"parent": newi.get(parent.get(old), 0)}
        if "matrix" in n:
            c = n["matrix"]  # column-major
            row["m"] = [c[col * 4 + r] for r in range(4) for col in range(4)]
        row["t"] = n.get("translation", [0, 0, 0])
        row["r"] = n.get("rotation", [0, 0, 0, 1])
        row["s"] = n.get("scale", [1, 1, 1])
        if "mesh" in n:
            row["mesh"] = meshOf[n["mesh"]]
        out_nodes.append(row)

    anims = {}
    for a in j.get("animations", []):
        name = a.get("name") or "anim%d" % len(anims)
        if name.lower().startswith(key + "_"):
            name = name[len(key) + 1:]
        chans, length = [], 0.0
        for ch in a["channels"]:
            s = a["samplers"][ch["sampler"]]
            if s.get("interpolation", "LINEAR") != "LINEAR":
                raise SystemExit("%s: %s keys are not handled" % (path, s.get("interpolation")))
            times, _ = accessor(j, binc, s["input"])
            vals, _ = accessor(j, binc, s["output"])
            length = max(length, times[-1])
            path_ = {"translation": "t", "rotation": "r", "scale": "s"}.get(ch["target"]["path"])
            if path_ is None:
                continue
            chans.append((newi[ch["target"]["node"]], path_, times, vals))
        anims[name] = (length, chans)

    img = j["images"][0]
    bv = j["bufferViews"][img["bufferView"]]
    png = binc[bv.get("byteOffset", 0):bv.get("byteOffset", 0) + bv["byteLength"]]
    os.makedirs(os.path.join(ROOT, "assets", "ultra"), exist_ok=True)
    with open(os.path.join(ROOT, "assets", "ultra", key + ".png"), "wb") as f:
        f.write(png)

    L = []
    L.append("  %s = {" % key)
    L.append('    texture = "assets/ultra/%s.png",' % key)
    L.append("    credit = { title = %s, author = %s, license = %s, source = %s }," % tuple(
        json.dumps(extras.get(k, "")) for k in ("title", "author", "license", "source")))
    L.append("    nodes = {")
    for r in out_nodes:
        parts = ["parent = %d" % r["parent"]]
        if "m" in r:
            parts.append("m = " + lua_list(r["m"]))
        parts += ["t = " + lua_list(r["t"]), "r = " + lua_list(r["r"]), "s = " + lua_list(r["s"])]
        if "mesh" in r:
            parts.append("mesh = %d" % r["mesh"])
        L.append("      { " + ", ".join(parts) + " },")
    L.append("    },")
    L.append("    meshes = {")
    for v in meshes:
        L.append("      " + lua_list(v) + ",")
    L.append("    },")
    L.append("    anims = {")
    for name in sorted(anims):
        length, chans = anims[name]
        L.append("      %s = { len = %s, ch = {" % (name, num(length)))
        for node, p, times, vals in chans:
            L.append('        { node = %d, path = "%s", times = %s, values = %s },' % (
                node, p, lua_list(times), lua_list(vals)))
        L.append("      } },")
    L.append("    },")
    L.append("  },")
    tris = sum(len(v) // 24 for v in meshes)
    print("%s: %d nodes, %d pieces, %d triangles, animations %s" % (
        key, len(out_nodes), len(meshes), tris, ", ".join(sorted(anims))))
    return "\n".join(L)


def main(args):
    if not args:
        raise SystemExit(__doc__)
    parts = []
    for a in args:
        key, _, path = a.partition("=")
        if not path:
            raise SystemExit("give key=<file.glb>")
        parts.append(bake(key, path))
    out = os.path.join(ROOT, "data", "ultra_models.lua")
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write("-- Generated by tools/ultra_pack.py from Galanodel's models (CC BY 4.0); do not edit.\n")
        f.write("return {\n" + "\n".join(parts) + "\n}\n")
    print("wrote", os.path.relpath(out, ROOT), "%.0f KB" % (os.path.getsize(out) / 1024))


if __name__ == "__main__":
    main(sys.argv[1:])
