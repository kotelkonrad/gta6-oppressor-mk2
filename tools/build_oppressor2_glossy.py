"""Compiles all Oppressor Mk II `.zdr` models + `am_electronics.ztyp` from prepared
Wavefront OBJ files with a **GLOSSY** (or **MATTE**) GTA Online-style finish:

- 25 glossy + 8 matte body paint variants + 6 livery shells.
- 4 animated attachment parts (`oppressor2_wing_l`, `oppressor2_wing_r`,
  `oppressor2_fins_l`, `oppressor2_fins_r`), each compiled across all 33 glossy
  & matte paint variants so lower wings and upper blades can match or mix colors.
- 4 static addon parts (homing missile pods, explosive cannon, twin MG, EMS engine).
- Shares ONLY `DIFFUSE_TEX` from donor shader 3's 5x5 colour chart into the
  donor's body shader (`shader 0`), keeping shader 0's original **GLOSSY**
  specular & reflection properties (or matte specular for matte finishes).
- Places the `glass` material on the donor's reflective lens glass shader
  (`shader 1`), falling back cleanly to `shader 0` if a custom donor lacks shader 1.
"""
import argparse
import os
import struct
import sys


DEFAULT_DR_FLAGS = (0x00005DAB, 0x00011D71)
DEFAULT_TYP_FLAGS = (0x000B0000, 0x00000003)
DEFAULT_MODEL = 'prop_am_camera_action_01a'
PALETTE_SHADER = 3
GLASS_SHADER = 1
PALETTE_SIDE = 5

BASE_SWATCHES = {
    'armor': (4, 1),    # near black (seat & dark fairings like GTA V)
    'trim': (0, 3),     # dark charcoal (turbine housing)
    'metal': (0, 2),    # dark slate/gunmetal hardware
    'glow': (3, 0),     # deep rust / burnt orange-copper nozzle cone
}

PAINT_VARIANTS = [
    # 25 Glossy paint shells covering the entire 5x5 donor palette chart
    ('oppressor2_shell', (4, 1)),          # Obsidian Black
    ('oppressor2_shell_white', (2, 4)),    # Pure White
    ('oppressor2_shell_silver', (0, 0)),   # Light Metallic Silver
    ('oppressor2_shell_red', (4, 4)),      # Bright Red
    ('oppressor2_shell_darkred', (4, 3)),  # Dark Red
    ('oppressor2_shell_blue', (3, 2)),     # Racing Blue
    ('oppressor2_shell_cyan', (3, 4)),     # Sky Cyan
    ('oppressor2_shell_purple', (3, 3)),   # Deep Plum Purple
    ('oppressor2_shell_pink', (4, 2)),     # Hot / Dusty Pink
    ('oppressor2_shell_green', (2, 2)),    # Lime Green
    ('oppressor2_shell_gold', (2, 3)),     # Gold
    ('oppressor2_shell_yellow', (0, 4)),   # Racing Yellow
    ('oppressor2_shell_amber', (1, 4)),    # Amber Orange
    ('oppressor2_shell_teal', (4, 0)),     # Teal
    ('oppressor2_shell_nearwhite', (0, 1)),
    ('oppressor2_shell_midgrey', (1, 1)),
    ('oppressor2_shell_charcoal', (0, 3)),
    ('oppressor2_shell_slate', (3, 1)),
    ('oppressor2_shell_darkslate', (0, 2)),
    ('oppressor2_shell_bluegrey', (1, 2)),
    ('oppressor2_shell_darkgreen', (1, 3)),
    ('oppressor2_shell_forestgreen', (2, 1)),
    ('oppressor2_shell_olive', (1, 0)),
    ('oppressor2_shell_brown', (2, 0)),
    ('oppressor2_shell_rust', (3, 0)),
]

MATTE_VARIANTS = [
    ('oppressor2_shell_matte_black', (4, 1)),
    ('oppressor2_shell_matte_grey', (0, 3)),
    ('oppressor2_shell_matte_white', (2, 4)),
    ('oppressor2_shell_matte_red', (4, 4)),
    ('oppressor2_shell_matte_blue', (3, 2)),
    ('oppressor2_shell_matte_green', (1, 3)),
    ('oppressor2_shell_matte_olive', (1, 0)),
    ('oppressor2_shell_matte_purple', (3, 3)),
]

LIVERY_VARIANTS = [
    ('oppressor2_shell_liv_dolla', 'dolla'),
    ('oppressor2_shell_liv_tartan', 'tartan'),
    ('oppressor2_shell_liv_shark', 'shark'),
    ('oppressor2_shell_liv_splatter', 'splatter'),
    ('oppressor2_shell_liv_camo', 'camo'),
    ('oppressor2_shell_liv_racing', 'racing'),
]

ANIMATED_PARTS = [
    ('oppressor2_wing_l', ['oppressor2_wing_l.obj', 'oppressor2_wing_l_lod1.obj']),
    ('oppressor2_wing_r', ['oppressor2_wing_r.obj', 'oppressor2_wing_r_lod1.obj']),
    ('oppressor2_fins_l', ['oppressor2_fins_l.obj', 'oppressor2_fins_l_lod1.obj']),
    ('oppressor2_fins_r', ['oppressor2_fins_r.obj', 'oppressor2_fins_r_lod1.obj']),
]

STATIC_ADDON_PARTS = [
    ('oppressor2_pod_rockets', ['oppressor2_pod_rockets.obj']),
    ('oppressor2_pod_cannon', ['oppressor2_pod_cannon.obj']),
    ('oppressor2_pod_mg', ['oppressor2_pod_mg.obj']),
    ('oppressor2_engine_a', ['oppressor2_engine_a.obj']),
]


def find_body_shader(dr):
    names = dr.shader_names
    if len(names) <= PALETTE_SHADER:
        raise SystemExit(f'donor has no palette shader {PALETTE_SHADER}')
    for model in dr.lods[0] or []:
        for sh in model.shaders:
            if sh != PALETTE_SHADER and sh < len(names) and names[sh] == names[PALETTE_SHADER]:
                return sh
    raise SystemExit('no donor body shader matches palette shader')


def write_bytes(path, data, label):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'wb') as f:
        f.write(data)
    print(f'{path}: {label}')


def compile_glossy_zdr(donor_bytes, body_shader, has_glass_shader, obj_paths, chassis_swatch, drawable_write, read_obj, obj_materials, finish='glossy'):
    swatches = dict(BASE_SWATCHES)
    swatches['chassis'] = chassis_swatch
    for c in range(PALETTE_SIDE):
        for r in range(PALETTE_SIDE):
            swatches[f'pal_{c}_{r}'] = (c, r)
    pal_uv = {
        k: ((c + 0.5) / PALETTE_SIDE, (r + 0.5) / PALETTE_SIDE)
        for k, (c, r) in swatches.items()
    }
    if not has_glass_shader:
        pal_uv['glass'] = (0.5 / PALETTE_SIDE, 2.5 / PALETTE_SIDE)

    def build_lod_parts(path):
        mats = set(obj_materials(path))
        parts = []
        body_mats = mats & set(pal_uv.keys())
        if body_mats:
            m_body = read_obj(path, pal_uv, only=body_mats)
            if m_body.tris:
                parts.append((body_shader, m_body))
        if has_glass_shader and 'glass' in mats:
            m_glass = read_obj(path, {}, only={'glass'})
            if m_glass.tris:
                parts.append((GLASS_SHADER, m_glass))
        return parts

    meshes = [build_lod_parts(p) for p in obj_paths]
    dist = [15.0, 40.0, 90.0, 9998.0]
    out = drawable_write.transplant(donor_bytes, DEFAULT_DR_FLAGS[0], DEFAULT_DR_FLAGS[1], meshes, body_shader, dist)
    if finish == 'matte':
        return drawable_write.share_textures(out, PALETTE_SHADER, body_shader, [drawable_write.DIFFUSE_TEX, drawable_write.SPECULAR_TEX])
    # Share ONLY DIFFUSE_TEX so the body shader keeps its original GLOSSY specular!
    return drawable_write.share_textures(out, PALETTE_SHADER, body_shader, [drawable_write.DIFFUSE_TEX])


def add_archetypes(donor_typ: bytes, donor_model: str, new_models: list[str], map_types) -> bytes:
    """Adds all new model archetypes into `am_electronics.ztyp` in one clean block growth."""
    m = map_types.Meta(donor_typ)
    arr, ptrs = map_types._archetypes(m)
    p = map_types._find(m, ptrs, donor_model)
    if p is None:
        raise SystemExit(f'{donor_model} is not among the {len(ptrs)} archetypes')
    for name in new_models:
        if map_types._find(m, ptrs, name) is not None:
            raise SystemExit(f'{name} is already among the archetypes')
    if len(ptrs) + len(new_models) > 0xFFFF:
        raise SystemExit('archetype count exceeds 16-bit limit')

    item_block = p & map_types.BLOCK_MASK
    list_block = m.u64(arr) & map_types.BLOCK_MASK
    if item_block == list_block:
        raise SystemExit('archetypes and their pointer list share a block')
    size = m.structs[m.blocks[item_block - 1][0]][0]
    item_at = m.where(p, size)
    if (item_at - m.blocks[item_block - 1][2]) % size:
        raise ValueError('donor archetype is not on a Meta record boundary')

    template = bytes(m.s[item_at:item_at + size])
    first_off = map_types._grow_block(m, item_block, size, template * len(new_models))
    new_ptrs = []
    for i, name in enumerate(new_models):
        new_p = item_block | ((first_off + i * size) << 20)
        map_types._rename(m, m.where(new_p), donor_model, name)
        new_ptrs.append(new_p)

    all_ptrs = ptrs + new_ptrs
    list_off = map_types._grow_block(m, list_block, 8, struct.pack(f'<{len(all_ptrs)}Q', *all_ptrs))
    struct.pack_into('<Q', m.s, arr, list_block | (list_off << 20))
    struct.pack_into('<HH', m.s, arr + 8, len(all_ptrs), len(all_ptrs))

    raw_sys = bytes(m.s)
    # Round-trip verify every original + newly added archetype resolves cleanly
    check = map_types.Meta(raw_sys)
    _, check_ptrs = map_types._archetypes(check)
    assert len(check_ptrs) == len(ptrs) + len(new_models)
    for expected in [donor_model] + list(new_models):
        if map_types._find(check, check_ptrs, expected) is None:
            raise SystemExit(f'round-trip verification failed for archetype {expected}')
    return map_types.resource(raw_sys, DEFAULT_TYP_FLAGS[0], DEFAULT_TYP_FLAGS[1])


def main():
    base_dir = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--vise-stream-prop', required=True, help='Path to VISE/scripts/stream-prop')
    ap.add_argument('--donor-dr', required=True)
    ap.add_argument('--donor-typ', required=True)
    ap.add_argument('--out', default=os.path.join(base_dir, 'mods', 'stream'))
    args = ap.parse_args()

    sys.path.insert(0, os.path.abspath(args.vise_stream_prop))
    import drawable_write  # type: ignore
    import map_types  # type: ignore
    import rsc8  # type: ignore
    import zdr  # type: ignore
    from mesh import obj_materials, read_obj  # type: ignore

    donor_bytes = open(args.donor_dr, 'rb').read()
    res = zdr.Resource(donor_bytes, DEFAULT_DR_FLAGS[0] & rsc8.SYSTEM_SIZE_MASK)
    dr = zdr.Drawable(res)
    body_shader = find_body_shader(dr)
    has_glass_shader = any(sh == GLASS_SHADER for m in (dr.lods[0] or []) for sh in m.shaders)

    prep_dir = os.path.join(base_dir, 'assets_gtav', 'prepared')
    body_objs = [
        os.path.join(prep_dir, 'oppressor2_shell.obj'),
        os.path.join(prep_dir, 'oppressor2_shell_lod1.obj'),
        os.path.join(prep_dir, 'oppressor2_shell_lod2.obj'),
    ]
    body_objs = [p for p in body_objs if os.path.isfile(p)]
    if not body_objs:
        raise SystemExit(f'no body OBJs found under {prep_dir}')

    all_models = []
    for model_name, swatch in PAINT_VARIANTS:
        zdr_bytes = compile_glossy_zdr(
            donor_bytes, body_shader, has_glass_shader, body_objs, swatch,
            drawable_write, read_obj, obj_materials, finish='glossy',
        )
        zdr_path = os.path.join(args.out, 'addon', model_name + '.zdr')
        write_bytes(zdr_path, zdr_bytes, f'GLOSSY paint={swatch} ({len(zdr_bytes)} bytes)')
        all_models.append(model_name)

    for model_name, swatch in MATTE_VARIANTS:
        zdr_bytes = compile_glossy_zdr(
            donor_bytes, body_shader, has_glass_shader, body_objs, swatch,
            drawable_write, read_obj, obj_materials, finish='matte',
        )
        zdr_path = os.path.join(args.out, 'addon', model_name + '.zdr')
        write_bytes(zdr_path, zdr_bytes, f'MATTE paint={swatch} ({len(zdr_bytes)} bytes)')
        all_models.append(model_name)

    lod2_obj = os.path.join(prep_dir, 'oppressor2_shell_lod2.obj')
    for model_name, liv_id in LIVERY_VARIANTS:
        liv_objs = [
            os.path.join(prep_dir, f'oppressor2_shell_liv_{liv_id}.obj'),
            os.path.join(prep_dir, f'oppressor2_shell_liv_{liv_id}_lod1.obj'),
            lod2_obj,
        ]
        liv_objs = [p for p in liv_objs if os.path.isfile(p)]
        if not liv_objs:
            raise SystemExit(f'missing livery OBJs for {model_name}')
        zdr_bytes = compile_glossy_zdr(
            donor_bytes, body_shader, has_glass_shader, liv_objs, (4, 1),
            drawable_write, read_obj, obj_materials, finish='glossy',
        )
        zdr_path = os.path.join(args.out, 'addon', model_name + '.zdr')
        write_bytes(zdr_path, zdr_bytes, f'GLOSSY livery={liv_id} ({len(zdr_bytes)} bytes)')
        all_models.append(model_name)

    for part_name, rel_objs in ANIMATED_PARTS:
        part_objs = [os.path.join(prep_dir, r) for r in rel_objs if os.path.isfile(os.path.join(prep_dir, r))]
        if not part_objs:
            raise SystemExit(f'missing OBJs for animated part {part_name}')
        for shell_name, swatch in PAINT_VARIANTS:
            suffix = shell_name.removeprefix('oppressor2_shell')
            variant_name = part_name + suffix
            zdr_bytes = compile_glossy_zdr(
                donor_bytes, body_shader, has_glass_shader, part_objs, swatch,
                drawable_write, read_obj, obj_materials, finish='glossy',
            )
            zdr_path = os.path.join(args.out, 'addon', variant_name + '.zdr')
            write_bytes(zdr_path, zdr_bytes, f'GLOSSY animated part paint={swatch} ({len(zdr_bytes)} bytes)')
            all_models.append(variant_name)
        for shell_name, swatch in MATTE_VARIANTS:
            suffix = shell_name.removeprefix('oppressor2_shell')
            variant_name = part_name + suffix
            zdr_bytes = compile_glossy_zdr(
                donor_bytes, body_shader, has_glass_shader, part_objs, swatch,
                drawable_write, read_obj, obj_materials, finish='matte',
            )
            zdr_path = os.path.join(args.out, 'addon', variant_name + '.zdr')
            write_bytes(zdr_path, zdr_bytes, f'MATTE animated part paint={swatch} ({len(zdr_bytes)} bytes)')
            all_models.append(variant_name)
        for _liv_shell, liv_id in LIVERY_VARIANTS:
            variant_name = f'{part_name}_liv_{liv_id}'
            liv_part_objs = [
                os.path.join(prep_dir, f'{part_name}_liv_{liv_id}.obj'),
                os.path.join(prep_dir, f'{part_name}_liv_{liv_id}_lod1.obj'),
            ]
            liv_part_objs = [p for p in liv_part_objs if os.path.isfile(p)]
            if not liv_part_objs:
                raise SystemExit(f'missing livery OBJs for {variant_name}')
            zdr_bytes = compile_glossy_zdr(
                donor_bytes, body_shader, has_glass_shader, liv_part_objs, (4, 1),
                drawable_write, read_obj, obj_materials, finish='glossy',
            )
            zdr_path = os.path.join(args.out, 'addon', variant_name + '.zdr')
            write_bytes(zdr_path, zdr_bytes, f'GLOSSY animated part livery={liv_id} ({len(zdr_bytes)} bytes)')
            all_models.append(variant_name)

    for part_name, rel_objs in STATIC_ADDON_PARTS:
        part_objs = [os.path.join(prep_dir, r) for r in rel_objs if os.path.isfile(os.path.join(prep_dir, r))]
        if not part_objs:
            raise SystemExit(f'missing OBJs for addon part {part_name}')
        zdr_bytes = compile_glossy_zdr(
            donor_bytes, body_shader, has_glass_shader, part_objs, (4, 1),
            drawable_write, read_obj, obj_materials, finish='glossy',
        )
        zdr_path = os.path.join(args.out, 'addon', part_name + '.zdr')
        write_bytes(zdr_path, zdr_bytes, f'GLOSSY addon part ({len(zdr_bytes)} bytes)')
        all_models.append(part_name)

    donor_typ = open(args.donor_typ, 'rb').read()
    typ_res = add_archetypes(donor_typ, DEFAULT_MODEL, all_models, map_types)
    ztyp_path = os.path.join(args.out, 'am_electronics.ztyp')
    write_bytes(ztyp_path, typ_res, f'{len(all_models)} oppressor archetypes verified in am_electronics.ztyp')


if __name__ == '__main__':
    main()
