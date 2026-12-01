"""Boba Buddy: a chubby capybara hugging a mint-lidded bubble tea.

Smooth caramel fills and warm rounded strokes follow the approved illustration.
The same curves are reused in every pose, without per-frame texture noise.
"""

import math
from PIL import ImageDraw

from ink import SS, Canvas, ellipse, rotate

ID = 'boba-buddy'
NAME = 'Boba Buddy'

INK = (115, 65, 61)
FUR = (233, 177, 130)
MUZZLE = (191, 127, 116)
BLUSH = (220, 134, 125)
TEA = (220, 178, 154)
TEA_TOP = (206, 154, 135)
MINT = (158, 213, 198)
MINT_EDGE = (126, 183, 178)
STRAW = (255, 244, 232)
PINK = (237, 158, 185)


def curve(start, *segments):
    """Sample cubic Beziers in the avatar's 128-pixel coordinate space."""
    points = [start]
    for a, b, end in segments:
        origin = points[-1]
        for i in range(1, 25):
            t = i / 24
            u = 1 - t
            points.append((u**3 * origin[0] + 3*u*u*t*a[0] + 3*u*t*t*b[0] + t**3*end[0],
                           u**3 * origin[1] + 3*u*u*t*a[1] + 3*u*t*t*b[1] + t**3*end[1]))
    return points


def heart(x, y, size):
    return [(x + size * math.sin(t)**3,
             y - size * (13*math.cos(t) - 5*math.cos(2*t) - 2*math.cos(3*t) - math.cos(4*t)) / 16)
            for t in (math.tau * i / 80 for i in range(80))]


def pose(**changes):
    values = dict(lift=0, breath=0, tilt=0, dip=0, sip=0, wave=0,
                  eyes='happy', mouth='sip', cheer=0, hearts=0, sleep=0, alert=False)
    values.update(changes)
    return values


def render(p, seed):
    # seed is part of the shared renderer interface; these flat fills need no noise.
    canvas = Canvas(FUR, FUR, INK)
    draw = ImageDraw.Draw(canvas.image)

    def body(points):
        # Reserve headroom for the hop, tilted ears, and floating hearts.
        return [(64 + (x - 64) * .92 * (1 + p['breath'] * .008),
                 110 + (y - 110) * .92 * (1 + p['breath'] * .014) - p['lift']) for x, y in points]

    def face(points):
        points = rotate(points, (64, 64), p['tilt'])
        return body([(x, y + p['dip']) for x, y in points])

    def stroke(points, width=1.9, colour=INK, transform=body, closed=False):
        points = [(x*SS, y*SS) for x, y in transform(points)]
        if closed:
            points.append(points[0])
        draw.line(points, fill=colour, width=round(width*SS), joint='curve')
        radius = width*SS/2
        for x, y in (points[0], points[-1]):
            draw.ellipse((x-radius, y-radius, x+radius, y+radius), fill=colour)

    def fill(points, colour, width=1.9, transform=body):
        draw.polygon([(x*SS, y*SS) for x, y in transform(points)], fill=colour)
        if width:
            stroke(points, width, transform=transform, closed=True)

    def line(start, *segments, width=1.9, colour=INK, transform=body):
        stroke(curve(start, *segments), width, colour, transform)

    # The broad seated body and fluffy shoulder edges stay behind the giant cheeks.
    fill(curve((34, 64), ((25, 71), (20, 82), (20, 94)),
               ((16, 104), (28, 111), (43, 110)), ((57, 112), (85, 112), (98, 106)),
               ((111, 100), (108, 81), (96, 65)), ((76, 58), (50, 58), (34, 64))), FUR)
    for side in (-1, 1):
        def flank(points):
            return body([(64 + side*(x-64), y) for x, y in points])
        for x, y in ((99, 71), (102, 76), (106, 87)):
            stroke([(x-2, y-1), (x+1, y+1)], 1.6, transform=flank)
        line((91, 81), ((89, 84), (91, 86), (93, 83)), ((93, 88), (96, 86), (96, 83)),
             width=1.4, colour=MUZZLE, transform=flank)
        line((91, 92), ((87, 97), (89, 104), (93, 107)), width=1.6, transform=flank)

    # Little feet, with visible toes even at native desktop size.
    for x, y, angle in ((38, 108, -12), (91, 106, -22)):
        foot = rotate(ellipse(x, y, 15, 7.5), (x, y), angle)
        fill(foot, MUZZLE, 1.7)
        for dx in (-3, 1, 5):
            stroke([(x+dx, y), (x+dx+.6, y+2.5)], 1.1)

    # Small high-set ears, never round teddy-bear ears at the sides of the face.
    fill(curve((34, 28), ((20, 19), (26, 9), (34, 14)), ((39, 17), (40, 22), (40, 25))), MUZZLE, transform=face)
    fill(curve((87, 23), ((91, 11), (98, 10), (101, 16)), ((106, 23), (97, 28), (94, 31))), MUZZLE, transform=face)

    # Wide cheek jowls, shallow crown, and no seam across the chin.
    puff = p['sip'] * 7
    head = curve((35, 67), ((19-puff, 62), (22-puff, 45), (29, 37)),
                 ((30, 21), (43, 16), (64, 16)), ((85, 15), (96, 23), (99, 37)),
                 ((109+puff, 47), (108+puff, 61), (96, 66)), ((82, 73), (48, 73), (35, 67)))
    fill(head, FUR, 0, face)
    # Leave the chin open so cheeks flow into the chest, as in the reference.
    stroke(head[:97], transform=face)

    # Long rosy muzzle is the identifying feature from the approved reference.
    muzzle = curve((55, 37), ((59, 34), (62, 31), (65, 33)), ((69, 35), (76, 37), (77, 43)),
                   ((78, 49), (78, 59), (75, 65)), ((72, 69), (58, 69), (55, 64)),
                   ((52, 58), (51, 43), (55, 37)))
    fill(muzzle, MUZZLE, 0, face)
    for x, y in ((59, 43), (71, 42)):
        fill(ellipse(x, y, 3.6, 2.8), INK, 0, face)

    for side in (-1, 1):
        x = 64 + side*25
        if p['eyes'] == 'open':
            fill(ellipse(x, 38, 3.2, 4), INK, 0, face)
            fill(ellipse(x-.5, 37, .9, 1), STRAW, 0, face)
        elif p['eyes'] == 'focus':
            # An unmistakable squeezed-eye slurp, readable at native size.
            stroke([(x+side*3, 35), (x-side*2, 38), (x+side*3, 41)], 2.2, transform=face)
        elif p['eyes'] in ('closed', 'sleep'):
            line((x-3, 38), ((x-1, 40), (x+1, 40), (x+3, 38)), width=1.9, transform=face)
        else:
            line((x-3, 38), ((x-2, 35), (x+1, 35), (x+3, 38)), width=2.7, transform=face)
        for dx in (-3, 0, 3):
            stroke([(x+dx-1, 45), (x+dx, 47)], 1.2, BLUSH, face)

    mouth = (65, 59+p['dip'])
    mouth = rotate([mouth], (64, 64+p['dip']), p['tilt'])[0]
    line((65, 55), ((65, 59), (64, 61), (60, 61)), width=1.7, transform=face)
    line((65, 58), ((65, 60), (68, 62), (71, 60)), width=1.7, transform=face)
    if p['mouth'] == 'cheer':
        fill(curve((61, 60), ((63, 68), (69, 68), (71, 60)), ((68, 61), (64, 61), (61, 60))), INK, .8, face)
        fill(ellipse(66, 64, 4, 2.4), PINK, 0, face)

    # Drink remains clasped to his belly. The straw flexes to his mouth as he sips.
    cup_dy = -p['sip']*7 - p['cheer']*3 + p['sleep']
    def cup(points):
        return body([(x, y+cup_dy) for x, y in points])

    fill(curve((49, 78), ((49, 89), (50, 102), (51, 107)),
               ((54, 113), (77, 113), (80, 106)), ((81, 96), (82, 86), (82, 78)),
               ((72, 75), (57, 75), (49, 78))), TEA, transform=cup)
    fill(curve((50, 81), ((55, 84), (73, 84), (81, 80)),
               ((81, 83), (81, 85), (81, 87)), ((72, 89), (57, 87), (50, 88))), TEA_TOP, 0, cup)
    for i, (x, y, r) in enumerate(((57, 95, 2.7), (72, 94, 2.9), (64, 100, 2.7),
                                   (56, 104, 2.5), (73, 104, 2.6), (65, 108, 2.3))):
        dy = math.sin(i*2 + p['sip']*3) * p['sip'] * 1.7
        fill(ellipse(x, y+dy, r*2, r*2), INK, 0, cup)
    fill(curve((47, 75), ((45, 82), (53, 85), (65, 85)), ((76, 85), (85, 82), (84, 75)),
               ((73, 72), (56, 72), (47, 75))), MINT_EDGE, transform=cup)
    fill(ellipse(65.5, 75, 38, 11.5), MINT, transform=cup)
    line((51, 74), ((54, 71), (60, 71), (63, 71)), width=1, colour=(206, 238, 222), transform=cup)

    straw_top = mouth if p['mouth'] == 'sip' else (66, 67+cup_dy)
    straw_bottom = (67, 76+cup_dy)
    straw = [(straw_top[0]-2.4, straw_top[1]), (straw_top[0]+2.4, straw_top[1]),
             (straw_bottom[0]+2.4, straw_bottom[1]), (straw_bottom[0]-2.4, straw_bottom[1])]
    fill(straw, STRAW, 1.2)
    # Stripe quadrilaterals stay inside the straw's edges for every tilt and sip.
    def straw_edge(t, side):
        return (straw_top[0]*(1-t)+straw_bottom[0]*t+side*1.75,
                straw_top[1]*(1-t)+straw_bottom[1]*t)
    for t in (.18, .53, .87):
        fill([straw_edge(t-.07,-1), straw_edge(t-.15,1),
              straw_edge(t-.01,1), straw_edge(t+.07,-1)], PINK, 0)

    # Arms hug the drink; the right one unfurls into a rounded, fingered wave.
    def left_arm(points):
        return body([(x, y+cup_dy*min(1, max(0, (x-36)/12))) for x, y in points])

    def right_arm(points):
        return body([(x, y+cup_dy*min(1, max(0, (94-x)/12))) for x, y in points])

    left = curve((36, 78), ((39, 82), (43, 85), (48, 87)),
                 ((52, 88), (54, 86), (51, 84)), ((55, 83), (52, 80), (50, 80)),
                 ((48, 79), (43, 77), (41, 75)))
    fill(left, FUR, 0, left_arm)
    stroke(left, 1.7, transform=left_arm)
    if p['wave']:
        angle = -p['wave']
        arm = curve((88, 78), ((94, 73), (94, 64), (98, 60)),
                    ((100, 56), (102, 58), (102, 60)), ((105, 55), (108, 58), (106, 61)),
                    ((110, 58), (112, 62), (108, 64)), ((112, 63), (111, 67), (107, 70)),
                    ((104, 77), (99, 84), (91, 87)), ((87, 86), (86, 82), (88, 78)))
        fill(rotate(arm, (89, 81), angle), FUR, 1.7)
    else:
        right = curve((94, 77), ((92, 82), (87, 85), (83, 87)),
                      ((80, 88), (77, 86), (80, 84)), ((76, 83), (79, 80), (82, 80)),
                      ((85, 78), (88, 76), (89, 74)))
        fill(right, FUR, 0, right_arm)
        stroke(right, 1.7, transform=right_arm)

    if p['alert']:
        for a, b in (((103, 36), (104, 29)), ((110, 40), (115, 35))):
            stroke([a, b], 2, (220, 157, 78))
    if p['hearts']:
        # Float outside the widest tilted-ear silhouette, including the cream rim.
        for x, y, size in ((119, 18-p['hearts']*2, 4), (9, 32-p['hearts']*3, 3)):
            fill(heart(x, y, size), PINK, 1.4)
    if p['sleep']:
        stroke([(99, 32), (105, 32), (100, 38), (106, 38)], 1.5)
        stroke([(108, 21), (113, 21), (108, 26), (114, 26)], 1.4)
    return canvas.downsample()


NEUTRAL = pose()

ANIMATIONS = {
    'idle': ('loop', [
        (pose(breath=math.sin(math.tau*i/16), mouth='smile', eyes='closed' if i == 11 else 'happy'),
         130 if i == 11 else 250) for i in range(16)
    ]),
    'working': ('loop', [
        (pose(sip=.6+.35*(1-math.cos(math.tau*i/16)), breath=math.sin(math.tau*i/16)*.6,
              eyes='focus', dip=-1-1.5*(1-math.cos(math.tau*i/16)), tilt=-3), 120) for i in range(16)
    ]),
    'finished': ('once', [
        (pose(breath=-1, eyes='closed'), 100),
        (pose(breath=-2, dip=1, eyes='closed'), 100),
        (pose(lift=3, mouth='cheer', cheer=.5, wave=4), 80),
        (pose(lift=7, mouth='cheer', cheer=1, wave=7), 90),
        (pose(lift=9, mouth='cheer', cheer=1, wave=10), 120),
        (pose(lift=7, mouth='cheer', cheer=1, wave=7), 90),
        (pose(lift=3, mouth='cheer', cheer=.5, wave=4), 80),
        (pose(breath=-1.5, mouth='cheer', dip=1), 100),
        (pose(breath=.5, mouth='cheer', hearts=.5), 150),
        (pose(mouth='cheer', hearts=1), 420),
    ]),
    'needs-you': ('hold', [
        (pose(eyes='open', mouth='smile', wave=angle, tilt=-3, alert=True), 100)
        for angle in (1, 8, 16, 8, 1, 8, 16, 8, 1, 8, 16, 8)
    ] + [(pose(eyes='open', mouth='smile', wave=5, tilt=-5, alert=True), 700)]),
    'resting': ('hold', [
        (pose(eyes='sleep', mouth='smile', dip=i*.5, tilt=i*1.2,
              breath=-i*.2, sleep=i*.2), 160) for i in range(6)
    ]),
    'hover': ('loop', [
        (pose(eyes='happy', mouth='cheer', tilt=math.sin(math.tau*i/12)*3,
              breath=math.sin(math.tau*i/12), hearts=.7+.3*math.sin(math.tau*i/12)), 120)
        for i in range(12)
    ]),
}
