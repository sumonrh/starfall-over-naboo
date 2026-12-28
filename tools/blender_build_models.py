"""Procedurally model high-detail PBR X-Wing, TIE Fighter, and Imperial Drone in Blender 5.3.
Generates 1024x1024 procedural PBR texture sets (Albedo, Roughness, Metallic, Normal),
packs them into each GLB, exports for Godot, and renders a 3-ship showcase preview.

Run:
  "C:\\Program Files\\Blender Foundation\\Blender 5.3\\blender.exe" --background --python tools/blender_build_models.py

Orientation convention:
  +Y in Blender -> -Z in Godot (glTF Y-up export) = Godot forward.
  +Z in Blender -> +Y in Godot = Godot up.
  +X in Blender -> +X in Godot = Godot right.
"""
import bpy
import bmesh
import math
import os
import numpy as np
from mathutils import Vector, Matrix

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODELS = os.path.join(ROOT, "models")
PREVIEW = os.path.join(ROOT, "assets_preview", "preview_xwing.png")
os.makedirs(MODELS, exist_ok=True)
os.makedirs(os.path.dirname(PREVIEW), exist_ok=True)
D = math.radians

TEX_RES = 1024
TEX_CACHE = {}

# ==============================================================================
# SCENE & UTILITY HELPERS
# ==============================================================================

def clear_scene():
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    for col in (bpy.data.materials, bpy.data.meshes, bpy.data.images,
                bpy.data.lights, bpy.data.cameras, bpy.data.worlds):
        for item in list(col):
            try:
                col.remove(item)
            except Exception:
                pass
    TEX_CACHE.clear()


def set_smooth(obj, angle_deg=38.0):
    mesh = obj.data
    if not isinstance(mesh, bpy.types.Mesh):
        return
    # Blender 4.1+ / 5.x compatible smooth by angle via face smooth flags
    n_polys = len(mesh.polygons)
    if n_polys > 0:
        mesh.polygons.foreach_set("use_smooth", [True] * n_polys)
        mesh.update()


def set_flat(obj):
    mesh = obj.data
    if not isinstance(mesh, bpy.types.Mesh):
        return
    n_polys = len(mesh.polygons)
    if n_polys > 0:
        mesh.polygons.foreach_set("use_smooth", [False] * n_polys)
        mesh.update()


def apply_box_uv(obj, uv_scale=1.0):
    """Deterministic triplanar box UV projection using bmesh (fast & distortion-free)."""
    mesh = obj.data
    if not isinstance(mesh, bpy.types.Mesh) or len(mesh.polygons) == 0:
        return
    bm = bmesh.new()
    bm.from_mesh(mesh)
    uv_layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                u, v = co.x, co.y
            elif ax >= ay:
                u, v = co.y, co.z
            else:
                u, v = co.x, co.z
            loop[uv_layer].uv = (u * uv_scale * 0.5 + 0.5, v * uv_scale * 0.5 + 0.5)
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()


def finish(obj, material=None, bevel=0.0, bevel_segs=2, uv_scale=0.55, smooth=True):
    if material is not None:
        if len(obj.data.materials) == 0:
            obj.data.materials.append(material)
        else:
            obj.data.materials[0] = material
    bpy.ops.object.select_all(action='DESELECT')
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    try:
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    except Exception as e:
        print("scale apply skipped", obj.name, e)
    if bevel > 0.0:
        mod = obj.modifiers.new(name="Bevel", type='BEVEL')
        mod.width = bevel
        mod.segments = bevel_segs
        mod.limit_method = 'ANGLE'
        mod.angle_limit = D(30.0)
        try:
            bpy.ops.object.modifier_apply(modifier=mod.name)
        except Exception as e:
            print("bevel apply skipped", obj.name, e)
    apply_box_uv(obj, uv_scale=uv_scale)
    if smooth:
        set_smooth(obj)
    else:
        set_flat(obj)
    return obj


def make_bmesh_obj(name, bm, material=None, loc=(0, 0, 0), rot=(0, 0, 0),
                   bevel=0.0, bevel_segs=2, uv_scale=0.55, smooth=False):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = loc
    obj.rotation_euler = tuple(D(a) for a in rot)
    bpy.context.collection.objects.link(obj)
    return finish(obj, material, bevel=bevel, bevel_segs=bevel_segs,
                  uv_scale=uv_scale, smooth=smooth)


def loft_profile(name, sections, material, loc=(0, 0, 0), rot=(0, 0, 0),
                 cap_start=True, cap_end=True, bevel=0.0, bevel_segs=2,
                 uv_scale=0.55, smooth=False):
    """Create a closed lofted mesh from a list of 3D point loops (equal length)."""
    bm = bmesh.new()
    rings = []
    for pts in sections:
        rings.append([bm.verts.new(p) for p in pts])
    n = len(rings[0])
    for i in range(len(rings) - 1):
        r0, r1 = rings[i], rings[i + 1]
        for j in range(n):
            jn = (j + 1) % n
            bm.faces.new((r0[j], r0[jn], r1[jn], r1[j]))
    if cap_start and n >= 3:
        bm.faces.new(list(reversed(rings[0])))
    if cap_end and n >= 3:
        bm.faces.new(rings[-1])
    return make_bmesh_obj(name, bm, material, loc=loc, rot=rot,
                          bevel=bevel, bevel_segs=bevel_segs,
                          uv_scale=uv_scale, smooth=smooth)


def box(name, loc, dims, material, rot=(0, 0, 0), bevel=0.015, bevel_segs=2, uv_scale=0.6, smooth=False):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc, rotation=tuple(D(a) for a in rot))
    o = bpy.context.active_object
    o.name = name
    o.scale = dims
    return finish(o, material, bevel=bevel, bevel_segs=bevel_segs, uv_scale=uv_scale, smooth=smooth)


def cyl(name, loc, radius, depth, material, rot=(0, 0, 0), verts=28,
        bevel=0.0, uv_scale=0.7, smooth=True):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=depth,
                                        location=loc, rotation=tuple(D(a) for a in rot))
    o = bpy.context.active_object
    o.name = name
    return finish(o, material, bevel=bevel, uv_scale=uv_scale, smooth=smooth)


def cone(name, loc, r1, r2, depth, material, rot=(0, 0, 0), verts=24,
         bevel=0.0, uv_scale=0.7, smooth=True):
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r1, radius2=r2, depth=depth,
                                    location=loc, rotation=tuple(D(a) for a in rot))
    o = bpy.context.active_object
    o.name = name
    return finish(o, material, bevel=bevel, uv_scale=uv_scale, smooth=smooth)


def sphere(name, loc, radius, material, scale=(1, 1, 1), rot=(0, 0, 0),
           segs=36, rings=18, uv_scale=0.65, smooth=True):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segs, ring_count=rings, radius=radius,
                                         location=loc, rotation=tuple(D(a) for a in rot))
    o = bpy.context.active_object
    o.name = name
    o.scale = scale
    return finish(o, material, bevel=0.0, uv_scale=uv_scale, smooth=smooth)


def torus(name, loc, major, minor, material, rot=(0, 0, 0),
          maj_segs=42, min_segs=14, uv_scale=0.8, smooth=True):
    bpy.ops.mesh.primitive_torus_add(major_radius=major, minor_radius=minor,
                                     major_segments=maj_segs, minor_segments=min_segs,
                                     location=loc, rotation=tuple(D(a) for a in rot))
    o = bpy.context.active_object
    o.name = name
    return finish(o, material, bevel=0.0, uv_scale=uv_scale, smooth=smooth)


def parent_keep_local(child, parent, loc=(0, 0, 0), rot=(0, 0, 0)):
    child.parent = parent
    child.location = loc
    child.rotation_euler = tuple(D(a) for a in rot)


def join_objects(objs, target_name):
    objs = [o for o in objs if o is not None]
    if not objs:
        return None
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    res = bpy.context.active_object
    res.name = target_name
    return res


def export_glb(filename):
    path = os.path.join(MODELS, filename)
    bpy.ops.object.select_all(action='DESELECT')
    for o in bpy.data.objects:
        if o.type == 'MESH':
            o.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format='GLB',
        use_selection=True,
        export_apply=True,
        export_yup=True,
        export_texcoords=True,
        export_normals=True,
        export_materials='EXPORT',
        export_image_format='AUTO',
    )
    print(f"EXPORTED {path} ({os.path.getsize(path):,} bytes)")


def look_at(obj, target):
    d = Vector(target) - obj.location
    obj.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()


# ==============================================================================
# PROCEDURAL 1024x1024 PBR TEXTURE GENERATOR (NUMPY)
# ==============================================================================

def _fbm(res, seed=1, octaves=4):
    """Fast tileable value noise FBM in [0, 1]."""
    rng = np.random.default_rng(seed)
    acc = np.zeros((res, res), dtype=np.float32)
    amp = 0.5
    norm = 0.0
    for o in range(octaves):
        freq = 8 * (2 ** o)
        grid = rng.random((freq, freq), dtype=np.float32)
        # Upsample smoothly via bilinear interpolation (periodic wrap)
        y = np.linspace(0, freq, res, endpoint=False, dtype=np.float32)
        x = np.linspace(0, freq, res, endpoint=False, dtype=np.float32)
        yi = np.floor(y).astype(np.int32)
        xi = np.floor(x).astype(np.int32)
        yf = (y - yi)[:, None]
        xf = (x - xi)[None, :]
        # Smoothstep
        yf = yf * yf * (3.0 - 2.0 * yf)
        xf = xf * xf * (3.0 - 2.0 * xf)
        yi1 = (yi + 1) % freq
        xi1 = (xi + 1) % freq
        v00 = grid[yi[:, None], xi[None, :]]
        v10 = grid[yi[:, None], xi1[None, :]]
        v01 = grid[yi1[:, None], xi[None, :]]
        v11 = grid[yi1[:, None], xi1[None, :]]
        val = (v00 * (1 - xf) + v10 * xf) * (1 - yf) + (v01 * (1 - xf) + v11 * xf) * yf
        acc += val * amp
        norm += amp
        amp *= 0.5
    return acc / max(norm, 1e-6)


def _height_to_normal(height, strength=3.0):
    """Convert [0,1] tileable heightmap to tangent-space RGB normal map in [0,1]."""
    dx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * strength
    dy = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * strength
    nz = np.ones_like(height, dtype=np.float32)
    nx = -dx
    ny = dy
    inv = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    rgb = np.stack((nx * inv * 0.5 + 0.5, ny * inv * 0.5 + 0.5, nz * inv * 0.5 + 0.5), axis=-1)
    return np.clip(rgb, 0.0, 1.0).astype(np.float32)


def _pack_image(name, rgb, colorspace='sRGB'):
    """Create a Blender Image from HxWx3 float32 array in [0,1] and pack it."""
    h, w, _ = rgb.shape
    rgba = np.ones((h, w, 4), dtype=np.float32)
    rgba[..., :3] = np.clip(rgb, 0.0, 1.0)
    img = bpy.data.images.new(name=name, width=w, height=h, alpha=False, float_buffer=False)
    img.colorspace_settings.name = colorspace
    img.pixels.foreach_set(rgba.ravel())
    img.pack()
    return img


def _panel_mask(res, nx, ny, line_w=2, seed=10):
    """Generate panel IDs, seam mask, bevel highlight mask, and rivet mask."""
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:res, 0:res]
    cw = res // nx
    ch = res // ny
    ix = xx // cw
    iy = yy // ch
    # Offset alternate rows slightly for authentic fuselage plating
    row_shift = (iy % 2) * (cw // 2)
    xx_s = (xx + row_shift) % res
    lx = xx_s % cw
    ly = yy % ch
    panel_id = iy * nx + (xx_s // cw)
    panel_tones = rng.uniform(-0.045, 0.045, size=(nx * ny + nx + 4,)).astype(np.float32)
    tone_map = panel_tones[panel_id % len(panel_tones)]

    dist_edge = np.minimum(np.minimum(lx, cw - 1 - lx), np.minimum(ly, ch - 1 - ly))
    seam = (dist_edge < line_w).astype(np.float32)
    edge_wear = np.clip(1.0 - (dist_edge - line_w) / 5.0, 0.0, 1.0) * (1.0 - seam)

    # Rivets near panel corners/edges
    rivet = np.zeros((res, res), dtype=np.float32)
    step = max(24, cw // 4)
    off = line_w + 8
    near_h = (ly == off) | (ly == ch - 1 - off)
    near_v = (lx == off) | (lx == cw - 1 - off)
    dots_h = near_h & (((lx - off) % step) == 0)
    dots_v = near_v & (((ly - off) % step) == 0)
    raw = (dots_h | dots_v).astype(np.float32)
    # Dilate rivets into 3x3 dots
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            rivet = np.maximum(rivet, np.roll(np.roll(raw, dy, axis=0), dx, axis=1))
    return tone_map, seam, edge_wear, rivet


def _build_pbr_maps(kind, res=TEX_RES):
    """Build (albedo, roughness, metallic, normal) float32 HxWx3 arrays."""
    noise_lo = _fbm(res, seed=101, octaves=4)
    noise_hi = _fbm(res, seed=202, octaves=5)
    # Directional streaks (airflow weathering)
    yy, xx = np.mgrid[0:res, 0:res]
    streak = _fbm(res, seed=303, octaves=3)
    streak = np.roll(streak, 0, axis=1)
    streak = 0.5 * streak + 0.5 * np.mean(streak.reshape(res, 8, res // 8), axis=1).repeat(8, axis=1)

    if kind == "xwing_hull":
        base = np.array([0.81, 0.80, 0.76], dtype=np.float32)  # warm weathered off-white
        tone, seam, edge, rivet = _panel_mask(res, 6, 8, line_w=2, seed=11)
        grime = np.clip((noise_lo - 0.35) * 0.45 + streak * 0.14, 0.0, 0.35)
        alb = base[None, None, :] + tone[..., None] * 0.9
        # Occasional darker slate/tan maintenance panels
        rng = np.random.default_rng(12)
        alt_panel = (rng.random(res // 16) > 0.75)
        alb = alb * (1.0 - grime[..., None] * 0.55)
        alb += edge[..., None] * 0.045
        alb = alb * (1.0 - seam[..., None] * 0.62)
        alb = alb * (1.0 - rivet[..., None] * 0.25)
        # Subtle carbon scorch bands
        scorch = np.clip((noise_hi - 0.62) * 1.4, 0.0, 0.28)
        alb *= (1.0 - scorch[..., None] * 0.45)

        rough = np.clip(0.36 + grime * 0.42 + seam * 0.45 + (noise_hi - 0.5) * 0.12, 0.18, 0.92)
        metal = np.clip(0.18 + edge * 0.35 + rivet * 0.45 - seam * 0.15, 0.0, 0.85)
        height = np.clip(0.65 + tone * 0.12 - seam * 0.55 - rivet * 0.22 + (noise_hi - 0.5) * 0.05, 0.0, 1.0)
        nrm = _height_to_normal(height, strength=4.2)

    elif kind == "xwing_wing":
        base = np.array([0.78, 0.78, 0.75], dtype=np.float32)
        tone, seam, edge, rivet = _panel_mask(res, 8, 6, line_w=2, seed=21)
        grime = np.clip((noise_lo - 0.32) * 0.48 + streak * 0.16, 0.0, 0.38)
        alb = base[None, None, :] + tone[..., None] * 1.15
        # Subtle dark grey stripe along wing edge
        stripe = ((yy > int(res * 0.12)) & (yy < int(res * 0.16))).astype(np.float32)
        alb = alb * (1.0 - stripe[..., None] * 0.45)
        alb = alb * (1.0 - grime[..., None] * 0.52) + edge[..., None] * 0.05
        alb = alb * (1.0 - seam[..., None] * 0.64)
        alb = alb * (1.0 - rivet[..., None] * 0.28)
        rough = np.clip(0.34 + grime * 0.44 + seam * 0.42 + (noise_hi - 0.5) * 0.10, 0.16, 0.92)
        metal = np.clip(0.24 + edge * 0.38 + rivet * 0.40 - seam * 0.12, 0.0, 0.90)
        height = np.clip(0.65 + tone * 0.15 - seam * 0.58 - rivet * 0.24 + (noise_hi - 0.5) * 0.05, 0.0, 1.0)
        nrm = _height_to_normal(height, strength=4.6)

    elif kind == "xwing_red":
        base = np.array([0.69, 0.09, 0.07], dtype=np.float32)  # Rebel Red Squadron
        chip_base = np.array([0.74, 0.74, 0.72], dtype=np.float32)
        tone, seam, edge, rivet = _panel_mask(res, 4, 6, line_w=2, seed=31)
        chip = np.clip(((edge * 0.9 + noise_hi * 0.55) - 0.82) * 5.0, 0.0, 1.0)
        alb = base[None, None, :] + tone[..., None] * 0.65
        alb = alb * (1.0 - chip[..., None]) + chip_base[None, None, :] * chip[..., None]
        alb = alb * (1.0 - seam[..., None] * 0.60)
        alb = alb * (1.0 - (noise_lo * 0.22)[..., None])
        rough = np.clip(0.42 + noise_hi * 0.18 + seam * 0.35 - chip * 0.18, 0.20, 0.90)
        metal = np.clip(0.14 + chip * 0.55 + rivet * 0.35, 0.0, 0.85)
        height = np.clip(0.65 - seam * 0.55 - chip * 0.18 - rivet * 0.20 + (noise_hi - 0.5) * 0.05, 0.0, 1.0)
        nrm = _height_to_normal(height, strength=3.8)

    elif kind == "xwing_metal":
        base = np.array([0.21, 0.23, 0.27], dtype=np.float32)
        tone, seam, edge, rivet = _panel_mask(res, 6, 6, line_w=2, seed=41)
        brush = _fbm(res, seed=44, octaves=3)
        brush = 0.35 * brush + 0.65 * np.mean(brush.reshape(res, 16, res // 16), axis=1).repeat(16, axis=1)
        alb = base[None, None, :] + tone[..., None] * 0.6 + (brush - 0.5)[..., None] * 0.08
        alb += edge[..., None] * 0.09
        alb = alb * (1.0 - seam[..., None] * 0.68)
        rough = np.clip(0.28 + (1.0 - edge) * 0.14 + seam * 0.45 + (noise_hi - 0.5) * 0.16, 0.14, 0.85)
        metal = np.clip(0.84 - seam * 0.35 + edge * 0.12, 0.25, 0.98)
        height = np.clip(0.62 - seam * 0.60 - rivet * 0.22 + (brush - 0.5) * 0.08, 0.0, 1.0)
        nrm = _height_to_normal(height, strength=4.5)

    elif kind == "r2_dome":
        base = np.array([0.82, 0.85, 0.90], dtype=np.float32)
        blue = np.array([0.07, 0.22, 0.62], dtype=np.float32)
        tone, seam, edge, rivet = _panel_mask(res, 8, 4, line_w=2, seed=51)
        alb = base[None, None, :] + tone[..., None] * 0.3
        # Classic R2 blue bands & rectangles
        band1 = ((yy > int(res * 0.18)) & (yy < int(res * 0.34))).astype(np.float32)
        band2 = ((yy > int(res * 0.52)) & (yy < int(res * 0.72)) & ((xx // 96) % 2 == 0)).astype(np.float32)
        stripe = np.clip(band1 + band2, 0.0, 1.0)
        alb = alb * (1.0 - stripe[..., None]) + blue[None, None, :] * stripe[..., None]
        alb = alb * (1.0 - seam[..., None] * 0.50)
        rough = np.clip(0.22 + stripe * 0.08 + seam * 0.35 + (noise_hi - 0.5) * 0.06, 0.12, 0.65)
        metal = np.clip(0.72 - stripe * 0.38, 0.20, 0.90)
        height = np.clip(0.65 - seam * 0.50 - rivet * 0.15 + stripe * 0.06, 0.0, 1.0)
        nrm = _height_to_normal(height, strength=3.4)

    elif kind == "tie_hull":
        base = np.array([0.33, 0.36, 0.42], dtype=np.float32)
        tone, seam, edge, rivet = _panel_mask(res, 8, 8, line_w=2, seed=61)
        alb = base[None, None, :] + tone[..., None] * 0.75
        alb += edge[..., None] * 0.06
        alb = alb * (1.0 - seam[..., None] * 0.68)
        alb *= (1.0 - np.clip((noise_lo - 0.42) * 0.35, 0.0, 0.22)[..., None])
        rough = np.clip(0.38 + (noise_hi - 0.5) * 0.18 + seam * 0.40 - edge * 0.10, 0.18, 0.88)
        metal = np.clip(0.68 + edge * 0.20 + rivet * 0.22 - seam * 0.25, 0.20, 0.95)
        height = np.clip(0.65 + tone * 0.12 - seam * 0.58 - rivet * 0.24, 0.0, 1.0)
        nrm = _height_to_normal(height, strength=4.6)

    elif kind == "tie_solar":
        base = np.array([0.04, 0.055, 0.095], dtype=np.float32)
        rib = np.array([0.16, 0.19, 0.25], dtype=np.float32)
        # Fine crisp solar cell grid with diagonal shimmer & horizontal busbars
        gx = (xx % 24) < 2
        gy = (yy % 36) < 2
        bus = (yy % 144) < 4
        diag = ((xx + yy) % 96) < 1
        cell_grid = (gx | gy).astype(np.float32)
        bus_mask = bus.astype(np.float32)
        scuff = np.clip((noise_hi - 0.72) * 2.2, 0.0, 0.35)
        cell_var = ((xx // 24 * 17 + yy // 36 * 31) % 7).astype(np.float32) / 7.0 * 0.03
        alb = base[None, None, :] + cell_var[..., None]
        alb = alb * (1.0 - cell_grid[..., None]) + rib[None, None, :] * cell_grid[..., None]
        alb = alb * (1.0 - bus_mask[..., None]) + (rib * 1.45)[None, None, :] * bus_mask[..., None]
        alb += diag[..., None] * 0.02 + scuff[..., None] * 0.05
        rough = np.clip(0.18 + cell_grid * 0.34 + bus_mask * 0.18 + scuff * 0.40, 0.12, 0.78)
        metal = np.clip(0.76 - cell_grid * 0.22 + bus_mask * 0.20, 0.35, 0.96)
        height = np.clip(0.55 + cell_grid * 0.22 + bus_mask * 0.32 - scuff * 0.10, 0.0, 1.0)
        nrm = _height_to_normal(height, strength=4.8)

    elif kind == "drone_hull":
        base = np.array([0.15, 0.16, 0.20], dtype=np.float32)
        tone, seam, edge, rivet = _panel_mask(res, 6, 6, line_w=2, seed=71)
        # Subtle stealth hex/diamond weave
        weave = (np.sin(xx * (2 * math.pi / 16.0)) * np.sin(yy * (2 * math.pi / 16.0)) * 0.5 + 0.5)
        alb = base[None, None, :] + tone[..., None] * 0.55 + (weave - 0.5)[..., None] * 0.025
        alb += edge[..., None] * 0.08
        alb = alb * (1.0 - seam[..., None] * 0.70)
        rough = np.clip(0.30 + weave * 0.08 + seam * 0.42 + (noise_hi - 0.5) * 0.14, 0.16, 0.85)
        metal = np.clip(0.82 + edge * 0.12 - seam * 0.32, 0.30, 0.98)
        height = np.clip(0.62 - seam * 0.62 - rivet * 0.20 + weave * 0.04, 0.0, 1.0)
        nrm = _height_to_normal(height, strength=4.8)

    elif kind == "drone_red":
        base = np.array([0.58, 0.05, 0.07], dtype=np.float32)
        tone, seam, edge, rivet = _panel_mask(res, 4, 4, line_w=2, seed=81)
        alb = base[None, None, :] + tone[..., None] * 0.55 + edge[..., None] * 0.06
        alb = alb * (1.0 - seam[..., None] * 0.65)
        alb *= (1.0 - (noise_lo * 0.20)[..., None])
        rough = np.clip(0.34 + seam * 0.38 + (noise_hi - 0.5) * 0.14, 0.18, 0.82)
        metal = np.clip(0.42 + edge * 0.28 + rivet * 0.25, 0.15, 0.88)
        height = np.clip(0.65 - seam * 0.55 - rivet * 0.22, 0.0, 1.0)
        nrm = _height_to_normal(height, strength=4.0)

    else:
        raise ValueError(f"Unknown texture kind: {kind}")

    rough_rgb = np.repeat(rough[..., None], 3, axis=-1)
    metal_rgb = np.repeat(metal[..., None], 3, axis=-1)
    return alb, rough_rgb, metal_rgb, nrm


def pbr_mat(name, tex_kind, normal_strength=0.95):
    """Create a glTF-export-friendly Principled BSDF material backed by packed 1024x1024 PBR maps."""
    if tex_kind not in TEX_CACHE:
        alb, rough, metal, nrm = _build_pbr_maps(tex_kind, TEX_RES)
        TEX_CACHE[tex_kind] = {
            "albedo": _pack_image(f"Tex_{tex_kind}_Albedo", alb, 'sRGB'),
            "rough":  _pack_image(f"Tex_{tex_kind}_Roughness", rough, 'Non-Color'),
            "metal":  _pack_image(f"Tex_{tex_kind}_Metallic", metal, 'Non-Color'),
            "normal": _pack_image(f"Tex_{tex_kind}_Normal", nrm, 'Non-Color'),
        }
    imgs = TEX_CACHE[tex_kind]

    m = bpy.data.materials.new(name=name)
    m.use_nodes = True
    nt = m.node_tree
    nodes = nt.nodes
    links = nt.links
    bsdf = next(n for n in nodes if n.type == 'BSDF_PRINCIPLED')

    t_alb = nodes.new('ShaderNodeTexImage')
    t_alb.image = imgs["albedo"]
    t_alb.location = (-500, 300)
    links.new(t_alb.outputs['Color'], bsdf.inputs['Base Color'])

    t_met = nodes.new('ShaderNodeTexImage')
    t_met.image = imgs["metal"]
    t_met.location = (-500, 20)
    links.new(t_met.outputs['Color'], bsdf.inputs['Metallic'])

    t_rgh = nodes.new('ShaderNodeTexImage')
    t_rgh.image = imgs["rough"]
    t_rgh.location = (-500, -250)
    links.new(t_rgh.outputs['Color'], bsdf.inputs['Roughness'])

    t_nrm = nodes.new('ShaderNodeTexImage')
    t_nrm.image = imgs["normal"]
    t_nrm.location = (-680, -540)
    nrm_node = nodes.new('ShaderNodeNormalMap')
    nrm_node.inputs['Strength'].default_value = normal_strength
    nrm_node.location = (-340, -540)
    links.new(t_nrm.outputs['Color'], nrm_node.inputs['Color'])
    links.new(nrm_node.outputs['Normal'], bsdf.inputs['Normal'])
    return m


def simple_mat(name, rgb, metallic=0.3, roughness=0.45, emission=None, estr=0.0, alpha=1.0):
    m = bpy.data.materials.new(name=name)
    m.use_nodes = True
    bsdf = next(n for n in m.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
    bsdf.inputs["Base Color"].default_value = (*rgb, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if alpha < 1.0 and "Alpha" in bsdf.inputs:
        bsdf.inputs["Alpha"].default_value = alpha
        if hasattr(m, "blend_method"):
            m.blend_method = 'BLEND'
    if emission is not None:
        try:
            bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        except Exception:
            bsdf.inputs["Emission"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = estr
    return m


# ==============================================================================
# X-WING T-65B (HERO SHIP)
# ==============================================================================

def _xwing_section(y, w_top, w_bot, h_top, h_bot, chine_z=0.0, w_mid=None):
    """8-point iconic hexagonal/chined Incom fuselage cross-section."""
    if w_mid is None:
        w_mid = max(w_top, w_bot) * 1.18
    return [
        (-w_top, y, h_top),
        ( w_top, y, h_top),
        ( w_mid, y, chine_z + 0.06),
        ( w_mid * 0.96, y, chine_z - 0.08),
        ( w_bot, y, h_bot),
        (-w_bot, y, h_bot),
        (-w_mid * 0.96, y, chine_z - 0.08),
        (-w_mid, y, chine_z + 0.06),
    ]


def build_xwing(export=True):
    hull = pbr_mat("XW_Hull", "xwing_hull", normal_strength=0.95)
    wing_m = pbr_mat("XW_Wing", "xwing_wing", normal_strength=1.05)
    red = pbr_mat("XW_Red", "xwing_red", normal_strength=0.85)
    dark = pbr_mat("XW_Gunmetal", "xwing_metal", normal_strength=1.0)
    r2_tex = pbr_mat("XW_R2Dome", "r2_dome", normal_strength=0.75)

    alloy = simple_mat("XW_AlloyGrey", (0.48, 0.50, 0.54), metallic=0.72, roughness=0.34)
    tan_panel = simple_mat("XW_PanelTan", (0.58, 0.53, 0.44), metallic=0.22, roughness=0.52)
    pipe_metal = simple_mat("XW_PipeMetal", (0.34, 0.36, 0.40), metallic=0.88, roughness=0.28)
    glass = simple_mat("XW_CanopyGlass", (0.04, 0.14, 0.22), metallic=0.18, roughness=0.05,
                       emission=(0.03, 0.15, 0.24), estr=0.28, alpha=0.54)
    seat_m = simple_mat("XW_PilotSeat", (0.12, 0.13, 0.15), metallic=0.2, roughness=0.78)
    pilot_m = simple_mat("XW_PilotOrange", (0.88, 0.28, 0.04), metallic=0.08, roughness=0.52)
    console_g = simple_mat("XW_ConsoleGlow", (0.05, 0.92, 0.48), metallic=0.0, roughness=0.35,
                           emission=(0.12, 1.0, 0.50), estr=3.8)
    # Iconic Star Wars T-65B fiery orange-red / golden-white plasma exhaust glow
    eng_core = simple_mat("XW_EngineCore", (1.0, 0.85, 0.45), metallic=0.0, roughness=0.15,
                          emission=(1.0, 0.72, 0.22), estr=11.5)
    eng_ring = simple_mat("XW_EngineRedOrange", (1.0, 0.24, 0.04), metallic=0.0, roughness=0.25,
                          emission=(1.0, 0.22, 0.04), estr=6.8)
    eye_blk = simple_mat("XW_R2Lens", (0.02, 0.03, 0.05), metallic=0.95, roughness=0.05)
    eye_red = simple_mat("XW_R2Indicator", (0.95, 0.08, 0.08), metallic=0.0, roughness=0.3,
                         emission=(1.0, 0.12, 0.08), estr=4.2)
    torp_glow = simple_mat("XW_TorpGlow", (0.12, 0.04, 0.02), metallic=0.0, roughness=0.4,
                           emission=(1.0, 0.28, 0.05), estr=3.2)

    # 1. Lofted sleek hexagonal-profile fuselage & long iconic T-65B tapered nose (~55% length)
    sections = [
        _xwing_section(-2.32, 0.48, 0.46,  0.39, -0.36, 0.02, 0.60),  # tapered rear bulkhead
        _xwing_section(-1.40, 0.46, 0.44,  0.42, -0.38, 0.02, 0.56),  # rear engine section
        _xwing_section(-0.18, 0.40, 0.40,  0.44, -0.36, 0.03, 0.52),  # droid socket bay
        _xwing_section( 1.15, 0.34, 0.33,  0.38, -0.30, 0.04, 0.44),  # forward cockpit
        _xwing_section( 2.45, 0.23, 0.21,  0.26, -0.21, 0.04, 0.30),  # mid long nose
        _xwing_section( 3.75, 0.13, 0.12,  0.16, -0.12, 0.04, 0.16),  # forward nose taper
        _xwing_section( 4.65, 0.075, 0.07, 0.10, -0.06, 0.03, 0.09),  # nose cap base
        _xwing_section( 4.94, 0.052, 0.048, 0.075, -0.04, 0.02, 0.062), # nose tip
    ]
    loft_profile("Fuselage", sections, hull, bevel=0.015, bevel_segs=2, uv_scale=0.35, smooth=False)

    # Sleek dark-grey sensor nose cone cap & pitot probe
    cone("NoseCap", (0, 5.08, 0.015), 0.078, 0.036, 0.30, dark, rot=(-90, 0, 0), verts=16, uv_scale=1.2)
    cyl("NosePitot", (0, 5.33, 0.015), 0.015, 0.26, pipe_metal, rot=(90, 0, 0), verts=10)
    box("NoseChinSensor", (0, 3.85, -0.14), (0.11, 0.62, 0.065), dark, bevel=0.012)

    # Tapered, richly greebled mechanical rear fuselage bulkhead (replaces boxy black block)
    rear_secs = [
        _xwing_section(-2.48, 0.38, 0.36, 0.30, -0.28, 0.01, 0.48),
        _xwing_section(-2.15, 0.47, 0.45, 0.38, -0.35, 0.02, 0.59),
        _xwing_section(-1.60, 0.49, 0.47, 0.41, -0.37, 0.02, 0.60),
    ]
    loft_profile("RearBulkhead", rear_secs, alloy, bevel=0.016, bevel_segs=2, uv_scale=0.55, smooth=False)
    # Recessed dark rear service panel + beveled frame
    box("RearCorePanel", (0, -2.47, 0.01), (0.58, 0.08, 0.46), dark, bevel=0.012)
    # Horizontal metallic radiator slats across rear bulkhead
    for z in (-0.18, -0.10, -0.02, 0.06, 0.14, 0.22):
        box(f"RearRadiator_{z:.2f}", (0, -2.51, z), (0.48, 0.06, 0.03), pipe_metal, bevel=0.005)
    # Twin vertical power cells & hydraulic coolant conduits on rear flanks
    for sx in (-1, 1):
        cyl(f"RearPowerCell_{sx}", (sx * 0.36, -2.42, 0.02), 0.075, 0.44, dark, verts=14)
        cyl(f"RearPowerCap_{sx}", (sx * 0.36, -2.42, 0.25), 0.082, 0.05, alloy, verts=14)
        cyl(f"RearHydraulic_{sx}", (sx * 0.44, -2.35, -0.02), 0.026, 0.52, pipe_metal, verts=10)
        box(f"RearCornerPlate_{sx}", (sx * 0.50, -2.05, 0.02), (0.10, 0.52, 0.48), dark, bevel=0.015)
        cyl(f"RearSidePipe_{sx}", (sx * 0.56, -1.92, 0.18), 0.024, 0.72, pipe_metal, rot=(90, 0, 0), verts=10)
        sphere(f"RearIndicator_{sx}", (sx * 0.22, -2.52, 0.26), 0.026, eng_ring, segs=10, rings=6)
    # Cross coolant pipes bridging upper/lower rear deck
    for z in (-0.28, 0.29):
        cyl(f"RearBridgePipe_{z:.2f}", (0, -2.44, z), 0.025, 0.76, pipe_metal, rot=(0, 90, 0), verts=10)

    # Dorsal spine & recessed radiator louvers behind R2-D2
    box("DorsalSpine", (0, -1.24, 0.44), (0.44, 1.56, 0.12), hull, bevel=0.024, uv_scale=0.45)
    box("DorsalVentHousing", (0, -1.32, 0.52), (0.32, 0.80, 0.10), dark, bevel=0.016)
    for i in range(6):
        box(f"DorsalLouver_{i}", (0, -0.98 - i * 0.12, 0.575), (0.26, 0.042, 0.026), alloy, bevel=0.004)
    box("DorsalRearFairing", (0, -2.05, 0.41), (0.34, 0.48, 0.10), tan_panel, bevel=0.014)

    # Proton torpedo tubes, side cheek armor plates & authentic Red Five fuselage stripes
    for sx in (-1, 1):
        cyl(f"TorpTube_{sx}", (sx * 0.34, 2.02, -0.17), 0.072, 0.58, dark, rot=(90, 0, 0), verts=16)
        cyl(f"TorpGlow_{sx}", (sx * 0.34, 2.31, -0.17), 0.042, 0.03, torp_glow, rot=(90, 0, 0), verts=12)
        box(f"SideCheekPlate_{sx}", (sx * 0.48, 0.58, 0.03), (0.055, 2.40, 0.32), hull,
            rot=(0, 0, sx * 3.2), bevel=0.014, uv_scale=0.42)
        # Main Rebel Red Squadron fuselage flank stripe
        box(f"RedStripeFuselage_{sx}", (sx * 0.515, 0.58, 0.05), (0.024, 2.15, 0.13), red,
            rot=(0, 0, sx * 3.2), bevel=0.005, uv_scale=0.7)
        # Long nose flank stripe
        box(f"RedStripeNose_{sx}", (sx * 0.25, 3.05, 0.04), (0.024, 1.85, 0.095), red,
            rot=(0, 0, sx * 5.8), bevel=0.004, uv_scale=0.7)
        # Asymmetric tan/grey maintenance access patches
        box(f"AccessPatch_{sx}", (sx * 0.47, -0.25, -0.14), (0.04, 0.52, 0.18), tan_panel, bevel=0.008)
        box(f"VentSide_{sx}", (sx * 0.53, -0.95, 0.15), (0.05, 0.48, 0.14), dark, bevel=0.010)
    # Forward nose dorsal Red Five stripe & small tan panel
    box("TopNoseStripe", (0, 2.95, 0.26), (0.13, 1.45, 0.022), red, rot=(5.2, 0, 0), bevel=0.004)
    box("TopNosePatch", (0, 1.92, 0.35), (0.28, 0.42, 0.022), tan_panel, rot=(4.2, 0, 0), bevel=0.004)
    # Belly pack & forward skid doors
    box("BellyPack", (0, -0.68, -0.43), (0.68, 1.82, 0.14), alloy, bevel=0.03)
    for sx in (-1, 1):
        box(f"BellySkid_{sx}", (sx * 0.21, 1.05, -0.35), (0.15, 0.72, 0.045), dark, bevel=0.008)

    # 2. Authentic Angular Low-Profile Star Wars T-65B Canopy + Pilot Interior
    box("CockpitBayFloor", (0, 0.62, 0.34), (0.60, 1.48, 0.08), dark, bevel=0.012)
    for sx in (-1, 1):
        box(f"CockpitCoaming_{sx}", (sx * 0.34, 0.62, 0.45), (0.075, 1.48, 0.15), dark,
            rot=(0, sx * 12, 0), bevel=0.012)
    box("CockpitRearBulkhead", (0, -0.05, 0.50), (0.68, 0.12, 0.30), dark, bevel=0.018)
    # Rebel pilot (orange flight suit + white/red Red Five helmet) & glowing targeting console
    box("PilotSeatBack", (0, 0.18, 0.54), (0.26, 0.09, 0.32), seat_m, rot=(-20, 0, 0), bevel=0.018)
    box("PilotTorso", (0, 0.32, 0.49), (0.23, 0.18, 0.19), pilot_m, bevel=0.025)
    sphere("PilotHelmet", (0, 0.32, 0.65), 0.10, hull, scale=(0.95, 1.04, 1.0), segs=18, rings=10)
    box("PilotHelmetStripe", (0, 0.34, 0.725), (0.042, 0.14, 0.04), red, rot=(12, 0, 0), bevel=0.005)
    box("ConsoleDesk", (0, 1.04, 0.46), (0.46, 0.28, 0.16), dark, rot=(28, 0, 0), bevel=0.018)
    box("ConsoleScreen", (0, 0.94, 0.525), (0.28, 0.03, 0.085), console_g, rot=(28, 0, 0), bevel=0.004)

    # Low-profile angular faceted Star Wars canopy glass
    canopy_secs = [
        [(-0.33, -0.06, 0.44), (-0.21, -0.06, 0.74), (0.0, -0.06, 0.77), (0.21, -0.06, 0.74), (0.33, -0.06, 0.44)],
        [(-0.34,  0.54, 0.44), (-0.20,  0.54, 0.76), (0.0,  0.54, 0.79), (0.20,  0.54, 0.76), (0.34,  0.54, 0.44)],
        [(-0.30,  1.06, 0.42), (-0.18,  1.06, 0.68), (0.0,  1.06, 0.71), (0.18,  1.06, 0.68), (0.30,  1.06, 0.42)],
        [(-0.23,  1.56, 0.36), (-0.13,  1.56, 0.46), (0.0,  1.56, 0.48), (0.13,  1.56, 0.46), (0.23,  1.56, 0.36)],
    ]
    bm_c = bmesh.new()
    crings = [[bm_c.verts.new(p) for p in s] for s in canopy_secs]
    for i in range(len(crings) - 1):
        r0, r1 = crings[i], crings[i + 1]
        for j in range(len(r0) - 1):
            bm_c.faces.new((r0[j], r0[j + 1], r1[j + 1], r1[j]))
    make_bmesh_obj("CanopyGlass", bm_c, glass, bevel=0.0, uv_scale=0.8, smooth=False)

    # Crisp angular gunmetal canopy struts
    frame_objs = []
    for sx in (-1, 1):
        frame_objs.append(box(f"CanopyRail_{sx}", (sx * 0.195, 0.49, 0.73), (0.042, 1.14, 0.042), dark,
                              rot=(-4, 0, sx * 2.2), bevel=0.006))
        frame_objs.append(box(f"CanopyWindRail_{sx}", (sx * 0.155, 1.31, 0.585), (0.042, 0.56, 0.042), dark,
                              rot=(-26, 0, sx * 6.5), bevel=0.006))
        frame_objs.append(box(f"CanopyMullionA_{sx}", (sx * 0.27, 0.54, 0.595), (0.036, 0.052, 0.34), dark,
                              rot=(0, sx * 22, 0), bevel=0.006))
        frame_objs.append(box(f"CanopyMullionB_{sx}", (sx * 0.24, 1.06, 0.55), (0.036, 0.052, 0.29), dark,
                              rot=(0, sx * 22, 0), bevel=0.006))
    frame_objs.append(box("CanopyArchMid", (0, 0.54, 0.78), (0.42, 0.055, 0.045), dark, bevel=0.006))
    frame_objs.append(box("CanopyArchFront", (0, 1.06, 0.695), (0.37, 0.055, 0.045), dark, bevel=0.006))
    frame_objs.append(box("CanopyArchRear", (0, -0.06, 0.76), (0.45, 0.065, 0.048), dark, bevel=0.006))
    frame_objs.append(box("CanopyBaseFront", (0, 1.55, 0.43), (0.48, 0.09, 0.08), dark, bevel=0.012))
    join_objects(frame_objs, "CanopyFrame")

    # 3. Iconic R2-D2 Astromech Droid directly behind canopy
    cyl("DroidSocketRim", (0, -0.36, 0.45), 0.33, 0.09, dark, verts=28, bevel=0.008)
    cyl("DroidBody", (0, -0.36, 0.53), 0.28, 0.16, hull, verts=28)
    sphere("DroidDome", (0, -0.36, 0.62), 0.28, r2_tex, scale=(1.0, 1.0, 0.80), segs=32, rings=16, uv_scale=1.6)
    box("DroidEyeHousing", (0, -0.15, 0.73), (0.12, 0.09, 0.09), r2_tex, rot=(-25, 0, 0), bevel=0.01)
    sphere("DroidEyeLens", (0, -0.108, 0.735), 0.036, eye_blk, segs=16, rings=10)
    sphere("DroidIndicator", (0.08, -0.14, 0.69), 0.019, eye_red, segs=12, rings=8)
    cyl("DroidHolo", (-0.11, -0.16, 0.71), 0.030, 0.048, pipe_metal, rot=(65, 0, 22), verts=14)

    # 4. Sleeker S-Foil Wings + Authentic Red Five Markings + Incom 4L4 Nacelles + KX9 Cannons
    # CRITICAL: pivots named WingTopRight, WingTopLeft, WingBottomRight, WingBottomLeft.
    # NO child object starts with "Wing" so scripts/player.gd's filter finds exactly 4 wings.
    ang = 27.0
    wing_specs = [
        ("WingTopRight",    "TR",  1,  1, -ang),
        ("WingTopLeft",     "TL", -1,  1,  ang),
        ("WingBottomRight", "BR",  1, -1,  ang),
        ("WingBottomLeft",  "BL", -1, -1, -ang),
    ]
    for wname, tag, sx, sz, roty in wing_specs:
        root = (sx * 0.44, -0.58, sz * 0.26)
        x_in = 0.0
        x_out = sx * 2.86
        t_in = 0.052
        t_out = 0.032
        s_root = [
            (x_in,  0.66, -t_in * 0.5),
            (x_in,  0.76,  0.0),
            (x_in,  0.66,  t_in * 0.5),
            (x_in, -0.68,  t_in * 0.62),
            (x_in, -0.82,  0.0),
            (x_in, -0.68, -t_in * 0.62),
        ]
        s_tip = [
            (x_out,  0.48, -t_out * 0.5),
            (x_out,  0.56,  0.0),
            (x_out,  0.48,  t_out * 0.5),
            (x_out, -0.60,  t_out * 0.62),
            (x_out, -0.70,  0.0),
            (x_out, -0.60, -t_out * 0.62),
        ]
        if sx < 0:
            s_root = list(reversed(s_root))
            s_tip = list(reversed(s_tip))
        w = loft_profile(wname, [s_root, s_tip], wing_m, loc=root, rot=(0, roty, 0),
                         bevel=0.010, bevel_segs=2, uv_scale=0.42, smooth=False)

        # Bold Rebel Red tip stripe panel
        tip = box(f"TipPanel_{tag}", (0, 0, 0), (0.48, 1.18, 0.070), red, bevel=0.010, uv_scale=0.65)
        parent_keep_local(tip, w, loc=(sx * 2.54, -0.06, 0.0))

        # Authentic Red Five markings: 5 crisp red hash bars on wing surface
        for hb in range(5):
            bar = box(f"RedFiveBar_{tag}_{hb}", (0, 0, 0), (0.068, 0.34, 0.076), red, bevel=0.004, uv_scale=0.8)
            parent_keep_local(bar, w, loc=(sx * (1.26 + hb * 0.125), 0.14, 0.0))

        # Asymmetric weathered tan/grey surface plating & root actuator fairing
        rib_a = box(f"RibPanelA_{tag}", (0, 0, 0), (1.45, 0.13, 0.082), alloy, bevel=0.008)
        parent_keep_local(rib_a, w, loc=(sx * 1.40, -0.40, 0.0))
        rib_b = box(f"RibPanelB_{tag}", (0, 0, 0), (0.30, 0.88, 0.084), tan_panel, bevel=0.010)
        parent_keep_local(rib_b, w, loc=(sx * 0.94, 0.04, 0.0))
        actuator = cyl(f"Actuator_{tag}", (0, 0, 0), 0.048, 0.42, pipe_metal, rot=(0, 90, 0), verts=12)
        parent_keep_local(actuator, w, loc=(sx * 0.56, -0.34, sz * 0.06), rot=(0, 90, 0))

        # Iconic Incom 4L4 Fusial Thrust Engine Nacelle at wing root
        eng_x = sx * 0.28
        eng_z = sz * 0.165
        # Segmented metallic compressor barrel
        eng_body = cyl(f"IntakeBody_{tag}", (0, 0, 0), 0.265, 1.72, alloy, rot=(90, 0, 0), verts=28, uv_scale=0.6)
        parent_keep_local(eng_body, w, loc=(eng_x, -0.58, eng_z), rot=(90, 0, 0))
        # Dark recessed rear casing band
        eng_band = cyl(f"IntakeBand_{tag}", (0, 0, 0), 0.270, 0.42, dark, rot=(90, 0, 0), verts=28)
        parent_keep_local(eng_band, w, loc=(eng_x, -1.16, eng_z), rot=(90, 0, 0))
        # Crisp silver-grey circular front intake cowling lip
        cowl = torus(f"IntakeCowl_{tag}", (0, 0, 0), 0.248, 0.048, hull, rot=(90, 0, 0), maj_segs=32, min_segs=12)
        parent_keep_local(cowl, w, loc=(eng_x, 0.29, eng_z), rot=(90, 0, 0))
        # Recessed dark intake duct & central turbine spinner cone
        backing = cyl(f"IntakeBack_{tag}", (0, 0, 0), 0.225, 0.05, dark, rot=(90, 0, 0), verts=24)
        parent_keep_local(backing, w, loc=(eng_x, 0.16, eng_z), rot=(90, 0, 0))
        spinner = cone(f"TurbineSpin_{tag}", (0, 0, 0), 0.075, 0.018, 0.20, pipe_metal, rot=(-90, 0, 0), verts=16)
        parent_keep_local(spinner, w, loc=(eng_x, 0.23, eng_z), rot=(-90, 0, 0))
        # 12 radial turbine fan blades (metallic so rim light catches them)
        for b in range(12):
            ba = b * 30.0
            rad = D(ba)
            blade = box(f"TurbineBlade_{tag}_{b}", (0, 0, 0), (0.020, 0.050, 0.155), pipe_metal, bevel=0.002)
            parent_keep_local(blade, w,
                              loc=(eng_x + math.cos(rad) * 0.13, 0.20, eng_z + math.sin(rad) * 0.13),
                              rot=(0, ba + 24.0, 0))
        # 4 axial compressor clamp rings along nacelle
        for y_off in (0.02, -0.34, -0.70, -1.04):
            ring = torus(f"NacelleRing_{tag}_{y_off:.2f}", (0, 0, 0), 0.276, 0.020, hull, rot=(90, 0, 0),
                         maj_segs=28, min_segs=8)
            parent_keep_local(ring, w, loc=(eng_x, y_off, eng_z), rot=(90, 0, 0))
        # Side coolant conduit pipe along nacelle
        cond = cyl(f"NacellePipe_{tag}", (0, 0, 0), 0.022, 1.38, pipe_metal, rot=(90, 0, 0), verts=10)
        parent_keep_local(cond, w, loc=(eng_x + sx * 0.27, -0.58, eng_z), rot=(90, 0, 0))

        # Longer tapered exhaust nozzle with 6 petal ribs & iconic fiery orange-red Star Wars plasma glow
        nozzle = cone(f"Nozzle_{tag}", (0, 0, 0), 0.255, 0.185, 0.56, dark, rot=(90, 0, 0), verts=24)
        parent_keep_local(nozzle, w, loc=(eng_x, -1.66, eng_z), rot=(90, 0, 0))
        noz_lip = torus(f"NozzleLip_{tag}", (0, 0, 0), 0.188, 0.022, pipe_metal, rot=(90, 0, 0), maj_segs=24, min_segs=8)
        parent_keep_local(noz_lip, w, loc=(eng_x, -1.94, eng_z), rot=(90, 0, 0))
        for p_i in range(6):
            pa = p_i * 60.0
            pr = D(pa)
            petal = box(f"NozzlePetal_{tag}_{p_i}", (0, 0, 0), (0.036, 0.42, 0.028), alloy, bevel=0.004)
            parent_keep_local(petal, w,
                              loc=(eng_x + math.cos(pr) * 0.215, -1.68, eng_z + math.sin(pr) * 0.215),
                              rot=(0, pa, 0))
        glow_ring = torus(f"NozzleOrange_{tag}", (0, 0, 0), 0.155, 0.034, eng_ring, rot=(90, 0, 0),
                          maj_segs=24, min_segs=8)
        parent_keep_local(glow_ring, w, loc=(eng_x, -1.93, eng_z), rot=(90, 0, 0))
        glow_core = cyl(f"NozzleCore_{tag}", (0, 0, 0), 0.145, 0.08, eng_core, rot=(90, 0, 0), verts=20)
        parent_keep_local(glow_core, w, loc=(eng_x, -1.90, eng_z), rot=(90, 0, 0))

        # Iconic KX9 Wingtip Laser Cannon
        cx = sx * 2.86
        cz = 0.02
        # Armored rear power coupling drum with cooling fins
        cpod = cyl(f"CannonPod_{tag}", (0, 0, 0), 0.115, 0.68, alloy, rot=(90, 0, 0), verts=16)
        parent_keep_local(cpod, w, loc=(cx, -0.36, cz), rot=(90, 0, 0))
        for fy in (-0.58, -0.36, -0.14):
            fin = cyl(f"CannonFin_{tag}_{fy:.2f}", (0, 0, 0), 0.132, 0.038, dark, rot=(90, 0, 0), verts=16)
            parent_keep_local(fin, w, loc=(cx, fy, cz), rot=(90, 0, 0))
        # Long stepped barrel
        cbarrel = cyl(f"Cannon_{tag}", (0, 0, 0), 0.052, 2.08, dark, rot=(90, 0, 0), verts=16)
        parent_keep_local(cbarrel, w, loc=(cx, 0.90, cz), rot=(90, 0, 0))
        # Recoil / heat-sink cooling collars
        for ry, rr in ((0.14, 0.095), (0.42, 0.086), (0.98, 0.068), (1.56, 0.076)):
            col = cyl(f"CannonCollar_{tag}_{ry:.2f}", (0, 0, 0), rr, 0.075, hull, rot=(90, 0, 0), verts=16)
            parent_keep_local(col, w, loc=(cx, ry, cz), rot=(90, 0, 0))
        # Distinctive open 4-prong split flash-suppressor fork
        mz_base = cyl(f"Muzzle_{tag}", (0, 0, 0), 0.088, 0.18, dark, rot=(90, 0, 0), verts=16)
        parent_keep_local(mz_base, w, loc=(cx, 1.94, cz), rot=(90, 0, 0))
        for p_ang in (0, 90, 180, 270):
            pr = D(p_ang)
            prong = box(f"MuzzleProng_{tag}_{p_ang}", (0, 0, 0), (0.022, 0.40, 0.028), pipe_metal, bevel=0.004)
            parent_keep_local(prong, w,
                              loc=(cx + math.cos(pr) * 0.085, 2.16, cz + math.sin(pr) * 0.085),
                              rot=(0, p_ang, 0))

    if export:
        export_glb("xwing.glb")


# ==============================================================================
# TIE/LN FIGHTER
# ==============================================================================

def build_tie(export=True):
    hull = pbr_mat("TIE_Hull", "tie_hull", normal_strength=1.05)
    solar = pbr_mat("TIE_Solar", "tie_solar", normal_strength=1.15)
    dark = pbr_mat("TIE_Dark", "xwing_metal", normal_strength=1.0)
    red = pbr_mat("TIE_ImpRed", "drone_red", normal_strength=0.8)
    glass = simple_mat("TIE_Glass", (0.03, 0.09, 0.16), metallic=0.25, roughness=0.08,
                       emission=(0.04, 0.16, 0.28), estr=0.35)
    ion_glow = simple_mat("TIE_IonRed", (1.0, 0.18, 0.08), metallic=0.0, roughness=0.3,
                          emission=(1.0, 0.14, 0.06), estr=8.0)

    # Faceted armored spherical cockpit pod
    sphere("CockpitBall", (0, 0, 0), 0.98, hull, segs=32, rings=18, uv_scale=0.52, smooth=True)
    # Armored equatorial seam band & side mounts
    torus("PodEquator", (0, 0, 0), 0.975, 0.045, dark, maj_segs=36, min_segs=10)
    cyl("TopHatchBase", (0, 0, 0.93), 0.42, 0.14, dark, verts=8, bevel=0.015, smooth=False)
    cyl("TopHatchCap", (0, 0, 1.00), 0.30, 0.06, hull, verts=8, bevel=0.01, smooth=False)
    cyl("BottomHatch", (0, 0, -0.94), 0.36, 0.14, dark, verts=8, bevel=0.015, smooth=False)
    box("ImpStripe", (0, 0.44, 0.95), (0.34, 0.56, 0.05), red, rot=(28, 0, 0), bevel=0.008)

    # Recessed octagonal front viewport + 8 radiating struts
    cyl("ViewportRim", (0, 0.87, 0.08), 0.59, 0.18, dark, rot=(90, 0, 0), verts=8, bevel=0.02, smooth=False)
    cyl("ViewportGlass", (0, 0.84, 0.08), 0.51, 0.12, glass, rot=(90, 0, 0), verts=8, smooth=False)
    cyl("ViewportInnerRing", (0, 0.955, 0.08), 0.19, 0.05, dark, rot=(90, 0, 0), verts=8, bevel=0.006, smooth=False)
    sphere("ViewportEye", (0, 0.95, 0.08), 0.105, ion_glow, segs=18, rings=10)
    for i in range(8):
        a = i * 45.0
        rad = D(a)
        strut = box(f"WindowStrut_{i}",
                    (math.cos(rad) * 0.36, 0.95, 0.08 + math.sin(rad) * 0.36),
                    (0.36, 0.055, 0.042), dark, rot=(0, a, 0), bevel=0.006)

    # Twin chin blasters
    for s in (-1, 1):
        box(f"ChinPod_{s}", (s * 0.28, 0.68, -0.62), (0.18, 0.38, 0.16), dark, bevel=0.02)
        cyl(f"ChinGun_{s}", (s * 0.28, 1.02, -0.62), 0.048, 0.56, dark, rot=(90, 0, 0), verts=14)
        cyl(f"ChinMuzzle_{s}", (s * 0.28, 1.28, -0.62), 0.062, 0.09, hull, rot=(90, 0, 0), verts=14)

    # Twin Ion rear thruster ports
    box("RearEngineHouse", (0, -0.84, 0.0), (0.94, 0.38, 0.56), dark, bevel=0.04)
    for s in (-1, 1):
        cyl(f"IonPort_{s}", (s * 0.26, -1.03, 0.0), 0.19, 0.18, dark, rot=(90, 0, 0), verts=18)
        torus(f"IonRim_{s}", (s * 0.26, -1.11, 0.0), 0.165, 0.028, hull, rot=(90, 0, 0), maj_segs=24, min_segs=8)
        cyl(f"IonGlow_{s}", (s * 0.26, -1.09, 0.0), 0.145, 0.05, ion_glow, rot=(90, 0, 0), verts=18)
    for z in (-0.18, 0.0, 0.18):
        box(f"RearVent_{z:.2f}", (0, -1.04, z), (0.14, 0.08, 0.05), hull, bevel=0.006)

    # Ribbed Wing Pylons & Hexagonal Solar Wing Arrays
    for s in (-1, 1):
        # Tapered pylon arm from pod to solar panel hub
        cyl(f"Pylon_{s}", (s * 1.48, 0, 0), 0.24, 1.42, hull, rot=(0, 90, 0), verts=8, bevel=0.015, smooth=False)
        cyl(f"PylonCollarIn_{s}", (s * 0.94, 0, 0), 0.44, 0.18, dark, rot=(0, 90, 0), verts=8, bevel=0.02, smooth=False)
        for rx in (1.22, 1.48, 1.74):
            cyl(f"PylonRib_{s}_{rx:.2f}", (s * rx, 0, 0), 0.30, 0.08, dark, rot=(0, 90, 0), verts=8, smooth=False)

        # Hexagonal solar panel slab (dark photovoltaic texture)
        wx = s * 2.26
        cyl(f"SolarPanel_{s}", (wx, 0, 0), 1.82, 0.11, solar, rot=(0, 90, 0), verts=6,
            bevel=0.015, uv_scale=0.35, smooth=False)

        # Crisp beveled hexagonal outer metallic frame (6 edge beams)
        for k in range(6):
            a0 = D(k * 60.0)
            a1 = D((k + 1) * 60.0)
            p0 = Vector((wx, math.cos(a0) * 1.82, math.sin(a0) * 1.82))
            p1 = Vector((wx, math.cos(a1) * 1.82, math.sin(a1) * 1.82))
            mid = (p0 + p1) * 0.5
            seg_len = (p1 - p0).length + 0.12
            ang_x = math.degrees(math.atan2(p1.z - p0.z, p1.y - p0.y))
            box(f"PanelRimBeam_{s}_{k}", tuple(mid), (0.20, seg_len, 0.14), hull,
                rot=(ang_x, 0, 0), bevel=0.018, uv_scale=0.55)

        # 3 full-diameter radial structural ribs (both inner & outer faces raised)
        for i, a in enumerate((0, 60, 120)):
            box(f"PanelSpoke_{s}_{i}", (wx, 0, 0), (0.19, 3.56, 0.16), hull,
                rot=(a, 0, 0), bevel=0.015, uv_scale=0.5)

        # Central octagonal clamp hub
        cyl(f"PanelHub_{s}", (wx, 0, 0), 0.48, 0.28, dark, rot=(0, 90, 0), verts=6, bevel=0.025, smooth=False)
        cyl(f"PanelHubCap_{s}", (wx + s * 0.16, 0, 0), 0.28, 0.09, hull, rot=(0, 90, 0), verts=8, bevel=0.015, smooth=False)

    if export:
        export_glb("tie_fighter.glb")


# ==============================================================================
# IMPERIAL HUNTER DRONE (with Rear-Facing Defense Blaster Turret)
# ==============================================================================

def pbr_albedo_only_mat(name, tex_kind, metallic=0.65, roughness=0.35):
    """GlTF-safe material with crisp packed 1024x1024 Albedo texture and scalar PBR factors."""
    if tex_kind not in TEX_CACHE:
        alb, rough, metal, nrm = _build_pbr_maps(tex_kind, TEX_RES)
        TEX_CACHE[tex_kind] = {
            "albedo": _pack_image(f"Tex_{tex_kind}_Albedo", alb, 'sRGB'),
            "rough":  _pack_image(f"Tex_{tex_kind}_Roughness", rough, 'Non-Color'),
            "metal":  _pack_image(f"Tex_{tex_kind}_Metallic", metal, 'Non-Color'),
            "normal": _pack_image(f"Tex_{tex_kind}_Normal", nrm, 'Non-Color'),
        }
    imgs = TEX_CACHE[tex_kind]
    m = bpy.data.materials.new(name=name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED')
    t_alb = nt.nodes.new('ShaderNodeTexImage')
    t_alb.image = imgs["albedo"]
    t_alb.location = (-400, 200)
    nt.links.new(t_alb.outputs['Color'], bsdf.inputs['Base Color'])
    bsdf.inputs['Metallic'].default_value = metallic
    bsdf.inputs['Roughness'].default_value = roughness
    return m


def build_drone(export=True):
    hull = simple_mat("DR_Hull", (0.16, 0.18, 0.23), metallic=0.80, roughness=0.30)
    redm = simple_mat("DR_Red", (0.62, 0.06, 0.08), metallic=0.45, roughness=0.34)
    dark = simple_mat("DR_Dark", (0.09, 0.10, 0.13), metallic=0.85, roughness=0.28)
    eye_red = simple_mat("DR_EyeRed", (1.0, 0.08, 0.10), metallic=0.0, roughness=0.18,
                         emission=(1.0, 0.10, 0.12), estr=9.0)
    mag_glow = simple_mat("DR_MagGlow", (0.75, 0.15, 1.0), metallic=0.0, roughness=0.25,
                          emission=(0.82, 0.22, 1.0), estr=6.5)

    # Faceted stealth-hunter fuselage
    def _dsec(y, wx, hz_t, hz_b, chine=0.0):
        return [
            (-wx * 0.55, y, hz_t),
            ( wx * 0.55, y, hz_t),
            ( wx,        y, chine + 0.04),
            ( wx * 0.78, y, hz_b),
            (-wx * 0.78, y, hz_b),
            (-wx,        y, chine + 0.04),
        ]

    d_secs = [
        _dsec(-1.05, 0.50, 0.28, -0.22, 0.02),
        _dsec(-0.38, 0.76, 0.36, -0.28, 0.02),
        _dsec( 0.35, 0.70, 0.32, -0.24, 0.02),
        _dsec( 0.92, 0.44, 0.20, -0.15, 0.02),
        _dsec( 1.24, 0.20, 0.10, -0.07, 0.01),
    ]
    loft_profile("DroneFuselage", d_secs, hull, bevel=0.0, uv_scale=0.55, smooth=False)

    # Dorsal armor spine & crimson flank cowlings
    box("DroneSpine", (0, 0.18, 0.36), (0.36, 1.05, 0.12), dark, rot=(-4, 0, 0), bevel=0.0)
    box("DroneSpineRed", (0, 0.42, 0.415), (0.16, 0.48, 0.04), redm, rot=(-5, 0, 0), bevel=0.0)

    # Glowing multi-lens front optical sensor array
    box("SensorVisor", (0, 0.98, 0.09), (0.58, 0.26, 0.18), dark, rot=(10, 0, 0), bevel=0.0)
    sphere("SensorEyeCenter", (0, 1.08, 0.09), 0.095, eye_red, scale=(1.0, 0.7, 1.0), segs=16, rings=8)
    for s in (-1, 1):
        sphere(f"SensorEyeSide_{s}", (s * 0.19, 1.03, 0.08), 0.052, eye_red, scale=(1.0, 0.7, 1.0), segs=12, rings=6)
        # Forward armored mandible prongs
        box(f"Prong_{s}", (s * 0.44, 1.05, -0.02), (0.09, 0.62, 0.10), dark, rot=(0, 0, s * -6), bevel=0.0)
        box(f"ProngTip_{s}", (s * 0.46, 1.32, -0.02), (0.05, 0.16, 0.06), redm, rot=(0, 0, s * -6), bevel=0.0)

    # Swept stabilizer wings + wingtip sensor vanes
    for s in (-1, 1):
        w_root = [
            (s * 0.56,  0.34, -0.04),
            (s * 0.56,  0.34,  0.05),
            (s * 0.56, -0.68,  0.06),
            (s * 0.56, -0.68, -0.05),
        ]
        w_tip = [
            (s * 1.48, -0.32, -0.09),
            (s * 1.48, -0.32, -0.03),
            (s * 1.48, -0.82, -0.03),
            (s * 1.48, -0.82, -0.09),
        ]
        if s < 0:
            w_root = list(reversed(w_root))
            w_tip = list(reversed(w_tip))
        loft_profile(f"WingMain_{s}", [w_root, w_tip], hull, bevel=0.0, uv_scale=0.55, smooth=False)
        box(f"WingStripe_{s}", (s * 1.12, -0.45, -0.01), (0.62, 0.36, 0.09), redm,
            rot=(0, s * 4, s * -32), bevel=0.0, uv_scale=0.7)
        box(f"WingTipVane_{s}", (s * 1.48, -0.58, 0.08), (0.05, 0.46, 0.30), dark, bevel=0.0)

    # Dorsal stabilizer fin + comms antenna with glowing beacon
    box("DorsalFin", (0, -0.22, 0.58), (0.06, 0.62, 0.42), dark, rot=(-28, 0, 0), bevel=0.0)
    cyl("Antenna", (0.28, -0.25, 0.62), 0.024, 0.68, dark, rot=(-8, 12, 0), verts=10)
    sphere("AntennaTip", (0.35, -0.30, 0.96), 0.062, mag_glow, segs=12, rings=6)

    # Twin angled rear engine thruster vents
    for s in (-1, 1):
        cyl(f"ThrusterPod_{s}", (s * 0.34, -1.04, -0.02), 0.19, 0.40, dark, rot=(90, 0, 0), verts=16)
        torus(f"ThrusterRim_{s}", (s * 0.34, -1.23, -0.02), 0.165, 0.026, hull, rot=(90, 0, 0), maj_segs=20, min_segs=8)
        cyl(f"ThrusterGlow_{s}", (s * 0.34, -1.20, -0.02), 0.145, 0.05, eye_red, rot=(90, 0, 0), verts=16)

    # Belly tactical pulse emitter
    cyl("BellyRing", (0, -0.05, -0.30), 0.25, 0.06, dark, verts=16)
    cyl("BellyGlow", (0, -0.05, -0.33), 0.18, 0.04, mag_glow, verts=16)

    # Clearly visible REAR-FACING DEFENSE BLASTER TURRET (mounted aft dorsal, aimed -Y)
    cyl("RearTurretBase", (0, -0.68, 0.34), 0.28, 0.16, dark, verts=14)
    box("RearTurretYoke", (0, -0.70, 0.48), (0.36, 0.32, 0.22), redm, bevel=0.0)
    box("RearTurretCap", (0, -0.66, 0.60), (0.24, 0.26, 0.09), hull, bevel=0.0)
    sphere("RearTurretSensor", (0, -0.87, 0.50), 0.058, eye_red, segs=12, rings=6)
    for s in (-1, 1):
        cyl(f"RearTurretBarrel_{s}", (s * 0.125, -1.16, 0.49), 0.036, 0.72, dark, rot=(90, 0, 0), verts=12)
        cyl(f"RearTurretCollar_{s}", (s * 0.125, -0.96, 0.49), 0.054, 0.09, hull, rot=(90, 0, 0), verts=12)
        cyl(f"RearTurretMuzzle_{s}", (s * 0.125, -1.52, 0.49), 0.048, 0.09, dark, rot=(90, 0, 0), verts=12)

    if export:
        export_glb("drone.glb")


# ==============================================================================
# 3-SHIP SHOWCASE PREVIEW RENDER
# ==============================================================================

def _place_group(existing_before, loc, rot_deg=(0, 0, 0), scale=1.0):
    """Wrap newly added mesh objects under an empty root so we can pose ships cleanly."""
    new_objs = [o for o in bpy.data.objects if o not in existing_before and o.type == 'MESH' and o.parent is None]
    root = bpy.data.objects.new("ShipGroup", None)
    bpy.context.collection.objects.link(root)
    for o in new_objs:
        o.parent = root
    root.location = loc
    root.rotation_euler = tuple(D(a) for a in rot_deg)
    root.scale = (scale, scale, scale)
    return root


def render_showcase():
    clear_scene()
    # Dual-angle hero showcase of the upgraded Star Wars T-65B X-Wing (Red Five):
    # Left: Front 3/4 view (nose, canopy, R2-D2, intakes, Red Five stripes, KX9 cannons)
    before = set(bpy.data.objects)
    build_xwing(export=False)
    _place_group(before, loc=(3.2, 0.5, 0.3), rot_deg=(8, -12, -32), scale=0.92)

    # Right: Rear 3/4 view (greebled tapered rear bulkhead, longer exhaust nozzles, fiery orange-red cores)
    before = set(bpy.data.objects)
    build_xwing(export=False)
    _place_group(before, loc=(-3.5, -1.6, 0.65), rot_deg=(-8, 14, 146), scale=0.88)

    # Studio space-hangar backdrop
    world = bpy.data.worlds.new("ShowcaseWorld")
    world.use_nodes = True
    nt = world.node_tree
    bg = next(n for n in nt.nodes if n.type == 'BACKGROUND')
    bg.inputs[0].default_value = (0.04, 0.048, 0.09, 1.0)
    bg.inputs[1].default_value = 0.78
    bpy.context.scene.world = world

    # Subtle reflective hangar floor plane
    bpy.ops.mesh.primitive_plane_add(size=80, location=(0, 0, -2.9))
    floor = bpy.context.active_object
    floor.name = "ShowcaseFloor"
    floor.data.materials.append(simple_mat("FloorMat", (0.06, 0.065, 0.11), metallic=0.35, roughness=0.45))

    # 3-point studio lighting + cool rim
    bpy.ops.object.light_add(type='AREA', location=(9.5, 9.5, 8.5))
    key = bpy.context.active_object
    key.data.energy = 2100.0
    key.data.size = 6.5
    key.data.color = (1.0, 0.96, 0.90)
    look_at(key, (0, 0, 0.5))

    bpy.ops.object.light_add(type='AREA', location=(-10.0, 6.5, 5.0))
    fill = bpy.context.active_object
    fill.data.energy = 1050.0
    fill.data.size = 7.0
    fill.data.color = (0.72, 0.84, 1.0)
    look_at(fill, (-1.0, -0.5, 0.5))

    bpy.ops.object.light_add(type='AREA', location=(0.0, -10.5, 7.2))
    rim = bpy.context.active_object
    rim.data.energy = 1500.0
    rim.data.size = 8.0
    rim.data.color = (0.58, 0.80, 1.0)
    look_at(rim, (0, -1.0, 0.8))

    bpy.ops.object.camera_add(location=(0.2, 13.8, 3.8))
    cam = bpy.context.active_object
    cam.data.lens = 38.0
    look_at(cam, (-0.1, -0.5, 0.45))
    bpy.context.scene.camera = cam

    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.samples = 40
    sc.cycles.use_denoising = False
    sc.render.resolution_x = 1600
    sc.render.resolution_y = 900
    sc.render.filepath = PREVIEW
    bpy.ops.render.render(write_still=True)
    print(f"PREVIEW {PREVIEW} ({os.path.getsize(PREVIEW):,} bytes)")


# ==============================================================================
# MAIN
# ==============================================================================

if __name__ == "__main__":
    clear_scene(); build_xwing(export=True)
    clear_scene(); build_tie(export=True)
    clear_scene(); build_drone(export=True)
    render_showcase()
    print("ALL MODELS DONE ->", MODELS)
