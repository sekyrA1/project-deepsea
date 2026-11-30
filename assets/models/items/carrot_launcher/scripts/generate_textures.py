"""
Generate hand-painted stylized PBR textures for the Carrot Launcher weapon.
Uses NumPy + Pillow to produce rich, painterly, TF2/Borderlands-inspired
weathered metal, wood, cloth, pressure gauge dial, and bunny-carrot barrel decal maps.
"""
import math
import os
import random
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT_DIR = r"d:\Project Delta\assets\models\items\carrot_launcher\textures"
os.makedirs(OUT_DIR, exist_ok=True)


def value_noise(h, w, scale_y, scale_x, seed=0):
    rng = np.random.default_rng(seed)
    gh = max(2, int(h // scale_y) + 2)
    gw = max(2, int(w // scale_x) + 2)
    grid = rng.random((gh, gw), dtype=np.float32)
    # Tile seamlessly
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


def add_scratches(img_rgb, img_rough, img_bump, count=40, seed=1, color=(178, 180, 174), width_range=(1, 2)):
    rng = random.Random(seed)
    w, h = img_rgb.size
    d_rgb = ImageDraw.Draw(img_rgb, "RGBA")
    d_rgh = ImageDraw.Draw(img_rough, "L")
    d_bmp = ImageDraw.Draw(img_bump, "L")
    for _ in range(count):
        x0 = rng.randint(0, w - 1)
        y0 = rng.randint(0, h - 1)
        ang = rng.uniform(-0.75, 0.75) + (math.pi if rng.random() < 0.5 else 0)
        length = rng.randint(14, 58)
        lw = rng.randint(*width_range)
        # Tapered slightly curved hand-painted scratch (3 segments)
        pts = [(x0, y0)]
        cx, cy = float(x0), float(y0)
        for s in range(3):
            ang += rng.uniform(-0.14, 0.14)
            cx += math.cos(ang) * (length / 3.0)
            cy += math.sin(ang) * (length / 3.0)
            pts.append((int(cx), int(cy)))
        alpha = rng.randint(45, 115)
        for i in range(len(pts) - 1):
            seg_w = max(1, lw if i == 1 else lw - 1)
            d_rgb.line((pts[i][0] + 1, pts[i][1] + 1, pts[i + 1][0] + 1, pts[i + 1][1] + 1), fill=(26, 24, 20, alpha // 2), width=seg_w + 1)
            d_rgb.line((pts[i], pts[i + 1]), fill=(*color, alpha), width=seg_w)
            d_rgh.line((pts[i], pts[i + 1]), fill=95, width=seg_w)
            d_bmp.line((pts[i], pts[i + 1]), fill=105, width=seg_w)


def make_olive_metal():
    W = H = 1024
    base_n = fbm(H, W, [(190, 190, 0.50), (72, 72, 0.30), (26, 26, 0.12), (10, 10, 0.08)], seed=101)
    brush_n = fbm(H, W, [(28, 200, 0.65), (10, 72, 0.35)], seed=102)
    rust_n = fbm(H, W, [(180, 180, 0.55), (56, 56, 0.30), (18, 18, 0.15)], seed=103)
    rust_mask = np.clip((rust_n - 0.61) * 3.8, 0.0, 0.72) ** 1.35

    # Warm painterly olive-drab green palette matching concept art
    c_dark = np.array([72, 86, 52], dtype=np.float32)
    c_mid = np.array([104, 120, 74], dtype=np.float32)
    c_hi = np.array([136, 148, 98], dtype=np.float32)
    c_rust = np.array([138, 84, 50], dtype=np.float32)
    c_rust_dk = np.array([96, 56, 34], dtype=np.float32)

    t = np.clip(base_n * 0.70 + brush_n * 0.30, 0.0, 1.0)
    col = np.where(
        t[..., None] < 0.5,
        c_dark + (c_mid - c_dark) * (t[..., None] * 2.0),
        c_mid + (c_hi - c_mid) * ((t[..., None] - 0.5) * 2.0),
    )
    rust_col = c_rust_dk + (c_rust - c_rust_dk) * base_n[..., None]
    col = col * (1.0 - rust_mask[..., None]) + rust_col * rust_mask[..., None]

    # Soft painterly variation
    speck = value_noise(H, W, 10, 10, seed=104)
    col *= (0.93 + 0.13 * speck)[..., None]

    rough = (0.56 - 0.12 * brush_n + 0.24 * rust_mask) * 255.0
    metal = (0.25 - 0.18 * rust_mask + 0.06 * brush_n) * 255.0
    bump = (0.52 + 0.10 * brush_n - 0.14 * rust_mask + 0.05 * speck) * 255.0

    rgb_img = to_rgb_img(col)
    rgh_img = to_l_img(rough)
    mtl_img = to_l_img(metal)
    bmp_img = to_l_img(bump)

    add_scratches(rgb_img, rgh_img, bmp_img, count=42, seed=105, color=(166, 172, 148), width_range=(1, 2))
    rgb_img = rgb_img.filter(ImageFilter.SMOOTH)

    rgb_img.save(os.path.join(OUT_DIR, "tex_olive_metal_albedo.png"))
    rgh_img.save(os.path.join(OUT_DIR, "tex_olive_metal_rough.png"))
    mtl_img.save(os.path.join(OUT_DIR, "tex_olive_metal_metal.png"))
    bmp_img.save(os.path.join(OUT_DIR, "tex_olive_metal_bump.png"))


def _eval_cubic_bezier(p0, p1, p2, p3, steps=24):
    pts = []
    for i in range(steps + 1):
        t = i / float(steps)
        mt = 1.0 - t
        x = (mt**3) * p0[0] + 3 * (mt**2) * t * p1[0] + 3 * mt * (t**2) * p2[0] + (t**3) * p3[0]
        y = (mt**3) * p0[1] + 3 * (mt**2) * t * p1[1] + 3 * mt * (t**2) * p2[1] + (t**3) * p3[1]
        pts.append((x, y))
    return pts


def _smooth_closed_curve(ctrl_pts, steps_per_seg=18):
    """Catmull-Rom smooth closed polygon."""
    n = len(ctrl_pts)
    out = []
    for i in range(n):
        p0 = ctrl_pts[(i - 1) % n]
        p1 = ctrl_pts[i]
        p2 = ctrl_pts[(i + 1) % n]
        p3 = ctrl_pts[(i + 2) % n]
        for s in range(steps_per_seg):
            t = s / float(steps_per_seg)
            t2 = t * t
            t3 = t2 * t
            x = 0.5 * (
                (2 * p1[0])
                + (-p0[0] + p2[0]) * t
                + (2 * p0[0] - 5 * p1[0] + 4 * p2[0] - p3[0]) * t2
                + (-p0[0] + 3 * p1[0] - 3 * p2[0] + p3[0]) * t3
            )
            y = 0.5 * (
                (2 * p1[1])
                + (-p0[1] + p2[1]) * t
                + (2 * p0[1] - 5 * p1[1] + 4 * p2[1] - p3[1]) * t2
                + (-p0[1] + 3 * p1[1] - 3 * p2[1] + p3[1]) * t3
            )
            out.append((x, y))
    return out


def make_barrel_shroud_decal():
    """
    1536x2048 cylindrical half-wrap map matching true 3D physical aspect ratio!
    Barrel shroud: length L = 0.155m -> u in [0, 1] (W = 1536, ~9.9 px/mm)
    Half circumference pi*R = pi*0.066 = 0.207m -> v in [0, 1] (H = 2048, ~9.9 px/mm)
    Because W/H = 1536/2048 = 0.75 ≈ L/(pi*R) = 0.75, 2D pixels map 1:1 to 3D millimeters!
    u = 0.0 (rear of shroud) -> 1.0 (front collar junction)
    v = 0.0 (bottom) -> 0.5 (side midline) -> 1.0 (top)
    """
    W, H = 1536, 2048
    base_n = fbm(H, W, [(220, 180, 0.50), (84, 72, 0.30), (28, 24, 0.12), (10, 10, 0.08)], seed=201)
    brush_n = fbm(H, W, [(24, 240, 0.65), (10, 90, 0.35)], seed=202)
    rust_n = fbm(H, W, [(170, 150, 0.55), (56, 48, 0.30), (18, 16, 0.15)], seed=203)

    u_grid = np.linspace(0.0, 1.0, W, dtype=np.float32)[None, :]
    v_grid = np.linspace(1.0, 0.0, H, dtype=np.float32)[:, None]

    # Olive green base matching concept art
    c_dark = np.array([62, 76, 44], dtype=np.float32)
    c_mid = np.array([98, 114, 68], dtype=np.float32)
    c_hi = np.array([130, 144, 94], dtype=np.float32)
    t = np.clip(base_n * 0.68 + brush_n * 0.32, 0.0, 1.0)
    col = np.where(
        t[..., None] < 0.5,
        c_dark + (c_mid - c_dark) * (t[..., None] * 2.0),
        c_mid + (c_hi - c_mid) * ((t[..., None] - 0.5) * 2.0),
    )

    # Stylized cylindrical top-light / bottom-shadow shading
    shade = 0.76 + 0.32 * np.clip((v_grid - 0.18) / 0.68, 0.0, 1.0)
    col *= shade[..., None]

    # Soft weathered rust at rear & front edges (keeps mid-shroud clean olive!)
    edge_rust = (
        np.clip((0.17 - u_grid) / 0.17, 0.0, 1.0) ** 1.4 * 0.75
        + np.clip((u_grid - 0.85) / 0.15, 0.0, 1.0) ** 1.4 * 0.65
    )
    rust_mask = np.clip((rust_n - 0.60) * 3.0 + edge_rust * 0.80, 0.0, 0.85)
    decal_clear = np.exp(-(((u_grid - 0.50) / 0.38) ** 2 + ((v_grid - 0.50) / 0.22) ** 2))
    rust_mask = np.clip(rust_mask * (1.0 - 0.75 * decal_clear), 0.0, 0.85)

    c_rust = np.array([136, 78, 44], dtype=np.float32)
    c_rust_dk = np.array([94, 52, 28], dtype=np.float32)
    rust_col = c_rust_dk + (c_rust - c_rust_dk) * base_n[..., None]
    col = col * (1.0 - rust_mask[..., None]) + rust_col * rust_mask[..., None]

    # Subtle contact AO where the tied cloth ribbon wraps around the shroud (u ~ 0.55..0.64)
    strap_ao = np.exp(-(((u_grid - 0.58) / 0.065) ** 2)) * 0.22
    col *= (1.0 - strap_ao)[..., None]

    rgb_img = to_rgb_img(col)
    rgh_arr = (0.56 - 0.12 * brush_n + 0.24 * rust_mask) * 255.0
    mtl_arr = (0.24 - 0.18 * rust_mask) * 255.0
    bmp_arr = (0.52 + 0.10 * brush_n - 0.16 * rust_mask) * 255.0

    # --- PAINT THE ICONIC BUNNY & CARROT STENCIL DECAL (bold, crisp, faithful to concept art!) ---
    decal = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dd = ImageDraw.Draw(decal, "RGBA")

    def uv_pt(u, v):
        return (u * W, (1.0 - v) * H)

    # 1. Bold Stylized ORANGE CARROT (left of strap: u=0.09..0.58, v=0.39..0.54)
    carrot_ctrl = [
        uv_pt(0.085, 0.410),  # pointed tip
        uv_pt(0.23, 0.456),
        uv_pt(0.40, 0.504),
        uv_pt(0.565, 0.528),  # top shoulder
        uv_pt(0.580, 0.464),
        uv_pt(0.555, 0.398),  # bottom shoulder
        uv_pt(0.38, 0.395),
        uv_pt(0.21, 0.400),
    ]
    carrot_pts = _smooth_closed_curve(carrot_ctrl, steps_per_seg=12)
    dd.polygon(carrot_pts, fill=(232, 108, 28, 252))

    # Warm painterly highlight along upper carrot
    carrot_hi = _smooth_closed_curve([
        uv_pt(0.13, 0.422),
        uv_pt(0.38, 0.490),
        uv_pt(0.555, 0.518),
        uv_pt(0.555, 0.478),
        uv_pt(0.36, 0.455),
        uv_pt(0.19, 0.424),
    ], steps_per_seg=10)
    dd.polygon(carrot_hi, fill=(248, 142, 46, 205))

    # Characteristic dark stencil cutaway notches along carrot edges
    notches = [
        [uv_pt(0.225, 0.464), uv_pt(0.260, 0.474), uv_pt(0.250, 0.440), uv_pt(0.226, 0.438)],
        [uv_pt(0.330, 0.494), uv_pt(0.368, 0.504), uv_pt(0.358, 0.460), uv_pt(0.330, 0.458)],
        [uv_pt(0.445, 0.518), uv_pt(0.482, 0.526), uv_pt(0.474, 0.478), uv_pt(0.446, 0.476)],
        [uv_pt(0.195, 0.392), uv_pt(0.220, 0.392), uv_pt(0.222, 0.420), uv_pt(0.200, 0.420)],
        [uv_pt(0.305, 0.390), uv_pt(0.334, 0.390), uv_pt(0.336, 0.428), uv_pt(0.310, 0.426)],
        [uv_pt(0.420, 0.390), uv_pt(0.452, 0.390), uv_pt(0.454, 0.434), uv_pt(0.424, 0.432)],
    ]
    for notch in notches:
        dd.polygon(notch, fill=(0, 0, 0, 0))

    # 2. Cute SWEPT-BACK WHITE BUNNY EARS (bold & plump!)
    ear_low = _smooth_closed_curve([
        uv_pt(0.660, 0.544),
        uv_pt(0.510, 0.578),
        uv_pt(0.355, 0.594),
        uv_pt(0.275, 0.584),
        uv_pt(0.298, 0.556),
        uv_pt(0.455, 0.542),
        uv_pt(0.640, 0.510),
    ], steps_per_seg=14)
    dd.polygon(ear_low, fill=(224, 218, 202, 248))

    ear_top = _smooth_closed_curve([
        uv_pt(0.705, 0.562),
        uv_pt(0.565, 0.620),
        uv_pt(0.395, 0.652),
        uv_pt(0.240, 0.658),
        uv_pt(0.185, 0.642),
        uv_pt(0.212, 0.612),
        uv_pt(0.365, 0.592),
        uv_pt(0.545, 0.566),
        uv_pt(0.665, 0.530),
    ], steps_per_seg=14)
    dd.polygon(ear_top, fill=(244, 238, 224, 254))

    ear_inner = _smooth_closed_curve([
        uv_pt(0.620, 0.572),
        uv_pt(0.480, 0.612),
        uv_pt(0.330, 0.636),
        uv_pt(0.255, 0.638),
        uv_pt(0.278, 0.620),
        uv_pt(0.420, 0.598),
        uv_pt(0.580, 0.564),
    ], steps_per_seg=12)
    dd.polygon(ear_inner, fill=(234, 114, 34, 244))

    # 3. Bold ROUNDED WHITE BUNNY HEAD (right of strap: u=0.58..0.88, v=0.40..0.59)
    head_pts = _smooth_closed_curve([
        uv_pt(0.595, 0.505),  # back of head near strap
        uv_pt(0.640, 0.566),  # crown
        uv_pt(0.725, 0.584),  # forehead
        uv_pt(0.805, 0.566),  # brow/bridge
        uv_pt(0.868, 0.522),  # cute snout top
        uv_pt(0.886, 0.484),  # nose tip
        uv_pt(0.868, 0.446),  # chin
        uv_pt(0.805, 0.412),  # plump cheek
        uv_pt(0.708, 0.408),  # jaw
        uv_pt(0.612, 0.436),  # neck
    ], steps_per_seg=16)
    dd.polygon(head_pts, fill=(244, 238, 224, 254))

    # Cute oval dark bunny eye with tiny catchlight
    ex, ey = uv_pt(0.748, 0.518)
    dd.ellipse((ex - 20, ey - 22, ex + 20, ey + 22), fill=(46, 52, 34, 250))
    dd.ellipse((ex - 8, ey - 11, ex + 3, ey - 1), fill=(244, 240, 230, 225))

    # Cute little nose & gentle mouth notch
    nx, ny = uv_pt(0.870, 0.488)
    dd.ellipse((nx - 12, ny - 10, nx + 10, ny + 10), fill=(96, 68, 50, 225))
    dd.line([uv_pt(0.864, 0.460), uv_pt(0.824, 0.452)], fill=(86, 88, 70, 185), width=6)

    # Very subtle painted stencil edge distress (no ugly polka-dot freckles!)
    decal = decal.filter(ImageFilter.GaussianBlur(radius=1.0))
    decal_arr = np.asarray(decal, dtype=np.float32)
    chip_fine = fbm(H, W, [(18, 18, 0.55), (6, 6, 0.45)], seed=209)
    chip_cut = np.clip((chip_fine - 0.14) * 7.5, 0.72, 1.0)
    decal_arr[..., 3] *= chip_cut
    decal_img = Image.fromarray(np.clip(decal_arr, 0, 255).astype(np.uint8), mode="RGBA")

    rgb_rgba = rgb_img.convert("RGBA")
    rgb_rgba.alpha_composite(decal_img)
    rgb_img = rgb_rgba.convert("RGB")

    # Iconic diagonal battle scratches on the right upper shroud (like reference!)
    d_rgb = ImageDraw.Draw(rgb_img, "RGBA")
    rgh_img = to_l_img(rgh_arr)
    mtl_img = to_l_img(mtl_arr)
    bmp_img = to_l_img(bmp_arr)
    d_bmp = ImageDraw.Draw(bmp_img, "L")

    for (u0, v0, u1, v1, lw) in [
        (0.82, 0.545, 0.89, 0.615, 7),
        (0.86, 0.520, 0.91, 0.575, 5),
        (0.14, 0.525, 0.21, 0.585, 5),
    ]:
        p0, p1 = uv_pt(u0, v0), uv_pt(u1, v1)
        d_rgb.line((p0, p1), fill=(116, 60, 32, 170), width=lw + 3)
        d_rgb.line((p0[0] + 2, p0[1], p1[0] + 2, p1[1]), fill=(172, 160, 134, 115), width=max(2, lw - 2))
        d_bmp.line((p0, p1), fill=85, width=lw)

    add_scratches(rgb_img, rgh_img, bmp_img, count=48, seed=210, color=(166, 170, 148), width_range=(1, 2))
    rgb_img = rgb_img.filter(ImageFilter.SMOOTH)

    rgb_img.save(os.path.join(OUT_DIR, "tex_barrel_decal_albedo.png"))
    rgh_img.save(os.path.join(OUT_DIR, "tex_barrel_decal_rough.png"))
    mtl_img.save(os.path.join(OUT_DIR, "tex_barrel_decal_metal.png"))
    bmp_img.save(os.path.join(OUT_DIR, "tex_barrel_decal_bump.png"))


def make_brushed_steel():
    W = H = 1024
    brush = fbm(H, W, [(18, 240, 0.60), (6, 100, 0.28), (3, 36, 0.12)], seed=301)
    mottle = fbm(H, W, [(190, 190, 0.60), (64, 64, 0.28), (22, 22, 0.12)], seed=302)
    rust_n = fbm(H, W, [(220, 220, 0.60), (76, 76, 0.28), (24, 24, 0.12)], seed=303)
    # Smooth painterly weathered rust wash (not spotted polka-dots!)
    rust_mask = np.clip((rust_n - 0.56) * 2.8, 0.0, 0.72) ** 1.4

    c_dark = np.array([82, 88, 94], dtype=np.float32)
    c_mid = np.array([138, 144, 148], dtype=np.float32)
    c_hi = np.array([186, 190, 192], dtype=np.float32)
    t = np.clip(brush * 0.55 + mottle * 0.45, 0.0, 1.0)
    col = np.where(
        t[..., None] < 0.5,
        c_dark + (c_mid - c_dark) * (t[..., None] * 2.0),
        c_mid + (c_hi - c_mid) * ((t[..., None] - 0.5) * 2.0),
    )

    c_rust = np.array([132, 76, 44], dtype=np.float32)
    c_rust_dk = np.array([92, 54, 34], dtype=np.float32)
    rust_col = c_rust_dk + (c_rust - c_rust_dk) * mottle[..., None]
    col = col * (1.0 - rust_mask[..., None]) + rust_col * rust_mask[..., None]

    rough = (0.36 - 0.10 * brush + 0.38 * rust_mask) * 255.0
    metal = (0.80 - 0.55 * rust_mask) * 255.0
    bump = (0.52 + 0.12 * brush - 0.16 * rust_mask) * 255.0

    rgb_img = to_rgb_img(col)
    rgh_img = to_l_img(rough)
    mtl_img = to_l_img(metal)
    bmp_img = to_l_img(bump)

    add_scratches(rgb_img, rgh_img, bmp_img, count=55, seed=305, color=(212, 215, 218), width_range=(1, 2))
    rgb_img = rgb_img.filter(ImageFilter.SMOOTH)

    rgb_img.save(os.path.join(OUT_DIR, "tex_brushed_steel_albedo.png"))
    rgh_img.save(os.path.join(OUT_DIR, "tex_brushed_steel_rough.png"))
    mtl_img.save(os.path.join(OUT_DIR, "tex_brushed_steel_metal.png"))
    bmp_img.save(os.path.join(OUT_DIR, "tex_brushed_steel_bump.png"))


def make_dark_gunmetal():
    W = H = 1024
    brush = fbm(H, W, [(18, 180, 0.55), (6, 70, 0.45)], seed=401)
    mottle = fbm(H, W, [(128, 128, 0.6), (36, 36, 0.4)], seed=402)
    rust_n = fbm(H, W, [(110, 110, 0.55), (32, 32, 0.45)], seed=403)
    rust_mask = np.clip((rust_n - 0.60) * 4.5, 0.0, 0.75)

    c_dark = np.array([46, 50, 54], dtype=np.float32)
    c_mid = np.array([78, 84, 88], dtype=np.float32)
    c_hi = np.array([112, 118, 122], dtype=np.float32)
    t = np.clip(brush * 0.5 + mottle * 0.5, 0.0, 1.0)
    col = np.where(
        t[..., None] < 0.5,
        c_dark + (c_mid - c_dark) * (t[..., None] * 2.0),
        c_mid + (c_hi - c_mid) * ((t[..., None] - 0.5) * 2.0),
    )
    c_rust = np.array([118, 66, 38], dtype=np.float32)
    col = col * (1.0 - rust_mask[..., None]) + c_rust * rust_mask[..., None]

    rough = (0.44 - 0.10 * brush + 0.36 * rust_mask) * 255.0
    metal = (0.72 - 0.50 * rust_mask) * 255.0
    bump = (0.50 + 0.14 * brush - 0.18 * rust_mask) * 255.0

    rgb_img = to_rgb_img(col)
    rgh_img = to_l_img(rough)
    mtl_img = to_l_img(metal)
    bmp_img = to_l_img(bump)

    add_scratches(rgb_img, rgh_img, bmp_img, count=70, seed=405, color=(146, 152, 156), width_range=(1, 2))

    rgb_img.save(os.path.join(OUT_DIR, "tex_dark_gunmetal_albedo.png"))
    rgh_img.save(os.path.join(OUT_DIR, "tex_dark_gunmetal_rough.png"))
    mtl_img.save(os.path.join(OUT_DIR, "tex_dark_gunmetal_metal.png"))
    bmp_img.save(os.path.join(OUT_DIR, "tex_dark_gunmetal_bump.png"))


def make_rusty_bracket():
    W = H = 1024
    mottle = fbm(H, W, [(140, 140, 0.5), (48, 48, 0.32), (16, 16, 0.18)], seed=501)
    brush = fbm(H, W, [(20, 160, 0.6), (8, 56, 0.4)], seed=502)

    c_dark = np.array([76, 44, 28], dtype=np.float32)
    c_mid = np.array([124, 74, 46], dtype=np.float32)
    c_hi = np.array([156, 102, 66], dtype=np.float32)
    t = np.clip(mottle * 0.68 + brush * 0.32, 0.0, 1.0)
    col = np.where(
        t[..., None] < 0.5,
        c_dark + (c_mid - c_dark) * (t[..., None] * 2.0),
        c_mid + (c_hi - c_mid) * ((t[..., None] - 0.5) * 2.0),
    )

    rough = (0.72 - 0.16 * brush) * 255.0
    metal = (0.34 + 0.18 * brush) * 255.0
    bump = (0.48 + 0.20 * mottle + 0.10 * brush) * 255.0

    rgb_img = to_rgb_img(col)
    rgh_img = to_l_img(rough)
    mtl_img = to_l_img(metal)
    bmp_img = to_l_img(bump)

    add_scratches(rgb_img, rgh_img, bmp_img, count=60, seed=505, color=(166, 148, 130), width_range=(1, 2))

    rgb_img.save(os.path.join(OUT_DIR, "tex_rusty_bracket_albedo.png"))
    rgh_img.save(os.path.join(OUT_DIR, "tex_rusty_bracket_rough.png"))
    mtl_img.save(os.path.join(OUT_DIR, "tex_rusty_bracket_metal.png"))
    bmp_img.save(os.path.join(OUT_DIR, "tex_rusty_bracket_bump.png"))


def make_wood():
    W = H = 1024
    y = np.linspace(0, 1, H, dtype=np.float32)[:, None]

    warp = fbm(H, W, [(180, 320, 0.70), (64, 140, 0.30)], seed=601)
    fine = fbm(H, W, [(10, 220, 0.68), (5, 80, 0.32)], seed=602)

    # Smooth painterly horizontal timber grain (warm & cohesive, not harsh stripes!)
    rings = np.sin((y * 14.0 + warp * 2.2) * math.pi * 2.0) * 0.5 + 0.5
    rings = rings ** 1.35

    # Subtle plank seam grooves
    grooves = (np.sin((y * 5.0 + warp * 0.32) * math.pi * 2.0) > 0.965).astype(np.float32)

    c_dark = np.array([104, 62, 34], dtype=np.float32)
    c_mid = np.array([150, 96, 56], dtype=np.float32)
    c_hi = np.array([178, 122, 76], dtype=np.float32)

    t = np.clip(rings * 0.48 + fine * 0.52, 0.0, 1.0)
    col = np.where(
        t[..., None] < 0.5,
        c_dark + (c_mid - c_dark) * (t[..., None] * 2.0),
        c_mid + (c_hi - c_mid) * ((t[..., None] - 0.5) * 2.0),
    )
    col *= (1.0 - grooves * 0.24)[..., None]

    grime = fbm(H, W, [(140, 140, 0.6), (48, 48, 0.4)], seed=603)
    col *= (0.86 + 0.22 * grime)[..., None]

    rough = (0.72 - 0.12 * rings + 0.14 * grooves) * 255.0
    bump = (0.54 + 0.12 * rings + 0.08 * fine - 0.24 * grooves) * 255.0

    rgb_img = to_rgb_img(col).filter(ImageFilter.SMOOTH)
    rgh_img = to_l_img(rough)
    bmp_img = to_l_img(bump)

    rgb_img.save(os.path.join(OUT_DIR, "tex_wood_albedo.png"))
    rgh_img.save(os.path.join(OUT_DIR, "tex_wood_rough.png"))
    bmp_img.save(os.path.join(OUT_DIR, "tex_wood_bump.png"))


def make_cloth(name, c_dark, c_mid, c_hi, seed_base):
    W = H = 1024
    y = np.linspace(0, 1, H, dtype=np.float32)[:, None]
    x = np.linspace(0, 1, W, dtype=np.float32)[None, :]

    weave_x = (np.sin(x * 160.0 * math.pi * 2.0) * 0.5 + 0.5)
    weave_y = (np.sin(y * 160.0 * math.pi * 2.0) * 0.5 + 0.5)
    weave = (weave_x * 0.5 + weave_y * 0.5)

    folds = fbm(H, W, [(90, 220, 0.55), (32, 90, 0.30), (10, 32, 0.15)], seed=seed_base)
    stain = fbm(H, W, [(140, 140, 0.6), (48, 48, 0.4)], seed=seed_base + 1)

    t = np.clip(folds * 0.65 + stain * 0.25 + weave * 0.10, 0.0, 1.0)
    col = np.where(
        t[..., None] < 0.5,
        c_dark + (c_mid - c_dark) * (t[..., None] * 2.0),
        c_mid + (c_hi - c_mid) * ((t[..., None] - 0.5) * 2.0),
    )

    # Darkened bandage border seam shading (subtle)
    edge_v = np.minimum(y, 1.0 - y)
    edge_ao = np.clip(edge_v / 0.10, 0.72, 1.0)
    col *= edge_ao[..., None]

    rough = (0.86 - 0.08 * folds) * 255.0
    bump = (0.45 + 0.22 * folds + 0.18 * weave) * 255.0

    to_rgb_img(col).save(os.path.join(OUT_DIR, f"tex_{name}_albedo.png"))
    to_l_img(rough).save(os.path.join(OUT_DIR, f"tex_{name}_rough.png"))
    to_l_img(bump).save(os.path.join(OUT_DIR, f"tex_{name}_bump.png"))


def make_gauge_dial():
    S = 512
    img = Image.new("RGB", (S, S), (226, 219, 200))
    draw = ImageDraw.Draw(img, "RGBA")
    cx = cy = S // 2

    # Vintage parchment radial aging
    yy, xx = np.mgrid[0:S, 0:S].astype(np.float32)
    r = np.hypot(xx - cx, yy - cy) / (S * 0.5)
    arr = np.asarray(img, dtype=np.float32)
    vign = np.clip(1.0 - (r ** 2.6) * 0.34, 0.62, 1.0)
    n = fbm(S, S, [(48, 48, 0.6), (14, 14, 0.4)], seed=801)
    arr = arr * vign[..., None] * (0.94 + 0.10 * n)[..., None]
    img = to_rgb_img(arr)
    draw = ImageDraw.Draw(img, "RGBA")

    # Outer dark dial ring
    pad = 22
    draw.ellipse((pad, pad, S - pad, S - pad), outline=(58, 54, 48, 255), width=10)

    # Colored pressure arcs: Green (left), Amber (top), Red danger (right)
    # PIL arc angles: 0 deg = 3 o'clock, increases clockwise!
    # Our dial spans from 135 deg (bottom-left) clockwise through 270 deg (top) to 45 deg (bottom-right)
    arc_box = (56, 56, S - 56, S - 56)
    draw.arc(arc_box, start=140, end=255, fill=(76, 128, 62, 230), width=26)
    draw.arc(arc_box, start=255, end=325, fill=(214, 152, 42, 235), width=26)
    draw.arc(arc_box, start=325, end=40, fill=(198, 56, 38, 245), width=28)

    # Crisp tick marks around dial
    for i in range(13):
        ang_deg = 140.0 + (260.0 * i / 12.0)
        ang = math.radians(ang_deg)
        is_major = (i % 3 == 0)
        r_out = S * 0.42
        r_in = S * (0.31 if is_major else 0.36)
        x0 = cx + math.cos(ang) * r_in
        y0 = cy + math.sin(ang) * r_in
        x1 = cx + math.cos(ang) * r_out
        y1 = cy + math.sin(ang) * r_out
        draw.line((x0, y0, x1, y1), fill=(40, 36, 32, 255), width=9 if is_major else 5)

    # Small inner decorative circle & subtle "BAR" mark below center
    draw.ellipse((cx - 26, cy - 26, cx + 26, cy + 26), fill=(92, 86, 78, 255), outline=(44, 40, 36, 255), width=4)

    img.save(os.path.join(OUT_DIR, "tex_gauge_dial_albedo.png"))


if __name__ == "__main__":
    print("Generating stylized textures...")
    make_olive_metal()
    make_barrel_shroud_decal()
    make_brushed_steel()
    make_dark_gunmetal()
    make_rusty_bracket()
    make_wood()
    make_cloth(
        "cloth_tan",
        np.array([138, 116, 86], dtype=np.float32),
        np.array([186, 162, 124], dtype=np.float32),
        np.array([218, 198, 162], dtype=np.float32),
        seed_base=701,
    )
    make_cloth(
        "cloth_dark",
        np.array([42, 38, 36], dtype=np.float32),
        np.array([72, 66, 62], dtype=np.float32),
        np.array([104, 96, 88], dtype=np.float32),
        seed_base=721,
    )
    make_gauge_dial()
    print("Done! Saved textures to:", OUT_DIR)
