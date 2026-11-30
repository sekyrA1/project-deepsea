"""
Generate vibrant stylized PBR textures for the Pressurized Water Pistol.
Produces glossy molded safety-orange plastic, pebbled rubberized grip orange,
electric lime-green plastic, amber nozzle plastic, and clean stainless screws.
"""
import math
import os
import random
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT_DIR = r"d:\Project Delta\assets\models\items\water_pistol\textures"
os.makedirs(OUT_DIR, exist_ok=True)


def value_noise(h, w, scale_y, scale_x, seed=0):
    rng = np.random.default_rng(seed)
    gh = max(2, int(h // scale_y) + 2)
    gw = max(2, int(w // scale_x) + 2)
    grid = rng.random((gh, gw), dtype=np.float32)
    grid[-1, :] = grid[0, :]
    grid[:, -1] = grid[:, 0]
    img = Image.fromarray((grid * 255).astype(np.uint8), mode="L")
    img = img.resize((w, h), resample=Image.Resampling.BICUBIC)
    return np.asarray(img, dtype=np.float32) / 255.0


def fbm(h, w, octaves, seed=0):
    acc = np.zeros((h, w), dtype=np.float32)
    amp_sum = 0.0
    for i, (sy, sx, amp) in enumerate(octaves):
        acc += value_noise(h, w, sy, sx, seed=seed + i * 97) * amp
        amp_sum += amp
    return acc / max(amp_sum, 1e-6)


def to_rgb_img(arr):
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), mode="RGB")


def to_l_img(arr):
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), mode="L")


def add_plastic_scuffs(img_rgb, img_rough, img_bump, count=36, seed=1, scuff_col=(255, 224, 185)):
    rng = random.Random(seed)
    w, h = img_rgb.size
    d_rgb = ImageDraw.Draw(img_rgb, "RGBA")
    d_rgh = ImageDraw.Draw(img_rough, "L")
    d_bmp = ImageDraw.Draw(img_bump, "L")
    for _ in range(count):
        x0 = rng.randint(0, w - 1)
        y0 = rng.randint(0, h - 1)
        ang = rng.uniform(-0.85, 0.85) + (math.pi if rng.random() < 0.5 else 0)
        length = rng.randint(12, 46)
        x1 = int(x0 + math.cos(ang) * length)
        y1 = int(y0 + math.sin(ang) * length)
        lw = rng.randint(1, 2)
        alpha = rng.randint(36, 92)
        d_rgb.line((x0, y0, x1, y1), fill=(*scuff_col, alpha), width=lw)
        d_rgh.line((x0, y0, x1, y1), fill=135, width=lw + 1)
        d_bmp.line((x0, y0, x1, y1), fill=112, width=lw)


def make_glossy_plastic(name, c_dark, c_mid, c_hi, scuff_col, seed_base, rough_base=0.25, size=1024):
    W = H = size
    mottle = fbm(H, W, [(190, 190, 0.55), (68, 68, 0.30), (22, 22, 0.15)], seed=seed_base)
    micro = value_noise(H, W, 8, 8, seed=seed_base + 1)

    t = np.clip(mottle * 0.82 + micro * 0.18, 0.0, 1.0)
    col = np.where(
        t[..., None] < 0.5,
        c_dark + (c_mid - c_dark) * (t[..., None] * 2.0),
        c_mid + (c_hi - c_mid) * ((t[..., None] - 0.5) * 2.0),
    )

    rough = (rough_base + 0.08 * (1.0 - mottle) + 0.04 * micro) * 255.0
    bump = (0.50 + 0.05 * micro + 0.04 * mottle) * 255.0

    rgb_img = to_rgb_img(col)
    rgh_img = to_l_img(rough)
    bmp_img = to_l_img(bump)

    add_plastic_scuffs(rgb_img, rgh_img, bmp_img, count=34, seed=seed_base + 2, scuff_col=scuff_col)
    rgb_img = rgb_img.filter(ImageFilter.SMOOTH)

    rgb_img.save(os.path.join(OUT_DIR, f"tex_{name}_albedo.png"))
    rgh_img.save(os.path.join(OUT_DIR, f"tex_{name}_rough.png"))
    bmp_img.save(os.path.join(OUT_DIR, f"tex_{name}_bump.png"))


def make_pebbled_orange_grip():
    """Tactile orange rubberized palm grip with stylized dimpled/stippled bumps."""
    W = H = 512
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    # Hex-like dimple grid
    gx = np.sin(xx * (2.0 * math.pi / 16.0))
    gy = np.sin(yy * (2.0 * math.pi / 16.0))
    gx2 = np.sin((xx + 8.0) * (2.0 * math.pi / 16.0))
    gy2 = np.sin((yy + 8.0) * (2.0 * math.pi / 16.0))
    dots = np.maximum(gx * gy, gx2 * gy2)
    dots = np.clip((dots + 0.25) / 1.25, 0.0, 1.0) ** 1.4

    mottle = fbm(H, W, [(110, 110, 0.65), (36, 36, 0.35)], seed=401)

    c_dark = np.array([186, 46, 2], dtype=np.float32)
    c_mid = np.array([232, 72, 6], dtype=np.float32)
    c_hi = np.array([255, 108, 16], dtype=np.float32)

    t = np.clip(dots * 0.55 + mottle * 0.45, 0.0, 1.0)
    col = np.where(
        t[..., None] < 0.5,
        c_dark + (c_mid - c_dark) * (t[..., None] * 2.0),
        c_mid + (c_hi - c_mid) * ((t[..., None] - 0.5) * 2.0),
    )
    rough = (0.46 - 0.10 * dots + 0.08 * (1.0 - mottle)) * 255.0
    bump = (0.35 + 0.55 * dots) * 255.0

    to_rgb_img(col).save(os.path.join(OUT_DIR, "tex_orange_grip_albedo.png"))
    to_l_img(rough).save(os.path.join(OUT_DIR, "tex_orange_grip_rough.png"))
    to_l_img(bump).save(os.path.join(OUT_DIR, "tex_orange_grip_bump.png"))


def make_stainless_screw():
    W = H = 512
    brush = fbm(H, W, [(10, 120, 0.7), (4, 48, 0.3)], seed=501)
    c_dark = np.array([138, 148, 158], dtype=np.float32)
    c_hi = np.array([214, 222, 230], dtype=np.float32)
    col = c_dark + (c_hi - c_dark) * brush[..., None]
    rough = (0.28 - 0.08 * brush) * 255.0
    to_rgb_img(col).save(os.path.join(OUT_DIR, "tex_stainless_albedo.png"))
    to_l_img(rough).save(os.path.join(OUT_DIR, "tex_stainless_rough.png"))


if __name__ == "__main__":
    print("Generating Water Pistol stylized glossy plastic textures...")
    make_glossy_plastic(
        "orange_plastic",
        np.array([196, 44, 2], dtype=np.float32),
        np.array([242, 78, 6], dtype=np.float32),
        np.array([255, 118, 18], dtype=np.float32),
        scuff_col=(255, 206, 135),
        seed_base=101,
        rough_base=0.20,
    )
    make_glossy_plastic(
        "lime_plastic",
        np.array([96, 158, 4], dtype=np.float32),
        np.array([148, 212, 8], dtype=np.float32),
        np.array([186, 238, 28], dtype=np.float32),
        scuff_col=(228, 255, 145),
        seed_base=201,
        rough_base=0.22,
    )
    make_glossy_plastic(
        "yellow_nozzle",
        np.array([218, 112, 4], dtype=np.float32),
        np.array([252, 164, 12], dtype=np.float32),
        np.array([255, 204, 42], dtype=np.float32),
        scuff_col=(255, 234, 150),
        seed_base=301,
        rough_base=0.18,
        size=512,
    )
    make_pebbled_orange_grip()
    make_stainless_screw()
    print("Done! Saved textures to:", OUT_DIR)
