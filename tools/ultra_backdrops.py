"""Bake the Ultra Beasts' worlds' backdrops (made by Wooble) for the battle.

    python tools/ultra_backdrops.py <dir> [world=horizon ...]

<dir> holds <Name>BG.png (the sky: a wide eye-level panorama) and <Name>Floor.png (a seamless
top-down tile) per world (case, spaces, _ and - ignored), Name one of Sea, Jungle, Forest, Plant, Ruin, Crater, Desert.

The sky: its horizon found (the lowest strong edge across it in its lower half; world=0.95 gives it
as a share of the height instead, measured after a letterbox's dark rows are cut off) and put HORIZON of the way down a picture ASPECT wide - its top
cropped, what lies under the horizon carried on into the haze - then scaled to SKY_H tall:
WoobleView's 3D scene fits a sky by its height (src/scene/render.lua skyPicture) and shows it from
~0.1 of the way down to its horizon, its floor fading into the haze there. The haze: the sky's
colour just over the horizon. The floor: scaled to TILE. Written to assets/ultra/worlds/
<world>_sky.jpg / <world>_ground.jpg and data/ultra_backdrops.lua.
"""
import os
import re
import sys

import numpy as np
from PIL import Image

NAMES = {"sea": "deep_sea", "deepsea": "deep_sea", "jungle": "jungle", "forest": "forest",
         "plant": "plant", "ruin": "ruin", "crater": "crater", "desert": "desert"}
HORIZON = 0.40
ASPECT = 2.25
SKY_H = 960
TILE = 1024
QUALITY = 90
DARK = 12
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def find_horizon(a):
    """The row under the lowest strong edge across the sky's lower half."""
    rows = a.mean(axis=1)
    h = rows.shape[0]
    diff = np.abs(np.diff(rows, axis=0)).sum(axis=1)
    # (smoothed over a few rows, so a soft edge counts whole)
    k = max(1, h // 300)
    diff = np.convolve(diff, np.ones(k * 2 + 1) / (k * 2 + 1), mode="same")
    lo = h // 2
    seg = diff[lo:]
    strong = seg.max() * 0.6
    idx = np.where(seg >= strong)[0]
    return lo + int(idx.max()) + 1


def bake_sky(path, world, given):
    img = Image.open(path).convert("RGB")
    a = np.asarray(img).astype(np.float32)
    # (a letterbox's dark rows at the top and foot cut off first)
    rows = a.mean(axis=(1, 2))
    t, b = 0, len(rows)
    while t < b and rows[t] < DARK:
        t += 1
    while b > t and rows[b - 1] < DARK:
        b -= 1
    if t or b < len(rows):
        print(f"{world}: letterbox cut, rows {t}..{b} kept of {len(rows)}")
    a = a[t:b]
    h, w = a.shape[0], a.shape[1]
    hz = int(round(given * h)) if given else find_horizon(a)
    out_h = int(round(w / ASPECT))
    top = hz - int(round(HORIZON * out_h))
    canvas = np.zeros((out_h, w, 3), np.float32)
    # (the sky over the horizon; a sky too short for the crop repeats its top row upward)
    for y in range(out_h):
        sy = top + y
        if sy < 0:
            canvas[y] = a[0]
        elif sy < h:
            canvas[y] = a[sy]
    # (the haze: just over the horizon, the colour the floor fades into)
    band = a[max(0, hz - max(4, h // 60)):hz]
    haze = band.reshape(-1, 3).mean(axis=0) / 255.0
    # (under the horizon - hidden by the floor, but its dissolve shows the top of it - its rows on
    # into the haze)
    below = out_h - (hz - top)
    last = a[min(h - 1, hz):min(h, hz + 24)].mean(axis=0)
    for i in range(max(0, below)):
        y = hz - top + i
        if y < 0 or y >= out_h:
            continue
        sy = hz + i
        row = a[sy] if sy < h else last
        k = min(1.0, i / max(1.0, out_h * 0.08))
        canvas[y] = row * (1 - k) + haze * 255.0 * k
    sky = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8))
    sky = sky.resize((int(round(SKY_H * ASPECT)), SKY_H), Image.LANCZOS)
    out = os.path.join(ROOT, "assets", "ultra", "worlds", world + "_sky.jpg")
    sky.save(out, quality=QUALITY, optimize=True)
    print(f"{world}: sky {w}x{h}, horizon at row {hz} ({hz / h:.3f}), cropped {max(0, top)} rows "
          f"-> {sky.size[0]}x{sky.size[1]}, haze {tuple(round(float(c), 3) for c in haze)}")
    return haze


def bake_floor(path, world):
    img = Image.open(path).convert("RGB").resize((TILE, TILE), Image.LANCZOS)
    out = os.path.join(ROOT, "assets", "ultra", "worlds", world + "_ground.jpg")
    img.save(out, quality=QUALITY, optimize=True)
    a = np.asarray(img).astype(np.float32) / 255.0
    return a.reshape(-1, 3).mean(axis=0)


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(1)
    src = sys.argv[1]
    given = {}
    for arg in sys.argv[2:]:
        k, _, v = arg.partition("=")
        given[k] = float(v)
    os.makedirs(os.path.join(ROOT, "assets", "ultra", "worlds"), exist_ok=True)
    data_path = os.path.join(ROOT, "data", "ultra_backdrops.lua")
    rows = {}
    # (worlds baked before, kept unless baked again)
    if os.path.exists(data_path):
        with open(data_path, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line.startswith("B.") and "=" in line:
                    rows[line[2:line.index(" ")]] = line
    def squash(n):
        return re.sub(r"[\s_\-]+", "", n.lower())

    for name in sorted(os.listdir(src)):
        low = squash(name)
        if not low.endswith("bg.png"):
            continue
        world = NAMES.get(low[:-6])
        if not world:
            print("skipped (unknown world):", name)
            continue
        floor = None
        for cand in os.listdir(src):
            if squash(cand) == low[:-6] + "floor.png":
                floor = os.path.join(src, cand)
        if not floor:
            print("skipped (no floor):", name)
            continue
        haze = bake_sky(os.path.join(src, name), world, given.get(world))
        ground = bake_floor(floor, world)
        print(f"{world}: floor -> {TILE}x{TILE}, mean {tuple(round(float(c), 3) for c in ground)}")
        hz = ", ".join(f"{c:.3f}" for c in haze)
        rows[world] = (f'B.{world} = {{ sky = "assets/ultra/worlds/{world}_sky.jpg", '
                       f'ground = "assets/ultra/worlds/{world}_ground.jpg", haze = {{ {hz} }}, '
                       f'light = {{ 1, 1, 1 }}, horizon = {HORIZON} }}')
    with open(data_path, "w", encoding="utf-8", newline="\n") as f:
        f.write("-- The Ultra Beasts' worlds' backdrops, made by Wooble (Midjourney), baked by\n")
        f.write("-- tools/ultra_backdrops.py: per world the sky picture (its horizon `horizon` of the way\n")
        f.write("-- down), the floor's tile, the haze the floor fades into, the floor's light. A world\n")
        f.write("-- without one is painted (src/ultra_worlds.lua).\n")
        f.write("local B = {}\n")
        for world in sorted(rows):
            f.write(rows[world] + "\n")
        f.write("return B\n")
    print("wrote", data_path)


if __name__ == "__main__":
    main()
