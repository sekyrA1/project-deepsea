"""
Blender 5.1 CLI Procedural Builder for the Stylized Pressurized Water Pistol.
Builds the complete Super-Soaker-style translucent water blaster in 10 strategic
animation-ready modular pieces:
  - Translucent glossy cyan-blue molded shell & tank (real internal mechanics visible!)
  - Dynamic 3D wavy water liquid volume (diegetic ammo level + slosh!)
  - Floating 3D air bubbles cluster inside the tank
  - Unscrewable top orange+lime ribbed tank filler cap
  - Sliding neon lime-green ribbed pump foregrip WITH visible internal orange plunger rod
  - Spring-loaded glossy orange trigger WITH visible internal valve linkage
  - Rotary 8-flute orange front spray-mode selector + pulsing yellow squirt nozzle tip
  - 4 standardized gameplay/IK sockets + 4 NLA animation clips (Fire_Squirt, Pump_Pressurize,
    Reload_Refill, Switch_NozzleMode).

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

BASE_DIR = r"d:\Project Delta\assets\models\items\water_pistol"
TEX_DIR = os.path.join(BASE_DIR, "textures")
BLEND_OUT = os.path.join(BASE_DIR, "water_pistol.blend")
GLB_OUT = os.path.join(BASE_DIR, "water_pistol.glb")
RENDER_DIR = r"C:\Users\th\.gemini\antigravity\brain\c73e9350-7bd6-4d20-969d-0259e0eb752d\scratch\renders_water_pistol"
os.makedirs(RENDER_DIR, exist_ok=True)

Z_TANK = 0.068
Z_BARREL = 0.056
Z_PUMP = -0.020


# ---------------------------------------------------------------------------
# Material Utilities (Glossy Molded Plastic + Translucent Acrylic + Liquid!)
# ---------------------------------------------------------------------------

def load_img(filename, colorspace="sRGB"):
    path = os.path.join(TEX_DIR, filename)
    img = bpy.data.images.load(path, check_existing=True)
    img.colorspace_settings.name = colorspace
    return img


def build_plastic_material(name, albedo_file, rough_file=None, bump_file=None,
                           metallic_val=0.0, roughness_val=0.24, coat_weight=0.55,
                           bump_strength=0.08, uv_scale=(2.4, 2.4, 1.0)):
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
    bsdf.inputs["Coat Weight"].default_value = coat_weight
    bsdf.inputs["Coat Roughness"].default_value = 0.08
    bsdf.inputs["Specular IOR Level"].default_value = 0.62
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    tex_coord = nt.nodes.new("ShaderNodeTexCoord")
    tex_coord.location = (-750, 0)
    mapping = nt.nodes.new("ShaderNodeMapping")
    mapping.location = (-550, 0)
    mapping.inputs["Scale"].default_value = uv_scale
    nt.links.new(tex_coord.outputs["UV"], mapping.inputs["Vector"])

    tex_alb = nt.nodes.new("ShaderNodeTexImage")
    tex_alb.location = (-250, 240)
    tex_alb.image = load_img(albedo_file, "sRGB")
    nt.links.new(mapping.outputs["Vector"], tex_alb.inputs["Vector"])
    nt.links.new(tex_alb.outputs["Color"], bsdf.inputs["Base Color"])

    if rough_file:
        tex_rgh = nt.nodes.new("ShaderNodeTexImage")
        tex_rgh.location = (-250, -20)
        tex_rgh.image = load_img(rough_file, "Non-Color")
        nt.links.new(mapping.outputs["Vector"], tex_rgh.inputs["Vector"])
        nt.links.new(tex_rgh.outputs["Color"], bsdf.inputs["Roughness"])

    if bump_file:
        tex_bmp = nt.nodes.new("ShaderNodeTexImage")
        tex_bmp.location = (-250, -300)
        tex_bmp.image = load_img(bump_file, "Non-Color")
        nt.links.new(mapping.outputs["Vector"], tex_bmp.inputs["Vector"])
        bump = nt.nodes.new("ShaderNodeBump")
        bump.location = (40, -260)
        bump.inputs["Strength"].default_value = bump_strength
        bump.inputs["Distance"].default_value = 0.0025
        nt.links.new(tex_bmp.outputs["Color"], bump.inputs["Height"])
        nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def build_translucent_material(name, color, alpha=0.40, roughness=0.09, coat=0.95,
                               emission_color=None, emission_strength=0.0, backface_cull=True):
    """
    Translucent glossy toy acrylic / liquid water shader compatible with BOTH
    Blender 5.1 EEVEE and glTF 2.0 / Godot (ST_Glass_* naming compatible with Project Delta!).
    """
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    if hasattr(mat, "surface_render_method"):
        mat.surface_render_method = "BLENDED"
    mat.use_backface_culling = backface_cull
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*color[:3], 1.0)
    bsdf.inputs["Alpha"].default_value = alpha
    bsdf.inputs["Metallic"].default_value = 0.0
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["IOR"].default_value = 1.48
    bsdf.inputs["Specular IOR Level"].default_value = 0.85
    bsdf.inputs["Coat Weight"].default_value = coat
    bsdf.inputs["Coat Roughness"].default_value = 0.04
    if emission_color and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission_color[:3], 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def build_solid_material(name, color, metallic=0.1, roughness=0.35):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*color[:3], 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    return mat


def build_materials():
    mats = {}
    mats["orange"] = build_plastic_material(
        "Mat_OrangeToyPlastic",
        "tex_orange_plastic_albedo.png", "tex_orange_plastic_rough.png", "tex_orange_plastic_bump.png",
        coat_weight=0.65, bump_strength=0.06, uv_scale=(2.2, 2.2, 1.0),
    )
    mats["orange_grip"] = build_plastic_material(
        "Mat_OrangeRubberGrip",
        "tex_orange_grip_albedo.png", "tex_orange_grip_rough.png", "tex_orange_grip_bump.png",
        coat_weight=0.18, bump_strength=0.22, uv_scale=(4.0, 4.0, 1.0),
    )
    mats["lime"] = build_plastic_material(
        "Mat_LimeToyPlastic",
        "tex_lime_plastic_albedo.png", "tex_lime_plastic_rough.png", "tex_lime_plastic_bump.png",
        coat_weight=0.60, bump_strength=0.06, uv_scale=(2.4, 2.4, 1.0),
    )
    mats["yellow"] = build_plastic_material(
        "Mat_YellowNozzlePlastic",
        "tex_yellow_nozzle_albedo.png", "tex_yellow_nozzle_rough.png", "tex_yellow_nozzle_bump.png",
        coat_weight=0.72, bump_strength=0.05, uv_scale=(2.6, 2.6, 1.0),
    )
    mats["screw"] = build_plastic_material(
        "Mat_StainlessScrews",
        "tex_stainless_albedo.png", "tex_stainless_rough.png", None,
        metallic_val=0.88, coat_weight=0.15, uv_scale=(4.0, 4.0, 1.0),
    )
    mats["screw_slot"] = build_solid_material("Mat_ScrewSlotDark", (0.14, 0.16, 0.20), metallic=0.6, roughness=0.5)
    # Deep vibrant electric cyan-blue acrylic shell (ST_Glass_ prefix auto-enables alpha in Project Delta!)
    mats["cyan_glass"] = build_translucent_material(
        "ST_Glass_CyanPlastic",
        color=(0.005, 0.36, 0.98),
        alpha=0.40,
        roughness=0.07,
        coat=1.0,
        emission_color=(0.004, 0.24, 0.78),
        emission_strength=0.14,
        backface_cull=True,
    )
    # Rich electric cobalt-cyan for translucent grip/frame walls
    mats["cyan_frame"] = build_translucent_material(
        "ST_Glass_CyanFrame",
        color=(0.004, 0.28, 0.94),
        alpha=0.62,
        roughness=0.09,
        coat=0.95,
        emission_color=(0.003, 0.18, 0.68),
        emission_strength=0.12,
        backface_cull=True,
    )
    # Deep rich sapphire-azure liquid water inside tank!
    mats["water_liquid"] = build_translucent_material(
        "ST_Glass_WaterLiquid",
        color=(0.003, 0.22, 0.84),
        alpha=0.80,
        roughness=0.05,
        coat=1.0,
        emission_color=(0.005, 0.22, 0.76),
        emission_strength=0.22,
        backface_cull=True,
    )
    # Bright luminous electric-cyan wavy meniscus top surface!
    mats["water_surface"] = build_translucent_material(
        "ST_Glass_WaterMeniscus",
        color=(0.08, 0.74, 1.00),
        alpha=0.88,
        roughness=0.04,
        coat=1.0,
        emission_color=(0.08, 0.66, 1.00),
        emission_strength=0.42,
        backface_cull=False,
    )
    # Frosted translucent white intake suction straw
    mats["straw_white"] = build_translucent_material(
        "ST_Glass_SuctionStraw",
        color=(0.82, 0.94, 1.00),
        alpha=0.72,
        roughness=0.26,
        coat=0.4,
        emission_color=(0.55, 0.78, 0.95),
        emission_strength=0.25,
        backface_cull=True,
    )
    # Bright glossy air bubbles floating in tank
    mats["bubbles"] = build_translucent_material(
        "ST_Glass_AirBubbles",
        color=(0.76, 0.95, 1.00),
        alpha=0.82,
        roughness=0.04,
        coat=1.0,
        emission_color=(0.45, 0.85, 1.00),
        emission_strength=0.55,
        backface_cull=True,
    )
    # Internal valve gray/teal mechanical parts visible through translucent front & grip!
    mats["inner_mech"] = build_solid_material("Mat_InternalValveMech", (0.34, 0.44, 0.54), metallic=0.25, roughness=0.35)
    mats["inner_teal"] = build_solid_material("Mat_InternalFeedTube", (0.28, 0.76, 0.68), metallic=0.10, roughness=0.25)
    mats["bore_dark"] = build_solid_material("Mat_NozzleHoleDark", (0.08, 0.05, 0.04), metallic=0.1, roughness=0.7)
    return mats


# ---------------------------------------------------------------------------
# BMesh Geometry & UV Helpers
# ---------------------------------------------------------------------------

def assign_box_uvs(bm, uv_layer, faces, scale=5.0):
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


def add_beveled_box(bm, uv_layer, center, size, mat_idx, bevel_width=0.0035,
                    bevel_segs=2, rot_euler=(0.0, 0.0, 0.0), uv_scale=5.0, smooth=True):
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
                            bevel_w=0.0032, bevel_segs=3, uv_scale=5.0, smooth=True):
    """Extrude a contoured 2D (Y, Z) shape along X with plump rounded toy-plastic bevels!"""
    prev_faces = set(bm.faces)
    v_left = [bm.verts.new((x_min, p[0], p[1])) for p in yz_pts]
    v_right = [bm.verts.new((x_max, p[0], p[1])) for p in yz_pts]
    n = len(yz_pts)
    faces = [
        bm.faces.new(list(reversed(v_left))),
        bm.faces.new(v_right),
    ]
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


def add_lathed_y(bm, uv_layer, center_xz, profile_yr, segments, mat_idx, cap_back=True, cap_front=True, uv_scale=5.0):
    """
    Revolve a smooth (y, radius) profile around the Y axis centered at (cx, cz).
    Perfect for smooth domed Super-Soaker capsule tanks, necks, and tapered nozzles!
    """
    prev_faces = set(bm.faces)
    cx, cz = center_xz
    rings = []
    for y, r in profile_yr:
        ring = []
        for i in range(segments):
            ang = 2.0 * math.pi * i / segments
            ring.append(bm.verts.new((cx + math.cos(ang) * r, y, cz + math.sin(ang) * r)))
        rings.append(ring)

    for k in range(len(rings) - 1):
        for i in range(segments):
            j = (i + 1) % segments
            bm.faces.new((rings[k][i], rings[k + 1][i], rings[k + 1][j], rings[k][j]))

    if cap_back:
        bm.faces.new(list(reversed(rings[0])))
    if cap_front:
        bm.faces.new(rings[-1])

    faces = [f for f in bm.faces if f not in prev_faces]
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    set_face_mat(faces, mat_idx, smooth=True)
    assign_box_uvs(bm, uv_layer, faces, scale=uv_scale)
    return faces


def add_cylinder_y(bm, uv_layer, center, r_back, r_front, length, segments, mat_idx,
                   bevel_cap=0.002, bevel_segs=2, cap_ends=True, uv_scale=5.0, smooth=True):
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
                      rot_euler=(0.0, 0.0, 0.0), bevel_cap=0.002, bevel_segs=2,
                      cap_ends=True, uv_scale=5.0, smooth=True):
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


def add_pipe_sweep(bm, uv_layer, points, radius, segments, mat_idx, uv_scale=6.0, smooth=True):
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
        ring = [bm.verts.new(p + (side * math.cos(2.0 * math.pi * s / segments) + up * math.sin(2.0 * math.pi * s / segments)) * radius) for s in range(segments)]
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


def add_bar_sweep(bm, uv_layer, points, width_x, thick_z, mat_idx, bevel_w=0.0025, uv_scale=5.0):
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
        rings.append([
            bm.verts.new(p + Vector((-hx, 0, 0)) - nrm * ht),
            bm.verts.new(p + Vector((+hx, 0, 0)) - nrm * ht),
            bm.verts.new(p + Vector((+hx, 0, 0)) + nrm * ht),
            bm.verts.new(p + Vector((-hx, 0, 0)) + nrm * ht),
        ])
    for r in range(len(rings) - 1):
        for s in range(4):
            sn = (s + 1) % 4
            bm.faces.new((rings[r][s], rings[r + 1][s], rings[r + 1][sn], rings[r][sn]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    faces = [f for f in bm.faces if f not in prev_faces]
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    if bevel_w > 0.0:
        long_edges = [bm.edges.get((rings[r][s], rings[r + 1][s])) for r in range(len(rings) - 1) for s in range(4)]
        long_edges = [e for e in long_edges if e]
        bmesh.ops.bevel(bm, geom=long_edges, offset=bevel_w, segments=2, profile=0.5, affect="EDGES", clamp_overlap=True)
    faces = [f for f in bm.faces if f not in prev_faces]
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    set_face_mat(faces, mat_idx, smooth=True)
    assign_box_uvs(bm, uv_layer, faces, scale=uv_scale)
    return faces


def add_slotted_screw(bm, uv_layer, pos, side="+X", radius=0.0052, depth=0.0030,
                      mat_head=0, mat_slot=1, slot_angle_deg=35.0):
    sx = 1.0 if side == "+X" else -1.0
    rot_y = math.radians(90.0) if sx > 0 else math.radians(-90.0)
    add_cylinder_axis(
        bm, uv_layer, pos, radius, radius * 0.90, depth, 16, mat_head,
        rot_euler=(0.0, rot_y, 0.0), bevel_cap=radius * 0.25, bevel_segs=1, uv_scale=12.0
    )
    slot_pos = Vector(pos) + Vector((sx * (depth * 0.45), 0.0, 0.0))
    add_beveled_box(
        bm, uv_layer, slot_pos, (0.0014, radius * 1.55, radius * 0.28), mat_idx=mat_slot,
        bevel_width=0.0002, bevel_segs=1, rot_euler=(math.radians(slot_angle_deg), 0.0, 0.0), uv_scale=12.0
    )


def finalize_object(name, bm, mat_list, pivot_world=(0.0, 0.0, 0.0), parent=None, col=None, parent_world_pos=(0.0, 0.0, 0.0)):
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
# Strategic Water Pistol Part Builders (10 Modular Pieces!)
# ---------------------------------------------------------------------------

def build_body_tank_shell(mats, root, col):
    """
    Translucent Glossy Cyan-Blue Tank & Barrel Shrouds + Internal Plumbing:
    - Rounded capsule/pill-shaped rear translucent water tank (Y = -0.190 .. +0.072)
    - Threaded top filler neck collar
    - Sculpted translucent upper carry/reinforcement fin bridge sloping forward
    - Internal curved frosted-white intake suction straw (clearly visible through tank!)
    - Translucent front upper pressure chamber (Y = +0.120 .. +0.232) with internal teal feed tube & valve cone
    - Translucent lower cylindrical pump guide tube (Y = +0.025 .. +0.228) + front orange end plug
    """
    mat_list = [
        mats["cyan_glass"],  # 0 (crystal-clear cyan tank & shrouds)
        mats["cyan_frame"],  # 1 (slightly denser cyan upper fin & structural flanges)
        mats["straw_white"], # 2 (frosted translucent white intake suction straw)
        mats["inner_teal"],  # 3 (internal water pressure pipe)
        mats["inner_mech"],  # 4 (internal front nozzle valve ring)
        mats["orange"],      # 5 (front lower pump end plug)
    ]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    # 1. Rounded Translucent Cyan Pill-Capsule Main Water Tank (Y = -0.190 .. +0.072, Z_TANK = +0.068, R = 0.047)
    tank_prof = [
        (-0.190, 0.018),
        (-0.186, 0.032),
        (-0.178, 0.041),
        (-0.165, 0.0465),
        (-0.150, 0.0475),
        ( 0.042, 0.0475),
        ( 0.058, 0.0450),
        ( 0.069, 0.0380),
        ( 0.074, 0.0300),
    ]
    add_lathed_y(bm, uv, (0.0, Z_TANK), tank_prof, segments=32, mat_idx=0, uv_scale=4.0)

    # Threaded translucent cyan bottle filler neck under top cap (Y = -0.110, Z = +0.106 .. +0.125)
    add_cylinder_axis(bm, uv, (0.0, -0.110, 0.115), 0.024, 0.022, 0.018, 24, 0, bevel_cap=0.0025)

    # 2. Sculpted Translucent Cyan Top Carry/Reinforcement Bridge Fin (Y = -0.025 .. +0.120, Z = +0.095 .. +0.130)
    fin_yz = [
        (-0.028, 0.092),
        ( 0.120, 0.088),
        ( 0.076, 0.129),
        (-0.028, 0.129),
    ]
    add_extruded_yz_polygon(bm, uv, fin_yz, -0.022, 0.022, mat_idx=1, bevel_w=0.0045, bevel_segs=3)

    # 3. Internal Curved Frosted-White Intake Suction Straw (drops from top cap down-forward into bottom of tank!)
    p0 = Vector((0.0, -0.110, 0.118))
    p1 = Vector((0.0, -0.110, 0.068))
    p2 = Vector((0.0, -0.095, 0.034))
    p3 = Vector((0.0, -0.065, 0.020))
    straw_pts = []
    for i in range(18):
        t = i / 17.0
        mt = 1.0 - t
        straw_pts.append((mt**3) * p0 + 3 * (mt**2) * t * p1 + 3 * mt * (t**2) * p2 + (t**3) * p3)
    add_pipe_sweep(bm, uv, straw_pts, radius=0.0062, segments=14, mat_idx=2, uv_scale=8.0)

    # 4. Translucent Cyan Front Upper Pressure Chamber / Nose Shroud (Y = +0.065 .. +0.232, Z_BARREL = +0.056)
    front_prof = [
        (0.065, 0.034),
        (0.145, 0.039),
        (0.218, 0.039),
        (0.228, 0.036),
        (0.233, 0.028),
    ]
    add_lathed_y(bm, uv, (0.0, Z_BARREL), front_prof, segments=32, mat_idx=0, uv_scale=4.5)

    # Internal visible teal water feed tube & front nozzle pressure valve cone INSIDE the translucent front shroud!
    add_cylinder_y(bm, uv, (0.0, 0.148, Z_BARREL), 0.0075, 0.0075, 0.145, 16, 3, bevel_cap=0.001)
    add_cylinder_y(bm, uv, (0.0, 0.205, Z_BARREL), 0.014, 0.020, 0.016, 20, 4, bevel_cap=0.002)
    add_cylinder_y(bm, uv, (0.0, 0.220, Z_BARREL), 0.024, 0.022, 0.012, 20, 5, bevel_cap=0.002)

    # 5. Translucent Lower Cylindrical Pump Guide Tube (Y = +0.015 .. +0.226, Z_PUMP = -0.020, R = 0.024)
    # Plus sculpted translucent bridge web joining upper barrel to lower pump cylinder!
    add_cylinder_y(bm, uv, (0.0, 0.120, Z_PUMP), 0.0245, 0.0245, 0.212, 26, 0, bevel_cap=0.003, bevel_segs=2)
    # Recessed translucent web housing above lower pump tube
    add_beveled_box(bm, uv, (0.0, 0.130, 0.014), (0.042, 0.185, 0.040), mat_idx=1, bevel_width=0.004, bevel_segs=2)
    # Small glossy orange pump end-cap plug sticking slightly out the front of the lower tube!
    add_cylinder_y(bm, uv, (0.0, 0.230, Z_PUMP), 0.0145, 0.0125, 0.014, 20, 5, bevel_cap=0.0025)

    return finalize_object("Body_Tank_Shell", bm, mat_list, pivot_world=(0.0, 0.0, Z_TANK), parent=root, col=col)


def build_body_orange_shell(mats, root, col):
    """
    Sculpted Glossy Safety-Orange Main Shell Armor + Neon Lime-Green Accents:
    - Vertical orange tank clamp arch with embossed circular wave/"F" badge medallion on both sides!
    - Sweeping glossy orange side armor wrapping forward into the front barrel hood
    - 3 bold sculpted neon lime-green hood ribs along the front top arch
    - Stubby glossy orange trapezoid front iron sight
    - Scalloped neon lime-green lower side trim rail with 5 cutouts
    - Under-receiver angular orange skirt + glossy orange trigger guard
    - Crisp bright stainless slotted assembly screws!
    """
    mat_list = [
        mats["orange"],     # 0
        mats["lime"],       # 1
        mats["screw"],      # 2
        mats["screw_slot"], # 3
    ]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    # 1. Rear Tank Seat Flange Shelf (horizontal orange collar separating tank from blue grip neck!)
    add_beveled_box(bm, uv, (0.0, -0.102, 0.019), (0.056, 0.088, 0.008), mat_idx=0, bevel_width=0.0025, bevel_segs=2)

    # 2. UNIFIED Sculpted Vertical Tank Clamp Arch + Sweeping Mid-Body Flank & Front Barrel Hood!
    # Single continuous contoured orange armor piece on each side (ZERO step seam between clamp and barrel flank!)
    unified_shell_yz = [
        (-0.068,  0.016),
        ( 0.048,  0.016),
        ( 0.064,  0.036),
        ( 0.172,  0.036),
        ( 0.186,  0.098),
        ( 0.118,  0.102),
        ( 0.096,  0.056),
        ( 0.004,  0.054),
        (-0.008,  0.095),
        (-0.018,  0.130),
        (-0.048,  0.130),
        (-0.060,  0.106),
        (-0.048,  0.058),
        (-0.068,  0.042),
    ]
    for sx in (1.0, -1.0):
        x0, x1 = (0.034, 0.0525) if sx > 0 else (-0.0525, -0.034)
        add_extruded_yz_polygon(bm, uv, unified_shell_yz, x0, x1, mat_idx=0, bevel_w=0.0042, bevel_segs=3)
    # Top arch bridge over the tank connecting left & right clamp flanks
    add_beveled_box(bm, uv, (0.0, -0.033, 0.123), (0.096, 0.034, 0.018), mat_idx=0, bevel_width=0.0045, bevel_segs=3)

    # Molded Circular Badge Medallion + Stylized Raised Emblem on BOTH sides of clamp arch!
    for sx in (1.0, -1.0):
        rot_y = math.radians(90.0) if sx > 0 else math.radians(-90.0)
        bx = sx * 0.0535
        by, bz = -0.025, 0.064
        add_cylinder_axis(bm, uv, (bx, by, bz), 0.0155, 0.0145, 0.004, 22, 0, rot_euler=(0.0, rot_y, 0.0), bevel_cap=0.0012)
        add_beveled_box(bm, uv, (bx + sx * 0.0018, by + 0.002, bz + 0.005), (0.0026, 0.013, 0.0032), mat_idx=0, bevel_width=0.0006, bevel_segs=1)
        add_beveled_box(bm, uv, (bx + sx * 0.0018, by - 0.004, bz - 0.001), (0.0026, 0.0035, 0.013), mat_idx=0, bevel_width=0.0006, bevel_segs=1, rot_euler=(math.radians(-16.0), 0.0, 0.0))
        add_beveled_box(bm, uv, (bx + sx * 0.0018, by + 0.001, bz - 0.001), (0.0026, 0.009, 0.0030), mat_idx=0, bevel_width=0.0006, bevel_segs=1)

    # Top curved orange hood bridge wrapping smoothly over front barrel (Y = +0.112 .. +0.186, Z = +0.088 .. +0.104)
    add_beveled_box(bm, uv, (0.0, 0.149, 0.095), (0.094, 0.072, 0.018), mat_idx=0, bevel_width=0.0055, bevel_segs=3)

    # 3 Bold Sculpted Neon Lime-Green Hood Accent Ribs inlaid across the orange front hood!
    for i in range(3):
        ry = 0.123 + i * 0.015
        rib_yz = [
            (ry - 0.005, 0.056),
            (ry + 0.004, 0.056),
            (ry + 0.012, 0.103),
            (ry + 0.003, 0.103),
        ]
        add_extruded_yz_polygon(bm, uv, rib_yz, -0.054, 0.054, mat_idx=1, bevel_w=0.0022, bevel_segs=2)

    # Cute Stubby Glossy Orange Front Iron Sight on top front edge
    sight_yz = [
        (0.184, 0.090),
        (0.216, 0.090),
        (0.208, 0.108),
        (0.188, 0.110),
    ]
    add_extruded_yz_polygon(bm, uv, sight_yz, -0.014, 0.014, mat_idx=0, bevel_w=0.0026, bevel_segs=2)

    # 4. Scalloped Neon Lime-Green Side Trim Strip tucked right under the orange mid-body flank!
    lime_trim_yz = [
        (0.052, 0.018),
        (0.166, 0.018),
        (0.172, 0.036),
        (0.062, 0.036),
    ]
    add_extruded_yz_polygon(bm, uv, lime_trim_yz, -0.0485, 0.0485, mat_idx=1, bevel_w=0.0028, bevel_segs=2)
    for i in range(5):
        sy = 0.088 + i * 0.0155
        add_beveled_box(bm, uv, (0.0, sy, 0.022), (0.0985, 0.0085, 0.010), mat_idx=1, bevel_width=0.0018, bevel_segs=2)

    # 5. Lower Orange Receiver Skirt & Angular Glossy Trigger Guard (connects seamlessly into grip front!)
    skirt_yz = [
        (-0.068,  0.018),
        ( 0.048,  0.018),
        ( 0.032, -0.036),
        ( 0.004, -0.036),
        (-0.006, -0.010),
        (-0.068, -0.010),
    ]
    add_extruded_yz_polygon(bm, uv, skirt_yz, -0.044, 0.044, mat_idx=0, bevel_w=0.0038, bevel_segs=3)

    # Sweeping glossy orange Trigger Guard bar plugging cleanly into front of blue grip frame!
    tguard_pts = [
        (0.0,  0.016, -0.030),
        (0.0, -0.002, -0.058),
        (0.0, -0.088, -0.058),
    ]
    add_bar_sweep(bm, uv, tguard_pts, width_x=0.028, thick_z=0.010, mat_idx=0, bevel_w=0.0032)

    # 6. Crisp Stainless Slotted Assembly Screws on BOTH sides (clear of all bevel seams!)
    for side in ("+X", "-X"):
        sx = 1.0 if side == "+X" else -1.0
        add_slotted_screw(bm, uv, (sx * 0.0448, -0.052,  0.001), side=side, radius=0.0050, depth=0.0028, mat_head=2, mat_slot=3, slot_angle_deg=35)
        add_slotted_screw(bm, uv, (sx * 0.0448,  0.016, -0.016), side=side, radius=0.0056, depth=0.0030, mat_head=2, mat_slot=3, slot_angle_deg=42)
        add_slotted_screw(bm, uv, (sx * 0.0532,  0.166,  0.056), side=side, radius=0.0048, depth=0.0026, mat_head=2, mat_slot=3, slot_angle_deg=-35)

    return finalize_object("Body_Orange_Shell", bm, mat_list, pivot_world=(0.0, 0.030, 0.045), parent=root, col=col)


def build_body_grip_assembly(mats, root, col):
    """
    Translucent Cyan-Blue Grip Skeleton + Sculpted Textured Orange Ergonomic Palm Backstrap & Heel:
    - Transparent cyan-blue neck below rear tank (revealing internal valve mechanism!)
    - Angled translucent cyan grip core (~24° rake back)
    - Contoured pebbled rubberized orange palm backstrap curving snugly down the rear spine
    - Chunky beveled orange grip pommel/heel cap!
    """
    mat_list = [
        mats["cyan_frame"],  # 0 (translucent cyan grip frame)
        mats["orange_grip"], # 1 (pebbled rubberized orange palm grip)
        mats["orange"],      # 2 (glossy orange pommel heel)
        mats["inner_mech"],  # 3 (visible internal valve body inside translucent neck!)
    ]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    # 1. Translucent Cyan Rear Upper Frame Neck & Angled Pistol Grip Core!
    grip_frame_yz = [
        (-0.144,  0.016),
        (-0.046,  0.016),
        (-0.046, -0.012),
        (-0.068, -0.022),
        (-0.072, -0.064),
        (-0.098, -0.130),
        (-0.144, -0.114),
        (-0.118, -0.040),
        (-0.128, -0.006),
        (-0.144,  0.002),
    ]
    add_extruded_yz_polygon(bm, uv, grip_frame_yz, -0.022, 0.022, mat_idx=0, bevel_w=0.0045, bevel_segs=3)

    # Visible internal mechanical valve block tucked inside the translucent cyan upper grip neck!
    add_beveled_box(bm, uv, (0.0, -0.076, -0.001), (0.024, 0.026, 0.022), mat_idx=3, bevel_width=0.0025, bevel_segs=1)

    # 2. Contoured Pebbled Orange Ergonomic Palm Backstrap curving seamlessly ALL THE WAY down into heel!
    strap_yz = [
        (-0.122, -0.006),
        (-0.104, -0.012),
        (-0.096, -0.036),
        (-0.126, -0.118),
        (-0.154, -0.114),
        (-0.140, -0.062),
        (-0.120, -0.034),
    ]
    add_extruded_yz_polygon(bm, uv, strap_yz, -0.0245, 0.0245, mat_idx=1, bevel_w=0.0055, bevel_segs=3, uv_scale=6.0)

    # 3. Chunky Glossy Orange Beveled Grip Heel / Pommel Cap seamlessly joined to backstrap!
    heel_yz = [
        (-0.156, -0.106),
        (-0.094, -0.130),
        (-0.099, -0.146),
        (-0.160, -0.122),
    ]
    add_extruded_yz_polygon(bm, uv, heel_yz, -0.0255, 0.0255, mat_idx=2, bevel_w=0.0042, bevel_segs=3)

    return finalize_object("Body_Grip_Assembly", bm, mat_list, pivot_world=(0.0, -0.102, -0.055), parent=root, col=col)


# ---------------------------------------------------------------------------
# Articulated Strategic Animated Pieces (7 Moving Parts!)
# ---------------------------------------------------------------------------

def build_anim_water_liquid(mats, root, col):
    """
    STRATEGIC PIECE 1: Scale_Water_Liquid (DIEGETIC AMMO GAUGE + SLOSH!)
    - Exact mechanical pivot at tank floor center: (0.0, -0.058, +0.024)
    - Real 3D liquid volume molded snugly inside the translucent pill tank (3.5mm inset -> zero Z-fighting!)
      with a sculpted rippling 3D wavy meniscus top surface!
    - Scale Z from 1.0 (full 20/20 ammo) down to 0.08 (empty) AND tilt X/Y for dynamic water sloshing!
    """
    mat_list = [mats["water_liquid"], mats["water_surface"]]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    # Build a smooth cylindrical-bottom liquid mesh from y=-0.180 to y=+0.062 with wavy top meniscus!
    y_slices = 24
    arc_pts = 18  # points across bottom circular arc from right (+X) -> bottom (-Z) -> left (-X)
    y0, y1 = -0.180, 0.062
    r_max = 0.0428

    def tank_radius_at_y(y):
        if y < -0.155:
            t = max(0.0, (y - y0) / (-0.155 - y0))
            return r_max * (0.48 + 0.52 * math.sqrt(t))
        if y > 0.038:
            t = max(0.0, (y1 - y) / (y1 - 0.038))
            return r_max * (0.62 + 0.38 * math.sqrt(t))
        return r_max

    def water_top_z(y, x):
        # Gentle stylized liquid meniscus wave (~65% tank height = Z_TANK + 0.009)
        return (Z_TANK + 0.0085) + 0.0028 * math.sin(y * 38.0) + 0.0014 * math.cos(y * 65.0 + x * 40.0)

    rings = []
    for iy in range(y_slices + 1):
        y = y0 + (y1 - y0) * (iy / float(y_slices))
        r = tank_radius_at_y(y)
        z_top_mid = water_top_z(y, 0.0)
        # Angle at which horizontal plane z_top_mid intersects cylinder circle (cz=Z_TANK, radius=r)
        sin_top = max(-0.85, min(0.85, (z_top_mid - Z_TANK) / max(r, 1e-4)))
        ang_top = math.asin(sin_top)  # on +X side; -X side is pi - ang_top
        # Bottom arc goes from +X top (ang_top) down through -pi/2 (bottom) to -X top (-pi - ang_top)
        a_start = ang_top
        a_end = -math.pi - ang_top

        ring = []
        # Bottom curved wetted tank wall
        for ia in range(arc_pts + 1):
            ang = a_start + (a_end - a_start) * (ia / float(arc_pts))
            vx = math.cos(ang) * r
            vz = Z_TANK + math.sin(ang) * r
            ring.append(bm.verts.new((vx, y, vz)))
        # Top rippling meniscus surface chords going back from -X to +X (5 interior wave points!)
        x_left = math.cos(a_end) * r
        x_right = math.cos(a_start) * r
        top_steps = 5
        for it in range(1, top_steps):
            frac = it / float(top_steps)
            vx = x_left + (x_right - x_left) * frac
            vz = water_top_z(y, vx)
            ring.append(bm.verts.new((vx, y, vz)))
        rings.append(ring)

    n_ring = len(rings[0])
    body_faces = []
    top_faces = []
    for k in range(len(rings) - 1):
        for i in range(n_ring):
            j = (i + 1) % n_ring
            f = bm.faces.new((rings[k][i], rings[k + 1][i], rings[k + 1][j], rings[k][j]))
            # Indices >= arc_pts correspond to the wavy top meniscus surface!
            if i >= arc_pts:
                top_faces.append(f)
            else:
                body_faces.append(f)

    # Cap back and front ends
    f_back = bm.faces.new(list(reversed(rings[0])))
    f_front = bm.faces.new(rings[-1])
    body_faces.extend([f_back, f_front])

    all_faces = body_faces + top_faces
    bmesh.ops.recalc_face_normals(bm, faces=all_faces)
    set_face_mat(body_faces, 0, smooth=True)
    set_face_mat(top_faces, 1, smooth=True)
    assign_box_uvs(bm, uv, all_faces, scale=5.0)

    return finalize_object("Scale_Water_Liquid", bm, mat_list, pivot_world=(0.0, -0.058, 0.025), parent=root, col=col)


def build_anim_water_bubbles(mats, root, col):
    """
    STRATEGIC PIECE 2: Anim_Water_Bubbles
    - Exact pivot at tank center: (0.0, -0.070, +0.052)
    - 14 glossy floating translucent air bubbles visible inside the liquid water!
    """
    mat_list = [mats["bubbles"]]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    bubble_specs = [
        # (x, y, z, radius) — distributed near both +X and -X outer halves so they sparkle from both sides!
        ( 0.026, -0.145, 0.056, 0.0046),
        ( 0.028, -0.132, 0.044, 0.0032),
        ( 0.022, -0.120, 0.066, 0.0052),
        ( 0.029, -0.095, 0.052, 0.0038),
        ( 0.024, -0.078, 0.068, 0.0044),
        ( 0.026, -0.012, 0.060, 0.0036),
        ( 0.024,  0.018, 0.066, 0.0048),
        ( 0.020,  0.036, 0.054, 0.0032),
        (-0.026, -0.142, 0.054, 0.0045),
        (-0.028, -0.118, 0.064, 0.0050),
        (-0.024, -0.092, 0.046, 0.0036),
        (-0.026, -0.072, 0.066, 0.0042),
        (-0.024,  0.012, 0.062, 0.0046),
        (-0.022,  0.034, 0.052, 0.0034),
    ]
    for bx, by, bz, br in bubble_specs:
        prev = set(bm.faces)
        bmesh.ops.create_icosphere(bm, subdivisions=2, radius=br, matrix=Matrix.Translation((bx, by, bz)))
        bf = [f for f in bm.faces if f not in prev]
        set_face_mat(bf, 0, smooth=True)
        assign_box_uvs(bm, uv, bf, scale=15.0)

    return finalize_object("Anim_Water_Bubbles", bm, mat_list, pivot_world=(0.0, -0.070, 0.052), parent=root, col=col)


def build_anim_tank_cap(mats, root, col):
    """
    STRATEGIC PIECE 3: Rot_Cap_TankLid
    - Exact vertical rotation axis on top filler neck: (0.0, -0.110, +0.122)
    - Iconic glossy orange domed screw cap + neon lime-green base collar & 14 alternating vertical grip ribs!
    - Rotates around Blender Z (Godot Y) + lifts +Z to unscrew for water refill!
    """
    mat_list = [mats["orange"], mats["lime"]]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    cy = -0.110
    # Neon lime-green lower collar ring
    add_cylinder_axis(bm, uv, (0.0, cy, 0.124), 0.027, 0.027, 0.007, 28, 1, bevel_cap=0.002)
    # Glossy orange main screw cap body & domed top
    add_cylinder_axis(bm, uv, (0.0, cy, 0.134), 0.026, 0.0245, 0.017, 28, 0, bevel_cap=0.0045, bevel_segs=3)
    # 14 Crisp neon lime-green vertical grip flutes around the cap rim (exact reference detail!)
    n_ribs = 14
    for i in range(n_ribs):
        ang = 2.0 * math.pi * i / n_ribs
        rx = math.cos(ang) * 0.0258
        ry = cy + math.sin(ang) * 0.0258
        add_beveled_box(
            bm, uv, (rx, ry, 0.132), (0.0042, 0.0045, 0.014), mat_idx=1,
            bevel_width=0.0012, bevel_segs=1, rot_euler=(0.0, 0.0, ang)
        )

    return finalize_object("Rot_Cap_TankLid", bm, mat_list, pivot_world=(0.0, cy, 0.122), parent=root, col=col)


def build_anim_pump_handle(mats, root, col):
    """
    STRATEGIC PIECE 4: Slide_Pump_Handle
    - Exact slide axis on lower pump cylinder centerline: (0.0, +0.164, Z_PUMP)
    - Slides smoothly along Blender Y (Godot -Z) by -0.088m to pump-pressurize the water blaster!
    - Includes chunky neon lime-green ribbed ergonomic pump grip (4 bold vertical finger ridges + front corner bolt)
      AND the visible internal orange plunger shaft & piston head riding INSIDE the clear cyan pump tube!!
    """
    mat_list = [mats["lime"], mats["orange"], mats["inner_mech"]]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    # 1. Chunky Sculpted Neon Lime-Green Pump Foregrip Body (Y = +0.114 .. +0.214, Z = -0.048 .. +0.006)
    pump_yz = [
        (0.114, -0.046),
        (0.214, -0.046),
        (0.214,  0.006),
        (0.134,  0.006),
        (0.114, -0.012),
    ]
    add_extruded_yz_polygon(bm, uv, pump_yz, -0.032, 0.032, mat_idx=0, bevel_w=0.0055, bevel_segs=3)

    # 4 Bold Sculpted Vertical Finger Grip Ridges along BOTH +X and -X sides!
    for i in range(4):
        gy = 0.140 + i * 0.0155
        add_beveled_box(bm, uv, (0.0, gy, -0.025), (0.070, 0.009, 0.028), mat_idx=0, bevel_width=0.0028, bevel_segs=2)

    # Molded circular fastener boss on front-top shoulder of pump grip (+X and -X)
    for sx in (1.0, -1.0):
        rot_y = math.radians(90.0) if sx > 0 else math.radians(-90.0)
        add_cylinder_axis(bm, uv, (sx * 0.0325, 0.200, -0.005), 0.0055, 0.0050, 0.003, 14, 0, rot_euler=(0.0, rot_y, 0.0), bevel_cap=0.001)

    # 2. Visible Internal Orange Plunger Shaft & Seal Head riding 100% INSIDE the clear cyan pump tube!
    # At rest spans Y = +0.095 .. +0.164 -> when pumped back -0.068m reaches Y = +0.027 (never exits rear of tube!)
    add_cylinder_y(bm, uv, (0.0, 0.130, Z_PUMP), 0.0075, 0.0075, 0.072, 16, 1, bevel_cap=0.001)
    add_cylinder_y(bm, uv, (0.0, 0.095, Z_PUMP), 0.0185, 0.0185, 0.010, 20, 2, bevel_cap=0.002)

    return finalize_object("Slide_Pump_Handle", bm, mat_list, pivot_world=(0.0, 0.164, Z_PUMP), parent=root, col=col)


def build_anim_trigger(mats, root, col):
    """
    STRATEGIC PIECE 5: Rot_Lever_Trigger
    - Exact mechanical pivot on internal upper trigger pin: (0.0, -0.048, -0.012)
    - Glossy safety-orange contoured finger trigger + visible internal orange/gray valve tab
      inside the translucent cyan grip neck!
    """
    mat_list = [mats["orange"], mats["inner_mech"]]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")

    trig_yz = [
        (-0.056, -0.010),
        (-0.030, -0.010),
        (-0.036, -0.030),
        (-0.032, -0.048),
        (-0.056, -0.046),
    ]
    add_extruded_yz_polygon(bm, uv, trig_yz, -0.010, 0.010, mat_idx=0, bevel_w=0.0028, bevel_segs=2)
    # Visible internal linkage arm rising slightly into the translucent cyan grip chamber
    add_beveled_box(bm, uv, (0.0, -0.048, -0.002), (0.012, 0.014, 0.018), mat_idx=1, bevel_width=0.0015, bevel_segs=1)

    return finalize_object("Rot_Lever_Trigger", bm, mat_list, pivot_world=(0.0, -0.048, -0.012), parent=root, col=col)


def build_anim_nozzle_assembly(mats, root, col):
    """
    STRATEGIC PIECES 6 & 7: Hierarchical Front Rotary Multi-Stream Nozzle!
    - Parent: `Rot_Nozzle_Selector` (pivoted on barrel centerline at (0, +0.232, Z_BARREL) -> rotates around Y!)
      - Chunky glossy orange cylindrical collar with 8 radial grip ribs
    - Child:  `Slide_Nozzle_Tip` (bright golden-yellow conical squirt tip with hollow dark pinhole, pulses on squirt!)
    """
    sel_piv = (0.0, 0.232, Z_BARREL)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    sel_mats = [mats["orange"], mats["yellow"]]

    # Main chunky orange rotary collar dome (Y = +0.230 .. +0.256)
    sel_prof = [
        (0.228, 0.0315),
        (0.234, 0.0330),
        (0.248, 0.0295),
        (0.256, 0.0235),
        (0.259, 0.0160),
    ]
    add_lathed_y(bm, uv, (0.0, Z_BARREL), sel_prof, segments=28, mat_idx=0, uv_scale=6.0)

    # 8 Bold radial grip flutes around the rotary selector collar (clearly readable when rotating!)
    for i in range(8):
        ang = 2.0 * math.pi * i / 8.0
        cx = math.cos(ang) * 0.0305
        cz = Z_BARREL + math.sin(ang) * 0.0305
        add_beveled_box(
            bm, uv, (cx, 0.242, cz), (0.0055, 0.019, 0.0065), mat_idx=0,
            bevel_width=0.0016, bevel_segs=1, rot_euler=(0.0, -ang, 0.0)
        )

    sel_obj = finalize_object("Rot_Nozzle_Selector", bm, sel_mats, pivot_world=sel_piv, parent=root, col=col)

    # Child: Bright golden-yellow tapered squirt nozzle tip (Y = +0.254 .. +0.275)
    tip_piv = (0.0, 0.256, Z_BARREL)
    bm_t = bmesh.new()
    uv_t = bm_t.loops.layers.uv.new("UVMap")
    tip_mats = [mats["yellow"], mats["bore_dark"]]

    tip_prof = [
        (0.250, 0.0145),
        (0.258, 0.0138),
        (0.273, 0.0092),
        (0.275, 0.0075),
    ]
    add_lathed_y(bm_t, uv_t, (0.0, Z_BARREL), tip_prof, segments=24, mat_idx=0, uv_scale=8.0)
    # Recessed dark squirt pinhole at exact tip
    add_cylinder_y(bm_t, uv_t, (0.0, 0.2745, Z_BARREL), 0.0042, 0.0042, 0.003, 16, 1, bevel_cap=0.0)

    tip_obj = finalize_object(
        "Slide_Nozzle_Tip", bm_t, tip_mats,
        pivot_world=tip_piv, parent=sel_obj, col=col, parent_world_pos=sel_piv
    )

    return sel_obj, tip_obj


# ---------------------------------------------------------------------------
# Standardized Gameplay & IK Sockets
# ---------------------------------------------------------------------------

def add_sockets(root, col):
    sockets = {
        "Socket_Muzzle":      ((0.0, 0.276, Z_BARREL), (0.0, 0.0, 0.0)),
        "Socket_Hand_Right":  ((0.0, -0.114, -0.068),  (math.radians(-24.0), 0.0, 0.0)),
        "Socket_Hand_Left":   ((0.0, 0.164, -0.025),   (0.0, 0.0, 0.0)),
        "Socket_Tank_Refill": ((0.0, -0.110, 0.130),   (0.0, 0.0, 0.0)),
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
# Multi-Clip NLA Animations (4 Game-Ready Clips!)
# ---------------------------------------------------------------------------

def build_animations(parts):
    """
    4 multi-object NLA clips exercising all 7 articulated pieces:
      - Fire_Squirt       (8 frames @ 30fps: trigger pull, nozzle squirt pulse, water slosh + bubble bob!)
      - Pump_Pressurize   (28 frames @ 30fps: Super-Soaker double-pump on Slide_Pump_Handle + heavy water slosh!)
      - Reload_Refill     (60 frames @ 30fps: top cap unscrews & lifts, water level fills 0.14->1.00 with rising bubbles, cap screws shut, single pump!)
      - Switch_NozzleMode (18 frames @ 30fps: rotary orange front nozzle selector clicks +90°!)
    """
    anim_keys = ["water", "bubbles", "cap", "pump", "trigger", "nozzle_sel", "nozzle_tip"]
    anim_objs = [parts[k] for k in anim_keys]
    rest = {o.name: (o.location.copy(), o.rotation_euler.copy(), o.scale.copy()) for o in anim_objs}

    def reset_all():
        for o in anim_objs:
            o.location = rest[o.name][0].copy()
            o.rotation_euler = rest[o.name][1].copy()
            o.scale = rest[o.name][2].copy()

    def record_clip(clip_name, keyframes_by_obj, end_frame):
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

    water = parts["water"]
    bub = parts["bubbles"]
    cap = parts["cap"]
    pump = parts["pump"]
    trig = parts["trigger"]
    nsel = parts["nozzle_sel"]
    ntip = parts["nozzle_tip"]

    # 1. Fire_Squirt (8 frames @ 30fps)
    record_clip("Fire_Squirt", {
        trig: [(1, (0, 0, 0), (0, 0, 0), (1, 1, 1)), (2, (0, 0, 0), (26, 0, 0), (1, 1, 1)), (5, (0, 0, 0), (18, 0, 0), (1, 1, 1)), (8, (0, 0, 0), (0, 0, 0), (1, 1, 1))],
        ntip: [(1, (0, 0, 0), (0, 0, 0), (1, 1, 1)), (2, (0, 0.004, 0), (0, 0, 0), (1.08, 1.12, 1.08)), (5, (0, -0.002, 0), (0, 0, 0), (0.97, 0.96, 0.97)), (8, (0, 0, 0), (0, 0, 0), (1, 1, 1))],
        water: [(1, (0, 0, 0), (0, 0, 0), (1, 1, 1.0)), (3, (0, 0, 0), (-5, 0, 0), (1, 1, 0.96)), (6, (0, 0, 0), (3, 0, 0), (1, 1, 0.96)), (8, (0, 0, 0), (0, 0, 0), (1, 1, 0.96))],
        bub: [(1, (0, 0, 0), (0, 0, 0), (1, 1, 1)), (4, (0, 0, 0.008), (0, 0, 0), (1, 1, 1)), (8, (0, 0, 0.002), (0, 0, 0), (1, 1, 1))],
    }, end_frame=8)

    # 2. Pump_Pressurize (28 frames @ 30fps — juicy double Super-Soaker pump, stays 100% inside clear tube!)
    record_clip("Pump_Pressurize", {
        pump: [
            (1,  (0,  0.0, 0),   (0, 0, 0), (1, 1, 1)),
            (6,  (0, -0.068, 0), (0, 0, 0), (1, 1, 1)),
            (12, (0,  0.0, 0),   (0, 0, 0), (1, 1, 1)),
            (18, (0, -0.068, 0), (0, 0, 0), (1, 1, 1)),
            (25, (0,  0.0, 0),   (0, 0, 0), (1, 1, 1)),
            (28, (0,  0.0, 0),   (0, 0, 0), (1, 1, 1)),
        ],
        water: [
            (1,  (0, 0, 0), (0, 0, 0),  (1, 1, 1)),
            (7,  (0, 0, 0), (-8, 0, 0), (1, 1, 1)),
            (13, (0, 0, 0), ( 7, 0, 0), (1, 1, 1)),
            (19, (0, 0, 0), (-8, 0, 0), (1, 1, 1)),
            (26, (0, 0, 0), ( 4, 0, 0), (1, 1, 1)),
            (28, (0, 0, 0), ( 0, 0, 0), (1, 1, 1)),
        ],
        bub: [
            (1,  (0, 0, 0.0),    (0, 0, 0), (1, 1, 1)),
            (8,  (0, 0, 0.010),  (0, 0, 0), (1, 1, 1)),
            (15, (0, 0, 0.002),  (0, 0, 0), (1, 1, 1)),
            (22, (0, 0, 0.011),  (0, 0, 0), (1, 1, 1)),
            (28, (0, 0, 0.0),    (0, 0, 0), (1, 1, 1)),
        ],
    }, end_frame=28)

    # 3. Reload_Refill (60 frames @ 30fps — unscrew cap, fill water level 0.14 -> 1.0, screw shut, pump!)
    record_clip("Reload_Refill", {
        cap: [
            (1,  (0, 0, 0.0),   (0, 0, 0),   (1, 1, 1)),
            (12, (0, 0, 0.036), (0, 0, 360), (1, 1, 1)),  # Unscrews & lifts!
            (38, (0, 0, 0.036), (0, 0, 360), (1, 1, 1)),
            (48, (0, 0, 0.0),   (0, 0, 0),   (1, 1, 1)),  # Screws shut!
            (60, (0, 0, 0.0),   (0, 0, 0),   (1, 1, 1)),
        ],
        water: [
            (1,  (0, 0, 0), (0, 0, 0),  (1, 1, 0.16)),    # Nearly empty tank
            (14, (0, 0, 0), (0, 0, 0),  (1, 1, 0.16)),
            (26, (0, 0, 0), (5, 0, 0),  (1, 1, 0.62)),    # Filling rapidly!
            (38, (0, 0, 0), (-4, 0, 0), (1, 1, 1.00)),    # Full!
            (54, (0, 0, 0), (-7, 0, 0), (1, 1, 1.00)),    # Slosh from pump
            (60, (0, 0, 0), (0, 0, 0),  (1, 1, 1.00)),
        ],
        bub: [
            (1,  (0, 0, -0.018), (0, 0, 0), (1, 1, 0.6)),
            (14, (0, 0, -0.018), (0, 0, 0), (1, 1, 0.6)),
            (30, (0, 0,  0.008), (0, 0, 0), (1, 1, 1.1)),
            (40, (0, 0,  0.002), (0, 0, 0), (1, 1, 1.0)),
            (60, (0, 0,  0.0),   (0, 0, 0), (1, 1, 1.0)),
        ],
        pump: [
            (1,  (0,  0.0, 0),   (0, 0, 0), (1, 1, 1)),
            (48, (0,  0.0, 0),   (0, 0, 0), (1, 1, 1)),
            (54, (0, -0.066, 0), (0, 0, 0), (1, 1, 1)),   # Final pressurizing pump!
            (60, (0,  0.0, 0),   (0, 0, 0), (1, 1, 1)),
        ],
    }, end_frame=60)

    # 4. Switch_NozzleMode (18 frames @ 30fps — tactile +90° rotary spray selector click!)
    record_clip("Switch_NozzleMode", {
        nsel: [
            (1,  (0, 0, 0), (0,  0, 0), (1, 1, 1)),
            (11, (0, 0, 0), (0, 96, 0), (1, 1, 1)),
            (15, (0, 0, 0), (0, 90, 0), (1, 1, 1)),
            (18, (0, 0, 0), (0, 90, 0), (1, 1, 1)),
        ],
    }, end_frame=18)

    reset_all()


# ---------------------------------------------------------------------------
# Studio Lighting & Verification Renders
# ---------------------------------------------------------------------------

def setup_studio_render_env():
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.eevee.taa_render_samples = 64
    scene.render.resolution_x = 1280
    scene.render.resolution_y = 720
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - High Contrast"
    scene.view_settings.exposure = 0.05

    world = bpy.data.worlds.new("StudioWorld")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.042, 0.044, 0.048, 1.0)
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

    # Bright studio key + backlit cool rim light so translucent cyan tank glows like concept art!
    add_area("Key_Light",   (1.00,  0.30,  0.85), (0.0, 0.03, 0.01), 58.0, 0.70, (1.00, 0.98, 0.94))
    add_area("Fill_Light",  (0.85, -0.70, -0.25), (0.0, 0.03, 0.01), 22.0, 0.95, (0.78, 0.90, 1.00))
    add_area("Back_Glow",   (-0.85, -0.10, 0.65), (0.0, 0.03, 0.03), 52.0, 0.75, (0.76, 0.93, 1.00))
    add_area("Side_Left",   (-1.00,  0.35, 0.35), (0.0, 0.03, 0.01), 28.0, 0.85, (0.96, 0.98, 1.00))

    cam_data = bpy.data.cameras.new("StudioCam")
    cam_obj = bpy.data.objects.new("StudioCam", cam_data)
    studio_col.objects.link(cam_obj)
    scene.camera = cam_obj
    return studio_col, cam_obj


def render_view(cam_obj, loc, target, filepath, ortho=False, ortho_scale=0.58, lens=52.0):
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

    # 1. Exact Right Side Rest Pose (1:1 comparison with reference concept art!)
    restore()
    render_view(cam_obj, (1.15, 0.04, 0.005), (0.0, 0.04, 0.005),
                os.path.join(RENDER_DIR, "wp_01_side_ref.png"), ortho=True, ortho_scale=0.56)

    # 2. Action / Pump & Refill Pose (cap unscrewed, water half-drained & sloshing, pump pulled -6.8cm cleanly inside tube!)
    restore()
    parts["cap"].location.z += 0.034
    parts["cap"].rotation_euler.z = math.radians(140.0)
    parts["water"].scale.z = 0.45
    parts["water"].rotation_euler.x = math.radians(-7.0)
    parts["pump"].location.y -= 0.068
    parts["trigger"].rotation_euler.x = math.radians(24.0)
    parts["nozzle_sel"].rotation_euler.y = math.radians(45.0)
    render_view(cam_obj, (1.15, 0.04, 0.015), (0.0, 0.04, 0.015),
                os.path.join(RENDER_DIR, "wp_02_side_action_pump_refill.png"), ortho=True, ortho_scale=0.60)

    # 3. Hero 3/4 Front-Right Perspective (shows translucent cyan front barrel, rotary orange nozzle, yellow tip, lime pump ribs, tank water & bubbles!)
    restore()
    render_view(cam_obj, (0.60, 0.50, 0.24), (0.0, 0.04, 0.005),
                os.path.join(RENDER_DIR, "wp_03_persp_front_34.png"), ortho=False, lens=50.0)

    # 4. Hero 3/4 Rear-Left Perspective (shows translucent rounded tank, suction straw, bubbles, ribbed cap, pebbled orange grip!)
    restore()
    render_view(cam_obj, (-0.64, -0.46, 0.24), (0.0, 0.02, 0.005),
                os.path.join(RENDER_DIR, "wp_04_persp_back_34.png"), ortho=False, lens=50.0)

    # 5. Exploded Strategic Parts View (all 10 modular/animated parts cleanly separated!)
    restore()
    parts["cap"].location.z += 0.072
    parts["tank"].location.z += 0.055
    parts["water"].location.z += 0.055
    parts["water"].location.y -= 0.135
    parts["bubbles"].location.z += 0.080
    parts["bubbles"].location.y -= 0.135
    parts["grip"].location.z -= 0.068
    parts["grip"].location.y -= 0.032
    parts["trigger"].location.z -= 0.048
    parts["trigger"].rotation_euler.x = math.radians(24.0)
    parts["pump"].location.z -= 0.068
    parts["pump"].location.y += 0.040
    parts["nozzle_sel"].location.y += 0.088
    parts["nozzle_tip"].location.y += 0.045
    render_view(cam_obj, (1.06, 0.36, 0.30), (0.0, 0.02, 0.00),
                os.path.join(RENDER_DIR, "wp_05_exploded_parts.png"), ortho=False, lens=46.0)

    restore()


# ---------------------------------------------------------------------------
# Main Pipeline
# ---------------------------------------------------------------------------

def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = 30

    weapon_col = bpy.data.collections.new("WaterPistol_Weapon")
    scene.collection.children.link(weapon_col)

    mats = build_materials()

    root = bpy.data.objects.new("WaterPistol_Root", None)
    root.empty_display_type = "PLAIN_AXES"
    root.empty_display_size = 0.06
    weapon_col.objects.link(root)

    nozzle_sel, nozzle_tip = build_anim_nozzle_assembly(mats, root, weapon_col)

    parts = {
        "tank":       build_body_tank_shell(mats, root, weapon_col),
        "shell":      build_body_orange_shell(mats, root, weapon_col),
        "grip":       build_body_grip_assembly(mats, root, weapon_col),
        "water":      build_anim_water_liquid(mats, root, weapon_col),
        "bubbles":    build_anim_water_bubbles(mats, root, weapon_col),
        "cap":        build_anim_tank_cap(mats, root, weapon_col),
        "pump":       build_anim_pump_handle(mats, root, weapon_col),
        "trigger":    build_anim_trigger(mats, root, weapon_col),
        "nozzle_sel": nozzle_sel,
        "nozzle_tip": nozzle_tip,
    }

    sockets = add_sockets(root, weapon_col)
    build_animations(parts)
    bpy.ops.file.pack_all()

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
    print("\n--- STRATEGIC WATER PISTOL PARTS SUMMARY ---")
    for k, o in parts.items():
        tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
        total_tris += tris
        par = o.parent.name if o.parent else "ROOT"
        piv = tuple(round(v, 4) for v in o.location)
        print(f"  {o.name:24s} | parent={par:20s} | tris={tris:5d} | local_pivot={piv}")
    print(f"TOTAL TRIANGLES: {total_tris}\n")

    studio_col, cam_obj = setup_studio_render_env()
    render_verification_suite(parts, studio_col, cam_obj)
    print("Finished rendering verification suite to:", RENDER_DIR)


if __name__ == "__main__":
    main()
