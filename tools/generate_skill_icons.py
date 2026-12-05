"""Skill icons (Mor, 2026-12-05): a small picture for each skill, so it reads at
a glance like MapleStory's skill icons, instead of a word on the button.

For now the Archer's skills and the two paths of Multi Shot and Piercing Arrow.
The Warrior and the Mage keep their words until they get icons too.

Drawn with the asset generator's Canvas (same outline and palette as the item
icons) on a 48 grid, saved at 128 px to client/assets/ui/skills/<id>.png.
The game finds an icon by skill id, or by path id once a path is taken
(scripts/ui/skill_icons.gd). Run: python tools/generate_skill_icons.py
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import generate_assets as ga  # noqa: E402

Canvas = ga.Canvas
OUTLINE = ga.OUTLINE
WHITE = ga.WHITE
GOLD = ga.GOLD

OUT = Path(__file__).resolve().parent.parent / "client" / "assets" / "ui" / "skills"
SIZE = 128

WOOD = (176, 116, 64, 255)
WOOD_DARK = (122, 76, 42, 255)
STEEL = (214, 224, 236, 255)
FLETCH = (236, 84, 84, 255)
FLETCH_LIGHT = (255, 164, 150, 255)
GREEN = (120, 214, 98, 255)
GREEN_DARK = (62, 150, 72, 255)
SKY = (120, 200, 255, 255)
SKY_LIGHT = (200, 238, 255, 255)
SPIRIT = (140, 236, 255, 255)
SPIRIT_DEEP = (70, 150, 255, 255)
CLOUD = (226, 232, 246, 255)
CLOUD_DARK = (164, 172, 200, 255)
RED = (232, 64, 76, 255)
RED_LIGHT = (255, 140, 140, 255)
IRIS = (255, 196, 60, 255)
IRIS_DARK = (214, 120, 30, 255)
BOOT = (150, 96, 60, 255)
BOOT_LIGHT = (196, 136, 88, 255)
WING = (246, 250, 255, 255)
SLIME = (110, 200, 120, 255)
SLIME_BLUE = (100, 160, 236, 255)


def _unit(tail, tip):
    dx, dy = tip[0] - tail[0], tip[1] - tail[1]
    length = math.hypot(dx, dy) or 1.0
    return dx / length, dy / length


def arrow(c: Canvas, tail, tip, shaft=WOOD, head=STEEL, fletch=FLETCH, width=2.6, head_len=7.0):
    """An arrow from tail to tip: outlined shaft, steel head, two red feathers."""
    ux, uy = _unit(tail, tip)
    px, py = -uy, ux  # across the shaft
    base = (tip[0] - ux * head_len, tip[1] - uy * head_len)
    c.line([tail, base], fill=OUTLINE, width=width + 1.6)
    c.line([tail, base], fill=shaft, width=width)
    half = head_len * 0.55
    c.polygon(
        [tip, (base[0] + px * half, base[1] + py * half), (base[0] - px * half, base[1] - py * half)],
        head,
    )
    for side in (1, -1):  # feathers
        a = (tail[0] + ux * 1.0, tail[1] + uy * 1.0)
        b = (tail[0] + ux * 7.0, tail[1] + uy * 7.0)
        out_a = (a[0] + px * side * 4.2 - ux * 1.5, a[1] + py * side * 4.2 - uy * 1.5)
        out_b = (b[0] + px * side * 2.0, b[1] + py * side * 2.0)
        c.polygon([a, out_a, out_b, b], fletch)


def streaks(c: Canvas, tail, tip, color, count=3, spread=3.2, width=1.4):
    """Speed lines behind an arrow."""
    ux, uy = _unit(tail, tip)
    px, py = -uy, ux
    layer = c.layer()
    for i in range(count):
        off = (i - (count - 1) / 2) * spread
        start = (tail[0] - ux * 9 + px * off, tail[1] - uy * 9 + py * off)
        end = (tail[0] - ux * 1 + px * off, tail[1] - uy * 1 + py * off)
        layer.line([start, end], fill=color, width=width)
    c.blend(layer)


def glow(c: Canvas, cx, cy, r, color, alpha=110):
    layer = c.layer()
    for k in range(5):
        rr = r * (1 - k * 0.16)
        layer.ellipse(cx, cy, rr, rr, color[:3] + (alpha // 5 + k * 8,), outline=False)
    c.blend(layer)


def sparkle(c: Canvas, cx, cy, r, color=WHITE):
    c.polygon(
        [(cx, cy - r), (cx + r * 0.28, cy - r * 0.28), (cx + r, cy), (cx + r * 0.28, cy + r * 0.28),
         (cx, cy + r), (cx - r * 0.28, cy + r * 0.28), (cx - r, cy), (cx - r * 0.28, cy - r * 0.28)],
        color,
        outline=False,
    )


def slime(c: Canvas, cx, cy, r, color):
    c.polygon(
        [(cx - r, cy + r * 0.6), (cx - r * 0.9, cy - r * 0.2), (cx - r * 0.4, cy - r * 0.8),
         (cx + r * 0.4, cy - r * 0.8), (cx + r * 0.9, cy - r * 0.2), (cx + r, cy + r * 0.6)],
        color,
    )
    c.ellipse(cx - r * 0.35, cy - r * 0.05, r * 0.14, r * 0.2, OUTLINE, outline=False)
    c.ellipse(cx + r * 0.35, cy - r * 0.05, r * 0.14, r * 0.2, OUTLINE, outline=False)


# ---------------------------------------------------------------- the icons

def multi_shot(c: Canvas) -> None:
    """Three arrows fanning out from one bow hand."""
    for angle in (-30, 0, 30):
        a = math.radians(-45 + angle)
        tip = (12 + math.cos(a) * 34, 36 + math.sin(a) * 34)
        tail = (12 + math.cos(a) * 9, 36 + math.sin(a) * 9)
        arrow(c, tail, tip, width=2.8, head_len=7.5)


def volley(c: Canvas) -> None:
    """A wide fan of seven arrows."""
    glow(c, 24, 24, 21, GOLD, 70)
    for angle in (-54, -36, -18, 0, 18, 36, 54):
        a = math.radians(-45 + angle)
        tip = (11 + math.cos(a) * 36, 37 + math.sin(a) * 36)
        tail = (11 + math.cos(a) * 19, 37 + math.sin(a) * 19)
        c.line([(11 + math.cos(a) * 4, 37 + math.sin(a) * 4), tail], fill=(255, 236, 150, 200), width=1.2)
        arrow(c, tail, tip, width=2.2, head_len=6)


def focus(c: Canvas) -> None:
    """Three arrows close together, all into one target."""
    c.ellipse(36, 13, 9, 9, RED)
    c.ellipse(36, 13, 5.5, 5.5, WHITE, outline=False)
    c.ellipse(36, 13, 2.5, 2.5, RED, outline=False)
    for off in (-4.5, 0, 4.5):
        arrow(c, (6 + off * 0.7, 41 + off * 0.7), (33 + off * 0.25, 16 + off * 0.25), head_len=6)


def piercing_arrow(c: Canvas) -> None:
    """One arrow going right through a row of slimes."""
    streaks(c, (4, 44), (45, 3), SKY_LIGHT, count=3, spread=3.0)
    arrow(c, (4, 44), (45, 3), width=3.0, head_len=8)
    slime(c, 16, 33, 8.5, SLIME)
    slime(c, 30, 19, 8.5, SLIME_BLUE)
    for x, y in ((16, 33), (30, 19)):  # the shaft shows through each slime
        c.line([(x - 6, y + 6), (x + 6, y - 6)], fill=OUTLINE, width=4.4)
        c.line([(x - 6, y + 6), (x + 6, y - 6)], fill=WOOD, width=2.8)


def lance(c: Canvas) -> None:
    """A big golden arrow with a wide glow."""
    glow(c, 25, 23, 21, GOLD, 120)
    streaks(c, (6, 42), (43, 5), (255, 236, 150, 255), count=5, spread=3.0, width=1.8)
    arrow(c, (6, 42), (43, 5), shaft=GOLD, head=(255, 246, 200, 255),
          fletch=IRIS_DARK, width=5.0, head_len=11)


def heartseeker(c: Canvas) -> None:
    """An arrow stuck in a red heart."""
    c.polygon(
        [(30, 40), (16, 27), (14, 19), (18, 13), (24, 13), (30, 19), (36, 13), (42, 13),
         (46, 19), (44, 27)],
        RED,
    )
    c.ellipse(20, 18, 3, 2, RED_LIGHT, outline=False)
    arrow(c, (4, 44), (31, 23), width=2.8, head_len=7)
    sparkle(c, 40, 9, 4, (255, 240, 160, 255))


def eagle_eye(c: Canvas) -> None:
    """A sharp golden eye under a hawk's brow."""
    c.polygon([(5, 25), (14, 15), (24, 12), (34, 15), (43, 25), (34, 34), (24, 37), (14, 34)], WHITE)
    c.ellipse(24, 25, 9, 9, IRIS)
    c.ellipse(24, 25, 5.5, 5.5, IRIS_DARK, outline=False)
    c.ellipse(24, 25, 3.6, 5.2, OUTLINE, outline=False)
    c.ellipse(21, 21.5, 2.2, 2.2, WHITE, outline=False)
    c.polygon([(3, 15), (16, 7), (30, 6), (45, 13), (34, 12), (22, 13), (12, 17)], WOOD_DARK)
    sparkle(c, 41, 36, 4.5, (255, 236, 150, 255))


def arrow_rain(c: Canvas) -> None:
    """A cloud raining arrows."""
    for x, y in ((12, 26), (22, 33), (32, 27), (40, 36)):
        arrow(c, (x + 3, y - 12), (x - 1, y + 8), width=2.0, head_len=5.5)
    c.ellipse(16, 13, 9, 7, CLOUD)
    c.ellipse(28, 10, 10, 8.5, CLOUD)
    c.ellipse(37, 15, 7.5, 6, CLOUD)
    c.rect(11, 13, 42, 20, CLOUD, radius=4, outline=False)
    c.line([(12, 20), (41, 20)], fill=CLOUD_DARK, width=2)


def spirit_arrow(c: Canvas) -> None:
    """A glowing blue spirit arrow with a ghostly trail."""
    glow(c, 26, 22, 20, SPIRIT, 130)
    layer = c.layer()
    for i in range(6):
        t = i / 5
        layer.ellipse(8 + t * 16, 40 - t * 16, 6 - t * 3.5, 6 - t * 3.5,
                      SPIRIT_DEEP[:3] + (int(60 + 80 * t),), outline=False)
    c.blend(layer)
    arrow(c, (9, 39), (43, 5), shaft=SPIRIT, head=WHITE, fletch=SPIRIT_DEEP, width=3.4, head_len=9)
    sparkle(c, 13, 13, 4)
    sparkle(c, 38, 32, 3)


def bow_mastery(c: Canvas) -> None:
    """A strong bow with a gold star: better with the bow."""
    limb = ga.arc_points(30, 22, 17, 19, 120, 240, 24)
    c.line(limb, fill=OUTLINE, width=6.5)
    c.line(limb, fill=WOOD, width=4.2)
    c.line([limb[0], limb[-1]], fill=WHITE, width=1.2)
    c.rect(11, 19, 16, 26, WOOD_DARK, radius=1.5)
    c.ellipse(36, 36, 9, 9, GOLD)
    sparkle(c, 36, 36, 6.5, WHITE)
    sparkle(c, 40, 10, 3.5, (255, 236, 150, 255))


def fleet_foot(c: Canvas) -> None:
    """A winged boot, with speed lines."""
    for y in (20, 26, 32):
        c.line([(3, y), (11, y)], fill=SKY, width=1.6)
    c.rect(14, 30, 38, 41, BOOT, radius=5)
    c.rect(24, 12, 37, 34, BOOT, radius=3)
    c.rect(23, 11, 38, 17, BOOT_LIGHT, radius=2)
    c.rect(14, 38, 38, 42, WOOD_DARK, radius=1.5)
    c.polygon([(37, 22), (46, 10), (45, 17), (48, 15), (45, 24), (47, 24), (40, 30)], WING)
    c.line([(40, 23), (44, 16)], fill=CLOUD_DARK, width=1.0)


def keen_eyes(c: Canvas) -> None:
    """A sight on a target with a burst: critical hits."""
    c.ellipse(24, 24, 16, 16, (0, 0, 0, 0))
    c.line(ga.arc_points(24, 24, 16, 16, 0, 360, 40), fill=OUTLINE, width=4.2)
    c.line(ga.arc_points(24, 24, 16, 16, 0, 360, 40), fill=RED, width=2.4)
    for a, b in (((24, 3), (24, 13)), ((24, 35), (24, 45)), ((3, 24), (13, 24)), ((35, 24), (45, 24))):
        c.line([a, b], fill=OUTLINE, width=3.6)
        c.line([a, b], fill=WHITE, width=1.8)
    c.polygon([(24, 15), (26.5, 21.5), (33, 24), (26.5, 26.5), (24, 33), (21.5, 26.5),
               (15, 24), (21.5, 21.5)], IRIS)
    sparkle(c, 24, 24, 3.2, WHITE)


ICONS = {
    "multi_shot": multi_shot,
    "volley": volley,
    "focus": focus,
    "piercing_arrow": piercing_arrow,
    "lance": lance,
    "heartseeker": heartseeker,
    "eagle_eye": eagle_eye,
    "arrow_rain": arrow_rain,
    "spirit_arrow": spirit_arrow,
    "bow_mastery": bow_mastery,
    "fleet_foot": fleet_foot,
    "keen_eyes": keen_eyes,
}


def build() -> dict:
    icons = {}
    for name, paint in ICONS.items():
        c = Canvas(48)
        paint(c)
        icons[name] = c.finish(SIZE)
    return icons


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    for name, image in build().items():
        image.save(OUT / f"{name}.png")
    print(f"{len(ICONS)} skill icons -> {OUT}")


if __name__ == "__main__":
    main()
