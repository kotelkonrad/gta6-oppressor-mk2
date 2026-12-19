# Oppressor Mk II Mod for GTA VI (`1.0.2.1` / VISE v0.9.0) — Contributor & Agent Guide

Canonical engineering instructions for human contributors and AI coding agents (**Codex**, **Gemini / Antigravity**, **Claude**, etc.) working on this repository.
(`GEMINI.md` imports `@AGENTS.md`; do not duplicate these rules into separate tool-specific files.)

---

## 1. Repository Architecture & File Map

- **`oppressor_mk2.luau`** — Main runtime VISE Luau script (`--!strict`): spawning (`End`), convert/revert (`F6`), **MC Recall**, hover/flight physics loop, parked anti-drift anchoring & freeze/unfreeze, rocket boost + camera shake, homing/dumbfire/explosive MG/standard MG weapons, flare/chaff/smoke decoys, Lazer-style `WEAPONS | ITEMS` radial wheel state, optional 3D shell + animated upper wing attachment (`fins_l`/`fins_r`), 2D/3D audio triggers, `vise.menu` Workshop integration, and `vise.storage` persistence.
- **`lib/oppressor_mk2_sim.luau`** — Pure-Luau simulation, math, targeting, weapon loadout (`ALL`, `MISSILES`, `EXPLOSIVE_CANNON`, `STANDARD_MG`), HUD/workshop presets, and wheel slot logic (**zero native calls**; safe at init, tick, UI, and headless unit tests).
- **`lib/oppressor_mk2_ptfx.luau`** — Native GTA VI looped PTFX manager (lower/upper afterburners, nitrous, idle jet heat-haze, silent dust/water downwash, colored parachute smoke trail, missile & flare trails, electric chaff sparks) + hot-reload handle persistence.
- **`lib/oppressor_mk2_hud.luau`** — Pure `vise.ui.*` DX12 renderer (**zero native calls**) for the GTA VI Compact/Full HUD panels, Lazer radial wheel, quick-switch toast, Chaff banner, free-aim & lock-on reticles, and projected CM cores.
- **`oppressor_mk2_ui/`** — Pre-generated frosted-glass weapon wheel frames, ring, vignette, and 9 procedural metallic SDF PNG icons. (`oppressor_mk2_ui/wheel_font.ttf` is gitignored — never commit proprietary OS fonts.)
- **`tests/oppressor_mk2_sim.test.luau`** — Pure-Luau unit tests (24 tests) covering hover spring/damping, boost recharge, air sink, homing lock-on/interception, Terrorbyte loadouts, paint targets, 3-page `vise-menu` JSON budgets, HUD styles, and wheel tabs/selection.
- **`tests/oppressor_mk2.test.luau`** — End-to-end offline fake-host tests (`vise_test`, 31 tests) covering spawn (`End`), MC Recall, `oppressor2` vs `pulsebike` fallback, shell/wing attach & detach, rapid paint-swap coalescing, targeted paint selection (`BOTH` / `BODY` / `WINGS`), stock GTA VI Lazer rocket (`0x45EAE10D`) & SM-69 (`0x3DB03763`) weapon firing, straight-line gamepad stability, dismount anchor/freeze & vehicle-entry unfreeze, wheel open/slow-mo/fire latches/`LB+DPAD_RIGHT` passthrough, native PTFX trails/smoke/flares/chaff VFX, boost camera shake, HUD style toggle, `vise-menu` sync/commands, `restore_all`, and `on_unload`.
- **`tools/build_oppressor2_ui.py`** — Regenerates the `oppressor_mk2_ui/*.png` sprite pack using only Python stdlib and optionally copies a local condensed font to `oppressor_mk2_ui/wheel_font.ttf`.
- **`tools/build_oppressor2_cm_sfx.py`** — Synthesizes 32 kHz mono PCM16 WAVs (`oppressor_mk2_sfx/cm_flare.wav`, `cm_chaff.wav`, `cm_smoke.wav`, `ammo_empty.wav`) with zero copyrighted dependencies.
- **`tools/prepare_oppressor2_mesh.py`** — Converts an OpenRAGE-exported GTA V `oppressor2.gltf` + modkit `.yft`s into RAGE9-validated Wavefront OBJs split into `body` (`oppressor2_shell*`), lower skids (`wing_l`/`wing_r`), upper extendable wings (`fins_l`/`fins_r`), 3 nose weapon pods, and EMS engine block.
- **`tools/build_oppressor2_glossy.py`** — Compiles 169 glossy/matte/wing/pod `.zdr` drawables into `mods/stream/addon/` plus all 169 archetypes in `mods/stream/am_electronics.ztyp`.
- **`tools/build_oppressor2_zdr.ps1`** — PowerShell helper around OpenRAGE donor extraction and single-shell `.zdr` + `.ztyp` building via VISE `stream_prop.py`.
- **`tools/prepare_oppressor2_audio.py`** — Normalizes/resamples/crossfade-loops locally extracted GTA V WAVs into `oppressor_mk2_sfx/*.wav`.
- **`CREDITS.md`** — Framework, tooling, community inspiration, and IP acknowledgements.
- **`mods/stream/README.txt`** — Notes on optional `vise-vfs.asi` 3D streaming files.
- **`.vscode/settings.json` & `.vscode/tasks.json`** — `luau-lsp` & VS Code task wiring referencing `${env:VISE_DIR}` and `${env:GAME_RUNNER_DIR}`.
- **Excluded via `.gitignore` (never commit):** `assets_gtav/`, `mods/textures/`, `mods/stream/**/*.zdr`, `mods/stream/**/*.ztyp`, `mods/stream/**/*.zft`, `oppressor_mk2_sfx/*.wav`, `oppressor_mk2_ui/*.ttf`, `*.dgtex`, `*.yft`, `*.ytd`, `*.awc`, `*.rpf`, `*.#dr`, `*.#typ`, `*.bin`.

---

## 2. Local Development Environment (Environment Variables)

Never hardcode user-specific absolute paths, personal drive paths, or game release names into code, docs, tests, or `.vscode/*`. Use standard environment variables instead:

- **`VISE_DIR`** *(required for validation, tests, `luau-lsp`, and `stream-prop`)* — root of your local [VISE](https://github.com/letilav0/VISE) checkout/SDK.
- **`GAME_RUNNER_DIR`** *(optional, for live deployment & `doctor`)* — root of your GTA VI runner installation containing `scripts/` and `mods/`.
- **`GTA6_DIR`** *(optional, for extracting donor `#dr`/`#typ` files)* — path to your local GTA VI `1.0.2.1` install.
- **`GTAV_DIR`** *(optional, for exporting `oppressor2` geometry & audio)* — path to your local GTA V install.
- **`OPENRAGE_CLI`** *(optional, used by `tools/build_oppressor2_zdr.ps1` if not on `PATH`)* — path to `openrage-cli.exe` / `openrage.exe`.

Example PowerShell session setup:

```powershell
$env:VISE_DIR        = "C:\path\to\VISE"
$env:GAME_RUNNER_DIR = "C:\path\to\game-runner"
```

`.vscode/settings.json` and `.vscode/tasks.json` read `${env:VISE_DIR}` and `${env:GAME_RUNNER_DIR}` automatically when VS Code launches from a shell or environment with these variables set.

---

## 3. Mandatory Verification Before Every Commit, PR, or Deploy

Always run BOTH offline checks cleanly after any edit (even doc/config/helper changes, and especially any `.luau` change):

```powershell
# 1. Strict Luau + VISE native ABI validator (must report 0 errors, 0 warnings)
python "$env:VISE_DIR\scripts\validate-luau-scripts.py" --strict --check `
  oppressor_mk2.luau `
  lib\oppressor_mk2_sim.luau `
  lib\oppressor_mk2_ptfx.luau `
  lib\oppressor_mk2_hud.luau `
  tests\oppressor_mk2.test.luau `
  tests\oppressor_mk2_sim.test.luau

# 2. Full offline unit + fake-host integration suite (55 passed, 0 failed across 2 files)
python "$env:VISE_DIR\scripts\vise-manage.py" test --verbose .
```

After deploying to `$env:GAME_RUNNER_DIR`:

```powershell
# 3. Live install health check (must report 0 error(s))
python "$env:VISE_DIR\scripts\vise-manage.py" doctor --target "$env:GAME_RUNNER_DIR"
```

**Testing standard:** Add or update coverage in `tests/oppressor_mk2_sim.test.luau` and/or `tests/oppressor_mk2.test.luau` whenever changing physics, controls, weapons, countermeasures, UI wheel state, or native interactions. Keep both `0 errors, 0 warnings` on strict check and all 55+ tests passing.

---

## 4. Verified GTA VI `1.0.2.1` & VISE Engineering Rules / Pitfalls

Never guess native names, hashes, or ABI signatures — always verify against `$env:VISE_DIR/profiles/natives.1.0.2.1.json` and `$env:VISE_DIR/docs/`.

1. **Luau runtime & UI thread boundaries:**
   - All `.luau` files use `--!strict` (`.luaurc` disables `os`, `coroutine`, `utf8`, `debug`, `print`).
   - Luau has **no `math.hypot`** — always use `math.sqrt(x * x + y * y)`.
   - Never invoke GTA natives inside `vise.ui.*` callbacks (DX12 render thread); compute/cache HUD and wheel state in `on_tick` and draw purely from cached snapshots in `vise.ui.*`.
   - Keep `lib/oppressor_mk2_sim.luau` 100% pure Luau (zero `vise.*` / GTA native calls).
2. **`SET_ENTITY_ROTATION` zeroes vehicle velocity:**
   - Always call `ENTITY::SET_ENTITY_ROTATION` (`false` trailing flag) **first** and `ENTITY::SET_ENTITY_VELOCITY` **second**, both during flight and inside `step_parked_oppressors`.
3. **Hidden donor bike vs visible shell/ped:**
   - Never call `ENTITY::SET_ENTITY_VISIBLE(veh, false)` on the donor bike; in GTA VI that recursively hides child attachments (the seated ped and `oppressor2_shell`).
   - Hide the donor bike with `ENTITY::SET_ENTITY_ALPHA("h,i32,b->", veh, 0, false)` and keep `ENTITY::SET_ENTITY_VISIBLE(..., true)` on bike, shell, wings, and ped. Only call `ENTITY::RESET_ENTITY_ALPHA` on explicit revert (`F6`), `restore_all`, or `on_unload`.
4. **Parked Oppressor stability & freeze/unfreeze lifecycle:**
   - `ENTITY::SET_ENTITY_COORDS_NO_OFFSET` takes **8 ABI cells** on `1.0.2.1`: `"h,v3,b,b,b,f32->"` (trailing `0.0`).
   - Do **not** restore gravity/alpha on dismount (`mount_grace_ticks == 0`). `step_parked_oppressors` must anchor `(x, y, yaw)` and level pitch/roll, pin horizontal drift, and call `ENTITY::FREEZE_ENTITY_POSITION(veh, true)` once settled.
   - GTA VI `1.0.2.1` has `PED::GET_VEHICLE_PED_IS_ENTERING("h,b->h")`; it does **not** have `GET_VEHICLE_PED_IS_TRYING_TO_ENTER`. Always unfreeze immediately when the player starts entering, remounts, reverts (`F6`), calls `restore_all`, or unloads (`on_unload`), and clear `converted_bikes = {}` + `active_bike = nil` in `restore_all()`.
5. **Animated wings & attachment performance:**
   - Lower landing skids (`oppressor2_wing_l` / `oppressor2_wing_r`) stay rigidly fixed (`roll = 0.0`); only the 4 upper extendable wings (`oppressor2_fins_l` / `oppressor2_fins_r`) expand/retract (`±0.14 m` wide in flight/boost vs `±0.18 m` retracted when parked/braking).
   - Skip `ATTACH_ENTITY_TO_ENTITY` calls for parts whose pose delta has not changed; redundant native attach calls waste frame budget and can exceed `vise_test`'s 64 KiB JSON reply cap.
6. **Weapon wheel, slow-motion & `vise-menu` interoperability:**
   - Never pass `0.0` to `MISC::SET_TIME_SCALE("f32->")` (`g_TimeScaleLocked` check). Clamp wheel slow-mo strictly within `[0.15, 1.0]` and restore `1.0` on wheel close, dismount, `F6` revert, `restore_all`, and `on_unload`.
   - Keep `"UNARMED"` out of `Sim.WEAPON_ORDER` and `ALLOWED_WEAPONS_MAP` so quick-cycling (`Q`/`X`) only cycles real weapons (`HOMING`, `MISSILES`, `EXPLOSIVE_MG`, `STANDARD_MG`).
   - Use per-button release latches (`wheel_block_rb`, `wheel_block_e`, `wheel_block_lmb`) after closing/selecting on the wheel instead of blind time delays so fresh `RB` presses right after wheel close still fire immediately.
   - Holding `LB` and pressing `D-Pad Right` must cancel the wheel cleanly without consuming `vise-menu`'s controller combo (`LB + D-Pad Right`).
   - `vise.ui.on_hud` continues rendering while `vise-menu.asi` owns `Insert`; expose settings cleanly via `vise.menu.sync` and `vise.menu.poll_cmd`.
   - Keep the 3-page `vise-menu` JSON payload (`oppressor_mk2`, `oppressor_mk2_paint`, `oppressor_mk2_workshop`) well under `vise-luau`'s `32 KiB` / `1024`-node limits (`< 24 KiB`, `< 700` nodes), and coalesce rapid paint/wing swaps so late in-flight attachments are reaped cleanly without leaving parts on the ground.
   - Dumbfire rockets fire stock GTA VI `1.0.2.1` P-996 Lazer rocket (`0x45EAE10D`) and Standard MG fires scripted SM-69 (`0x3DB03763`), while `HOMING` keeps steered guidance.
7. **Explosions, VFX & countermeasures:**
   - `FIRE::ADD_EXPLOSION` takes 7 cells with a **packed 16-byte `Vector3`** (`"v3,i32,f32,b,b,f32,b->"`). `eExplosionTag` values are renumbered compared to GTA V (`EXP_TAG_DIR_FLAME = 9`, `EXP_TAG_SMOKEGRENADE = 13`, `EXP_TAG_VEHICLE_BULLET = 19`, `EXP_TAG_FLARE = 37`, `EXP_TAG_ROCKET = 38`, `EXP_TAG_EXTINGUISHER_POWDER = 47`).
   - `damageScale` **must be `> 0.0` (e.g., `1.0`)** for visible `EXP_TAG_FLARE`, `EXP_TAG_SMOKEGRENADE`, and `EXP_TAG_EXTINGUISHER_POWDER` effects; `0.0` suppresses rendering. `GRAPHICS::_START_PARTICLE_FX_NON_LOOPED_*` are noop stubs in `1.0.2.1`.
8. **Spawning, hashing & `vise-vfs` streaming:**
   - `VEHICLE::GET_CLOSEST_VEHICLE` requires `flags = 71` (not `0`), with `mount_grace_ticks = 45` while `TASK_WARP_PED_INTO_VEHICLE` completes.
   - Model/archetype names use 64-bit `vise.mm3_64(...)` (`u64`); weapons, vehicle mods (`NITROUS_BOOST_BASIC`), and AnimPostFX (`CamPushInNeutral = 0x15B714F1`) use 32-bit `vise.joaat(...)` (`u32`).
   - Fake hosts return `u64` through `double` (precision truncates above `2^53`); use `model_hash_matches()` in tests rather than strict equality on raw `u64`.
   - Never ship `addon/*.ztyp`; `am_electronics.ztyp` must live at `mods/stream/am_electronics.ztyp` alongside `mods/stream/addon/*.zdr` (`map_types.add()`).
9. **Input & Audio:**
   - Spawn key is **`End`** (`"END"`) because `F7` conflicts with common First-Person toggles.
   - Controller throttle/steer/handbrake can be read via `VEHICLE::_TRY_GET_VEHICLE_CONTROL_INPUT_VALUE` (`"h,u64,buf->b"`, hashes `0xEA0151DC`, `0x74D5E091`, `0x281E61A5`).
   - GTA VI `1.0.2.1` has no `AUDIO::PLAY_SOUND_FRONTEND` or built-in lock-on banks; trigger local WAVs in `oppressor_mk2_sfx/` via `vise.audio.play` / `vise.audio.play_at`.
10. **Hot reload vs game restart:**
    - `oppressor_mk2.luau`, `lib/oppressor_mk2_sim.luau`, `oppressor_mk2_ui/*.png`, and `oppressor_mk2_sfx/*.wav` hot-reload with VISE Luau Watch (`enable_luau_watch=true`).
    - Changes to `mods/stream/**/*.zdr` or `mods/stream/am_electronics.ztyp` require a **full game restart** so `vise-vfs.asi` mounts the updated RSC8 archives.

---

## 5. Asset Rebuild & Deploy Snippets

### Regenerate Weapon Wheel UI Sprites & Countermeasure SFX

```powershell
python tools/build_oppressor2_ui.py
python tools/build_oppressor2_cm_sfx.py
```

### Rebuild 3D Glossy Shell + Animated Wing Drawables (`mods/stream/`)

```powershell
$donor = "$env:TEMP\oppressor_donor_gta6"
New-Item -ItemType Directory -Force -Path $donor | Out-Null

# Extract donor files from $env:GTA6_DIR using OpenRAGE CLI or GUI into $donor:
#   $donor\Prop_Am_Camera_Action_01a.#dr
#   $donor\am_electronics.#typ

python -I tools/build_oppressor2_glossy.py `
  --vise-stream-prop "$env:VISE_DIR\scripts\stream-prop" `
  --donor-dr "$donor\Prop_Am_Camera_Action_01a.#dr" `
  --donor-typ "$donor\am_electronics.#typ" `
  --out mods/stream

Remove-Item -Recurse -Force $donor
```

### Deploy Working Tree to Live Runner

```powershell
$dst = $env:GAME_RUNNER_DIR
New-Item -ItemType Directory -Force -Path "$dst\scripts\lib", "$dst\scripts\oppressor_mk2_ui", "$dst\scripts\oppressor_mk2_sfx" | Out-Null
Copy-Item -Force ".\oppressor_mk2.luau" "$dst\scripts\oppressor_mk2.luau"
Copy-Item -Force ".\lib\*.luau" "$dst\scripts\lib\"
Copy-Item -Force ".\oppressor_mk2_ui\*.png" "$dst\scripts\oppressor_mk2_ui\"
# Optional if font / SFX / 3D assets exist locally:
# Copy-Item -Force ".\oppressor_mk2_ui\wheel_font.ttf" "$dst\scripts\oppressor_mk2_ui\wheel_font.ttf"
# Copy-Item -Force ".\oppressor_mk2_sfx\*.wav" "$dst\scripts\oppressor_mk2_sfx\"
# Copy-Item -Force ".\mods\stream\addon\*.zdr" "$dst\mods\stream\addon\"
# Copy-Item -Force ".\mods\stream\am_electronics.ztyp" "$dst\mods\stream\am_electronics.ztyp"
```

---

## 6. Public Repository Hygiene Rules

- Write all code, comments, documentation, and test descriptions in **English**.
- **Never commit** personal usernames, local machine paths, copyrighted Rockstar Games assets (`.yft`, `.ytd`, `.awc`, `.rpf`, `.#dr`, `.#typ`, `.zdr`, `.ztyp`, `.zft`, `.ztd`, extracted `.wav` files, `assets_gtav/`), or OS system fonts (`.ttf`, `.otf`).
- Before opening a PR or pushing, confirm:
  1. `validate-luau-scripts.py --strict --check` exits with `0 errors, 0 warnings`.
  2. `vise-manage.py test --verbose .` passes all tests.
  3. No personal paths or non-English strings exist in tracked files.
