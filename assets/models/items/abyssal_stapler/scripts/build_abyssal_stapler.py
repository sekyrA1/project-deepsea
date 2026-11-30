"""
Blender 5.1 CLI Procedural Builder for the Stylized Abyssal Stapler Weapon.
Builds the complete industrial pneumatic staple gun in 13 strategic animation-ready
modular pieces (including 2 real compressing 3D helical coil springs, meshing ratchet gear,
sliding bolt piston, recoiling slotted muzzle nozzle, and a full parent-child sliding
staple magazine tray with brass latch, staple strip, follower pusher, and mag spring),
4 standardized gameplay/IK sockets, and 3 NLA animation clips (Fire_Shot, Reload_Cycle,
Inspect_Mechanics).

Coordinate system (Blender space -> glTF/Godot export_yup=True):
  Blender +X -> Godot +X (Right)
  Blender +Y -> Godot -Z (Forward / Muzzle)
  Blender +Z -> Godot +Y (Up)
"""
import math
import os
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

BASE_DIR = r"d:\Project Delta\assets\models\items\abyssal_stapler"
TEX_DIR = os.path.join(BASE_DIR, "textures")
BLEND_OUT = os.path.join(BASE_DIR, "abyssal_stapler.blend")
GLB_OUT = os.path.join(BASE_DIR, "abyssal_stapler.glb")
RENDER_DIR = r"C:\Users\th\.gemini\antigravity\brain\c73e9350-7bd6-4d20-969d-0259e0eb752d\scratch\renders_stapler"
os.makedirs(RENDER_DIR, exist_ok=True)

Z_BORE = 0.048


# ---------------------------------------------------------------------------
# Material Utilities
# ---------------------------------------------------------------------------

def load_img(filename, colorspace="sRGB"):
    path = os.path.join(TEX_DIR, filename)
    img = bpy.data.images.load(path, check_existing=True)
    img.colorspace_settings.name = colorspace
    return img


def build_pbr_material(name, albedo_file, rough_file=None, metal_file=None, bump_file=None,
                       metallic_val=0.0, roughness_val=0.55, bump_strength=0.14,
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
        bump.inputs["Distance"].default_value = 0.003
        nt.links.new(tex_bmp.outputs["Color"], bump.inputs["Height"])
        nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def build_solid_material(name, color, metallic=0.3, roughness=0.45):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    return mat


def build_materials():
    mats = {}
    mats["slate"] = build_pbr_material(
        "Mat_SlateArmor",
        "tex_slate_armor_albedo.png", "tex_slate_armor_rough.png",
        "tex_slate_armor_metal.png", "tex_slate_armor_bump.png",
        bump_strength=0.14, uv_scale=(3.2, 3.2, 1.0),
    )
    mats["shroud_hero"] = build_pbr_material(
        "Mat_ShroudHeroSide",
        "tex_shroud_side_albedo.png", "tex_shroud_side_rough.png",
        "tex_shroud_side_metal.png", "tex_shroud_side_bump.png",
        bump_strength=0.12, uv_scale=(1.0, 1.0, 1.0),
    )
    mats["steel"] = build_pbr_material(
        "Mat_RawMachinedSteel",
        "tex_raw_steel_albedo.png", "tex_raw_steel_rough.png",
        "tex_raw_steel_metal.png", "tex_raw_steel_bump.png",
        bump_strength=0.14, uv_scale=(3.5, 3.5, 1.0),
    )
    mats["dark_steel"] = build_pbr_material(
        "Mat_DarkOiledSteel",
        "tex_dark_steel_albedo.png", "tex_dark_steel_rough.png",
        "tex_dark_steel_metal.png", "tex_dark_steel_bump.png",
        bump_strength=0.15, uv_scale=(3.8, 3.8, 1.0),
    )
    mats["red_metal"] = build_pbr_material(
        "Mat_RedAnodizedMetal",
        "tex_red_metal_albedo.png", "tex_red_metal_rough.png",
        "tex_red_metal_metal.png", "tex_red_metal_bump.png",
        bump_strength=0.14, uv_scale=(3.0, 3.0, 1.0),
    )
    mats["brass_latch"] = build_pbr_material(
        "Mat_OchreBrassLatch",
        "tex_brass_hazard_albedo.png", "tex_brass_hazard_rough.png",
        "tex_brass_hazard_metal.png", "tex_brass_hazard_bump.png",
        bump_strength=0.15, uv_scale=(3.0, 3.0, 1.0),
    )
    mats["rubber"] = build_pbr_material(
        "Mat_DarkRubberTape",
        "tex_rubber_tape_albedo.png", "tex_rubber_tape_rough.png",
        None, "tex_rubber_tape_bump.png",
        metallic_val=0.04, bump_strength=0.16, uv_scale=(2.2, 2.2, 1.0),
    )
    mats["cavity"] = build_solid_material(
        "Mat_DarkCavity", (0.04, 0.044, 0.050, 1.0), metallic=0.45, roughness=0.78
    )
    mats["staple_chrome"] = build_pbr_material(
        "Mat_StapleSteel",
        "tex_dark_steel_albedo.png", "tex_dark_steel_rough.png",
        "tex_dark_steel_metal.png", "tex_dark_steel_bump.png",
        bump_strength=0.10, uv_scale=(4.0, 4.0, 1.0), base_tint=(1.18, 1.18, 1.16, 1.0),
    )
    return mats


# ---------------------------------------------------------------------------
# BMesh Geometry & UV Helpers
# ---------------------------------------------------------------------------

def assign_box_uvs(bm, uv_layer, faces, scale=6.0):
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


def add_beveled_box(bm, uv_layer, center, size, mat_idx, bevel_width=0.0025,
                    bevel_segs=2, rot_euler=(0.0, 0.0, 0.0), uv_scale=6.0, smooth=True):
    prev_faces = set(bm.faces)
    sx, sy, sz = size
    mat = Matrix.Translation(center) @ Euler(rot_euler, "XYZ").to_matrix().to_4x4() @ Matrix.Diagonal((sx, sy, sz, 1.0))
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    edges = list({e for v in ret["verts"] for e in v.link_edges})
    if bevel_width > 0.0:
        bmesh.ops.bevel(
            bm, geom=edges, offset=bevel_width, segments=bevel_segs,
            profile=0.5, affect="EDGES", clamp_overlap=True
        )
    faces = [f for f in bm.faces if f not in prev_faces]
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    set_face_mat(faces, mat_idx, smooth=smooth)
    assign_box_uvs(bm, uv_layer, faces, scale=uv_scale)
    return faces


def add_extruded_yz_polygon(bm, uv_layer, yz_pts, x_min, x_max, mat_idx,
                            bevel_w=0.0022, bevel_segs=2, uv_scale=6.0, smooth=True):
    """
    Extrude a clean 2D polygon defined in (Y, Z) along X from x_min to x_max,
    with optional crisp edge bevels! Ideal for angular hard-surface armor plates!
    """
    prev_faces = set(bm.faces)
    v_left = [bm.verts.new((x_min, p[0], p[1])) for p in yz_pts]
    v_right = [bm.verts.new((x_max, p[0], p[1])) for p in yz_pts]
    n = len(yz_pts)

    faces = []
    faces.append(bm.faces.new(list(reversed(v_left))))
    faces.append(bm.faces.new(v_right))
    for i in range(n):
        j = (i + 1) % n
        faces.append(bm.faces.new((v_left[i], v_left[j], v_right[j], v_right[i])))

    bmesh.ops.recalc_face_normals(bm, faces=faces)
    if bevel_w > 0.0:
        all_edges = list({e for f in faces for e in f.edges})
        bmesh.ops.bevel(
            bm, geom=all_edges, offset=bevel_w, segments=bevel_segs,
            profile=0.5, affect="EDGES", clamp_overlap=True
        )
    out_faces = [f for f in bm.faces if f not in prev_faces]
    bmesh.ops.recalc_face_normals(bm, faces=out_faces)
    set_face_mat(out_faces, mat_idx, smooth=smooth)
    assign_box_uvs(bm, uv_layer, out_faces, scale=uv_scale)
    return out_faces


def add_cylinder_y(bm, uv_layer, center, r_back, r_front, length, segments, mat_idx,
                   bevel_cap=0.0018, bevel_segs=2, cap_ends=True, uv_scale=6.0, smooth=True):
    prev_faces = set(bm.faces)
    mat = Matrix.Translation(center) @ Matrix.Rotation(math.radians(-90.0), 4, "X")
    ret = bmesh.ops.create_cone(
        bm, cap_ends=cap_ends, cap_tris=False, segments=segments,
        radius1=r_back, radius2=r_front, depth=length, matrix=mat
    )
    if bevel_cap > 0.0 and cap_ends:
        cap_edges = list({
            e for v in ret["verts"] for e in v.link_edges
            if len(e.link_faces) == 2 and abs(e.link_faces[0].normal.dot(e.link_faces[1].normal)) < 0.72
        })
        if cap_edges:
            bmesh.ops.bevel(
                bm, geom=cap_edges, offset=bevel_cap, segments=bevel_segs,
                profile=0.5, affect="EDGES", clamp_overlap=True
            )
    faces = [f for f in bm.faces if f not in prev_faces]
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    set_face_mat(faces, mat_idx, smooth=smooth)
    assign_box_uvs(bm, uv_layer, faces, scale=uv_scale)
    return faces


def add_cylinder_axis(bm, uv_layer, center, r1, r2, depth, segments, mat_idx,
                      rot_euler=(0.0, 0.0, 0.0), bevel_cap=0.0015, bevel_segs=2,
                      cap_ends=True, uv_scale=6.0, smooth=True):
    prev_faces = set(bm.faces)
    mat = Matrix.Translation(center) @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
    ret = bmesh.ops.create_cone(
        bm, cap_ends=cap_ends, cap_tris=False, segments=segments,
        radius1=r1, radius2=r2, depth=depth, matrix=mat
    )
    if bevel_cap > 0.0 and cap_ends:
        cap_edges = list({
            e for v in ret["verts"] for e in v.link_edges
            if len(e.link_faces) == 2 and abs(e.link_faces[0].normal.dot(e.link_faces[1].normal)) < 0.72
        })
        if cap_edges:
            bmesh.ops.bevel(
                bm, geom=cap_edges, offset=bevel_cap, segments=bevel_segs,
                profile=0.5, affect="EDGES", clamp_overlap=True
            )
    faces = [f for f in bm.faces if f not in prev_faces]
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    set_face_mat(faces, mat_idx, smooth=smooth)
    assign_box_uvs(bm, uv_layer, faces, scale=uv_scale)
    return faces


def add_slotted_screw(bm, uv_layer, pos, side="+X", radius=0.0052, depth=0.0032,
                      mat_head=0, mat_slot=1, slot_angle_deg=35.0):
    """Chunky stylized industrial flat-head slotted screw (iconically visible across the reference!)."""
    sx = 1.0 if side == "+X" else -1.0
    rot_y = math.radians(90.0) if sx > 0 else math.radians(-90.0)
    add_cylinder_axis(
        bm, uv_layer, pos, radius, radius * 0.88, depth, 16, mat_head,
        rot_euler=(0.0, rot_y, 0.0), bevel_cap=radius * 0.22, bevel_segs=1, uv_scale=12.0
    )
    # Dark proud/inset screw slot line across face
    slot_pos = Vector(pos) + Vector((sx * (depth * 0.45), 0.0, 0.0))
    add_beveled_box(
        bm, uv_layer, slot_pos, (0.0014, radius * 1.55, radius * 0.28), mat_idx=mat_slot,
        bevel_width=0.0002, bevel_segs=1, rot_euler=(math.radians(slot_angle_deg), 0.0, 0.0), uv_scale=12.0
    )


def add_pipe_sweep(bm, uv_layer, points, radius, segments, mat_idx, uv_scale=6.0, smooth=True):
    """Sweep a circular tube along a smooth 3D polyline."""
    prev_faces = set(bm.faces)
    rings = []
    n_pts = len(points)
    prev_up = Vector((1.0, 0.0, 0.0))

    for idx, p in enumerate(points):
        p = Vector(p)
        if idx == 0:
            tangent = (Vector(points[1]) - p).normalized()
        elif idx == n_pts - 1:
            tangent = (p - Vector(points[-2])).normalized()
        else:
            t1 = (p - Vector(points[idx - 1])).normalized()
            t2 = (Vector(points[idx + 1]) - p).normalized()
            tangent = (t1 + t2).normalized() if (t1 + t2).length > 1e-5 else t1

        if abs(tangent.dot(prev_up)) > 0.92:
            prev_up = Vector((0.0, 0.0, 1.0))
        side = tangent.cross(prev_up).normalized()
        up = side.cross(tangent).normalized()
        prev_up = up

        ring = []
        for s in range(segments):
            ang = 2.0 * math.pi * s / segments
            offset = (side * math.cos(ang) + up * math.sin(ang)) * radius
            ring.append(bm.verts.new(p + offset))
        rings.append(ring)

    for r in range(len(rings) - 1):
        for s in range(segments):
            sn = (s + 1) % segments
            bm.faces.new((rings[r][s], rings[r + 1][s], rings[r + 1][sn], rings[r][sn]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])

    faces = [f for f in bm.faces if f not in prev_faces]
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    set_face_mat(faces, mat_idx, smooth=smooth)
    assign_box_uvs(bm, uv_layer, faces, scale=uv_scale)
    return faces


def add_bar_sweep(bm, uv_layer, points, width_x, thick_z, mat_idx, bevel_w=0.0018, uv_scale=6.0):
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
        nrm = Vector((0.0, -t.z, t.y)).normalized()
        ring = [
            bm.verts.new(p + Vector((-hx, 0, 0)) - nrm * ht),
            bm.verts.new(p + Vector((+hx, 0, 0)) - nrm * ht),
            bm.verts.new(p + Vector((+hx, 0, 0)) + nrm * ht),
            bm.verts.new(p + Vector((-hx, 0, 0)) + nrm * ht),
        ]
        rings.append(ring)

    for r in range(len(rings) - 1):
        for s in range(4):
            sn = (s + 1) % 4
            bm.faces.new((rings[r][s], rings[r + 1][s], rings[r + 1][sn], rings[r][sn]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])

    faces = [f for f in bm.faces if f not in prev_faces]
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


def add_helical_spring_y(bm, uv_layer, start_pt, length, coils, helix_r, wire_r,
                         steps_per_coil=14, wire_segs=10, mat_idx=0):
    """
    Build a REAL 3D helical coil spring along +Y starting at `start_pt`!
    Because its local origin sits at `start_pt`, scaling `scale.y` compresses/extends
    the coils realistically with zero floating ends!
    """
    sx, sy, sz = start_pt
    total_steps = int(coils * steps_per_coil)
    pts = []
    for i in range(total_steps + 1):
        t = i / float(total_steps)
        ang = 2.0 * math.pi * coils * t
        # Slightly flatten end coils so spring seats cleanly against flat housings
        y = sy + t * length
        x = sx + math.cos(ang) * helix_r
        z = sz + math.sin(ang) * helix_r
        pts.append((x, y, z))
    return add_pipe_sweep(bm, uv_layer, pts, radius=wire_r, segments=wire_segs, mat_idx=mat_idx, uv_scale=10.0)


def add_bandage_wrap_ring(bm, uv_layer, center, rx, ry, band_height, tilt_x, tilt_y,
                          rot_z, mat_idx, segs=26, twist_y=0.0, squircle_p=3.2):
    """Sculpted 3D overlapping dark tape/cloth wrap hugging rectangular grip cleanly."""
    mat = Matrix.Translation(center) @ Euler((tilt_x, tilt_y, rot_z), "XYZ").to_matrix().to_4x4()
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
            wob = 1.0 + 0.022 * math.sin(ang * 2.0 + twist_y) + 0.014 * math.cos(ang * 3.0)
            x = sx_s * rx * r_mul * wob
            y = sy_s * ry * r_mul * wob
            z = dz + math.sin(ang + twist_y) * 0.0014
            ring.append(bm.verts.new(mat @ Vector((x, y, z))))
        rings.append(ring)

    faces = []
    for r in range(len(rings) - 1):
        for i in range(segs):
            j = (i + 1) % segs
            faces.append(bm.faces.new((rings[r][i], rings[r][j], rings[r + 1][j], rings[r + 1][i])))
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    set_face_mat(faces, mat_idx, smooth=True)
    for r in range(len(rings) - 1):
        v0 = r / float(len(rings) - 1)
        v1 = (r + 1) / float(len(rings) - 1)
        for i in range(segs):
            f = faces[r * segs + i]
            u0, u1 = i / float(segs) * 2.0, (i + 1) / float(segs) * 2.0
            for loop, uvc in zip(f.loops, [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]):
                loop[uv_layer].uv = uvc
    return faces


def finalize_object(name, bm, mat_list, pivot_world=(0.0, 0.0, 0.0), parent=None, col=None, parent_world_pos=(0.0, 0.0, 0.0)):
    """
    Create Blender object with its exact mechanical pivot at `pivot_world`.
    Handles both root-parented and nested child-parented objects cleanly!
    """
    piv = Vector(pivot_world)
    if piv.length_squared > 0.0:
        for v in bm.verts:
            v.co -= piv

    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()

    vcol = mesh.color_attributes.new(name="Color", type="BYTE_COLOR", domain="CORNER")
    for i in range(len(vcol.data)):
        vcol.data[i].color = (1.0, 1.0, 1.0, 1.0)

    for m in mat_list:
        mesh.materials.append(m)

    obj = bpy.data.objects.new(name, mesh)
    if col is None:
        col = bpy.context.scene.collection
    col.objects.link(obj)

    if parent is not None:
        obj.parent = parent
        obj.location = piv - Vector(parent_world_pos)
    else:
        obj.location = piv
    return obj


# ---------------------------------------------------------------------------
# Strategic Weapon Part Builders (13 Modular Pieces!)
# ---------------------------------------------------------------------------

def build_body_upper_receiver(mats, root, col):
    """
    Static Armored Upper Chassis:
    - Rear brushed-steel end-cap block & crimson pneumatic hose inlet fitting
    - Open upper spring action window (top bridge rail, lower shelf, central steel guide rod)
    - Iconic diagonal brushed-steel shoulder saddle wrapping over middle junction
    - Heavy dark slate-blue armored main shroud with custom hero side UVs (yellow caution mark + scratches!),
      recessed horizontal lower rail slit, front vertical vents, and steel screws
    - Top notched tactical Picatinny rail (12 teeth)
    - Heavy stepped front muzzle anvil block with protruding lower stapler nose tooth
    """
    mat_list = [
        mats["slate"],       # 0
        mats["shroud_hero"], # 1
        mats["steel"],       # 2
        mats["dark_steel"],  # 3
        mats["red_metal"],   # 4
        mats["cavity"],      # 5
    ]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    # 1. Rear Brushed-Steel End Block (Y = -0.146 .. -0.100, Z = +0.022 .. +0.078)
    rear_poly = [
        (-0.146, 0.022),
        (-0.100, 0.022),
        (-0.100, 0.080),
        (-0.134, 0.080),
        (-0.146, 0.068),
    ]
    add_extruded_yz_polygon(bm, uv, rear_poly, -0.028, 0.028, mat_idx=2, bevel_w=0.0025, uv_scale=6.0)
    # Recessed decorative corner cheek plate on rear block
    add_beveled_box(bm, uv, (0.0, -0.123, 0.050), (0.060, 0.036, 0.034), mat_idx=2, bevel_width=0.002, uv_scale=6.0)

    # Rear Crimson Pneumatic Inlet Fitting (Y = -0.164 .. -0.144, Z = Z_BORE)
    add_cylinder_y(bm, uv, (0.0, -0.148, Z_BORE), 0.0155, 0.0155, 0.008, 20, 2, bevel_cap=0.0015)
    add_cylinder_y(bm, uv, (0.0, -0.157, Z_BORE), 0.0115, 0.0120, 0.014, 20, 4, bevel_cap=0.0015)

    # 2. Open Recoil Spring Action Window Frame (Y = -0.102 .. -0.008)
    # Thick top bridge spine above the exposed coil spring
    add_beveled_box(bm, uv, (0.0, -0.055, 0.074), (0.052, 0.098, 0.014), mat_idx=2, bevel_width=0.0022, uv_scale=6.0)
    # Lower horizontal track shelf below the exposed spring
    add_beveled_box(bm, uv, (0.0, -0.058, 0.024), (0.050, 0.092, 0.009), mat_idx=2, bevel_width=0.0018, uv_scale=6.0)
    # Dark inner vertical divider core (thin central web so window looks deeply mechanical from side!)
    add_beveled_box(bm, uv, (0.0, -0.056, 0.048), (0.012, 0.092, 0.042), mat_idx=5, bevel_width=0.001, bevel_segs=1)
    # Central steel recoil guide rod running right through the helical spring!
    add_cylinder_y(bm, uv, (0.0, -0.052, Z_BORE), 0.0055, 0.0055, 0.100, 14, 3, bevel_cap=0.0005)
    # Small steel mounting lug + slotted screw right below rear of spring window (exact reference detail!)
    add_beveled_box(bm, uv, (0.0, -0.054, 0.015), (0.054, 0.020, 0.014), mat_idx=2, bevel_width=0.0018)
    for side in ("+X", "-X"):
        sx = 0.028 if side == "+X" else -0.028
        add_slotted_screw(bm, uv, (sx, -0.054, 0.015), side=side, radius=0.0044, depth=0.0026, mat_head=2, mat_slot=5, slot_angle_deg=-30)

    # 3. Iconic Diagonal Brushed-Steel Shoulder Saddle (Y = -0.022 .. +0.046, Z = +0.026 .. +0.088)
    # Features dramatic diagonal front slope cutting across the slate-blue shroud!
    saddle_poly = [
        (-0.020, 0.032),
        ( 0.008, 0.032),
        ( 0.042, 0.082),
        ( 0.042, 0.088),
        (-0.008, 0.088),
        (-0.020, 0.072),
    ]
    add_extruded_yz_polygon(bm, uv, saddle_poly, -0.033, 0.033, mat_idx=2, bevel_w=0.0028, bevel_segs=2, uv_scale=6.0)

    # 4. Main Dark Slate-Blue Armored Upper Shroud (Y = -0.026 .. +0.156, Z = +0.000 .. +0.082)
    # Lower-rear step hugging around the exposed ratchet gear!
    shroud_core_poly = [
        (-0.028, -0.002),
        ( 0.018, -0.002),
        ( 0.022,  0.006),
        ( 0.154,  0.006),
        ( 0.154,  0.080),
        ( 0.036,  0.080),
        ( 0.008,  0.036),
        (-0.028,  0.036),
    ]
    add_extruded_yz_polygon(bm, uv, shroud_core_poly, -0.029, 0.029, mat_idx=0, bevel_w=0.0024, bevel_segs=2, uv_scale=5.5)

    # Hero Side Armor Plates (+X and -X) mapped cleanly 0..1 to `tex_shroud_side_albedo.png`
    # (displays diagonal battle scratches, rust bloom, and worn yellow hazard stripe!)
    # Shape: Y from +0.010 (diagonal rear edge) to +0.148 (front), Z from +0.006 to +0.078
    plate_yz = [
        (0.010, 0.035),
        (0.038, 0.078),
        (0.148, 0.078),
        (0.148, 0.007),
        (0.016, 0.007),
        (0.016, 0.022),
        (0.010, 0.022),
    ]
    for sx in (1.0, -1.0):
        x_in = sx * 0.0275
        x_out = sx * 0.0320
        xa, xb = (x_in, x_out) if sx > 0 else (x_out, x_in)
        p_faces = add_extruded_yz_polygon(bm, uv, plate_yz, xa, xb, mat_idx=0, bevel_w=0.0018, bevel_segs=2, uv_scale=5.5)
        # Re-map the outer flat face (+X or -X) directly to hero shroud texture!
        for f in p_faces:
            if (sx > 0 and f.normal.x > 0.85) or (sx < 0 and f.normal.x < -0.85):
                f.material_index = 1
                for loop in f.loops:
                    co = loop.vert.co
                    u_co = (co.y - 0.010) / (0.148 - 0.010)
                    v_co = (co.z - 0.007) / (0.078 - 0.007)
                    loop[uv].uv = (max(0.0, min(1.0, u_co)), max(0.0, min(1.0, v_co)))

        # Dark recessed horizontal rail groove along bottom of blue shroud (Y=+0.020..+0.118, Z=+0.015)
        add_beveled_box(bm, uv, (sx * 0.0315, 0.068, 0.015), (0.003, 0.096, 0.0045), mat_idx=5, bevel_width=0.0005, bevel_segs=1)
        # Recessed vertical front vent slot near muzzle block (Y=+0.138, Z=+0.044)
        add_beveled_box(bm, uv, (sx * 0.0318, 0.138, 0.046), (0.003, 0.006, 0.046), mat_idx=5, bevel_width=0.0006, bevel_segs=1)
        # Crisp small side bolts on shroud & diagonal saddle
        add_slotted_screw(bm, uv, (sx * 0.0325, 0.020, 0.033), side="+X" if sx > 0 else "-X", radius=0.0032, depth=0.0022, mat_head=2, mat_slot=5, slot_angle_deg=15)
        add_slotted_screw(bm, uv, (sx * 0.0332, -0.012, 0.040), side="+X" if sx > 0 else "-X", radius=0.0032, depth=0.0022, mat_head=2, mat_slot=5, slot_angle_deg=-40)

    # 5. Top Tactical Picatinny Rail (Y = +0.012 .. +0.156, Z = +0.080 .. +0.096)
    # Main continuous rail spine
    add_beveled_box(bm, uv, (0.0, 0.082, 0.086), (0.034, 0.140, 0.010), mat_idx=2, bevel_width=0.0018, uv_scale=7.0)
    # Angled front nose ramp cap on Picatinny rail + side rivet!
    ramp_poly = [
        (0.146, 0.080),
        (0.160, 0.080),
        (0.152, 0.096),
        (0.140, 0.096),
    ]
    add_extruded_yz_polygon(bm, uv, ramp_poly, -0.018, 0.018, mat_idx=2, bevel_w=0.0015, bevel_segs=1, uv_scale=7.0)
    for sx in (1.0, -1.0):
        add_slotted_screw(bm, uv, (sx * 0.0185, 0.146, 0.086), side="+X" if sx > 0 else "-X", radius=0.0028, depth=0.0018, mat_head=2, mat_slot=5)
    # 12 Crisp Notched Picatinny Rail Teeth across top!
    for i in range(12):
        ty = 0.016 + i * 0.0112
        add_beveled_box(bm, uv, (0.0, ty, 0.0945), (0.036, 0.0062, 0.0065), mat_idx=2, bevel_width=0.0009, bevel_segs=1, uv_scale=8.0)

    # 6. Heavy Front Muzzle Collar Block & Protruding Lower Stapler Anvil Tooth (Y = +0.148 .. +0.178)
    # Thick stepped slate-blue muzzle armor block
    add_beveled_box(bm, uv, (0.0, 0.163, 0.044), (0.068, 0.026, 0.084), mat_idx=0, bevel_width=0.0032, bevel_segs=2, uv_scale=5.5)
    # Brushed steel front collar accent lip
    add_beveled_box(bm, uv, (0.0, 0.174, 0.046), (0.062, 0.008, 0.072), mat_idx=2, bevel_width=0.002, bevel_segs=1, uv_scale=6.0)
    # Recessed dark circular muzzle socket housing around Slide_Muzzle_Nozzle
    add_cylinder_y(bm, uv, (0.0, 0.175, Z_BORE), 0.0235, 0.0235, 0.012, 24, 5, bevel_cap=0.001)
    # Iconic sharp angled steel stapler anvil nose tooth under front muzzle block!
    anvil_poly = [
        (0.152, -0.014),
        (0.168, -0.014),
        (0.172,  0.004),
        (0.146,  0.004),
    ]
    add_extruded_yz_polygon(bm, uv, anvil_poly, -0.022, 0.022, mat_idx=2, bevel_w=0.0018, bevel_segs=1, uv_scale=7.0)

    # Internal dark roof ceiling above staple magazine bay (connects upper receiver to mag slide rails!)
    add_beveled_box(bm, uv, (0.0, 0.066, 0.001), (0.048, 0.168, 0.010), mat_idx=3, bevel_width=0.0012, bevel_segs=1)

    return finalize_object("Body_Upper_Receiver", bm, mat_list, pivot_world=(0.0, 0.020, Z_BORE), parent=root, col=col)


def build_body_grip_frame(mats, root, col):
    """
    Static Rear Lower Chassis & Ergonomic Pistol Grip:
    - Cast brushed-steel upper grip saddle & rectangular inner trigger guard
    - Heavy angular steel full-hand knuckle guard sweeping below grip into front lower frame
    - Angled pistol grip steel frame + recessed dark rubber side panels + slotted screws
    - 4 sculpted 3D overlapping dark grip tape wraps hugging all 4 grip corners cleanly!
    """
    mat_list = [
        mats["steel"],      # 0
        mats["rubber"],     # 1
        mats["dark_steel"], # 2
        mats["cavity"],     # 3
    ]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    # 1. Upper Grip Saddle Frame (Y = -0.142 .. -0.024, Z = -0.004 .. +0.024)
    saddle_yz = [
        (-0.142,  0.012),
        (-0.122, -0.004),
        (-0.024, -0.004),
        (-0.024,  0.024),
        (-0.142,  0.024),
    ]
    add_extruded_yz_polygon(bm, uv, saddle_yz, -0.023, 0.023, mat_idx=0, bevel_w=0.0022, bevel_segs=2, uv_scale=6.5)

    # 2. Angled Steel Pistol Grip Spine & Core (23° rearward rake!)
    grip_pitch = math.radians(-23.0)
    grip_center = Vector((0.0, -0.114, -0.050))
    # Outer brushed-steel grip frame edges (front/back steel border visible around rubber panel!)
    add_beveled_box(
        bm, uv, grip_center, (0.036, 0.044, 0.104), mat_idx=0,
        bevel_width=0.0038, bevel_segs=2, rot_euler=(grip_pitch, 0.0, 0.0), uv_scale=6.5
    )
    # Recessed dark matte rubber ergonomic side grip panels (slightly wider in X, inset in Y)
    add_beveled_box(
        bm, uv, grip_center + Vector((0.0, 0.001, 0.004)), (0.040, 0.030, 0.088), mat_idx=1,
        bevel_width=0.0032, bevel_segs=2, rot_euler=(grip_pitch, 0.0, 0.0), uv_scale=5.5
    )
    # Bottom grip ferrule where rear hose connects
    heel_pos = grip_center + Euler((grip_pitch, 0.0, 0.0), "XYZ").to_matrix() @ Vector((0.0, -0.010, -0.052))
    add_cylinder_axis(
        bm, uv, heel_pos, 0.011, 0.010, 0.014, 16, 2,
        rot_euler=(math.radians(52.0), 0.0, 0.0), bevel_cap=0.0015
    )
    # Slotted steel grip screws at upper & lower grip panel corners (exact reference detail!)
    grip_rot = Euler((grip_pitch, 0.0, 0.0), "XYZ").to_matrix()
    for sx in (1.0, -1.0):
        side = "+X" if sx > 0 else "-X"
        p_top = grip_center + grip_rot @ Vector((sx * 0.0205, 0.005,  0.035))
        p_bot = grip_center + grip_rot @ Vector((sx * 0.0205, -0.002, -0.036))
        add_slotted_screw(bm, uv, p_top, side=side, radius=0.0042, depth=0.0024, mat_head=0, mat_slot=3, slot_angle_deg=25)
        add_slotted_screw(bm, uv, p_bot, side=side, radius=0.0042, depth=0.0024, mat_head=0, mat_slot=3, slot_angle_deg=-35)

    # 3. Sculpted 3D Dark Grip Tape Wraps (squircle profile hugs all 4 corners with ZERO clip!)
    wrap_specs = [
        ( 0.006,  11.0, 0.014, 0.0222, 0.0242, 0.4),
        (-0.006,  -8.0, 0.015, 0.0228, 0.0248, 1.8),
        (-0.018,  10.0, 0.014, 0.0224, 0.0244, 3.2),
    ]
    for lz, ty_deg, bh, rx, ry, tw in wrap_specs:
        w_pos = grip_center + grip_rot @ Vector((0.0, 0.0, lz))
        add_bandage_wrap_ring(
            bm, uv, w_pos, rx, ry, bh,
            tilt_x=grip_pitch, tilt_y=math.radians(ty_deg), rot_z=0.0,
            mat_idx=1, segs=28, twist_y=tw, squircle_p=3.6
        )

    # 4. Crisp Rectangular Inner Trigger Guard (Y = -0.095 .. -0.044, Z = -0.036 .. -0.002)
    tguard_pts = [
        (0.0, -0.094, -0.035),
        (0.0, -0.046, -0.035),
        (0.0, -0.042, -0.002),
    ]
    add_bar_sweep(bm, uv, tguard_pts, width_x=0.024, thick_z=0.008, mat_idx=0, bevel_w=0.0018, uv_scale=7.0)

    # 5. Heavy Angular Full-Hand Knuckle Guard sweeping from grip heel forward & up into mag bulkhead!
    knuckle_pts = [
        (0.0, -0.118, -0.094),   # Grip heel
        (0.0, -0.054, -0.094),   # Flat chunky bottom bar
        (0.0, -0.036, -0.068),   # Sharp upward bevel strut
        (0.0, -0.036, -0.002),   # Front vertical post meeting upper receiver
    ]
    add_bar_sweep(bm, uv, knuckle_pts, width_x=0.026, thick_z=0.011, mat_idx=0, bevel_w=0.0022, uv_scale=6.5)

    return finalize_object("Body_Grip_Frame", bm, mat_list, pivot_world=(0.0, -0.100, -0.040), parent=root, col=col)


# ---------------------------------------------------------------------------
# Articulated Strategic Animated Pieces (11 Moving Parts!)
# ---------------------------------------------------------------------------

def build_anim_recoil_spring(mats, root, col):
    """
    STRATEGIC PIECE 1: Scale_Recoil_Spring
    - Exact mechanical pivot on fixed rear spring seat: (0.0, -0.099, Z_BORE)
    - Real 3D helical coil spring (10 crisp coils) -> scales along local Y (1.0 -> 0.48)
      in exact synchronization with Slide_Bolt_Piston!
    """
    mat_list = [mats["dark_steel"], mats["steel"]]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    add_helical_spring_y(
        bm, uv, start_pt=(0.0, -0.099, Z_BORE), length=0.056, coils=9.5,
        helix_r=0.0122, wire_r=0.0023, steps_per_coil=14, wire_segs=10, mat_idx=0
    )
    return finalize_object("Scale_Recoil_Spring", bm, mat_list, pivot_world=(0.0, -0.099, Z_BORE), parent=root, col=col)


def build_anim_bolt_piston(mats, root, col):
    """
    STRATEGIC PIECE 2: Slide_Bolt_Piston
    - Exact mechanical pivot at spring contact collar: (0.0, -0.043, Z_BORE)
    - Slams backward along Blender Y (-0.030m) compressing Scale_Recoil_Spring, then snaps forward!
    - Iconic crimson-red anodized collar + heavy slotted brushed-steel striker piston!
    """
    mat_list = [mats["red_metal"], mats["steel"], mats["dark_steel"]]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    # Crimson-red cylindrical collar seated directly against front coil of spring
    add_cylinder_y(bm, uv, (0.0, -0.038, Z_BORE), 0.0145, 0.0145, 0.011, 22, 0, bevel_cap=0.0016, uv_scale=7.0)
    # Brushed-steel striker piston body extending forward inside upper receiver hood (zero gap on blowback!)
    add_cylinder_y(bm, uv, (0.0, -0.010, Z_BORE), 0.0125, 0.0125, 0.048, 22, 1, bevel_cap=0.0014, uv_scale=7.0)
    # Recessed top crimson detail stripe & dark groove along piston flank (matching concept art!)
    add_beveled_box(bm, uv, (0.0, -0.016, Z_BORE + 0.010), (0.020, 0.034, 0.007), mat_idx=0, bevel_width=0.0012, bevel_segs=1)
    add_beveled_box(bm, uv, (0.0, -0.016, Z_BORE), (0.026, 0.032, 0.005), mat_idx=2, bevel_width=0.0008, bevel_segs=1)

    return finalize_object("Slide_Bolt_Piston", bm, mat_list, pivot_world=(0.0, -0.043, Z_BORE), parent=root, col=col)


def build_anim_ratchet_gear(mats, root, col):
    """
    STRATEGIC PIECE 3: Rot_Gear_Ratchet
    - Exact mechanical pivot at gear center: (0.0, -0.021, +0.018)
    - Real 16-tooth industrial steel ratchet gear with raised beveled central hub
      and iconic large diagonal slotted screw on both sides!
    - Rotates cleanly around Blender X (Godot X) on every shot (+22.5°) and reload!
    """
    mat_list = [mats["steel"], mats["dark_steel"], mats["cavity"]]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    gy, gz = -0.021, 0.018
    n_teeth = 16
    r_root = 0.0155
    r_tip = 0.0205
    half_x = 0.0285

    # Build real 16-tooth gear contour in YZ plane (64 vertices -> crisp industrial gear teeth!)
    gear_pts = []
    step = 2.0 * math.pi / n_teeth
    for i in range(n_teeth):
        a0 = i * step
        a1 = a0 + step * 0.18
        a2 = a0 + step * 0.32
        a3 = a0 + step * 0.62
        a4 = a0 + step * 0.76
        for ang, rad in ((a1, r_root), (a2, r_tip), (a3, r_tip), (a4, r_root)):
            gear_pts.append((gy + math.cos(ang) * rad, gz + math.sin(ang) * rad))

    add_extruded_yz_polygon(bm, uv, gear_pts, -half_x, half_x, mat_idx=1, bevel_w=0.0008, bevel_segs=1, uv_scale=8.0, smooth=False)

    # Raised beveled brushed-steel circular center boss + big slotted screw on BOTH sides!
    add_cylinder_axis(
        bm, uv, (0.0, gy, gz), 0.0128, 0.0128, 0.064, 24, 0,
        rot_euler=(0.0, math.radians(90.0), 0.0), bevel_cap=0.0018, bevel_segs=2, uv_scale=8.0
    )
    for side in ("+X", "-X"):
        sx = 0.0325 if side == "+X" else -0.0325
        add_slotted_screw(bm, uv, (sx, gy, gz), side=side, radius=0.0085, depth=0.0038, mat_head=0, mat_slot=2, slot_angle_deg=-38)

    return finalize_object("Rot_Gear_Ratchet", bm, mat_list, pivot_world=(0.0, gy, gz), parent=root, col=col)


def build_anim_trigger(mats, root, col):
    """
    STRATEGIC PIECE 4: Rot_Lever_Trigger
    - Exact mechanical pivot on upper trigger pin: (0.0, -0.068, -0.003)
    - Rotates cleanly around Blender X (0° -> +28° pull)!
    """
    mat_list = [mats["steel"], mats["dark_steel"]]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    trig_pts = [
        (0.0, -0.068,  0.002),
        (0.0, -0.070, -0.012),
        (0.0, -0.068, -0.022),
        (0.0, -0.062, -0.030),
    ]
    add_bar_sweep(bm, uv, trig_pts, width_x=0.009, thick_z=0.006, mat_idx=0, bevel_w=0.0016, uv_scale=8.0)
    add_cylinder_axis(
        bm, uv, (0.0, -0.068, -0.003), 0.004, 0.004, 0.016, 12, 1,
        rot_euler=(0.0, math.radians(90.0), 0.0), bevel_cap=0.0005
    )

    return finalize_object("Rot_Lever_Trigger", bm, mat_list, pivot_world=(0.0, -0.068, -0.003), parent=root, col=col)


def build_anim_muzzle_nozzle(mats, root, col):
    """
    STRATEGIC PIECE 5: Slide_Muzzle_Nozzle
    - Exact mechanical pivot at muzzle block exit: (0.0, +0.178, Z_BORE)
    - Heavy cylindrical brushed-steel barrel nozzle extending deep inside front block (Y=+0.130..+0.244)
      so recoiling backward -0.028m NEVER exposes a gap!
    - Features the iconic deep horizontal side muzzle-brake slots on BOTH +X and -X sides!
    """
    mat_list = [mats["steel"], mats["dark_steel"], mats["cavity"]]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    y_back = 0.130
    y_slot_start = 0.189
    y_front = 0.244
    r_out = 0.0215
    r_in = 0.0140

    # Rear solid cylindrical sleeve seamlessly flush with split front jaws (zero visible vertical seam!)
    add_cylinder_y(bm, uv, (0.0, 0.5 * (y_back + y_slot_start + 0.001), Z_BORE),
                   r_out, r_out, (y_slot_start + 0.001 - y_back), 32, 0, bevel_cap=0.0, uv_scale=6.5)

    # Front split upper & lower arched barrel jaws creating REAL through-cut horizontal side slots!
    arc_segs = 14
    for a_start_deg, a_end_deg in ((12.0, 168.0), (192.0, 348.0)):
        prev_jaw = set(bm.faces)
        ro_b, ro_f, ri_b, ri_f = [], [], [], []
        for i in range(arc_segs + 1):
            ang = math.radians(a_start_deg + (a_end_deg - a_start_deg) * (i / float(arc_segs)))
            ca, sa = math.cos(ang), math.sin(ang)
            ro_b.append(bm.verts.new((ca * r_out, y_slot_start, Z_BORE + sa * r_out)))
            ro_f.append(bm.verts.new((ca * r_out, y_front, Z_BORE + sa * r_out)))
            ri_b.append(bm.verts.new((ca * r_in, y_slot_start, Z_BORE + sa * r_in)))
            ri_f.append(bm.verts.new((ca * r_in, y_front, Z_BORE + sa * r_in)))

        outer_f = []
        inner_f = []
        for i in range(arc_segs):
            outer_f.append(bm.faces.new((ro_b[i], ro_f[i], ro_f[i + 1], ro_b[i + 1])))
            inner_f.append(bm.faces.new((ri_b[i + 1], ri_f[i + 1], ri_f[i], ri_b[i])))
            bm.faces.new((ro_f[i], ri_f[i], ri_f[i + 1], ro_f[i + 1]))  # front tip cap
            bm.faces.new((ri_b[i], ro_b[i], ro_b[i + 1], ri_b[i + 1]))  # rear cap
        bm.faces.new((ro_b[0], ri_b[0], ri_f[0], ro_f[0]))
        bm.faces.new((ro_f[-1], ri_f[-1], ri_b[-1], ro_b[-1]))

        jaw_faces = [f for f in bm.faces if f not in prev_jaw]
        bmesh.ops.recalc_face_normals(bm, faces=jaw_faces)
        # Bevel ONLY front crown & longitudinal slot lips (leave rear flush ring unbeveled -> zero seam!)
        bevel_e = []
        for i in range(arc_segs):
            for v1, v2 in ((ro_f[i], ro_f[i + 1]), (ri_f[i], ri_f[i + 1])):
                e = bm.edges.get((v1, v2))
                if e:
                    bevel_e.append(e)
        for v1, v2 in ((ro_b[0], ro_f[0]), (ro_b[-1], ro_f[-1])):
            e = bm.edges.get((v1, v2))
            if e:
                bevel_e.append(e)
        bmesh.ops.bevel(bm, geom=list(set(bevel_e)), offset=0.0018, segments=2, profile=0.5, affect="EDGES", clamp_overlap=True)
        jaw_all = [f for f in bm.faces if f not in prev_jaw]
        set_face_mat(jaw_all, 0, smooth=True)
        for inf in inner_f:
            if inf.is_valid:
                inf.material_index = 2
        assign_box_uvs(bm, uv, jaw_all, scale=6.5)

    # Dark central inner bore tube visible inside the open horizontal slots!
    add_cylinder_y(bm, uv, (0.0, 0.214, Z_BORE), 0.0115, 0.0115, 0.048, 20, 2, bevel_cap=0.0)

    return finalize_object("Slide_Muzzle_Nozzle", bm, mat_list, pivot_world=(0.0, 0.178, Z_BORE), parent=root, col=col)


def build_anim_rear_hose(mats, root, col):
    """
    STRATEGIC PIECE 6: Sway_Rear_Hose
    - Exact mechanical pivot at upper rear red inlet fitting: (0.0, -0.156, Z_BORE)
    - Smoothly curved chunky black rubber pneumatic hose looping around back of grip
      down into grip heel, wrapped with sculpted dark tape rings along the lower-rear bend!
    """
    mat_list = [mats["rubber"], mats["dark_steel"]]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    # Cubic Bezier control points matching exact graceful D-loop silhouette from reference!
    p0 = Vector((0.0, -0.158,  0.048))
    p1 = Vector((0.0, -0.232,  0.042))
    p2 = Vector((0.0, -0.228, -0.114))
    p3 = Vector((0.0, -0.132, -0.095))

    n_steps = 28
    hose_pts = []
    for i in range(n_steps + 1):
        t = i / float(n_steps)
        mt = 1.0 - t
        pt = (mt**3) * p0 + 3 * (mt**2) * t * p1 + 3 * mt * (t**2) * p2 + (t**3) * p3
        hose_pts.append(pt)

    add_pipe_sweep(bm, uv, hose_pts, radius=0.0080, segments=16, mat_idx=0, uv_scale=8.0)

    # Sculpted overlapping dark tape wraps along the lower-back curve (t in 0.42 .. 0.85, exact ref detail!)
    for t_wrap in (0.44, 0.51, 0.58, 0.65, 0.72, 0.79, 0.85):
        idx = int(t_wrap * n_steps)
        c_pt = hose_pts[idx]
        tang = (hose_pts[min(n_steps, idx + 1)] - hose_pts[max(0, idx - 1)]).normalized()
        quat = tang.to_track_quat("Z", "X")
        add_cylinder_axis(
            bm, uv, c_pt, 0.0098, 0.0095, 0.0115, 16, 0,
            rot_euler=quat.to_euler("XYZ"), bevel_cap=0.0014, bevel_segs=1, uv_scale=10.0
        )

    # Metallic crimp ferrules at both hose ends
    add_cylinder_y(bm, uv, (0.0, -0.162, 0.048), 0.0098, 0.0098, 0.010, 16, 1, bevel_cap=0.001)

    return finalize_object("Sway_Rear_Hose", bm, mat_list, pivot_world=(0.0, -0.158, Z_BORE), parent=root, col=col)


def build_anim_magazine_assembly(mats, root, col):
    """
    STRATEGIC PIECES 7–11: Hierarchical Sliding Industrial Staple Magazine!
    Parent: `Slide_Magazine_Tray` (slides straight forward +Y for reload!)
      ├── `Rot_Latch_MagRelease`  (worn yellow-brass front corner lock latch!)
      ├── `Ammo_Staple_Strip`     (stack of 24 gleaming U-shaped steel industrial staples!)
      ├── `Slide_Staple_Pusher`   (spring-loaded metallic follower block on lower track!)
      └── `Scale_Mag_Spring`      (real 3D helical follower spring behind the pusher!)
    """
    tray_pivot = (0.0, 0.065, -0.044)

    # --- 7. Slide_Magazine_Tray ---
    tray_mats = [
        mats["slate"],      # 0
        mats["steel"],      # 1
        mats["dark_steel"], # 2
        mats["cavity"],     # 3
    ]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    # Left & Right armored slate-blue side frame plates with iconic diagonal cutaway exposing staples & spring!
    # Rear cheek rises up to Z=-0.012 (Y=-0.030..+0.016), then slopes down at 45° to lower rail (Z=-0.056.. -0.074)!
    tray_side_yz = [
        (-0.032, -0.072),
        ( 0.168, -0.072),
        ( 0.168, -0.044),
        ( 0.154, -0.044),
        ( 0.154, -0.054),
        ( 0.040, -0.054),
        ( 0.016, -0.014),
        (-0.032, -0.014),
    ]
    for sx in (1.0, -1.0):
        x0, x1 = (0.022, 0.030) if sx > 0 else (-0.030, -0.022)
        add_extruded_yz_polygon(bm, uv, tray_side_yz, x0, x1, mat_idx=0, bevel_w=0.0018, bevel_segs=2, uv_scale=6.0)
        # Recessed weathered dark steel side insert panel on rear cheek + slotted screw!
        px0, px1 = (0.028, 0.0318) if sx > 0 else (-0.0318, -0.028)
        panel_yz = [
            (-0.026, -0.060),
            ( 0.030, -0.060),
            ( 0.012, -0.020),
            (-0.026, -0.020),
        ]
        add_extruded_yz_polygon(bm, uv, panel_yz, px0, px1, mat_idx=2, bevel_w=0.0012, bevel_segs=1, uv_scale=6.0)
        add_slotted_screw(
            bm, uv, (sx * 0.0322, -0.018, -0.027),
            side="+X" if sx > 0 else "-X", radius=0.0044, depth=0.0024, mat_head=1, mat_slot=3, slot_angle_deg=45
        )

    # Rear & Front bulkheads connecting left/right tray sides cleanly
    add_beveled_box(bm, uv, (0.0, -0.026, -0.043), (0.050, 0.014, 0.058), mat_idx=0, bevel_width=0.0018, uv_scale=6.0)
    add_beveled_box(bm, uv, (0.0,  0.161, -0.058), (0.050, 0.014, 0.028), mat_idx=1, bevel_width=0.0018, uv_scale=6.5)

    # Continuous lower tray floor + chunky dark gunmetal underside base skid bar (Z = -0.084 .. -0.066)
    add_beveled_box(bm, uv, (0.0, 0.068, -0.067), (0.052, 0.198, 0.012), mat_idx=0, bevel_width=0.0018, uv_scale=6.0)
    add_beveled_box(bm, uv, (0.0, 0.056, -0.078), (0.048, 0.156, 0.013), mat_idx=2, bevel_width=0.0022, uv_scale=6.0)

    # Central dark inner backing wall & horizontal steel follower guide rod along Z = -0.048!
    add_beveled_box(bm, uv, (0.0, 0.074, -0.048), (0.010, 0.168, 0.018), mat_idx=3, bevel_width=0.0008, bevel_segs=1)
    for sx in (1.0, -1.0):
        add_cylinder_y(bm, uv, (sx * 0.017, 0.086, -0.048), 0.0024, 0.0024, 0.144, 10, 1, bevel_cap=0.0003)

    tray_obj = finalize_object("Slide_Magazine_Tray", bm, tray_mats, pivot_world=tray_pivot, parent=root, col=col)

    # --- 8. Rot_Latch_MagRelease (Child of Slide_Magazine_Tray!) ---
    # Chunky worn yellow-brass front corner lock block wrapping around lower-front corner!
    latch_piv = (0.0, 0.150, -0.068)
    bm_l = bmesh.new()
    uv_l = bm_l.loops.layers.uv.new("UVMap")
    latch_mats = [mats["brass_latch"], mats["steel"], mats["cavity"]]
    add_beveled_box(bm_l, uv_l, (0.0, 0.148, -0.071), (0.064, 0.028, 0.025), mat_idx=0, bevel_width=0.0028, bevel_segs=2, uv_scale=8.0)
    # Dark bottom grip rib on latch
    add_beveled_box(bm_l, uv_l, (0.0, 0.148, -0.082), (0.056, 0.022, 0.007), mat_idx=2, bevel_width=0.0012, bevel_segs=1)
    for side in ("+X", "-X"):
        sx = 0.0322 if side == "+X" else -0.0322
        add_slotted_screw(bm_l, uv_l, (sx, 0.151, -0.067), side=side, radius=0.0044, depth=0.0024, mat_head=1, mat_slot=2, slot_angle_deg=-35)
    latch_obj = finalize_object(
        "Rot_Latch_MagRelease", bm_l, latch_mats,
        pivot_world=latch_piv, parent=tray_obj, col=col, parent_world_pos=tray_pivot
    )

    # --- 9. Ammo_Staple_Strip (Child of Slide_Magazine_Tray!) ---
    # Gleaming row of 22 heavy stacked industrial U-shaped steel staples inside the open channel!
    strip_piv = (0.0, 0.072, -0.022)
    bm_a = bmesh.new()
    uv_a = bm_a.loops.layers.uv.new("UVMap")
    ammo_mats = [mats["staple_chrome"], mats["dark_steel"]]
    # Inner dark backing spine holding the staple clip together
    add_beveled_box(bm_a, uv_a, (0.0, 0.072, -0.021), (0.030, 0.108, 0.032), mat_idx=1, bevel_width=0.0015, bevel_segs=1)
    # 22 Distinct sculpted heavy metallic industrial staple ribs (clean readable grooves on side!)
    n_staples = 22
    y_s0, y_s1 = 0.020, 0.124
    for i in range(n_staples):
        sy = y_s0 + (y_s1 - y_s0) * (i / float(n_staples - 1))
        add_beveled_box(
            bm_a, uv_a, (0.0, sy, -0.020), (0.036, 0.0034, 0.036), mat_idx=0,
            bevel_width=0.0006, bevel_segs=1, uv_scale=12.0, smooth=False
        )
    ammo_obj = finalize_object(
        "Ammo_Staple_Strip", bm_a, ammo_mats,
        pivot_world=strip_piv, parent=tray_obj, col=col, parent_world_pos=tray_pivot
    )

    # --- 10. Slide_Staple_Pusher (Child of Slide_Magazine_Tray!) ---
    # Chunky square steel follower block riding along the lower guide rods right at front of spring!
    pusher_piv = (0.0, 0.098, -0.047)
    bm_p = bmesh.new()
    uv_p = bm_p.loops.layers.uv.new("UVMap")
    pusher_mats = [mats["steel"], mats["dark_steel"]]
    add_beveled_box(bm_p, uv_p, (0.0, 0.098, -0.046), (0.048, 0.013, 0.015), mat_idx=0, bevel_width=0.0018, bevel_segs=2, uv_scale=8.0)
    # Small side thumb-pull notch ribs on pusher block
    for sx in (1.0, -1.0):
        add_beveled_box(bm_p, uv_p, (sx * 0.025, 0.098, -0.046), (0.004, 0.008, 0.011), mat_idx=1, bevel_width=0.0008, bevel_segs=1)
    pusher_obj = finalize_object(
        "Slide_Staple_Pusher", bm_p, pusher_mats,
        pivot_world=pusher_piv, parent=tray_obj, col=col, parent_world_pos=tray_pivot
    )

    # --- 11. Scale_Mag_Spring (Child of Slide_Magazine_Tray!) ---
    # Real 3D helical follower spring visible along BOTH sides of the open lower track!
    mspring_piv = (0.0, 0.024, -0.048)
    bm_s = bmesh.new()
    uv_s = bm_s.loops.layers.uv.new("UVMap")
    mspring_mats = [mats["steel"]]
    for sx in (1.0, -1.0):
        add_helical_spring_y(
            bm_s, uv_s, start_pt=(sx * 0.017, 0.024, -0.048), length=0.068, coils=14.0,
            helix_r=0.0048, wire_r=0.0011, steps_per_coil=8, wire_segs=6, mat_idx=0
        )
    mspring_obj = finalize_object(
        "Scale_Mag_Spring", bm_s, mspring_mats,
        pivot_world=mspring_piv, parent=tray_obj, col=col, parent_world_pos=tray_pivot
    )

    return tray_obj, latch_obj, ammo_obj, pusher_obj, mspring_obj


# ---------------------------------------------------------------------------
# Standardized Gameplay & IK Sockets
# ---------------------------------------------------------------------------

def add_sockets(root, col):
    sockets = {
        "Socket_Muzzle":        ((0.0, 0.246, Z_BORE),  (0.0, 0.0, 0.0)),
        "Socket_Hand_Right":    ((0.0, -0.114, -0.048), (math.radians(-23.0), 0.0, 0.0)),
        "Socket_Hand_Left":     ((0.0, 0.065, -0.086),  (0.0, 0.0, 0.0)),
        "Socket_Eject_Chamber": ((0.0, -0.045, Z_BORE), (0.0, 0.0, 0.0)),
    }
    created = {}
    for name, (loc, rot) in sockets.items():
        emp = bpy.data.objects.new(name, None)
        emp.empty_display_type = "ARROWS"
        emp.empty_display_size = 0.028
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
    3 multi-object NLA animation clips exercising all 11 articulated joints:
      - Fire_Shot         (0.30s @ 30fps: trigger snap, bolt blowback + real helical spring compression,
                           nozzle kickback, ratchet gear +22.5° click, staple strip feed, hose jiggle!)
      - Reload_Cycle      (2.0s @ 30fps: brass latch clicks open, sliding staple tray extends +9cm,
                           staple strip drops & fresh strip snaps in, follower spring compresses,
                           tray slams shut, bolt racks once!)
      - Inspect_Mechanics (1.5s @ 30fps: showcases tray slide, latch, bolt, gear, and both helical springs!)
    """
    anim_keys = [
        "bolt", "recoil_spring", "gear", "trigger", "nozzle", "hose",
        "mag_tray", "mag_latch", "staples", "pusher", "mag_spring",
    ]
    anim_objs = [parts[k] for k in anim_keys]

    rest = {o.name: (o.location.copy(), o.rotation_euler.copy(), o.scale.copy()) for o in anim_objs}

    def reset_all():
        for o in anim_objs:
            o.location = rest[o.name][0].copy()
            o.rotation_euler = rest[o.name][1].copy()
            o.scale = rest[o.name][2].copy()

    def record_clip(clip_name, keyframes_by_obj, end_frame):
        """keyframes_by_obj: dict[obj -> list[(frame, dloc, drot_deg, scale_xyz)]]"""
        for obj in anim_objs:
            if obj.animation_data is None:
                obj.animation_data_create()
            act = bpy.data.actions.new(name=f"{clip_name}__{obj.name}")
            obj.animation_data.action = act
            base_loc, base_rot, base_scl = rest[obj.name]
            frames = keyframes_by_obj.get(
                obj,
                [(1, (0, 0, 0), (0, 0, 0), (1, 1, 1)), (end_frame, (0, 0, 0), (0, 0, 0), (1, 1, 1))]
            )
            for fr, dloc, drot_deg, scl in frames:
                obj.location = base_loc + Vector(dloc)
                obj.rotation_euler = Euler((
                    base_rot.x + math.radians(drot_deg[0]),
                    base_rot.y + math.radians(drot_deg[1]),
                    base_rot.z + math.radians(drot_deg[2]),
                ), "XYZ")
                obj.scale = Vector((base_scl.x * scl[0], base_scl.y * scl[1], base_scl.z * scl[2]))
                obj.keyframe_insert(data_path="location", frame=fr)
                obj.keyframe_insert(data_path="rotation_euler", frame=fr)
                obj.keyframe_insert(data_path="scale", frame=fr)
            track = obj.animation_data.nla_tracks.new()
            track.name = clip_name
            strip = track.strips.new(name=clip_name, start=1, action=act)
            strip.action_frame_start = frames[0][0]
            strip.action_frame_end = frames[-1][0]
            track.mute = True
            obj.animation_data.action = None
        reset_all()

    bolt = parts["bolt"]
    r_spr = parts["recoil_spring"]
    gear = parts["gear"]
    trig = parts["trigger"]
    noz = parts["nozzle"]
    hose = parts["hose"]
    tray = parts["mag_tray"]
    latch = parts["mag_latch"]
    stap = parts["staples"]
    push = parts["pusher"]
    m_spr = parts["mag_spring"]

    # 1. Fire_Shot (10 frames @ 30fps = 0.30s, snappy pneumatic stapler punch!)
    record_clip("Fire_Shot", {
        trig: [
            (1,  (0, 0, 0), (0, 0, 0),  (1, 1, 1)),
            (2,  (0, 0, 0), (28, 0, 0), (1, 1, 1)),
            (5,  (0, 0, 0), (20, 0, 0), (1, 1, 1)),
            (9,  (0, 0, 0), (0, 0, 0),  (1, 1, 1)),
            (10, (0, 0, 0), (0, 0, 0),  (1, 1, 1)),
        ],
        bolt: [
            (1,  (0, 0.0, 0),    (0, 0, 0), (1, 1, 1)),
            (2,  (0, -0.028, 0), (0, 0, 0), (1, 1, 1)),  # Slams back!
            (4,  (0, -0.022, 0), (0, 0, 0), (1, 1, 1)),
            (7,  (0,  0.002, 0), (0, 0, 0), (1, 1, 1)),  # Snaps forward!
            (10, (0,  0.0, 0),   (0, 0, 0), (1, 1, 1)),
        ],
        r_spr: [
            (1,  (0, 0, 0), (0, 0, 0), (1, 1.00, 1)),
            (2,  (0, 0, 0), (0, 0, 0), (1, 0.50, 1)),    # Real coil compression synced with bolt!
            (4,  (0, 0, 0), (0, 0, 0), (1, 0.61, 1)),
            (7,  (0, 0, 0), (0, 0, 0), (1, 1.03, 1)),
            (10, (0, 0, 0), (0, 0, 0), (1, 1.00, 1)),
        ],
        noz: [
            (1,  (0, 0.0, 0),    (0, 0, 0), (1, 1, 1)),
            (2,  (0, -0.022, 0), (0, 0, 0), (1, 1, 1)),
            (6,  (0,  0.002, 0), (0, 0, 0), (1, 1, 1)),
            (10, (0,  0.0, 0),   (0, 0, 0), (1, 1, 1)),
        ],
        gear: [
            (1,  (0, 0, 0), (0, 0, 0),    (1, 1, 1)),
            (3,  (0, 0, 0), (0, 0, 0),    (1, 1, 1)),
            (7,  (0, 0, 0), (-25, 0, 0),  (1, 1, 1)),    # 1 tooth advance + slight overshoot!
            (10, (0, 0, 0), (-22.5, 0, 0),(1, 1, 1)),
        ],
        hose: [
            (1,  (0, 0, 0), (0, 0, 0),  (1, 1, 1)),
            (3,  (0, 0, 0), (-6, 2, 0), (1, 1, 1)),
            (6,  (0, 0, 0), (3, -1, 0), (1, 1, 1)),
            (10, (0, 0, 0), (0, 0, 0),  (1, 1, 1)),
        ],
        stap: [
            (1,  (0, 0.0, 0),   (0, 0, 0), (1, 1, 1)),
            (4,  (0, 0.005, 0), (0, 0, 0), (1, 1, 1)),
            (10, (0, 0.005, 0), (0, 0, 0), (1, 1, 1)),
        ],
        push: [
            (1,  (0, 0.0, 0),   (0, 0, 0), (1, 1, 1)),
            (4,  (0, 0.005, 0), (0, 0, 0), (1, 1, 1)),
            (10, (0, 0.005, 0), (0, 0, 0), (1, 1, 1)),
        ],
        m_spr: [
            (1,  (0, 0, 0), (0, 0, 0), (1, 1.00, 1)),
            (4,  (0, 0, 0), (0, 0, 0), (1, 1.07, 1)),
            (10, (0, 0, 0), (0, 0, 0), (1, 1.07, 1)),
        ],
    }, end_frame=10)

    # 2. Reload_Cycle (60 frames @ 30fps = 2.0s)
    record_clip("Reload_Cycle", {
        latch: [
            (1,  (0, 0, 0), (0, 0, 0),   (1, 1, 1)),
            (6,  (0, 0, 0), (-26, 0, 0), (1, 1, 1)),  # Clicks open!
            (46, (0, 0, 0), (-26, 0, 0), (1, 1, 1)),
            (51, (0, 0, 0), (0, 0, 0),   (1, 1, 1)),  # Snaps locked!
            (60, (0, 0, 0), (0, 0, 0),   (1, 1, 1)),
        ],
        tray: [
            (1,  (0, 0.0, 0),   (0, 0, 0), (1, 1, 1)),
            (7,  (0, 0.0, 0),   (0, 0, 0), (1, 1, 1)),
            (17, (0, 0.095, 0), (0, 0, 0), (1, 1, 1)),  # Tray slides forward out of body!
            (41, (0, 0.095, 0), (0, 0, 0), (1, 1, 1)),
            (50, (0, 0.0, 0),   (0, 0, 0), (1, 1, 1)),  # Slams shut!
            (60, (0, 0.0, 0),   (0, 0, 0), (1, 1, 1)),
        ],
        stap: [
            (1,  (0, 0.0,  0.0),   (0, 0, 0), (1, 1, 1)),
            (18, (0, 0.0,  0.0),   (0, 0, 0), (1, 1, 1)),
            (25, (0, 0.0, -0.075), (0, 0, 0), (1, 1, 1)),  # Old empty clip drops out
            (29, (0, 0.0,  0.065), (0, 0, 0), (1, 1, 1)),  # New full clip brought in from top/side
            (37, (0, 0.0,  0.0),   (0, 0, 0), (1, 1, 1)),  # Snaps into tray!
            (60, (0, 0.0,  0.0),   (0, 0, 0), (1, 1, 1)),
        ],
        push: [
            (1,  (0, 0.0, 0),    (0, 0, 0), (1, 1, 1)),
            (16, (0, 0.0, 0),    (0, 0, 0), (1, 1, 1)),
            (24, (0, -0.032, 0), (0, 0, 0), (1, 1, 1)),  # Follower pulled back!
            (36, (0, -0.032, 0), (0, 0, 0), (1, 1, 1)),
            (40, (0,  0.0, 0),   (0, 0, 0), (1, 1, 1)),  # Snaps against fresh staples!
            (60, (0,  0.0, 0),   (0, 0, 0), (1, 1, 1)),
        ],
        m_spr: [
            (1,  (0, 0, 0), (0, 0, 0), (1, 1.00, 1)),
            (16, (0, 0, 0), (0, 0, 0), (1, 1.00, 1)),
            (24, (0, 0, 0), (0, 0, 0), (1, 0.52, 1)),    # Mag spring compresses!
            (36, (0, 0, 0), (0, 0, 0), (1, 0.52, 1)),
            (40, (0, 0, 0), (0, 0, 0), (1, 1.00, 1)),
            (60, (0, 0, 0), (0, 0, 0), (1, 1.00, 1)),
        ],
        bolt: [
            (1,  (0, 0.0, 0),    (0, 0, 0), (1, 1, 1)),
            (50, (0, 0.0, 0),    (0, 0, 0), (1, 1, 1)),
            (54, (0, -0.026, 0), (0, 0, 0), (1, 1, 1)),  # Priming rack after mag closes!
            (58, (0,  0.0, 0),   (0, 0, 0), (1, 1, 1)),
            (60, (0,  0.0, 0),   (0, 0, 0), (1, 1, 1)),
        ],
        r_spr: [
            (1,  (0, 0, 0), (0, 0, 0), (1, 1.00, 1)),
            (50, (0, 0, 0), (0, 0, 0), (1, 1.00, 1)),
            (54, (0, 0, 0), (0, 0, 0), (1, 0.54, 1)),
            (58, (0, 0, 0), (0, 0, 0), (1, 1.00, 1)),
            (60, (0, 0, 0), (0, 0, 0), (1, 1.00, 1)),
        ],
        gear: [
            (1,  (0, 0, 0), (0, 0, 0),   (1, 1, 1)),
            (17, (0, 0, 0), (90, 0, 0),  (1, 1, 1)),
            (50, (0, 0, 0), (90, 0, 0),  (1, 1, 1)),
            (58, (0, 0, 0), (0, 0, 0),   (1, 1, 1)),
            (60, (0, 0, 0), (0, 0, 0),   (1, 1, 1)),
        ],
        hose: [
            (1,  (0, 0, 0), (0, 0, 0),  (1, 1, 1)),
            (51, (0, 0, 0), (-7, 2, 0), (1, 1, 1)),
            (56, (0, 0, 0), (4, -1, 0), (1, 1, 1)),
            (60, (0, 0, 0), (0, 0, 0),  (1, 1, 1)),
        ],
    }, end_frame=60)

    # 3. Inspect_Mechanics (45 frames @ 30fps = 1.5s)
    record_clip("Inspect_Mechanics", {
        latch: [(1, (0, 0, 0), (0, 0, 0), (1, 1, 1)), (8, (0, 0, 0), (-22, 0, 0), (1, 1, 1)), (32, (0, 0, 0), (-22, 0, 0), (1, 1, 1)), (40, (0, 0, 0), (0, 0, 0), (1, 1, 1)), (45, (0, 0, 0), (0, 0, 0), (1, 1, 1))],
        tray:  [(1, (0, 0, 0), (0, 0, 0), (1, 1, 1)), (16, (0, 0.055, 0), (0, 0, 0), (1, 1, 1)), (28, (0, 0.055, 0), (0, 0, 0), (1, 1, 1)), (38, (0, 0, 0), (0, 0, 0), (1, 1, 1)), (45, (0, 0, 0), (0, 0, 0), (1, 1, 1))],
        bolt:  [(1, (0, 0, 0), (0, 0, 0), (1, 1, 1)), (18, (0, 0, 0), (0, 0, 0), (1, 1, 1)), (24, (0, -0.025, 0), (0, 0, 0), (1, 1, 1)), (30, (0, 0, 0), (0, 0, 0), (1, 1, 1)), (45, (0, 0, 0), (0, 0, 0), (1, 1, 1))],
        r_spr: [(1, (0, 0, 0), (0, 0, 0), (1, 1, 1)), (18, (0, 0, 0), (0, 0, 0), (1, 1, 1)), (24, (0, 0, 0), (0, 0, 0), (1, 0.55, 1)), (30, (0, 0, 0), (0, 0, 0), (1, 1, 1)), (45, (0, 0, 0), (0, 0, 0), (1, 1, 1))],
        gear:  [(1, (0, 0, 0), (0, 0, 0), (1, 1, 1)), (24, (0, 0, 0), (-67.5, 0, 0), (1, 1, 1)), (45, (0, 0, 0), (-90, 0, 0), (1, 1, 1))],
    }, end_frame=45)

    reset_all()


# ---------------------------------------------------------------------------
# Studio Lighting & Multi-Angle Verification Renders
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

    world = bpy.data.worlds.new("StudioWorld")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.044, 0.046, 0.052, 1.0)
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
        lo.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        studio_col.objects.link(lo)
        return lo

    # Crisp cool-warm industrial three-point lighting highlighting brushed steel & slate-blue bevels!
    add_area("Key_Light",  (0.95,  0.35,  0.80), (0.0, 0.01, 0.00), 55.0, 0.72, (1.0, 0.96, 0.90))
    add_area("Fill_Light", (0.80, -0.65, -0.25), (0.0, 0.01, 0.00), 18.0, 0.95, (0.74, 0.85, 1.0))
    add_area("Rim_Light",  (-0.75, -0.25, 0.78), (0.0, 0.01, 0.00), 42.0, 0.65, (0.86, 0.93, 1.0))
    add_area("Side_Left",  (-0.95,  0.30, 0.35), (0.0, 0.01, 0.00), 26.0, 0.80, (0.94, 0.95, 1.0))

    cam_data = bpy.data.cameras.new("StudioCam")
    cam_obj = bpy.data.objects.new("StudioCam", cam_data)
    studio_col.objects.link(cam_obj)
    scene.camera = cam_obj
    return studio_col, cam_obj


def render_view(cam_obj, loc, target, filepath, ortho=False, ortho_scale=0.56, lens=52.0):
    cam_obj.location = Vector(loc)
    cam_obj.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    if ortho:
        cam_obj.data.type = "ORTHO"
        cam_obj.data.ortho_scale = ortho_scale
    else:
        cam_obj.data.type = "PERSP"
        cam_obj.data.lens = lens
    bpy.context.scene.render.filepath = filepath
    bpy.ops.render.render(write_still=True)


def render_verification_suite(parts, studio_col, cam_obj):
    saved = {k: (o.location.copy(), o.rotation_euler.copy(), o.scale.copy()) for k, o in parts.items()}

    def restore():
        for k, (l, r, s) in saved.items():
            parts[k].location = l.copy()
            parts[k].rotation_euler = r.copy()
            parts[k].scale = s.copy()

    # 1. Exact Right Side Rest Pose (1:1 comparison with concept art!)
    restore()
    render_view(cam_obj, (1.15, 0.015, 0.00), (0.0, 0.015, 0.00),
                os.path.join(RENDER_DIR, "render_01_side_ref.png"), ortho=True, ortho_scale=0.55)

    # 2. Action / Reload Open Pose (Magazine tray slid forward, brass latch open, bolt retracted + spring compressed!)
    restore()
    parts["mag_latch"].rotation_euler.x = math.radians(-25.0)
    parts["mag_tray"].location.y += 0.088
    parts["staples"].location.z -= 0.025
    parts["pusher"].location.y -= 0.028
    parts["mag_spring"].scale.y = 0.56
    parts["bolt"].location.y -= 0.026
    parts["recoil_spring"].scale.y = 0.52
    parts["nozzle"].location.y -= 0.018
    parts["trigger"].rotation_euler.x = math.radians(24.0)
    render_view(cam_obj, (1.15, 0.035, 0.00), (0.0, 0.035, 0.00),
                os.path.join(RENDER_DIR, "render_02_side_action_reload.png"), ortho=True, ortho_scale=0.60)

    # 3. Hero 3/4 Front-Right Perspective (shows slotted nozzle, Picatinny rail, scratches, yellow stripe, open staple bay!)
    restore()
    render_view(cam_obj, (0.56, 0.44, 0.22), (0.0, 0.02, 0.00),
                os.path.join(RENDER_DIR, "render_03_persp_front_34.png"), ortho=False, lens=50.0)

    # 4. Hero 3/4 Rear-Left Perspective (shows rear air hose, exposed coil spring, gear hub, grip wraps, left side!)
    restore()
    render_view(cam_obj, (-0.58, -0.44, 0.22), (0.0, 0.00, 0.00),
                os.path.join(RENDER_DIR, "render_04_persp_back_34.png"), ortho=False, lens=50.0)

    # 5. Exploded Strategic Parts View (all 13 modular/animated pieces separated cleanly!)
    restore()
    parts["hose"].location.y -= 0.065
    parts["grip"].location.z -= 0.055
    parts["grip"].location.y -= 0.020
    parts["trigger"].location.z -= 0.032
    parts["trigger"].rotation_euler.x = math.radians(24.0)
    parts["recoil_spring"].location.z += 0.058
    parts["bolt"].location.z += 0.058
    parts["bolt"].location.y += 0.032
    parts["gear"].location.x += 0.048
    parts["gear"].location.z -= 0.010
    parts["nozzle"].location.y += 0.095
    parts["mag_tray"].location.z -= 0.068
    parts["mag_tray"].location.y += 0.038
    parts["mag_latch"].location.z -= 0.032
    parts["mag_latch"].rotation_euler.x = math.radians(-22.0)
    parts["staples"].location.z += 0.036
    parts["staples"].location.x += 0.040
    parts["pusher"].location.y += 0.034
    parts["pusher"].location.x += 0.028
    parts["mag_spring"].location.x += 0.028
    render_view(cam_obj, (0.94, 0.36, 0.28), (0.0, 0.035, -0.015),
                os.path.join(RENDER_DIR, "render_05_exploded_parts.png"), ortho=False, lens=46.0)

    restore()


# ---------------------------------------------------------------------------
# Main Pipeline
# ---------------------------------------------------------------------------

def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = 30

    weapon_col = bpy.data.collections.new("AbyssalStapler_Weapon")
    scene.collection.children.link(weapon_col)

    mats = build_materials()

    root = bpy.data.objects.new("AbyssalStapler_Root", None)
    root.empty_display_type = "PLAIN_AXES"
    root.empty_display_size = 0.06
    weapon_col.objects.link(root)

    tray_obj, latch_obj, ammo_obj, pusher_obj, mspring_obj = build_anim_magazine_assembly(mats, root, weapon_col)

    parts = {
        "upper":         build_body_upper_receiver(mats, root, weapon_col),
        "grip":          build_body_grip_frame(mats, root, weapon_col),
        "recoil_spring": build_anim_recoil_spring(mats, root, weapon_col),
        "bolt":          build_anim_bolt_piston(mats, root, weapon_col),
        "gear":          build_anim_ratchet_gear(mats, root, weapon_col),
        "trigger":       build_anim_trigger(mats, root, weapon_col),
        "nozzle":        build_anim_muzzle_nozzle(mats, root, weapon_col),
        "hose":          build_anim_rear_hose(mats, root, weapon_col),
        "mag_tray":      tray_obj,
        "mag_latch":     latch_obj,
        "staples":       ammo_obj,
        "pusher":        pusher_obj,
        "mag_spring":    mspring_obj,
    }

    sockets = add_sockets(root, weapon_col)
    build_animations(parts)
    bpy.ops.file.pack_all()

    # Export clean weapon-only .glb
    bpy.ops.object.select_all(action="DESELECT")
    root.select_set(True)
    for o in list(parts.values()) + list(sockets.values()):
        o.select_set(True)

    bpy.ops.export_scene.gltf(
        filepath=GLB_OUT,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=False,
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
        export_animations=True,
        export_animation_mode="NLA_TRACKS",
        export_optimize_animation_size=False,
    )
    print(f"Exported GLB: {GLB_OUT}")

    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    print(f"Saved BLEND: {BLEND_OUT}")

    total_tris = 0
    print("\n--- STRATEGIC STAPLER PARTS SUMMARY ---")
    for k, o in parts.items():
        tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
        total_tris += tris
        par = o.parent.name if o.parent else "ROOT"
        piv = tuple(round(v, 4) for v in o.location)
        print(f"  {o.name:26s} | parent={par:20s} | tris={tris:5d} | local_pivot={piv}")
    print(f"TOTAL TRIANGLES: {total_tris}\n")

    studio_col, cam_obj = setup_studio_render_env()
    render_verification_suite(parts, studio_col, cam_obj)
    print("Finished rendering verification suite to:", RENDER_DIR)


if __name__ == "__main__":
    main()
