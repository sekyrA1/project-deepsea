"""
Generate hand-painted stylized PBR textures for the Abyssal Stapler weapon.
Palette matches the industrial slate-blue steel, raw scratched aluminum/steel,
weathered crimson pneumatic collars, worn ochre/brass mag latch, and dark wrapped rubber/tape.
"""
import math
import os
import random
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT_DIR = r"d:\Project Delta\assets\models\items\abyssal_stapler\textures"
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


def add_scratches(img_rgb, img_rough, img_bump, count=48, seed=1, color=(188, 196, 204), width_range=(1, 2)):
    rng = random.Random(seed)
    w, h = img_rgb.size
    d_rgb = ImageDraw.Draw(img_rgb, "RGBA")
    d_rgh = ImageDraw.Draw(img_rough, "L")
    d_bmp = ImageDraw.Draw(img_bump, "L")
    for _ in range(count):
        x0 = rng.randint(0, w - 1)
        y0 = rng.randint(0, h - 1)
        ang = rng.uniform(-0.75, 0.75) + (math.pi if rng.random() < 0.5 else 0)
        length = rng.randint(16, 68)
        lw = rng.randint(*width_range)
        pts = [(x0, y0)]
        cx, cy = float(x0), float(y0)
        for _ in range(3):
            ang += rng.uniform(-0.12, 0.12)
            cx += math.cos(ang) * (length / 3.0)
            cy += math.sin(ang) * (length / 3.0)
            pts.append((int(cx), int(cy)))
        alpha = rng.randint(55, 130)
        for i in range(len(pts) - 1):
            seg_w = max(1, lw if i == 1 else lw - 1)
            d_rgb.line((pts[i][0] + 1, pts[i][1] + 1, pts[i + 1][0] + 1, pts[i + 1][1] + 1),
                       fill=(18, 22, 26, alpha // 2), width=seg_w + 1)
            d_rgb.line((pts[i], pts[i + 1]), fill=(*color, alpha), width=seg_w)
            d_rgh.line((pts[i], pts[i + 1]), fill=75, width=seg_w)
            d_bmp.line((pts[i], pts[i + 1]), fill=95, width=seg_w)


def make_slate_armor():
    W = H = 1024
    base_n = fbm(H, W, [(190, 190, 0.52), (68, 68, 0.30), (24, 24, 0.12), (8, 8, 0.06)], seed=11)
    brush_n = fbm(H, W, [(22, 220, 0.65), (8, 84, 0.35)], seed=12)
    rust_n = fbm(H, W, [(210, 210, 0.58), (72, 72, 0.28), (22, 22, 0.14)], seed=13)
    rust_mask = np.clip((rust_n - 0.60) * 3.0, 0.0, 0.58) ** 1.45

    # Rich moody dark blue-slate painted steel matching concept art (contrasts cleanly with bright raw steel!)
    c_dark = np.array([34, 44, 56], dtype=np.float32)
    c_mid = np.array([50, 62, 78], dtype=np.float32)
    c_hi = np.array([72, 86, 104], dtype=np.float32)
    c_rust = np.array([116, 62, 34], dtype=np.float32)
    c_rust_dk = np.array([74, 40, 22], dtype=np.float32)

    t = np.clip(base_n * 0.68 + brush_n * 0.32, 0.0, 1.0)
    col = np.where(
        t[..., None] < 0.5,
        c_dark + (c_mid - c_dark) * (t[..., None] * 2.0),
        c_mid + (c_hi - c_mid) * ((t[..., None] - 0.5) * 2.0),
    )
    rust_col = c_rust_dk + (c_rust - c_rust_dk) * base_n[..., None]
    col = col * (1.0 - rust_mask[..., None]) + rust_col * rust_mask[..., None]

    rough = (0.56 - 0.12 * brush_n + 0.28 * rust_mask) * 255.0
    metal = (0.28 - 0.22 * rust_mask + 0.08 * brush_n) * 255.0
    bump = (0.52 + 0.10 * brush_n - 0.16 * rust_mask) * 255.0

    rgb_img = to_rgb_img(col)
    rgh_img = to_l_img(rough)
    mtl_img = to_l_img(metal)
    bmp_img = to_l_img(bump)

    add_scratches(rgb_img, rgh_img, bmp_img, count=65, seed=14, color=(166, 176, 186), width_range=(1, 2))
    rgb_img = rgb_img.filter(ImageFilter.SMOOTH)

    rgb_img.save(os.path.join(OUT_DIR, "tex_slate_armor_albedo.png"))
    rgh_img.save(os.path.join(OUT_DIR, "tex_slate_armor_rough.png"))
    mtl_img.save(os.path.join(OUT_DIR, "tex_slate_armor_metal.png"))
    bmp_img.save(os.path.join(OUT_DIR, "tex_slate_armor_bump.png"))


def make_shroud_hero_side():
    """
    Dedicated 1024x512 map for the main blue-slate upper shroud side armor plates:
    u = 0 (rear diagonal cut) -> 1 (front muzzle block)
    v = 0 (bottom skirt edge) -> 1 (top shoulder bevel)
    Includes crisp diagonal battle scratches, lower-front rust patina, and
    the signature worn yellow hazard paint stripe near bottom-front!
    """
    W, H = 1024, 512
    base_n = fbm(H, W, [(140, 200, 0.52), (52, 72, 0.30), (18, 24, 0.12), (8, 8, 0.06)], seed=21)
    brush_n = fbm(H, W, [(16, 220, 0.65), (6, 80, 0.35)], seed=22)
    rust_n = fbm(H, W, [(120, 160, 0.55), (42, 54, 0.30), (14, 18, 0.15)], seed=23)

    u_grid = np.linspace(0.0, 1.0, W, dtype=np.float32)[None, :]
    v_grid = np.linspace(1.0, 0.0, H, dtype=np.float32)[:, None]

    c_dark = np.array([32, 42, 54], dtype=np.float32)
    c_mid = np.array([48, 60, 76], dtype=np.float32)
    c_hi = np.array([72, 86, 104], dtype=np.float32)
    t = np.clip(base_n * 0.65 + brush_n * 0.35, 0.0, 1.0)
    col = np.where(
        t[..., None] < 0.5,
        c_dark + (c_mid - c_dark) * (t[..., None] * 2.0),
        c_mid + (c_hi - c_mid) * ((t[..., None] - 0.5) * 2.0),
    )

    # Stylized top-to-bottom painterly gradient (brighter top bevel catchlight, deeper lower shadow)
    grad = 0.80 + 0.32 * np.clip(v_grid, 0.0, 1.0) ** 1.15
    col *= grad[..., None]

    # Subtle edge highlight wear along top & bottom edges
    edge_hi = (np.clip((v_grid - 0.90) / 0.10, 0.0, 1.0) + np.clip((0.06 - v_grid) / 0.06, 0.0, 1.0) * 0.6)
    col = col * (1.0 - edge_hi[..., None] * 0.28) + np.array([168, 178, 188], dtype=np.float32) * (edge_hi[..., None] * 0.28)

    # Localized rust patch near lower-front-middle (u ~ 0.60..0.85, v ~ 0.12..0.38) just like reference!
    rust_spot = np.exp(-(((u_grid - 0.72) / 0.18) ** 2 + ((v_grid - 0.25) / 0.16) ** 2))
    rust_mask = np.clip((rust_n - 0.45) * 2.6 * rust_spot + (rust_n - 0.66) * 2.4, 0.0, 0.76)
    c_rust = np.array([116, 62, 34], dtype=np.float32)
    col = col * (1.0 - rust_mask[..., None]) + c_rust * rust_mask[..., None]

    # Signature worn yellow hazard paint block at lower-front corner (u in [0.78, 0.94], v in [0.02, 0.16])
    yellow_mask = ((u_grid >= 0.77) & (u_grid <= 0.945) & (v_grid >= 0.02) & (v_grid <= 0.155)).astype(np.float32)
    # Distress the yellow paint slightly with noise
    chip_n = fbm(H, W, [(28, 28, 0.6), (10, 10, 0.4)], seed=26)
    yellow_mask *= np.clip((chip_n - 0.26) * 4.5, 0.25, 1.0)
    c_yellow = np.array([186, 148, 52], dtype=np.float32)
    col = col * (1.0 - yellow_mask[..., None]) + c_yellow * yellow_mask[..., None]

    rough = (0.54 - 0.12 * brush_n + 0.30 * rust_mask + 0.12 * yellow_mask) * 255.0
    metal = (0.28 - 0.22 * rust_mask - 0.24 * yellow_mask) * 255.0
    bump = (0.52 + 0.10 * brush_n - 0.18 * rust_mask) * 255.0

    rgb_img = to_rgb_img(col)
    rgh_img = to_l_img(rough)
    mtl_img = to_l_img(metal)
    bmp_img = to_l_img(bump)

    # Iconic hand-painted diagonal bright steel scratch slashes right across the center of the blue shroud!
    d_rgb = ImageDraw.Draw(rgb_img, "RGBA")
    d_rgh = ImageDraw.Draw(rgh_img, "L")
    d_bmp = ImageDraw.Draw(bmp_img, "L")
    for (u0, v0, u1, v1, lw) in [
        (0.32, 0.40, 0.66, 0.62, 3),
        (0.45, 0.36, 0.58, 0.46, 2),
        (0.62, 0.72, 0.72, 0.88, 3),
        (0.22, 0.58, 0.30, 0.68, 2),
    ]:
        p0 = (int(u0 * W), int((1.0 - v0) * H))
        p1 = (int(u1 * W), int((1.0 - v1) * H))
        d_rgb.line((p0[0] + 1, p0[1] + 2, p1[0] + 1, p1[1] + 2), fill=(20, 24, 30, 150), width=lw + 2)
        d_rgb.line((p0, p1), fill=(192, 202, 212, 195), width=lw)
        d_rgh.line((p0, p1), fill=60, width=lw)
        d_bmp.line((p0, p1), fill=80, width=lw)

    add_scratches(rgb_img, rgh_img, bmp_img, count=42, seed=25, color=(174, 184, 194), width_range=(1, 2))
    rgb_img = rgb_img.filter(ImageFilter.SMOOTH)

    rgb_img.save(os.path.join(OUT_DIR, "tex_shroud_side_albedo.png"))
    rgh_img.save(os.path.join(OUT_DIR, "tex_shroud_side_rough.png"))
    mtl_img.save(os.path.join(OUT_DIR, "tex_shroud_side_metal.png"))
    bmp_img.save(os.path.join(OUT_DIR, "tex_shroud_side_bump.png"))


def make_raw_steel():
    W = H = 1024
    brush = fbm(H, W, [(16, 240, 0.62), (6, 96, 0.26), (3, 32, 0.12)], seed=31)
    mottle = fbm(H, W, [(180, 180, 0.60), (64, 64, 0.28), (20, 20, 0.12)], seed=32)
    rust_n = fbm(H, W, [(220, 220, 0.62), (78, 78, 0.26), (24, 24, 0.12)], seed=33)
    rust_mask = np.clip((rust_n - 0.62) * 2.6, 0.0, 0.50) ** 1.5

    c_dark = np.array([98, 106, 114], dtype=np.float32)
    c_mid = np.array([150, 158, 164], dtype=np.float32)
    c_hi = np.array([196, 202, 208], dtype=np.float32)
    t = np.clip(brush * 0.55 + mottle * 0.45, 0.0, 1.0)
    col = np.where(
        t[..., None] < 0.5,
        c_dark + (c_mid - c_dark) * (t[..., None] * 2.0),
        c_mid + (c_hi - c_mid) * ((t[..., None] - 0.5) * 2.0),
    )

    c_rust = np.array([130, 76, 46], dtype=np.float32)
    col = col * (1.0 - rust_mask[..., None]) + c_rust * rust_mask[..., None]

    rough = (0.34 - 0.10 * brush + 0.36 * rust_mask) * 255.0
    metal = (0.84 - 0.54 * rust_mask) * 255.0
    bump = (0.52 + 0.12 * brush - 0.14 * rust_mask) * 255.0

    rgb_img = to_rgb_img(col)
    rgh_img = to_l_img(rough)
    mtl_img = to_l_img(metal)
    bmp_img = to_l_img(bump)

    add_scratches(rgb_img, rgh_img, bmp_img, count=58, seed=34, color=(218, 224, 228), width_range=(1, 2))
    rgb_img = rgb_img.filter(ImageFilter.SMOOTH)

    rgb_img.save(os.path.join(OUT_DIR, "tex_raw_steel_albedo.png"))
    rgh_img.save(os.path.join(OUT_DIR, "tex_raw_steel_rough.png"))
    mtl_img.save(os.path.join(OUT_DIR, "tex_raw_steel_metal.png"))
    bmp_img.save(os.path.join(OUT_DIR, "tex_raw_steel_bump.png"))


def make_dark_steel():
    W = H = 1024
    brush = fbm(H, W, [(16, 210, 0.60), (6, 80, 0.40)], seed=41)
    mottle = fbm(H, W, [(160, 160, 0.60), (50, 50, 0.40)], seed=42)
    rust_n = fbm(H, W, [(180, 180, 0.58), (58, 58, 0.42)], seed=43)
    rust_mask = np.clip((rust_n - 0.59) * 3.0, 0.0, 0.60) ** 1.4

    c_dark = np.array([42, 46, 52], dtype=np.float32)
    c_mid = np.array([70, 76, 82], dtype=np.float32)
    c_hi = np.array([106, 114, 122], dtype=np.float32)
    t = np.clip(brush * 0.5 + mottle * 0.5, 0.0, 1.0)
    col = np.where(
        t[..., None] < 0.5,
        c_dark + (c_mid - c_dark) * (t[..., None] * 2.0),
        c_mid + (c_hi - c_mid) * ((t[..., None] - 0.5) * 2.0),
    )
    c_rust = np.array([118, 64, 36], dtype=np.float32)
    col = col * (1.0 - rust_mask[..., None]) + c_rust * rust_mask[..., None]

    rough = (0.40 - 0.10 * brush + 0.36 * rust_mask) * 255.0
    metal = (0.76 - 0.48 * rust_mask) * 255.0
    bump = (0.50 + 0.12 * brush - 0.16 * rust_mask) * 255.0

    rgb_img = to_rgb_img(col)
    rgh_img = to_l_img(rough)
    mtl_img = to_l_img(metal)
    bmp_img = to_l_img(bump)

    add_scratches(rgb_img, rgh_img, bmp_img, count=52, seed=44, color=(150, 158, 166), width_range=(1, 2))
    rgb_img = rgb_img.filter(ImageFilter.SMOOTH)

    rgb_img.save(os.path.join(OUT_DIR, "tex_dark_steel_albedo.png"))
    rgh_img.save(os.path.join(OUT_DIR, "tex_dark_steel_rough.png"))
    mtl_img.save(os.path.join(OUT_DIR, "tex_dark_steel_metal.png"))
    bmp_img.save(os.path.join(OUT_DIR, "tex_dark_steel_bump.png"))


def make_painted_accent(name, c_dark, c_mid, c_hi, seed_base):
    W = H = 512
    mottle = fbm(H, W, [(100, 100, 0.55), (36, 36, 0.30), (12, 12, 0.15)], seed=seed_base)
    brush = fbm(H, W, [(12, 120, 0.65), (5, 44, 0.35)], seed=seed_base + 1)
    t = np.clip(mottle * 0.65 + brush * 0.35, 0.0, 1.0)
    col = np.where(
        t[..., None] < 0.5,
        c_dark + (c_mid - c_dark) * (t[..., None] * 2.0),
        c_mid + (c_hi - c_mid) * ((t[..., None] - 0.5) * 2.0),
    )
    rough = (0.46 - 0.12 * brush) * 255.0
    metal = (0.48 + 0.16 * brush) * 255.0
    bump = (0.50 + 0.14 * brush) * 255.0

    rgb_img = to_rgb_img(col)
    rgh_img = to_l_img(rough)
    mtl_img = to_l_img(metal)
    bmp_img = to_l_img(bump)
    add_scratches(rgb_img, rgh_img, bmp_img, count=28, seed=seed_base + 2, color=(188, 186, 182), width_range=(1, 2))

    rgb_img.save(os.path.join(OUT_DIR, f"tex_{name}_albedo.png"))
    rgh_img.save(os.path.join(OUT_DIR, f"tex_{name}_rough.png"))
    mtl_img.save(os.path.join(OUT_DIR, f"tex_{name}_metal.png"))
    bmp_img.save(os.path.join(OUT_DIR, f"tex_{name}_bump.png"))


def make_rubber_tape():
    W = H = 1024
    y = np.linspace(0, 1, H, dtype=np.float32)[:, None]
    folds = fbm(H, W, [(84, 210, 0.55), (28, 86, 0.30), (10, 30, 0.15)], seed=71)
    grain = fbm(H, W, [(14, 14, 0.6), (5, 5, 0.4)], seed=72)

    c_dark = np.array([30, 32, 34], dtype=np.float32)
    c_mid = np.array([48, 50, 54], dtype=np.float32)
    c_hi = np.array([74, 76, 80], dtype=np.float32)

    t = np.clip(folds * 0.65 + grain * 0.35, 0.0, 1.0)
    col = np.where(
        t[..., None] < 0.5,
        c_dark + (c_mid - c_dark) * (t[..., None] * 2.0),
        c_mid + (c_hi - c_mid) * ((t[..., None] - 0.5) * 2.0),
    )

    edge_v = np.minimum(y, 1.0 - y)
    edge_ao = np.clip(edge_v / 0.10, 0.65, 1.0)
    col *= edge_ao[..., None]

    rough = (0.76 - 0.14 * folds) * 255.0
    bump = (0.48 + 0.18 * folds + 0.10 * grain) * 255.0

    to_rgb_img(col).save(os.path.join(OUT_DIR, "tex_rubber_tape_albedo.png"))
    to_l_img(rough).save(os.path.join(OUT_DIR, "tex_rubber_tape_rough.png"))
    to_l_img(bump).save(os.path.join(OUT_DIR, "tex_rubber_tape_bump.png"))


if __name__ == "__main__":
    print("Generating Abyssal Stapler stylized PBR textures...")
    make_slate_armor()
    make_shroud_hero_side()
    make_raw_steel()
    make_dark_steel()
    make_painted_accent(
        "red_metal",
        np.array([94, 30, 28], dtype=np.float32),
        np.array([144, 48, 42], dtype=np.float32),
        np.array([176, 72, 64], dtype=np.float32),
        seed_base=51,
    )
    make_painted_accent(
        "brass_hazard",
        np.array([108, 86, 40], dtype=np.float32),
        np.array([164, 132, 54], dtype=np.float32),
        np.array([204, 168, 78], dtype=np.float32),
        seed_base=61,
    )
    make_rubber_tape()
    print("Done! Saved textures to:", OUT_DIR)
