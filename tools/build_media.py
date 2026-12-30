"""Draws every icon and soft texture of the interface. Needs Pillow.

    python tools/build_media.py

All shapes are GuideFusion's own, described below as plain geometry on a 100 x 100 grid.
They are white with transparency; the addon tints them. Only the window frame and the logo
(cut out of tools/logo.png) have colours of their own.
"""
from __future__ import annotations

import math
import random
from pathlib import Path
from typing import Callable

from PIL import Image, ImageChops, ImageDraw, ImageFilter

MEDIA = Path(__file__).resolve().parent.parent / "Media"
CANVAS = 1024
Point = tuple[float, float]


class Pen:
    """Draws on a mask; `erase` cuts shapes out again."""

    def __init__(self) -> None:
        self.mask = Image.new("L", (CANVAS, CANVAS))
        self.draw = ImageDraw.Draw(self.mask)

    @staticmethod
    def _scaled(points: list[Point]) -> list[Point]:
        return [(x * CANVAS / 100, y * CANVAS / 100) for x, y in points]

    def shape(self, points: list[Point], erase: bool = False) -> None:
        self.draw.polygon(self._scaled(points), fill=0 if erase else 255)

    def stroke(self, points: list[Point], width: float, erase: bool = False) -> None:
        fill = 0 if erase else 255
        self.draw.line(self._scaled(points), fill=fill, width=round(width * CANVAS / 100), joint="curve")
        for x, y in points:
            self.disc(x, y, width / 2, erase)

    def disc(self, x: float, y: float, radius: float, erase: bool = False) -> None:
        self.draw.ellipse(self._scaled([(x - radius, y - radius), (x + radius, y + radius)]),
                          fill=0 if erase else 255)

    def box(self, x0: float, y0: float, x1: float, y1: float, radius: float = 0, erase: bool = False) -> None:
        self.draw.rounded_rectangle(self._scaled([(x0, y0), (x1, y1)]), radius * CANVAS / 100,
                                    fill=0 if erase else 255)


def arc(x: float, y: float, radius: float, start: float, stop: float) -> list[Point]:
    """Points of an arc; degrees, clockwise from the right."""
    steps = 48
    angles = (math.radians(start + (stop - start) * i / steps) for i in range(steps + 1))
    return [(x + radius * math.cos(a), y + radius * math.sin(a)) for a in angles]


def close(pen: Pen) -> None:
    pen.stroke([(24, 24), (76, 76)], 9)
    pen.stroke([(76, 24), (24, 76)], 9)


def expand(pen: Pen) -> None:
    pen.stroke([(38, 24), (64, 50), (38, 76)], 10)


def collapse(pen: Pen) -> None:
    pen.stroke([(24, 38), (50, 64), (76, 38)], 10)


def done(pen: Pen) -> None:
    pen.stroke([(18, 54), (40, 76), (82, 28)], 12)


def play(pen: Pen) -> None:
    pen.shape([(30, 20), (30, 80), (82, 50)])


def pause(pen: Pen) -> None:
    pen.box(26, 20, 42, 80, 3)
    pen.box(58, 20, 74, 80, 3)


def legend(pen: Pen) -> None:
    for y in (26, 50, 74):
        pen.disc(18, y, 7)
        pen.box(34, y - 4.5, 90, y + 4.5, 4.5)


def search(pen: Pen) -> None:
    """A magnifying glass."""
    pen.disc(42, 42, 32)
    pen.disc(42, 42, 22, erase=True)
    pen.stroke([(66, 66), (88, 88)], 12)


def pin(pen: Pen) -> None:
    """A marker that points at a place."""
    pen.shape([(50, 94), (23, 52), (77, 52)])
    pen.disc(50, 38, 31)
    pen.disc(50, 38, 12, erase=True)


def more(pen: Pen) -> None:
    for x in (18, 50, 82):
        pen.disc(x, 50, 10)


def rows(pen: Pen) -> None:
    """A window with lines of different length."""
    pen.box(10, 14, 90, 28, 5)
    for y, right in ((44, 90), (62, 66), (80, 78)):
        pen.box(10, y - 4.5, right, y + 4.5, 4.5)


def chart(pen: Pen) -> None:
    """A folded map."""
    for left, right, lower in ((8, 34, 0), (37, 63, 10), (66, 92, 0)):
        a, b = (18, 28) if lower == 0 and left < 50 else (28, 18)
        pen.shape([(left, a), (right, b), (right, b + 56), (left, a + 56)])


def land(pen: Pen) -> None:
    """A continent with an island."""
    pen.shape([(18, 22), (44, 10), (62, 22), (58, 40), (72, 54), (56, 88), (42, 72), (36, 52), (20, 44)])
    pen.shape([(76, 22), (90, 28), (84, 42), (74, 36)])


def globe(pen: Pen) -> None:
    pen.disc(50, 50, 42)
    pen.disc(50, 50, 35, erase=True)
    pen.stroke([(12, 50), (88, 50)], 6)
    pen.stroke([(50, 12), (50, 88)], 6)
    for side in (-1, 1):
        pen.stroke([(50 + side * 21 * math.sin(math.pi * i / 24), 12 + 76 * i / 24) for i in range(25)], 6)


def branch(pen: Pen) -> None:
    """One way that splits in two."""
    pen.stroke([(18, 50), (44, 50), (76, 22)], 8)
    pen.stroke([(44, 50), (76, 78)], 8)
    for x, y in ((18, 50), (78, 21), (78, 79)):
        pen.disc(x, y, 13)


def gem_sign(pen: Pen) -> None:
    """A cut diamond, seen from the side."""
    pen.shape([(28, 16), (72, 16), (94, 41), (50, 88), (6, 41)])
    pen.stroke([(4, 41), (96, 41)], 5, erase=True)
    for x in (34, 66):
        pen.stroke([(50, 17), (x, 41), (50, 86)], 5, erase=True)


def talk(pen: Pen) -> None:
    """A speech bubble with three dots."""
    pen.box(10, 16, 90, 70, 18)
    pen.shape([(26, 62), (52, 66), (28, 90)])
    for x in (31, 50, 69):
        pen.disc(x, 43, 6, erase=True)


def people(pen: Pen) -> None:
    """Two people side by side."""
    pen.disc(66, 34, 13)
    pen.box(46, 54, 92, 98, 20)
    pen.disc(37, 34, 23, erase=True)
    pen.box(3, 50, 71, 104, 28, erase=True)
    pen.disc(37, 34, 17)
    pen.box(9, 56, 65, 104, 23)
    pen.box(0, 84, 100, 104, erase=True)


def speaker(pen: Pen) -> None:
    """A loudspeaker with two waves."""
    pen.shape([(10, 38), (28, 38), (50, 18), (50, 82), (28, 62), (10, 62)])
    for radius in (16, 32):
        pen.stroke([(54 + radius * math.cos(a), 50 + radius * math.sin(a))
                    for a in (math.pi / 3 * (i / 8 - 1) for i in range(17))], 7)


def keys(pen: Pen) -> None:
    """Four buttons, one of them pressed."""
    for x, y in ((12, 12), (54, 12), (12, 54), (54, 54)):
        pen.box(x, y, x + 34, y + 34, 7)
    pen.box(62, 62, 80, 80, 3, erase=True)


def book(pen: Pen) -> None:
    """An open book."""
    pen.shape([(6, 22), (30, 16), (47, 26), (47, 86), (30, 76), (6, 80)])
    pen.shape([(94, 22), (70, 16), (53, 26), (53, 86), (70, 76), (94, 80)])


def steps(pen: Pen) -> None:
    """Three tasks, the first two ticked off."""
    for y in (20, 50):
        pen.stroke([(8, y), (17, y + 9), (32, y - 10)], 8)
    pen.disc(20, 80, 8)
    for y in (20, 50, 80):
        pen.box(44, y - 5, 94, y + 5, 5)


def route(pen: Pen) -> None:
    """A winding way between two places."""
    pen.stroke([(22, 78), (62, 78), (74, 66), (62, 50), (38, 50), (26, 36), (38, 22), (74, 22)], 8)
    for x, y in ((20, 78), (80, 22)):
        pen.disc(x, y, 13)


def accept(pen: Pen) -> None:
    pen.shape([(39, 10), (61, 10), (56, 64), (44, 64)])
    pen.disc(50, 82, 8.5)


def turnin(pen: Pen) -> None:
    pen.stroke(arc(50, 33, 19, -175, 60) + [(50, 60)], 12)
    pen.disc(50, 83, 8.5)


def objective(pen: Pen) -> None:
    """A sword, point up."""
    pen.shape([(50, 6), (60, 20), (57, 64), (43, 64), (40, 20)])
    pen.stroke([(28, 68), (72, 68)], 9)
    pen.stroke([(50, 70), (50, 86)], 9)
    pen.disc(50, 90, 7)


def dungeon(pen: Pen) -> None:
    """A gate with a raised grille."""
    pen.shape([(12, 92)] + arc(50, 46, 38, 180, 360) + [(88, 92)])
    pen.shape([(26, 92)] + arc(50, 48, 24, 180, 360) + [(74, 92)], erase=True)
    for x in (38, 50, 62):
        pen.shape([(x - 3, 20), (x + 3, 20), (x + 3, 66), (x, 76), (x - 3, 66)])
    pen.box(24, 46, 76, 52)


def waypoint(pen: Pen) -> None:
    """A diamond with a hollow centre."""
    pen.shape([(50, 10), (86, 50), (50, 90), (14, 50)])
    pen.shape([(50, 34), (64, 50), (50, 66), (36, 50)], erase=True)


def flight(pen: Pen) -> None:
    """One wing with three feathers."""
    pen.shape([(8, 30), (92, 14), (84, 38), (40, 50)])
    pen.shape([(30, 52), (80, 44), (70, 62), (46, 68)])
    pen.shape([(44, 72), (68, 68), (58, 86)])


def hearth(pen: Pen) -> None:
    """A flame."""
    pen.shape([(52, 6), (66, 30), (80, 48)] + arc(50, 62, 31, -15, 195) + [(24, 40), (36, 48), (42, 28)])
    pen.shape([(51, 48), (61, 64)] + arc(50, 72, 12, 0, 180) + [(41, 62)], erase=True)


def ship(pen: Pen) -> None:
    """A square-rigged boat from the side."""
    pen.shape([(8, 64), (92, 64), (76, 88), (24, 88)])
    pen.box(47, 8, 53, 62)
    pen.shape([(24, 16), (76, 16), (82, 52), (18, 52)])


def grave(pen: Pen) -> None:
    pen.shape([(24, 82)] + arc(50, 38, 26, 180, 360) + [(76, 82)])
    pen.box(14, 82, 86, 92, 3)
    pen.box(46, 28, 54, 66, erase=True)
    pen.box(36, 38, 64, 46, erase=True)


def back(pen: Pen) -> None:
    pen.stroke([(62, 24), (36, 50), (62, 76)], 10)


def grip(pen: Pen) -> None:
    """Three slanted lines in the lower right corner."""
    for offset in (18, 44, 70):
        pen.stroke([(92, offset), (offset, 92)], 7)


def gear(pen: Pen) -> None:
    for i in range(8):
        angle = math.pi / 4 * i
        x, y = math.cos(angle), math.sin(angle)
        pen.stroke([(50 + x * 26, 50 + y * 26), (50 + x * 38, 50 + y * 38)], 13)
    pen.disc(50, 50, 30)
    pen.disc(50, 50, 13, erase=True)


def sidebar(pen: Pen) -> None:
    """A window with a column on the left."""
    pen.box(12, 18, 88, 82, 8)
    pen.box(20, 26, 80, 74, 3, erase=True)
    pen.box(20, 26, 40, 74)


def bag(pen: Pen) -> None:
    """A pouch with a flap and a clasp."""
    pen.stroke([(36, 30), (36, 19), (43, 12), (57, 12), (64, 19), (64, 30)], 7)
    pen.box(14, 28, 86, 90, 14)
    pen.stroke([(14, 52), (86, 52)], 6, erase=True)
    pen.box(41, 43, 59, 66, 5, erase=True)
    pen.box(46, 48, 54, 61, 3)


def trash(pen: Pen) -> None:
    """A bin with a lid and a handle."""
    pen.stroke([(16, 27), (84, 27)], 8)
    pen.stroke([(38, 25), (38, 13), (62, 13), (62, 25)], 7)
    pen.stroke([(25, 40), (30, 87), (70, 87), (75, 40)], 8)
    pen.stroke([(42, 45), (43, 72)], 6)
    pen.stroke([(58, 45), (57, 72)], 6)


def box(pen: Pen) -> None:
    pen.box(14, 14, 86, 86, 10)
    pen.box(23, 23, 77, 77, 5, erase=True)


def box_on(pen: Pen) -> None:
    """A box with a tick inside."""
    box(pen)
    pen.stroke([(33, 51), (45, 64), (68, 36)], 10)


def dot(pen: Pen) -> None:
    """The chosen one of several options."""
    ring(pen)
    pen.disc(50, 50, 26)


def plus(pen: Pen) -> None:
    pen.stroke([(50, 20), (50, 80)], 12)
    pen.stroke([(20, 50), (80, 50)], 12)


def disc(pen: Pen) -> None:
    pen.disc(50, 50, 49)


def half(pen: Pen) -> None:
    """The left half of the disc. Turned behind a window of half the width it becomes a ring that fills."""
    pen.disc(50, 50, 49)
    pen.box(50, 0, 100, 100, erase=True)


def ring(pen: Pen) -> None:
    pen.disc(50, 50, 49)
    pen.disc(50, 50, 43.5, erase=True)


def traveller(pen: Pen) -> None:
    """The marker that walks the route: a rounded wedge, point up."""
    pen.stroke([(50, 16), (78, 78), (50, 66), (22, 78), (50, 16)], 6)
    pen.shape([(50, 16), (78, 78), (50, 66), (22, 78)])


def dot_small(pen: Pen) -> None:
    pen.disc(50, 50, 17)


def target(pen: Pen) -> None:
    """A flag on a pole."""
    pen.box(24, 8, 33, 94, 4)
    pen.shape([(33, 12), (86, 30), (33, 52)])


def compass(pen: Pen) -> None:
    """A ring with a slanted needle."""
    pen.disc(50, 50, 44)
    pen.disc(50, 50, 35, erase=True)
    pen.shape([(68, 32), (56, 56), (32, 68), (44, 44)])


def pill(pen: Pen) -> None:
    pen.box(1, 26, 99, 74, 24)


def spark(pen: Pen) -> None:
    """A star with four thin rays."""
    points = []
    for i in range(8):
        angle, radius = math.pi / 4 * i, 48 if i % 2 == 0 else 7
        points.append((50 + math.cos(angle) * radius, 50 + math.sin(angle) * radius))
    pen.shape(points)
    pen.disc(50, 50, 10)


def star_points(outer: float, inner: float) -> list[Point]:
    return [(50 + math.sin(math.pi / 5 * i) * (inner if i % 2 else outer),
             53 - math.cos(math.pi / 5 * i) * (inner if i % 2 else outer)) for i in range(10)]


def star(pen: Pen) -> None:
    star_on(pen)
    pen.shape(star_points(27, 13), erase=True)


def star_on(pen: Pen) -> None:
    points = star_points(40, 19)
    pen.shape(points)
    pen.stroke([*points, points[0], points[1]], 7)


def diamond(pen: Pen) -> None:
    pen.shape([(50, 6), (94, 50), (50, 94), (6, 50)])


# Sign of a problem.
def alert(pen: Pen) -> None:
    pen.shape([(50, 8), (96, 90), (4, 90)])
    pen.box(45, 34, 55, 64, 4, erase=True)
    pen.box(45, 70, 55, 80, 5, erase=True)


# Labels: stretched between their left and right quarter.
def round_ground(pen: Pen) -> None:
    pen.box(0, 0, 100, 100, 20)


# The same for buttons, which are higher: finer edge, smaller corners.
def button_ground(pen: Pen) -> None:
    pen.box(0, 0, 100, 100, 15)


def button_edge(pen: Pen) -> None:
    pen.box(0, 0, 100, 100, 15)
    pen.box(3.6, 3.6, 96.4, 96.4, 11.4, erase=True)


def round_edge(pen: Pen) -> None:
    pen.box(0, 0, 100, 100, 20)
    pen.box(6, 6, 94, 94, 14, erase=True)


# Width and height of the map in the settings, and the corners of the cards below it, on the screen.
PREVIEW, CARD_CORNER = (856, 118), 4.8

ARROW_TIP, ARROW_RIGHT, ARROW_NOTCH, ARROW_LEFT = (50, 8), (84, 88), (50, 70), (16, 88)


def arrow(pen: Pen) -> None:
    pen.shape([ARROW_TIP, ARROW_RIGHT, ARROW_NOTCH, ARROW_LEFT])


ICONS: dict[str, tuple[Callable[[Pen], None], int]] = {
    "close": (close, 32), "expand": (expand, 32), "collapse": (collapse, 32), "done": (done, 32),
    "play": (play, 32), "pause": (pause, 32), "legend": (legend, 32),
    "back": (back, 32), "grip": (grip, 32), "gear": (gear, 64), "sidebar": (sidebar, 64),
    "box": (box, 32), "box-on": (box_on, 32), "dot": (dot, 32), "plus": (plus, 32),
    "accept": (accept, 64), "turnin": (turnin, 64), "objective": (objective, 64), "dungeon": (dungeon, 64),
    "waypoint": (waypoint, 64), "flight": (flight, 64), "hearth": (hearth, 64), "ship": (ship, 64),
    "grave": (grave, 64), "disc": (disc, 64), "half": (half, 64), "ring": (ring, 64), "traveller": (traveller, 64),
    "dot-small": (dot_small, 32), "target": (target, 64), "compass": (compass, 64), "pill": (pill, 64),
    "spark": (spark, 64), "rows": (rows, 64), "search": (search, 64), "pin": (pin, 64), "more": (more, 64),
    "talk": (talk, 64), "bag": (bag, 64), "trash": (trash, 64), "people": (people, 64),
    "speaker": (speaker, 64), "keys": (keys, 64), "book": (book, 64), "steps": (steps, 64),
    "route": (route, 64), "chart": (chart, 64),
    "land": (land, 64), "globe": (globe, 64), "branch": (branch, 64), "gem": (gem_sign, 64),
    "star": (star, 64), "star-on": (star_on, 64), "diamond": (diamond, 32), "alert": (alert, 64),
    "button": (button_ground, 64), "button-edge": (button_edge, 64),
    "round": (round_ground, 64), "round-edge": (round_edge, 64),
}


def drawn(painter: Callable[[Pen], None]) -> Image.Image:
    pen = Pen()
    painter(pen)
    return pen.mask


def gradient(width: int, height: int, strength: Callable[[float], float]) -> Image.Image:
    """Vertical gradient; `strength` maps 0 (top) .. 1 (bottom) to 0 .. 1."""
    mask = Image.new("L", (width, height))
    for y in range(height):
        mask.paste(round(255 * strength(y / (height - 1))), (0, y, width, y + 1))
    return mask


def save(name: str, mask: Image.Image) -> None:
    white = Image.new("L", mask.size, 255)
    Image.merge("RGBA", (white, white, white, mask)).save(MEDIA / f"{name}.tga")


def field(width: int, height: int, strength: Callable[[float, float], float]) -> Image.Image:
    """Any soft shape; `strength` maps -1 .. 1 in both directions to 0 .. 1."""
    mask = Image.new("L", (width, height))
    mask.putdata([round(255 * max(0.0, min(1.0, strength(2 * (x + 0.5) / width - 1, 2 * (y + 0.5) / height - 1))))
                  for y in range(height) for x in range(width)])
    return mask


def save_preview_mask() -> None:
    """Round corners for the map in the settings, whose own shape is PREVIEW."""
    size = (1024, 128)
    mask = Image.new("L", (size[0] * 4, size[1] * 4))
    scale = (mask.width / PREVIEW[0], mask.height / PREVIEW[1])
    draw = ImageDraw.Draw(mask)
    reach_x, reach_y = CARD_CORNER * scale[0], CARD_CORNER * scale[1]
    draw.rectangle((reach_x, 0, mask.width - reach_x, mask.height), fill=255)
    draw.rectangle((0, reach_y, mask.width, mask.height - reach_y), fill=255)
    for x in (0, mask.width - 2 * reach_x):
        for y in (0, mask.height - 2 * reach_y):
            draw.ellipse((x, y, x + 2 * reach_x - 1, y + 2 * reach_y - 1), fill=255)
    save("preview-mask", mask.resize(size, Image.Resampling.LANCZOS))


def save_shaded(name: str, light: Image.Image, mask: Image.Image) -> None:
    Image.merge("RGBA", (light, light, light, mask)).save(MEDIA / f"{name}.tga")


def save_arrow() -> None:
    """A faceted arrow: one side in the light, the other in the shade, with a bright rim."""
    light = Pen()
    light.shape([ARROW_TIP, ARROW_NOTCH, ARROW_LEFT])
    shades = light.mask.point(lambda value: 255 if value else 168)
    edge = Pen()
    edge.stroke([ARROW_TIP, ARROW_RIGHT, ARROW_NOTCH, ARROW_LEFT, ARROW_TIP], 3)
    shades = ImageChops.lighter(shades, edge.mask.point(lambda value: 225 if value else 0))
    size = (128, 128)
    save_shaded("arrow", shades.resize(size, Image.Resampling.LANCZOS),
                drawn(arrow).resize(size, Image.Resampling.LANCZOS))
    halo = drawn(arrow).resize((98, 98), Image.Resampling.LANCZOS)
    ground = Image.new("L", size)
    ground.paste(halo, (15, 15))
    ground = ground.filter(ImageFilter.GaussianBlur(5))
    save("arrow-halo", ImageChops.add(ground, ground))


# Half the side of the square cut out of the middle of tools/arrow.png: all corners of the
# arrow stay inside while it turns.
ARROW_REACH = 490


# Bronze by brightness, for what belongs to guides of other addons.
BRONZE = ((0, (14, 8, 5)), (45, (88, 44, 20)), (100, (184, 102, 44)), (150, (238, 156, 80)), (205, (255, 208, 146)), (255, (255, 236, 208)))


RED = ((0, (12, 4, 7)), (45, (92, 16, 26)), (100, (190, 44, 48)), (150, (246, 92, 82)), (205, (255, 170, 156)), (255, (255, 226, 220)))


def in_bronze(picture: Image.Image, tones: tuple = BRONZE) -> Image.Image:
    """Turns the coloured parts to bronze or red; the silver only becomes a little warmer."""
    red, green, blue, alpha = picture.split()
    light = Image.merge("RGB", (red, green, blue)).convert("L")

    def ramp(channel: int) -> Image.Image:
        def value(level: int) -> int:
            for (low, start), (high, stop) in zip(tones, tones[1:]):
                if level <= high:
                    share = (level - low) / (high - low)
                    return round(start[channel] + (stop[channel] - start[channel]) * share)
            return tones[-1][1][channel]
        return light.point([value(level) for level in range(256)])
    bronze = Image.merge("RGB", (ramp(0), ramp(1), ramp(2)))
    warm = Image.merge("RGB", (light.point([min(255, round(v * 1.05)) for v in range(256)]), light,
                               light.point([round(v * 0.9) for v in range(256)])))
    saturation = Image.merge("RGB", (red, green, blue)).convert("HSV").getchannel("S")
    share = saturation.point([max(0, min(255, (v - 50) * 5)) for v in range(256)])
    result = Image.composite(bronze, warm, share)
    result.putalpha(alpha)
    return result


def save_crystal_arrow() -> None:
    picture = Image.open(MEDIA.parent / "tools" / "arrow.png").convert("RGBA")
    x, y = picture.width // 2, picture.height // 2
    size = (256, 256)
    cut = picture.crop((x - ARROW_REACH, y - ARROW_REACH, x + ARROW_REACH, y + ARROW_REACH))
    # Premultiplied, so no foreign colour bleeds into the edge.
    small = cut.convert("RGBa").resize(size, Image.Resampling.LANCZOS).convert("RGBA")
    small.save(MEDIA / "arrow-crystal.tga")
    in_bronze(small).save(MEDIA / "arrow-crystal-bronze.tga")
    in_bronze(small, RED).save(MEDIA / "arrow-crystal-red.tga")
    ground = Image.new("L", size)
    ground.paste(small.getchannel("A").resize((196, 196), Image.Resampling.LANCZOS), (30, 30))
    ground = ground.filter(ImageFilter.GaussianBlur(9))
    save("arrow-crystal-halo", ImageChops.add(ground, ground))


FRAME, FRAME_MARGIN, OVERSAMPLE = 128, 10, 8
# The profile of the window frame from outside to inside: width, colour of a side in the
# light and of one in the shade.
Color = tuple[int, int, int]
PROFILE: tuple[tuple[float, Color, Color], ...] = (
    (2, (5, 6, 16), (5, 6, 16)), (2, (122, 138, 190), (66, 76, 118)), (2, (10, 12, 28), (10, 12, 28)),
)
# How much of a line fades at each end. Neighbours overlap there, so bends have neither
# gaps nor dark spots. The painter picks what fits the length.
FADES = (2, 3, 5, 9, 17, 33)


def gem(draw: ImageDraw.ImageDraw, x: float, y: float, size: float) -> None:
    """A cut diamond in a silver setting."""
    def diamond(radius: float) -> list[Point]:
        return [(x, y - radius), (x + radius, y), (x, y + radius), (x - radius, y)]
    draw.polygon(diamond(size), fill=(8, 10, 24, 255))
    draw.polygon(diamond(size * 0.88), fill=(196, 202, 220, 255))
    draw.polygon(diamond(size * 0.72), fill=(8, 10, 24, 255))
    top, right, bottom, left = diamond(size * 0.62)
    for a, b, color in ((left, top, (150, 246, 255)), (top, right, (46, 208, 255)), (right, bottom, (8, 104, 214)),
                        (bottom, left, (18, 160, 240))):
        draw.polygon([a, b, (x, y)], fill=(*color, 255))


def save_frame(name: str, profile: tuple[tuple[float, Color, Color], ...], corner: int, gem_size: float) -> None:
    """Window frame in eight slices with cut corners and a gem on each of them."""
    size, cut = FRAME * OVERSAMPLE, corner * OVERSAMPLE
    image = Image.new("RGBA", (size, size))
    draw = ImageDraw.Draw(image)

    def outline(inset: float) -> list[Point]:
        a, b, c = inset, size - inset, cut
        return [(a + c, a), (b - c, a), (b, a + c), (b, b - c), (b - c, b), (a + c, b), (a, b - c), (a, a + c)]
    inset = FRAME_MARGIN * OVERSAMPLE
    for width, light, shade in profile:
        points = outline(inset)
        middle = (size / 2, size / 2)
        for i, start in enumerate(points):
            # Sides that face up or left catch the light.
            color = light if i in (0, 5, 6, 7) else shade
            draw.polygon([start, points[(i + 1) % 8], middle], fill=(*color, 255))
        inset += width * OVERSAMPLE
    draw.polygon(outline(inset), fill=(0, 0, 0, 0))
    place = (FRAME_MARGIN + corner * 0.73) * OVERSAMPLE
    for x in (place, size - place):
        for y in (place, size - place):
            gem(draw, x, y, gem_size * OVERSAMPLE)
    small = image.resize((FRAME, FRAME), Image.Resampling.LANCZOS)
    small.save(MEDIA / f"{name}.tga")
    in_bronze(small).save(MEDIA / f"{name}-bronze.tga")
    in_bronze(small, RED).save(MEDIA / f"{name}-red.tga")


def save_facets() -> None:
    """Cut diamonds that grow into each other, fainter towards the lower edge."""
    width, height, scale = 1024, 128, 4
    column, row = 64, 46
    chance = random.Random(11)
    corners: dict[tuple[int, int], Point] = {}
    for x in range(-1, width // column + 3):
        for y in range(-1, height // row + 3):
            shift = column / 2 if y % 2 else 0
            corners[x, y] = (
                x * column + shift + chance.uniform(-0.22, 0.22) * column,
                y * row + chance.uniform(-0.2, 0.2) * row,
            )
    facets = Image.new("L", (width * scale, height * scale))
    draw = ImageDraw.Draw(facets)

    def scaled(points: list[Point]) -> list[Point]:
        return [(x * scale, y * scale) for x, y in points]

    edges: list[list[Point]] = []
    for x in range(-1, width // column + 2):
        for y in range(-1, height // row + 2):
            here, right = corners[x, y], corners[x + 1, y]
            side = x + (1 if y % 2 else 0)
            for tip in (corners[side, y + 1], corners.get((side, y - 1))):
                if tip:
                    draw.polygon(scaled([here, right, tip]), fill=int(chance.random() ** 2.2 * 120))
                    edges += [[here, tip], [right, tip]]
            edges.append([here, right])
    for edge in edges:
        draw.line(scaled(edge), fill=chance.choice((40, 70, 150)), width=scale)
    fall = field(width, height, lambda _, y: max(0, 1 - y) ** 1.4)
    save("facets", ImageChops.multiply(facets.resize((width, height), Image.Resampling.LANCZOS), fall))


def save_logo() -> None:
    """Lettering and emblem out of the logo, without the specks around them."""
    logo = Image.open(Path(__file__).with_name("logo.png")).convert("RGBA")
    solid = logo.getchannel("A").point(lambda value: 255 if value > 90 else 0)
    # Opening removes specks and thin fringes, the wide closing keeps the soft edge.
    solid = solid.filter(ImageFilter.MinFilter(7)).filter(ImageFilter.MaxFilter(9))
    logo.putalpha(ImageChops.darker(logo.getchannel("A"), solid.filter(ImageFilter.GaussianBlur(1))))
    parts = {"logo": ((30, 150, 1760, 570), (512, 128)), "emblem": ((1770, 130, 2172, 570), (128, 128))}
    for name, (area, size) in parts.items():
        part = logo.crop(area)
        part = part.crop(part.getbbox())
        scale = min(size[0] / part.width, size[1] / part.height)
        # Premultiplied, otherwise hidden colours bleed into the edge.
        part = part.convert("RGBa").resize((round(part.width * scale), round(part.height * scale)),
                                           Image.Resampling.LANCZOS).convert("RGBA")
        ground = Image.new("RGBA", size)
        ground.paste(part, ((size[0] - part.width) // 2, (size[1] - part.height) // 2))
        ground.save(MEDIA / f"{name}.tga")


DISC = (18, 18, 40, 255)
# Around the book and the gem above it in guidefusion-symbol.png.
BOOK = ((400, 200), (445, 285), (590, 240), (638, 290), (638, 526), (520, 510), (400, 594),
        (280, 510), (155, 526), (155, 290), (205, 240), (355, 285))


def save_round_emblem() -> None:
    """The book of the emblem on a dark disc, for the round border at the minimap."""
    symbol = Image.open(Path(__file__).with_name("guidefusion-symbol.png")).convert("RGBA")
    middle, reach = (400, 400), 322
    # Only the book: the emblem's own ring would double the border.
    book = Image.new("L", symbol.size)
    ImageDraw.Draw(book).polygon(BOOK, fill=255)
    disc = Image.new("RGBA", symbol.size, DISC)
    disc.paste(symbol, (0, 0), ImageChops.darker(symbol.getchannel("A"), book.filter(ImageFilter.GaussianBlur(5))))
    disc = disc.crop((middle[0] - reach, middle[1] - reach, middle[0] + reach, middle[1] + reach))
    edge = Image.new("L", disc.size)
    ImageDraw.Draw(edge).ellipse((2, 2, disc.width - 3, disc.height - 3), fill=255)
    disc = disc.resize((64, 64), Image.Resampling.LANCZOS)
    disc.putalpha(edge.resize((64, 64), Image.Resampling.LANCZOS))
    disc.save(MEDIA / "emblem-round.tga")


def main() -> None:
    MEDIA.mkdir(exist_ok=True)
    for name, (painter, size) in ICONS.items():
        save(name, drawn(painter).resize((size, size), Image.Resampling.LANCZOS))
    halo = drawn(traveller).filter(ImageFilter.GaussianBlur(CANVAS * 0.05))
    save("traveller-halo", ImageChops.add(halo, halo).resize((64, 64), Image.Resampling.LANCZOS))
    save("header", gradient(8, 64, lambda t: (1 - t) ** 1.6))
    save("line-shadow", gradient(8, 32, lambda t: math.sin(math.pi * t) ** 1.5))
    # Lines: full in the middle, soft at both sides and a little darker there.
    core = field(8, 16, lambda x, y: (1 - abs(y)) * 4.2)
    save_shaded("line-core", field(8, 16, lambda x, y: 1 - 0.3 * abs(y) ** 2), core)
    for share in FADES:
        def ends(x: float, share: int = share) -> float:
            # Both halves together are as strong as the middle at the usual opacity.
            return min(1.0, (1 - abs(x)) / 2 * share) ** 0.737
        save(f"line-shadow-{share}", field(64, 32, lambda x, y: math.cos(math.pi / 2 * y) ** 1.5 * ends(x)))
        save_shaded(f"line-core-{share}", field(64, 16, lambda x, y: 1 - 0.3 * abs(y) ** 2),
                    field(64, 16, lambda x, y: min(1.0, (1 - abs(y)) * 4.2) * ends(x)))
    save("glow", field(64, 64, lambda x, y: max(0.0, 1 - math.hypot(x, y)) ** 1.8))
    save_arrow()
    save_crystal_arrow()
    save_frame("frame", PROFILE, 8, 7)
    save_facets()
    # Grounds that fade out: to the right, and upwards into a picture.
    save("fade", field(128, 8, lambda x, y: ((1 - x) / 2) ** 1.4))
    save("rise", gradient(8, 128, lambda t: t * t * (3 - 2 * t)))
    save_preview_mask()
    save_logo()
    save_round_emblem()
    shadow = Image.new("L", (64, 64))
    ImageDraw.Draw(shadow).rectangle((16, 16, 47, 47), fill=255)
    save("shadow", shadow.filter(ImageFilter.GaussianBlur(5)))


if __name__ == "__main__":
    main()
