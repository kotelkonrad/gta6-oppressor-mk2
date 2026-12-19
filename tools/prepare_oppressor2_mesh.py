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
import json
import math
import os
import struct
import sys


WING_HINGE_X = 0.085
WING_HINGE_Z = -0.255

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


def convert_mesh_parts(gltf, bin_data, mesh_idx, z_offset=0.0):
    mesh_def = gltf['meshes'][mesh_idx]
    raw_tris = []  # (pa, pb, pc, na, nb, nc, mat_name, ja, jb, jc)

    for prim in mesh_def.get('primitives', []):
        attrs = prim['attributes']
        pos_list = read_accessor(gltf, bin_data, attrs['POSITION'])
        nrm_list = read_accessor(gltf, bin_data, attrs['NORMAL']) if 'NORMAL' in attrs else None
        jts_list = read_accessor(gltf, bin_data, attrs['JOINTS_0']) if 'JOINTS_0' in attrs else None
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
            raw_tris.append((pa, pb, pc, na, nb, nc, mat_name, ja, jb, jc))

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

    return out_parts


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
    for mesh_idx, suffix in lod_meshes:
        if mesh_idx >= len(gltf['meshes']):
            continue
        parts = convert_mesh_parts(gltf, bin_data, mesh_idx, z_offset=args.z_offset)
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
