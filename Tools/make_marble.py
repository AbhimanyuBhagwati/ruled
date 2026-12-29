"""Makes the marbled pattern on the cover of a composition book: a picture in grey, white where the board shows light.

    uv run --with numpy --with scipy --with pillow Tools/make_marble.py Ruled/Resources/marble.png
"""
import sys
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, zoom

rng = np.random.default_rng(1911)
W, H = 1050, 1400


def blobs(size, seed):
    """Noise that has only one size of blob in it."""
    r = np.random.default_rng(seed)
    n = gaussian_filter(r.standard_normal((H, W)), size) - gaussian_filter(r.standard_normal((H, W)), size * 2.1) * 0
    n = n - gaussian_filter(n, size * 2.4)
    return n / n.std()


# Drops of two sizes run into each other; the paint is thicker in some places than in others.
field = blobs(6.4, 1) + 0.55 * blobs(3.1, 2)
thick = gaussian_filter(rng.standard_normal((H // 10, W // 10)), 5)
thick = zoom(thick / thick.std(), 10, order=1)[:H, :W]
field += 0.16 * thick
edge = np.clip((field - 0.12) / 0.16 + 0.5, 0, 1)
Image.fromarray((edge * 255).astype(np.uint8), "L").save(sys.argv[1], optimize=True)
print(f"light share {edge.mean():.2f}")
