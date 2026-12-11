"""Pictures for people: PNG files, motion as colour, labelled contact sheets. numpy and zlib only."""
import math
import struct
import zlib

import numpy as np

from .shape import _FONT


def write_png(path, img):
    """img: (H, W) or (H, W, 3) uint8, or float in [0, 1]."""
    img = np.asarray(img)
    if img.dtype != np.uint8:
        img = np.clip(np.rint(img * 255.0), 0, 255).astype(np.uint8)
    h, w = img.shape[:2]
    ch = 1 if img.ndim == 2 else img.shape[2]
    rows = img.reshape(h, w * ch)
    raw = np.empty((h, 1 + w * ch), dtype=np.uint8)
    raw[0, 0], raw[0, 1:] = 0, rows[0]
    raw[1:, 0] = 2                                   # filter "up": each row as its difference from the one above
    raw[1:, 1:] = rows[1:] - rows[:-1]

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    head = struct.pack(">IIBBBBB", w, h, 8, {1: 0, 3: 2, 4: 6}[ch], 0, 0, 0)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", head) + chunk(b"IDAT", zlib.compress(raw.tobytes(), 6))
                + chunk(b"IEND", b""))


def flow_rgb(flow, scale=None, mask=None):
    """Motion as colour: direction is hue (right red, down green-yellow, left cyan, up blue-violet), speed is
    saturation, full at `scale` pixels (default: the 99th percentile). (2, H, W) -> (H, W, 3) uint8. Pixels
    outside `mask` are drawn mid-grey."""
    fx, fy = np.asarray(flow[0], dtype=np.float64), np.asarray(flow[1], dtype=np.float64)
    mag = np.hypot(fx, fy)
    if scale is None:
        sel = mag[mask] if mask is not None and mask.any() else mag
        scale = max(float(np.percentile(sel, 99)), 1e-3)
    sat = np.clip(mag / scale, 0.0, 1.0)
    hue = (np.arctan2(fy, fx) / (2.0 * math.pi)) % 1.0
    k = hue * 6.0
    r = np.clip(np.abs(k - 3.0) - 1.0, 0.0, 1.0)
    g = np.clip(2.0 - np.abs(k - 2.0), 0.0, 1.0)
    b = np.clip(2.0 - np.abs(k - 4.0), 0.0, 1.0)
    rgb = 1.0 - sat[..., None] * (1.0 - np.stack([r, g, b], -1))
    out = np.clip(np.rint(rgb * 255.0), 0, 255).astype(np.uint8)
    if mask is not None:
        out[~mask] = 128
    return out


def mask_rgb(mask, on=(255, 255, 255), off=(0, 0, 0)):
    out = np.empty(mask.shape + (3,), dtype=np.uint8)
    out[:] = off
    out[mask] = on
    return out


def label(img, text, scale=2, fg=(255, 255, 255), bg=(0, 0, 0)):
    """Write `text` in the top-left corner of an (H, W, 3) uint8 image, in place; returns it."""
    text = text.upper()
    w = min(img.shape[1], (len(text) * 6 + 1) * scale)
    h = min(img.shape[0], 9 * scale)
    img[:h, :w] = bg
    for ci, ch in enumerate(text):
        g = _FONT.get(ch, _FONT["-"] if ch not in " " else _FONT[" "])
        for r in range(7):
            bits = int(g[2 * r:2 * r + 2], 16)
            for c in range(5):
                if bits & (1 << (4 - c)):
                    y0, x0 = (1 + r) * scale, (1 + ci * 6 + c) * scale
                    img[y0:y0 + scale, x0:x0 + scale] = fg
    return img


def sheet(images, cols=None, pad=4, labels=None, shrink=1):
    """Tile (H, W, 3) uint8 images of one size into a contact sheet, optionally labelled and shrunk by an integer
    factor (box average)."""
    imgs = []
    for i, im in enumerate(images):
        im = np.asarray(im)
        if im.ndim == 2:
            im = np.repeat(im[..., None], 3, 2)
        if shrink > 1:
            h, w = (im.shape[0] // shrink) * shrink, (im.shape[1] // shrink) * shrink
            im = im[:h, :w].reshape(h // shrink, shrink, w // shrink, shrink, 3).mean((1, 3)).astype(np.uint8)
        else:
            im = im.copy()
        if labels is not None and labels[i]:
            label(im, labels[i], 1 if im.shape[1] < 400 else 2)
        imgs.append(im)
    n = len(imgs)
    cols = cols or int(math.ceil(math.sqrt(n)))
    rows = int(math.ceil(n / cols))
    h, w = imgs[0].shape[:2]
    out = np.full((rows * h + (rows + 1) * pad, cols * w + (cols + 1) * pad, 3), 40, dtype=np.uint8)
    for i, im in enumerate(imgs):
        r, c = divmod(i, cols)
        out[pad + r * (h + pad):pad + r * (h + pad) + h, pad + c * (w + pad):pad + c * (w + pad) + w] = im
    return out


def warp(img, flow):
    """Backward warp: out(p) = img(p + flow(p)), bilinear, edge-clamped. img (H, W, C) float, flow (2, H, W)."""
    H, W = img.shape[:2]
    xs = np.arange(W)[None, :] + flow[0]
    ys = np.arange(H)[:, None] + flow[1]
    xs, ys = np.clip(xs, 0.0, W - 1.0), np.clip(ys, 0.0, H - 1.0)
    x0, y0 = np.floor(xs).astype(np.int64), np.floor(ys).astype(np.int64)
    x1, y1 = np.minimum(x0 + 1, W - 1), np.minimum(y0 + 1, H - 1)
    ax, ay = (xs - x0)[..., None], (ys - y0)[..., None]
    return (img[y0, x0] * (1 - ax) + img[y0, x1] * ax) * (1 - ay) + (img[y1, x0] * (1 - ax) + img[y1, x1] * ax) * ay
