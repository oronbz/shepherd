"""Gopher: a chubby, glossy Go Gopher with sparkling eyes and a tiny laptop.

Smooth fills, a deep blue outline and soft shading keep him in the same family
as Squishy and Boba Buddy. Every pose reuses the same curves, with no noise.

Adapted from Renee French's Go Gopher, CC BY 4.0:
https://go.dev/doc/gopher/README
See assets/avatars/gopher/ATTRIBUTION.md for the artwork credit.
"""

import math
from PIL import Image, ImageChops, ImageDraw, ImageFilter

from ink import CELL, RIM, RIM_WIDTH, capsule, ellipse, rotate, rounded_rect, scale

ID = 'gopher'
NAME = 'Gopher'
PIXEL_SCALE = 2
S = 8
SIZE = CELL * S

OUTLINE = (27, 64, 101)
CYAN = (108, 213, 241)
CYAN_DEEP = (62, 174, 222)
CYAN_LIGHT = (184, 238, 251)
BELLY = (214, 246, 253)
LID = (128, 221, 244)
CREAM = (255, 238, 201)
CREAM_DEEP = (241, 203, 150)
WHITE = (255, 255, 255)
EYE_SHADE = (184, 208, 233)
PUPIL = (24, 31, 56)
NOSE = (70, 62, 82)
BLUSH = (255, 150, 178)
MOUTH = (171, 66, 94)
TONGUE = (255, 149, 167)
PINK = (255, 139, 171)
GOLD = (255, 206, 92)
AMBER = (255, 176, 66)
SILVER = (232, 237, 246)
SILVER_DEEP = (188, 198, 218)

LINE = 2.2
BASE = (64, 110)
FIT = .97


def bezier(start, *segments, steps=28):
    points = [start]
    for a, b, end in segments:
        origin = points[-1]
        for i in range(1, steps + 1):
            t = i / steps
            u = 1 - t
            points.append((u**3*origin[0] + 3*u*u*t*a[0] + 3*u*t*t*b[0] + t**3*end[0],
                           u**3*origin[1] + 3*u*u*t*a[1] + 3*u*t*t*b[1] + t**3*end[1]))
    return points


def mirrored(points):
    return [(128 - x, y) for x, y in reversed(points)]


def heart(x, y, size):
    return [(x + size * math.sin(t)**3,
             y - size * (13*math.cos(t) - 5*math.cos(2*t) - 2*math.cos(3*t) - math.cos(4*t)) / 16)
            for t in (math.tau * i / 80 for i in range(80))]


def star(x, y, r):
    return [(x + (r if k % 2 == 0 else r * .34) * math.cos(math.tau * k / 8 - math.pi / 2),
             y + (r if k % 2 == 0 else r * .34) * math.sin(math.tau * k / 8 - math.pi / 2)) for k in range(8)]


def soft(mask, radius):
    return mask.filter(ImageFilter.GaussianBlur(radius * S))


HALF = bezier((64, 21), ((80, 21), (92.5, 30), (92.5, 46)), ((92.5, 62), (96.5, 76), (96, 90)),
              ((95.5, 102), (82, 108), (64, 108)))
BODY = HALF + mirrored(HALF)[1:-1]


class Art:
    def __init__(self):
        self.image = Image.new('RGBA', (SIZE, SIZE), (0, 0, 0, 0))
        self.draw = ImageDraw.Draw(self.image)

    def mask(self, *shapes):
        mask = Image.new('L', (SIZE, SIZE), 0)
        draw = ImageDraw.Draw(mask)
        for points in shapes:
            draw.polygon([(x * S, y * S) for x, y in points], fill=255)
        return mask

    def path(self, points, width):
        mask = Image.new('L', (SIZE, SIZE), 0)
        self.trace(ImageDraw.Draw(mask), points, width, 255)
        return mask

    @staticmethod
    def trace(draw, points, width, fill):
        points = [(x * S, y * S) for x, y in points]
        draw.line(points, fill=fill, width=round(width * S), joint='curve')
        radius = width * S / 2
        for x, y in (points[0], points[-1]):
            draw.ellipse((x - radius, y - radius, x + radius, y + radius), fill=fill)

    def paint(self, colour, mask):
        self.image.paste(colour + (255,), (0, 0), mask)

    def glaze(self, colour, mask, alpha=255):
        layer = Image.new('RGBA', (SIZE, SIZE), colour + (0,))
        layer.putalpha(mask.point(lambda v: v * alpha // 255))
        self.image.alpha_composite(layer)

    def outline(self, mask, width=LINE, colour=OUTLINE):
        blurred = soft(mask, width * .37)
        self.paint(colour, ImageChops.subtract(blurred.point(lambda v: 255 if v > 22 else 0),
                                              blurred.point(lambda v: 255 if v > 233 else 0)))

    def shape(self, points, colour, width=LINE):
        mask = self.mask(points)
        self.paint(colour, mask)
        if width:
            self.outline(mask, width)
        return mask

    def stroke(self, points, width, colour=OUTLINE):
        self.trace(self.draw, points, width, colour + (255,))

    def sticker(self, points, colour, width=1.6):
        mask = self.mask(points)
        self.paint(OUTLINE, soft(mask, width * .5).point(lambda v: 255 if v > 30 else 0))
        self.paint(colour, mask)

    def finish(self):
        spread = soft(self.image.getchannel('A'), RIM_WIDTH * .5)
        halo = Image.new('RGBA', (SIZE, SIZE), RIM + (0,))
        halo.putalpha(spread.point(lambda v: 255 if v > 12 else 0))
        halo.alpha_composite(self.image)
        size = CELL * PIXEL_SCALE
        small = halo.convert('RGBa').resize((size, size), Image.Resampling.LANCZOS).convert('RGBA')
        small.putalpha(small.getchannel('A').point(lambda v: 0 if v < 10 else 255 if v > 245 else v))
        return small


def pose(**changes):
    values = dict(lift=0, sx=1, sy=1, lean=0, eyes='open', look=(0, 0), mouth='shut', arms=(24, 24),
                  ears=0, nod=0, blush=0, laptop=False, tap=0, hearts=0, sparkle=0, bang=False, zzz=0)
    values.update(changes)
    return values


def draw_eye(art, p, side, face):
    kind = p['eyes']
    cx, cy = 64 + side * 15, 45.5
    w, h = (28.5, 31) if kind == 'wide' else (27, 29)
    white = art.mask(face(rotate(ellipse(cx, cy, w, h), (cx, cy), side * 5)))

    if kind in ('closed', 'joy', 'sleep'):
        art.paint(LID, white)
        art.glaze(CYAN_DEEP, ImageChops.multiply(white, soft(ImageChops.subtract(
            white, ImageChops.offset(white, 0, -round(4 * S))), 2)), 120)
        art.outline(white, 1.9)
        if kind == 'joy':
            lash = bezier((cx - 8, cy + 4.5), ((cx - 5, cy - 4.5), (cx + 5, cy - 4.5), (cx + 8, cy + 4.5)))
        else:
            drop = 4 if kind == 'sleep' else 2.5
            lash = bezier((cx - 8, cy + drop - 2), ((cx - 4, cy + drop + 4), (cx + 4, cy + drop + 4),
                                                   (cx + 8, cy + drop - 2)))
        art.stroke(face(lash), 2.3)
        return

    art.paint(WHITE, white)
    brow = ImageChops.subtract(white, ImageChops.offset(white, 0, round(5 * S)))
    art.glaze(EYE_SHADE, ImageChops.multiply(white, soft(brow, 2.2)), 215)

    dx, dy = p['look']
    size = {'happy': 12, 'wide': 8}.get(kind, 10)
    px, py = cx - side * 3 + dx, cy + 1.5 + dy
    inside = lambda points: ImageChops.multiply(white, art.mask(face(points)))
    art.paint(PUPIL, inside(ellipse(px, py, size, size * 1.08)))
    art.paint(WHITE, inside(ellipse(px - size * .2, py - size * .23, size * .38, size * .38)))
    art.paint(WHITE, inside(ellipse(px + size * .22, py + size * .24, size * .17, size * .17)))
    if kind == 'happy':
        art.paint(WHITE, inside(ellipse(px - size * .3, py + size * .22, size * .13, size * .13)))
    elif kind == 'sleepy':
        lid = bezier((cx - 16, cy - 1), ((cx - 8, cy + 1.5), (cx + 8, cy + 1.5), (cx + 16, cy - 1)))
        art.paint(LID, inside(lid + [(cx + 16, cy - 20), (cx - 16, cy - 20)]))
        art.paint(OUTLINE, ImageChops.multiply(white, art.path(face(lid), 1.7)))
    art.outline(white, 1.9)


def draw_muzzle(art, p, face):
    if p['mouth'] == 'open':
        mouth = art.shape(face(ellipse(64, 69.5, 11, 11.5)), MOUTH, 1.6)
        art.paint(TONGUE, ImageChops.multiply(mouth, art.mask(face(ellipse(64, 74, 8, 6)))))
        art.outline(mouth, 1.6)
    art.shape(face(rounded_rect(64, 68.5, 7.6, 8.4, 2.2)), WHITE, 1.5)
    art.stroke(face([(64, 66), (64, 71.9)]), 1)

    puffs = art.mask(face(ellipse(59.4, 62.5, 12, 10.6)), face(ellipse(68.6, 62.5, 12, 10.6)))
    art.paint(CREAM, puffs)
    art.glaze(CREAM_DEEP, ImageChops.multiply(puffs, soft(ImageChops.subtract(
        puffs, ImageChops.offset(puffs, 0, -round(2.5 * S))), 1.2)), 150)
    art.outline(puffs, 1.7)

    art.shape(face(ellipse(64, 57.1, 10.4, 7.4)), NOSE, 1.5)
    art.paint(WHITE, art.mask(face(ellipse(62.2, 55.7, 3, 1.8))))


def render(p, seed):
    art = Art()

    def place(points):
        points = scale(points, BASE, p['sx'] * FIT, p['sy'] * FIT)
        if p['lean']:
            points = rotate(points, (64, 104), p['lean'])
        return [(x, y - p['lift']) for x, y in points]

    def face(points):
        return place([(x, y + p['nod']) for x, y in points])

    def desk(points):
        return scale(points, BASE, FIT, FIT)

    for side in (-1, 1):
        centre = (64 + side * 22.5, 25)
        swing = lambda points: place(rotate(points, (64 + side * 19, 31), side * p['ears'] * 11))
        ear = art.shape(swing(ellipse(*centre, 11.5, 11.5)), CYAN)
        art.paint(CYAN_DEEP, ImageChops.multiply(ear, art.mask(swing(ellipse(centre[0] - side * .8, centre[1] + .8, 5.6, 5.6)))))
        art.outline(ear)

    for side in () if p['laptop'] else (-1, 1):
        foot = rotate(ellipse(64 + side * 15, 108.3, 14.5, 8.6), (64 + side * 15, 108.3), side * 10)
        art.shape(place(foot), CREAM, 2)
        for dx in (-1.9, 1.9):
            x = 64 + side * 15 + dx + side * 1.3
            art.stroke(place([(x, 110), (x + side * .3, 112)]), 1.1)

    region = art.mask(place(BODY))
    inside = lambda mask: ImageChops.multiply(region, mask)
    art.paint(CYAN, region)
    art.glaze(CYAN_LIGHT, inside(soft(art.mask(place(ellipse(50, 34, 40, 30))), 7)), 170)
    core = soft(ImageChops.offset(region, -round(3 * S), -round(4 * S)), 6)
    art.glaze(CYAN_DEEP, inside(ImageChops.invert(core)), 215)
    art.glaze(BELLY, inside(soft(art.mask(place(ellipse(64, 90, 33, 31))), 3.2)), 205)
    art.outline(region)
    gloss = bezier((47.5, 28.2), ((50, 26.4), (54, 25.2), (58.5, 25)))
    art.glaze(WHITE, art.path(place(gloss), 2.3), 235)
    art.glaze(WHITE, art.mask(place(ellipse(44.2, 30.9, 2.2, 2.4))), 235)

    for side in (-1, 1):
        cheek = art.mask(face(ellipse(64 + side * 21.5, 64.5, 9.5, 5.4)))
        art.glaze(BLUSH, inside(soft(cheek, .7)), 250 if p['blush'] else 205)

    for side in (-1, 1):
        draw_eye(art, p, side, face)
    draw_muzzle(art, p, face)

    if p['laptop']:
        for index, side in enumerate((-1, 1)):
            dip = 2.4 if p['tap'] == index else -1.6
            art.shape(place(capsule(64 + side * 31.5, 84.5, 64 + side * 23, 90.5 + dip, 3.7, 4.1)), CREAM, 1.9)
        lid = art.shape(desk(rounded_rect(64, 96.2, 49, 22.5, 4.2)), SILVER)
        art.glaze(SILVER_DEEP, ImageChops.multiply(lid, soft(art.mask(desk(rounded_rect(64, 106, 60, 14, 3))), 3)), 200)
        art.glaze(WHITE, ImageChops.multiply(lid, art.path(desk([(45, 89.3), (56.5, 89.3)]), 1.6)), 220)
        art.outline(lid)
        art.sticker(desk(heart(64, 96.6, 3.9)), CYAN, 1.3)
        art.shape(desk(rounded_rect(64, 108.6, 55, 5.8, 2.7)), SILVER_DEEP, 2)
    else:
        for side, angle in zip((-1, 1), p['arms']):
            a = math.radians(angle)
            raised = max(0, -math.cos(a))
            shoulder = (64 + side * (31.3 - 1.5 * raised), 78.5 - 4 * raised)
            reach = 4.2 + 3.4 * raised
            hand = (shoulder[0] + side * reach * math.sin(a), shoulder[1] + reach * math.cos(a))
            art.shape(place(capsule(*shoulder, *hand, 3.5, 3.9)), CREAM, 1.9)

    if p['hearts']:
        bob = p['hearts']
        for x, y, size in ((14, 36 - bob * 3, 4.6), (114, 27 - bob * 4, 3.8)):
            art.sticker(heart(x, y, size), PINK)
    if p['sparkle']:
        for x, y, r in ((13, 40, 5.6 * p['sparkle']), (115, 30, 4.6 * p['sparkle']), (22, 22, 3.2 * p['sparkle'])):
            art.sticker(star(x, y, r), GOLD, 1.4)
    if p['bang']:
        art.sticker(capsule(112, 14, 111.4, 24.5, 2.6, 1.7), AMBER)
        art.sticker(ellipse(111.2, 30.6, 4.4, 4.4), AMBER)
    if p['zzz']:
        for x, y, size in ((106, 36, 6.4), (114.5, 24.5, 4.8))[:p['zzz']]:
            zed = [(x, y), (x + size, y), (x, y + size), (x + size, y + size)]
            art.stroke(zed, 3.4)
            art.stroke(zed, 1.6, WHITE)
    return art.finish()


NEUTRAL = pose()


def breath(i, count, depth=1):
    s = math.sin(math.tau * i / count) * depth
    return dict(sx=round(1 - .008 * s, 4), sy=round(1 + .014 * s, 4))


def idle_step(i):
    look = (-2.6, .4) if i in (4, 5) else (2.8, .4) if i in (9, 10) else (0, 0)
    blink = i in (7, 13)
    return pose(**breath(i, 8), look=look, eyes='closed' if blink else 'open',
                ears=1 if i == 14 else 0), 120 if blink else 240


ANIMATIONS = {
    'idle': ('loop', [idle_step(i) for i in range(16)]),
    'working': ('loop', [
        (pose(**breath(i, 6, .7), laptop=True, tap=i % 2, nod=1.6,
              look=(round(-3 + 1.2 * (i % 6), 1), 5.5), ears=1 if i == 9 else 0), 110)
        for i in range(12)
    ]),
    'finished': ('once', [
        (pose(sx=1.05, sy=.93, eyes='happy', arms=(12, 12)), 110),
        (pose(sx=1.09, sy=.87, eyes='happy', arms=(6, 6)), 100),
        (pose(lift=5, sx=.94, sy=1.06, eyes='joy', mouth='open', arms=(118, 118)), 70),
        (pose(lift=9, sx=.98, sy=1.02, eyes='joy', mouth='open', arms=(146, 146), sparkle=.7), 100),
        (pose(lift=11, eyes='joy', mouth='open', arms=(156, 156), sparkle=1, blush=1), 160),
        (pose(lift=7, sx=.98, sy=1.02, eyes='joy', mouth='open', arms=(140, 140), sparkle=.7, blush=1), 90),
        (pose(sx=1.09, sy=.87, eyes='joy', mouth='open', arms=(46, 46), blush=1), 100),
        (pose(sx=.98, sy=1.03, eyes='happy', mouth='open', arms=(36, 36), blush=1), 120),
        (pose(eyes='happy', mouth='open', blush=1, hearts=.5), 160),
        (pose(eyes='happy', mouth='open', blush=1, hearts=1), 420),
    ]),
    'needs-you': ('hold', [
        (pose(sx=1.05, sy=.93, eyes='wide'), 90),
        (pose(lift=5, sx=.96, sy=1.05, eyes='wide', mouth='open', arms=(34, 120), bang=True), 130),
    ] + [
        (pose(eyes='wide', mouth='open', lean=lean, arms=(30, angle), bang=True), 100)
        for lean, angle in ((0, 150), (-2, 122), (0, 150), (-2, 122), (0, 150), (-2, 122))
    ] + [(pose(eyes='wide', mouth='open', lean=-4, arms=(30, 144), bang=True), 700)]),
    'resting': ('hold', [
        (pose(eyes='sleepy', look=(0, 3), arms=(20, 20)), 200),
        (pose(sx=1.015, sy=.975, lean=1, nod=.6, eyes='sleepy', look=(0, 4), arms=(17, 17)), 200),
        (pose(sx=1.03, sy=.95, lean=2.5, nod=1.2, eyes='sleep', arms=(14, 14)), 180),
        (pose(sx=1.045, sy=.925, lean=4, nod=1.8, eyes='sleep', arms=(12, 12), zzz=1), 180),
        (pose(sx=1.06, sy=.9, lean=5, nod=2.4, eyes='sleep', arms=(10, 10), zzz=2), 180),
    ]),
    'hover': ('loop', [
        (pose(sx=round(1 + .02 * math.sin(math.tau * i / 6), 4), sy=round(.98 - .02 * math.sin(math.tau * i / 6), 4),
              lean=round(3.5 * math.sin(math.tau * i / 12), 3), eyes='joy', mouth='open', blush=1,
              arms=(round(46 + 20 * math.sin(math.tau * i / 6)), round(46 - 20 * math.sin(math.tau * i / 6))),
              hearts=round(.6 + .4 * math.sin(math.tau * i / 12), 3)), 120)
        for i in range(12)
    ]),
}
