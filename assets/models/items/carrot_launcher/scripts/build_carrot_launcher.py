"""
Blender 5.1 CLI Procedural Builder for the Stylized Carrot Launcher Weapon.
Builds the complete weapon in strategic animation-ready modular pieces with exact
mechanical pivots, sockets, hand-painted stylized PBR materials, UV maps,
NLA animation clips (Fire_Shot, Reload_Cycle, Inspect_Mechanics, Idle_ReferenceOpen),
saves carrot_launcher.blend, exports carrot_launcher.glb, and renders verification views.

Coordinate system (Blender space -> glTF/Godot export_yup=True):
  Blender +X -> Godot +X (Right)
  Blender +Y -> Godot -Z (Forward / Muzzle)
  Blender +Z -> Godot +Y (Up)
"""
import math
import os
import sys
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

BASE_DIR = r"d:\Project Delta\assets\models\items\carrot_launcher"
TEX_DIR = os.path.join(BASE_DIR, "textures")
BLEND_OUT = os.path.join(BASE_DIR, "carrot_launcher.blend")
GLB_OUT = os.path.join(BASE_DIR, "carrot_launcher.glb")
RENDER_DIR = r"C:\Users\th\.gemini\antigravity\brain\c73e9350-7bd6-4d20-969d-0259e0eb752d\scratch\renders"
os.makedirs(RENDER_DIR, exist_ok=True)

# Master weapon dimensions (meters)
Z_BARREL = 0.050


# ---------------------------------------------------------------------------
# Material & UV Utilities
# ---------------------------------------------------------------------------

def load_img(filename, colorspace="sRGB"):
    path = os.path.join(TEX_DIR, filename)
    img = bpy.data.images.load(path, check_existing=True)
    img.colorspace_settings.name = colorspace
    return img


def build_pbr_material(name, albedo_file, rough_file=None, metal_file=None, bump_file=None,
                       metallic_val=0.0, roughness_val=0.65, bump_strength=0.14,
                       uv_scale=(1.0, 1.0, 1.0), base_tint=(1.0, 1.0, 1.0, 1.0)):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    out.location = (650, 0)

    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (300, 0)
    bsdf.inputs["Metallic"].default_value = metallic_val
    bsdf.inputs["Roughness"].default_value = roughness_val
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    tex_coord = nt.nodes.new("ShaderNodeTexCoord")
    tex_coord.location = (-750, 0)
    mapping = nt.nodes.new("ShaderNodeMapping")
    mapping.location = (-550, 0)
    mapping.inputs["Scale"].default_value = uv_scale
    nt.links.new(tex_coord.outputs["UV"], mapping.inputs["Vector"])

    # Albedo
    tex_alb = nt.nodes.new("ShaderNodeTexImage")
    tex_alb.location = (-250, 260)
    tex_alb.image = load_img(albedo_file, "sRGB")
    nt.links.new(mapping.outputs["Vector"], tex_alb.inputs["Vector"])

    if base_tint != (1.0, 1.0, 1.0, 1.0):
        mix = nt.nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.blend_type = "MULTIPLY"
        mix.location = (40, 260)
        mix.inputs["Factor"].default_value = 1.0
        mix.inputs[7].default_value = base_tint
        nt.links.new(tex_alb.outputs["Color"], mix.inputs[6])
        nt.links.new(mix.outputs[2], bsdf.inputs["Base Color"])
    else:
        nt.links.new(tex_alb.outputs["Color"], bsdf.inputs["Base Color"])

    if rough_file:
        tex_rgh = nt.nodes.new("ShaderNodeTexImage")
        tex_rgh.location = (-250, -20)
        tex_rgh.image = load_img(rough_file, "Non-Color")
        nt.links.new(mapping.outputs["Vector"], tex_rgh.inputs["Vector"])
        nt.links.new(tex_rgh.outputs["Color"], bsdf.inputs["Roughness"])

    if metal_file:
        tex_mtl = nt.nodes.new("ShaderNodeTexImage")
        tex_mtl.location = (-250, -280)
        tex_mtl.image = load_img(metal_file, "Non-Color")
        nt.links.new(mapping.outputs["Vector"], tex_mtl.inputs["Vector"])
        nt.links.new(tex_mtl.outputs["Color"], bsdf.inputs["Metallic"])

    if bump_file:
        tex_bmp = nt.nodes.new("ShaderNodeTexImage")
        tex_bmp.location = (-250, -540)
        tex_bmp.image = load_img(bump_file, "Non-Color")
        nt.links.new(mapping.outputs["Vector"], tex_bmp.inputs["Vector"])
        bump = nt.nodes.new("ShaderNodeBump")
        bump.location = (40, -480)
        bump.inputs["Strength"].default_value = bump_strength
        bump.inputs["Distance"].default_value = 0.004
        nt.links.new(tex_bmp.outputs["Color"], bump.inputs["Height"])
        nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def build_solid_material(name, color, metallic=0.2, roughness=0.45):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    return mat


def build_materials():
    mats = {}
    mats["olive"] = build_pbr_material(
        "Mat_OlivePaintedMetal",
        "tex_olive_metal_albedo.png",
        "tex_olive_metal_rough.png",
        "tex_olive_metal_metal.png",
        "tex_olive_metal_bump.png",
        bump_strength=0.14,
        uv_scale=(2.4, 2.4, 1.0),
    )
    mats["olive_dark"] = build_pbr_material(
        "Mat_OliveInterior",
        "tex_olive_metal_albedo.png",
        "tex_olive_metal_rough.png",
        "tex_olive_metal_metal.png",
        "tex_olive_metal_bump.png",
        bump_strength=0.12,
        uv_scale=(2.4, 2.4, 1.0),
        base_tint=(0.68, 0.62, 0.54, 1.0),
    )
    mats["barrel_decal"] = build_pbr_material(
        "Mat_BarrelShroudDecal",
        "tex_barrel_decal_albedo.png",
        "tex_barrel_decal_rough.png",
        "tex_barrel_decal_metal.png",
        "tex_barrel_decal_bump.png",
        bump_strength=0.10,
        uv_scale=(1.0, 1.0, 1.0),
    )
    mats["steel"] = build_pbr_material(
        "Mat_BrushedSteel",
        "tex_brushed_steel_albedo.png",
        "tex_brushed_steel_rough.png",
        "tex_brushed_steel_metal.png",
        "tex_brushed_steel_bump.png",
        bump_strength=0.15,
        uv_scale=(2.2, 2.2, 1.0),
    )
    mats["gunmetal"] = build_pbr_material(
        "Mat_DarkGunmetal",
        "tex_dark_gunmetal_albedo.png",
        "tex_dark_gunmetal_rough.png",
        "tex_dark_gunmetal_metal.png",
        "tex_dark_gunmetal_bump.png",
        bump_strength=0.15,
        uv_scale=(2.4, 2.4, 1.0),
    )
    mats["chamber_dark"] = build_solid_material(
        "Mat_DarkCavity", (0.045, 0.048, 0.052, 1.0), metallic=0.45, roughness=0.78
    )
    mats["rust"] = build_pbr_material(
        "Mat_RustyBracket",
        "tex_rusty_bracket_albedo.png",
        "tex_rusty_bracket_rough.png",
        "tex_rusty_bracket_metal.png",
        "tex_rusty_bracket_bump.png",
        bump_strength=0.18,
        uv_scale=(2.4, 2.4, 1.0),
    )
    mats["wood"] = build_pbr_material(
        "Mat_CarvedWood",
        "tex_wood_albedo.png",
        "tex_wood_rough.png",
        None,
        "tex_wood_bump.png",
        metallic_val=0.0,
        bump_strength=0.20,
        uv_scale=(2.2, 2.2, 1.0),
    )
    mats["cloth_tan"] = build_pbr_material(
        "Mat_TanBandageCloth",
        "tex_cloth_tan_albedo.png",
        "tex_cloth_tan_rough.png",
        None,
        "tex_cloth_tan_bump.png",
        metallic_val=0.0,
        bump_strength=0.16,
        uv_scale=(1.5, 1.5, 1.0),
    )
    mats["cloth_dark"] = build_pbr_material(
        "Mat_DarkGripTape",
        "tex_cloth_dark_albedo.png",
        "tex_cloth_dark_rough.png",
        None,
        "tex_cloth_dark_bump.png",
        metallic_val=0.0,
        bump_strength=0.16,
        uv_scale=(1.5, 1.5, 1.0),
    )
    mats["gauge_dial"] = build_pbr_material(
        "Mat_GaugeDial",
        "tex_gauge_dial_albedo.png",
        None,
        None,
        None,
        metallic_val=0.0,
        roughness_val=0.32,
        uv_scale=(1.0, 1.0, 1.0),
    )
    mats["needle_red"] = build_solid_material(
        "Mat_GaugeNeedleRed", (0.72, 0.14, 0.09, 1.0), metallic=0.25, roughness=0.35
    )
    mats["brass"] = build_solid_material(
        "Mat_BrassRivets", (0.62, 0.56, 0.44, 1.0), metallic=0.78, roughness=0.32
    )
    return mats


# ---------------------------------------------------------------------------
# BMesh Geometry & UV Helpers
# ---------------------------------------------------------------------------

def assign_box_uvs(bm, uv_layer, faces, scale=4.0):
    """Clean tri-planar box UV projection for any set of bmesh faces."""
    for f in faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            co = loop.vert.co
            if ax >= ay and ax >= az:
                u, v = co.y * scale, co.z * scale
            elif ay >= ax and ay >= az:
                u, v = co.x * scale, co.z * scale
            else:
                u, v = co.x * scale, co.y * scale
            loop[uv_layer].uv = (u, v)


def set_face_mat(faces, mat_idx, smooth=True):
    for f in faces:
        f.material_index = mat_idx
        f.smooth = smooth


def add_beveled_box(bm, uv_layer, center, size, mat_idx, bevel_width=0.004,
                    bevel_segs=2, rot_euler=(0.0, 0.0, 0.0), uv_scale=4.0, smooth=True):
    prev_faces = set(bm.faces)
    sx, sy, sz = size
    mat = Matrix.Translation(center) @ Euler(rot_euler, "XYZ").to_matrix().to_4x4() @ Matrix.Diagonal((sx, sy, sz, 1.0))
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    verts = ret["verts"]
    edges = list({e for v in verts for e in v.link_edges})
    if bevel_width > 0.0:
        bmesh.ops.bevel(
            bm,
            geom=edges,
            offset=bevel_width,
            segments=bevel_segs,
            profile=0.5,
            affect="EDGES",
            clamp_overlap=True,
        )
    faces = [f for f in bm.faces if f not in prev_faces]
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    set_face_mat(faces, mat_idx, smooth=smooth)
    assign_box_uvs(bm, uv_layer, faces, scale=uv_scale)
    return faces


def add_cylinder_y(bm, uv_layer, center, r_back, r_front, length, segments, mat_idx,
                   bevel_cap=0.0025, bevel_segs=2, angle_offset=0.0, cap_ends=True,
                   uv_scale=4.0, smooth=True):
    """Cylinder/frustum aligned along Blender Y axis, centered at `center`."""
    prev_faces = set(bm.faces)
    mat = (
        Matrix.Translation(center)
        @ Matrix.Rotation(math.radians(-90.0), 4, "X")
        @ Matrix.Rotation(angle_offset, 4, "Z")
    )
    ret = bmesh.ops.create_cone(
        bm,
        cap_ends=cap_ends,
        cap_tris=False,
        segments=segments,
        radius1=r_back,
        radius2=r_front,
        depth=length,
        matrix=mat,
    )
    verts = ret["verts"]
    if bevel_cap > 0.0 and cap_ends:
        cap_edges = list({
            e for v in verts for e in v.link_edges
            if len(e.link_faces) == 2 and abs(e.link_faces[0].normal.dot(e.link_faces[1].normal)) < 0.72
        })
        if cap_edges:
            bmesh.ops.bevel(
                bm,
                geom=cap_edges,
                offset=bevel_cap,
                segments=bevel_segs,
                profile=0.5,
                affect="EDGES",
                clamp_overlap=True,
            )
    faces = [f for f in bm.faces if f not in prev_faces]
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    set_face_mat(faces, mat_idx, smooth=smooth)
    assign_box_uvs(bm, uv_layer, faces, scale=uv_scale)
    return faces


def add_cylinder_axis(bm, uv_layer, center, r1, r2, depth, segments, mat_idx,
                      rot_euler=(0.0, 0.0, 0.0), bevel_cap=0.002, bevel_segs=2,
                      cap_ends=True, uv_scale=4.0, smooth=True):
    """General oriented cylinder/cone (default along Z)."""
    prev_faces = set(bm.faces)
    mat = Matrix.Translation(center) @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
    ret = bmesh.ops.create_cone(
        bm,
        cap_ends=cap_ends,
        cap_tris=False,
        segments=segments,
        radius1=r1,
        radius2=r2,
        depth=depth,
        matrix=mat,
    )
    verts = ret["verts"]
    if bevel_cap > 0.0 and cap_ends:
        cap_edges = list({
            e for v in verts for e in v.link_edges
            if len(e.link_faces) == 2 and abs(e.link_faces[0].normal.dot(e.link_faces[1].normal)) < 0.72
        })
        if cap_edges:
            bmesh.ops.bevel(
                bm,
                geom=cap_edges,
                offset=bevel_cap,
                segments=bevel_segs,
                profile=0.5,
                affect="EDGES",
                clamp_overlap=True,
            )
    faces = [f for f in bm.faces if f not in prev_faces]
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    set_face_mat(faces, mat_idx, smooth=smooth)
    assign_box_uvs(bm, uv_layer, faces, scale=uv_scale)
    return faces


def add_hollow_tube_y(bm, uv_layer, center, r_out_b, r_out_f, r_in_b, r_in_f, length,
                      segments, mat_out, mat_in, angle_offset=0.0, bevel_lip=0.002,
                      uv_scale=4.0, smooth=True):
    """Solid thick-walled hollow cylinder/frustum along Blender Y."""
    prev_faces = set(bm.faces)
    cy = center[1]
    y_b = cy - length * 0.5
    y_f = cy + length * 0.5
    cx, cz = center[0], center[2]

    ring_ob, ring_of, ring_ib, ring_if = [], [], [], []
    for i in range(segments):
        ang = (2.0 * math.pi * i / segments) + angle_offset
        ca, sa = math.cos(ang), math.sin(ang)
        ring_ob.append(bm.verts.new((cx + ca * r_out_b, y_b, cz + sa * r_out_b)))
        ring_of.append(bm.verts.new((cx + ca * r_out_f, y_f, cz + sa * r_out_f)))
        ring_ib.append(bm.verts.new((cx + ca * r_in_b, y_b, cz + sa * r_in_b)))
        ring_if.append(bm.verts.new((cx + ca * r_in_f, y_f, cz + sa * r_in_f)))

    outer_faces = []
    inner_faces = []
    lip_faces = []
    for i in range(segments):
        j = (i + 1) % segments
        outer_faces.append(bm.faces.new((ring_ob[i], ring_of[i], ring_of[j], ring_ob[j])))
        inner_faces.append(bm.faces.new((ring_ib[j], ring_if[j], ring_if[i], ring_ib[i])))
        lip_faces.append(bm.faces.new((ring_of[i], ring_if[i], ring_if[j], ring_of[j])))
        lip_faces.append(bm.faces.new((ring_ib[i], ring_ob[i], ring_ob[j], ring_ib[j])))

    bmesh.ops.recalc_face_normals(bm, faces=outer_faces + inner_faces + lip_faces)

    if bevel_lip > 0.0:
        lip_edges = []
        for i in range(segments):
            j = (i + 1) % segments
            for v1, v2 in ((ring_of[i], ring_of[j]), (ring_if[i], ring_if[j]),
                           (ring_ob[i], ring_ob[j]), (ring_ib[i], ring_ib[j])):
                e = bm.edges.get((v1, v2))
                if e:
                    lip_edges.append(e)
        bmesh.ops.bevel(
            bm, geom=lip_edges, offset=bevel_lip, segments=2, profile=0.5,
            affect="EDGES", clamp_overlap=True
        )

    all_faces = [f for f in bm.faces if f not in prev_faces]
    inner_valid = [f for f in inner_faces if f.is_valid]
    set_face_mat(all_faces, mat_out, smooth=smooth)
    set_face_mat(inner_valid, mat_in, smooth=smooth)
    assign_box_uvs(bm, uv_layer, all_faces, scale=uv_scale)
    return all_faces


def add_pipe_sweep(bm, uv_layer, points, radius, segments, mat_idx, uv_scale=4.0, smooth=True):
    """Sweep a circular tube along a 3D polyline with mitered rings."""
    rings = []
    n_pts = len(points)
    prev_up = Vector((0.0, 0.0, 1.0))

    for idx, p in enumerate(points):
        p = Vector(p)
        if idx == 0:
            tangent = (Vector(points[1]) - p).normalized()
        elif idx == n_pts - 1:
            tangent = (p - Vector(points[-2])).normalized()
        else:
            t1 = (p - Vector(points[idx - 1])).normalized()
            t2 = (Vector(points[idx + 1]) - p).normalized()
            tangent = (t1 + t2)
            tangent = tangent.normalized() if tangent.length > 1e-5 else t1

        if abs(tangent.dot(prev_up)) > 0.92:
            prev_up = Vector((1.0, 0.0, 0.0))
        side = tangent.cross(prev_up).normalized()
        up = side.cross(tangent).normalized()
        prev_up = up

        ring = []
        for s in range(segments):
            ang = 2.0 * math.pi * s / segments
            offset = (side * math.cos(ang) + up * math.sin(ang)) * radius
            ring.append(bm.verts.new(p + offset))
        rings.append(ring)

    faces = []
    for r in range(len(rings) - 1):
        for s in range(segments):
            sn = (s + 1) % segments
            faces.append(bm.faces.new((rings[r][s], rings[r + 1][s], rings[r + 1][sn], rings[r][sn])))

    # Cap ends
    faces.append(bm.faces.new(list(reversed(rings[0]))))
    faces.append(bm.faces.new(rings[-1]))

    bmesh.ops.recalc_face_normals(bm, faces=faces)
    set_face_mat(faces, mat_idx, smooth=smooth)
    assign_box_uvs(bm, uv_layer, faces, scale=uv_scale)
    return faces


def add_bar_sweep(bm, uv_layer, points, width_x, thick_z, mat_idx, bevel_w=0.002, uv_scale=4.0):
    """Sweep a rectangular metal flat-bar along a 2D/3D path in YZ plane (great for trigger guard!)."""
    prev_faces = set(bm.faces)
    rings = []
    n_pts = len(points)
    hx = width_x * 0.5
    ht = thick_z * 0.5

    for idx, p in enumerate(points):
        p = Vector(p)
        if idx == 0:
            t = (Vector(points[1]) - p).normalized()
        elif idx == n_pts - 1:
            t = (p - Vector(points[-2])).normalized()
        else:
            t1 = (p - Vector(points[idx - 1])).normalized()
            t2 = (Vector(points[idx + 1]) - p).normalized()
            t = (t1 + t2).normalized() if (t1 + t2).length > 1e-5 else t1
        # Normal perpendicular to tangent in YZ plane
        nrm = Vector((0.0, -t.z, t.y)).normalized()
        ring = [
            bm.verts.new(p + Vector((-hx, 0, 0)) - nrm * ht),
            bm.verts.new(p + Vector((+hx, 0, 0)) - nrm * ht),
            bm.verts.new(p + Vector((+hx, 0, 0)) + nrm * ht),
            bm.verts.new(p + Vector((-hx, 0, 0)) + nrm * ht),
        ]
        rings.append(ring)

    faces = []
    for r in range(len(rings) - 1):
        for s in range(4):
            sn = (s + 1) % 4
            faces.append(bm.faces.new((rings[r][s], rings[r + 1][s], rings[r + 1][sn], rings[r][sn])))
    faces.append(bm.faces.new(list(reversed(rings[0]))))
    faces.append(bm.faces.new(rings[-1]))

    bmesh.ops.recalc_face_normals(bm, faces=faces)

    if bevel_w > 0.0:
        long_edges = []
        for r in range(len(rings) - 1):
            for s in range(4):
                e = bm.edges.get((rings[r][s], rings[r + 1][s]))
                if e:
                    long_edges.append(e)
        bmesh.ops.bevel(bm, geom=long_edges, offset=bevel_w, segments=2, profile=0.5, affect="EDGES", clamp_overlap=True)

    faces = [f for f in bm.faces if f not in prev_faces]
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    set_face_mat(faces, mat_idx, smooth=True)
    assign_box_uvs(bm, uv_layer, faces, scale=uv_scale)
    return faces


def add_rivet(bm, uv_layer, pos, normal_axis, radius, height, mat_idx):
    """Add a rounded stylized bolt/rivet head facing +X, -X, +Y, -Y, or +Z."""
    rot_map = {
        "+X": (0.0, math.radians(90.0), 0.0),
        "-X": (0.0, math.radians(-90.0), 0.0),
        "+Y": (math.radians(-90.0), 0.0, 0.0),
        "-Y": (math.radians(90.0), 0.0, 0.0),
        "+Z": (0.0, 0.0, 0.0),
        "-Z": (math.radians(180.0), 0.0, 0.0),
    }
    return add_cylinder_axis(
        bm, uv_layer, pos, radius, radius * 0.78, height, 10, mat_idx,
        rot_euler=rot_map[normal_axis], bevel_cap=radius * 0.25, bevel_segs=1, uv_scale=8.0
    )


def add_bandage_wrap_ring(bm, uv_layer, center, rx, ry, band_height, tilt_x, tilt_y,
                          rot_z, mat_idx, segs=24, twist_y=0.0, squircle_p=2.0):
    """Sculpted slightly plump 3D cloth bandage ring wrapped around a grip (supports squircle for rectangular grips!)."""
    mat = (
        Matrix.Translation(center)
        @ Euler((tilt_x, tilt_y, rot_z), "XYZ").to_matrix().to_4x4()
    )
    prof = [
        (-band_height * 0.50, 0.95),
        (-band_height * 0.34, 1.04),
        (0.0, 1.07),
        (band_height * 0.34, 1.04),
        (band_height * 0.50, 0.95),
    ]
    inv_p = 2.0 / squircle_p
    rings = []
    for dz, r_mul in prof:
        ring = []
        for i in range(segs):
            ang = 2.0 * math.pi * i / segs
            ca, sa = math.cos(ang), math.sin(ang)
            sx_s = math.copysign(abs(ca) ** inv_p, ca)
            sy_s = math.copysign(abs(sa) ** inv_p, sa)
            wob = 1.0 + 0.025 * math.sin(ang * 2.0 + twist_y) + 0.015 * math.cos(ang * 3.0)
            x = sx_s * rx * r_mul * wob
            y = sy_s * ry * r_mul * wob
            z = dz + math.sin(ang + twist_y) * 0.0020
            ring.append(bm.verts.new(mat @ Vector((x, y, z))))
        rings.append(ring)

    faces = []
    for r in range(len(rings) - 1):
        for i in range(segs):
            j = (i + 1) % segs
            f = bm.faces.new((rings[r][i], rings[r][j], rings[r + 1][j], rings[r + 1][i]))
            faces.append(f)

    bmesh.ops.recalc_face_normals(bm, faces=faces)
    set_face_mat(faces, mat_idx, smooth=True)
    for r in range(len(rings) - 1):
        v0 = r / float(len(rings) - 1)
        v1 = (r + 1) / float(len(rings) - 1)
        for i in range(segs):
            f = faces[r * segs + i]
            u0 = i / float(segs) * 2.0
            u1 = (i + 1) / float(segs) * 2.0
            uvs = [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]
            for loop, uv in zip(f.loops, uvs):
                loop[uv_layer].uv = uv
    return faces


def finalize_object(name, bm, mat_list, pivot_world=(0.0, 0.0, 0.0), parent=None, col=None):
    """
    Create Blender object with its origin at `pivot_world`.
    All vertices in `bm` were authored in world space -> shifted by `-pivot_world`
    so the object sits at `location = pivot_world` with exact mechanical pivot!
    """
    piv = Vector(pivot_world)
    if piv.length_squared > 0.0:
        for v in bm.verts:
            v.co -= piv

    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()

    # Add clean white vertex color layer so Godot stylized_post_import never darkens it
    vcol = mesh.color_attributes.new(name="Color", type="BYTE_COLOR", domain="CORNER")
    for i in range(len(vcol.data)):
        vcol.data[i].color = (1.0, 1.0, 1.0, 1.0)

    for m in mat_list:
        mesh.materials.append(m)

    obj = bpy.data.objects.new(name, mesh)
    obj.location = piv
    if col is None:
        col = bpy.context.scene.collection
    col.objects.link(obj)
    if parent is not None:
        obj.parent = parent
    return obj


# ---------------------------------------------------------------------------
# Strategic Weapon Part Builders
# ---------------------------------------------------------------------------

def build_body_stock_rear(mats, root, col):
    """
    Static Rear Assembly:
    - Octagonal flared brushed-steel butt-bell with dark recessed interior
    - Chunky wooden rear stock cylinder
    - Heavy rusty iron wrap-around clamp strap + rivets
    - Lower reinforcement gunmetal rod
    - Side curved pressure pipe (+X) with manifold T-block & receiver flange
    - Pressure gauge circular housing + vintage dial face (needle is separate animated piece!)
    """
    mat_list = [
        mats["steel"],         # 0
        mats["wood"],          # 1
        mats["rust"],          # 2
        mats["gunmetal"],      # 3
        mats["chamber_dark"],  # 4
        mats["gauge_dial"],    # 5
        mats["brass"],         # 6
    ]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    # 1. Rear Octagonal Flared Butt-Bell (Y = -0.352 .. -0.282, centered at Z_BARREL)
    # Thick octagonal outer rim lip (Y = -0.352 .. -0.330)
    add_hollow_tube_y(
        bm, uv, (0.0, -0.341, Z_BARREL),
        r_out_b=0.068, r_out_f=0.067,
        r_in_b=0.052, r_in_f=0.048,
        length=0.022, segments=8,
        mat_out=0, mat_in=4,
        angle_offset=math.pi / 8.0, bevel_lip=0.0025, uv_scale=4.5, smooth=False
    )
    # Dark interior backing plate recessed inside rear bell
    add_cylinder_y(
        bm, uv, (0.0, -0.332, Z_BARREL), 0.050, 0.050, 0.008, 8, 4,
        bevel_cap=0.0, angle_offset=math.pi / 8.0, smooth=False
    )
    # Octagonal flared tapered bell cone (Y = -0.332 .. -0.280)
    add_cylinder_y(
        bm, uv, (0.0, -0.306, Z_BARREL),
        r_back=0.062, r_front=0.047, length=0.054, segments=8, mat_idx=0,
        bevel_cap=0.003, bevel_segs=2, angle_offset=math.pi / 8.0, uv_scale=4.5, smooth=False
    )
    # Small metallic collar ring transitioning bell -> wood stock
    add_cylinder_y(
        bm, uv, (0.0, -0.280, Z_BARREL),
        r_back=0.048, r_front=0.048, length=0.010, segments=16, mat_idx=3,
        bevel_cap=0.0018, bevel_segs=1, uv_scale=5.0, smooth=True
    )

    # 2. Chunky Wooden Rear Stock Cylinder (Y = -0.280 .. -0.132)
    add_cylinder_y(
        bm, uv, (0.0, -0.206, Z_BARREL),
        r_back=0.0435, r_front=0.0435, length=0.148, segments=24, mat_idx=1,
        bevel_cap=0.002, bevel_segs=1, uv_scale=3.8, smooth=True
    )
    # Wooden valve neck base boss on top of wood stock (holds Rot_Wheel_PressureValve)
    add_cylinder_axis(
        bm, uv, (0.0, -0.198, Z_BARREL + 0.044),
        r1=0.017, r2=0.014, depth=0.012, segments=16, mat_idx=3,
        bevel_cap=0.0015, uv_scale=6.0
    )

    # 3. Heavy Rusty Iron Rear Clamp Strap (Y = -0.270 .. -0.240)
    # Wraps around the wood stock AND extends down to clamp the lower rod + side pipe
    add_cylinder_y(
        bm, uv, (0.0, -0.255, Z_BARREL),
        r_back=0.0475, r_front=0.0475, length=0.025, segments=20, mat_idx=2,
        bevel_cap=0.0025, bevel_segs=2, uv_scale=4.5, smooth=True
    )
    # Chunky lower clamp leg wrapping down to the lower rod
    add_beveled_box(
        bm, uv, (0.0, -0.255, 0.016), (0.056, 0.028, 0.056), mat_idx=2,
        bevel_width=0.004, bevel_segs=2, uv_scale=4.5
    )
    # Side pipe clamp saddle on +X
    add_beveled_box(
        bm, uv, (0.046, -0.255, 0.032), (0.026, 0.028, 0.036), mat_idx=2,
        bevel_width=0.004, bevel_segs=2, uv_scale=4.5
    )
    # Decorative bolts on clamp strap
    add_rivet(bm, uv, (0.059, -0.255, 0.032), "+X", 0.0045, 0.004, 6)
    add_rivet(bm, uv, (-0.029, -0.255, 0.005), "-X", 0.0045, 0.004, 6)
    add_rivet(bm, uv, (0.029, -0.255, 0.005), "+X", 0.0045, 0.004, 6)

    # 4. Lower Reinforcement Gunmetal Rod (Y = -0.332 .. -0.128)
    lower_rod_pts = [
        (0.0, -0.334, -0.004),
        (0.0, -0.255, -0.002),
        (0.0, -0.125, -0.002),
    ]
    add_pipe_sweep(bm, uv, lower_rod_pts, radius=0.0095, segments=14, mat_idx=3, uv_scale=5.0)
    # Rear rod bracket collar
    add_cylinder_y(bm, uv, (0.0, -0.328, -0.004), 0.013, 0.013, 0.012, 12, 3, bevel_cap=0.0015)

    # 5. Side Curved Pressure Pipe (+X side, curves cleanly into recessed receiver port!)
    pipe_pts = [
        (0.032, -0.285, 0.034),
        (0.047, -0.274, 0.031),
        (0.050, -0.255, 0.030),
        (0.050, -0.174, 0.030),
        (0.050, -0.132, 0.030),
        (0.050, -0.114, 0.026),
        (0.048, -0.102, 0.016),
        (0.044, -0.096, 0.008),
        (0.025, -0.095, 0.008),
    ]
    add_pipe_sweep(bm, uv, pipe_pts, radius=0.0102, segments=16, mat_idx=0, uv_scale=5.0)

    # Flush recessed steel collar bushing where pipe enters side of receiver (+X = 0.048)
    add_hollow_tube_y(
        bm, uv, (0.049, -0.096, 0.008),
        r_out_b=0.014, r_out_f=0.014, r_in_b=0.010, r_in_f=0.010,
        length=0.006, segments=16, mat_out=3, mat_in=4, bevel_lip=0.001
    )
    # Clean cylindrical flange oriented along X flush on receiver side wall
    add_cylinder_axis(
        bm, uv, (0.049, -0.096, 0.008), 0.0155, 0.0135, 0.007, 16, 3,
        rot_euler=(0.0, math.radians(90.0), 0.0), bevel_cap=0.0018
    )

    # Pipe Manifold T-Block under the pressure gauge (+X, Y = -0.174, Z = 0.030)
    add_beveled_box(
        bm, uv, (0.050, -0.174, 0.030), (0.026, 0.030, 0.028), mat_idx=2,
        bevel_width=0.0035, bevel_segs=2, uv_scale=5.0
    )
    # Short vertical connector stem from manifold up to gauge bezel
    add_cylinder_axis(
        bm, uv, (0.054, -0.174, 0.048), 0.007, 0.007, 0.016, 12, 3, bevel_cap=0.001
    )

    # 6. Pressure Gauge Casing & Dial Face (+X side, centered at X=0.056, Y=-0.174, Z=0.066)
    gauge_center = (0.056, -0.174, 0.066)
    # Metallic bezel housing facing +X
    add_cylinder_axis(
        bm, uv, gauge_center, 0.0215, 0.0215, 0.015, 24, 0,
        rot_euler=(0.0, math.radians(90.0), 0.0), bevel_cap=0.0022, bevel_segs=2, uv_scale=6.0
    )
    # Slightly raised dark outer bezel lip ring around the dial face
    # Build dial disc facing +X at X = 0.0638
    dial_segs = 28
    dial_r = 0.0178
    dx = gauge_center[0] + 0.0078
    dy, dz = gauge_center[1], gauge_center[2]
    d_verts = []
    for i in range(dial_segs):
        ang = 2.0 * math.pi * i / dial_segs
        # Looking at +X face: +Y is RIGHT, +Z is UP
        vy = dy + math.cos(ang) * dial_r
        vz = dz + math.sin(ang) * dial_r
        d_verts.append(bm.verts.new((dx, vy, vz)))
    dial_face = bm.faces.new(d_verts)
    bmesh.ops.recalc_face_normals(bm, faces=[dial_face])
    # Ensure normal faces +X
    if dial_face.normal.x < 0:
        dial_face.normal_flip()
    dial_face.material_index = 5
    dial_face.smooth = False
    for loop in dial_face.loops:
        co = loop.vert.co
        u = 0.5 + (co.y - dy) / (2.0 * dial_r)
        v = 0.5 + (co.z - dz) / (2.0 * dial_r)
        loop[uv].uv = (u, v)

    # Subtle twin pipe detail on -X side for solid 3D symmetry (cleaner, lower-profile conduit)
    left_pipe_pts = [
        (-0.032, -0.285, 0.034),
        (-0.045, -0.272, 0.030),
        (-0.046, -0.135, 0.030),
        (-0.035, -0.118, 0.024),
    ]
    add_pipe_sweep(bm, uv, left_pipe_pts, radius=0.0085, segments=14, mat_idx=3, uv_scale=5.0)
    add_beveled_box(
        bm, uv, (-0.044, -0.255, 0.032), (0.022, 0.028, 0.034), mat_idx=2,
        bevel_width=0.0035, bevel_segs=2, uv_scale=4.5
    )

    return finalize_object("Body_Stock_Rear", bm, mat_list, pivot_world=(0.0, -0.200, Z_BARREL), parent=root, col=col)


def build_body_receiver_housing(mats, root, col):
    """
    Core Central Receiver Assembly:
    - Chunky olive-green armored housing (Y = -0.138 .. +0.074)
    - Real hollowed-out Top Feed Hopper Chamber (dark interior cavity + thick beveled walls!)
    - Front & rear reinforced steel/tan trim arches + metallic rivets
    - Fixed hinge knuckles along -X hopper lip (mating with Rot_Hinge_TopLid!)
    - Lower metallic trigger housing plate + hex bolts
    - Iconic angular bent-steel oversized Trigger Guard
    - Heavy rusty-iron Drum Cradle U-bracket framing the revolving drum
    """
    mat_list = [
        mats["olive"],         # 0
        mats["olive_dark"],    # 1
        mats["steel"],         # 2
        mats["gunmetal"],      # 3
        mats["rust"],          # 4
        mats["chamber_dark"],  # 5
        mats["brass"],         # 6
    ]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    # --- 1. Main Armored Receiver Walls (seamless full-height sides + REAL hollow top hopper!) ---
    # Sleek, faithful concept-art proportions: X in [-0.049, +0.049], Y in [-0.134, +0.070], Z in [-0.008, +0.110]
    # Hopper cavity: X in [-0.036, +0.036], Y in [-0.106, +0.046], Z in [+0.054, +0.112]

    # Inner lower floor core (tucked cleanly INSIDE the full-height side plates -> ZERO horizontal seam!)
    add_beveled_box(
        bm, uv, (0.0, -0.032, 0.025), (0.074, 0.200, 0.066), mat_idx=0,
        bevel_width=0.003, bevel_segs=2, uv_scale=3.8
    )
    # Full-height seamless Right armored side wall (+X = +0.035 .. +0.049)
    add_beveled_box(
        bm, uv, (0.042, -0.032, 0.051), (0.014, 0.204, 0.118), mat_idx=0,
        bevel_width=0.004, bevel_segs=2, uv_scale=3.8
    )
    # Full-height seamless Left armored side wall (-X = -0.049 .. -0.035)
    add_beveled_box(
        bm, uv, (-0.042, -0.032, 0.051), (0.014, 0.204, 0.118), mat_idx=0,
        bevel_width=0.004, bevel_segs=2, uv_scale=3.8
    )
    # Rear receiver bulkhead (behind hopper cavity: Y = -0.134 .. -0.104)
    add_beveled_box(
        bm, uv, (0.0, -0.119, 0.082), (0.094, 0.030, 0.056), mat_idx=0,
        bevel_width=0.004, bevel_segs=2, uv_scale=3.8
    )
    # Front receiver bulkhead (in front of hopper cavity: Y = +0.044 .. +0.070)
    add_beveled_box(
        bm, uv, (0.0, 0.057, 0.082), (0.094, 0.026, 0.056), mat_idx=0,
        bevel_width=0.004, bevel_segs=2, uv_scale=3.8
    )

    # Dark metallic inner hopper liner (floor + inner chamfer rim so open chamber looks deep & mechanical!)
    add_beveled_box(
        bm, uv, (0.0, -0.030, 0.059), (0.070, 0.146, 0.008), mat_idx=5,
        bevel_width=0.001, bevel_segs=1, uv_scale=4.5
    )
    add_beveled_box(bm, uv, (0.0345, -0.030, 0.084), (0.004, 0.148, 0.050), mat_idx=3, bevel_width=0.001, bevel_segs=1)
    add_beveled_box(bm, uv, (-0.0345, -0.030, 0.084), (0.004, 0.148, 0.050), mat_idx=3, bevel_width=0.001, bevel_segs=1)
    add_beveled_box(bm, uv, (0.0, -0.103, 0.084), (0.072, 0.004, 0.050), mat_idx=3, bevel_width=0.001, bevel_segs=1)
    add_beveled_box(bm, uv, (0.0, 0.043, 0.084), (0.072, 0.004, 0.050), mat_idx=3, bevel_width=0.001, bevel_segs=1)

    # Raised beveled steel trim lip bordering the top of the hopper opening
    add_beveled_box(bm, uv, (0.040, -0.030, 0.111), (0.011, 0.160, 0.007), mat_idx=2, bevel_width=0.002, bevel_segs=1)
    add_beveled_box(bm, uv, (-0.040, -0.030, 0.111), (0.011, 0.160, 0.007), mat_idx=2, bevel_width=0.002, bevel_segs=1)
    add_beveled_box(bm, uv, (0.0, -0.108, 0.111), (0.090, 0.011, 0.007), mat_idx=2, bevel_width=0.002, bevel_segs=1)
    add_beveled_box(bm, uv, (0.0, 0.048, 0.111), (0.090, 0.011, 0.007), mat_idx=2, bevel_width=0.002, bevel_segs=1)

    # --- 2. Reinforced Front & Rear Receiver End-Rib Collars (olive + weathered tan-rust trim!) ---
    # Rear rounded reinforcement arch (Y = -0.139 .. -0.118)
    add_beveled_box(
        bm, uv, (0.0, -0.129, 0.052), (0.106, 0.022, 0.120), mat_idx=0,
        bevel_width=0.008, bevel_segs=3, uv_scale=4.0
    )
    # Subtle rusty accent band on back edge of rear arch
    add_beveled_box(
        bm, uv, (0.0, -0.138, 0.052), (0.100, 0.007, 0.112), mat_idx=4,
        bevel_width=0.003, bevel_segs=2, uv_scale=4.5
    )
    # Front reinforcement arch (Y = +0.054 .. +0.075)
    add_beveled_box(
        bm, uv, (0.0, 0.064, 0.052), (0.106, 0.022, 0.120), mat_idx=0,
        bevel_width=0.008, bevel_segs=3, uv_scale=4.0
    )
    # Side metallic rivets on receiver arches & sides
    for sx in (1.0, -1.0):
        add_rivet(bm, uv, (sx * 0.053, -0.127, 0.052), "+X" if sx > 0 else "-X", 0.0042, 0.0032, 6)
        add_rivet(bm, uv, (sx * 0.053, 0.063, 0.052), "+X" if sx > 0 else "-X", 0.0042, 0.0032, 6)
        add_rivet(bm, uv, (sx * 0.0495, -0.068, 0.014), "+X" if sx > 0 else "-X", 0.0035, 0.0028, 6)

    # --- 3. Fixed Receiver Hinge Mount Knuckles along -X top rim (mate with Rot_Hinge_TopLid!) ---
    for hy in (-0.088, -0.062, 0.002, 0.028):
        add_cylinder_y(
            bm, uv, (-0.044, hy, 0.113), 0.0062, 0.0062, 0.011, 14, 3,
            bevel_cap=0.001, bevel_segs=1
        )
    add_cylinder_y(bm, uv, (-0.044, -0.030, 0.113), 0.0032, 0.0032, 0.132, 10, 2, bevel_cap=0.0005)

    # --- 4. Lower Receiver Trigger Housing & Bolts (Y = -0.134 .. -0.032, Z = -0.044 .. -0.004) ---
    add_beveled_box(
        bm, uv, (0.0, -0.085, -0.022), (0.076, 0.104, 0.044), mat_idx=3,
        bevel_width=0.004, bevel_segs=2, uv_scale=4.5
    )
    for sx in (1.0, -1.0):
        add_beveled_box(
            bm, uv, (sx * 0.038, -0.088, -0.024), (0.006, 0.088, 0.030), mat_idx=2,
            bevel_width=0.002, bevel_segs=1, uv_scale=5.0
        )
        add_rivet(bm, uv, (sx * 0.0415, -0.120, -0.018), "+X" if sx > 0 else "-X", 0.0045, 0.0035, 2)
        add_rivet(bm, uv, (sx * 0.0415, -0.054, -0.028), "+X" if sx > 0 else "-X", 0.0050, 0.0035, 2)

    # --- 5. Iconic Oversized Angular Bent-Steel Trigger Guard ---
    guard_pts = [
        (0.0, -0.038, -0.042),
        (0.0, -0.040, -0.086),
        (0.0, -0.048, -0.124),
        (0.0, -0.084, -0.158),
        (0.0, -0.134, -0.138),
    ]
    add_bar_sweep(bm, uv, guard_pts, width_x=0.020, thick_z=0.009, mat_idx=2, bevel_w=0.0022, uv_scale=5.0)

    # --- 6. Sculpted Rusty-Iron Drum Cradle Frame (hugs upper-rear shoulder, leaves front drum flange bold!) ---
    # Rear curved-feel cradle bulkhead behind drum (matches reference clean shoulder bracket!)
    add_beveled_box(
        bm, uv, (0.0, -0.038, -0.028), (0.098, 0.016, 0.096), mat_idx=4,
        bevel_width=0.0045, bevel_segs=2, uv_scale=4.2
    )
    # Upper brow overhang hood right over top of drum (tucked neatly under green receiver!)
    add_beveled_box(
        bm, uv, (0.0, 0.018, 0.023), (0.104, 0.120, 0.016), mat_idx=4,
        bevel_width=0.004, bevel_segs=2, uv_scale=4.2
    )
    # Compact inner front drum bearing boss (behind drum front face, doesn't block front drum rim!)
    add_cylinder_y(
        bm, uv, (0.0, 0.068, -0.036), 0.038, 0.038, 0.014, 20, 4, bevel_cap=0.002
    )
    # Central drum axle support pin
    add_cylinder_y(
        bm, uv, (0.0, 0.018, -0.042), 0.011, 0.011, 0.112, 14, 3, bevel_cap=0.001
    )

    return finalize_object("Body_Receiver_Housing", bm, mat_list, pivot_world=(0.0, -0.030, Z_BARREL), parent=root, col=col)


def build_body_grip_rear(mats, root, col):
    """
    Rear Wooden Pistol Grip with chunky 3D overlapping tan cloth bandage wraps
    and bottom brass rivets.
    """
    mat_list = [
        mats["wood"],       # 0
        mats["cloth_tan"],  # 1
        mats["brass"],      # 2
        mats["gunmetal"],   # 3
    ]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    # Angled wooden grip core (starts under receiver at Y=-0.106, Z=-0.038, angles back 28° to Y=-0.156, Z=-0.144)
    grip_center = Vector((0.0, -0.128, -0.092))
    grip_pitch = math.radians(-26.0)  # Top leans forward (+Y), bottom leans backward (-Y)
    add_beveled_box(
        bm, uv, grip_center, (0.038, 0.046, 0.126), mat_idx=0,
        bevel_width=0.0055, bevel_segs=2, rot_euler=(grip_pitch, 0.0, 0.0), uv_scale=4.5
    )
    # Slightly flared wooden grip heel cap
    heel_pos = grip_center + Euler((grip_pitch, 0.0, 0.0), "XYZ").to_matrix() @ Vector((0.0, 0.0, -0.056))
    add_beveled_box(
        bm, uv, heel_pos, (0.041, 0.050, 0.018), mat_idx=0,
        bevel_width=0.004, bevel_segs=2, rot_euler=(grip_pitch, 0.0, 0.0), uv_scale=4.5
    )

    # Rivets near bottom of wooden grip (just like reference!)
    for sx in (1.0, -1.0):
        riv_pos = grip_center + Euler((grip_pitch, 0.0, 0.0), "XYZ").to_matrix() @ Vector((sx * 0.0195, 0.004, -0.046))
        add_rivet(bm, uv, riv_pos, "+X" if sx > 0 else "-X", 0.0038, 0.003, 2)

    # Sculpted 3D overlapping tan cloth bandage strips (squircle profile hugs all 4 wooden grip corners cleanly!)
    grip_rot = Euler((grip_pitch, 0.0, 0.0), "XYZ").to_matrix()
    wrap_specs = [
        # (local_z, tilt_y_deg, band_h, rx, ry, twist)
        (0.022,  11.0, 0.019, 0.0235, 0.0278, 0.2),
        (0.006,  -8.5, 0.020, 0.0242, 0.0286, 1.4),
        (-0.009, 10.5, 0.020, 0.0245, 0.0288, 2.5),
        (-0.024, -7.5, 0.019, 0.0238, 0.0280, 3.8),
    ]
    for lz, ty_deg, bh, rx, ry, tw in wrap_specs:
        w_pos = grip_center + grip_rot @ Vector((0.0, 0.0, lz))
        add_bandage_wrap_ring(
            bm, uv, w_pos, rx, ry, bh,
            tilt_x=grip_pitch, tilt_y=math.radians(ty_deg), rot_z=0.0,
            mat_idx=1, segs=28, twist_y=tw, squircle_p=3.4
        )

    return finalize_object("Body_Grip_Rear", bm, mat_list, pivot_world=(0.0, -0.106, -0.040), parent=root, col=col)


def build_body_barrel_shroud(mats, root, col):
    """
    Front Barrel Shroud Assembly:
    - Stepped metallic-rusty rear transition ring
    - Olive-green cylindrical barrel shroud with custom distortion-free half-cylindrical UVs
      for the hand-painted Bunny + Carrot stencil decal (upright & facing forward on BOTH sides!)
    - Tied tan cloth bandage wrap + chunky side knot (hanging tails are separate Sway_Ribbon_BarrelTails!)
    - Heavy flared brushed-steel & rusty muzzle collar with recessed front bore
    - Bold stylized trapezoid iron front sight on top of collar
    - Chunky weathered wooden underbarrel rail plank with mounting bolts
    """
    mat_list = [
        mats["barrel_decal"],  # 0
        mats["steel"],         # 1
        mats["rust"],          # 2
        mats["wood"],          # 3
        mats["cloth_tan"],     # 4
        mats["gunmetal"],      # 5
        mats["chamber_dark"],  # 6
        mats["brass"],         # 7
    ]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    # 1. Stepped Transition Collar between Receiver & Barrel Shroud (Y = +0.073 .. +0.092)
    add_cylinder_y(
        bm, uv, (0.0, 0.083, Z_BARREL),
        r_back=0.065, r_front=0.062, length=0.020, segments=28, mat_idx=2,
        bevel_cap=0.0025, bevel_segs=2, uv_scale=4.2, smooth=True
    )

    # 2. Main Olive-Green Cylindrical Barrel Shroud with Bunny + Carrot Stencil (Y = +0.091 .. +0.228)
    # Build manually with clean top/bottom seam (theta = +-pi/2) so BOTH +X and -X halves
    # map symmetrically to u in [0, 1] (back->front), v in [0, 1] (bottom->top)!
    y_b = 0.091
    y_f = 0.228
    r_shroud = 0.061
    half_segs = 18  # 18 quads per side = 36 total circumference segments!

    for side_sign in (1.0, -1.0):
        # Rings from bottom (-pi/2) to top (+pi/2) along side_sign * X
        back_v = []
        front_v = []
        for i in range(half_segs + 1):
            frac = i / float(half_segs)
            theta = -0.5 * math.pi + frac * math.pi
            vx = side_sign * math.cos(theta) * r_shroud
            vz = Z_BARREL + math.sin(theta) * r_shroud
            back_v.append(bm.verts.new((vx, y_b, vz)))
            front_v.append(bm.verts.new((vx, y_f, vz)))

        shroud_faces = []
        for i in range(half_segs):
            v0 = i / float(half_segs)
            v1 = (i + 1) / float(half_segs)
            if side_sign > 0:
                f = bm.faces.new((back_v[i], front_v[i], front_v[i + 1], back_v[i + 1]))
                f_uvs = [(0.0, v0), (1.0, v0), (1.0, v1), (0.0, v1)]
            else:
                f = bm.faces.new((front_v[i], back_v[i], back_v[i + 1], front_v[i + 1]))
                f_uvs = [(1.0, v0), (0.0, v0), (0.0, v1), (1.0, v1)]
            f.material_index = 0
            f.smooth = True
            for loop, uv_co in zip(f.loops, f_uvs):
                loop[uv].uv = uv_co
            shroud_faces.append(f)

    # 3. Sculpted 3D Tied Tan Cloth Bandage Strap around middle of shroud (slimmer & crisper!)
    strap_y = 0.171
    strap_segs = 32
    strap_prof = [
        (-0.0092, 0.0615),
        (-0.0068, 0.0645),
        (0.0,     0.0652),
        (0.0068,  0.0645),
        (0.0092,  0.0615),
    ]
    s_rings = []
    for dy, rad in strap_prof:
        ring = []
        for i in range(strap_segs):
            ang = 2.0 * math.pi * i / strap_segs
            y_wob = math.sin(ang * 2.0) * 0.0018 + math.cos(ang) * 0.0012
            r_wob = rad + 0.0007 * math.sin(ang * 3.0)
            ring.append(bm.verts.new((math.cos(ang) * r_wob, strap_y + dy + y_wob, Z_BARREL + math.sin(ang) * r_wob)))
        s_rings.append(ring)

    s_faces = []
    for r in range(len(s_rings) - 1):
        v0 = r / float(len(s_rings) - 1)
        v1 = (r + 1) / float(len(s_rings) - 1)
        for i in range(strap_segs):
            j = (i + 1) % strap_segs
            f = bm.faces.new((s_rings[r][i], s_rings[r][j], s_rings[r + 1][j], s_rings[r + 1][i]))
            f.material_index = 4
            f.smooth = True
            u0, u1 = i / float(strap_segs) * 3.0, (i + 1) / float(strap_segs) * 3.0
            for loop, uvc in zip(f.loops, [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]):
                loop[uv].uv = uvc
            s_faces.append(f)
    bmesh.ops.recalc_face_normals(bm, faces=s_faces)

    # Subtle crisscrossing second cloth wrap on upper shroud
    s2_rings = []
    for dy, rad in [(-0.0065, 0.0620), (-0.0042, 0.0654), (0.0, 0.0660), (0.0042, 0.0654), (0.0065, 0.0620)]:
        ring = []
        for i in range(strap_segs):
            ang = 2.0 * math.pi * i / strap_segs
            y_off = math.sin(ang) * 0.0062
            ring.append(bm.verts.new((math.cos(ang) * rad, strap_y + dy + y_off, Z_BARREL + math.sin(ang) * rad)))
        s2_rings.append(ring)
    s2_faces = []
    for r in range(len(s2_rings) - 1):
        v0 = r / float(len(s2_rings) - 1)
        v1 = (r + 1) / float(len(s2_rings) - 1)
        for i in range(strap_segs):
            j = (i + 1) % strap_segs
            f = bm.faces.new((s2_rings[r][i], s2_rings[r][j], s2_rings[r + 1][j], s2_rings[r + 1][i]))
            f.material_index = 4
            f.smooth = True
            u0, u1 = i / float(strap_segs) * 3.0, (i + 1) / float(strap_segs) * 3.0
            for loop, uvc in zip(f.loops, [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]):
                loop[uv].uv = uvc
            s2_faces.append(f)
    bmesh.ops.recalc_face_normals(bm, faces=s2_faces)

    # Crisp 3D Side Cloth Tie Knot on +X (and tidy tuck on -X)
    add_beveled_box(
        bm, uv, (0.0655, strap_y, Z_BARREL + 0.002), (0.013, 0.016, 0.014), mat_idx=4,
        bevel_width=0.0045, bevel_segs=2, rot_euler=(0.0, 0.0, math.radians(6.0)), uv_scale=8.0
    )
    add_beveled_box(
        bm, uv, (-0.0645, strap_y, Z_BARREL + 0.002), (0.010, 0.014, 0.012), mat_idx=4,
        bevel_width=0.004, bevel_segs=2, uv_scale=8.0
    )

    # 4. Heavy Flared Brushed-Steel & Rusty Muzzle Collar (Y = +0.224 .. +0.282)
    # Tapers wider toward the front, hollow center so Slide_Barrel_Recoil slides smoothly inside!
    add_hollow_tube_y(
        bm, uv, (0.0, 0.253, Z_BARREL),
        r_out_b=0.063, r_out_f=0.072,
        r_in_b=0.039, r_in_f=0.039,
        length=0.058, segments=28,
        mat_out=1, mat_in=6,
        bevel_lip=0.0035, uv_scale=4.0, smooth=True
    )
    # Rear collar accent ring lip
    add_cylinder_y(
        bm, uv, (0.0, 0.226, Z_BARREL), 0.0645, 0.0645, 0.009, 28, 2,
        bevel_cap=0.002, bevel_segs=1, uv_scale=4.5, smooth=True
    )

    # 5. Chunky Stylized Iron Front Sight Fin on top of muzzle collar (Y = +0.236 .. +0.268)
    prev_sight = set(bm.faces)
    sight_v = [
        bm.verts.new((-0.011, 0.236, Z_BARREL + 0.062)),
        bm.verts.new(( 0.011, 0.236, Z_BARREL + 0.062)),
        bm.verts.new(( 0.011, 0.270, Z_BARREL + 0.068)),
        bm.verts.new((-0.011, 0.270, Z_BARREL + 0.068)),
        bm.verts.new((-0.007, 0.246, Z_BARREL + 0.095)),
        bm.verts.new(( 0.007, 0.246, Z_BARREL + 0.095)),
        bm.verts.new(( 0.007, 0.266, Z_BARREL + 0.098)),
        bm.verts.new((-0.007, 0.266, Z_BARREL + 0.098)),
    ]
    sight_faces_raw = [
        bm.faces.new((sight_v[0], sight_v[1], sight_v[5], sight_v[4])),
        bm.faces.new((sight_v[2], sight_v[3], sight_v[7], sight_v[6])),
        bm.faces.new((sight_v[1], sight_v[2], sight_v[6], sight_v[5])),
        bm.faces.new((sight_v[3], sight_v[0], sight_v[4], sight_v[7])),
        bm.faces.new((sight_v[4], sight_v[5], sight_v[6], sight_v[7])),
        bm.faces.new((sight_v[3], sight_v[2], sight_v[1], sight_v[0])),
    ]
    bmesh.ops.recalc_face_normals(bm, faces=sight_faces_raw)
    sight_edges = list({e for f in sight_faces_raw for e in f.edges})
    bmesh.ops.bevel(bm, geom=sight_edges, offset=0.0025, segments=2, profile=0.5, affect="EDGES", clamp_overlap=True)
    sight_all = [f for f in bm.faces if f not in prev_sight]
    set_face_mat(sight_all, 1, smooth=True)
    assign_box_uvs(bm, uv, sight_all, scale=5.0)

    # 6. Chunky Weathered Wooden Underbarrel Rail Plank (Y = +0.076 .. +0.230, Z = -0.032 .. -0.002)
    add_beveled_box(
        bm, uv, (0.0, 0.153, -0.017), (0.068, 0.156, 0.030), mat_idx=3,
        bevel_width=0.0045, bevel_segs=2, uv_scale=3.8
    )
    # Front rail steel bolts on +X and -X (distinct detail from reference!)
    for sx in (1.0, -1.0):
        add_rivet(bm, uv, (sx * 0.0345, 0.214, -0.014), "+X" if sx > 0 else "-X", 0.0048, 0.0035, 7)

    # Internal dark chamber backing inside front shroud so looking into barrel bore is dark
    add_cylinder_y(bm, uv, (0.0, 0.190, Z_BARREL), 0.042, 0.042, 0.010, 16, 6, bevel_cap=0.0)

    return finalize_object("Body_Barrel_Shroud", bm, mat_list, pivot_world=(0.0, 0.160, Z_BARREL), parent=root, col=col)


# ---------------------------------------------------------------------------
# Articulated Strategic Animated Pieces (Exact Mechanical Pivots!)
# ---------------------------------------------------------------------------

def build_anim_top_lid(mats, root, col):
    """
    STRATEGIC PIECE 1: Rot_Hinge_TopLid
    - Exact mechanical pivot on the -X hinge pin axis: (-0.044, -0.030, +0.113)
    - Sleek faithful proportion matching the concept art hopper lid!
    - Built cleanly CLOSED in local rest pose (rotation = 0,0,0).
    """
    mat_list = [
        mats["olive"],       # 0
        mats["olive_dark"],  # 1
        mats["steel"],       # 2
        mats["gunmetal"],    # 3
    ]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    # Outer lid plate spans X in [-0.044, +0.044] (width 0.088 -> crisp sleek height when open!), Y in [-0.112, +0.052]
    add_beveled_box(
        bm, uv, (0.0, -0.030, 0.122), (0.090, 0.164, 0.0085), mat_idx=0,
        bevel_width=0.0028, bevel_segs=2, uv_scale=4.0
    )
    # Recessed interior underside wall frame (4 raised perimeter rim lips facing DOWN toward hopper!)
    rim_z = 0.1145
    rim_h = 0.0075
    add_beveled_box(bm, uv, (0.0, -0.108, rim_z), (0.086, 0.009, rim_h), mat_idx=1, bevel_width=0.0015, bevel_segs=1)
    add_beveled_box(bm, uv, (0.0,  0.048, rim_z), (0.086, 0.009, rim_h), mat_idx=1, bevel_width=0.0015, bevel_segs=1)
    add_beveled_box(bm, uv, (-0.0385, -0.030, rim_z), (0.009, 0.156, rim_h), mat_idx=1, bevel_width=0.0015, bevel_segs=1)
    add_beveled_box(bm, uv, ( 0.0385, -0.030, rim_z), (0.009, 0.156, rim_h), mat_idx=1, bevel_width=0.0015, bevel_segs=1)
    # Recessed dark worn inner ceiling panel
    add_beveled_box(bm, uv, (0.0, -0.030, 0.1175), (0.072, 0.144, 0.003), mat_idx=1, bevel_width=0.0005, bevel_segs=1)

    # Iconic Centered Trapezoid Latch Tab sticking out along the +X lip!
    prev_tab = set(bm.faces)
    tab_v = [
        bm.verts.new((0.042, -0.054, 0.113)),
        bm.verts.new((0.042, -0.006, 0.113)),
        bm.verts.new((0.055, -0.015, 0.115)),
        bm.verts.new((0.055, -0.045, 0.115)),
        bm.verts.new((0.042, -0.054, 0.125)),
        bm.verts.new((0.042, -0.006, 0.125)),
        bm.verts.new((0.055, -0.015, 0.124)),
        bm.verts.new((0.055, -0.045, 0.124)),
    ]
    tab_f = [
        bm.faces.new((tab_v[0], tab_v[1], tab_v[5], tab_v[4])),
        bm.faces.new((tab_v[1], tab_v[2], tab_v[6], tab_v[5])),
        bm.faces.new((tab_v[2], tab_v[3], tab_v[7], tab_v[6])),
        bm.faces.new((tab_v[3], tab_v[0], tab_v[4], tab_v[7])),
        bm.faces.new((tab_v[4], tab_v[5], tab_v[6], tab_v[7])),
        bm.faces.new((tab_v[3], tab_v[2], tab_v[1], tab_v[0])),
    ]
    bmesh.ops.recalc_face_normals(bm, faces=tab_f)
    t_edges = list({e for f in tab_f for e in f.edges})
    bmesh.ops.bevel(bm, geom=t_edges, offset=0.002, segments=2, profile=0.5, affect="EDGES", clamp_overlap=True)
    tab_all = [f for f in bm.faces if f not in prev_tab]
    set_face_mat(tab_all, 0, smooth=True)
    assign_box_uvs(bm, uv, tab_all, scale=5.0)

    # Rotating Lid Hinge Knuckles matching receiver fixed knuckles
    for hy in (-0.075, 0.015):
        add_cylinder_y(
            bm, uv, (-0.044, hy, 0.113), 0.0064, 0.0064, 0.014, 14, 3,
            bevel_cap=0.001, bevel_segs=1
        )
        add_beveled_box(bm, uv, (-0.039, hy, 0.118), (0.013, 0.014, 0.008), mat_idx=3, bevel_width=0.0015, bevel_segs=1)

    return finalize_object("Rot_Hinge_TopLid", bm, mat_list, pivot_world=(-0.044, -0.030, 0.113), parent=root, col=col)


def build_anim_drum_magazine(mats, root, col):
    """
    STRATEGIC PIECE 2: Rot_Drum_Magazine
    - Exact mechanical pivot on drum rotational centerline: (0.0, +0.020, -0.042)
    - 10 bold fluted rotary chambers (36° step per shot -> 5 crisp slots visible on side silhouette!)
    """
    mat_list = [
        mats["steel"],         # 0
        mats["gunmetal"],      # 1
        mats["chamber_dark"],  # 2
        mats["olive"],         # 3
    ]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    cx, cy, cz = 0.0, 0.020, -0.042
    r_flange = 0.068
    r_rib_out = 0.0645
    r_core = 0.046
    drum_len = 0.098
    flange_t = 0.013
    n_chambers = 10

    # Rear & front chunky beveled brushed-steel end flanges (wide & bold!)
    add_cylinder_y(
        bm, uv, (cx, cy - drum_len * 0.5 + flange_t * 0.5, cz),
        r_flange, r_flange, flange_t, 32, 0, bevel_cap=0.003, bevel_segs=2, uv_scale=4.5
    )
    add_cylinder_y(
        bm, uv, (cx, cy + drum_len * 0.5 - flange_t * 0.5, cz),
        r_flange, r_flange, flange_t, 32, 0, bevel_cap=0.003, bevel_segs=2, uv_scale=4.5
    )

    # Dark inner drum core
    inner_len = drum_len - 2.0 * flange_t + 0.004
    add_cylinder_y(
        bm, uv, (cx, cy, cz),
        r_core, r_core, inner_len, 32, 2, bevel_cap=0.0, uv_scale=4.5
    )

    # 10 Crisp Sculpted Horizontal Fluted Ribs
    rib_len = inner_len
    for i in range(n_chambers):
        ang = (2.0 * math.pi * i / n_chambers) + (math.pi / n_chambers)
        ca, sa = math.cos(ang), math.sin(ang)
        rad_dir = Vector((ca, 0.0, sa))
        tan_dir = Vector((-sa, 0.0, ca))
        base_c = Vector((cx, cy, cz))

        w_out = 0.0082
        w_in = 0.0058
        y0, y1 = cy - rib_len * 0.5, cy + rib_len * 0.5

        p_b0 = base_c + rad_dir * (r_core - 0.002) - tan_dir * w_in
        p_b1 = base_c + rad_dir * (r_core - 0.002) + tan_dir * w_in
        p_t1 = base_c + rad_dir * r_rib_out + tan_dir * w_out
        p_t0 = base_c + rad_dir * r_rib_out - tan_dir * w_out

        rv = [
            bm.verts.new((p_b0.x, y0, p_b0.z)),
            bm.verts.new((p_b1.x, y0, p_b1.z)),
            bm.verts.new((p_t1.x, y0, p_t1.z)),
            bm.verts.new((p_t0.x, y0, p_t0.z)),
            bm.verts.new((p_b0.x, y1, p_b0.z)),
            bm.verts.new((p_b1.x, y1, p_b1.z)),
            bm.verts.new((p_t1.x, y1, p_t1.z)),
            bm.verts.new((p_t0.x, y1, p_t0.z)),
        ]
        prev_rib = set(bm.faces)
        rf = [
            bm.faces.new((rv[0], rv[1], rv[5], rv[4])),
            bm.faces.new((rv[1], rv[2], rv[6], rv[5])),
            bm.faces.new((rv[2], rv[3], rv[7], rv[6])),
            bm.faces.new((rv[3], rv[0], rv[4], rv[7])),
            bm.faces.new((rv[3], rv[2], rv[1], rv[0])),
            bm.faces.new((rv[4], rv[5], rv[6], rv[7])),
        ]
        crest_f = rf[2]
        bmesh.ops.recalc_face_normals(bm, faces=rf)
        outer_e = [bm.edges.get((rv[2], rv[6])), bm.edges.get((rv[3], rv[7]))]
        outer_e = [e for e in outer_e if e]
        bev_r = bmesh.ops.bevel(bm, geom=outer_e, offset=0.0022, segments=2, profile=0.5, affect="EDGES", clamp_overlap=True)
        r_all = [f for f in bm.faces if f not in prev_rib]
        set_face_mat(r_all, 1, smooth=True)
        if crest_f.is_valid:
            crest_f.material_index = 0
        for bf in bev_r.get("faces", []):
            if bf.is_valid:
                bf.material_index = 0
        assign_box_uvs(bm, uv, r_all, scale=5.0)

    add_cylinder_y(bm, uv, (cx, cy, cz), 0.017, 0.017, drum_len + 0.006, 16, 1, bevel_cap=0.002)

    return finalize_object("Rot_Drum_Magazine", bm, mat_list, pivot_world=(cx, cy, cz), parent=root, col=col)


def build_anim_barrel_recoil(mats, root, col):
    """
    STRATEGIC PIECE 3: Slide_Barrel_Recoil
    - Exact mechanical pivot at collar exit centerline: (0.0, +0.280, Z_BARREL)
    - Slides smoothly backward along Blender Y (Godot -Z) by up to -0.065m on fire!
    - Extends internally deep back to Y = +0.195 so recoil NEVER exposes an empty gap!
    - Real thick-walled hollow steel bore + beveled muzzle crown!
    """
    mat_list = [
        mats["steel"],         # 0 (weathered brushed rusty steel outer tube)
        mats["chamber_dark"],  # 1 (dark soot-lined inner bore)
    ]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    # Total tube length: Y = +0.195 .. +0.432 (length = 0.237m, extends 0.150m beyond front collar!)
    y_back = 0.195
    y_front = 0.432
    length = y_front - y_back
    cy = 0.5 * (y_back + y_front)

    add_hollow_tube_y(
        bm, uv, (0.0, cy, Z_BARREL),
        r_out_b=0.0365, r_out_f=0.0365,
        r_in_b=0.0265, r_in_f=0.0265,
        length=length, segments=32,
        mat_out=0, mat_in=1,
        bevel_lip=0.0032, uv_scale=4.2, smooth=True
    )
    # Dark inner breech plug at deep back of barrel so bore is solid & light-tight
    add_cylinder_y(bm, uv, (0.0, y_back + 0.006, Z_BARREL), 0.027, 0.027, 0.010, 20, 1, bevel_cap=0.0)

    return finalize_object("Slide_Barrel_Recoil", bm, mat_list, pivot_world=(0.0, 0.280, Z_BARREL), parent=root, col=col)


def build_anim_trigger(mats, root, col):
    """
    STRATEGIC PIECE 4: Rot_Lever_Trigger
    - Exact mechanical pivot on upper hinge pin inside lower receiver: (0.0, -0.075, -0.040)
    - Rotates cleanly around Blender X (0° -> +26° trigger pull)!
    """
    mat_list = [mats["steel"], mats["gunmetal"]]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    # Curved trigger blade dropping down from pivot (-0.075, -0.040)
    trig_pts = [
        (0.0, -0.075, -0.034),  # hidden upper pivot lug
        (0.0, -0.077, -0.052),
        (0.0, -0.076, -0.068),
        (0.0, -0.071, -0.081),
        (0.0, -0.064, -0.089),  # curved finger tip
    ]
    add_bar_sweep(bm, uv, trig_pts, width_x=0.010, thick_z=0.0075, mat_idx=0, bevel_w=0.0022, uv_scale=6.0)
    # Small pivot axle cylinder
    add_cylinder_axis(
        bm, uv, (0.0, -0.075, -0.040), 0.005, 0.005, 0.016, 12, 1,
        rot_euler=(0.0, math.radians(90.0), 0.0), bevel_cap=0.0005
    )

    return finalize_object("Rot_Lever_Trigger", bm, mat_list, pivot_world=(0.0, -0.075, -0.040), parent=root, col=col)


def build_anim_foregrip_pump(mats, root, col):
    """
    STRATEGIC PIECE 5: Slide_Pump_Foregrip
    - Exact mechanical pivot at rail slide interface: (0.0, +0.148, -0.032)
    - Slides smoothly along Blender Y (Godot -Z) for recoil absorption or pump-action animation,
      and anchors 2-hand FP IK!
    - Includes olive-green beveled rail collar, tilted carved wooden vertical grip,
      5 chunky dark-charcoal wrapped cloth bands, and beveled bottom pommel cap!
    """
    mat_list = [
        mats["olive"],       # 0 (olive-green mounting bracket)
        mats["wood"],        # 1 (carved wooden core & bottom pommel)
        mats["cloth_dark"],  # 2 (dark wrapped foregrip cloth tape)
        mats["gunmetal"],    # 3 (mount collar accent)
    ]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    # 1. Olive-Green Beveled Rail Mount Bracket (hugs underside of wooden rail!)
    add_beveled_box(
        bm, uv, (0.0, 0.148, -0.036), (0.074, 0.076, 0.020), mat_idx=0,
        bevel_width=0.004, bevel_segs=2, uv_scale=4.5
    )
    # Small mounting neck under bracket
    add_cylinder_axis(
        bm, uv, (0.0, 0.148, -0.050), 0.022, 0.025, 0.014, 16, 1,
        bevel_cap=0.002, uv_scale=5.0
    )

    # 2. Vertical Wooden Foregrip Core (angled subtly ~8° back just like concept art!)
    fg_pitch = math.radians(-8.0)
    fg_center = Vector((0.0, 0.141, -0.098))
    add_cylinder_axis(
        bm, uv, fg_center, 0.021, 0.019, 0.098, 18, 1,
        rot_euler=(fg_pitch, 0.0, 0.0), bevel_cap=0.003, bevel_segs=2, uv_scale=4.5
    )

    # 3. Chunky Weathered Wooden/Olive Pommel Cap at bottom of foregrip
    fg_rot = Euler((fg_pitch, 0.0, 0.0), "XYZ").to_matrix()
    pommel_pos = fg_center + fg_rot @ Vector((0.0, 0.0, -0.049))
    add_beveled_box(
        bm, uv, pommel_pos, (0.044, 0.046, 0.020), mat_idx=1,
        bevel_width=0.005, bevel_segs=2, rot_euler=(fg_pitch, 0.0, 0.0), uv_scale=4.8
    )

    # 4. 5 Sculpted 3D Dark Cloth Grip Wrap Bands (criss-crossed around foregrip!)
    wrap_specs = [
        ( 0.032,  10.0, 0.017, 0.0225, 0.0235, 0.3),
        ( 0.018,  -9.0, 0.018, 0.0232, 0.0242, 1.5),
        ( 0.003,  11.0, 0.018, 0.0235, 0.0245, 2.8),
        (-0.012, -10.0, 0.018, 0.0232, 0.0242, 4.1),
        (-0.026,   8.0, 0.017, 0.0226, 0.0236, 5.2),
    ]
    for lz, ty_deg, bh, rx, ry, tw in wrap_specs:
        w_pos = fg_center + fg_rot @ Vector((0.0, 0.0, lz))
        add_bandage_wrap_ring(
            bm, uv, w_pos, rx, ry, bh,
            tilt_x=fg_pitch, tilt_y=math.radians(ty_deg), rot_z=0.0,
            mat_idx=2, segs=20, twist_y=tw
        )

    return finalize_object("Slide_Pump_Foregrip", bm, mat_list, pivot_world=(0.0, 0.148, -0.032), parent=root, col=col)


def build_anim_gauge_needle(mats, root, col):
    """
    STRATEGIC PIECE 6: Rot_Needle_PressureGauge
    - Exact mechanical pivot on center of the +X pressure gauge dial: (+0.0652, -0.174, +0.066)
    - Rotates cleanly around Blender X (Godot X)!
    - Rest angle points straight UP-RIGHT (+40° toward the amber/red transition, like reference!).
    """
    mat_list = [mats["needle_red"], mats["gunmetal"]]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    px, py, pz = 0.0652, -0.174, 0.066

    # Center cap boss pin
    add_cylinder_axis(
        bm, uv, (px, py, pz), 0.0028, 0.0022, 0.0032, 12, 1,
        rot_euler=(0.0, math.radians(90.0), 0.0), bevel_cap=0.0005
    )

    # Tapered red pointer needle (pointing initially at +40° upper-right in YZ plane!)
    # Local 0° points straight up (+Z); tilt by -40° around X -> leans toward +Y (upper-right!)
    ang = math.radians(42.0)  # +Y, +Z upper-right direction
    dy, dz = math.sin(ang), math.cos(ang)
    ty, tz = -dz, dy  # perpendicular in YZ
    L_tip = 0.0145
    L_tail = 0.0040
    w_base = 0.0018
    w_tip = 0.0005
    x0, x1 = px - 0.0004, px + 0.0012

    pts_2d = [
        (py - dy * L_tail - ty * w_base * 0.7, pz - dz * L_tail - tz * w_base * 0.7),
        (py - dy * L_tail + ty * w_base * 0.7, pz - dz * L_tail + tz * w_base * 0.7),
        (py + dy * L_tip + ty * w_tip,         pz + dz * L_tip + tz * w_tip),
        (py + dy * L_tip - ty * w_tip,         pz + dz * L_tip - tz * w_tip),
    ]
    vb = [bm.verts.new((x0, p[0], p[1])) for p in pts_2d]
    vf = [bm.verts.new((x1, p[0], p[1])) for p in pts_2d]
    nf = [
        bm.faces.new(vf),
        bm.faces.new(list(reversed(vb))),
        bm.faces.new((vb[0], vb[1], vf[1], vf[0])),
        bm.faces.new((vb[1], vb[2], vf[2], vf[1])),
        bm.faces.new((vb[2], vb[3], vf[3], vf[2])),
        bm.faces.new((vb[3], vb[0], vf[0], vf[3])),
    ]
    bmesh.ops.recalc_face_normals(bm, faces=nf)
    set_face_mat(nf, 0, smooth=False)
    assign_box_uvs(bm, uv, nf, scale=20.0)

    return finalize_object("Rot_Needle_PressureGauge", bm, mat_list, pivot_world=(px, py, pz), parent=root, col=col)


def build_anim_valve_knob(mats, root, col):
    """
    STRATEGIC PIECE 7: Rot_Wheel_PressureValve
    - Exact mechanical pivot on vertical valve stem axis on top of wooden stock: (0.0, -0.198, +0.096)
    - Rotates cleanly around Blender Z (Godot Y) for venting / pressure-adjust animation!
    """
    mat_list = [mats["steel"], mats["gunmetal"]]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    vx, vy, vz = 0.0, -0.198, Z_BARREL + 0.046

    # Vertical stem neck
    add_cylinder_axis(bm, uv, (vx, vy, vz + 0.009), 0.0085, 0.0085, 0.018, 16, 1, bevel_cap=0.001)
    # Chunky flat-topped circular metal cap/knob (matches reference top valve!)
    add_cylinder_axis(bm, uv, (vx, vy, vz + 0.021), 0.0185, 0.0195, 0.010, 20, 0, bevel_cap=0.002, bevel_segs=2, uv_scale=6.0)
    # Subtle grip notches around cap rim (6 radial bumps so spinning is visibly readable!)
    for i in range(6):
        ang = 2.0 * math.pi * i / 6.0
        add_beveled_box(
            bm, uv,
            (vx + math.cos(ang) * 0.0185, vy + math.sin(ang) * 0.0185, vz + 0.021),
            (0.0045, 0.0045, 0.0085), mat_idx=1, bevel_width=0.001, bevel_segs=1,
            rot_euler=(0.0, 0.0, ang)
        )

    return finalize_object("Rot_Wheel_PressureValve", bm, mat_list, pivot_world=(vx, vy, vz), parent=root, col=col)


def build_anim_ribbon_tails(mats, root, col):
    """
    STRATEGIC PIECE 8: Sway_Ribbon_BarrelTails
    - Exact mechanical pivot right inside the +X side barrel knot: (+0.066, +0.168, +0.050)
    - Rotates smoothly around Blender X / Y for secondary cloth jiggle & recoil whip!
    - Features two sculpted thick cloth ribbon tails hanging down from the knot,
      including the iconic V-notched swallowtail ribbon tip from the concept art!
    """
    mat_list = [mats["cloth_tan"]]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    kx, ky, kz = 0.0655, 0.171, Z_BARREL

    def add_cloth_tail(path_pts, widths, thick=0.0036, swallowtail=False):
        """Build a 3D ribbon strip with smooth thickness and optional V-notch tip."""
        rings = []
        n = len(path_pts)
        for i, (pt, w) in enumerate(zip(path_pts, widths)):
            p = Vector(pt)
            hw = w * 0.5
            ht = thick * 0.5
            # Orientation: ribbon flat side faces +X (tangent along Z, width along Y)
            if swallowtail and i == n - 1:
                # 6-vertex ring with centered V-notch tucked slightly upward!
                p_prev = Vector(path_pts[-2])
                up_dir = (p_prev - p).normalized()
                notch_p = p + up_dir * (w * 0.55)
                ring = [
                    bm.verts.new(p + Vector((-ht, -hw, 0.0))),
                    bm.verts.new(notch_p + Vector((-ht, 0.0, 0.0))),
                    bm.verts.new(p + Vector((-ht,  hw, 0.0))),
                    bm.verts.new(p + Vector(( ht,  hw, 0.0))),
                    bm.verts.new(notch_p + Vector(( ht, 0.0, 0.0))),
                    bm.verts.new(p + Vector(( ht, -hw, 0.0))),
                ]
            else:
                ring = [
                    bm.verts.new(p + Vector((-ht, -hw, 0.0))),
                    bm.verts.new(p + Vector((-ht, 0.0, 0.0))),
                    bm.verts.new(p + Vector((-ht,  hw, 0.0))),
                    bm.verts.new(p + Vector(( ht,  hw, 0.0))),
                    bm.verts.new(p + Vector(( ht, 0.0, 0.0))),
                    bm.verts.new(p + Vector(( ht, -hw, 0.0))),
                ]
            rings.append(ring)

        faces = []
        for r in range(len(rings) - 1):
            v0 = r / float(len(rings) - 1)
            v1 = (r + 1) / float(len(rings) - 1)
            for s in range(6):
                sn = (s + 1) % 6
                f = bm.faces.new((rings[r][s], rings[r][sn], rings[r + 1][sn], rings[r + 1][s]))
                faces.append(f)
                u0, u1 = s / 6.0, (s + 1) / 6.0
                for loop, uvc in zip(f.loops, [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]):
                    loop[uv].uv = uvc
        # Cap ends
        faces.append(bm.faces.new(list(reversed(rings[0]))))
        faces.append(bm.faces.new(rings[-1]))
        bmesh.ops.recalc_face_normals(bm, faces=faces)
        set_face_mat(faces, 0, smooth=True)
        return faces

    # Main longer front-leaning ribbon tail with iconic swallowtail V-notch!
    tail1_pts = [
        (kx + 0.001, ky + 0.001, kz - 0.002),
        (kx + 0.004, ky + 0.004, kz - 0.022),
        (kx + 0.003, ky + 0.006, kz - 0.044),
        (kx - 0.002, ky + 0.007, kz - 0.066),
        (kx - 0.005, ky + 0.008, kz - 0.082),
    ]
    tail1_w = [0.013, 0.016, 0.018, 0.019, 0.018]
    add_cloth_tail(tail1_pts, tail1_w, thick=0.0040, swallowtail=True)

    # Secondary slightly shorter back-tucked ribbon tail!
    tail2_pts = [
        (kx - 0.001, ky - 0.002, kz - 0.003),
        (kx + 0.001, ky - 0.005, kz - 0.022),
        (kx - 0.002, ky - 0.007, kz - 0.044),
        (kx - 0.006, ky - 0.009, kz - 0.062),
    ]
    tail2_w = [0.011, 0.013, 0.014, 0.012]
    add_cloth_tail(tail2_pts, tail2_w, thick=0.0035, swallowtail=False)

    return finalize_object("Sway_Ribbon_BarrelTails", bm, mat_list, pivot_world=(kx, ky, kz), parent=root, col=col)


# ---------------------------------------------------------------------------
# Standardized Gameplay & IK Sockets (Project Delta Convention)
# ---------------------------------------------------------------------------

def add_sockets(root, col):
    sockets = {
        "Socket_Muzzle":      ((0.0, 0.435, Z_BARREL), (0.0, 0.0, 0.0)),
        "Socket_Hand_Right":  ((0.0, -0.128, -0.090),  (math.radians(-26.0), 0.0, 0.0)),
        "Socket_Hand_Left":   ((0.0, 0.141, -0.096),   (math.radians(-8.0), 0.0, 0.0)),
        "Socket_Hopper_Load": ((0.0, -0.030, 0.095),   (0.0, 0.0, 0.0)),
    }
    created = {}
    for name, (loc, rot) in sockets.items():
        emp = bpy.data.objects.new(name, None)
        emp.empty_display_type = "ARROWS"
        emp.empty_display_size = 0.035
        emp.location = loc
        emp.rotation_euler = rot
        col.objects.link(emp)
        emp.parent = root
        created[name] = emp
    return created


# ---------------------------------------------------------------------------
# Multi-Clip NLA Animations (Exported cleanly inside .blend & .glb!)
# ---------------------------------------------------------------------------

def build_animations(parts):
    """
    Create 4 multi-object NLA animation clips so both Blender & Godot AnimationPlayer
    get ready-to-play clips exercising every single strategic animated piece:
      - Idle_ReferenceOpen (concept-art open hatch pose with subtle pressure & ribbon idle)
      - Fire_Shot          (0.65s shot cycle: trigger pull, barrel recoil, drum +45° index, gauge spike, ribbon whip)
      - Reload_Cycle       (2.0s reload: lid opens 95°, valve vents, drum ratchets 3x, lid slams shut!)
      - Inspect_Mechanics  (showcases all 8 articulated joints in sequence)
    """
    anim_objs = [
        parts["lid"],
        parts["drum"],
        parts["barrel"],
        parts["trigger"],
        parts["foregrip"],
        parts["needle"],
        parts["valve"],
        parts["ribbon"],
    ]

    # Store rest transforms
    rest = {o.name: (o.location.copy(), o.rotation_euler.copy()) for o in anim_objs}

    def reset_all():
        for o in anim_objs:
            o.location = rest[o.name][0].copy()
            o.rotation_euler = rest[o.name][1].copy()

    def record_clip(clip_name, keyframes_by_obj):
        """
        keyframes_by_obj: dict[obj -> list[(frame, loc_delta, rot_euler_deg)]]
        Creates per-object Action and pushes onto a same-named NLA track so glTF merges them into one clip!
        """
        for obj in anim_objs:
            if obj.animation_data is None:
                obj.animation_data_create()
            act = bpy.data.actions.new(name=f"{clip_name}__{obj.name}")
            obj.animation_data.action = act
            base_loc, base_rot = rest[obj.name]
            frames = keyframes_by_obj.get(obj, [(1, (0, 0, 0), (0, 0, 0)), (20, (0, 0, 0), (0, 0, 0))])
            for fr, dloc, drot_deg in frames:
                obj.location = base_loc + Vector(dloc)
                obj.rotation_euler = Euler((
                    base_rot.x + math.radians(drot_deg[0]),
                    base_rot.y + math.radians(drot_deg[1]),
                    base_rot.z + math.radians(drot_deg[2]),
                ), "XYZ")
                obj.keyframe_insert(data_path="location", frame=fr)
                obj.keyframe_insert(data_path="rotation_euler", frame=fr)
            # Push to NLA track named identically to clip_name!
            track = obj.animation_data.nla_tracks.new()
            track.name = clip_name
            strip = track.strips.new(name=clip_name, start=1, action=act)
            strip.action_frame_start = frames[0][0]
            strip.action_frame_end = frames[-1][0]
            track.mute = True  # Muted by default so rest pose stays clean; glTF still exports all NLA tracks!
            obj.animation_data.action = None
        reset_all()

    lid = parts["lid"]
    drum = parts["drum"]
    barrel = parts["barrel"]
    trig = parts["trigger"]
    fg = parts["foregrip"]
    needle = parts["needle"]
    valve = parts["valve"]
    ribbon = parts["ribbon"]

    # 1. Fire_Shot (20 frames @ 30fps = 0.65s)
    record_clip("Fire_Shot", {
        trig: [
            (1,  (0, 0, 0), (0, 0, 0)),
            (3,  (0, 0, 0), (26, 0, 0)),
            (7,  (0, 0, 0), (22, 0, 0)),
            (14, (0, 0, 0), (0, 0, 0)),
            (20, (0, 0, 0), (0, 0, 0)),
        ],
        barrel: [
            (1,  (0, 0.0, 0),    (0, 0, 0)),
            (3,  (0, -0.052, 0), (0, 0, 0)),
            (6,  (0, -0.044, 0), (0, 0, 0)),
            (14, (0, 0.004, 0),  (0, 0, 0)),
            (20, (0, 0.0, 0),    (0, 0, 0)),
        ],
        drum: [
            (1,  (0, 0, 0), (0, 0, 0)),
            (5,  (0, 0, 0), (0, 0, 0)),
            (12, (0, 0, 0), (0, 39, 0)),
            (16, (0, 0, 0), (0, 36, 0)),
            (20, (0, 0, 0), (0, 36, 0)),
        ],
        fg: [
            (1,  (0, 0.0, 0),    (0, 0, 0)),
            (4,  (0, -0.014, 0), (0, 0, 0)),
            (11, (0, 0.003, 0),  (0, 0, 0)),
            (20, (0, 0.0, 0),    (0, 0, 0)),
        ],
        needle: [
            (1,  (0, 0, 0), (0, 0, 0)),
            (3,  (0, 0, 0), (75, 0, 0)),   # Pressure spike toward red!
            (8,  (0, 0, 0), (-95, 0, 0)),  # Pressure drop after launch!
            (16, (0, 0, 0), (-15, 0, 0)),
            (20, (0, 0, 0), (0, 0, 0)),
        ],
        ribbon: [
            (1,  (0, 0, 0), (0, 0, 0)),
            (4,  (0, 0, 0), (-34, 14, 0)),
            (9,  (0, 0, 0), (16, -6, 0)),
            (14, (0, 0, 0), (-7, 3, 0)),
            (20, (0, 0, 0), (0, 0, 0)),
        ],
        lid:   [(1, (0, 0, 0), (0, 0, 0)), (4, (0, 0, 0), (0, -3, 0)), (8, (0, 0, 0), (0, 0, 0)), (20, (0, 0, 0), (0, 0, 0))],
        valve: [(1, (0, 0, 0), (0, 0, 0)), (20, (0, 0, 0), (0, 0, 0))],
    })

    # 2. Reload_Cycle (60 frames @ 30fps = 2.0s)
    record_clip("Reload_Cycle", {
        lid: [
            (1,  (0, 0, 0), (0, 0, 0)),
            (10, (0, 0, 0), (0, -99, 0)),  # Swings wide open!
            (14, (0, 0, 0), (0, -95, 0)),  # Settles at reference open angle
            (44, (0, 0, 0), (0, -95, 0)),
            (53, (0, 0, 0), (0, 0, 0)),    # Slams closed!
            (60, (0, 0, 0), (0, 0, 0)),
        ],
        valve: [
            (1,  (0, 0, 0), (0, 0, 0)),
            (12, (0, 0, 0), (0, 0, 180)),
            (46, (0, 0, 0), (0, 0, 180)),
            (56, (0, 0, 0), (0, 0, 0)),
            (60, (0, 0, 0), (0, 0, 0)),
        ],
        needle: [
            (1,  (0, 0, 0), (0, 0, 0)),
            (12, (0, 0, 0), (-150, 0, 0)),  # Vented to zero pressure
            (46, (0, 0, 0), (-150, 0, 0)),
            (58, (0, 0, 0), (10, 0, 0)),    # Re-pressurized!
            (60, (0, 0, 0), (0, 0, 0)),
        ],
        drum: [
            (1,  (0, 0, 0), (0, 0, 0)),
            (16, (0, 0, 0), (0, 0, 0)),
            (22, (0, 0, 0), (0, 36, 0)),
            (28, (0, 0, 0), (0, 36, 0)),
            (34, (0, 0, 0), (0, 72, 0)),
            (40, (0, 0, 0), (0, 108, 0)),
            (60, (0, 0, 0), (0, 108, 0)),
        ],
        fg: [
            (1,  (0, 0, 0),      (0, 0, 0)),
            (48, (0, 0, 0),      (0, 0, 0)),
            (52, (0, -0.032, 0), (0, 0, 0)),  # Crisp pump rack after lid shuts!
            (58, (0, 0, 0),      (0, 0, 0)),
            (60, (0, 0, 0),      (0, 0, 0)),
        ],
        ribbon: [
            (1,  (0, 0, 0), (0, 0, 0)),
            (11, (0, 0, 0), (12, 8, 0)),
            (22, (0, 0, 0), (-6, 4, 0)),
            (53, (0, 0, 0), (-22, 10, 0)),
            (57, (0, 0, 0), (10, -4, 0)),
            (60, (0, 0, 0), (0, 0, 0)),
        ],
        barrel: [(1, (0, 0, 0), (0, 0, 0)), (60, (0, 0, 0), (0, 0, 0))],
        trig:   [(1, (0, 0, 0), (0, 0, 0)), (60, (0, 0, 0), (0, 0, 0))],
    })

    # 3. Idle_ReferenceOpen (30 frames @ 30fps, iconic concept-art open-hatch showcase)
    record_clip("Idle_ReferenceOpen", {
        lid:    [(1, (0, 0, 0), (0, -94, 0)), (30, (0, 0, 0), (0, -94, 0))],
        needle: [(1, (0, 0, 0), (0, 0, 0)), (15, (0, 0, 0), (8, 0, 0)), (30, (0, 0, 0), (0, 0, 0))],
        ribbon: [(1, (0, 0, 0), (0, 0, 0)), (15, (0, 0, 0), (-6, 4, 0)), (30, (0, 0, 0), (0, 0, 0))],
        drum:   [(1, (0, 0, 0), (0, 0, 0)), (30, (0, 0, 0), (0, 0, 0))],
        barrel: [(1, (0, 0, 0), (0, 0, 0)), (30, (0, 0, 0), (0, 0, 0))],
        trig:   [(1, (0, 0, 0), (0, 0, 0)), (30, (0, 0, 0), (0, 0, 0))],
        fg:     [(1, (0, 0, 0), (0, 0, 0)), (30, (0, 0, 0), (0, 0, 0))],
        valve:  [(1, (0, 0, 0), (0, 0, 0)), (30, (0, 0, 0), (0, 0, 0))],
    })

    reset_all()


# ---------------------------------------------------------------------------
# Studio Lighting & Verification Renders
# ---------------------------------------------------------------------------

def setup_studio_render_env():
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.eevee.taa_render_samples = 48
    scene.render.resolution_x = 1280
    scene.render.resolution_y = 720
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Punchy"
    scene.view_settings.exposure = 0.25

    # Dark charcoal vignette studio backdrop matching reference presentation!
    world = bpy.data.worlds.new("StudioWorld")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.048, 0.050, 0.056, 1.0)
    bg.inputs["Strength"].default_value = 0.65

    studio_col = bpy.data.collections.new("Studio_Rig")
    scene.collection.children.link(studio_col)

    def add_area(name, loc, target, energy, size, color):
        ld = bpy.data.lights.new(name, type="AREA")
        ld.energy = energy
        ld.size = size
        ld.color = color
        lo = bpy.data.objects.new(name, ld)
        lo.location = loc
        direction = Vector(target) - Vector(loc)
        lo.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        studio_col.objects.link(lo)
        return lo

    # Warm key light from upper-right-front, cool rim light from back-top, soft fill from lower-front!
    add_area("Key_Light",  (1.15,  0.45,  0.95), (0.0, 0.04, 0.02), 65.0, 0.85, (1.0, 0.94, 0.86))
    add_area("Fill_Light", (0.90, -0.75, -0.30), (0.0, 0.04, 0.02), 20.0, 1.10, (0.72, 0.82, 1.0))
    add_area("Rim_Light",  (-0.85, -0.35, 0.85), (0.0, 0.04, 0.02), 45.0, 0.70, (0.88, 0.94, 1.0))
    add_area("Side_Left",  (-1.10,  0.40, 0.45), (0.0, 0.04, 0.02), 28.0, 0.90, (0.96, 0.92, 0.86))

    cam_data = bpy.data.cameras.new("StudioCam")
    cam_obj = bpy.data.objects.new("StudioCam", cam_data)
    studio_col.objects.link(cam_obj)
    scene.camera = cam_obj
    return studio_col, cam_obj


def render_view(cam_obj, loc, target, filepath, ortho=False, ortho_scale=0.92, lens=55.0):
    cam_obj.location = Vector(loc)
    direction = Vector(target) - Vector(loc)
    cam_obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    if ortho:
        cam_obj.data.type = "ORTHO"
        cam_obj.data.ortho_scale = ortho_scale
    else:
        cam_obj.data.type = "PERSP"
        cam_obj.data.lens = lens
    bpy.context.scene.render.filepath = filepath
    bpy.ops.render.render(write_still=True)


def render_verification_suite(parts, studio_col, cam_obj):
    # Save rest transforms
    saved = {k: (o.location.copy(), o.rotation_euler.copy()) for k, o in parts.items()}

    def restore():
        for k, (l, r) in saved.items():
            parts[k].location = l.copy()
            parts[k].rotation_euler = r.copy()

    # 1. Exact Right Side View - LID OPEN 94° (1:1 comparison with reference concept art!)
    restore()
    parts["lid"].rotation_euler.y = math.radians(-94.0)
    render_view(cam_obj, (1.55, 0.04, 0.03), (0.0, 0.04, 0.03),
                os.path.join(RENDER_DIR, "render_01_side_open_ref.png"), ortho=True, ortho_scale=0.92)

    # 2. Exact Right Side View - LID CLOSED 0° (game rest pose!)
    restore()
    render_view(cam_obj, (1.55, 0.04, 0.01), (0.0, 0.04, 0.01),
                os.path.join(RENDER_DIR, "render_02_side_closed.png"), ortho=True, ortho_scale=0.92)

    # 3. Hero 3/4 Front-Right Perspective (generous framing showing entire weapon cleanly!)
    restore()
    parts["lid"].rotation_euler.y = math.radians(-94.0)
    render_view(cam_obj, (0.94, 0.78, 0.42), (0.0, 0.04, 0.03),
                os.path.join(RENDER_DIR, "render_03_persp_front_34.png"), ortho=False, lens=50.0)

    # 4. Hero 3/4 Rear-Left Perspective (shows octagonal bell, hinges, left-side bunny decal, rear grip!)
    restore()
    parts["lid"].rotation_euler.y = math.radians(-94.0)
    render_view(cam_obj, (-0.98, -0.70, 0.40), (0.0, 0.03, 0.03),
                os.path.join(RENDER_DIR, "render_04_persp_back_34.png"), ortho=False, lens=50.0)

    # 5. Exploded Strategic Parts View (full kit cleanly framed with all 12 pieces separated!)
    restore()
    parts["stock"].location.y -= 0.085
    parts["valve"].location.y -= 0.085
    parts["valve"].location.z += 0.052
    parts["needle"].location.y -= 0.085
    parts["needle"].location.x += 0.038
    parts["lid"].location.z += 0.072
    parts["lid"].rotation_euler.y = math.radians(-50.0)
    parts["grip"].location.z -= 0.065
    parts["grip"].location.y -= 0.025
    parts["trigger"].location.z -= 0.038
    parts["trigger"].rotation_euler.x = math.radians(22.0)
    parts["drum"].location.z -= 0.088
    parts["drum"].location.x += 0.042
    parts["drum"].rotation_euler.y = math.radians(18.0)
    parts["shroud"].location.y += 0.075
    parts["ribbon"].location.y += 0.075
    parts["ribbon"].location.x += 0.052
    parts["foregrip"].location.y += 0.075
    parts["foregrip"].location.z -= 0.070
    parts["barrel"].location.y += 0.155
    render_view(cam_obj, (1.48, 0.56, 0.46), (0.0, 0.07, 0.01),
                os.path.join(RENDER_DIR, "render_05_exploded_parts.png"), ortho=False, lens=45.0)

    restore()


# ---------------------------------------------------------------------------
# Main Pipeline
# ---------------------------------------------------------------------------

def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = 30

    weapon_col = bpy.data.collections.new("CarrotLauncher_Weapon")
    scene.collection.children.link(weapon_col)

    mats = build_materials()

    # Master Root Empty (matches Godot/Project Delta origin at (0,0,0))
    root = bpy.data.objects.new("CarrotLauncher_Root", None)
    root.empty_display_type = "PLAIN_AXES"
    root.empty_display_size = 0.08
    weapon_col.objects.link(root)

    # Build all 12 strategic pieces (4 modular static bodies + 8 articulated animation parts)
    parts = {
        "receiver": build_body_receiver_housing(mats, root, weapon_col),
        "stock":    build_body_stock_rear(mats, root, weapon_col),
        "shroud":   build_body_barrel_shroud(mats, root, weapon_col),
        "grip":     build_body_grip_rear(mats, root, weapon_col),
        "lid":      build_anim_top_lid(mats, root, weapon_col),
        "drum":     build_anim_drum_magazine(mats, root, weapon_col),
        "barrel":   build_anim_barrel_recoil(mats, root, weapon_col),
        "trigger":  build_anim_trigger(mats, root, weapon_col),
        "foregrip": build_anim_foregrip_pump(mats, root, weapon_col),
        "needle":   build_anim_gauge_needle(mats, root, weapon_col),
        "valve":    build_anim_valve_knob(mats, root, weapon_col),
        "ribbon":   build_anim_ribbon_tails(mats, root, weapon_col),
    }

    # Build standardized gameplay/IK sockets
    sockets = add_sockets(root, weapon_col)

    # Build ready-to-play multi-object NLA animation clips
    build_animations(parts)

    # Pack textures into .blend so the Blender file is 100% self-contained
    bpy.ops.file.pack_all()

    # Save clean weapon-only .glb (no studio lights/camera inside game asset!)
    bpy.ops.object.select_all(action="DESELECT")
    root.select_set(True)
    for o in list(parts.values()) + list(sockets.values()):
        o.select_set(True)

    bpy.ops.export_scene.gltf(
        filepath=GLB_OUT,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=False,  # Preserve clean mechanical pivots & local transforms!
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
        export_animations=True,
        export_animation_mode="NLA_TRACKS",
        export_optimize_animation_size=False,
    )
    print(f"Exported GLB: {GLB_OUT}")

    # Save clean editable .blend file (before adding temporary studio render rig, or keep studio in hidden collection!)
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    print(f"Saved BLEND: {BLEND_OUT}")

    # Print summary of triangle counts & pivots
    total_tris = 0
    print("\n--- STRATEGIC WEAPON PARTS SUMMARY ---")
    for k, o in parts.items():
        tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
        total_tris += tris
        piv = tuple(round(v, 4) for v in o.location)
        print(f"  {o.name:28s} | tris={tris:5d} | pivot={piv}")
    print(f"TOTAL TRIANGLES: {total_tris}\n")

    # Setup studio lights & camera and render multi-angle verification images
    studio_col, cam_obj = setup_studio_render_env()
    render_verification_suite(parts, studio_col, cam_obj)
    print("Finished rendering verification suite to:", RENDER_DIR)


if __name__ == "__main__":
    main()
