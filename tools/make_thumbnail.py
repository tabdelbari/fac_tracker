"""Draws thumbnail.png (144x144) for the Mod Portal. Pure Python, no dependencies.

Shapes are drawn as signed-distance tests on a 4x larger canvas, then averaged
down to 144x144 for anti-aliasing. Run from the mod folder:
    python tools/make_thumbnail.py
"""
import math
import struct
import zlib

SIZE = 144
SS = 4  # supersampling factor
W = SIZE * SS

BG_TOP = (34, 35, 38)
BG_BOTTOM = (22, 23, 26)
ORANGE = (227, 152, 39)
GREEN = (92, 214, 92)
YELLOW = (255, 210, 51)
GREY = (120, 122, 128)
TRACK = (60, 62, 68)
WHITE = (245, 245, 245)

canvas = [[(0, 0, 0, 0)] * W for _ in range(W)]


def blend(x, y, color, alpha=1.0):
    r, g, b, a = canvas[y][x]
    cr, cg, cb = color
    na = alpha + a * (1 - alpha)
    if na == 0:
        return
    canvas[y][x] = (
        (cr * alpha + r * a * (1 - alpha)) / na,
        (cg * alpha + g * a * (1 - alpha)) / na,
        (cb * alpha + b * a * (1 - alpha)) / na,
        na,
    )


def fill(sdf, bbox, color):
    x0, y0, x1, y1 = (max(0, int(v * SS)) for v in bbox)
    x1, y1 = min(W, x1 + SS), min(W, y1 + SS)
    for py in range(y0, y1):
        for px in range(x0, x1):
            if sdf((px + 0.5) / SS, (py + 0.5) / SS) <= 0:
                blend(px, py, color)


def rounded_rect(x0, y0, x1, y1, r):
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    hx, hy = (x1 - x0) / 2 - r, (y1 - y0) / 2 - r

    def sdf(x, y):
        dx, dy = max(abs(x - cx) - hx, 0), max(abs(y - cy) - hy, 0)
        return math.hypot(dx, dy) - r

    return sdf, (x0, y0, x1, y1)


def circle(cx, cy, r):
    return (lambda x, y: math.hypot(x - cx, y - cy) - r), (cx - r, cy - r, cx + r, cy + r)


def ring(cx, cy, r, width):
    return (lambda x, y: abs(math.hypot(x - cx, y - cy) - r) - width / 2), (cx - r - width, cy - r - width, cx + r + width, cy + r + width)


def segment(ax, ay, bx, by, width):
    def sdf(x, y):
        vx, vy, wx, wy = bx - ax, by - ay, x - ax, y - ay
        t = max(0, min(1, (wx * vx + wy * vy) / (vx * vx + vy * vy)))
        return math.hypot(wx - t * vx, wy - t * vy) - width / 2

    pad = width
    return sdf, (min(ax, bx) - pad, min(ay, by) - pad, max(ax, bx) + pad, max(ay, by) + pad)


# Background with a vertical gradient, then the orange frame.
for py in range(W):
    t = py / (W - 1)
    color = tuple(BG_TOP[i] + (BG_BOTTOM[i] - BG_TOP[i]) * t for i in range(3))
    for px in range(W):
        canvas[py][px] = (*color, 1.0)
outer_sdf, outer_box = rounded_rect(3, 3, 141, 141, 14)
inner_sdf, _ = rounded_rect(8, 8, 136, 136, 10)
fill(lambda x, y: max(outer_sdf(x, y), -inner_sdf(x, y)), outer_box, ORANGE)

ROWS = (36, 72, 108)
CX = 34

# Connector between the milestone markers.
fill(*segment(CX, ROWS[0], CX, ROWS[1], 4), GREEN)
fill(*segment(CX, ROWS[1], CX, ROWS[2], 4), GREY)

# Row 1: done. Filled green circle with a check mark and a full bar.
fill(*circle(CX, ROWS[0], 13), GREEN)
fill(*segment(CX - 6, ROWS[0], CX - 1.5, ROWS[0] + 5, 4.5), (24, 60, 24))
fill(*segment(CX - 1.5, ROWS[0] + 5, CX + 7, ROWS[0] - 5, 4.5), (24, 60, 24))
fill(*rounded_rect(58, ROWS[0] - 7, 124, ROWS[0] + 7, 7), GREEN)

# Row 2: current. Yellow ring with a dot and a 60% progress bar.
fill(*circle(CX, ROWS[1], 14), BG_TOP)
fill(*ring(CX, ROWS[1], 11, 5), YELLOW)
fill(*circle(CX, ROWS[1], 5), YELLOW)
fill(*rounded_rect(58, ROWS[1] - 7, 124, ROWS[1] + 7, 7), TRACK)
fill(*rounded_rect(58, ROWS[1] - 7, 98, ROWS[1] + 7, 7), YELLOW)

# Row 3: to do. Grey ring and a dim bar.
fill(*circle(CX, ROWS[2], 14), BG_BOTTOM)
fill(*ring(CX, ROWS[2], 11, 4), GREY)
fill(*rounded_rect(58, ROWS[2] - 7, 124, ROWS[2] + 7, 7), TRACK)

# Downsample and write the PNG.
rows = []
for y in range(SIZE):
    row = bytearray([0])
    for x in range(SIZE):
        acc = [0.0, 0.0, 0.0, 0.0]
        for sy in range(SS):
            for sx in range(SS):
                r, g, b, a = canvas[y * SS + sy][x * SS + sx]
                acc[0] += r * a
                acc[1] += g * a
                acc[2] += b * a
                acc[3] += a
        n = SS * SS
        a = acc[3] / n
        if a > 0:
            row += bytes(int(round(min(255, acc[i] / acc[3]))) for i in range(3))
        else:
            row += bytes(3)
        row.append(int(round(a * 255)))
    rows.append(bytes(row))


def chunk(kind, data):
    body = kind + data
    return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)


png = b"\x89PNG\r\n\x1a\n"
png += chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 6, 0, 0, 0))
png += chunk(b"IDAT", zlib.compress(b"".join(rows), 9))
png += chunk(b"IEND", b"")
with open("thumbnail.png", "wb") as f:
    f.write(png)
print("wrote thumbnail.png")
