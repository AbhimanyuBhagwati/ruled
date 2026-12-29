#!/usr/bin/env python3
"""Bakes the paper: one tile of notebook paper, 1024 x 1024, 4 dots to the point (528 dpi, 48 µm a dot).

  red    the tooth: how high the paper stands here, spread evenly from 0 to 1
  green  the tooth squared (its mip levels tell the shader how rough the paper is inside one pixel)
  blue   the cloudiness of the sheet: where the pulp lies thicker or thinner
  alpha  single fibres that catch the light

The file is the plain dots, packed (raw deflate). A PNG will not do: iOS multiplies its colours with alpha when it opens it.

Run:  uv run --with numpy --with scipy Tools/make_paper.py Ruled/Resources/paper.tile
"""
import sys
import zlib
import numpy as np
from scipy import ndimage

N = 1024
rng = np.random.default_rng(1887)


def fibres(count, length, width, spread, curl):
    """Lays `count` fibres on a tile that repeats. Most lie along the rows, as they do in machine-made paper."""
    steps = int(length[1] * 2)
    x, y = rng.uniform(0, N, count), rng.uniform(0, N, count)
    angle = rng.normal(0, spread, count) + np.where(rng.random(count) < .22, rng.uniform(0, np.pi, count), 0)
    bend = rng.normal(0, curl, count)
    long = rng.uniform(*length, count)
    weight = rng.uniform(.4, 1, count)
    sheet = np.zeros(N * N)
    for s in range(steps):
        on = (s * .5) < long
        fade = np.sin(np.clip(s * .5 / long, 0, 1) * np.pi) ** .5
        fx, fy = np.floor(x), np.floor(y)
        for dx in (0, 1):
            for dy in (0, 1):
                w = (1 - np.abs(x - fx - dx)) * (1 - np.abs(y - fy - dy)) * weight * fade * on
                sheet += np.bincount(((fy + dy).astype(int) % N) * N + (fx + dx).astype(int) % N, w, N * N)
        x, y = x + np.cos(angle) * .5, y + np.sin(angle) * .5
        angle += bend * .5
    return ndimage.gaussian_filter(sheet.reshape(N, N), width, mode="wrap")


def level(a):
    """Spreads the values evenly over 0…1, so that a dose of one third covers one third of the paper."""
    order = np.argsort(a, axis=None, kind="stable")
    out = np.empty(a.size)
    out[order] = np.linspace(0, 1, a.size)
    return out.reshape(a.shape)


def unit(a):
    return (a - a.mean()) / a.std()


coarse = fibres(26000, (24, 64), .95, .50, .018)
fine = fibres(60000, (8, 26), .55, .80, .040)
grit = ndimage.gaussian_filter(rng.normal(size=(N, N)), .75, mode="wrap")
pits = ndimage.gaussian_filter(rng.normal(size=(N, N)), 1.7, mode="wrap")
flat = lambda a, r: a - ndimage.gaussian_filter(a, r, mode="wrap")
tooth = level(.62 * unit(flat(coarse, 9)) + .60 * unit(flat(fine, 7)) + .50 * unit(grit) + .62 * unit(pits))

cloud = sum(w * unit(ndimage.gaussian_filter(rng.normal(size=(N, N)), (s * .72, s * 1.25), mode="wrap"))
            for s, w in ((9, .35), (24, .6), (60, 1)))
cloud = np.clip(.5 + unit(cloud) * .16, 0, 1)
single = fibres(900, (30, 90), .6, .9, .03)
single = np.clip(single / np.percentile(single, 99.7), 0, 1)

tile = np.stack([tooth, tooth ** 2, cloud, single], -1)
pack = zlib.compressobj(9, zlib.DEFLATED, -15)
dots = (tile * 255 + .5).astype(np.uint8).tobytes()
open(sys.argv[1], "wb").write(pack.compress(dots) + pack.flush())
print("tooth: mean %.3f, spread %.3f" % (tooth.mean(), tooth.std()))
