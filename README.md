# Oppressor Mk II for GTA VI (VISE)

A full-featured **Oppressor Mk II** hoverbike mod for **Grand Theft Auto VI (build `1.0.2.1`)**, built on **[VISE](https://github.com/letilav0/VISE) (VI Script Extender)**.

> **Legal & Asset Notice:** This repository contains only original Luau scripts, build tools, tests, and procedurally generated UI sprites. **No copyrighted Rockstar Games binaries or proprietary system fonts** are included or redistributed. The mod works out of the box on GTA VI's built-in `pulsebike`; optional 3D Oppressor Mk II geometry (169 compiled archetypes: 25 glossy + 8 matte paint shells, 33 painted variants each of lower wings and upper aero blades, swappable nose weapon pods, and EMS engine block) plus sound effects can be compiled locally from your own legal copies of GTA V and GTA VI.

---

## Features

- **Instant Spawn, Conversion & MC Recall (`End` / `F6` / Menu)**
  - Press `End` to spawn an Oppressor Mk II and mount immediately (or `F6` to convert/revert the bike you are currently riding).
  - **MC Recall**: Trigger `Recall Oppressor (MC)` from the menu (`vise-menu` / ImGui) or `oppressor_mk2:recall` event to teleport your parked Oppressor Mk II cleanly beside you (or spawn a fresh one if none exists).
  - Automatically detects a standalone `oppressor2` add-on or the compiled **`oppressor2_shell`** + animated wing/fin drawables via `STREAMING::IS_MODEL_VALID`. Falls back seamlessly to `pulsebike` if no 3D add-on files are installed.
  - Hides the donor bike via `ENTITY::SET_ENTITY_ALPHA(..., 0, false)` while keeping the rider and attached 3D shell visible; cleanly restores physics, visibility, and alpha on revert (`F6`).
- **Hover, Flight, Wall-Hover & Parked Anti-Drift Physics (`X`)**
  - **HOVER** mode hugs terrain, ramps, and water surfaces (`WATER::GET_WATER_HEIGHT`) smoothly with slope-aligned pitch/roll on its low GTA Online-style hover cushion (~0.90 m origin / ~34 cm skid clearance, capped at **208.7 km/h**); asymmetric aerodynamic damping keeps straight flight gliding cleanly while shedding sideways drift. Holding throttle (`W` / `RT` / `R2`) + climb (`LShift` / `Left Stick Back`) lifts off into **FLIGHT** mode (capped at **175 km/h**) above **3.35 m AGL**, returning to ground hover at **2.55 m AGL** or below.
  - **Skyscraper Wall-Hover & Upside-Down Glitch**: Ride straight into a vertical building wall with throttle to climb/hover vertically along the facade (`WALL HOVER`). Sustain climb + forward thrust along the wall (~0.35 s) to roll smoothly upside down (`INVERTED`); hold gas (`W`/`RT`/`R2`) + stick forward to maintain inverted balance and climb/dive steeply, or release them (or press handbrake `Space`/`A`) to automatically roll back upright.
  - **Throttle-Gated Climb & Gentle Stick-Back Reverse**: Pulling back without throttle or handbrake tilts the nose subtly, flares the upper winglets partway outward, and drifts gently backward instead of climbing; holding handbrake (`Space`/`A`) strictly locks movement, brakes horizontally, and settles onto the hover cushion without ever ascending.
  - **Mid-Air Hover Sink**: Slowly descends (~1.05 m/s by default, adjustable `0.0–3.0 m/s` in the menu) when hovering idle at altitude until resting near terrain.
  - **Airbrake / Descend (`Space` / `A` / `Cross`)**: Smoothly brakes and descends to hover height; overrides boost while held.
  - **Straight-Line Yaw Stability**: Locks unintended donor bike wobble when cruising straight on gamepad `RT` / `LT`.
  - **Parked Anti-Drift Anchor & Freeze**: Dismounting keeps the Oppressor Mk II anchored in place and upright (`FREEZE_ENTITY_POSITION` once settled), automatically unfreezing the moment you enter or remount it.
- **Rocket Boost (`E` / `LS` / `L3`)**
  - Single-pulse 3D pitched jet boost raising the speed cap to ~**217 km/h (135 mph)** for **~1.15 s**, accompanied by rear nozzle lighting, camera AnimPostFX, subtle `CAMERA::SHAKE_GAMEPLAY_CAM` kick, and turbine audio.
  - Recharges when easing throttle below ~55% (or continuously with **Easy Boost Recharge** enabled).
- **GTA VI Lazer-Style Weapon & Items Wheel (`LB`/`L1` hold or `Tab` hold)**
  - Frosted-glass radial wheel with **`WEAPONS | ITEMS`** tabs (`RB` / `R1` / `E` to switch tabs), procedural metallic SDF icons, `0.30x` slow-motion, camera-look lock, and top-center quick-switch toast.
  - **`WEAPONS` tab**: Homing Missiles, Dumbfire Missiles, Explosive Cannon, Standard MG, and **`UNARMED`** (`⊘` with crimson accent glow). Automatically filters slots to match your selected Terrorbyte loadout.
  - **`ITEMS` tab**: Flares, Chaff, Reload All (missiles + countermeasures), and Toggle Hover/Flight.
  - Holding `LB` + pressing `D-Pad Right` cancels the wheel cleanly so `vise-menu` opens without conflict.
- **Weapons & Hostile-Only Lock-On**
  - **Homing Missiles (`HOMING`)**: Cycles `IDLE -> ACQUIRING -> LOCKED` out to **300 m** on hostile NPCs, police during an active wanted level, and vehicles occupied by hostile targets or other players (`5.0 s` lifetime, `1.0 s` alternating pod fire, `0.15 s` homing turn delay; ignores civilians, pedestrians in passive contexts, empty cars, and your own bike).
  - **Dumbfire Missiles (`MISSILES`)**: Manual stock GTA VI `1.0.2.1` P-996 Lazer rockets (`0x45EAE10D`, `1.0 s` alternating pod cadence) with a classic GTA Online-style white corner-bracket reticle `[ ]`.
  - **Explosive Cannon (`EXPLOSIVE MG`)**: Alternating twin-barrel `150 m` raycast explosive rounds (`0.25 s` cadence).
  - **Standard MG (`STANDARD MG`)**: Non-explosive alternating dual machine guns firing the stock GTA VI `1.0.2.1` scripted SM-69 gun (`0x3DB03763`, `0.06 s` cadence).
  - Suppresses standard rider drive-by firearms and GTA weapon wheel while mounted; reload all ammo with `R` / `D-Pad Left` (or toggle unlimited ammo in the menu).
- **Working Countermeasures (`G` or Wheel -> Items)**
  - **Flares**: Launches dual-side 3D falling flare projectiles with visible flare explosions, dynamic 3D lighting, screen-projected flare cores, and active homing-missile diversion.
  - **Chaff**: Releases an expanding 6-cluster spark & smoke cloud plus a 6-second **`CHAFF JAMMER ACTIVE`** HUD banner blocking missile lock-on.
  - **Colored Smoke Screen (`SMOKE`) & `NONE`**: 11 GTA Online smoke trail colors (`White`, `Black`, `Blue`, `Yellow`, `Purple`, `Orange`, `Green`, `Red`, `Pink`, `Brown`, and cycling `Patriot` R/W/B) using native `core` / `ped_parachute_smoke_trail` PTFX tinted live via `SET_PARTICLE_FX_LOOPED_COLOUR` & audio cue.
  - Holds 20 charges (`R` / `D-Pad Left` refills both missiles and countermeasures).
- **Full Terrorbyte Workshop: 3-Page Paint Menu, 75 GTA VI Paints, Colored Blades, Weapon Pods, Armor, EMS Engine & Headlights**
  - **75 Official GTA VI Vehicle Paints & Colored Blades/Wings**: Mapped across **Classic, Metallic, Matte, Metals, and Anodized** finishes (backed by **25 glossy** and **8 matte** compiled 3D body shells — **33 distinct finishes** — plus **132 painted** lower-wing and upper-blade variants so wings and blades match body paint or use a contrasting finish).
  - **3-Page `vise-menu` Workshop with Independent Paint Targeting**: Dedicated **`Oppressor Mk II`** main menu, **`Oppressor: Paint & Colors`** picker (choose target **`Body + Wings`**, **`Body Only`**, or **`Wings & Blades`**, match wings to body, or trigger **Randomize Color Combo**), and **`Oppressor: Workshop & Mods`** for weapons, countermeasures, armor, EMS engine, smoke, and headlights. Rapid paint swaps coalesce intermediate requests cleanly and reap late in-flight parts so parts never detach on the ground.
  - **Swappable 3D Nose Weapon Pods & EMS Supercharger**: Nose pod swaps dynamically (`oppressor2_pod_rockets` / `oppressor2_pod_cannon` / `oppressor2_pod_mg`) to match your Terrorbyte loadout; EMS Engine Upgrades (Stock to Level 4) scale acceleration `1.00x–1.20x` and mount the `oppressor2_engine_a` supercharger block.
  - **Armor Plating & Arena War Headlights**: Armor Upgrades (0–100%) reinforce chassis/engine health floor; Headlights cycle `Stock`, `Xenon`, and 12 Arena War colored beams (`Blue`, `Electric Blue`, `Mint Green`, `Lime Green`, `Yellow`, `Golden Shower`, `Orange`, `Red`, `Pony Pink`, `Hot Pink`, `Purple`, `Blacklight`).
  - **Full Native GTA VI PTFX Suite, Wing-Tuck Trick & Downwash FX**: Native GTA VI P-996 Lazer jet afterburner (`veh_core` / `veh_plane_afterburner`) on the lower nozzle driven smoothly by `throttle` & speed (off at `0 km/h` idle with subtle `veh_plane_exhaust_jet` heat-haze distortion, vibrant violet plume at thrust) plus amber `veh_plane_afterburner` + `veh_exhaust_nitrous` flare on the upper booster during rocket boost; native `weap_core` trails on active missiles (`proj_trail_missile`) & flares (`proj_trail_flare`); electric spark particles (`veh_damage_console_electric_sparks`) on Chaff clouds; `ped_parachute_smoke_trail` colored smoke; optional `Wing-Tuck 208.7 km/h` air-speed toggle; subtle idle hover bob; silent hover downwash dust/water spray FX over land and water; and empty-ammo SFX.
  - **Animated Upper Wings**: Lower landing skids (`wing_l` / `wing_r`) stay rigidly fixed like GTA Online; the 4 upper extendable blades (`fins_l` / `fins_r`, painted with the hull or independently colored) stay retracted while hugging the surface/hovering low (~0.90 m), flare partway when pulling stick back to reverse gently, and unfold cleanly once lifted above ~2.15 m AGL.
- **In-Game Workshop (`vise-menu`) & Compact / Full HUD (`O`)**
  - Open `Insert` / `F4` (or `LB + D-Pad Right` / `RB + D-Pad Left` on controller) -> `Extensions & Custom Menus` -> `Oppressor Mk II` / `Oppressor: Paint & Colors` / `Oppressor: Workshop & Mods` to switch between **Compact** (minimalist GTA VI bottom-right glass pill) and **Full** telemetry HUD styles, trigger **MC Recall**, pick paints & wing targets, swap weapons, countermeasures, smoke colors, headlights, armor, EMS engine tuning, wing-tuck air speed, hover sink, boost recharge, HUD units (`KM/H` / `MPH`), unlimited ammo, and shell attach offsets — all saved automatically via `vise.storage`.

---

## Requirements

- **Grand Theft Auto VI** (`1.0.2.1`) with a compatible launcher/runner
- **[VISE v0.9.0+](https://github.com/letilav0/VISE)** (compatible with `v0.7.1+`, `v0.9.0+` recommended)
  - `vise-luau.asi` (**required**)
  - `vise-menu.asi` (**recommended**, for the in-game customization menu)
  - `vise-vfs.asi` (**required only** if using the optional compiled 3D Oppressor Mk II shell/wings)
- **Python 3.10+** (optional — only needed to run asset builder scripts, static validation, or offline tests)
- **[OpenRAGE 0.2.0+](https://github.com/ragetools/openrage)** (optional — only needed to extract local 3D/audio assets from your own GTA V and GTA VI installations)

---

## Installation

### 1. Quick Install (Scripts + Weapon Wheel UI)

Works immediately using GTA VI's built-in `pulsebike` with zero external game files required.

Copy the Luau scripts and UI sprite pack into your game runner's `scripts/` folder:

```powershell
$dst = "C:\path\to\your\game-runner"

New-Item -ItemType Directory -Force -Path "$dst\scripts\lib", "$dst\scripts\oppressor_mk2_ui", "$dst\scripts\oppressor_mk2_sfx" | Out-Null
Copy-Item -Force ".\oppressor_mk2.luau" "$dst\scripts\oppressor_mk2.luau"
Copy-Item -Force ".\lib\*.luau" "$dst\scripts\lib\"
Copy-Item -Force ".\oppressor_mk2_ui\*.png" "$dst\scripts\oppressor_mk2_ui\"
```

#### Optional Local Assets (No GTA V Required)

1. **Weapon Wheel Font:** Generate/copy a condensed UI font (`oppressor_mk2_ui/wheel_font.ttf`, falls back cleanly to VISE's default font if omitted):
   ```powershell
   python tools/build_oppressor2_ui.py
   Copy-Item -Force ".\oppressor_mk2_ui\wheel_font.ttf" "$dst\scripts\oppressor_mk2_ui\"
   ```
2. **Countermeasure SFX (`cm_flare.wav`, `cm_chaff.wav`):** Synthesize clean 32 kHz mono PCM16 WAVs (standard library only, zero external dependencies):
   ```powershell
   python tools/build_oppressor2_cm_sfx.py
   Copy-Item -Force ".\oppressor_mk2_sfx\*.wav" "$dst\scripts\oppressor_mk2_sfx\"
   ```

---

### 2. Optional: Full 3D Oppressor Mk II Model (75 GTA VI Paints, Colored Blades & Weapon Pods)

To replace the visual donor bike with the actual 3D **Oppressor Mk II** shell, painted animated wings & upper blades, swappable nose weapon pods, and EMS engine block from your own local copies of **GTA V** and **GTA VI**:

1. **Export GTA V geometry (`oppressor2.yft` & modkit `.yft`s):**
   Using **OpenRAGE**, open your GTA V installation (`update/x64/dlcpacks/mpbattle/dlc.rpf`), locate `oppressor2.yft` plus modkit drawables (`op2_rockets.yft`, `op2_chain.yft`, `op2_mgun_a.yft`, `op2_mgun_b.yft`, `op2_engine_a.yft`), and export them to `assets_gtav/exported/gltf/` and `assets_gtav/exported/gltf_mods/`.

2. **Split & optimize meshes for RAGE9 (`stream-prop` limits):**
   ```powershell
   $env:VISE_DIR = "C:\path\to\VISE"
   python tools/prepare_oppressor2_mesh.py `
     --gltf assets_gtav/exported/gltf/oppressor2.gltf `
     --out-dir assets_gtav/prepared `
     --vise-stream-prop "$env:VISE_DIR\scripts\stream-prop"
   ```
   This produces `oppressor2_shell*.obj`, 4 animated wing/blade OBJs (`wing_l/r`, `fins_l/r` with painted `chassis` blades), 3 nose weapon pods (`pod_rockets`, `pod_cannon`, `pod_mg`), and `oppressor2_engine_a.obj`.

3. **Extract GTA VI donor files (`Prop_Am_Camera_Action_01a.#dr` & `am_electronics.#typ`):**
   Using **OpenRAGE** GUI or `openrage-cli`, extract these two donor resources from your GTA VI `levels.rpf` (`levels/americas/props/electronics/am_electronics` and `am_electronics_metadata`) into `assets_gtav/donor/` (or a temporary `<donor_dir>`).

4. **Compile all 169 `.zdr` drawables and `am_electronics.ztyp`:**
   ```powershell
   python -I tools/build_oppressor2_glossy.py `
     --vise-stream-prop "$env:VISE_DIR\scripts\stream-prop" `
     --donor-dr "assets_gtav\donor\Prop_Am_Camera_Action_01a.#dr" `
     --donor-typ "assets_gtav\donor\am_electronics.#typ" `
     --out mods/stream
   ```
   > Alternatively, for a quick single-color (black) shell build with automatic `openrage-cli` donor extraction, run `tools/build_oppressor2_zdr.ps1` with `-Gta6Dir`, `-ViseDir`, and `-OpenRageCli`.

5. **Install streamed assets & restart the game:**
   ```powershell
   New-Item -ItemType Directory -Force -Path "$dst\mods\stream\addon" | Out-Null
   Copy-Item -Force ".\mods\stream\addon\*.zdr" "$dst\mods\stream\addon\"
   Copy-Item -Force ".\mods\stream\am_electronics.ztyp" "$dst\mods\stream\am_electronics.ztyp"
   ```
   Restart GTA VI so `vise-vfs.asi` mounts the new RSC8 drawables and archetypes at boot.

---

### 3. Optional: Authentic GTA V Audio Pack

To add Oppressor Mk II turbine, hover, boost, RPG missile launch, and lock-on WAVs from your own GTA V installation:

1. Extract the WAVs from `oppressor2.awc` (`mpbattle/dlc.rpf`) into `assets_gtav/exported/audio/`.
2. Extract `spl_rpg_player.awc` (`WEAPONS_PLAYER.rpf`) and `vehicles.awc` (`RESIDENT.rpf`) WAVs into `assets_gtav/exported/audio_gtav_extra/`.
3. Normalize, resample to 32 kHz mono PCM16, and build crossfade loops + synthesized countermeasure SFX:
   ```powershell
   python tools/prepare_oppressor2_audio.py
   python tools/build_oppressor2_cm_sfx.py
   Copy-Item -Force ".\oppressor_mk2_sfx\*.wav" "$dst\scripts\oppressor_mk2_sfx\"
   ```

---

## Controls

| Keyboard / Mouse | Gamepad | Action |
| :--- | :--- | :--- |
| `End` | — | Spawn Oppressor Mk II and mount |
| `F6` | — | Convert current bike to Oppressor Mk II / revert |
| `X` | — | Toggle Flight / Hover mode (or use Wheel -> Items) |
| `W` / `S` | `RT` / `LT` | Forward thrust / reverse |
| `A` / `D` | `Left Stick X` | Yaw steering & bank in flight |
| `LShift` / `LCtrl` | `Left Stick Y` | Ascend / descend pitch |
| `Space` | `A` / `Cross` | Hold for airbrake & smooth descent to hover altitude |
| `E` | `LS` / `L3` click | Trigger rocket boost pulse |
| `Tab` (hold) | `LB` / `L1` (hold) | Open GTA VI Lazer-style Weapon & Items Wheel |
| `E` (in wheel) | `RB` / `R1` (in wheel) | Switch Wheel tab (`WEAPONS` <-> `ITEMS`) |
| `Tab` (short tap) | `RS` / `R3` click | Toggle Auto-Lock (`HOMING`) <-> Manual Crosshair (`MISSILES`) |
| `Q` | `X` / `Square` | Cycle next weapon in active Terrorbyte loadout |
| `LMB` / `RCtrl` | `RB` / `R1` | Fire active weapon (`HOMING`, `MISSILES`, `EXPLOSIVE MG`, `STANDARD MG`) |
| `G` | Wheel -> `ITEMS` | Deploy Flares / Chaff countermeasure |
| `R` | `D-Pad Left` | Reload missiles (20/20) & countermeasures (20/20) |
| `O` | — | Toggle Oppressor HUD |
| `Insert` / `F4` | `LB + D-Pad Right` or `RB + D-Pad Left` | Open `vise-menu` -> `Extensions & Custom Menus` -> `Oppressor Mk II` |

---

## Project Structure

```text
gta6-oppressor-mk2/
├── oppressor_mk2.luau              # Main VISE runtime script (physics, controls, weapons, MC Recall, menu)
├── lib/
│   ├── oppressor_mk2_sim.luau      # Pure-Luau simulation, targeting, loadout & wheel math (zero natives)
│   ├── oppressor_mk2_ptfx.luau     # Native GTA VI looped PTFX lifecycle (afterburner, haze, smoke, trails)
│   └── oppressor_mk2_hud.luau      # Pure `vise.ui.*` Compact/Full HUD, Lazer Weapon Wheel & reticle renderer
├── oppressor_mk2_ui/               # Pre-generated frosted-glass wheel frames, ring, vignette & 9 SDF icons
├── tests/
│   ├── oppressor_mk2.test.luau     # End-to-end offline fake-host tests (vise_test)
│   └── oppressor_mk2_sim.test.luau # Pure-Luau simulation unit tests
├── tools/
│   ├── build_oppressor2_ui.py      # Regenerates UI PNG sprites + copies optional local condensed font
│   ├── build_oppressor2_cm_sfx.py  # Synthesizes flare/chaff/smoke & empty-ammo WAV SFX (32 kHz PCM16)
│   ├── prepare_oppressor2_mesh.py   # Converts OpenRAGE glTF exports -> RAGE9-validated OBJ parts
│   ├── build_oppressor2_glossy.py  # Compiles 169 glossy/matte/wing/pod .zdr + am_electronics.ztyp
│   ├── build_oppressor2_zdr.ps1    # Single-shell PowerShell helper around OpenRAGE & stream_prop.py
│   ├── prepare_oppressor2_audio.py  # Processes extracted GTA V WAVs into crossfaded 32 kHz loops/SFX
│   └── package_release.ps1         # Validates, tests, scans paths/binaries & builds release zip under dist/
├── mods/
│   └── stream/README.txt           # Notes on optional VFS 3D streaming assets
├── .vscode/                        # Luau LSP & VISE task configuration (uses ${env:VISE_DIR})
├── AGENTS.md                       # Contributor & AI coding agent engineering guide
├── CREDITS.md                      # Framework, tooling, inspiration & IP acknowledgements
├── GEMINI.md                       # Imports @AGENTS.md
└── LICENSE                         # MIT License
```

---

## Validation & Offline Tests

Contributors and developers can validate strict Luau types, VISE native ABIs, and the full 55-test offline suite without launching GTA VI (requires local [VISE](https://github.com/letilav0/VISE)):

```powershell
$env:VISE_DIR = "C:\path\to\VISE"

# 1. Strict Luau type + VISE native ABI check (must report 0 errors, 0 warnings)
python "$env:VISE_DIR\scripts\validate-luau-scripts.py" --strict --check `
  oppressor_mk2.luau `
  lib\oppressor_mk2_sim.luau `
  lib\oppressor_mk2_ptfx.luau `
  lib\oppressor_mk2_hud.luau `
  tests\oppressor_mk2.test.luau `
  tests\oppressor_mk2_sim.test.luau

# 2. Full offline unit + fake-host integration suite (55 tests across 2 files)
python "$env:VISE_DIR\scripts\vise-manage.py" test --verbose .
```

See [AGENTS.md](AGENTS.md) for architecture details, GTA VI `1.0.2.1` native constraints, and contributor guidelines.

---

## Credits

See [CREDITS.md](CREDITS.md) for framework, tooling, community inspiration, and IP acknowledgements.

---

## License

Licensed under the [MIT License](LICENSE).

---

## Troubleshooting

- **Only `pulsebike` appears instead of the 3D Oppressor Mk II shell:** Verify `.zdr` files are in `<runner>\mods\stream\addon\`, `am_electronics.ztyp` is in `<runner>\mods\stream\`, `vise-vfs.asi` is loaded, and you restarted the game after copying `.zdr`/`.ztyp` files.
- **No sound effects:** Copy `oppressor_mk2_sfx/*.wav` into `<runner>\scripts\oppressor_mk2_sfx\` (at minimum run `tools/build_oppressor2_cm_sfx.py` for Flares/Chaff).
- **Menu not appearing:** Ensure `vise-menu.asi` is installed, press `Insert` / `F4` (or `LB + D-Pad Right`), and navigate to `Extensions & Custom Menus` -> `Oppressor Mk II`.
- **Health check against a live runner:** Run `python "$env:VISE_DIR\scripts\vise-manage.py" doctor --target "C:\path\to\your\game-runner"`.
