#!/usr/bin/env python3
"""Generate the Hex & Dice terrain tiles.

Run from the repository root:

    python3 tools/generate_terrain.py

Requires Pillow and NumPy.

Every terrain tile is a 64x64 pointy-top hexagon (radius 32, matching the
game's ``HexLayout(32.0)``), drawn natively at 64px so that textures, dithering
and lighting stay crisp at 1:1 screen pixels.  Two variants are produced per
terrain (``plains.png`` + ``plains_b.png``); the client picks one per hex from
a deterministic hash of its cube coordinates so large maps do not look tiled.

The art direction is a gritty sci-fi battlefield ("StarCraft"-style): dry
olive savanna, dark conifer canopy, weathered highland ridges, deep teal water
and slate peaks with snow.  All tiles get a bevelled rim (lit top-left, shaded
bottom-right) so the hex grid reads as physical terrain relief.
"""

from __future__ import annotations

import math
import os

import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SPRITE_DIR = os.path.join(ROOT, "client", "assets", "images", "sprites")

SIZE = 64
R = SIZE / 2.0
CX = CY = SIZE / 2.0

BAYER4 = (
    np.array(
        [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]],
        dtype=np.float32,
    )
    / 16.0
)


def hex_vertices() -> list[tuple[float, float]]:
    return [
        (
            CX + R * math.cos(math.radians(-90 + 60 * i)),
            CY + R * math.sin(math.radians(-90 + 60 * i)),
        )
        for i in range(6)
    ]


def hex_mask() -> np.ndarray:
    """Boolean mask of pixels whose centre lies inside the pointy-top hex."""
    verts = hex_vertices()
    ys, xs = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32)
    px = xs + 0.5
    py = ys + 0.5
    inside = np.zeros((SIZE, SIZE), dtype=bool)
    n = len(verts)
    for i in range(n):
        x1, y1 = verts[i]
        x2, y2 = verts[(i + 1) % n]
        cond = (y1 > py) != (y2 > py)
        with np.errstate(divide="ignore", invalid="ignore"):
            xint = (x2 - x1) * (py - y1) / (y2 - y1) + x1
        inside ^= cond & (px < xint)
    return inside


MASK = hex_mask()


def neighbour_outside(mask: np.ndarray) -> np.ndarray:
    pad = np.pad(mask, 1, mode="constant", constant_values=False)
    up = pad[:-2, 1:-1]
    down = pad[2:, 1:-1]
    left = pad[1:-1, :-2]
    right = pad[1:-1, 2:]
    return ~(up & down & left & right)


def edge_rings() -> tuple[np.ndarray, np.ndarray]:
    ring1 = MASK & neighbour_outside(MASK)
    inner = MASK & ~ring1
    ring2 = inner & neighbour_outside(inner)
    return ring1, ring2


RING1, RING2 = edge_rings()


# --------------------------------------------------------------------------
# procedural texture helpers
# --------------------------------------------------------------------------


def smooth(t: np.ndarray) -> np.ndarray:
    return t * t * (3.0 - 2.0 * t)


def value_noise(cells: int, rng: np.random.Generator) -> np.ndarray:
    """Smooth value noise in [0, 1], shape (SIZE, SIZE)."""
    grid = rng.random((cells + 1, cells + 1)).astype(np.float32)
    ys, xs = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32)
    y = ys / SIZE * cells
    x = xs / SIZE * cells
    y0 = np.floor(y).astype(int)
    x0 = np.floor(x).astype(int)
    fy = smooth(y - y0)
    fx = smooth(x - x0)
    v00 = grid[y0, x0]
    v10 = grid[y0, x0 + 1]
    v01 = grid[y0 + 1, x0]
    v11 = grid[y0 + 1, x0 + 1]
    return (v00 * (1 - fx) + v10 * fx) * (1 - fy) + (v01 * (1 - fx) + v11 * fx) * fy


def fbm(
    rng: np.random.Generator,
    cells: tuple[int, ...] = (2, 4, 8),
    weights: tuple[float, ...] = (0.55, 0.3, 0.15),
) -> np.ndarray:
    out = np.zeros((SIZE, SIZE), dtype=np.float32)
    for c, w in zip(cells, weights):
        out += w * value_noise(c, rng)
    return out


def ramp(value: np.ndarray, colors: list[tuple[int, int, int]], dither: float = 0.55) -> np.ndarray:
    """Map [0, 1] values onto a colour ramp with ordered dithering."""
    n = len(colors)
    palette = np.array(colors, dtype=np.float32)
    ys, xs = np.mgrid[0:SIZE, 0:SIZE]
    thr = BAYER4[ys % 4, xs % 4] - 0.5
    idx = np.floor(np.clip(value, 0.0, 1.0) * (n - 1) + thr * dither + 0.5)
    idx = np.clip(idx, 0, n - 1).astype(int)
    return palette[idx]


def blend_over(base: np.ndarray, overlay: Image.Image, mask: np.ndarray | None = None) -> np.ndarray:
    """Composite an RGBA PIL image over the float RGB base."""
    arr = np.asarray(overlay, dtype=np.float32)
    alpha = arr[:, :, 3:4] / 255.0
    if mask is not None:
        alpha = alpha * mask[:, :, None]
    return base * (1.0 - alpha) + arr[:, :, :3] * alpha


def finish(rgb: np.ndarray) -> Image.Image:
    """Apply the hex rim bevel, clip to the hex mask and return an RGBA image."""
    out = rgb.copy()

    ys, xs = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32)
    dx = (xs + 0.5 - CX) / R
    dy = (ys + 0.5 - CY) / R
    length = np.sqrt(dx * dx + dy * dy) + 1e-6
    nx = dx / length
    ny = dy / length
    # Light from the upper-left.
    ndotl = np.clip(nx * -0.7071 + ny * -0.7071, -1.0, 1.0)

    rim1 = 0.80 + 0.20 * np.clip(ndotl, 0, 1) - 0.14 * np.clip(-ndotl, 0, 1)
    rim2 = 1.0 + 0.06 * ndotl
    out[RING1] *= rim1[RING1, None]
    out[RING2] *= rim2[RING2, None]
    out = np.clip(out, 0.0, 255.0)

    rgba = np.zeros((SIZE, SIZE, 4), dtype=np.uint8)
    rgba[:, :, :3] = out.astype(np.uint8)
    rgba[:, :, 3] = np.where(MASK, 255, 0).astype(np.uint8)
    return Image.fromarray(rgba, "RGBA")


# --------------------------------------------------------------------------
# palettes (dark -> light)
# --------------------------------------------------------------------------

PLAINS_RAMP = [
    (50, 56, 28),
    (66, 73, 34),
    (84, 90, 40),
    (102, 105, 46),
    (122, 120, 54),
    (144, 134, 64),
    (170, 154, 82),
]

FOREST_RAMP = [
    (14, 30, 20),
    (22, 46, 26),
    (32, 64, 32),
    (44, 84, 40),
    (58, 106, 48),
    (78, 130, 60),
    (106, 154, 78),
]

HILLS_RAMP = [
    (48, 37, 26),
    (66, 51, 34),
    (86, 66, 42),
    (108, 84, 52),
    (132, 104, 64),
    (158, 128, 82),
    (188, 158, 106),
]

WATER_RAMP = [
    (10, 38, 58),
    (14, 52, 78),
    (20, 68, 98),
    (28, 86, 120),
    (38, 106, 144),
    (54, 130, 168),
    (82, 158, 192),
    (126, 194, 218),
]

MOUNTAIN_RAMP = [
    (28, 30, 40),
    (40, 43, 56),
    (56, 60, 76),
    (76, 82, 98),
    (100, 106, 122),
    (130, 136, 150),
    (168, 176, 188),
    (214, 222, 232),
]

SNOW = (236, 241, 248)
SNOW_HI = (255, 255, 255)
SNOW_SH = (176, 190, 208)


def _interior_points(rng: np.random.Generator, count: int, margin: int = 8, min_gap: int = 6):
    """Random points inside the hex, kept away from the rim."""
    pts: list[tuple[int, int]] = []
    attempts = 0
    while len(pts) < count and attempts < 600:
        attempts += 1
        x = int(rng.integers(margin, SIZE - margin))
        y = int(rng.integers(margin, SIZE - margin))
        if not MASK[y, x] or RING1[y, x] or RING2[y, x]:
            continue
        if any((x - px) ** 2 + (y - py) ** 2 < min_gap**2 for px, py in pts):
            continue
        pts.append((x, y))
    return pts


# --------------------------------------------------------------------------
# terrain painters
# --------------------------------------------------------------------------


def paint_plains(seed: int, variant: int) -> Image.Image:
    """Dry olive steppe: dusty patches, grass tufts, pebbles and cracks."""
    rng = np.random.default_rng(seed)
    textures = fbm(rng, (3, 6, 12), (0.45, 0.30, 0.25))
    dryness = value_noise(2, rng)
    value = 0.15 + 0.60 * textures + 0.30 * dryness
    rgb = ramp(value, PLAINS_RAMP)

    overlay = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    d = ImageDraw.Draw(overlay)

    # Broad dirt / straw patches with dithered edges.
    for cx, cy, rad, tone in [
        (rng.integers(14, 50), rng.integers(14, 50), rng.integers(5, 8), "dry"),
        (rng.integers(14, 50), rng.integers(14, 50), rng.integers(4, 7), "dirt"),
    ]:
        for yy in range(max(0, cy - rad), min(SIZE, cy + rad + 1)):
            for xx in range(max(0, cx - rad), min(SIZE, cx + rad + 1)):
                if not MASK[yy, xx]:
                    continue
                dist = math.hypot(xx - cx, yy - cy)
                if dist > rad:
                    continue
                if (xx + yy) % 2 == 0 and dist > rad - 1.5:
                    continue
                if tone == "dry":
                    c = (150, 136, 76, 70 if dist > rad - 2 else 95)
                else:
                    c = (104, 84, 50, 80 if dist > rad - 2 else 110)
                overlay.putpixel((xx, yy), c)

    # Grass tufts: three blades with a dark root.
    for x, y in _interior_points(rng, 6 + variant, margin=9, min_gap=7):
        dark = (58, 66, 30, 235)
        mid = (108, 112, 48, 235)
        hi = (170, 156, 82, 240)
        d.point((x, y + 1), dark)
        d.point((x - 1, y + 1), dark)
        d.point((x + 1, y + 1), dark)
        d.line((x, y, x, y - 2), mid)
        d.line((x - 1, y, x - 2, y - 2), mid)
        d.line((x + 1, y, x + 2, y - 1), mid)
        d.point((x, y - 2), hi)
        d.point((x - 2, y - 2), hi)

    # Pebbles.
    for x, y in _interior_points(rng, 2 + variant, margin=10, min_gap=8):
        d.ellipse((x - 1, y - 1, x + 1, y + 1), fill=(70, 62, 42, 255))
        d.point((x - 1, y - 1), (148, 138, 98, 255))
        d.point((x, y + 1), (48, 46, 32, 255))

    # Dry cracks: short jagged dark lines.
    for x, y in _interior_points(rng, 1 + variant, margin=11, min_gap=10):
        pts = [(x, y)]
        for step in range(4 + variant):
            x += int(rng.choice([-1, 0, 1]))
            y += int(rng.integers(1, 3))
            if 0 <= x < SIZE and 0 <= y < SIZE and MASK[y, x]:
                pts.append((x, y))
        if len(pts) > 1:
            d.line(pts, fill=(56, 54, 34, 160), width=1)

    rgb = blend_over(rgb, overlay, MASK)
    return finish(rgb)


def paint_forest(seed: int, variant: int) -> Image.Image:
    """Dark conifer canopy seen from above: overlapping crowns with lit clumps."""
    rng = np.random.default_rng(seed)
    under = fbm(rng, (3, 6, 12), (0.5, 0.3, 0.2))
    rgb = ramp(0.05 + 0.34 * under, FOREST_RAMP[:3])

    overlay = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    d = ImageDraw.Draw(overlay)

    if variant == 0:
        crowns = [(18, 22, 11), (43, 24, 12), (25, 45, 10), (49, 46, 9), (34, 34, 8)]
    else:
        crowns = [(17, 25, 10), (37, 18, 11), (49, 36, 11), (23, 46, 11), (41, 48, 9)]

    crown_palettes = [
        ((16, 34, 22), (36, 70, 36), (52, 92, 44), (78, 124, 58), (118, 160, 82)),
        ((18, 38, 24), (42, 78, 40), (60, 100, 48), (88, 132, 64), (128, 170, 92)),
    ]

    def blobby_disk(cx: int, cy: int, rad: float, color, wobble: float, rng2) -> None:
        """Fill a leaf-cluster disk with a ragged edge."""
        for yy in range(int(cy - rad - 2), int(cy + rad + 3)):
            for xx in range(int(cx - rad - 2), int(cx + rad + 3)):
                if not (0 <= xx < SIZE and 0 <= yy < SIZE) or not MASK[yy, xx]:
                    continue
                ang = math.atan2(yy - cy, xx - cx)
                edge = rad + wobble * math.sin(ang * 3 + cx) + wobble * 0.5 * math.sin(ang * 5 + cy)
                if math.hypot(xx - cx, yy - cy) <= edge:
                    overlay.putpixel((xx, yy), color)

    for idx, (cx, cy, rad) in enumerate(sorted(crowns, key=lambda c: -c[1])):
        dark, body, mid, light, hi = crown_palettes[idx % 2]

        # Ground shadow, offset to the lower-right.
        blobby_disk(cx + 2, cy + 3, rad + 1, (10, 22, 15, 168), 1.6, rng)

        # Crown outline and body.
        blobby_disk(cx, cy, rad + 1.2, (*dark, 255), 1.4, rng)
        blobby_disk(cx, cy, rad, (*body, 255), 1.2, rng)

        # Mid-tone layer biased to the upper-left half.
        blobby_disk(cx - 1, cy - 1, rad * 0.72, (*mid, 255), 1.0, rng)

        # Leaf clumps on the lit side.
        for _ in range(4):
            ang = rng.uniform(math.pi * 0.75, math.pi * 1.85)
            dist = rng.uniform(0.15, 0.62) * rad
            lx = int(round(cx + math.cos(ang) * dist))
            ly = int(round(cy + math.sin(ang) * dist))
            r = rng.uniform(1.4, 2.6)
            blobby_disk(lx, ly, r, (*light, 255), 0.5, rng)
            overlay.putpixel((lx - 1, ly - 1), (*hi, 255))

        # A couple of bright needles and deep shadow gaps on the rim.
        for _ in range(3):
            ang = rng.uniform(0, 2 * math.pi)
            dist = rng.uniform(0.55, 0.9) * rad
            px = int(round(cx + math.cos(ang) * dist))
            py = int(round(cy + math.sin(ang) * dist))
            if 0 <= px < SIZE and 0 <= py < SIZE and MASK[py, px]:
                darkness = 190 if math.cos(ang) < 0.2 else 0
                if darkness:
                    overlay.putpixel((px, py), (*dark, darkness))

    rgb = blend_over(rgb, overlay, MASK)
    return finish(rgb)


def paint_hills(seed: int, variant: int) -> Image.Image:
    """Weathered highland ridges with lit crests and shaded slopes."""
    rng = np.random.default_rng(seed)
    textures = fbm(rng, (2, 5, 10), (0.5, 0.3, 0.2))
    rgb = ramp(0.12 + 0.55 * textures, HILLS_RAMP[:5])

    overlay = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    d = ImageDraw.Draw(overlay)

    if variant == 0:
        ridges = [
            [(10, 44), (20, 36), (30, 34), (40, 38), (52, 46)],
            [(16, 30), (24, 24), (34, 24), (44, 29)],
            [(22, 52), (32, 48), (42, 52)],
        ]
    else:
        ridges = [
            [(12, 34), (22, 30), (32, 32), (44, 40), (52, 46)],
            [(18, 44), (28, 40), (38, 42), (48, 48)],
            [(26, 22), (36, 20), (44, 24)],
        ]

    for pts in ridges:
        # Shaded lower slope.
        d.line([(x + 1, y + 2) for x, y in pts], fill=(74, 56, 36, 210), width=3)
        # Body.
        d.line(pts, fill=(156, 124, 78, 255), width=3)
        # Lit crest.
        d.line([(x, y - 1) for x, y in pts], fill=(212, 182, 124, 255), width=1)
        # Brightest highlight pixels on the left part of the crest.
        for x, y in pts[:3]:
            d.point((x, y - 1), (236, 210, 154, 255))
        # Dark contour under the crest for definition.
        d.line([(x, y + 1) for x, y in pts], fill=(80, 60, 40, 205), width=1)

    # Scattered boulders.
    for x, y in _interior_points(rng, 4 + variant, margin=9, min_gap=7):
        r = 1 if rng.random() < 0.6 else 2
        d.ellipse((x - r, y - r, x + r, y + r), fill=(84, 66, 44, 255))
        d.point((x - r, y - r), (196, 172, 122, 255))
        d.point((x, y + r), (56, 44, 30, 255))

    # Sparse dry scrub pixels.
    for x, y in _interior_points(rng, 5, margin=8, min_gap=5):
        d.point((x, y), (96, 104, 52, 200))
        d.point((x + 1, y), (70, 78, 40, 180))

    rgb = blend_over(rgb, overlay, MASK)
    return finish(rgb)


def paint_water(seed: int, variant: int) -> Image.Image:
    """Deep teal sea: layered swells, crests and foam flecks."""
    rng = np.random.default_rng(seed)
    depth = fbm(rng, (2, 5, 9), (0.5, 0.3, 0.2))
    rgb = ramp(0.18 + 0.55 * depth, WATER_RAMP)

    overlay = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    d = ImageDraw.Draw(overlay)

    # Wave crests: short, slightly kinked lighter strokes with a dark trough.
    rows = [12, 20, 28, 36, 44, 52]
    for row_index, row_y in enumerate(rows):
        y_shift = (row_index * 3 + variant * 2) % 5
        count = 3 if row_index % 2 == 0 else 2
        for i in range(count):
            base_x = 10 + ((row_index * 13 + i * 19 + variant * 7) % 38)
            length = 4 + ((row_index + i + variant) % 4)
            y = row_y + y_shift + (i % 2) * 2
            pts = [(base_x, y), (base_x + length // 2, y - 1), (base_x + length, y)]
            # Trough below.
            d.line([(px, py + 2) for px, py in pts], fill=(14, 52, 78, 170), width=1)
            # Crest body and cap.
            d.line(pts, fill=(112, 186, 214, 240), width=1)
            d.point(pts[1], (206, 236, 248, 255))
            d.point((pts[0][0], pts[0][1]), (140, 200, 224, 220))
            # Foam speck trailing the crest.
            fx, fy = base_x - 2, y + 1
            if 0 <= fx < SIZE and 0 <= fy < SIZE and MASK[fy, fx]:
                overlay.putpixel((fx, fy), (200, 236, 248, 170))

    # Small foam dots scattered in the interior.
    for x, y in _interior_points(rng, 5 + variant, margin=9, min_gap=6):
        overlay.putpixel((x, y), (150, 208, 230, 190))
        if rng.random() < 0.5:
            overlay.putpixel((x + 1, y), (108, 180, 212, 160))

    # Subtle light shift band across the tile.
    band = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    bd = ImageDraw.Draw(band)
    for i in range(SIZE):
        y = 26 + i // 3 if variant == 0 else 38 - i // 3
        if 0 <= y < SIZE:
            bd.line((0, y, SIZE - 1, y), fill=(96, 170, 204, 26), width=1)
    overlay = Image.alpha_composite(band, overlay)

    rgb = blend_over(rgb, overlay, MASK)
    return finish(rgb)


def paint_mountain(seed: int, variant: int) -> Image.Image:
    """Slate peaks with jagged snow caps, dark shadow faces and scree."""
    rng = np.random.default_rng(seed)
    textures = fbm(rng, (2, 5, 10), (0.5, 0.3, 0.2))
    rgb = ramp(0.14 + 0.55 * textures, MOUNTAIN_RAMP[:5])

    overlay = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    d = ImageDraw.Draw(overlay)

    def draw_peak(apex: tuple[int, int], left: tuple[int, int], right: tuple[int, int],
                  snow_fraction: float) -> None:
        ax, ay = apex
        lx, ly = left
        rx, ry = right
        # Left lit face (wide, back), then the brighter facet toward the ridge.
        d.polygon([apex, left, right], fill=(92, 100, 118, 255))
        d.polygon([apex, left, (ax, ly)], fill=(112, 120, 138, 255))
        # Right shadow face.
        d.polygon([apex, (ax, ly), right], fill=(56, 60, 76, 255))
        # Dark spur down the ridge line.
        d.line([apex, (ax, ly)], fill=(40, 44, 58, 255), width=1)
        # Crevice strokes on the shadow face.
        for i in range(3):
            t = 0.25 + i * 0.22
            px = int(ax + (rx - ax) * t * 0.55)
            py = int(ay + (ly - ay) * t + 6)
            d.line((px, py, px + 3, py + 5), fill=(36, 40, 52, 200), width=1)

        # Snow cap with a jagged lower edge.
        cap_h = (ly - ay) * snow_fraction
        left_cap = (ax + (lx - ax) * snow_fraction * 0.85, ay + cap_h)
        right_cap = (ax + (rx - ax) * snow_fraction * 0.85, ay + cap_h)
        jag = [
            apex,
            (int(left_cap[0]), int(left_cap[1])),
            (int(ax - 5), int(ay + cap_h - 2)),
            (int(ax - 2), int(ay + cap_h + 2)),
            (int(ax), int(ay + cap_h - 1)),
            (int(ax + 2), int(ay + cap_h + 3)),
            (int(ax + 3), int(ay + cap_h - 1)),
            (int(right_cap[0]), int(right_cap[1])),
        ]
        d.polygon(jag, fill=(220, 228, 238, 255))
        # Lit snow facet and highlight.
        d.polygon([apex, (int(left_cap[0]), int(left_cap[1])), (ax, int(ay + cap_h))],
                  fill=(244, 248, 252, 255))
        d.line([(ax, ay + 1), (ax - 1, ay + int(cap_h * 0.6))], fill=SNOW_HI + (255,), width=1)
        # Cool shadow strip on the right edge of the snow.
        d.line([(ax + 1, ay + 2), (int(right_cap[0]) - 1, int(right_cap[1]) - 1)],
               fill=SNOW_SH + (255,), width=1)

    if variant == 0:
        draw_peak((45, 17), (30, 48), (60, 48), 0.42)
        draw_peak((24, 10), (6, 46), (42, 46), 0.46)
        scree = [(14, 50), (34, 52), (50, 52), (24, 56), (44, 57)]
    else:
        draw_peak((20, 16), (4, 47), (36, 47), 0.42)
        draw_peak((42, 9), (22, 46), (58, 46), 0.46)
        scree = [(12, 52), (30, 52), (48, 50), (22, 57), (40, 57)]

    # Base scree / boulders.
    for sx, sy in scree:
        d.ellipse((sx - 2, sy - 1, sx + 2, sy + 2), fill=(66, 70, 86, 255))
        d.point((sx - 1, sy - 1), (150, 158, 172, 255))
        d.point((sx + 1, sy + 2), (34, 38, 50, 255))

    rgb = blend_over(rgb, overlay, MASK)
    return finish(rgb)


# --------------------------------------------------------------------------
# main
# --------------------------------------------------------------------------

TILES = {
    "plains": (paint_plains, 101),
    "forest": (paint_forest, 202),
    "hills": (paint_hills, 303),
    "water": (paint_water, 404),
    "mountain": (paint_mountain, 505),
}


def main() -> None:
    os.makedirs(SPRITE_DIR, exist_ok=True)
    for name, (painter, base_seed) in TILES.items():
        for variant in (0, 1):
            filename = f"{name}.png" if variant == 0 else f"{name}_b.png"
            painter(base_seed + variant * 17, variant).save(os.path.join(SPRITE_DIR, filename))
            print(f"generated {filename}")


if __name__ == "__main__":
    main()
