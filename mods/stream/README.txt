Oppressor Mk II — 3D Streaming Directory (`vise-vfs.asi`)
========================================================

This folder is optional. `oppressor_mk2.luau` works out of the box on GTA VI's
built-in `pulsebike` with full hover/flight physics, rocket boost, homing and
dumbfire missiles, explosive/standard MG, Lazer-style weapon wheel, and working
flares & chaff countermeasures.

Optional 3D Oppressor Mk II Shell & Animated Upper Wings
--------------------------------------------------------
To compile the local 3D Oppressor Mk II shell (169 compiled archetypes: 33 glossy
and matte paint shells, 132 painted wing/blade variants, 3 nose weapon pods, and
1 EMS supercharger block) from your own legal copies of GTA V and GTA VI, see the
step-by-step instructions in `README.md` (`tools/prepare_oppressor2_mesh.py` +
`tools/build_oppressor2_glossy.py`). That generates:
- `mods/stream/addon/oppressor2_shell*.zdr` (25 glossy + 8 matte paint variants)
- `mods/stream/addon/oppressor2_{wing,fins}_{l,r}*.zdr` (132 painted wing/blade variants)
- `mods/stream/addon/oppressor2_pod_{rockets,cannon,mg}.zdr` & `oppressor2_engine_a.zdr`
- `mods/stream/am_electronics.ztyp` (archetype definitions matching the donor type)

Standalone Vehicle Add-on Support (`oppressor2`)
------------------------------------------------
If you also supply a full RAGE9-converted standalone vehicle archive (`oppressor2.zft`,
`oppressor2.ztd`, optional `oppressor2_hi.zft`) in `mods/stream/`, `oppressor_mk2.luau`
detects `oppressor2` via `STREAMING::IS_MODEL_VALID` automatically before falling back
to `oppressor2_shell` or `pulsebike`.

Note: This repository does not include copyrighted Rockstar Games 3D assets.
`.txt` and `.md` files inside `mods/stream/` are safely ignored by `vise-vfs.asi`.
