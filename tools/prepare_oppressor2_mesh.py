"""Converts the OpenRAGE-exported GTA V `oppressor2.gltf` into clean Wavefront
OBJ files ready for VISE's `scripts/stream-prop/stream_prop.py` (GTA VI 1.0.2.1).

Features:
- Preserves GTA V Oppressor Mk II real geometry in native RAGE metres (+Z up, +Y front).
- Splits each LOD into `body`, `wing_l`, `wing_r`, `fins_l`, and `fins_r` via
  skeleton joint weights and connected-component geometry isolation, shifting left/right
  lower wings into local hinge space `(+-0.085, 0.0, -0.255)` for smooth roll folding.
- Classifies all 21 RAGE vehicle shader materials into clean semantic groups
  matching `stream_prop.py`'s 5x5 donor colour palette.
- Welds duplicate vertices and spatially sorts triangles so RAGE9
  `drawable_write.index_buffer()` packs clusters compactly well below limits.
"""
import argparse
import heapq
import json
import math
import os
import struct
import sys
import zlib


WING_HINGE_X = 0.085
WING_HINGE_Z = -0.255

# 5x5 donor palette chart (col, row) -> (R, G, B)
PALETTE_RGB = {
    (0, 0): (185, 185, 185),  # light grey
    (1, 0): (118, 128, 104),  # grey-green
    (2, 0): (82, 58, 40),     # dark brown
    (3, 0): (150, 74, 44),    # rust
    (4, 0): (34, 132, 128),   # teal
    (0, 1): (225, 225, 225),  # near white
    (1, 1): (128, 128, 128),  # mid grey
    (2, 1): (56, 142, 68),    # green
    (3, 1): (84, 98, 112),    # slate
    (4, 1): (22, 22, 26),     # near black
    (0, 2): (56, 64, 74),     # dark slate
    (1, 2): (100, 122, 142),  # blue grey
    (2, 2): (96, 210, 72),    # bright green
    (3, 2): (36, 96, 200),    # blue
    (4, 2): (204, 130, 148),  # dusty pink
    (0, 3): (42, 44, 48),     # charcoal
    (1, 3): (32, 76, 42),     # dark green
    (2, 3): (208, 168, 54),   # gold
    (3, 3): (108, 42, 128),   # plum
    (4, 3): (128, 26, 28),    # dark red
    (0, 4): (238, 214, 42),   # yellow
    (1, 4): (232, 128, 30),   # amber
    (2, 4): (246, 246, 246),  # white
    (3, 4): (88, 188, 238),   # sky blue
    (4, 4): (218, 36, 36),    # red
}

DOLLA_ALLOWED = (
    (0, 0), (1, 0), (0, 1), (2, 1), (1, 3),
    (2, 2), (2, 4), (0, 3), (4, 1), (2, 3),
)

COMPONENT_TYPE = {
    5120: ('b', 1),
    5121: ('B', 1),
    5122: ('h', 2),
    5123: ('H', 2),
    5125: ('I', 4),
    5126: ('f', 4),
}

NUM_COMPONENTS = {
    'SCALAR': 1,
    'VEC2': 2,
    'VEC3': 3,
    'VEC4': 4,
}

PARTS = ('body', 'wing_l', 'wing_r', 'fins_l', 'fins_r')


def read_accessor(gltf, bin_data, accessor_idx):
    acc = gltf['accessors'][accessor_idx]
    bv = gltf['bufferViews'][acc['bufferView']]
    comp_fmt, comp_size = COMPONENT_TYPE[acc['componentType']]
    n_comp = NUM_COMPONENTS[acc['type']]
    stride = bv.get('byteStride', comp_size * n_comp)
    base = bv.get('byteOffset', 0) + acc.get('byteOffset', 0)
    count = acc['count']
    fmt = f'<{n_comp}{comp_fmt}'
    out = []
    for i in range(count):
        off = base + i * stride
        vals = struct.unpack_from(fmt, bin_data, off)
        out.append(vals[0] if n_comp == 1 else vals)
    return out


def classify_material(mat):
    """Maps a GTA V Oppressor Mk II glTF material to a semantic palette name."""
    rage = mat.get('extras', {}).get('rage', {})
    shader = (rage.get('shader') or mat.get('name') or '').upper()
    textures = [t.get('texture', '').lower() for t in rage.get('textures', [])]
    tex_str = ' '.join(textures)

    if 'glass' in tex_str:
        return 'glass'
    if 'dials' in tex_str or shader in ('SHADER_F36CFB59', 'SHADER_0FA9ECE2'):
        return 'glow'
    if 'leather' in tex_str:
        return 'armor'
    if any(k in tex_str for k in ('pcj_detail', 'straightfour', 'vtwin_chrome', 'bikedetail')):
        return 'metal'
    if any(k in tex_str for k in ('op_jetengine', 'op2_enginedetail', 'esskey_hd_detail', 'mesh_3a')) or 'detail' in textures:
        return 'trim'
    if 'detail2' in tex_str or 'doorshut' in tex_str or shader == 'SHADER_0A853C1A':
        return 'armor'
    return 'chassis'


def norm3(v):
    l = math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
    if l < 1e-12:
        return (0.0, 0.0, 1.0)
    return (v[0] / l, v[1] / l, v[2] / l)


def _vk(p):
    return (round(p[0], 3), round(p[1], 3), round(p[2], 3))


def _paeth(a, b, c):
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def load_png_downsampled(path, step=4):
    """Pure-Python 8-bit RGB/RGBA PNG reader with block downsampling."""
    with open(path, 'rb') as f:
        data = f.read()
    if data[:8] != b'\x89PNG\r\n\x1a\n':
        raise ValueError(f'Not a PNG file: {path}')
    pos = 8
    width = height = bit_depth = color_type = 0
    idat = bytearray()
    while pos < len(data):
        length = struct.unpack_from('>I', data, pos)[0]
        ctype = data[pos + 4:pos + 8]
        chunk = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if ctype == b'IHDR':
            width, height, bit_depth, color_type = struct.unpack('>IIBB', chunk[:10])
        elif ctype == b'IDAT':
            idat.extend(chunk)
        elif ctype == b'IEND':
            break
    if bit_depth != 8 or color_type not in (2, 6):
        raise ValueError(f'Unsupported PNG format (bit_depth={bit_depth}, color_type={color_type})')
    bpp = 3 if color_type == 2 else 4
    raw = zlib.decompress(bytes(idat))
    stride = width * bpp
    rows = []
    prev = bytearray(stride)
    idx = 0
    for _ in range(height):
        ftype = raw[idx]
        idx += 1
        scan = bytearray(raw[idx:idx + stride])
        idx += stride
        if ftype == 1:
            for i in range(bpp, stride):
                scan[i] = (scan[i] + scan[i - bpp]) & 0xFF
        elif ftype == 2:
            for i in range(stride):
                scan[i] = (scan[i] + prev[i]) & 0xFF
        elif ftype == 3:
            for i in range(stride):
                a = scan[i - bpp] if i >= bpp else 0
                scan[i] = (scan[i] + ((a + prev[i]) >> 1)) & 0xFF
        elif ftype == 4:
            for i in range(stride):
                a = scan[i - bpp] if i >= bpp else 0
                b = prev[i]
                c = prev[i - bpp] if i >= bpp else 0
                scan[i] = (scan[i] + _paeth(a, b, c)) & 0xFF
        rows.append(scan)
        prev = scan

    dw = max(1, width // step)
    dh = max(1, height // step)
    pixels = []
    for y in range(dh):
        sy = min(height - 1, y * step + step // 2)
        row = rows[sy]
        out_row = []
        for x in range(dw):
            sx = min(width - 1, x * step + step // 2) * bpp
            out_row.append((row[sx], row[sx + 1], row[sx + 2]))
        pixels.append(out_row)
    return dw, dh, pixels


def nearest_swatch(r, g, b, allowed=None):
    candidates = allowed if allowed is not None else PALETTE_RGB.keys()
    best = (4, 1)
    best_d = 10**12
    for sw in candidates:
        pr, pg, pb = PALETTE_RGB[sw]
        d = (r - pr) ** 2 + (g - pg) ** 2 + (b - pb) ** 2
        if d < best_d:
            best_d = d
            best = sw
    return f'pal_{best[0]}_{best[1]}'


def convert_mesh_parts(gltf, bin_data, mesh_idx, z_offset=0.0):
    mesh_def = gltf['meshes'][mesh_idx]
    raw_tris = []  # (pa, pb, pc, na, nb, nc, mat_name, ja, jb, jc, uva, uvb, uvc)

    for prim in mesh_def.get('primitives', []):
        attrs = prim['attributes']
        pos_list = read_accessor(gltf, bin_data, attrs['POSITION'])
        nrm_list = read_accessor(gltf, bin_data, attrs['NORMAL']) if 'NORMAL' in attrs else None
        jts_list = read_accessor(gltf, bin_data, attrs['JOINTS_0']) if 'JOINTS_0' in attrs else None
        uv_key = 'TEXCOORD_1' if 'TEXCOORD_1' in attrs else ('TEXCOORD_0' if 'TEXCOORD_0' in attrs else None)
        uv_list = read_accessor(gltf, bin_data, attrs[uv_key]) if uv_key else None
        idx_list = read_accessor(gltf, bin_data, prim['indices'])

        mat_idx = prim.get('material', 0)
        mat_name = classify_material(gltf['materials'][mat_idx])

        for t in range(0, len(idx_list), 3):
            ia, ib, ic = idx_list[t], idx_list[t + 1], idx_list[t + 2]
            pa = (float(pos_list[ia][0]), float(pos_list[ia][1]), float(pos_list[ia][2]) + z_offset)
            pb = (float(pos_list[ib][0]), float(pos_list[ib][1]), float(pos_list[ib][2]) + z_offset)
            pc = (float(pos_list[ic][0]), float(pos_list[ic][1]), float(pos_list[ic][2]) + z_offset)
            if pa == pb or pb == pc or pa == pc:
                continue
            na = norm3(nrm_list[ia]) if nrm_list is not None else (0.0, 0.0, 1.0)
            nb = norm3(nrm_list[ib]) if nrm_list is not None else (0.0, 0.0, 1.0)
            nc = norm3(nrm_list[ic]) if nrm_list is not None else (0.0, 0.0, 1.0)
            ja = int(jts_list[ia][0]) if jts_list is not None else -1
            jb = int(jts_list[ib][0]) if jts_list is not None else -1
            jc = int(jts_list[ic][0]) if jts_list is not None else -1
            uva = (float(uv_list[ia][0]), float(uv_list[ia][1])) if uv_list is not None else (0.5, 0.5)
            uvb = (float(uv_list[ib][0]), float(uv_list[ib][1])) if uv_list is not None else (0.5, 0.5)
            uvc = (float(uv_list[ic][0]), float(uv_list[ic][1])) if uv_list is not None else (0.5, 0.5)
            raw_tris.append((pa, pb, pc, na, nb, nc, mat_name, ja, jb, jc, uva, uvb, uvc))

    tri_part = [None] * len(raw_tris)
    for ti, tri in enumerate(raw_tris):
        joints = (tri[7], tri[8], tri[9])
        if any(j in (37, 39) for j in joints):
            tri_part[ti] = 'fins_r'
        elif any(j in (38, 40) for j in joints):
            tri_part[ti] = 'fins_l'

    # Build vertex-key adjacency only for non-fin triangles so lower wings separate cleanly
    adj = {}
    for ti, tri in enumerate(raw_tris):
        if tri_part[ti] is not None:
            continue
        for p in (tri[0], tri[1], tri[2]):
            adj.setdefault(_vk(p), []).append(ti)

    visited = set()
    for ti in range(len(raw_tris)):
        if tri_part[ti] is not None or ti in visited:
            continue
        stack = [ti]
        visited.add(ti)
        comp = []
        min_x, max_x = math.inf, -math.inf
        min_z = math.inf
        while stack:
            u = stack.pop()
            comp.append(u)
            tri = raw_tris[u]
            for p in (tri[0], tri[1], tri[2]):
                if p[0] < min_x:
                    min_x = p[0]
                if p[0] > max_x:
                    max_x = p[0]
                if p[2] < min_z:
                    min_z = p[2]
                for nb in adj.get(_vk(p), ()):
                    if nb not in visited:
                        visited.add(nb)
                        stack.append(nb)

        if (min_z - z_offset) < -0.35 and max_x < 0.0:
            part = 'wing_l'
        elif (min_z - z_offset) < -0.35 and min_x > 0.0:
            part = 'wing_r'
        else:
            part = 'body'

        for u in comp:
            tri_part[u] = part

    out_parts = {}
    for part in PARTS:
        verts_map = {}
        positions = []
        normals = []
        tris_by_mat = {}

        if part == 'wing_l':
            shift_x, shift_z = +WING_HINGE_X, -WING_HINGE_Z
        elif part == 'wing_r':
            shift_x, shift_z = -WING_HINGE_X, -WING_HINGE_Z
        else:
            shift_x, shift_z = 0.0, 0.0

        def shift_pos(p, jv):
            px, py, pz = p[0] + shift_x, p[1], p[2] + shift_z
            if part == 'fins_l' and jv not in (38, 40):
                px = min(-0.02, px + 0.12)
            elif part == 'fins_r' and jv not in (37, 39):
                px = max(0.02, px - 0.12)
            return (px, py, pz)

        def add_v(p, n, jv):
            px, py, pz = shift_pos(p, jv)
            key = (round(px, 5), round(py, 5), round(pz, 5), round(n[0], 3), round(n[1], 3), round(n[2], 3))
            vid = verts_map.get(key)
            if vid is None:
                positions.append((px, py, pz))
                normals.append(n)
                vid = len(positions)
                verts_map[key] = vid
            return vid

        for ti, tri in enumerate(raw_tris):
            if tri_part[ti] != part:
                continue
            va = add_v(tri[0], tri[3], tri[7])
            vb = add_v(tri[1], tri[4], tri[8])
            vc = add_v(tri[2], tri[5], tri[9])
            if va != vb and vb != vc and va != vc:
                # Colorize upper extendable aero blades with chassis paint alongside lower wings
                mat_name = 'chassis' if part in ('fins_l', 'fins_r') else tri[6]
                tris_by_mat.setdefault(mat_name, []).append((va, vb, vc))

        for mat_name, tris in tris_by_mat.items():
            def sort_key(tri_idx):
                pa = positions[tri_idx[0] - 1]
                pb = positions[tri_idx[1] - 1]
                pc = positions[tri_idx[2] - 1]
                cx = (pa[0] + pb[0] + pc[0]) / 3.0
                cy = (pa[1] + pb[1] + pc[1]) / 3.0
                cz = (pa[2] + pb[2] + pc[2]) / 3.0
                return (round(cy * 6.0), round(cx * 6.0), round(cz * 6.0))
            tris.sort(key=sort_key)

        out_parts[part] = (positions, normals, tris_by_mat)

    part_uv_tris = {}
    for part in PARTS:
        if part == 'wing_l':
            sx, sz = +WING_HINGE_X, -WING_HINGE_Z
        elif part == 'wing_r':
            sx, sz = -WING_HINGE_X, -WING_HINGE_Z
        else:
            sx, sz = 0.0, 0.0

        def shifted_p(p, jv):
            px, py, pz = p[0] + sx, p[1], p[2] + sz
            if part == 'fins_l' and jv not in (38, 40):
                px = min(-0.02, px + 0.12)
            elif part == 'fins_r' and jv not in (37, 39):
                px = max(0.02, px - 0.12)
            return (px, py, pz)

        uv_list = []
        for ti, t in enumerate(raw_tris):
            if tri_part[ti] != part:
                continue
            if part in ('fins_l', 'fins_r') or t[6] == 'chassis':
                uv_list.append((
                    shifted_p(t[0], t[7]),
                    shifted_p(t[1], t[8]),
                    shifted_p(t[2], t[9]),
                    t[3], t[4], t[5],
                    t[10], t[11], t[12],
                ))
        part_uv_tris[part] = uv_list

    return out_parts, part_uv_tris


def subdivide_chassis_tris(chassis_tris, max_edge=0.068, max_tris=12500):
    """Refines largest chassis triangles via longest-edge bisection up to max_tris."""
    if len(chassis_tris) >= max_tris:
        return list(chassis_tris)

    def max_edge_len(tri):
        p0, p1, p2 = tri[0], tri[1], tri[2]
        d01 = math.dist(p0, p1)
        d12 = math.dist(p1, p2)
        d20 = math.dist(p2, p0)
        return max(d01, d12, d20)

    heap = []
    for idx, tri in enumerate(chassis_tris):
        me = max_edge_len(tri)
        heap.append((-me, idx, tri))
    heapq.heapify(heap)
    next_idx = len(chassis_tris)

    while heap and len(heap) < max_tris:
        neg_me, _, tri = heap[0]
        if -neg_me <= max_edge:
            break
        heapq.heappop(heap)
        p0, p1, p2, n0, n1, n2, uv0, uv1, uv2 = tri
        d01 = math.dist(p0, p1)
        d12 = math.dist(p1, p2)
        d20 = math.dist(p2, p0)

        def mid3(a, b):
            return ((a[0] + b[0]) * 0.5, (a[1] + b[1]) * 0.5, (a[2] + b[2]) * 0.5)

        def mid2(a, b):
            return ((a[0] + b[0]) * 0.5, (a[1] + b[1]) * 0.5)

        if d01 >= d12 and d01 >= d20:
            pm = mid3(p0, p1)
            nm = norm3(mid3(n0, n1))
            uvm = mid2(uv0, uv1)
            t1 = (p0, pm, p2, n0, nm, n2, uv0, uvm, uv2)
            t2 = (pm, p1, p2, nm, n1, n2, uvm, uv1, uv2)
        elif d12 >= d01 and d12 >= d20:
            pm = mid3(p1, p2)
            nm = norm3(mid3(n1, n2))
            uvm = mid2(uv1, uv2)
            t1 = (p0, p1, pm, n0, n1, nm, uv0, uv1, uvm)
            t2 = (p0, pm, p2, n0, nm, n2, uv0, uvm, uv2)
        else:
            pm = mid3(p2, p0)
            nm = norm3(mid3(n2, n0))
            uvm = mid2(uv2, uv0)
            t1 = (p0, p1, pm, n0, n1, nm, uv0, uv1, uvm)
            t2 = (pm, p1, p2, nm, n1, n2, uvm, uv1, uv2)
        heapq.heappush(heap, (-max_edge_len(t1), next_idx, t1))
        next_idx += 1
        heapq.heappush(heap, (-max_edge_len(t2), next_idx, t2))
        next_idx += 1

    return [item[2] for item in heap]


def sample_png_uv(img_tuple, u, v, contrast=1.0):
    w, h, pixels = img_tuple
    px = int((u % 1.0) * (w - 1))
    py = int((v % 1.0) * (h - 1))
    r, g, b = pixels[py][px]
    if contrast != 1.0:
        r = max(0, min(255, int(128 + (r - 128) * contrast)))
        g = max(0, min(255, int(128 + (g - 128) * contrast)))
        b = max(0, min(255, int(128 + (b - 128) * contrast)))
    return (r, g, b)


def eval_livery_material(livery_id, tri, textures, eval_offset=(0.0, 0.0, 0.0)):
    p0, p1, p2, _n0, _n1, _n2, uv0, uv1, uv2 = tri
    cx = (p0[0] + p1[0] + p2[0]) / 3.0 - eval_offset[0]
    cy = (p0[1] + p1[1] + p2[1]) / 3.0 - eval_offset[1]
    cz = (p0[2] + p1[2] + p2[2]) / 3.0 - eval_offset[2]
    cu = (uv0[0] + uv1[0] + uv2[0]) / 3.0
    cv = (uv0[1] + uv1[1] + uv2[1]) / 3.0

    if livery_id == 'dolla' and 'dolla' in textures:
        r, g, b = sample_png_uv(textures['dolla'], cu, cv, contrast=1.35)
        return nearest_swatch(r, g, b, DOLLA_ALLOWED)

    if livery_id == 'tartan' and 'tartan' in textures:
        r, g, b = sample_png_uv(textures['tartan'], cu, cv, contrast=1.15)
        return nearest_swatch(r, g, b)

    if livery_id == 'shark':
        # Naval warbird: nose red mouth + white shark teeth + dark eye on slate-grey hull
        if cy > 0.34 and abs(cx) > 0.03 and 0.14 < cz < 0.39:
            tooth = math.sin(cy * 52.0)
            if abs(cx) > 0.06 and 0.31 < cz < 0.37 and 0.45 < cy < 0.56:
                return 'pal_2_4' if math.hypot(cy - 0.50, cz - 0.34) > 0.024 else 'pal_4_1'
            if cz < 0.25 and abs(tooth) > 0.45:
                return 'pal_2_4'
            return 'pal_4_4'
        if cz > 0.30 and abs(cx) < 0.065:
            return 'pal_0_3'
        return 'pal_3_1'

    if livery_id == 'splatter':
        # Obsidian/charcoal base with bold neon paint splashes
        h1 = math.sin(cx * 27.0 + cy * 19.0 + cz * 23.0)
        h2 = math.cos(cx * 41.0 - cy * 31.0 + cz * 17.0)
        if h1 > 0.72 and h2 > 0.15:
            return 'pal_4_4'  # red
        if h1 < -0.70 and h2 > 0.10:
            return 'pal_3_4'  # cyan
        if h2 < -0.76:
            return 'pal_2_2'  # neon green
        if abs(h1 * h2) > 0.62:
            return 'pal_0_4'  # yellow
        return 'pal_4_1'

    if livery_id == 'camo':
        gx = math.floor((cx + 1.0) * 11.0)
        gy = math.floor((cy + 2.0) * 9.0)
        gz = math.floor((cz + 1.0) * 11.0)
        cell = (gx * 7 + gy * 13 + gz * 19) % 11
        if cell in (0, 1, 2):
            return 'pal_1_3'  # dark green
        if cell in (3, 4):
            return 'pal_1_0'  # olive / grey-green
        if cell in (5, 6):
            return 'pal_2_0'  # dark brown
        if cell == 7:
            return 'pal_4_1'  # near black
        return 'pal_0_3'      # charcoal

    if livery_id == 'racing':
        # Racing blue body with twin white + red centerline stripes & gold pin
        if abs(cx) < 0.032:
            return 'pal_4_4'  # red center stripe
        if abs(cx) < 0.072:
            return 'pal_2_4'  # crisp white flanking stripes
        if abs(cx) < 0.088:
            return 'pal_2_3'  # gold pinstripe
        return 'pal_3_2'      # racing blue

    return 'chassis'


def write_obj(out_path, positions, normals, tris_by_mat):
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, 'w', encoding='utf-8') as f:
        f.write('# Oppressor Mk II extracted from local GTA V (RAGE metres, +Z up, +Y front)\n')
        for px, py, pz in positions:
            f.write(f'v {px:.6f} {py:.6f} {pz:.6f}\n')
        for nx, ny, nz in normals:
            f.write(f'vn {nx:.5f} {ny:.5f} {nz:.5f}\n')
        # Centered UVs (0.30..0.70) for glossy lens glass shader 1; palette materials override UVs anyway
        for px, _py, pz in positions:
            u = max(0.30, min(0.70, 0.50 + 0.18 * (px / 0.65)))
            v = max(0.30, min(0.70, 0.50 + 0.18 * (pz / 0.58)))
            f.write(f'vt {u:.5f} {v:.5f}\n')
        ordered = ['chassis', 'armor', 'metal', 'trim', 'glow', 'glass']
        extras = sorted(m for m in tris_by_mat.keys() if m not in ordered)
        for mat_name in ordered + extras:
            tris = tris_by_mat.get(mat_name)
            if not tris:
                continue
            f.write(f'usemtl {mat_name}\n')
            for a, b, c in tris:
                f.write(f'f {a}/{a}/{a} {b}/{b}/{b} {c}/{c}/{c}\n')


def build_livery_part(base_part, chassis_uv_tris, livery_id, textures, max_tris, max_edge=0.068, eval_offset=(0.0, 0.0, 0.0)):
    base_pos, base_nrm, base_tris_by_mat = base_part
    verts_map = {}
    positions = []
    normals = []
    tris_by_mat = {}

    def add_v(p, n):
        key = (round(p[0], 5), round(p[1], 5), round(p[2], 5), round(n[0], 3), round(n[1], 3), round(n[2], 3))
        vid = verts_map.get(key)
        if vid is None:
            positions.append(p)
            normals.append(n)
            vid = len(positions)
            verts_map[key] = vid
        return vid

    # Copy non-chassis triangles verbatim
    for mat_name, tris in base_tris_by_mat.items():
        if mat_name == 'chassis':
            continue
        dst = tris_by_mat.setdefault(mat_name, [])
        for ia, ib, ic in tris:
            va = add_v(base_pos[ia - 1], base_nrm[ia - 1])
            vb = add_v(base_pos[ib - 1], base_nrm[ib - 1])
            vc = add_v(base_pos[ic - 1], base_nrm[ic - 1])
            if va != vb and vb != vc and va != vc:
                dst.append((va, vb, vc))

    sub_tris = subdivide_chassis_tris(chassis_uv_tris, max_edge=max_edge, max_tris=max_tris)
    for tri in sub_tris:
        mat_name = eval_livery_material(livery_id, tri, textures, eval_offset=eval_offset)
        va = add_v(tri[0], tri[3])
        vb = add_v(tri[1], tri[4])
        vc = add_v(tri[2], tri[5])
        if va != vb and vb != vc and va != vc:
            tris_by_mat.setdefault(mat_name, []).append((va, vb, vc))

    for mat_name, tris in tris_by_mat.items():
        def sort_key(tri_idx):
            pa = positions[tri_idx[0] - 1]
            pb = positions[tri_idx[1] - 1]
            pc = positions[tri_idx[2] - 1]
            return (
                round((pa[1] + pb[1] + pc[1]) / 3.0 * 6.0),
                round((pa[0] + pb[0] + pc[0]) / 3.0 * 6.0),
                round((pa[2] + pb[2] + pc[2]) / 3.0 * 6.0),
            )
        tris.sort(key=sort_key)

    return positions, normals, tris_by_mat


def _append_gltf_part(verts_map, positions, normals, tris_by_mat, gltf_path, mat_override_fn, transform_fn=None, prim_filter=None):
    with open(gltf_path, 'r', encoding='utf-8') as f:
        gl = json.load(f)
    bin_path = os.path.join(os.path.dirname(gltf_path), gl['buffers'][0]['uri'])
    with open(bin_path, 'rb') as f:
        bf = f.read()

    def add_v(p, n):
        key = (round(p[0], 5), round(p[1], 5), round(p[2], 5), round(n[0], 3), round(n[1], 3), round(n[2], 3))
        vid = verts_map.get(key)
        if vid is None:
            positions.append(p)
            normals.append(n)
            vid = len(positions)
            verts_map[key] = vid
        return vid

    for pi, prim in enumerate(gl['meshes'][0]['primitives']):
        if prim_filter is not None and not prim_filter(pi, prim, gl):
            continue
        attrs = prim['attributes']
        pos = read_accessor(gl, bf, attrs['POSITION'])
        nrm = read_accessor(gl, bf, attrs['NORMAL']) if 'NORMAL' in attrs else None
        idx = read_accessor(gl, bf, prim['indices'])
        mat_obj = gl['materials'][prim.get('material', 0)]
        mat_name = mat_override_fn(pi, mat_obj)
        dst = tris_by_mat.setdefault(mat_name, [])
        for t in range(0, len(idx), 3):
            ia, ib, ic = idx[t], idx[t + 1], idx[t + 2]
            pa = (float(pos[ia][0]), float(pos[ia][1]), float(pos[ia][2]))
            pb = (float(pos[ib][0]), float(pos[ib][1]), float(pos[ib][2]))
            pc = (float(pos[ic][0]), float(pos[ic][1]), float(pos[ic][2]))
            na = norm3(nrm[ia]) if nrm is not None else (0.0, 0.0, 1.0)
            nb = norm3(nrm[ib]) if nrm is not None else (0.0, 0.0, 1.0)
            nc = norm3(nrm[ic]) if nrm is not None else (0.0, 0.0, 1.0)
            if transform_fn is not None:
                pa, na = transform_fn(pa, na)
                pb, nb = transform_fn(pb, nb)
                pc, nc = transform_fn(pc, nc)
            va = add_v(pa, na)
            vb = add_v(pb, nb)
            vc = add_v(pc, nc)
            if va != vb and vb != vc and va != vc:
                dst.append((va, vb, vc))


def _add_cylinder(verts_map, positions, normals, tris_by_mat, mat_name, cx, cz, y0, y1, r0, r1, segs=12, cap0=True, cap1=True):
    def add_v(p, n):
        key = (round(p[0], 5), round(p[1], 5), round(p[2], 5), round(n[0], 3), round(n[1], 3), round(n[2], 3))
        vid = verts_map.get(key)
        if vid is None:
            positions.append(p)
            normals.append(n)
            vid = len(positions)
            verts_map[key] = vid
        return vid

    dst = tris_by_mat.setdefault(mat_name, [])
    ring0, ring1 = [], []
    for k in range(segs):
        ang = 2.0 * math.pi * k / segs
        ca, sa = math.cos(ang), math.sin(ang)
        n_side = norm3((ca, 0.0, sa))
        ring0.append(add_v((cx + r0 * ca, y0, cz + r0 * sa), n_side))
        ring1.append(add_v((cx + r1 * ca, y1, cz + r1 * sa), n_side))
    for k in range(segs):
        nk = (k + 1) % segs
        a0, b0 = ring0[k], ring0[nk]
        a1, b1 = ring1[k], ring1[nk]
        dst.append((a0, b0, b1))
        dst.append((a0, b1, a1))
    if cap0 and r0 > 1e-4:
        c0 = add_v((cx, y0, cz), (0.0, -1.0, 0.0))
        for k in range(segs):
            ang = 2.0 * math.pi * k / segs
            ang2 = 2.0 * math.pi * ((k + 1) % segs) / segs
            v0 = add_v((cx + r0 * math.cos(ang), y0, cz + r0 * math.sin(ang)), (0.0, -1.0, 0.0))
            v1 = add_v((cx + r0 * math.cos(ang2), y0, cz + r0 * math.sin(ang2)), (0.0, -1.0, 0.0))
            dst.append((c0, v1, v0))
    if cap1 and r1 > 1e-4:
        c1 = add_v((cx, y1, cz), (0.0, 1.0, 0.0))
        for k in range(segs):
            ang = 2.0 * math.pi * k / segs
            ang2 = 2.0 * math.pi * ((k + 1) % segs) / segs
            v0 = add_v((cx + r1 * math.cos(ang), y1, cz + r1 * math.sin(ang)), (0.0, 1.0, 0.0))
            v1 = add_v((cx + r1 * math.cos(ang2), y1, cz + r1 * math.sin(ang2)), (0.0, 1.0, 0.0))
            dst.append((c1, v0, v1))


def _add_box(verts_map, positions, normals, tris_by_mat, mat_name, x0, x1, y0, y1, z0, z1):
    def add_v(p, n):
        key = (round(p[0], 5), round(p[1], 5), round(p[2], 5), round(n[0], 3), round(n[1], 3), round(n[2], 3))
        vid = verts_map.get(key)
        if vid is None:
            positions.append(p)
            normals.append(n)
            vid = len(positions)
            verts_map[key] = vid
        return vid

    dst = tris_by_mat.setdefault(mat_name, [])
    faces = [
        ((x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1), (0.0, -1.0, 0.0)),
        ((x1, y1, z0), (x0, y1, z0), (x0, y1, z1), (x1, y1, z1), (0.0, 1.0, 0.0)),
        ((x0, y1, z0), (x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (-1.0, 0.0, 0.0)),
        ((x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1), (1.0, 0.0, 0.0)),
        ((x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1), (0.0, 0.0, 1.0)),
        ((x0, y1, z0), (x1, y1, z0), (x1, y0, z0), (x0, y0, z0), (0.0, 0.0, -1.0)),
    ]
    for p0, p1, p2, p3, n in faces:
        a, b, c, d = add_v(p0, n), add_v(p1, n), add_v(p2, n), add_v(p3, n)
        dst.append((a, b, c))
        dst.append((a, c, d))


def build_addon_objs(base_dir, out_dir, z_offset=0.0):
    mods_dir = os.path.join(base_dir, 'assets_gtav', 'exported', 'gltf_mods')
    written = []
    report = {}

    # 1. oppressor2_pod_mg.obj: twin GTA V machine guns at weapon_2a / weapon_2b
    mg_a = os.path.join(mods_dir, 'op2_mgun_a.yft.gltf')
    mg_b = os.path.join(mods_dir, 'op2_mgun_b.yft.gltf')
    if os.path.isfile(mg_a) and os.path.isfile(mg_b):
        vm, pos, nrm, tbm = {}, [], [], {}
        _append_gltf_part(vm, pos, nrm, tbm, mg_a, lambda _pi, _m: 'metal',
                          lambda p, n: ((p[0] - 0.11854, p[1] + 0.817541, p[2] + 0.348061 + z_offset), n))
        _append_gltf_part(vm, pos, nrm, tbm, mg_b, lambda _pi, _m: 'metal',
                          lambda p, n: ((p[0] + 0.11854, p[1] + 0.817541, p[2] + 0.348061 + z_offset), n))
        # Subtle mounting collars
        for sx in (-0.11854, 0.11854):
            _add_cylinder(vm, pos, nrm, tbm, 'armor', sx, 0.348061 + z_offset, 0.74, 0.80, 0.024, 0.022, segs=12)
        p = os.path.join(out_dir, 'oppressor2_pod_mg.obj')
        write_obj(p, pos, nrm, tbm)
        written.append(p)
        report['oppressor2_pod_mg.obj'] = {'total_triangles': sum(len(v) for v in tbm.values())}

    # 2. oppressor2_pod_cannon.obj: heavy twin explosive cannon barrels + op2_chain muzzle collars
    chain_gltf = os.path.join(mods_dir, 'op2_chain.yft.gltf')
    if os.path.isfile(chain_gltf):
        vm, pos, nrm, tbm = {}, [], [], {}
        _append_gltf_part(vm, pos, nrm, tbm, chain_gltf, lambda _pi, _m: 'trim',
                          lambda p, n: ((p[0], p[1] + 0.055, p[2] + z_offset), n),
                          prim_filter=lambda pi, _pr, _gl: pi == 5)
        for sx in (-0.11854, 0.11854):
            cz = 0.348061 + z_offset
            _add_cylinder(vm, pos, nrm, tbm, 'armor', sx, cz, 0.71, 0.84, 0.032, 0.030, segs=14)
            _add_cylinder(vm, pos, nrm, tbm, 'metal', sx, cz, 0.82, 1.03, 0.021, 0.019, segs=14)
            _add_cylinder(vm, pos, nrm, tbm, 'trim', sx, cz, 1.01, 1.06, 0.025, 0.024, segs=14)
            _add_cylinder(vm, pos, nrm, tbm, 'glow', sx, cz, 1.05, 1.065, 0.012, 0.010, segs=10)
        p = os.path.join(out_dir, 'oppressor2_pod_cannon.obj')
        write_obj(p, pos, nrm, tbm)
        written.append(p)
        report['oppressor2_pod_cannon.obj'] = {'total_triangles': sum(len(v) for v in tbm.values())}

    # 3. oppressor2_pod_rockets.obj: twin quad-cell nose homing missile launcher pods
    vm, pos, nrm, tbm = {}, [], [], {}
    for side in (-1.0, 1.0):
        px = side * 0.128
        pz = 0.346 + z_offset
        _add_box(vm, pos, nrm, tbm, 'armor', px - 0.036, px + 0.036, 0.68, 0.94, pz - 0.036, pz + 0.036)
        for dx in (-0.017, 0.017):
            for dz in (-0.017, 0.017):
                _add_cylinder(vm, pos, nrm, tbm, 'metal', px + dx, pz + dz, 0.89, 0.96, 0.014, 0.014, segs=10)
                _add_cylinder(vm, pos, nrm, tbm, 'pal_4_4', px + dx, pz + dz, 0.945, 0.982, 0.011, 0.002, segs=10)
    p = os.path.join(out_dir, 'oppressor2_pod_rockets.obj')
    write_obj(p, pos, nrm, tbm)
    written.append(p)
    report['oppressor2_pod_rockets.obj'] = {'total_triangles': sum(len(v) for v in tbm.values())}

    # 4. oppressor2_engine_a.obj: upgraded EMS supercharged turbine block
    eng_gltf = os.path.join(mods_dir, 'op2_engine_a.yft.gltf')
    if os.path.isfile(eng_gltf):
        vm, pos, nrm, tbm = {}, [], [], {}
        def eng_mat(pi, _m):
            if pi == 0:
                return 'pal_2_3'
            if pi == 2:
                return 'metal'
            if pi == 3:
                return 'trim'
            return 'armor'
        _append_gltf_part(vm, pos, nrm, tbm, eng_gltf, eng_mat,
                          lambda p, n: ((-p[0], -p[1] + 0.094111, p[2] + 0.022 + z_offset), (-n[0], -n[1], n[2])))
        p = os.path.join(out_dir, 'oppressor2_engine_a.obj')
        write_obj(p, pos, nrm, tbm)
        written.append(p)
        report['oppressor2_engine_a.obj'] = {'total_triangles': sum(len(v) for v in tbm.values())}

    return written, report


def verify_with_vise(obj_paths, vise_stream_prop_dir):
    if not vise_stream_prop_dir or not os.path.isdir(vise_stream_prop_dir):
        return None
    if vise_stream_prop_dir not in sys.path:
        sys.path.insert(0, vise_stream_prop_dir)
    import drawable_write  # type: ignore
    from mesh import obj_materials, read_obj  # type: ignore

    pal_uv = {
        'chassis': (0.9, 0.3),
        'armor': (0.1, 0.7),
        'metal': (0.3, 0.3),
        'trim': (0.7, 0.3),
        'glow': (0.3, 0.9),
        'glass': (0.1, 0.5),
    }
    for c in range(5):
        for r in range(5):
            pal_uv[f'pal_{c}_{r}'] = ((c + 0.5) / 5.0, (r + 0.5) / 5.0)
    stats = {}
    for p in obj_paths:
        mats = obj_materials(p)
        m = read_obj(p, pal_uv, only=set(mats))
        data, clusters, all_tris, all_refs = drawable_write.index_buffer(m)
        if clusters >= 2048 or all_refs > 65535 or all_tris > 65535:
            raise SystemExit(
                f'RAGE9 limit exceeded for {os.path.basename(p)}: clusters={clusters}, tris={all_tris}, refs={all_refs}'
            )
        lo, hi = m.bounds()
        stats[os.path.basename(p)] = {
            'materials': mats,
            'vertices': len(m.pos),
            'triangles': all_tris,
            'clusters': clusters,
            'index_refs': all_refs,
            'index_bytes': len(data),
            'bounds_min': [round(x, 4) for x in lo],
            'bounds_max': [round(x, 4) for x in hi],
        }
    return stats


def main():
    base_dir = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--gltf', default=os.path.join(base_dir, 'assets_gtav', 'exported', 'gltf', 'oppressor2.gltf'))
    ap.add_argument('--out-dir', default=os.path.join(base_dir, 'assets_gtav', 'prepared'))
    ap.add_argument('--z-offset', type=float, default=0.0, help='Optional vertical alignment offset in metres')
    ap.add_argument('--vise-stream-prop', default='', help='Optional path to VISE/scripts/stream-prop to validate RAGE9 limits')
    args = ap.parse_args()

    with open(args.gltf, 'r', encoding='utf-8') as f:
        gltf = json.load(f)
    bin_path = os.path.join(os.path.dirname(args.gltf), gltf['buffers'][0]['uri'])
    with open(bin_path, 'rb') as f:
        bin_data = f.read()

    lod_meshes = [
        (0, ''),
        (2, '_lod1'),
        (3, '_lod2'),
    ]
    part_stems = {
        'body': 'oppressor2_shell',
        'wing_l': 'oppressor2_wing_l',
        'wing_r': 'oppressor2_wing_r',
        'fins_l': 'oppressor2_fins_l',
        'fins_r': 'oppressor2_fins_r',
    }
    written = []
    summary = {'meshes': {}}
    part_cache = {}
    for mesh_idx, suffix in lod_meshes:
        if mesh_idx >= len(gltf['meshes']):
            continue
        parts, part_uv_tris = convert_mesh_parts(gltf, bin_data, mesh_idx, z_offset=args.z_offset)
        if suffix in ('', '_lod1'):
            part_cache[suffix] = (parts, part_uv_tris)
        for part, (pos, nrm, tris_by_mat) in parts.items():
            total = sum(len(v) for v in tris_by_mat.values())
            if total == 0:
                continue
            if mesh_idx == 3 and part != 'body':
                continue
            filename = f'{part_stems[part]}{suffix}.obj'
            out_path = os.path.join(args.out_dir, filename)
            write_obj(out_path, pos, nrm, tris_by_mat)
            written.append(out_path)
            summary['meshes'][filename] = {
                'part': part,
                'source_mesh': gltf['meshes'][mesh_idx]['name'],
                'unique_vertices': len(pos),
                'triangles_by_material': {k: len(v) for k, v in tris_by_mat.items()},
                'total_triangles': total,
            }

    # Build 6 custom livery shells + matching wing/blade livery parts (LOD0 + LOD1)
    liv_dir = os.path.join(base_dir, 'assets_gtav', 'exported', 'liveries')
    textures = {}
    for key, fname in (('dolla', 'dolla_dolla.png'), ('tartan', 'blue_tartan.png')):
        fpath = os.path.join(liv_dir, fname)
        if os.path.isfile(fpath):
            textures[key] = load_png_downsampled(fpath, step=4)

    part_eval_offsets = {
        'body': (0.0, 0.0, 0.0),
        'wing_l': (+WING_HINGE_X, 0.0, -WING_HINGE_Z),
        'wing_r': (-WING_HINGE_X, 0.0, -WING_HINGE_Z),
        'fins_l': (0.0, 0.0, 0.0),
        'fins_r': (0.0, 0.0, 0.0),
    }
    livery_ids = ('dolla', 'tartan', 'shark', 'splatter', 'camo', 'racing')
    for liv_id in livery_ids:
        for suffix, max_tris in (('', 12500), ('_lod1', 2400)):
            if suffix not in part_cache:
                continue
            cached_parts, cached_uvs = part_cache[suffix]
            lpos, lnrm, ltbm = build_livery_part(
                cached_parts['body'], cached_uvs['body'], liv_id, textures, max_tris=max_tris, max_edge=0.068
            )
            lfile = f'oppressor2_shell_liv_{liv_id}{suffix}.obj'
            lpath = os.path.join(args.out_dir, lfile)
            write_obj(lpath, lpos, lnrm, ltbm)
            written.append(lpath)
            summary['meshes'][lfile] = {
                'part': f'livery_{liv_id}',
                'unique_vertices': len(lpos),
                'total_triangles': sum(len(v) for v in ltbm.values()),
            }

            part_max_tris = 700 if suffix == '' else 220
            part_max_edge = 0.035 if suffix == '' else 0.06
            for pname in ('wing_l', 'wing_r', 'fins_l', 'fins_r'):
                if pname not in cached_parts or not cached_uvs.get(pname):
                    continue
                ppos, pnrm, ptbm = build_livery_part(
                    cached_parts[pname],
                    cached_uvs[pname],
                    liv_id,
                    textures,
                    max_tris=part_max_tris,
                    max_edge=part_max_edge,
                    eval_offset=part_eval_offsets[pname],
                )
                pfile = f'{part_stems[pname]}_liv_{liv_id}{suffix}.obj'
                ppath = os.path.join(args.out_dir, pfile)
                write_obj(ppath, ppos, pnrm, ptbm)
                written.append(ppath)
                summary['meshes'][pfile] = {
                    'part': f'{pname}_livery_{liv_id}',
                    'unique_vertices': len(ppos),
                    'total_triangles': sum(len(v) for v in ptbm.values()),
                }

    addon_written, addon_report = build_addon_objs(base_dir, args.out_dir, z_offset=args.z_offset)
    written.extend(addon_written)
    for k, v in addon_report.items():
        summary['meshes'][k] = v

    vise_stats = verify_with_vise(written, args.vise_stream_prop)
    if vise_stats is not None:
        summary['vise_rage9_check'] = vise_stats

    report_path = os.path.join(args.out_dir, 'mesh_report.json')
    with open(report_path, 'w', encoding='utf-8') as f:
        json.dump(summary, f, indent=2)
    print(json.dumps(summary, indent=2))


if __name__ == '__main__':
    main()
