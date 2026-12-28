#!/usr/bin/env python3
"""Regenerate the Hex & Dice unit and structure sprites.

Run from the repository root:

    python3 tools/generate_sprites.py

Requires Pillow (``pip install Pillow``).

All sprites are 32x32 RGBA pixel art drawn in grayscale: the Flame components
tint them with the team colour at render time (``BlendMode.modulate``), so
white becomes the team colour and grey shades become darker team tones.  The
art direction is a gritty sci-fi battlefield in the mood of classic RTS games:

* **Marine** — bulky powered-armour infantry with oversized pauldrons, visor
  slit and a gauss rifle.
* **Sniper** — slim hooded marksman with a cloak and a long scoped rifle.
* **Hoverbike** — low wedge-shaped hover sled with thruster pods and a rider.
* **Mech** — tall bipedal walker with twin arm cannons and a cockpit sensor.
* **Outpost** — sloped concrete pillbox with firing slits, antenna and beacon.
* **Command Center** — command dome flanked by fuel tanks, with a gate.
* **HQ** — twin-tower fortress with crenellations, an emblem and a main gate.

Every sprite gets a 1px dark outline and a soft drop shadow, so units stay
readable on top of any terrain tile.
"""

from __future__ import annotations

import math
import os

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SPRITE_DIR = os.path.join(ROOT, "client", "assets", "images", "sprites")

SIZE = 32

# Grayscale palette (tinted at runtime by the team colour).
PALETTE: dict[str, tuple[int, int, int, int]] = {
    ".": (0, 0, 0, 0),
    "K": (22, 24, 30, 255),      # outline / near-black
    "D": (52, 56, 66, 255),      # gunmetal dark
    "d": (80, 86, 98, 255),      # gunmetal
    "M": (110, 116, 128, 255),   # mid
    "m": (142, 148, 160, 255),   # mid light
    "L": (174, 180, 190, 255),   # light
    "l": (206, 211, 218, 255),   # lighter
    "W": (236, 240, 246, 255),   # near-white
    "X": (255, 255, 255, 255),   # pure white -> team colour
    "_": (6, 8, 12, 105),        # soft drop shadow
}

# Tone ramps from lit (top-left) to shaded (bottom-right).
RAMP_STEEL = ("X", "W", "L", "M")
RAMP_ARMOR = ("X", "l", "m", "M")
RAMP_DARK = ("M", "d", "D", "K")
RAMP_LIGHT = ("l", "L", "m", "d")


def _clamp(value: float, low: float, high: float) -> float:
    return max(low, min(high, value))


class Grid:
    """A 32x32 character canvas with shaded shape helpers."""

    def __init__(self) -> None:
        self.cells = [["." for _ in range(SIZE)] for _ in range(SIZE)]

    # -- low level ---------------------------------------------------------
    def set(self, x: int, y: int, ch: str) -> None:
        if 0 <= x < SIZE and 0 <= y < SIZE:
            self.cells[y][x] = ch

    def get(self, x: int, y: int) -> str:
        if 0 <= x < SIZE and 0 <= y < SIZE:
            return self.cells[y][x]
        return "."

    def rect(self, x0: int, y0: int, x1: int, y1: int, ch: str) -> None:
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                self.set(x, y, ch)

    def hline(self, x0: int, x1: int, y: int, ch: str) -> None:
        for x in range(x0, x1 + 1):
            self.set(x, y, ch)

    def vline(self, x: int, y0: int, y1: int, ch: str) -> None:
        for y in range(y0, y1 + 1):
            self.set(x, y, ch)

    def outline_box(self, x0: int, y0: int, x1: int, y1: int, ch: str = "K") -> None:
        self.hline(x0, x1, y0, ch)
        self.hline(x0, x1, y1, ch)
        self.vline(x0, y0, y1, ch)
        self.vline(x1, y0, y1, ch)

    # -- shaded shapes -----------------------------------------------------
    def _shade(self, x: float, y: float, cx: float, cy: float, rx: float, ry: float,
               ramp: tuple[str, ...]) -> str:
        """Pick a ramp tone from the pixel's position relative to the light."""
        v = ((x - cx) / max(rx, 0.5) + (y - cy) / max(ry, 0.5)) * 0.5
        t = (v + 1.0) * 0.5  # 0 = lit side, 1 = shaded side
        idx = int(_clamp(t * len(ramp), 0, len(ramp) - 1))
        return ramp[idx]

    def blob(self, cx: float, cy: float, rx: float, ry: float, ramp: tuple[str, ...],
             clip: tuple[int, int, int, int] | None = None) -> None:
        for y in range(SIZE):
            for x in range(SIZE):
                if clip is not None and not (clip[0] <= x <= clip[2] and clip[1] <= y <= clip[3]):
                    continue
                if ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1.0:
                    self.set(x, y, self._shade(x, y, cx, cy, rx, ry, ramp))

    def box(self, x0: int, y0: int, x1: int, y1: int, ramp: tuple[str, ...]) -> None:
        cx = (x0 + x1) / 2.0
        cy = (y0 + y1) / 2.0
        rx = max((x1 - x0) / 2.0, 1.0)
        ry = max((y1 - y0) / 2.0, 1.0)
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                self.set(x, y, self._shade(x, y, cx, cy, rx, ry, ramp))

    def poly(self, points: list[tuple[float, float]], ramp: tuple[str, ...]) -> None:
        """Fill a polygon with a shaded ramp."""
        mask = self._poly_mask(points)
        if not mask:
            return
        xs = [p[0] for p in mask]
        ys = [p[1] for p in mask]
        cx = (min(xs) + max(xs)) / 2.0
        cy = (min(ys) + max(ys)) / 2.0
        rx = max((max(xs) - min(xs)) / 2.0, 1.0)
        ry = max((max(ys) - min(ys)) / 2.0, 1.0)
        for x, y in mask:
            self.set(x, y, self._shade(x, y, cx, cy, rx, ry, ramp))

    @staticmethod
    def _poly_mask(points: list[tuple[float, float]]) -> list[tuple[int, int]]:
        """Scanline point-in-polygon rasterisation at pixel centres."""
        result: list[tuple[int, int]] = []
        ys = [p[1] for p in points]
        ymin = max(0, int(math.floor(min(ys))))
        ymax = min(SIZE - 1, int(math.ceil(max(ys))))
        n = len(points)
        for y in range(ymin, ymax + 1):
            py = y + 0.5
            xs: list[float] = []
            for i in range(n):
                x1, y1 = points[i]
                x2, y2 = points[(i + 1) % n]
                if (y1 > py) != (y2 > py):
                    xs.append(x1 + (py - y1) * (x2 - x1) / (y2 - y1))
            xs.sort()
            for i in range(0, len(xs) - 1, 2):
                x_start = max(0, int(math.ceil(xs[i] - 0.5)))
                x_end = min(SIZE - 1, int(math.floor(xs[i + 1] - 0.5)))
                for x in range(x_start, x_end + 1):
                    result.append((x, y))
        return result

    def taper(self, x0: int, x1: int, y0: int, y1: int, inset_top: int,
              inset_bottom: int, ramp: tuple[str, ...]) -> None:
        """A trapezoid whose left/right edges slant linearly between y0 and y1."""
        height = max(y1 - y0, 1)
        for y in range(y0, y1 + 1):
            t = (y - y0) / height
            left = round(x0 + inset_top * (1 - t) - inset_bottom * t)
            right = round(x1 - inset_top * (1 - t) + inset_bottom * t)
            for x in range(left, right + 1):
                cx = (x0 + x1) / 2.0
                cy = (y0 + y1) / 2.0
                rx = max((x1 - x0) / 2.0, 1.0)
                ry = max((y1 - y0) / 2.0, 1.0)
                self.set(x, y, self._shade(x, y, cx, cy, rx, ry, ramp))

    # -- finishing passes --------------------------------------------------
    def outline(self, ch: str = "K") -> None:
        """Add a 1px dark outline around the whole silhouette."""
        filled = [
            [self.cells[y][x] not in (".", "_") for x in range(SIZE)]
            for y in range(SIZE)
        ]
        to_outline: list[tuple[int, int]] = []
        for y in range(SIZE):
            for x in range(SIZE):
                if filled[y][x]:
                    continue
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < SIZE and 0 <= ny < SIZE and filled[ny][nx]:
                        to_outline.append((x, y))
                        break
        for x, y in to_outline:
            self.cells[y][x] = ch

    def shadow(self, cx: float, cy: float, rx: float, ry: float) -> None:
        """Soft ground shadow drawn only on empty cells."""
        for y in range(SIZE):
            for x in range(SIZE):
                if self.cells[y][x] != ".":
                    continue
                if ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1.0:
                    self.cells[y][x] = "_"

    def image(self) -> Image.Image:
        img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
        px = img.load()
        for y in range(SIZE):
            for x in range(SIZE):
                px[x, y] = PALETTE[self.cells[y][x]]
        return img

    def ascii(self) -> str:
        return "\n".join("".join(row) for row in self.cells)


# --------------------------------------------------------------------------
# troops
# --------------------------------------------------------------------------


def marine() -> Grid:
    """Powered-armour infantry: big pauldrons, visor slit, gauss rifle."""
    g = Grid()
    g.shadow(16, 29.8, 11, 2.2)

    # Legs, knee guards and boots.
    g.box(10, 21, 14, 24, RAMP_ARMOR)
    g.box(17, 21, 21, 24, RAMP_ARMOR)
    g.box(10, 24, 14, 26, ("X", "l", "m", "d"))   # knee pads
    g.box(17, 24, 21, 26, ("X", "l", "m", "d"))
    g.box(11, 26, 14, 28, RAMP_STEEL)
    g.box(17, 26, 20, 28, RAMP_STEEL)
    g.box(9, 28, 15, 30, RAMP_DARK)                # boots
    g.box(17, 28, 23, 30, RAMP_DARK)
    g.hline(10, 14, 28, "M")
    g.hline(18, 22, 28, "M")

    # Pauldrons first, so the torso overlaps their inner edge.
    g.blob(7.6, 12.4, 4.0, 4.2, ("X", "W", "L", "m"))
    g.blob(23.4, 12.4, 4.0, 4.2, ("X", "W", "L", "m"))
    # Dark lower rim on each pad.
    for x0, x1 in ((4, 11), (20, 27)):
        for x in range(x0, x1 + 1):
            if g.get(x, 16) not in (".", "_", "K"):
                g.set(x, 16, "d")

    # Torso / chest plate / abdomen / belt.
    g.box(11, 10, 20, 21, RAMP_ARMOR)
    g.box(12, 11, 19, 15, ("X", "W", "L", "m"))
    g.box(12, 16, 19, 19, RAMP_STEEL)
    g.hline(12, 19, 18, "d")
    g.vline(15, 11, 17, "l")
    g.box(11, 20, 20, 21, RAMP_DARK)
    g.set(15, 20, "X")
    g.set(16, 20, "X")
    # Dark seams where the torso sits between the pauldrons.
    g.vline(11, 11, 15, "d")
    g.vline(20, 11, 15, "d")

    # Arms below the pads.
    g.box(4, 17, 8, 22, RAMP_ARMOR)
    g.box(23, 17, 27, 22, RAMP_ARMOR)
    g.box(4, 20, 8, 22, RAMP_DARK)
    g.box(23, 20, 27, 22, RAMP_DARK)

    # Gauss rifle across the body, pointing right.
    g.box(11, 16, 15, 18, RAMP_DARK)                # stock
    g.box(15, 15, 26, 17, ("l", "M", "d", "D"))     # receiver
    g.hline(16, 25, 15, "l")
    g.box(26, 15, 30, 16, RAMP_DARK)                # barrel
    g.hline(26, 29, 15, "L")
    g.set(31, 15, "X")                              # muzzle glow
    g.set(31, 16, "W")
    g.box(20, 18, 22, 19, RAMP_DARK)                # magazine
    g.set(18, 18, "D")

    # Helmet and visor.
    g.blob(15.5, 7.2, 5.0, 4.6, ("X", "W", "L", "M"))
    g.rect(12, 6, 19, 8, "D")                       # visor band
    g.set(11, 7, "d")
    g.set(20, 7, "d")
    g.set(13, 6, "X")
    g.set(14, 6, "X")
    g.set(15, 6, "l")
    g.box(12, 9, 19, 10, RAMP_STEEL)                # chin / breather
    g.hline(13, 18, 10, "d")
    g.set(15, 10, "D")
    g.set(16, 10, "D")

    g.outline()
    return g


def sniper() -> Grid:
    """Hooded marksman with a short cloak and a long scoped rifle."""
    g = Grid()
    g.shadow(16, 29.8, 10, 2.0)

    # Cloak hanging behind the left shoulder (drawn before the body).
    g.poly([(11, 10), (7, 12), (5, 19), (7, 23), (10, 21), (11, 16)], RAMP_DARK)
    g.poly([(10, 11), (7, 13), (6, 19), (8, 20), (10, 17)], ("m", "M", "d", "D"))

    # Legs.
    g.box(12, 20, 15, 24, RAMP_ARMOR)
    g.box(17, 20, 20, 24, RAMP_ARMOR)
    g.box(12, 24, 15, 26, ("X", "l", "m", "d"))
    g.box(17, 24, 20, 26, ("X", "l", "m", "d"))
    g.box(12, 26, 15, 28, RAMP_STEEL)
    g.box(17, 26, 20, 28, RAMP_STEEL)
    g.box(11, 28, 16, 30, RAMP_DARK)
    g.box(17, 28, 22, 30, RAMP_DARK)

    # Slim torso.
    g.box(12, 11, 20, 20, RAMP_ARMOR)
    g.box(13, 12, 19, 16, ("X", "W", "L", "m"))
    g.box(13, 17, 19, 19, RAMP_STEEL)
    g.hline(13, 19, 18, "d")
    g.box(12, 19, 20, 20, RAMP_DARK)
    g.set(16, 19, "l")

    # Small shoulder pads.
    g.blob(9.6, 12.4, 3.2, 3.0, ("X", "W", "L", "m"))
    g.blob(22.4, 12.4, 3.2, 3.0, ("X", "W", "L", "m"))

    # Arms.
    g.box(10, 14, 14, 17, RAMP_ARMOR)
    g.box(21, 14, 25, 17, RAMP_ARMOR)

    # Hood, visor and mask (drawn before the rifle so the scope stays visible).
    g.poly([(12, 7), (13, 3), (16, 1), (19, 3), (20, 7), (19, 9), (13, 9)],
           ("l", "W", "L", "m"))
    g.rect(13, 6, 19, 7, "D")
    g.set(14, 6, "X")
    g.set(15, 6, "X")
    g.hline(14, 18, 9, "m")
    g.set(12, 8, "d")
    g.set(20, 8, "d")

    # Long scoped rifle, held right under the chin.
    g.box(8, 14, 13, 16, RAMP_DARK)                 # stock
    g.box(13, 13, 26, 15, ("l", "M", "d", "D"))     # receiver
    g.hline(14, 25, 13, "l")
    g.hline(14, 25, 15, "d")
    g.box(26, 13, 30, 14, RAMP_DARK)                # barrel
    g.hline(26, 29, 13, "L")
    g.set(30, 14, "X")                              # muzzle
    g.box(15, 10, 21, 12, RAMP_DARK)                # scope tube
    g.hline(16, 20, 10, "M")
    g.hline(16, 20, 12, "d")
    g.set(15, 11, "l")                              # eyepiece
    g.set(21, 11, "X")                              # front lens
    g.set(18, 13, "D")                              # scope mount
    g.set(19, 13, "D")
    g.box(16, 15, 17, 18, RAMP_DARK)                # grip
    g.set(23, 15, "D")

    g.outline()
    return g


def hoverbike() -> Grid:
    """Low wedge hover sled: engine block, hover pods and a leaning rider."""
    g = Grid()
    g.shadow(16, 27.5, 13, 2.0)

    # Exhaust pipes at the rear.
    g.box(0, 15, 5, 16, RAMP_DARK)
    g.box(0, 19, 5, 20, RAMP_DARK)
    g.set(0, 15, "X")
    g.set(0, 19, "X")

    # Engine block.
    g.box(4, 13, 12, 21, ("X", "W", "M", "D"))
    g.hline(5, 11, 15, "d")
    g.hline(5, 11, 17, "d")
    g.hline(5, 11, 19, "d")
    g.hline(5, 11, 21, "D")

    # Main hull wedge, pointing right.
    g.poly([(10, 15), (25, 14), (31, 19), (29, 23), (14, 25), (5, 22), (4, 17)],
           ("l", "W", "L", "M"))
    g.poly([(12, 14), (24, 13), (28, 16), (13, 18)], ("X", "W", "L", "l"))
    g.poly([(7, 20), (28, 20), (27, 23), (9, 23)], RAMP_STEEL)
    g.set(28, 18, "X")                              # headlight
    g.set(29, 19, "X")
    g.hline(12, 26, 21, "d")

    # Hover pods with bright thrust glow.
    g.blob(8.0, 24.4, 4.0, 2.1, ("l", "L", "M", "d"))
    g.blob(20.5, 24.8, 4.4, 2.1, ("l", "L", "M", "d"))
    g.hline(5, 10, 25, "X")
    g.hline(18, 23, 25, "X")

    # Rider: bent leg, leaning torso, arms to the bars.
    g.box(8, 12, 13, 15, RAMP_DARK)                 # thigh on the seat
    g.box(7, 15, 11, 18, RAMP_STEEL)                # boot
    g.poly([(12, 9), (20, 8), (22, 14), (12, 15)], ("X", "W", "L", "M"))
    g.box(13, 12, 20, 14, RAMP_ARMOR)
    g.box(20, 11, 26, 14, RAMP_ARMOR)               # arm to handlebars
    g.box(24, 11, 27, 12, RAMP_DARK)                # handlebar
    g.box(12, 10, 15, 13, RAMP_ARMOR)               # off arm

    # Helmet with visor.
    g.blob(17.5, 6.0, 3.9, 3.9, ("X", "W", "L", "M"))
    g.rect(14, 5, 21, 6, "D")
    g.set(15, 5, "X")
    g.set(16, 5, "X")
    g.box(15, 8, 20, 9, RAMP_STEEL)

    g.outline()
    return g


def mech() -> Grid:
    """Tall bipedal walker: cockpit head, broad torso, twin arm cannons."""
    g = Grid()
    g.shadow(16, 29.8, 13, 2.0)

    # Antenna.
    g.vline(11, 1, 4, "D")
    g.set(11, 0, "X")

    # Legs: thigh, knee pad, shin, wide feet.
    g.box(9, 21, 14, 24, RAMP_ARMOR)
    g.box(18, 21, 23, 24, RAMP_ARMOR)
    g.box(9, 24, 14, 26, ("X", "l", "m", "d"))
    g.box(18, 24, 23, 26, ("X", "l", "m", "d"))
    g.box(9, 26, 14, 28, RAMP_STEEL)
    g.box(18, 26, 23, 28, RAMP_STEEL)
    g.box(7, 28, 15, 30, RAMP_DARK)
    g.box(17, 28, 25, 30, RAMP_DARK)
    g.hline(8, 14, 28, "M")
    g.hline(18, 24, 28, "M")

    # Hips.
    g.box(11, 19, 21, 21, RAMP_DARK)
    g.hline(12, 20, 19, "M")

    # Shoulder pads (behind the torso).
    g.blob(6.6, 11.6, 4.2, 4.4, ("X", "W", "L", "m"))
    g.blob(25.4, 11.6, 4.2, 4.4, ("X", "W", "L", "m"))

    # Arm cannons.
    g.box(2, 13, 8, 18, RAMP_ARMOR)
    g.box(23, 13, 29, 18, RAMP_ARMOR)
    g.box(0, 14, 6, 17, ("L", "M", "d", "D"))        # left autocannon barrel
    g.box(25, 14, 31, 17, ("L", "M", "d", "D"))      # right autocannon barrel
    g.rect(0, 15, 1, 16, "K")                         # left muzzle
    g.rect(30, 15, 31, 16, "K")                       # right muzzle
    g.hline(2, 5, 14, "l")
    g.hline(26, 29, 14, "l")
    g.hline(2, 7, 18, "d")
    g.hline(24, 29, 18, "d")
    g.vline(9, 12, 18, "d")                          # arm/torso seams
    g.vline(22, 12, 18, "d")

    # Torso with a bright chest plate and a single vent grille.
    g.box(9, 9, 22, 20, RAMP_ARMOR)
    g.box(10, 10, 21, 14, ("X", "W", "L", "m"))
    g.vline(15, 10, 18, "d")                        # centre seam
    g.vline(16, 10, 18, "d")
    g.box(11, 15, 14, 17, RAMP_DARK)                # vent left
    g.box(17, 15, 20, 17, RAMP_DARK)
    g.hline(11, 14, 15, "M")
    g.hline(17, 20, 15, "M")
    g.box(10, 18, 21, 20, RAMP_STEEL)
    g.hline(10, 21, 20, "d")

    # Cockpit head.
    g.box(13, 3, 20, 8, ("X", "W", "L", "M"))
    g.box(14, 5, 19, 6, "D")
    g.set(15, 5, "X")
    g.set(16, 5, "X")
    g.hline(14, 19, 8, "d")

    g.outline()
    return g


# --------------------------------------------------------------------------
# structures
# --------------------------------------------------------------------------


def outpost() -> Grid:
    """Sloped concrete pillbox with firing slits, antenna and beacon."""
    g = Grid()
    g.shadow(16, 29.0, 14, 2.2)

    # Antenna and beacon (right side).
    g.vline(25, 3, 12, "D")
    g.hline(23, 27, 5, "D")
    g.blob(25, 2.8, 1.5, 1.5, ("X", "W", "L"))

    # Bunker body: trapezoid widening toward the base.
    g.taper(7, 25, 13, 29, inset_top=0, inset_bottom=4, ramp=("l", "L", "m", "M"))
    # Lit top band of the front face.
    g.taper(8, 24, 13, 17, inset_top=0, inset_bottom=1, ramp=("X", "W", "L", "l"))

    # Roof slab.
    g.box(5, 10, 27, 12, ("X", "W", "L", "m"))
    g.hline(5, 27, 13, "d")
    for x in range(7, 27, 3):
        g.set(x, 11, "D")  # rivets

    # Firing slits.
    for x0, x1 in ((6, 11), (13, 18), (20, 25)):
        g.box(x0, 17, x1, 19, RAMP_DARK)
        g.hline(x0, x1, 16, "X")   # top lip highlight
        g.set(x0, 18, "K")
        g.set(x1, 18, "K")

    # Front door with a lit interior.
    g.box(13, 22, 19, 29, ("X", "W", "L", "m"))
    g.box(14, 23, 18, 29, RAMP_DARK)
    g.hline(15, 17, 24, "l")
    g.vline(16, 25, 27, "X")

    # Hazard stripes and vent detail.
    for x in (4, 8):
        g.set(x, 26, "X")
        g.set(x + 2, 26, "X")
    for x in (22, 26):
        g.set(x, 26, "X")
        g.set(x + 2, 26, "X")
    g.hline(4, 12, 28, "D")
    g.hline(20, 28, 28, "D")
    g.hline(4, 28, 29, "K")

    g.outline()
    return g


def command_center() -> Grid:
    """Command dome flanked by fuel tanks, with a lit gate and radar dish."""
    g = Grid()
    g.shadow(16, 29.4, 15, 2.2)

    # Central dome.
    g.blob(16, 12.5, 8.2, 7.2, ("X", "W", "L", "M"))
    # Lit windows on the dome.
    for x in (11, 14, 17, 20):
        g.set(x, 10, "X")
        g.set(x + 1, 10, "l")
        g.set(x, 11, "D")
        g.set(x + 1, 11, "d")
    g.hline(8, 24, 17, "d")  # dome rim

    # Radar mast and dish on the dome shoulder.
    g.vline(24, 2, 8, "D")
    g.set(24, 1, "X")
    g.blob(21.6, 6.0, 2.4, 1.7, ("X", "W", "L"))
    g.set(21, 6, "K")
    g.set(22, 6, "d")

    # Fuel tanks (drawn before the base so the base overlaps their inner edge).
    g.blob(5.2, 19.5, 3.2, 6.8, ("L", "W", "m", "d"))
    g.blob(26.8, 19.5, 3.2, 6.8, ("L", "W", "m", "d"))

    # Base block.
    g.box(4, 18, 27, 29, ("l", "L", "m", "M"))
    g.box(5, 18, 26, 21, ("X", "W", "L", "l"))
    g.hline(4, 27, 22, "d")
    # Tank bands only where the tanks stick out.
    for y in (15, 19, 23):
        g.hline(2, 3, y, "d")
        g.hline(28, 29, y, "d")

    # Gate.
    g.box(12, 21, 19, 29, ("X", "W", "L", "m"))
    g.box(14, 23, 17, 29, RAMP_DARK)
    g.vline(16, 24, 27, "X")
    g.hline(14, 17, 23, "d")

    # Front vents.
    for x in (6, 8, 22, 24):
        g.vline(x, 24, 28, "D")
    g.hline(4, 27, 29, "K")

    g.outline()
    return g


def hq() -> Grid:
    """Twin-tower command fortress: sensor domes, central spire, emblem and gate."""
    g = Grid()
    g.shadow(16, 29.4, 15, 2.2)

    # Towers: flat roof band, sensor dome, roof masts, lit windows.
    for x0 in (3, 23):
        x1 = x0 + 6
        g.box(x0, 6, x1, 25, ("L", "W", "m", "d"))
        g.box(x0, 5, x1, 6, RAMP_STEEL)              # roof band
        g.blob(x0 + 3, 4.0, 1.9, 1.5, ("X", "W", "L"))  # sensor dome
        g.vline(x0 + 1, 2, 4, "D")
        g.set(x0 + 1, 1, "X")
        g.vline(x0 + 5, 3, 4, "D")
        g.hline(x0, x1, 8, "d")
        for wy in (11, 18):
            g.rect(x0 + 2, wy, x0 + 4, wy + 1, "D")
            g.set(x0 + 2, wy, "X")
            g.set(x0 + 3, wy, "X")
            g.set(x0 + 2, wy + 1, "d")
            g.set(x0 + 3, wy + 1, "d")
        g.hline(x0, x1, 22, "d")
        g.hline(x0, x1, 25, "K")

    # Central keep with a sensor tower and beacon mast.
    g.box(11, 10, 21, 29, ("X", "W", "L", "m"))
    g.box(12, 9, 20, 10, RAMP_STEEL)
    g.box(14, 7, 18, 10, ("X", "W", "L", "m"))
    g.box(14, 7, 18, 7, RAMP_STEEL)
    g.vline(16, 3, 6, "D")
    g.set(16, 2, "X")
    g.hline(11, 21, 21, "d")

    # Emblem (diamond) above the gate.
    for i, w in enumerate((0, 1, 2, 1, 0)):
        g.hline(16 - w, 16 + w, 13 + i, "X")
    g.set(16, 15, "l")

    # Gate.
    g.box(13, 22, 19, 29, ("X", "W", "L", "m"))
    g.box(14, 24, 18, 29, RAMP_DARK)
    g.vline(16, 25, 27, "X")
    g.hline(14, 18, 24, "d")

    # Base plinth.
    g.hline(3, 29, 26, "D")
    g.hline(4, 28, 27, "d")
    g.hline(4, 28, 29, "K")

    g.outline()
    return g


# --------------------------------------------------------------------------
# main
# --------------------------------------------------------------------------

SPRITES = {
    "troop_marine.png": marine,
    "troop_sniper.png": sniper,
    "troop_hoverbike.png": hoverbike,
    "troop_mech.png": mech,
    "structure_outpost.png": outpost,
    "structure_command_center.png": command_center,
    "structure_hq.png": hq,
}


# --------------------------------------------------------------------------
# animation atlases
# --------------------------------------------------------------------------

ATLAS_COLS = 4
ATLAS_ROWS = 4
ATLAS_SIZE = SIZE * ATLAS_COLS
ATLAS_FILENAMES = {
    filename: filename.replace(".png", "_atlas.png")
    for filename in SPRITES
}


def _offset_frame(img: Image.Image, dx: int, dy: int) -> Image.Image:
    out = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    out.paste(img, (dx, dy), img)
    return out


def _adjust_frame(
    img: Image.Image,
    *,
    brightness: float = 1.0,
    alpha: float = 1.0,
) -> Image.Image:
    """Scale RGB brightness and alpha while keeping the grayscale palette."""
    r, g, b, a = img.split()
    if brightness != 1.0:
        r = r.point(lambda p: int(_clamp(p * brightness, 0, 255)))
        g = g.point(lambda p: int(_clamp(p * brightness, 0, 255)))
        b = b.point(lambda p: int(_clamp(p * brightness, 0, 255)))
    if alpha != 1.0:
        a = a.point(lambda p: int(_clamp(p * alpha, 0, 255)))
    return Image.merge("RGBA", (r, g, b, a))


def _add_muzzle_flash(img: Image.Image, cx: int, cy: int, radius: int,
                      opacity: int) -> Image.Image:
    """Draw a white-hot pixel burst; team tint turns it into a team-coloured flash."""
    out = img.copy()
    px = out.load()
    for y in range(max(0, cy - radius), min(SIZE, cy + radius + 1)):
        for x in range(max(0, cx - radius), min(SIZE, cx + radius + 1)):
            dx = x - cx
            dy = y - cy
            in_star = (
                (abs(dx) <= 1 and abs(dy) <= radius)
                or (abs(dy) <= 1 and abs(dx) <= radius)
                or (abs(dx) + abs(dy) <= 2)
            )
            if in_star:
                px[x, y] = (255, 255, 255, max(opacity, px[x, y][3] if px[x, y][3] > 0 else 0))
    return out


def _death_frame(img: Image.Image, step: int, kind: str) -> Image.Image:
    """Progressively squash, tilt and darken the sprite (collapse animation)."""
    squash = (1.0, 0.86, 0.62, 0.38)[step]
    angle = (0.0, 5.0, 13.0, 22.0)[step] * (-1 if kind == "structure" else 1)
    brightness = (1.0, 0.86, 0.68, 0.46)[step]
    alpha = (1.0, 1.0, 0.92, 0.78)[step]

    if step == 0:
        return img.copy()

    height = max(6, int(round(SIZE * squash)))
    squashed = img.resize((SIZE, height), Image.NEAREST)
    canvas = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    canvas.paste(squashed, (0, SIZE - height), squashed)
    rotated = canvas.rotate(
        angle,
        resample=Image.NEAREST,
        center=(SIZE / 2, SIZE - 2),
        fillcolor=(0, 0, 0, 0),
    )
    return _adjust_frame(rotated, brightness=brightness, alpha=alpha)


def _atlas_frames(base: Image.Image, kind: str) -> list[list[Image.Image]]:
    """Rows: idle, walk/active, attack, death; columns: 4 frames."""
    if kind == "troop":
        idle_offsets = [(0, 0), (0, -1), (0, 0), (0, 1)]
        walk_offsets = [(-1, 0), (0, -1), (1, 0), (0, 0)]
        flash_center = (30, 15)
    else:
        idle_offsets = [(0, 0), (0, -1), (0, 0), (0, 1)]
        walk_offsets = [(0, 0), (0, -1), (0, 0), (0, 1)]
        flash_center = (27, 10)

    idle = [_offset_frame(base, dx, dy) for dx, dy in idle_offsets]
    walk = [
        _adjust_frame(_offset_frame(base, dx, dy), brightness=b)
        for (dx, dy), b in zip(walk_offsets, (1.0, 1.08, 1.0, 0.94))
    ]

    attack = []
    for step, (dx, flash_radius, flash_alpha) in enumerate(
        ((-1, 1, 160), (-1, 3, 255), (0, 4, 230), (0, 2, 120))
    ):
        frame = _offset_frame(base, dx, -1 if step == 1 else 0)
        frame = _adjust_frame(frame, brightness=1.06 if step in (1, 2) else 1.0)
        frame = _add_muzzle_flash(
            frame, flash_center[0], flash_center[1], flash_radius, flash_alpha
        )
        attack.append(frame)

    death = [_death_frame(base, step, kind) for step in range(ATLAS_COLS)]
    return [idle, walk, attack, death]


def build_atlas(base: Image.Image, kind: str) -> Image.Image:
    atlas = Image.new("RGBA", (ATLAS_SIZE, ATLAS_SIZE), (0, 0, 0, 0))
    for row, frames in enumerate(_atlas_frames(base, kind)):
        for col, frame in enumerate(frames):
            atlas.paste(frame, (col * SIZE, row * SIZE), frame)
    return atlas


def main() -> None:
    os.makedirs(SPRITE_DIR, exist_ok=True)
    for filename, factory in SPRITES.items():
        base = factory().image()
        base.save(os.path.join(SPRITE_DIR, filename))
        print(f"generated {filename}")
        kind = "troop" if filename.startswith("troop_") else "structure"
        atlas = build_atlas(base, kind)
        atlas_filename = ATLAS_FILENAMES[filename]
        atlas.save(os.path.join(SPRITE_DIR, atlas_filename))
        print(f"generated {atlas_filename}")


if __name__ == "__main__":
    main()