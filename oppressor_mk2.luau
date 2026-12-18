--!strict
-- Oppressor Mk II (GTA V -> GTA VI VISE Mod)
-- Hot-reloadable Luau mod implementing hover/flight physics, rocket boost,
-- homing & dumbfire missiles, explosive MG, flare/chaff countermeasures,
-- HUD reticle/telemetry, and automatic `oppressor2` VFS add-on detection.
--
-- Controls:
--   End          : Spawn Oppressor Mk II (uses `oppressor2` if streamed, else `pulsebike`)
--   F6           : Convert / Revert currently ridden motorcycle as Oppressor Mk II
--   X            : Toggle Flight / Hover mode (while riding)
--   W / S / A / D: Flight forward/reverse thrust & yaw steering
--   LShift / LCtrl: Climb Up / Dive Down (or Left Stick Back/Forward on gamepad)
--   Space / pad A: Brake & descend to hover height
--   E / LS click : Rocket Boost
--   Q / pad X    : Cycle Weapon within active Terrorbyte loadout
--   LB / L1 hold : Open GTA VI Weapon & Items Wheel (Right Stick / mouse select; RB/E = WEAPONS|ITEMS)
--   Tab / RS(R3) : Tap: Toggle Auto-Lock <-> Crosshair | Hold Tab: Weapon Wheel
--   LMB / RCtrl / RB (R1): Fire active weapon
--   G / D-Right  : Deploy Countermeasures (Flares / Chaff)
--   R / D-Left   : Reload missile magazine (20/20)
--   O            : Toggle Oppressor HUD
--
-- Cross-script Event Bus contract:
--   Listens to "oppressor_mk2:spawn"
--   Listens to "oppressor_mk2:toggle_convert"
--   Listens to "oppressor_mk2:toggle_flight"
--   Listens to "oppressor_mk2:toggle_aim"
--   Listens to "oppressor_mk2:cycle_loadout"
--   Listens to "oppressor_mk2:cycle_paint"
--   Listens to "oppressor_mk2:fire"
--   Listens to "oppressor_mk2:countermeasure"
--   Listens to "oppressor_mk2:reload"
--   Listens to "vise.mods.restore_all"
--   Emits      "oppressor_mk2:state" / "oppressor_mk2:action"

local Sim = require("oppressor_mk2_sim")

local ADDON_MODEL = "oppressor2"
local SHELL_MODEL = "oppressor2_shell"
local PART_MODELS: { [string]: string } = {
    wing_l = "oppressor2_wing_l",
    wing_r = "oppressor2_wing_r",
    fins_l = "oppressor2_fins_l",
    fins_r = "oppressor2_fins_r",
    weapon_pod = "oppressor2_pod_rockets",
    engine_mod = "oppressor2_engine_a",
}
local PART_ORDER: { string } = {
    "wing_l",
    "wing_r",
    "fins_l",
    "fins_r",
    "weapon_pod",
    "engine_mod",
}
local PTFX_CONST = {
    ASSET_VEH_CORE = 0x8D7EEA35,   -- joaat("veh_core"), verified persistent in GTA VI 1.0.2.1 ptfxassetinfo
    ASSET_CORE = 0xC27BFEA1,       -- joaat("core"), verified in GTA VI 1.0.2.1 fxlists
    FX_AFTERBURNER = 0xF9CAF3EA,   -- joaat("veh_plane_afterburner"), P-996 Lazer jet afterburner
    FX_NITROUS = 0xFBD74AF1,       -- joaat("veh_exhaust_nitrous"), boost nitrous flare
    FX_DOWNWASH_DUST = 0xD296C62A, -- joaat("veh_grd_disturb_dust_plane_jet"), silent hover dust PTFX
    FX_DOWNWASH_WATER = 0x29CD0159,-- joaat("veh_grd_disturb_water_plane_jet"), silent hover water PTFX
    EVO_THROTTLE = 0xEA0151DC,     -- joaat("throttle"), verified evolution on veh_plane_afterburner
}
local SHELL_ATTACH_SIG = "h,h,i32,v3,v3,b,b,b,b,i32->"
local ROT_ORDER_ZYX = 2
local WEAPON_MINIGUN_HASH = 0x42BF8A85
local EXP_TAG_SMOKEGRENADE = 13
local EXP_TAG_VEHICLE_BULLET = 19
local EXP_TAG_FLARE = 37
local EXP_TAG_ROCKET = 38
local POSTFX_BOOST_PUSH = 0x15B714F1 -- joaat("CamPushInNeutral"), binary-verified 1.0.2.1 AnimPostFX
local ZERO_U64 = "0x0000000000000000"
local CTRL_STEERING_KEY = 0x74D5E091
local CTRL_THROTTLE_KEY = 0xEA0151DC
local CTRL_HANDBRAKE_KEY = 0x281E61A5
local INPUT_VEH_HORN = 0x63A0D258 -- VISE ui_kit_game.luau, PAD action hash
local INPUT_WHEEL_MENU = 0xAC4BD4F1
local INPUT_ATTACK = 0x07CE1E61
local INPUT_AIM = 0xF84FA74F
local INPUT_MELEE = 0xB2F377E8
local INPUT_RELOAD = 0xE30CD707
local INPUT_DRAW_WEAPON = 0x9469BE68
local INPUT_NEXT_WEAPON = 0xD0842EDF
local INPUT_PREV_WEAPON = 0xF78D7337
local INPUT_LOOK_BEHIND = 0x9959A6F0
local INPUT_VEH_HANDBRAKE = 0x65D24C98
local INPUT_VEH_WEAPON = 0x889A626F
local INPUT_LOOK_LR = 0xA987235F
local INPUT_LOOK_UD = 0xD2047988
local INPUT_VEH_LOOK_LR = 0x3C38CE23
local INPUT_VEH_LOOK_UD = 0x18597A71
local INPUT_WEAPON_WHEEL_LR = 0xD14898A0
local INPUT_WEAPON_WHEEL_UD = 0xDD1F39CD
local WHEEL_LOOK_BLOCK_CONTROLS: { number } = {
    INPUT_LOOK_LR,
    INPUT_LOOK_UD,
    INPUT_VEH_LOOK_LR,
    INPUT_VEH_LOOK_UD,
    INPUT_WEAPON_WHEEL_LR,
    INPUT_WEAPON_WHEEL_UD,
    INPUT_LOOK_BEHIND,
}
local WHEEL_TIME_SCALE = 0.30
local TAB_HOLD_OPEN_S = 0.16
local TOAST_DURATION_S = 1.8
local WEAPON_UNARMED_FALLBACK = 0xA2719263
local RIDER_BLOCKED_CONTROLS: { number } = {
    INPUT_WHEEL_MENU,
    INPUT_ATTACK,
    INPUT_AIM,
    INPUT_MELEE,
    INPUT_RELOAD,
    INPUT_DRAW_WEAPON,
    INPUT_NEXT_WEAPON,
    INPUT_PREV_WEAPON,
    INPUT_VEH_HANDBRAKE,
    INPUT_VEH_WEAPON,
}

local SFX_LOCK_BEEP = "oppressor_mk2_sfx/lock_beep.wav"
local SFX_LOCK_SOLID = "oppressor_mk2_sfx/lock_solid.wav"
local SFX_BOOST = "oppressor_mk2_sfx/boost.wav"
local SFX_MISSILE = "oppressor_mk2_sfx/missile.wav"
local SFX_HOVER_LOOP = "oppressor_mk2_sfx/hover_loop.wav"
local SFX_JET_THRUST = "oppressor_mk2_sfx/jet_thrust.wav"
local SFX_CM_FLARE = "oppressor_mk2_sfx/cm_flare.wav"
local SFX_CM_CHAFF = "oppressor_mk2_sfx/cm_chaff.wav"
local SFX_CM_SMOKE = "oppressor_mk2_sfx/cm_smoke.wav"
local SFX_AMMO_EMPTY = "oppressor_mk2_sfx/ammo_empty.wav"

local function save_speeds(cfg: Sim.OppressorConfig)
    vise.storage.set("max_road_mps", cfg.max_road_mps)
    vise.storage.set("max_air_mps", cfg.max_air_mps)
    vise.storage.set("max_boost_mps", cfg.max_boost_mps)
end

local function load_config(): Sim.OppressorConfig
    local raw = {
        max_cruise_mps = vise.storage.get("max_cruise_mps"),
        max_road_mps = vise.storage.get("max_road_mps"),
        max_air_mps = vise.storage.get("max_air_mps"),
        max_boost_mps = vise.storage.get("max_boost_mps"),
        hover_height_m = vise.storage.get("hover_height_m"),
        air_sink_mps = vise.storage.get("air_sink_mps"),
        weapon_loadout = vise.storage.get("weapon_loadout"),
        easy_recharge = vise.storage.get("easy_recharge"),
        infinite_missiles = vise.storage.get("infinite_missiles"),
        countermeasure_mode = vise.storage.get("countermeasure_mode"),
        fallback_model = vise.storage.get("fallback_model"),
        use_custom_shell = vise.storage.get("use_custom_shell"),
        paint_color = vise.storage.get("paint_color"),
        wing_color = vise.storage.get("wing_color"),
        livery = vise.storage.get("livery"),
        armor_level = vise.storage.get("armor_level"),
        engine_upgrade = vise.storage.get("engine_upgrade"),
        smoke_color = vise.storage.get("smoke_color"),
        headlight_color = vise.storage.get("headlight_color"),
        wing_tuck_speed = vise.storage.get("wing_tuck_speed"),
        animated_wings = vise.storage.get("animated_wings"),
        invert_pitch = vise.storage.get("invert_pitch"),
        thruster_lights = vise.storage.get("thruster_lights"),
        engine_audio = vise.storage.get("engine_audio"),
        shell_offset_x = vise.storage.get("shell_offset_x"),
        shell_offset_y = vise.storage.get("shell_offset_y"),
        shell_offset_z = vise.storage.get("shell_offset_z"),
        show_hud = vise.storage.get("show_hud"),
        use_mph = vise.storage.get("use_mph"),
        wheel_slowmo = vise.storage.get("wheel_slowmo"),
        wall_hover = vise.storage.get("wall_hover"),
    }
    local loaded = Sim.sanitize_config(raw)
    if raw.max_road_mps == nil or raw.max_air_mps == nil then
        save_speeds(loaded)
    end
    if raw.wall_hover == nil and type(raw.hover_height_m) == "number" and math.abs(raw.hover_height_m - 1.7) < 0.005 then
        vise.storage.set("hover_height_m", loaded.hover_height_m)
    end
    return loaded
end

local function save_config(cfg: Sim.OppressorConfig)
    save_speeds(cfg)
    vise.storage.set("hover_height_m", cfg.hover_height_m)
    vise.storage.set("air_sink_mps", cfg.air_sink_mps)
    vise.storage.set("weapon_loadout", cfg.weapon_loadout)
    vise.storage.set("easy_recharge", cfg.easy_recharge)
    vise.storage.set("infinite_missiles", cfg.infinite_missiles)
    vise.storage.set("countermeasure_mode", cfg.countermeasure_mode)
    vise.storage.set("fallback_model", cfg.fallback_model)
    vise.storage.set("use_custom_shell", cfg.use_custom_shell)
    vise.storage.set("paint_color", cfg.paint_color)
    vise.storage.set("wing_color", cfg.wing_color)
    vise.storage.set("livery", cfg.livery)
    vise.storage.set("armor_level", cfg.armor_level)
    vise.storage.set("engine_upgrade", cfg.engine_upgrade)
    vise.storage.set("smoke_color", cfg.smoke_color)
    vise.storage.set("headlight_color", cfg.headlight_color)
    vise.storage.set("wing_tuck_speed", cfg.wing_tuck_speed)
    vise.storage.set("animated_wings", cfg.animated_wings)
    vise.storage.set("invert_pitch", cfg.invert_pitch)
    vise.storage.set("thruster_lights", cfg.thruster_lights)
    vise.storage.set("engine_audio", cfg.engine_audio)
    vise.storage.set("shell_offset_x", cfg.shell_offset_x)
    vise.storage.set("shell_offset_y", cfg.shell_offset_y)
    vise.storage.set("shell_offset_z", cfg.shell_offset_z)
    vise.storage.set("show_hud", cfg.show_hud)
    vise.storage.set("use_mph", cfg.use_mph)
    vise.storage.set("wheel_slowmo", cfg.wheel_slowmo)
    vise.storage.set("wall_hover", cfg.wall_hover)
end

local cfg = load_config()
local state = Sim.new_state(cfg)

type AttachedParts = {
    wing_l: string?,
    wing_r: string?,
    fins_l: string?,
    fins_r: string?,
    weapon_pod: string?,
    engine_mod: string?,
}

type HotSnapshot = {
    active_bike: string?,
    converted_bikes: { [string]: boolean }?,
    attached_shells: { [string]: string }?,
    attached_shell_models: { [string]: string }?,
    attached_parts: { [string]: AttachedParts }?,
    ptfx_jet: { [string]: number }?,
    ptfx_boost: { [string]: number }?,
    ptfx_nitrous: { [string]: number }?,
    ptfx_host: { [string]: string }?,
    ptfx_downwash: { [string]: number }?,
    ptfx_downwash_kind: { [string]: string }?,
    flight_active: boolean?,
    boost_charge: number?,
    weapon_mode: Sim.WeaponMode?,
    missiles_ammo: number?,
    cm_ammo: number?,
    wing_fold: number?,
    fin_retract: number?,
    total_missiles_fired: number?,
    total_boosts: number?,
}

local hot: HotSnapshot? = vise.hot.take()
local active_bike: string? = nil
local converted_bikes: { [string]: boolean } = {}
local attached_shells: { [string]: string } = {}
local attached_shell_models: { [string]: string } = {}
local attached_parts: { [string]: AttachedParts } = {}
local attached_part_models: { [string]: { [string]: string } } = {}
local ptfx_handles = {
    jet = {} :: { [string]: number },
    boost = {} :: { [string]: number },
    nitrous = {} :: { [string]: number },
    host = {} :: { [string]: string },
    downwash = {} :: { [string]: number },
    downwash_kind = {} :: { [string]: string },
}
local last_part_poses: { [string]: Sim.WingPose } = {}

type ParkedAnchor = {
    x: number,
    y: number,
    z: number,
    yaw: number,
    frozen: boolean,
}
local parked_anchors: { [string]: ParkedAnchor } = {}
if type(hot) == "table" then
    if type(hot.active_bike) == "string" then
        active_bike = hot.active_bike
    end
    if type(hot.converted_bikes) == "table" then
        for k, v in pairs(hot.converted_bikes) do
            if type(k) == "string" and v == true then
                converted_bikes[k] = true
            end
        end
    end
    if type(hot.attached_shells) == "table" then
        for k, v in pairs(hot.attached_shells) do
            if type(k) == "string" and type(v) == "string" then
                attached_shells[k] = v
            end
        end
    end
    if type(hot.attached_shell_models) == "table" then
        for k, v in pairs(hot.attached_shell_models) do
            if type(k) == "string" and type(v) == "string" then
                attached_shell_models[k] = v
            end
        end
    end
    if type(hot.attached_parts) == "table" then
        for k, tbl in pairs(hot.attached_parts) do
            if type(k) == "string" and type(tbl) == "table" then
                local ap: AttachedParts = {}
                for _, pname in ipairs(PART_ORDER) do
                    local pv = (tbl :: { [string]: any })[pname]
                    if type(pv) == "string" then
                        (ap :: { [string]: string })[pname] = pv
                    end
                end
                attached_parts[k] = ap
            end
        end
    end
    if type(hot.ptfx_jet) == "table" then
        for k, v in pairs(hot.ptfx_jet) do
            if type(k) == "string" and type(v) == "number" then ptfx_handles.jet[k] = v end
        end
    end
    if type(hot.ptfx_boost) == "table" then
        for k, v in pairs(hot.ptfx_boost) do
            if type(k) == "string" and type(v) == "number" then ptfx_handles.boost[k] = v end
        end
    end
    if type(hot.ptfx_nitrous) == "table" then
        for k, v in pairs(hot.ptfx_nitrous) do
            if type(k) == "string" and type(v) == "number" then ptfx_handles.nitrous[k] = v end
        end
    end
    if type(hot.ptfx_host) == "table" then
        for k, v in pairs(hot.ptfx_host) do
            if type(k) == "string" and type(v) == "string" then ptfx_handles.host[k] = v end
        end
    end
    if type(hot.ptfx_downwash) == "table" then
        for k, v in pairs(hot.ptfx_downwash) do
            if type(k) == "string" and type(v) == "number" then ptfx_handles.downwash[k] = v end
        end
    end
    if type(hot.ptfx_downwash_kind) == "table" then
        for k, v in pairs(hot.ptfx_downwash_kind) do
            if type(k) == "string" and type(v) == "string" then ptfx_handles.downwash_kind[k] = v end
        end
    end
    if type(hot.flight_active) == "boolean" then
        state.flight_active = hot.flight_active
    end
    if type(hot.boost_charge) == "number" then
        state.boost_charge = Sim.clamp(hot.boost_charge, 0.0, 1.0)
    end
    if hot.weapon_mode == "HOMING" or hot.weapon_mode == "MISSILES" or hot.weapon_mode == "EXPLOSIVE_MG" or hot.weapon_mode == "STANDARD_MG" or hot.weapon_mode == "UNARMED" then
        state.weapon_mode = hot.weapon_mode
    end
    Sim.apply_weapon_loadout(state, cfg)
    if type(hot.missiles_ammo) == "number" then
        state.missiles_ammo = math.floor(Sim.clamp(hot.missiles_ammo, 0, cfg.max_missiles))
    end
    if type(hot.cm_ammo) == "number" then
        state.cm_ammo = math.floor(Sim.clamp(hot.cm_ammo, 0, cfg.max_countermeasures))
    end
    if type(hot.wing_fold) == "number" then
        state.wing_fold = Sim.clamp(hot.wing_fold, 0.0, 1.0)
    end
    if type(hot.fin_retract) == "number" then
        state.fin_retract = Sim.clamp(hot.fin_retract, 0.0, 1.0)
    end
    if type(hot.total_missiles_fired) == "number" then
        state.total_missiles_fired = math.max(0, math.floor(hot.total_missiles_fired))
    end
    if type(hot.total_boosts) == "number" then
        state.total_boosts = math.max(0, math.floor(hot.total_boosts))
    end
end

vise.hot.keep(function(): HotSnapshot
    return {
        active_bike = active_bike,
        converted_bikes = converted_bikes,
        attached_shells = attached_shells,
        attached_shell_models = attached_shell_models,
        attached_parts = attached_parts,
        ptfx_jet = ptfx_handles.jet,
        ptfx_boost = ptfx_handles.boost,
        ptfx_nitrous = ptfx_handles.nitrous,
        ptfx_host = ptfx_handles.host,
        ptfx_downwash = ptfx_handles.downwash,
        ptfx_downwash_kind = ptfx_handles.downwash_kind,
        flight_active = state.flight_active,
        boost_charge = state.boost_charge,
        weapon_mode = state.weapon_mode,
        missiles_ammo = state.missiles_ammo,
        cm_ammo = state.cm_ammo,
        wing_fold = state.wing_fold,
        fin_retract = state.fin_retract,
        total_missiles_fired = state.total_missiles_fired,
        total_boosts = state.total_boosts,
    }
end)

type PendingSpawn = {
    model_name: string,
    model_hash64: string,
    x: number,
    y: number,
    z: number,
    heading_rad: number,
    phase: string, -- "streaming" | "submitting" | "finding"
    ticks_waited: number,
}

type PendingShell = {
    veh: string,
    model_name: string,
    model_hash64: string,
    x: number,
    y: number,
    z: number,
    phase: string, -- "requesting" | "finding"
    ticks_waited: number,
}

type PendingPart = {
    veh: string,
    part_name: string,
    model_name: string,
    model_hash64: string,
    x: number,
    y: number,
    z: number,
    phase: string, -- "requesting" | "finding"
    ticks_waited: number,
}

local pending_spawn: PendingSpawn? = nil
local pending_shell: PendingShell? = nil
local pending_part: PendingPart? = nil
local pending_trigger_spawn = false
local pending_convert_toggle = false
local pending_flight_toggle = false
local pending_aim_toggle = false
local pending_cycle_loadout = false
local pending_cycle_paint_delta = 0
local pending_cycle_paint_cat_delta = 0
local pending_cycle_wing_color_delta = 0
local pending_cycle_livery_delta = 0
local pending_cycle_armor_delta = 0
local pending_cycle_engine_delta = 0
local pending_cycle_headlight_delta = 0
local pending_cycle_smoke_delta = 0
local pending_set_paint_id: string? = nil
local pending_swap_paint = false
local pending_fire = false
local pending_cm = false
local pending_reload = false
local pending_restore = false
local pending_save = false
local pending_reattach_shell = false
local mount_grace_ticks = 0
local was_riding_oppressor = false
local last_ridden_bike: string? = nil
local holster_tick_counter = 0
local cached_unarmed_hash: number? = nil
local boost_postfx_active = false
local boost_snd_id: number? = nil
local shell_logged_unavailable = false
local hover_snd_id: number? = nil
local jet_snd_id: number? = nil
local rider_stunt_protected = false
local empty_sfx_cooldown_s = 0.0
local smoke_fx_accum_s = 0.0
local armor_heal_accum_s = 0.0

-- Weapon & Items Wheel runtime state (tick thread only)
local wheel_open = false
local wheel_source: string? = nil -- "pad" | "kb" | nil
local wheel_cancelled = false
local wheel_tab: Sim.WheelTab = "WEAPONS"
local wheel_hover_idx = 0
local wheel_cursor_x = 0.0
local wheel_cursor_y = 0.0
local wheel_time_scale_active = false
local wheel_block_rb = false
local wheel_block_e = false
local wheel_block_lmb = false
local tab_was_down = false
local tab_hold_s = 0.0
local toast_timer_s = 0.0

local MENU_ID = "oppressor_mk2"
local menu_last_raw: string? = if type(vise.menu) == "table" then vise.menu.poll_cmd() else nil
local menu_last_session: string? = nil
local menu_last_seq = 0
local menu_dirty = true
local menu_sync_accum_s = 0.0
local menu_last_json = ""

-- Reusable native out-buffers (allocated once, never inside UI callbacks)
local buf_ground_z = buffer.create(4)
local buf_ground_norm = buffer.create(16)
local buf_water_z = buffer.create(4)
local buf_screen_x = buffer.create(4)
local buf_screen_y = buffer.create(4)
local buf_closest_ped = buffer.create(16)
local buf_ctrl_val = buffer.create(4)
local buf_st_hit = buffer.create(16)
local buf_st_end = buffer.create(16)
local buf_st_norm = buffer.create(16)
local buf_st_ent = buffer.create(16)

-- UI snapshot (written exclusively in vise.on_tick, read exclusively in vise.ui.*)
local ui_riding_oppressor = false
local ui_speed_mps = 0.0
local ui_altitude_agl = 0.0
local ui_boost_charge = 1.0
local ui_boost_active = false
local ui_flight_active = false
local ui_drive_mode = "GROUND"
local ui_weapon_mode: Sim.WeaponMode = "HOMING"
local ui_missiles_ammo = cfg.max_missiles
local ui_max_missiles = cfg.max_missiles
local ui_infinite_missiles = cfg.infinite_missiles
local ui_cm_mode: Sim.CountermeasureMode = cfg.countermeasure_mode
local ui_cm_ammo = cfg.max_countermeasures
local ui_cm_cooldown_s = 0.0
local ui_chaff_active_s = 0.0
local ui_lock_state: Sim.LockState = "IDLE"
local ui_lock_progress = 0.0
local ui_lock_screen_valid = false
local ui_lock_screen_nx = 0.5
local ui_lock_screen_ny = 0.5
local ui_crosshair_valid = false
local ui_crosshair_nx = 0.5
local ui_crosshair_ny = 0.5
local ui_status_text = "Ready (End Spawn | F6 Convert)"
local ui_active_model = "none"
local ui_wheel_open = false
local ui_wheel_alpha = 0.0
local ui_wheel_tab: Sim.WheelTab = "WEAPONS"
local ui_wheel_slots: { Sim.WheelSlot } = {}
local ui_wheel_hover_idx = 0
local ui_wheel_equipped_id: string = state.weapon_mode
local ui_wheel_tab_prompt = "RB"
local ui_toast_alpha = 0.0
local ui_toast_label = ""
local ui_toast_sub = ""
local ui_toast_icon = ""

type ProjectedCmFx = {
    kind: Sim.CountermeasureMode,
    nx: number,
    ny: number,
    size: number,
    alpha: number,
    seed: number,
}
local ui_cm_fx_points: { ProjectedCmFx } = {}

-- Lazy-loaded fonts for HUD overlay (read/created on render thread only)
local wheel_fonts_attempted = false
local font_wheel_title: number? = nil
local font_wheel_sub: number? = nil
local font_wheel_tab: number? = nil

local function play_sfx(path: string)
    pcall(vise.audio.play, path)
end

local function stop_sound_handle(id: number?): nil
    if id ~= nil then
        pcall(vise.audio.stop, id)
    end
    return nil
end

local function stop_engine_audio()
    hover_snd_id = stop_sound_handle(hover_snd_id)
    jet_snd_id = stop_sound_handle(jet_snd_id)
    boost_snd_id = stop_sound_handle(boost_snd_id)
end

local function update_audio_listener()
    local ok_c, cx, cy, cz = pcall(vise.native.call, "CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local ok_r, _, _, chdg = pcall(vise.native.call, "CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", ROT_ORDER_ZYX)
    if ok_c and ok_r then
        pcall(vise.audio.listener, cx, cy, cz, chdg)
    end
end

local function step_engine_audio(bx: number, by: number, bz: number, throttle: number, boost_active: boolean, boost_triggered: boolean, airbrake: boolean)
    if not cfg.engine_audio then
        stop_engine_audio()
        return
    end
    update_audio_listener()

    local h_alive = false
    if hover_snd_id ~= nil then
        local ok_p, is_p = pcall(vise.audio.playing, hover_snd_id)
        h_alive = ok_p and is_p == true
    end
    if h_alive and hover_snd_id ~= nil then
        pcall(vise.audio.move, hover_snd_id, bx, by, bz)
    else
        local ok_new, new_id = pcall(vise.audio.play_at, SFX_HOVER_LOOP, bx, by, bz, { near = 3.5, far = 26.0, volume = 0.36 })
        hover_snd_id = if ok_new then new_id else nil
    end

    local want_jet = boost_active or (not airbrake and (throttle > 0.18 or ui_speed_mps > 18.0))
    if want_jet then
        local j_alive = false
        if jet_snd_id ~= nil then
            local ok_p, is_p = pcall(vise.audio.playing, jet_snd_id)
            j_alive = ok_p and is_p == true
        end
        if j_alive and jet_snd_id ~= nil then
            pcall(vise.audio.move, jet_snd_id, bx, by, bz)
        else
            local ok_new, new_id = pcall(vise.audio.play_at, SFX_JET_THRUST, bx, by, bz, { near = 4.0, far = 36.0, volume = 0.45 })
            jet_snd_id = if ok_new then new_id else nil
        end
    else
        jet_snd_id = stop_sound_handle(jet_snd_id)
    end

    if boost_triggered then
        local ok_b, id = pcall(vise.audio.play_at, SFX_BOOST, bx, by, bz, { near = 5.0, far = 55.0, volume = 0.95 })
        if ok_b and id ~= nil then
            boost_snd_id = id
        else
            play_sfx(SFX_BOOST)
        end
    end
end

local function play_empty_sfx()
    if empty_sfx_cooldown_s <= 0.0 then
        empty_sfx_cooldown_s = 0.35
        play_sfx(SFX_AMMO_EMPTY)
    end
end

local function entity_exists(ent: string?): boolean
    if ent == nil or not vise.native.handle_valid(ent) then
        return false
    end
    local ok, exists = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", ent)
    return ok and exists == true
end

local Ptfx = {}

function Ptfx.stop_handle(handle: number?)
    if handle == nil or handle <= 0 then
        return
    end
    pcall(vise.native.call, "GRAPHICS::STOP_PARTICLE_FX_LOOPED", "i32,b->", handle, false)
    pcall(vise.native.call, "GRAPHICS::REMOVE_PARTICLE_FX", "i32,b->", handle, false)
end

function Ptfx.stop_vehicle(veh: string)
    Ptfx.stop_handle(ptfx_handles.jet[veh])
    Ptfx.stop_handle(ptfx_handles.boost[veh])
    Ptfx.stop_handle(ptfx_handles.nitrous[veh])
    Ptfx.stop_handle(ptfx_handles.downwash[veh])
    ptfx_handles.jet[veh] = nil
    ptfx_handles.boost[veh] = nil
    ptfx_handles.nitrous[veh] = nil
    ptfx_handles.host[veh] = nil
    ptfx_handles.downwash[veh] = nil
    ptfx_handles.downwash_kind[veh] = nil
end

function Ptfx.stop_all()
    for veh, h in pairs(ptfx_handles.jet) do
        Ptfx.stop_handle(h)
        ptfx_handles.jet[veh] = nil
    end
    for veh, h in pairs(ptfx_handles.boost) do
        Ptfx.stop_handle(h)
        ptfx_handles.boost[veh] = nil
    end
    for veh, h in pairs(ptfx_handles.nitrous) do
        Ptfx.stop_handle(h)
        ptfx_handles.nitrous[veh] = nil
    end
    for veh, h in pairs(ptfx_handles.downwash) do
        Ptfx.stop_handle(h)
        ptfx_handles.downwash[veh] = nil
    end
    ptfx_handles.host = {}
    ptfx_handles.downwash_kind = {}
end

function Ptfx.ensure_asset(asset_hash: number): number?
    local ok_l, loaded = pcall(vise.native.call, "STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "u32->b", asset_hash)
    if ok_l and loaded == true then
        return asset_hash
    end
    pcall(vise.native.call, "STREAMING::REQUEST_NAMED_PTFX_ASSET", "u32->", asset_hash)
    local ok_l2, loaded2 = pcall(vise.native.call, "STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "u32->b", asset_hash)
    if ok_l2 and loaded2 == true then
        return asset_hash
    end
    return nil
end

function Ptfx.start_looped(
    fx_hash: number,
    ent: string,
    ox: number,
    oy: number,
    oz: number,
    rx: number,
    ry: number,
    rz: number,
    scale: number
): number?
    local asset = Ptfx.ensure_asset(PTFX_CONST.ASSET_VEH_CORE)
    if asset == nil then
        asset = Ptfx.ensure_asset(PTFX_CONST.ASSET_CORE)
    end
    if asset == nil then
        return nil
    end
    pcall(vise.native.call, "GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", asset)
    local ok, handle = pcall(
        vise.native.call,
        "GRAPHICS::_START_PTFX_LOOPED_ON_ENTITY",
        "u32,h,v3,v3,f32,b,b,b,b,i32->i32",
        fx_hash,
        ent,
        ox,
        oy,
        oz,
        rx,
        ry,
        rz,
        scale,
        false,
        false,
        false,
        false,
        0
    )
    if ok and type(handle) == "number" and handle > 0 then
        return handle
    end
    if asset ~= PTFX_CONST.ASSET_CORE then
        local fallback = Ptfx.ensure_asset(PTFX_CONST.ASSET_CORE)
        if fallback ~= nil then
            pcall(vise.native.call, "GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", fallback)
            local ok2, h2 = pcall(
                vise.native.call,
                "GRAPHICS::_START_PTFX_LOOPED_ON_ENTITY",
                "u32,h,v3,v3,f32,b,b,b,b,i32->i32",
                fx_hash,
                ent,
                ox,
                oy,
                oz,
                rx,
                ry,
                rz,
                scale,
                false,
                false,
                false,
                false,
                0
            )
            if ok2 and type(h2) == "number" and h2 > 0 then
                return h2
            end
        end
    end
    return nil
end

function Ptfx.is_alive(handle: number?): boolean
    if handle == nil or handle <= 0 then
        return false
    end
    local ok_ex, exists = pcall(vise.native.call, "GRAPHICS::DOES_PARTICLE_FX_LOOPED_EXIST", "i32->b", handle)
    return ok_ex and exists == true
end

function Ptfx.step_downwash(veh: string, agl: number?, is_water: boolean)
    if agl == nil or agl > cfg.hover_height_m + 0.55 then
        if ptfx_handles.downwash[veh] ~= nil then
            Ptfx.stop_handle(ptfx_handles.downwash[veh])
            ptfx_handles.downwash[veh] = nil
            ptfx_handles.downwash_kind[veh] = nil
        end
        return
    end
    local want_kind = if is_water then "water" else "dust"
    local fx_hash = if is_water then PTFX_CONST.FX_DOWNWASH_WATER else PTFX_CONST.FX_DOWNWASH_DUST
    local dz = -Sim.clamp(agl, 0.2, 2.2) + 0.06
    if ptfx_handles.downwash_kind[veh] ~= want_kind or not Ptfx.is_alive(ptfx_handles.downwash[veh]) then
        Ptfx.stop_handle(ptfx_handles.downwash[veh])
        local dh = Ptfx.start_looped(fx_hash, veh, 0.0, 0.0, dz, 0.0, 0.0, 0.0, 0.42)
        ptfx_handles.downwash[veh] = dh
        ptfx_handles.downwash_kind[veh] = if dh ~= nil then want_kind else nil
    else
        local dh = ptfx_handles.downwash[veh]
        if dh ~= nil and dh > 0 then
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_OFFSETS", "i32,v3,v3->", dh, 0.0, 0.0, dz, 0.0, 0.0, 0.0)
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_SCALE", "i32,f32->", dh, 0.42)
        end
    end
end

local function step_thruster_lights(veh: string, step_dt: number, throttle: number, boost_active: boolean, horiz_speed_mps: number)
    local nozzle = attached_shells[veh] or veh

    if cfg.headlight_color ~= "stock" then
        local hl = Sim.headlight_def(cfg.headlight_color)
        local ok_lens, lx, ly, lz = pcall(
            vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3",
            nozzle, 0.0, 1.05, 0.36
        )
        if ok_lens then
            pcall(vise.native.call, "GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", lx, ly, lz, hl.r, hl.g, hl.b, 3.5, 35.0)
        end
        local ok_beam, bx, by, bz = pcall(
            vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3",
            nozzle, 0.0, 7.5, -0.35
        )
        if ok_beam then
            pcall(vise.native.call, "GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", bx, by, bz, hl.r, hl.g, hl.b, 18.0, 55.0)
        end
    end

    if not cfg.thruster_lights then
        state.jet_heat = 0.0
        Ptfx.stop_vehicle(veh)
        return
    end
    if ptfx_handles.host[veh] ~= nil and ptfx_handles.host[veh] ~= nozzle then
        Ptfx.stop_vehicle(veh)
    end

    local active_thrust = boost_active or math.abs(throttle) > 0.08 or horiz_speed_mps > 2.5
    local target_heat = 0.0
    if boost_active then
        target_heat = 1.0
    elseif active_thrust then
        local drive = math.max(math.max(0.0, throttle), horiz_speed_mps / 32.0)
        target_heat = Sim.clamp(math.max(drive, if math.abs(throttle) > 0.08 then 0.45 else 0.25), 0.0, 1.0)
    end
    local rate = if target_heat > state.jet_heat then 3.2 else 2.4
    state.jet_heat = Sim.lerp(state.jet_heat, target_heat, Sim.clamp(rate * step_dt, 0.0, 1.0))

    -- Lower Lazer-style jet afterburner: off at 0 km/h idle, shoots straight back (-Y) with throttle & speed
    local want_jet = active_thrust or state.jet_heat > 0.08
    if want_jet then
        if not Ptfx.is_alive(ptfx_handles.jet[veh]) then
            Ptfx.stop_handle(ptfx_handles.jet[veh])
            local h = Ptfx.start_looped(
                PTFX_CONST.FX_AFTERBURNER,
                nozzle,
                0.0, -1.18, -0.07,
                0.0, 0.0, 0.0,
                0.30
            )
            ptfx_handles.jet[veh] = h
            if h ~= nil then
                ptfx_handles.host[veh] = nozzle
            end
        end
        local jh = ptfx_handles.jet[veh]
        if jh ~= nil and jh > 0 then
            local jet_scale = if boost_active then 0.48 else Sim.lerp(0.22, 0.44, state.jet_heat)
            local cr = Sim.lerp(0.95, 0.72, state.jet_heat)
            local cg = Sim.lerp(0.32, 0.12, state.jet_heat)
            local cb = Sim.lerp(0.85, 1.00, state.jet_heat)
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_SCALE", "i32,f32->", jh, jet_scale)
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_EVOLUTION", "i32,u32,f32,b->", jh, PTFX_CONST.EVO_THROTTLE, state.jet_heat, false)
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_COLOUR", "i32,f32,f32,f32,b->", jh, cr, cg, cb, false)
        end
    else
        Ptfx.stop_handle(ptfx_handles.jet[veh])
        ptfx_handles.jet[veh] = nil
    end

    -- Upper boost afterburner + nitrous flare: ignite ONLY while boost is active
    if boost_active then
        if not Ptfx.is_alive(ptfx_handles.boost[veh]) then
            Ptfx.stop_handle(ptfx_handles.boost[veh])
            local bh = Ptfx.start_looped(
                PTFX_CONST.FX_AFTERBURNER,
                nozzle,
                0.0, -0.89, 0.242,
                0.0, 0.0, 0.0,
                0.34
            )
            ptfx_handles.boost[veh] = bh
            if bh ~= nil then
                ptfx_handles.host[veh] = nozzle
            end
        end
        local bh = ptfx_handles.boost[veh]
        if bh ~= nil and bh > 0 then
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_SCALE", "i32,f32->", bh, 0.34)
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_EVOLUTION", "i32,u32,f32,b->", bh, PTFX_CONST.EVO_THROTTLE, 1.0, false)
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_COLOUR", "i32,f32,f32,f32,b->", bh, 1.0, 0.48, 0.06, false)
        end

        if not Ptfx.is_alive(ptfx_handles.nitrous[veh]) then
            Ptfx.stop_handle(ptfx_handles.nitrous[veh])
            local nh = Ptfx.start_looped(
                PTFX_CONST.FX_NITROUS,
                nozzle,
                0.0, -0.89, 0.242,
                0.0, 0.0, 0.0,
                0.45
            )
            ptfx_handles.nitrous[veh] = nh
            if nh ~= nil then
                ptfx_handles.host[veh] = nozzle
            end
        end
        local nh = ptfx_handles.nitrous[veh]
        if nh ~= nil and nh > 0 then
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_COLOUR", "i32,f32,f32,f32,b->", nh, 1.0, 0.55, 0.12, false)
        end
    else
        Ptfx.stop_handle(ptfx_handles.boost[veh])
        Ptfx.stop_handle(ptfx_handles.nitrous[veh])
        ptfx_handles.boost[veh] = nil
        ptfx_handles.nitrous[veh] = nil
    end

    if ptfx_handles.jet[veh] == nil and ptfx_handles.boost[veh] == nil and ptfx_handles.nitrous[veh] == nil then
        ptfx_handles.host[veh] = nil
    end

    -- One centreline light follows the visible shell, including its calibrated offset.
    local ok, x, y, z = pcall(
        vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3",
        nozzle, 0.0, if boost_active then -1.06 else -1.36, if boost_active then 0.22 else -0.05
    )
    if not ok then
        return
    end
    local heat = state.jet_heat
    local r = if boost_active then 255 else math.floor(Sim.lerp(255.0, 195.0, heat) + 0.5)
    local g = if boost_active then 145 else math.floor(Sim.lerp(115.0, 25.0, heat) + 0.5)
    local b = if boost_active then 20 else math.floor(Sim.lerp(15.0, 255.0, heat) + 0.5)
    local range = if boost_active then 8.0 else Sim.lerp(1.9, 5.8, heat)
    local intensity = if boost_active then 200.0 else Sim.lerp(16.0, 95.0, heat)
    pcall(vise.native.call, "GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x, y, z, r, g, b, range, intensity)
end

local function restore_wheel_timescale()
    if wheel_time_scale_active then
        wheel_time_scale_active = false
        pcall(vise.native.call, "MISC::SET_TIME_SCALE", "f32->", 1.0)
    end
end

local function stop_boost()
    state.boost_remaining_s = 0.0
    boost_snd_id = stop_sound_handle(boost_snd_id)
    if boost_postfx_active then
        boost_postfx_active = false
        pcall(vise.native.call, "GRAPHICS::_STOP_ANIMPOSTFX_STACKHASH", "u32->", POSTFX_BOOST_PUSH)
    end
end

local function emit_action(kind: string, detail: string)
    vise.events.emit("oppressor_mk2:action", {
        kind = kind,
        detail = detail,
        flight = state.flight_active,
        weapon = state.weapon_mode,
        missiles = state.missiles_ammo,
        cm_mode = cfg.countermeasure_mode,
        cm_ammo = state.cm_ammo,
    })
end

local function trigger_custom_toast(label: string, sub: string, icon_name: string)
    toast_timer_s = TOAST_DURATION_S
    ui_toast_label = label
    ui_toast_sub = sub
    ui_toast_icon = "oppressor_mk2_ui/" .. icon_name .. ".png"
end

local function trigger_weapon_toast(mode: Sim.WeaponMode)
    local sub = if mode == "UNARMED"
        then "WEAPONS OFF"
        elseif mode == "EXPLOSIVE_MG" or mode == "STANDARD_MG" or cfg.infinite_missiles then "INF"
        else string.format("%d / %d", state.missiles_ammo, cfg.max_missiles)
    trigger_custom_toast(Sim.weapon_display_name(mode), sub, Sim.weapon_icon_name(mode))
end

local close_wheel: (commit: boolean, bike: string?, ped: string?) -> ()

local function get_player_ped(): string?
    local ok, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
    if ok and vise.native.handle_valid(ped) then
        return ped
    end
    return nil
end

local function read_veh_control_float(veh: string, key_hash: number): number?
    local ok, got = pcall(
        vise.native.call,
        "VEHICLE::_TRY_GET_VEHICLE_CONTROL_INPUT_VALUE",
        "h,u64,buf->b",
        veh,
        key_hash,
        buf_ctrl_val
    )
    if ok and got == true then
        local v = buffer.readf32(buf_ctrl_val, 0)
        if v == v then
            return v
        end
    end
    return nil
end

local function get_current_vehicle(ped: string): string?
    local ok_v, veh = pcall(vise.native.call, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
    if not ok_v or not vise.native.handle_valid(veh) then
        return nil
    end
    if not entity_exists(veh) then
        return nil
    end
    local ok_is, is_veh = pcall(vise.native.call, "ENTITY::IS_ENTITY_A_VEHICLE", "h->b", veh)
    if not ok_is or is_veh ~= true then
        return nil
    end
    return veh
end

local function unfreeze_parked_bike(veh: string?)
    if veh == nil then
        return
    end
    parked_anchors[veh] = nil
    if vise.native.available() and entity_exists(veh) then
        pcall(vise.native.call, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", veh, false)
    end
end

local function set_rider_stunt_protection(ped: string?, enabled: boolean)
    if not vise.native.available() then
        rider_stunt_protected = false
        return
    end
    if enabled == rider_stunt_protected then
        return
    end
    rider_stunt_protected = enabled
    if ped ~= nil and vise.native.handle_valid(ped) then
        pcall(vise.native.call, "PED::SET_PED_CAN_BE_KNOCKED_OFF_VEHICLE", "h,i32->", ped, if enabled then 1 else 0)
        pcall(vise.native.call, "PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, 37, not enabled)
    end
end

local function restore_vehicle_physics(veh: string?, ped: string?)
    if not vise.native.available() then
        return
    end
    if veh ~= nil then
        parked_anchors[veh] = nil
    end
    if veh ~= nil and entity_exists(veh) then
        pcall(vise.native.call, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", veh, false)
        pcall(vise.native.call, "VEHICLE::SET_VEHICLE_GRAVITY", "h,b->", veh, true)
        pcall(vise.native.call, "ENTITY::RESET_ENTITY_ALPHA", "h->", veh)
        pcall(vise.native.call, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", veh, true)
    end
    set_rider_stunt_protection(ped, false)
    if ped ~= nil and vise.native.handle_valid(ped) then
        pcall(vise.native.call, "ENTITY::RESET_ENTITY_ALPHA", "h->", ped)
        pcall(vise.native.call, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, true)
    end
end

local function configure_oppressor_bike(veh: string, ped: string?)
    pcall(vise.native.call, "VEHICLE::SET_VEHICLE_FIXED", "h->", veh)
    local hp = if cfg.armor_level > 0 then Sim.armor_health_floor(cfg) else 1.0
    pcall(vise.native.call, "VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "h,f32->", veh, hp)
    pcall(vise.native.call, "VEHICLE::SET_VEHICLE_BODY_HEALTH", "h,f32->", veh, hp)
    pcall(vise.native.call, "VEHICLE::SET_VEHICLE_DIRT_LEVEL", "h,f32->", veh, 0.0)
    pcall(vise.native.call, "VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", veh, true, true, false)
    pcall(vise.native.call, "VEHICLE::SET_VEHICLE_TYRES_CAN_BURST", "h,b->", veh, false)
    pcall(vise.native.call, "VEHICLE::SET_VEHICLE_LIGHTS", "h,i32->", veh, 2)
    -- Leave donor nitrous alone. Installing it adds independent LS thrust and twin exhausts.
    set_rider_stunt_protection(ped, true)
end

local function suppress_rider_weapons(ped: string, pad_on: boolean, force_holster: boolean)
    for _, h in ipairs(RIDER_BLOCKED_CONTROLS) do
        pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, h, true)
    end
    if pad_on and vise.input.pad_is_down("RS") then
        pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, INPUT_LOOK_BEHIND, true)
    end
    pcall(vise.native.call, "PLAYER::DISABLE_PLAYER_FIRING", "u64,b->", 0, true)

    if force_holster or holster_tick_counter <= 0 then
        holster_tick_counter = 12
        local unarmed = cached_unarmed_hash
        if unarmed == nil then
            local ok_u, h = pcall(vise.native.call, "WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH", "h->u32", ped)
            if ok_u and type(h) == "number" and h ~= 0 then
                unarmed = h
                cached_unarmed_hash = h
            else
                unarmed = WEAPON_UNARMED_FALLBACK
            end
        end
        pcall(vise.native.call, "WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", ped, unarmed, true, 0, false, false, 0)
    else
        holster_tick_counter -= 1
    end
end

local function handle_buffer_16(h: string): buffer
    if #h >= 16 then
        return buffer.fromstring(h)
    end
    local b = buffer.create(16)
    buffer.writestring(b, 0, h)
    return b
end

local function is_shell_model_available(): boolean
    if not cfg.use_custom_shell then
        return false
    end
    local want = Sim.shell_model_for_config(cfg)
    local ok_w, valid_w = pcall(vise.native.call, "STREAMING::IS_MODEL_VALID", "u64->b", vise.mm3_64(want))
    if ok_w and valid_w == true then
        return true
    end
    if want ~= SHELL_MODEL then
        local ok_d, valid_d = pcall(vise.native.call, "STREAMING::IS_MODEL_VALID", "u64->b", vise.mm3_64(SHELL_MODEL))
        return ok_d and valid_d == true
    end
    return false
end

local function resolve_shell_model(): string
    local want = Sim.shell_model_for_config(cfg)
    local ok_w, valid_w = pcall(vise.native.call, "STREAMING::IS_MODEL_VALID", "u64->b", vise.mm3_64(want))
    if ok_w and valid_w == true then
        return want
    end
    return SHELL_MODEL
end

local function resolve_part_model(part_name: string): string?
    if part_name == "weapon_pod" then
        return Sim.weapon_pod_model(cfg.weapon_loadout)
    elseif part_name == "engine_mod" then
        return if cfg.engine_upgrade > 0 then "oppressor2_engine_a" else nil
    elseif part_name == "wing_l" or part_name == "wing_r" or part_name == "fins_l" or part_name == "fins_r" then
        local want = Sim.part_model_for_config(part_name, cfg)
        local ok_v, valid = pcall(vise.native.call, "STREAMING::IS_MODEL_VALID", "u64->b", vise.mm3_64(want))
        if ok_v and valid == true then
            return want
        end
    end
    return PART_MODELS[part_name]
end

local function is_owned_prop_handle(obj: string): boolean
    for _, sh in pairs(attached_shells) do
        if sh == obj then
            return true
        end
    end
    for _, parts in pairs(attached_parts) do
        for _, pname in ipairs(PART_ORDER) do
            if (parts :: { [string]: string? })[pname] == obj then
                return true
            end
        end
    end
    return false
end

local function delete_prop_object(obj: string?)
    if obj ~= nil and entity_exists(obj) then
        pcall(vise.native.call, "ENTITY::DETACH_ENTITY", "h,b,b->", obj, false, false)
        pcall(vise.native.call, "OBJECT::DELETE_OBJECT", "buf->", handle_buffer_16(obj))
    end
end

local function detach_body_shell_only(veh: string)
    Ptfx.stop_vehicle(veh)
    local obj = attached_shells[veh]
    attached_shells[veh] = nil
    attached_shell_models[veh] = nil
    if pending_shell ~= nil and pending_shell.veh == veh then
        pending_shell = nil
    end
    delete_prop_object(obj)
end

local function detach_single_part(veh: string, pname: string)
    local parts = attached_parts[veh]
    if parts ~= nil then
        local pmap = parts :: { [string]: string? }
        local obj = pmap[pname]
        pmap[pname] = nil
        delete_prop_object(obj)
    end
    local pmodels = attached_part_models[veh]
    if pmodels ~= nil then
        pmodels[pname] = nil
    end
    if pending_part ~= nil and pending_part.veh == veh and pending_part.part_name == pname then
        pending_part = nil
    end
end

local function detach_parts_for_bike(veh: string)
    local parts = attached_parts[veh]
    attached_parts[veh] = nil
    attached_part_models[veh] = nil
    last_part_poses[veh] = nil
    if pending_part ~= nil and pending_part.veh == veh then
        pending_part = nil
    end
    if parts ~= nil then
        for _, pname in ipairs(PART_ORDER) do
            delete_prop_object((parts :: { [string]: string? })[pname])
        end
    end
end

local function model_hash_matches(got: any, want_hex: string): boolean
    if type(got) ~= "string" then
        return false
    end
    local ug = string.upper(got)
    local uw = string.upper(want_hex)
    if ug == uw then
        return true
    end
    -- vise-mod-test T.fake stores u64 via IEEE-754 double (53-bit significand)
    local ng = tonumber(got)
    local nw = tonumber(want_hex)
    return ng ~= nil and ng == nw and #ug >= 14 and #uw >= 14 and string.sub(ug, 1, 14) == string.sub(uw, 1, 14)
end

local function is_vehicle_model_name(veh: string, name: string): boolean
    local ok_m, got = pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
    if ok_m then
        return model_hash_matches(got, vise.mm3_64(name))
    end
    return false
end

local function detach_and_delete_shell(veh: string)
    detach_body_shell_only(veh)
    detach_parts_for_bike(veh)
    if entity_exists(veh) then
        pcall(vise.native.call, "ENTITY::RESET_ENTITY_ALPHA", "h->", veh)
        pcall(vise.native.call, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", veh, true)
    end
    local ped = get_player_ped()
    if ped ~= nil then
        pcall(vise.native.call, "ENTITY::RESET_ENTITY_ALPHA", "h->", ped)
        pcall(vise.native.call, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, true)
    end
end

local function detach_all_shells()
    local keys: { string } = {}
    local seen_v: { [string]: boolean } = {}
    for veh, _ in pairs(attached_shells) do
        seen_v[veh] = true
        table.insert(keys, veh)
    end
    for veh, _ in pairs(attached_parts) do
        if not seen_v[veh] then
            seen_v[veh] = true
            table.insert(keys, veh)
        end
    end
    for _, veh in ipairs(keys) do
        detach_and_delete_shell(veh)
    end
    pending_shell = nil
    pending_part = nil
end

local function attach_shell_to_bike(obj: string, veh: string, model_name: string?): boolean
    pcall(vise.native.call, "ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", obj, false, false, false)
    local ok_att = pcall(
        vise.native.call,
        "ENTITY::ATTACH_ENTITY_TO_ENTITY",
        SHELL_ATTACH_SIG,
        obj,
        veh,
        0,
        cfg.shell_offset_x,
        cfg.shell_offset_y,
        cfg.shell_offset_z,
        0.0,
        0.0,
        0.0,
        false,
        false,
        false,
        false,
        ROT_ORDER_ZYX
    )
    if not ok_att then
        return false
    end
    local ok_chk, is_att = pcall(vise.native.call, "ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", obj, veh)
    if not ok_chk or is_att ~= true then
        return false
    end
    pcall(vise.native.call, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", veh, true)
    pcall(vise.native.call, "ENTITY::SET_ENTITY_ALPHA", "h,i32,b->", veh, 0, false)
    pcall(vise.native.call, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", obj, true)
    pcall(vise.native.call, "ENTITY::RESET_ENTITY_ALPHA", "h->", obj)
    local ped = get_player_ped()
    if ped ~= nil then
        pcall(vise.native.call, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, true)
        pcall(vise.native.call, "ENTITY::RESET_ENTITY_ALPHA", "h->", ped)
    end
    attached_shells[veh] = obj
    attached_shell_models[veh] = model_name or attached_shell_models[veh] or SHELL_MODEL
    return true
end

local function attach_part_transform(obj: string, veh: string, part_name: string, pose: Sim.WingPose): boolean
    local ox = cfg.shell_offset_x
    local oy = cfg.shell_offset_y
    local oz = cfg.shell_offset_z
    local ry = 0.0

    if part_name == "wing_l" then
        ox -= Sim.WING_HINGE_X
        oz += Sim.WING_HINGE_Z
        ry = pose.wing_l_roll_rad
    elseif part_name == "wing_r" then
        ox += Sim.WING_HINGE_X
        oz += Sim.WING_HINGE_Z
        ry = pose.wing_r_roll_rad
    elseif part_name == "fins_l" then
        ox += pose.fins_l_dx
    elseif part_name == "fins_r" then
        ox += pose.fins_r_dx
    end

    pcall(vise.native.call, "ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", obj, false, false, false)
    local ok_att = pcall(
        vise.native.call,
        "ENTITY::ATTACH_ENTITY_TO_ENTITY",
        SHELL_ATTACH_SIG,
        obj,
        veh,
        0,
        ox,
        oy,
        oz,
        0.0,
        ry,
        0.0,
        false,
        false,
        false,
        false,
        ROT_ORDER_ZYX
    )
    if not ok_att then
        return false
    end
    pcall(vise.native.call, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", obj, true)
    pcall(vise.native.call, "ENTITY::RESET_ENTITY_ALPHA", "h->", obj)
    return true
end

local function apply_wing_pose_to_bike(veh: string, pose: Sim.WingPose, force: boolean)
    local parts = attached_parts[veh]
    if parts == nil then
        return
    end
    local prev = last_part_poses[veh]
    local move_wl = force or prev == nil or math.abs(pose.wing_l_roll_rad - prev.wing_l_roll_rad) > 0.004
    local move_wr = force or prev == nil or math.abs(pose.wing_r_roll_rad - prev.wing_r_roll_rad) > 0.004
    local move_fl = force or prev == nil or math.abs(pose.fins_l_dx - prev.fins_l_dx) > 0.002
    local move_fr = force or prev == nil or math.abs(pose.fins_r_dx - prev.fins_r_dx) > 0.002
    if not (move_wl or move_wr or move_fl or move_fr) then
        return
    end

    local should_move: { [string]: boolean } = {
        wing_l = move_wl,
        wing_r = move_wr,
        fins_l = move_fl,
        fins_r = move_fr,
    }
    local any_applied = false
    for _, pname in ipairs(PART_ORDER) do
        if should_move[pname] then
            local obj = (parts :: { [string]: string? })[pname]
            if obj ~= nil then
                if entity_exists(obj) then
                    attach_part_transform(obj, veh, pname, pose)
                    any_applied = true
                else
                    (parts :: { [string]: string? })[pname] = nil
                end
            end
        end
    end
    if any_applied or force then
        last_part_poses[veh] = {
            wing_l_roll_rad = if move_wl or prev == nil then pose.wing_l_roll_rad else prev.wing_l_roll_rad,
            wing_r_roll_rad = if move_wr or prev == nil then pose.wing_r_roll_rad else prev.wing_r_roll_rad,
            fins_l_dx = if move_fl or prev == nil then pose.fins_l_dx else prev.fins_l_dx,
            fins_r_dx = if move_fr or prev == nil then pose.fins_r_dx else prev.fins_r_dx,
        }
    end
end

local function begin_attach_shell(veh: string)
    if not cfg.use_custom_shell then
        return
    end
    if not is_shell_model_available() then
        if not shell_logged_unavailable then
            shell_logged_unavailable = true
            vise.log("oppressor_mk2: 3D shell " .. SHELL_MODEL .. " not loaded yet (IS_MODEL_VALID=false); using visible bike")
        end
        return
    end
    shell_logged_unavailable = false
    if is_vehicle_model_name(veh, ADDON_MODEL) then
        return
    end
    local want_model = resolve_shell_model()
    local existing = attached_shells[veh]
    if existing ~= nil and entity_exists(existing) then
        if attached_shell_models[veh] == want_model then
            return
        end
        detach_body_shell_only(veh)
    else
        attached_shells[veh] = nil
        attached_shell_models[veh] = nil
    end

    local ok_c, bx, by, bz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, true)
    if not ok_c then
        return
    end
    local shell_hash = vise.mm3_64(want_model)
    pcall(vise.native.call, "STREAMING::REQUEST_MODEL", "u64->", shell_hash)
    pending_shell = {
        veh = veh,
        model_name = want_model,
        model_hash64 = shell_hash,
        x = bx,
        y = by,
        z = bz + 0.35,
        phase = "requesting",
        ticks_waited = 0,
    }
    vise.log("oppressor_mk2: requesting 3D shell " .. want_model .. " (" .. shell_hash .. ")")
end

local function step_pending_shell()
    local ps = pending_shell
    if ps == nil then
        return
    end
    if not cfg.use_custom_shell or not entity_exists(ps.veh) then
        pending_shell = nil
        return
    end
    ps.ticks_waited += 1
    if ps.ticks_waited > 240 then
        pending_shell = nil
        vise.log("oppressor_mk2: 3D shell spawn timed out for " .. ps.model_name)
        return
    end

    local ok_c, bx, by, bz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ps.veh, true)
    if ok_c then
        ps.x = bx
        ps.y = by
        ps.z = bz + 0.35
    end

    if ps.phase == "requesting" then
        local ok_o, status = pcall(
            vise.native.call,
            "VISE::_CREATE_OBJECT",
            "u64,v3,b->i32",
            ps.model_hash64,
            ps.x,
            ps.y,
            ps.z,
            false
        )
        if ok_o and status == 1 then
            ps.phase = "finding"
        elseif ok_o and status == 0 then
            return
        else
            pending_shell = nil
            vise.log("oppressor_mk2: VISE::_CREATE_OBJECT refused (" .. tostring(status) .. ")")
        end
        return
    end

    if ps.phase == "finding" then
        for _, mission in ipairs({ true, false }) do
            local ok_f, obj = pcall(
                vise.native.call,
                "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE",
                "v3,f32,u64,u64,b->h",
                ps.x,
                ps.y,
                ps.z,
                4.0,
                ps.model_hash64,
                0,
                mission
            )
            if ok_f and entity_exists(obj) and not is_owned_prop_handle(obj) then
                local ok_m, got_model = pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u64", obj)
                if ok_m and model_hash_matches(got_model, ps.model_hash64) then
                    if attach_shell_to_bike(obj, ps.veh, ps.model_name) then
                        pending_shell = nil
                        ui_active_model = ps.model_name .. " (3D shell)"
                        emit_action("shell_attached", ps.model_name)
                        vise.log("oppressor_mk2: attached 3D shell " .. ps.model_name)
                    end
                    return
                end
            end
        end
    end
end

local function step_pending_parts(current_veh: string?)
    if not cfg.use_custom_shell then
        pending_part = nil
        return
    end

    local pp = pending_part
    if pp ~= nil then
        if not entity_exists(pp.veh) or attached_shells[pp.veh] == nil then
            pending_part = nil
            return
        end
        pp.ticks_waited += 1
        if pp.ticks_waited > 180 then
            pending_part = nil
            vise.log("oppressor_mk2: animated part timed out for " .. pp.model_name)
            return
        end
        local ok_c, bx, by, bz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", pp.veh, true)
        if ok_c then
            pp.x = bx
            pp.y = by
            pp.z = bz + 0.35
        end
        if pp.phase == "requesting" then
            local ok_o, status = pcall(
                vise.native.call,
                "VISE::_CREATE_OBJECT",
                "u64,v3,b->i32",
                pp.model_hash64,
                pp.x,
                pp.y,
                pp.z,
                false
            )
            if ok_o and status == 1 then
                pp.phase = "finding"
            elseif ok_o and status == 0 then
                return
            else
                pending_part = nil
            end
            return
        end
        if pp.phase == "finding" then
            for _, mission in ipairs({ true, false }) do
                local ok_f, obj = pcall(
                    vise.native.call,
                    "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE",
                    "v3,f32,u64,u64,b->h",
                    pp.x,
                    pp.y,
                    pp.z,
                    4.0,
                    pp.model_hash64,
                    0,
                    mission
                )
                if ok_f and entity_exists(obj) and not is_owned_prop_handle(obj) then
                    local ok_m, got_model = pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u64", obj)
                    if ok_m and model_hash_matches(got_model, pp.model_hash64) then
                        local parts = attached_parts[pp.veh]
                        if parts == nil then
                            parts = {}
                            attached_parts[pp.veh] = parts
                        end
                        local pose = last_part_poses[pp.veh] or {
                            wing_l_roll_rad = 0.0,
                            wing_r_roll_rad = 0.0,
                            fins_l_dx = Sim.lerp(-0.14, 0.18, state.fin_retract),
                            fins_r_dx = Sim.lerp(0.14, -0.18, state.fin_retract),
                        }
                        if attach_part_transform(obj, pp.veh, pp.part_name, pose) then
                            (parts :: { [string]: string })[pp.part_name] = obj
                            local pmodels = attached_part_models[pp.veh]
                            if pmodels == nil then
                                pmodels = {}
                                attached_part_models[pp.veh] = pmodels
                            end
                            pmodels[pp.part_name] = pp.model_name
                            if pp.part_name == "wing_l" or pp.part_name == "wing_r" or pp.part_name == "fins_l" or pp.part_name == "fins_r" then
                                last_part_poses[pp.veh] = nil
                            end
                            pending_part = nil
                            emit_action("part_attached", pp.model_name)
                        end
                        return
                    end
                end
            end
        end
        return
    end

    if pending_shell ~= nil or current_veh == nil or not converted_bikes[current_veh] then
        return
    end
    if attached_shells[current_veh] == nil then
        return
    end
    local parts = attached_parts[current_veh]
    local pmodels = attached_part_models[current_veh]
    for _, pname in ipairs(PART_ORDER) do
        local mname = resolve_part_model(pname)
        local existing_p = if parts ~= nil then (parts :: { [string]: string? })[pname] else nil
        local cur_m = if pmodels ~= nil then pmodels[pname] else nil
        if existing_p ~= nil and entity_exists(existing_p) and (mname == nil or (cur_m ~= nil and cur_m ~= mname)) then
            detach_single_part(current_veh, pname)
            existing_p = nil
        end
        if mname ~= nil and (existing_p == nil or not entity_exists(existing_p)) then
            local mhash = vise.mm3_64(mname)
            local ok_v, valid = pcall(vise.native.call, "STREAMING::IS_MODEL_VALID", "u64->b", mhash)
            if ok_v and valid == true then
                local ok_c, bx, by, bz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", current_veh, true)
                if ok_c then
                    pcall(vise.native.call, "STREAMING::REQUEST_MODEL", "u64->", mhash)
                    pending_part = {
                        veh = current_veh,
                        part_name = pname,
                        model_name = mname,
                        model_hash64 = mhash,
                        x = bx,
                        y = by,
                        z = bz + 0.35,
                        phase = "requesting",
                        ticks_waited = 0,
                    }
                    return
                end
            end
        end
    end
end

local function restore_all(reason: string)
    close_wheel(false, nil, nil)
    wheel_cancelled = false
    tab_was_down = false
    tab_hold_s = 0.0
    stop_engine_audio()
    stop_boost()
    Ptfx.stop_all()
    was_riding_oppressor = false
    detach_all_shells()
    local ped = if vise.native.available() then get_player_ped() else nil
    if active_bike ~= nil then
        restore_vehicle_physics(active_bike, ped)
    end
    for veh, _ in pairs(converted_bikes) do
        restore_vehicle_physics(veh, ped)
    end
    converted_bikes = {}
    parked_anchors = {}
    active_bike = nil
    attached_part_models = {}
    state.smoke_active_s = 0.0
    state.jet_heat = 0.0
    state.flight_active = false
    state.airborne = false
    state.wings_deployed = false
    state.fin_retract = 1.0
    state.flight_yaw_rad = nil
    state.wall_active = false
    state.inverted = false
    state.invert_hold_s = 0.0
    state.invert_grace_s = 0.0
    state.weapon_cooldown_s = 0.0
    state.weapon_mode = Sim.allowed_weapons(cfg.weapon_loadout)[1]
    wheel_block_rb = false
    wheel_block_e = false
    wheel_block_lmb = false
    set_rider_stunt_protection(ped, false)
    Sim.clear_lock(state)
    last_ridden_bike = nil
    state.missiles = {}
    state.cm_fx = {}
    ui_cm_fx_points = {}
    pending_spawn = nil
    ui_status_text = "Restored (" .. reason .. ")"
    emit_action("restore", reason)
    vise.log("oppressor_mk2: restored bike gravity & defaults (" .. reason .. ")")
end

vise.on_unload(function(reason: string)
    close_wheel(false, nil, nil)
    wheel_cancelled = false
    tab_was_down = false
    tab_hold_s = 0.0
    stop_engine_audio()
    stop_boost()
    was_riding_oppressor = false
    if reason == "reload" or reason == "removed" then
        if reason == "removed" then
            Ptfx.stop_all()
            detach_all_shells()
        end
        local ped = if vise.native.available() then get_player_ped() else nil
        if active_bike ~= nil and not state.flight_active then
            restore_vehicle_physics(active_bike, ped)
        elseif reason == "removed" and active_bike ~= nil then
            restore_vehicle_physics(active_bike, ped)
        end
    end
end)

local function resolve_spawn_model(): (string, string)
    local addon_hash = vise.mm3_64(ADDON_MODEL)
    local ok_v, valid = pcall(vise.native.call, "STREAMING::IS_MODEL_VALID", "u64->b", addon_hash)
    if ok_v and valid == true then
        return ADDON_MODEL, addon_hash
    end
    local fallback = cfg.fallback_model
    return fallback, vise.mm3_64(fallback)
end

local function begin_spawn(ped: string)
    local ok_c, px, py, pz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local ok_h, heading = pcall(vise.native.call, "ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
    if not ok_c then
        ui_status_text = "Spawn failed: no player coords"
        return
    end
    local h_rad = if ok_h and type(heading) == "number" then heading else 0.0
    local sx = px - math.sin(h_rad) * 3.5
    local sy = py + math.cos(h_rad) * 3.5
    local sz = pz + 0.5

    local model_name, model_hash64 = resolve_spawn_model()
    pcall(vise.native.call, "STREAMING::REQUEST_MODEL", "u64->", model_hash64)
    pcall(vise.native.call, "STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", sx, sy, sz)

    pending_spawn = {
        model_name = model_name,
        model_hash64 = model_hash64,
        x = sx,
        y = sy,
        z = sz,
        heading_rad = h_rad,
        phase = "streaming",
        ticks_waited = 0,
    }
    ui_status_text = "Spawning " .. model_name .. "..."
    vise.log("oppressor_mk2: requested model " .. model_name .. " (" .. model_hash64 .. ")")
end

local function step_pending_spawn(ped: string)
    local sp = pending_spawn
    if sp == nil then
        return
    end
    sp.ticks_waited += 1
    if sp.ticks_waited > 240 then
        pcall(vise.native.call, "STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", sp.model_hash64)
        pending_spawn = nil
        ui_status_text = "Spawn timeout"
        vise.log("oppressor_mk2: spawn timed out for " .. sp.model_name)
        return
    end

    if sp.phase == "streaming" then
        local ok_l, loaded = pcall(vise.native.call, "STREAMING::HAS_MODEL_LOADED", "u64->b", sp.model_hash64)
        if ok_l and loaded == true then
            sp.phase = "submitting"
        else
            return
        end
    end

    if sp.phase == "submitting" then
        local ok_c, status = pcall(
            vise.native.call,
            "VISE::_CREATE_VEHICLE",
            "u64,v3,f32->i32",
            sp.model_hash64,
            sp.x,
            sp.y,
            sp.z,
            sp.heading_rad
        )
        if ok_c and status == 1 then
            sp.phase = "finding"
        elseif ok_c and status == 0 then
            -- Queue busy: retry on next tick
            return
        else
            pcall(vise.native.call, "STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", sp.model_hash64)
            pending_spawn = nil
            ui_status_text = "Spawn refused"
            vise.log("oppressor_mk2: VISE::_CREATE_VEHICLE refused (" .. tostring(status) .. ")")
            return
        end
    end

    if sp.phase == "finding" then
        local found_veh: string? = nil
        local ok_f, veh = pcall(
            vise.native.call,
            "VEHICLE::GET_CLOSEST_VEHICLE",
            "v3,f32,u64,i32->h",
            sp.x,
            sp.y,
            sp.z,
            18.0,
            sp.model_hash64,
            71
        )
        if ok_f and entity_exists(veh) then
            found_veh = veh
        elseif sp.ticks_waited >= 10 then
            local ok_any, any_veh = pcall(
                vise.native.call,
                "VEHICLE::GET_CLOSEST_VEHICLE",
                "v3,f32,u64,i32->h",
                sp.x,
                sp.y,
                sp.z,
                18.0,
                ZERO_U64,
                71
            )
            if ok_any and entity_exists(any_veh) then
                if is_vehicle_model_name(any_veh, sp.model_name) or (sp.ticks_waited >= 15 and not converted_bikes[any_veh]) then
                    found_veh = any_veh
                end
            end
        end

        if found_veh ~= nil then
            pcall(vise.native.call, "STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", sp.model_hash64)
            converted_bikes[found_veh] = true
            active_bike = found_veh
            mount_grace_ticks = 45
            ui_active_model = sp.model_name
            configure_oppressor_bike(found_veh, ped)
            pcall(vise.native.call, "TASK::TASK_WARP_PED_INTO_VEHICLE", "h,h,i32->", ped, found_veh, -1)
            state.flight_active = true
            pcall(vise.native.call, "VEHICLE::SET_VEHICLE_GRAVITY", "h,b->", found_veh, false)
            pending_spawn = nil
            ui_status_text = "Oppressor Mk II ready (" .. sp.model_name .. ")"
            emit_action("spawn", sp.model_name)
            vise.log("oppressor_mk2: spawned & mounted " .. sp.model_name)
            if sp.model_name ~= ADDON_MODEL then
                begin_attach_shell(found_veh)
            end
        end
    end
end

local function probe_surface(x: number, y: number, z: number): (number?, number, number, number, boolean)
    local surf_z: number? = nil
    local snx, sny, snz = 0.0, 0.0, 1.0
    local is_water = false

    buffer.writef32(buf_ground_norm, 0, 0.0)
    buffer.writef32(buf_ground_norm, 4, 0.0)
    buffer.writef32(buf_ground_norm, 8, 1.0)
    local ok_g, hit = pcall(
        vise.native.call,
        "MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD",
        "v3,buf,buf->b",
        x,
        y,
        z + 2.0,
        buf_ground_z,
        buf_ground_norm
    )
    if ok_g and hit == true then
        local gz = buffer.readf32(buf_ground_z, 0)
        if gz == gz and gz > -200.0 and gz < 4000.0 then
            surf_z = gz
            local rx = buffer.readf32(buf_ground_norm, 0)
            local ry = buffer.readf32(buf_ground_norm, 4)
            local rz = buffer.readf32(buf_ground_norm, 8)
            if rx == rx and ry == ry and rz == rz and rz > 0.45 then
                local nlen = math.sqrt(rx * rx + ry * ry + rz * rz)
                if nlen > 0.5 then
                    snx = rx / nlen
                    sny = ry / nlen
                    snz = rz / nlen
                end
            end
        end
    end
    if surf_z == nil then
        local ok_a, approx_z = pcall(vise.native.call, "PATH::GET_APPROX_HEIGHT_FOR_POINT", "f32,f32->f32", x, y)
        if ok_a and type(approx_z) == "number" and approx_z == approx_z and approx_z > -150.0 and approx_z < 2000.0 then
            surf_z = approx_z
        end
    end

    local ok_w, hit_w = pcall(vise.native.call, "WATER::GET_WATER_HEIGHT", "v3,buf->b", x, y, z + 2.0, buf_water_z)
    if ok_w and hit_w == true then
        local wz = buffer.readf32(buf_water_z, 0)
        if wz == wz and wz > -200.0 and wz < 2000.0 and (surf_z == nil or wz > surf_z) then
            surf_z = wz
            snx, sny, snz = 0.0, 0.0, 1.0
            is_water = true
        end
    end

    return surf_z, snx, sny, snz, is_water
end

local function probe_ground_z(x: number, y: number, z: number): number?
    local sz = probe_surface(x, y, z)
    return sz
end

local function probe_wall_surface(veh: string, bx: number, by: number, bz: number, yaw_rad: number): Sim.WallProbe?
    if not cfg.wall_hover then
        return nil
    end
    local dx: number
    local dy: number
    local max_dist: number
    if state.wall_active then
        dx = -state.wall_nx
        dy = -state.wall_ny
        max_dist = 4.5
    else
        dx = -math.sin(yaw_rad)
        dy = math.cos(yaw_rad)
        max_dist = 3.2
    end
    local tx = bx + dx * max_dist
    local ty = by + dy * max_dist
    local ok_s, handle = pcall(
        vise.native.call,
        "SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
        "v3,v3,i32,h,i32->i32",
        bx,
        by,
        bz,
        tx,
        ty,
        bz,
        1,
        veh,
        4
    )
    if not ok_s or type(handle) ~= "number" or handle == 0 then
        return nil
    end
    buffer.writei32(buf_st_hit, 0, 0)
    local ok_r, status = pcall(
        vise.native.call,
        "SHAPETEST::GET_SHAPE_TEST_RESULT",
        "i32,buf,buf,buf,buf,b->u32",
        handle,
        buf_st_hit,
        buf_st_end,
        buf_st_norm,
        buf_st_ent,
        false
    )
    if not ok_r or status ~= 2 or buffer.readi32(buf_st_hit, 0) == 0 then
        return nil
    end
    local ex = buffer.readf32(buf_st_end, 0)
    local ey = buffer.readf32(buf_st_end, 4)
    local ez = buffer.readf32(buf_st_end, 8)
    local nx = buffer.readf32(buf_st_norm, 0)
    local ny = buffer.readf32(buf_st_norm, 4)
    local nz = buffer.readf32(buf_st_norm, 8)
    if ex ~= ex or ey ~= ey or ez ~= ez or nx ~= nx or ny ~= ny or nz ~= nz then
        return nil
    end
    if math.abs(nz) >= 0.35 or math.sqrt(nx * nx + ny * ny) < 0.85 then
        return nil
    end
    local dist = Sim.vec3_len(ex - bx, ey - by, ez - bz)
    if dist < 0.25 or dist > max_dist then
        return nil
    end
    return { dist = dist, nx = nx, ny = ny, nz = nz }
end

local function step_parked_oppressors(ped: string, current_veh: string?, step_dt: number)
    local riding_any = current_veh ~= nil and converted_bikes[current_veh] == true
    local park_pose: Sim.WingPose = if riding_any
        then {
            wing_l_roll_rad = 0.0,
            wing_r_roll_rad = 0.0,
            fins_l_dx = if cfg.animated_wings then 0.18 else 0.0,
            fins_r_dx = if cfg.animated_wings then -0.18 else 0.0,
        }
        else Sim.step_wing_anim(state, cfg, step_dt, false, false, 0.0, false, false, 0.0)

    local entering_bike: string? = nil
    local ok_ent, raw_ent = pcall(vise.native.call, "PED::GET_VEHICLE_PED_IS_ENTERING", "h,b->h", ped, false)
    if ok_ent and vise.native.handle_valid(raw_ent) then
        entering_bike = raw_ent
    end

    for veh, is_conv in pairs(converted_bikes) do
        if not is_conv then
            continue
        end
        if veh == current_veh or (entering_bike ~= nil and veh == entering_bike) or (veh == active_bike and mount_grace_ticks > 0) then
            if parked_anchors[veh] ~= nil then
                unfreeze_parked_bike(veh)
            end
            continue
        end
        if not entity_exists(veh) then
            converted_bikes[veh] = nil
            parked_anchors[veh] = nil
            continue
        end

        local sh = attached_shells[veh]
        if sh ~= nil and entity_exists(sh) then
            pcall(vise.native.call, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", veh, true)
            pcall(vise.native.call, "ENTITY::SET_ENTITY_ALPHA", "h,i32,b->", veh, 0, false)
            pcall(vise.native.call, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", sh, true)
        end
        Ptfx.stop_vehicle(veh)
        apply_wing_pose_to_bike(veh, park_pose, false)

        pcall(vise.native.call, "VEHICLE::SET_VEHICLE_GRAVITY", "h,b->", veh, false)
        local ok_pos, px, py, pz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, true)
        local ok_hdg, hdg = pcall(vise.native.call, "ENTITY::GET_ENTITY_HEADING", "h->f32", veh)
        if ok_pos then
            local yaw = if ok_hdg then hdg else 0.0
            local anc = parked_anchors[veh]
            if anc == nil then
                anc = { x = px, y = py, z = pz, yaw = yaw, frozen = false }
                parked_anchors[veh] = anc
            end

            local gz = probe_ground_z(anc.x, anc.y, anc.z)
            local park_z = if gz ~= nil then (gz + 0.56) else anc.z
            if anc.z > park_z + 0.03 then
                anc.z = math.max(park_z, anc.z - Sim.clamp((anc.z - park_z) * 3.5, 0.9, 4.5) * step_dt)
            elseif anc.z < park_z - 0.03 then
                anc.z = math.min(park_z, anc.z + Sim.clamp((park_z - anc.z) * 4.0, 0.6, 2.2) * step_dt)
            else
                anc.z = park_z
            end

            local drifted = math.abs(px - anc.x) > 0.01 or math.abs(py - anc.y) > 0.01 or math.abs(pz - anc.z) > 0.02
            if not anc.frozen or drifted then
                pcall(vise.native.call, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", veh, anc.x, anc.y, anc.z, false, false, false, 0.0)
            end
            -- Rotate FIRST, then zero velocity (SET_ENTITY_ROTATION zeroes velocity)
            pcall(vise.native.call, "ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", veh, 0.0, 0.0, anc.yaw, ROT_ORDER_ZYX, false)
            pcall(vise.native.call, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", veh, 0.0, 0.0, 0.0)

            if math.abs(anc.z - park_z) <= 0.035 and not anc.frozen then
                pcall(vise.native.call, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", veh, true)
                anc.frozen = true
            end
        end
    end
end

local function is_live_target(ent: string): boolean
    if not entity_exists(ent) then
        return false
    end
    local ok, dead = pcall(vise.native.call, "ENTITY::IS_ENTITY_DEAD", "h->b", ent)
    return ok and dead == false
end

local function eligible_ped(rider: string, target: string, occupant: boolean): boolean
    if target == rider or not is_live_target(target) then
        return false
    end
    local ok_player, player = pcall(vise.native.call, "PED::IS_PED_A_PLAYER", "h->b", target)
    if not ok_player then
        return false
    end
    if player then
        return occupant -- never acquire a player on foot
    end
    if not occupant then
        local ok_seated, seated = pcall(vise.native.call, "PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", target, false, false, false)
        if not ok_seated or seated then
            return false -- aim at the vehicle, not a second target inside it
        end
    end

    local ok_fight, fighting = pcall(vise.native.call, "PED::IS_PED_IN_COMBAT", "h,h->b", target, rider)
    if ok_fight and fighting == true then
        return true
    end
    local ok_cop, cop = pcall(vise.native.call, "PED::_IS_PED_A_COP", "h->b", target)
    if ok_cop and cop then
        -- In 1.0.2.1 the wanted level takes the rider's Ped handle.
        local ok_wanted, wanted = pcall(vise.native.call, "PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", rider)
        return ok_wanted and type(wanted) == "number" and wanted > 0
    end
    local ok_rel, relation = pcall(vise.native.call, "PED::GET_RELATIONSHIP_BETWEEN_PEDS", "h,h->i32", target, rider)
    return ok_rel and relation == 5 -- HATE, not merely DISLIKE
end

local function eligible_target(rider: string, target: string, kind: Sim.TargetKind): boolean
    if kind == "ped" then
        return eligible_ped(rider, target, false)
    end
    if target == rider or not is_live_target(target) then
        return false
    end
    local ok_driver, driver = pcall(vise.native.call, "VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", target, -1)
    if ok_driver and eligible_ped(rider, driver, true) then
        return true
    end
    local ok_count, count = pcall(vise.native.call, "VEHICLE::GET_VEHICLE_NUMBER_OF_PASSENGERS", "h->i32", target)
    if not ok_count or type(count) ~= "number" or count <= 0 then
        return false
    end
    local ok_max, capacity = pcall(vise.native.call, "VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", target)
    if ok_max and type(capacity) == "number" then
        -- Passenger seats need not be contiguous. The verified range is 0..14.
        for seat = 0, math.min(capacity, 15) - 1 do
            local ok, passenger = pcall(vise.native.call, "VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", target, seat)
            if ok and eligible_ped(rider, passenger, true) then
                return true
            end
        end
    end
    return false
end

local function scan_lockon_candidates(
    ped: string,
    bike: string,
    bx: number,
    by: number,
    bz: number,
    fx: number,
    fy: number,
    fz: number
): { Sim.LockCandidate }
    local candidates: { Sim.LockCandidate } = {}
    if state.weapon_mode ~= "HOMING" then
        return candidates
    end
    local seen: { [string]: boolean } = {}
    seen[bike] = true
    seen[ped] = true

    local function consider(target: string, kind: Sim.TargetKind)
        if not vise.native.handle_valid(target) or seen[target] then
            return
        end
        seen[target] = true
        if not eligible_target(ped, target, kind) then
            return
        end
        local ok_c, tx, ty, tz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", target, true)
        if not ok_c then
            return
        end
        local ok_sv, vx, vy, vz = pcall(vise.native.call, "ENTITY::GET_ENTITY_SPEED_VECTOR", "h,b->v3", target, false)
        table.insert(candidates, {
            handle = target,
            x = tx,
            y = ty,
            z = tz + (if kind == "vehicle" then 0.6 else 0.5),
            vx = if ok_sv then vx else 0.0,
            vy = if ok_sv then vy else 0.0,
            vz = if ok_sv then vz else 0.0,
            kind = kind,
        })
    end

    -- Random probes can return different traffic every frame. Recheck the
    -- current target first, still subject to eligibility, range and cone.
    if state.lock_target ~= nil then
        consider(state.lock_target.handle, state.lock_target.kind)
    end

    local probe_dists = { 50.0, 130.0, 235.0 }
    local probe_radii = { 55.0, 85.0, 110.0 }

    for i, dist in ipairs(probe_dists) do
        local px = bx + fx * dist
        local py = by + fy * dist
        local pz = bz + fz * dist
        local radius = probe_radii[i]

        local ok_v, veh = pcall(
            vise.native.call,
            "VEHICLE::GET_RANDOM_VEHICLE_IN_SPHERE",
            "v3,f32,u64,i32->h",
            px,
            py,
            pz,
            radius,
            ZERO_U64,
            0
        )
        if ok_v then
            consider(veh, "vehicle")
        end

        local ok_p, found_ped = pcall(
            vise.native.call,
            "PED::GET_CLOSEST_PED",
            "v3,f32,b,b,buf,b,b,b,b->b",
            px,
            py,
            pz,
            radius * 0.65,
            true,
            true,
            buf_closest_ped,
            false,
            true,
            false,
            false
        )
        if ok_p and found_ped == true then
            consider(buffer.readstring(buf_closest_ped, 0, 16), "ped")
        end
    end

    return candidates
end

local function compute_manual_aim_dir(bx: number, by: number, bz: number, fx: number, fy: number, fz: number): (number, number, number, number, number)
    local ok_cc, cam_x, cam_y, cam_z = pcall(vise.native.call, "CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local ok_cr, cam_rx, _cam_ry, cam_rz = pcall(vise.native.call, "CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", ROT_ORDER_ZYX)
    if ok_cc and ok_cr then
        local cfx, cfy, cfz = Sim.forward_from_rot(cam_rx, cam_rz)
        local cam_dot = cfx * fx + cfy * fy + cfz * fz
        if cam_dot > 0.25 then
            local ax = cam_x + cfx * 120.0
            local ay = cam_y + cfy * 120.0
            local az = cam_z + cfz * 120.0
            local dfx, dfy, dfz = Sim.vec3_normalize(ax - bx, ay - by, az - bz)
            return dfx, dfy, dfz, 0.5, 0.5
        end
    end

    local ok_sc, on_screen = pcall(
        vise.native.call,
        "GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD",
        "v3,buf,buf->b",
        bx + fx * 100.0,
        by + fy * 100.0,
        bz + fz * 100.0,
        buf_screen_x,
        buf_screen_y
    )
    if ok_sc and on_screen == true then
        local sx = buffer.readf32(buf_screen_x, 0)
        local sy = buffer.readf32(buf_screen_y, 0)
        if sx == sx and sy == sy and sx >= 0.0 and sx <= 1.0 and sy >= 0.0 and sy <= 1.0 then
            return fx, fy, fz, sx, sy
        end
    end
    return fx, fy, fz, 0.5, 0.5
end

local function fire_active_weapon(ped: string, bike: string, yaw_rad: number, bx: number, by: number, bz: number, fx: number, fy: number, fz: number, bvx: number, bvy: number, bvz: number)
    if state.weapon_mode == "UNARMED" then
        return
    end
    if state.weapon_mode == "STANDARD_MG" then
        if state.weapon_cooldown_s > 0.0 then
            return
        end
        state.weapon_cooldown_s = cfg.standard_mg_cooldown_s
        state.mg_barrel_toggle = not state.mg_barrel_toggle
        local rx, ry, _ = Sim.right_from_yaw(yaw_rad)
        local lat = if state.mg_barrel_toggle then 0.12 else -0.12
        local sx = bx + fx * 1.45 + rx * lat
        local sy = by + fy * 1.45 + ry * lat
        local sz = bz + fz * 1.45 + 0.35
        local range = 110.0
        local ex = sx + fx * range
        local ey = sy + fy * range
        local ez = sz + fz * range

        pcall(
            vise.native.call,
            "MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS",
            "v3,v3,i32,b,u32,h,b,f32,b->",
            sx,
            sy,
            sz,
            ex,
            ey,
            ez,
            45,
            false,
            WEAPON_MINIGUN_HASH,
            ped,
            true,
            260.0,
            false
        )
        emit_action("fire_standard_mg", "Standard MG")
        return
    end

    if state.weapon_mode == "EXPLOSIVE_MG" then
        if state.weapon_cooldown_s > 0.0 then
            return
        end
        state.weapon_cooldown_s = cfg.mg_cooldown_s
        state.mg_barrel_toggle = not state.mg_barrel_toggle
        local rx, ry, _ = Sim.right_from_yaw(yaw_rad)
        local lat = if state.mg_barrel_toggle then 0.14 else -0.14
        local sx = bx + fx * 1.8 + rx * lat
        local sy = by + fy * 1.8 + ry * lat
        local sz = bz + fz * 1.8 + 0.25
        local range = 150.0
        local ex = sx + fx * range
        local ey = sy + fy * range
        local ez = sz + fz * range

        pcall(
            vise.native.call,
            "MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS",
            "v3,v3,i32,b,u32,h,b,f32,b->",
            sx,
            sy,
            sz,
            ex,
            ey,
            ez,
            140,
            false,
            WEAPON_MINIGUN_HASH,
            ped,
            true,
            260.0,
            false
        )
        -- Real 150m LOS impact probe for explosive rounds (falls back to lock_target if aimed near a locked target)
        local has_impact = false
        local ix, iy, iz = ex, ey, ez
        local ok_s, handle = pcall(
            vise.native.call,
            "SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
            "v3,v3,i32,h,i32->i32",
            sx,
            sy,
            sz,
            ex,
            ey,
            ez,
            31,
            bike,
            4
        )
        if ok_s and type(handle) == "number" and handle ~= 0 then
            buffer.writei32(buf_st_hit, 0, 0)
            local ok_r, status = pcall(
                vise.native.call,
                "SHAPETEST::GET_SHAPE_TEST_RESULT",
                "i32,buf,buf,buf,buf,b->u32",
                handle,
                buf_st_hit,
                buf_st_end,
                buf_st_norm,
                buf_st_ent,
                false
            )
            if ok_r and status == 2 and buffer.readi32(buf_st_hit, 0) ~= 0 then
                local hx = buffer.readf32(buf_st_end, 0)
                local hy = buffer.readf32(buf_st_end, 4)
                local hz = buffer.readf32(buf_st_end, 8)
                if hx == hx and hy == hy and hz == hz then
                    ix, iy, iz = hx, hy, hz
                    has_impact = true
                end
            end
        end
        if not has_impact and state.lock_target ~= nil then
            ix, iy, iz = state.lock_target.x, state.lock_target.y, state.lock_target.z
            has_impact = true
        end
        if has_impact then
            pcall(
                vise.native.call,
                "FIRE::ADD_OWNED_EXPLOSION",
                "h,v3,i32,f32,b,b,f32->",
                ped,
                ix,
                iy,
                iz,
                EXP_TAG_VEHICLE_BULLET,
                0.85,
                true,
                false,
                0.25
            )
        end
        emit_action("fire_mg", "Explosive MG")
        return
    end

    local is_homing = state.weapon_mode == "HOMING"
    local target_handle: string? = nil
    local fire_fx, fire_fy, fire_fz = fx, fy, fz

    if is_homing and state.lock_state == "LOCKED" and state.lock_target ~= nil then
        target_handle = state.lock_target.handle
        local lead = Sim.compute_lead_point({ x = bx, y = by, z = bz }, state.lock_target, cfg.missile_speed_mps)
        fire_fx, fire_fy, fire_fz = Sim.vec3_normalize(lead.x - bx, lead.y - by, lead.z - bz)
    end

    local prx, pry, _ = Sim.right_from_yaw(yaw_rad)
    local pod_lat = if state.missile_pod_toggle then 0.28 else -0.28
    local ok_m = Sim.spawn_missile(
        state,
        cfg,
        { x = bx + prx * pod_lat, y = by + pry * pod_lat, z = bz },
        { x = fire_fx, y = fire_fy, z = fire_fz },
        { x = bvx, y = bvy, z = bvz },
        target_handle,
        is_homing
    )
    if ok_m then
        play_sfx(SFX_MISSILE)
        ui_status_text = if is_homing and target_handle ~= nil
            then "Missile away (LOCKED)"
            else "Missile away"
        emit_action("fire_missile", state.weapon_mode)
    elseif not cfg.infinite_missiles and state.missiles_ammo <= 0 then
        play_empty_sfx()
        ui_status_text = "No missiles! (Press R to reload)"
    end
end

local function step_world_missiles(ped: string, bike: string?, step_dt: number)
    if #state.missiles == 0 then
        return
    end
    local target_positions: { [string]: Sim.Vec3 } = {}
    local ground_heights: { [number]: number } = {}

    for _, m in ipairs(state.missiles) do
        local target = m.target_handle
        if m.homing and target ~= nil and target_positions[target] == nil then
            if target == bike or m.target_kind == nil or not eligible_target(ped, target, m.target_kind) then
                -- A vacated vehicle or a former enemy must not regain tracking.
                m.homing = false
                m.target_handle = nil
                m.target_kind = nil
            else
                local ok_c, tx, ty, tz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", target, true)
                if ok_c then
                    target_positions[target] = { x = tx, y = ty, z = tz + 0.5 }
                end
            end
        end
        local gz = probe_ground_z(m.x, m.y, m.z)
        if gz ~= nil then
            ground_heights[m.id] = gz
        end
    end

    local detonations, trails = Sim.step_missiles(state, cfg, step_dt, target_positions, ground_heights)
    for _, tr in ipairs(trails) do
        pcall(vise.native.call, "FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", tr.x, tr.y, tr.z, EXP_TAG_FLARE, 0.0, false, false, 0.0)
    end
    for _, det in ipairs(detonations) do
        pcall(
            vise.native.call,
            "FIRE::ADD_OWNED_EXPLOSION",
            "h,v3,i32,f32,b,b,f32->",
            ped,
            det.x,
            det.y,
            det.z,
            EXP_TAG_ROCKET,
            1.25,
            true,
            false,
            0.6
        )
    end
end

local function step_world_countermeasures(step_dt: number, riding_bike: string?)
    ui_cm_fx_points = {}
    if state.smoke_active_s > 0.0 and riding_bike ~= nil then
        smoke_fx_accum_s += step_dt
        if smoke_fx_accum_s >= 0.14 then
            smoke_fx_accum_s = 0.0
            local ok_s, sx, sy, sz = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", riding_bike, 0.0, -1.65, 0.15)
            if ok_s then
                state.smoke_cycle_idx += 1
                pcall(vise.native.call, "FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", sx, sy, sz, EXP_TAG_EXTINGUISHER_POWDER, 1.0, false, false, 0.0)
                local sr, sg, sb = Sim.smoke_rgb(cfg, state)
                pcall(vise.native.call, "GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", sx, sy, sz, sr, sg, sb, 6.5, 60.0)
            end
        end
    else
        smoke_fx_accum_s = 0.0
    end
    if #state.cm_fx == 0 then
        return
    end

    local ok_cam, cam_x, cam_y, cam_z = pcall(vise.native.call, "CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local puffs = Sim.step_countermeasure_fx(state, step_dt)
    for _, pf in ipairs(puffs) do
        local exp_tag = if pf.kind == "FLARES" then EXP_TAG_FLARE else EXP_TAG_EXTINGUISHER_POWDER
        pcall(vise.native.call, "FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", pf.x, pf.y, pf.z, exp_tag, 1.0, false, false, 0.0)
    end

    for _, fx in ipairs(state.cm_fx) do
        local fade = Sim.clamp(1.0 - (fx.age_s / fx.max_age_s), 0.0, 1.0)
        if fx.kind == "FLARES" then
            pcall(vise.native.call, "GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", fx.x, fx.y, fx.z, 255, 85, 22, 18.0, 160.0 * fade)
        elseif fx.kind == "SMOKE" then
            local sr, sg, sb = Sim.smoke_rgb(cfg, state)
            pcall(vise.native.call, "GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", fx.x, fx.y, fx.z, sr, sg, sb, 8.0, 70.0 * fade)
        else
            local shimmer = 0.55 + 0.45 * math.abs(math.sin(fx.age_s * 24.0 + fx.seed))
            pcall(vise.native.call, "GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", fx.x, fx.y, fx.z, 200, 235, 255, 14.0, 115.0 * shimmer * fade)
        end

        local ok_sc, on_screen = pcall(
            vise.native.call,
            "GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD",
            "v3,buf,buf->b",
            fx.x,
            fx.y,
            fx.z,
            buf_screen_x,
            buf_screen_y
        )
        if ok_sc and on_screen == true then
            local sx = buffer.readf32(buf_screen_x, 0)
            local sy = buffer.readf32(buf_screen_y, 0)
            if sx == sx and sy == sy and sx >= 0.0 and sx <= 1.0 and sy >= 0.0 and sy <= 1.0 then
                local dist = if ok_cam
                    then Sim.vec3_len(fx.x - cam_x, fx.y - cam_y, fx.z - cam_z)
                    else 12.0
                table.insert(ui_cm_fx_points, {
                    kind = fx.kind,
                    nx = sx,
                    ny = sy,
                    size = Sim.clamp(220.0 / math.max(3.0, dist), 5.0, 26.0),
                    alpha = fade,
                    seed = fx.seed + fx.age_s * 14.0,
                })
            end
        end
    end
end

local function execute_countermeasures(bike: string)
    if cfg.countermeasure_mode == "NONE" then
        play_empty_sfx()
        ui_status_text = "No countermeasures equipped"
        return
    end
    if state.cm_ammo <= 0 then
        play_empty_sfx()
        ui_status_text = "No countermeasures! (Press R to reload)"
        return
    end
    if state.cm_cooldown_s > 0.0 then
        ui_status_text = string.format("CM recharging (%.1fs)", state.cm_cooldown_s)
        return
    end
    local ok_cm, mode = Sim.deploy_countermeasure(state, cfg)
    if not ok_cm or mode == nil then
        return
    end

    local ok_pos, bx, by, bz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", bike, true)
    local ok_fwd, fx, fy, fz = pcall(vise.native.call, "ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", bike)
    local ok_hdg, hdg_rad = pcall(vise.native.call, "ENTITY::GET_ENTITY_HEADING", "h->f32", bike)
    local ok_sv, vx, vy, vz = pcall(vise.native.call, "ENTITY::GET_ENTITY_SPEED_VECTOR", "h,b->v3", bike, false)
    if ok_pos then
        local fwd_x, fwd_y, fwd_z = if ok_fwd then fx else 0.0, if ok_fwd then fy else 1.0, if ok_fwd then fz else 0.0
        local yaw = if ok_hdg then hdg_rad else 0.0
        local rx, ry, rz = Sim.right_from_yaw(yaw)
        Sim.spawn_countermeasure_fx(
            state,
            mode,
            { x = bx, y = by, z = bz },
            { x = fwd_x, y = fwd_y, z = fwd_z },
            { x = rx, y = ry, z = rz },
            { x = if ok_sv then vx else 0.0, y = if ok_sv then vy else 0.0, z = if ok_sv then vz else 0.0 }
        )
    end

    if mode == "FLARES" then
        local ok_l, lx, ly, lz = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", bike, -1.2, -1.8, 0.25)
        local ok_r, rx, ry, rz = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", bike, 1.2, -1.8, 0.25)
        if ok_l then
            pcall(vise.native.call, "FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", lx, ly, lz, EXP_TAG_FLARE, 1.0, true, false, 0.08)
            pcall(vise.native.call, "FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", lx, ly, lz, EXP_TAG_EXTINGUISHER_POWDER, 1.0, false, false, 0.0)
        end
        if ok_r then
            pcall(vise.native.call, "FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", rx, ry, rz, EXP_TAG_FLARE, 1.0, true, false, 0.08)
            pcall(vise.native.call, "FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", rx, ry, rz, EXP_TAG_EXTINGUISHER_POWDER, 1.0, false, false, 0.0)
        end
        play_sfx(SFX_CM_FLARE)
        ui_status_text = "Flares deployed!"
        trigger_custom_toast("FLARES DEPLOYED", string.format("%d / %d", state.cm_ammo, cfg.max_countermeasures), "icon_flares")
    elseif mode == "SMOKE" then
        local ok_s, sx, sy, sz = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", bike, 0.0, -1.8, 0.15)
        if ok_s then
            pcall(vise.native.call, "FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", sx, sy, sz, EXP_TAG_EXTINGUISHER_POWDER, 1.0, false, false, 0.0)
        end
        play_sfx(SFX_CM_SMOKE)
        local sdef = Sim.smoke_def(cfg.smoke_color)
        ui_status_text = "Smoke screen: " .. sdef.label
        trigger_custom_toast("SMOKE SCREEN ACTIVE", sdef.label, "icon_flares")
    else
        local ok_l, lx, ly, lz = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", bike, -1.2, -2.4, 0.3)
        local ok_r, rx, ry, rz = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", bike, 1.2, -2.4, 0.3)
        if ok_l then
            pcall(vise.native.call, "FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", lx, ly, lz, EXP_TAG_SMOKEGRENADE, 1.0, true, false, 0.06)
            pcall(vise.native.call, "FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", lx, ly, lz, EXP_TAG_EXTINGUISHER_POWDER, 1.0, false, false, 0.0)
        end
        if ok_r then
            pcall(vise.native.call, "FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", rx, ry, rz, EXP_TAG_EXTINGUISHER_POWDER, 1.0, false, false, 0.0)
        end
        play_sfx(SFX_CM_CHAFF)
        ui_status_text = "Chaff jammer active (6s)"
        trigger_custom_toast("CHAFF JAMMER ACTIVE", "LOCK-ON BLOCKED (6s)", "icon_chaff")
    end
    emit_action("countermeasure", mode)
    vise.log("oppressor_mk2: deployed " .. mode)
end

close_wheel = function(commit: boolean, bike: string?, ped: string?)
    local was_open = wheel_open
    local committed_tab = wheel_tab
    local committed_idx = wheel_hover_idx

    restore_wheel_timescale()
    wheel_open = false
    wheel_source = nil
    wheel_cursor_x = 0.0
    wheel_cursor_y = 0.0

    if not was_open then
        return
    end

    if vise.native.available() then
        if vise.input.pad_connected() and vise.input.pad_is_down("RB") then
            wheel_block_rb = true
        end
        if vise.input.is_down("E") then
            wheel_block_e = true
        end
        if vise.input.is_down("LMB") then
            wheel_block_lmb = true
        end
    end
    if not commit or committed_idx < 1 then
        return
    end

    local slots = Sim.build_wheel_slots(committed_tab, cfg, state)
    local slot = slots[committed_idx]
    if slot == nil then
        return
    end

    if committed_tab == "WEAPONS" then
        local chosen = slot.id :: Sim.WeaponMode
        state.weapon_mode = chosen
        if chosen ~= "HOMING" then
            Sim.clear_lock(state)
        end
        menu_dirty = true
        ui_status_text = "Weapon: " .. slot.label
        trigger_weapon_toast(chosen)
        emit_action("weapon_wheel", chosen)
    else
        if slot.id == "DEPLOY_CM" then
            if bike ~= nil then
                execute_countermeasures(bike)
            end
        elseif slot.id == "SWAP_CM" then
            local next_cm = Sim.cycle_countermeasure(cfg)
            pending_save = true
            menu_dirty = true
            ui_status_text = "Countermeasures: " .. next_cm
            trigger_custom_toast("CM: " .. next_cm, string.format("READY (%d/%d)", state.cm_ammo, cfg.max_countermeasures), if next_cm == "CHAFF" then "icon_chaff" else "icon_flares")
            emit_action("cm_mode", next_cm)
        elseif slot.id == "RELOAD" then
            local r_msl = Sim.reload_missiles(state, cfg)
            local r_cm = Sim.reload_countermeasures(state, cfg)
            if r_msl or r_cm then
                ui_status_text = string.format("Reloaded (%d/%d | CM %d/%d)", state.missiles_ammo, cfg.max_missiles, state.cm_ammo, cfg.max_countermeasures)
                emit_action("reload", "ok")
            end
        elseif slot.id == "TOGGLE_FLIGHT" then
            pending_flight_toggle = true
            if ped ~= nil then
                emit_action("wheel_item", "TOGGLE_FLIGHT")
            end
        end
    end
end

-- Cross-script event bindings
vise.events.on("oppressor_mk2:spawn", function()
    pending_trigger_spawn = true
end)
vise.events.on("oppressor_mk2:toggle_convert", function()
    pending_convert_toggle = true
end)
vise.events.on("oppressor_mk2:toggle_flight", function()
    pending_flight_toggle = true
end)
vise.events.on("oppressor_mk2:toggle_aim", function()
    pending_aim_toggle = true
end)
vise.events.on("oppressor_mk2:cycle_loadout", function()
    pending_cycle_loadout = true
end)
vise.events.on("oppressor_mk2:cycle_paint", function()
    pending_cycle_paint_delta = 1
end)
vise.events.on("oppressor_mk2:cycle_wing_color", function()
    pending_cycle_wing_color_delta = 1
end)
vise.events.on("oppressor_mk2:set_paint", function(payload: any)
    if type(payload) == "string" then
        pending_set_paint_id = payload
    elseif type(payload) == "table" and type(payload.id) == "string" then
        pending_set_paint_id = payload.id
    end
end)
vise.events.on("oppressor_mk2:cycle_livery", function()
    pending_cycle_livery_delta = 1
end)
vise.events.on("oppressor_mk2:cycle_armor", function()
    pending_cycle_armor_delta = 1
end)
vise.events.on("oppressor_mk2:cycle_engine", function()
    pending_cycle_engine_delta = 1
end)
vise.events.on("oppressor_mk2:cycle_headlight", function()
    pending_cycle_headlight_delta = 1
end)
vise.events.on("oppressor_mk2:cycle_smoke_color", function()
    pending_cycle_smoke_delta = 1
end)
vise.events.on("oppressor_mk2:toggle_wing_tuck", function()
    cfg.wing_tuck_speed = not cfg.wing_tuck_speed
    pending_save = true
    menu_dirty = true
end)
vise.events.on("oppressor_mk2:fire", function()
    pending_fire = true
end)
vise.events.on("oppressor_mk2:countermeasure", function()
    pending_cm = true
end)
vise.events.on("oppressor_mk2:reload", function()
    pending_reload = true
end)
vise.events.on("vise.mods.restore_all", function()
    pending_restore = true
end)

local function build_vise_menu_json(): string
    local paint_def = Sim.paint_def(cfg.paint_color)
    local liv_def = Sim.livery_def(cfg.livery)
    local armor_lbl = Sim.ARMOR_LABELS[math.floor(Sim.clamp(cfg.armor_level, 0, 5))] or "Stock Armor (0%)"
    local eng_lbl = Sim.ENGINE_LABELS[math.floor(Sim.clamp(cfg.engine_upgrade, 0, 4))] or "Stock Engine (1.00x)"
    local smoke_def = Sim.smoke_def(cfg.smoke_color)
    local hl_def = Sim.headlight_def(cfg.headlight_color)
    local aim_label = if state.weapon_mode == "HOMING" then "AUTO-LOCK (HOMING)" else state.weapon_mode
    local items: { Sim.MenuItemDef } = {
        { id = "spawn", label = "Spawn Oppressor Mk II (End)", description = "Spawn and mount Oppressor Mk II nearby.", kind = "action" },
        { id = "convert", label = "Convert / Revert Bike (F6)", description = "Convert current motorcycle or restore it to stock.", kind = "action" },
        { id = "paint_next", label = "Paint (" .. (paint_def.category or "Classic") .. "): " .. paint_def.label .. " (Next)", description = "Cycle official GTA VI vehicle paints live (75 finishes).", kind = "action" },
        { id = "paint_prev", label = "Paint: Previous Color", description = "Step backward through the 75 Oppressor paints.", kind = "action" },
        { id = "paint_category", label = "Paint Category: " .. (paint_def.category or "Classic"), description = "Jump between Classic, Metallic, Matte, Metals, and Anodized finishes.", kind = "action" },
        { id = "wing_color", label = "Blade / Wing Color: " .. Sim.wing_color_label(cfg.wing_color), description = "Color lower wings and extendable upper aero blades independently or match body paint.", kind = "action" },
        { id = "livery", label = "Livery: " .. liv_def.label, description = "Cycle 3D liveries (None, Dolla Dolla $100 bills, Blue Tartan, Shark, Splatter, Camo, Racing).", kind = "action" },
        { id = "armor", label = "Armor: " .. armor_lbl, description = "Cycle Terrorbyte armor plating reinforcement (0-100%).", kind = "action" },
        { id = "engine", label = "Engine: " .. eng_lbl, description = "Cycle EMS engine tuning (1.00x-1.20x thrust + visible supercharger).", kind = "action" },
        { id = "weapons", label = "Weapons: " .. cfg.weapon_loadout, description = "Terrorbyte weapon workshop preset + swappable nose pods.", kind = "action" },
        { id = "aim_mode", label = "Aim: " .. aim_label, description = "Toggle homing auto-lock vs free-aim / switch weapon mode.", kind = "action" },
        { id = "cm_mode", label = "Countermeasures: " .. cfg.countermeasure_mode, description = "Switch FLARES / CHAFF / SMOKE / NONE.", kind = "action" },
        { id = "smoke_color", label = "Smoke Trail: " .. smoke_def.label, description = "Cycle countermeasure smoke color (11 GTA Online colors + Patriot).", kind = "action" },
        { id = "headlights", label = "Headlights: " .. hl_def.label, description = "Cycle Stock / Xenon / 12 Arena War colored headlights.", kind = "action" },
        { id = "reload", label = "Reload Missiles (R)", description = "Refill the 20-missile magazine.", kind = "action" },
        { id = "wing_tuck_speed", label = "Wing-Tuck 208.7 km/h Air Speed", description = "Hold brake + throttle while airborne to tuck wings and fly at 208.7 km/h.", kind = "toggle", value = cfg.wing_tuck_speed },
        { id = "hover_sink", label = string.format("Mid-Air Hover Sink: %.2f m/s", cfg.air_sink_mps), description = "Cycle slow descent speed when hovering high in mid-air.", kind = "action" },
        { id = "hover_height", label = string.format("Hover Height: %.2f m", cfg.hover_height_m), description = "Cycle ground-cushion target height.", kind = "action" },
        { id = "wall_hover", label = "Wall Hover & Upside-Down", description = "Hover vertically up skyscrapers and peel off into inverted flight.", kind = "toggle", value = cfg.wall_hover },
        { id = "speed_preset", label = "Speed: " .. Sim.speed_preset_label(cfg), description = "Cycle speed profile (GTA Online / Fast / Chill).", kind = "action" },
        { id = "animated_wings", label = "Animated Wings & Fins", description = "Expand wings outward in flight and retract when parked or braking.", kind = "toggle", value = cfg.animated_wings },
        { id = "infinite_missiles", label = "Infinite Missiles", description = "Unlimited Oppressor missile ammo.", kind = "toggle", value = cfg.infinite_missiles },
        { id = "easy_recharge", label = "Easy Boost Recharge", description = "Recharge rocket boost even while holding throttle.", kind = "toggle", value = cfg.easy_recharge },
        { id = "show_hud", label = "Show Oppressor HUD (O)", description = "Toggle bottom-right telemetry & targeting reticle.", kind = "toggle", value = cfg.show_hud },
        { id = "wheel_slowmo", label = "Weapon Wheel Slow-Motion", description = "Slow down time cleanly while choosing weapons on the wheel.", kind = "toggle", value = cfg.wheel_slowmo },
        { id = "use_mph", label = "Use MPH instead of KM/H", description = "Display speed in MPH instead of KM/H.", kind = "toggle", value = cfg.use_mph },
        { id = "invert_pitch", label = "Invert Pitch (Up/Down)", description = "Invert climb/dive controls while flying.", kind = "toggle", value = cfg.invert_pitch },
        { id = "thruster_lights", label = "Thruster Lights & Afterburner", description = "Native Lazer-style jet afterburner PTFX + purple jet / amber boost light.", kind = "toggle", value = cfg.thruster_lights },
        { id = "engine_audio", label = "Real GTA V Engine Audio", description = "Authentic Oppressor Mk II turbine, boost, lock-on and flare WAV audio.", kind = "toggle", value = cfg.engine_audio },
        { id = "use_custom_shell", label = "Use 3D Oppressor Model", description = "Mount Oppressor Mk II 3D model over hidden donor bike.", kind = "toggle", value = cfg.use_custom_shell },
        { id = "fallback_model", label = "Donor Bike: " .. cfg.fallback_model, description = "Cycle base donor motorcycle used on spawn.", kind = "action" },
        { id = "restore_all", label = "Restore All Bikes", description = "Remove Oppressor conversions and restore stock physics.", kind = "action" },
    }
    return Sim.encode_vise_menu_json(MENU_ID, "Oppressor Mk II", "Terrorbyte Workshop, paints, liveries, weapons & flight settings", items)
end

local function sync_vise_menu(force: boolean)
    if type(vise.menu) ~= "table" then
        return
    end
    local json = build_vise_menu_json()
    if force or json ~= menu_last_json then
        local ok, synced = pcall(vise.menu.sync, json)
        if ok and synced == true then
            menu_last_json = json
            menu_dirty = false
        end
    else
        menu_dirty = false
    end
end

local function poll_vise_menu()
    if type(vise.menu) ~= "table" then
        return
    end
    local raw = vise.menu.poll_cmd()
    if type(raw) ~= "string" or #raw == 0 or raw == menu_last_raw then
        return
    end
    menu_last_raw = raw
    local cmd = Sim.parse_vise_menu_cmd(raw)
    if cmd == nil then
        return
    end
    if cmd.session == menu_last_session and cmd.seq <= menu_last_seq then
        return
    end
    menu_last_session = cmd.session
    menu_last_seq = cmd.seq
    if cmd.menu_id ~= MENU_ID then
        return
    end

    local id = cmd.item_id
    if id == "spawn" then
        pending_trigger_spawn = true
    elseif id == "convert" then
        pending_convert_toggle = true
    elseif id == "paint_next" then
        pending_cycle_paint_delta = 1
    elseif id == "paint_prev" then
        pending_cycle_paint_delta = -1
    elseif id == "paint_category" then
        pending_cycle_paint_cat_delta = 1
    elseif id == "wing_color" then
        pending_cycle_wing_color_delta = 1
    elseif id == "livery" then
        pending_cycle_livery_delta = 1
    elseif id == "armor" then
        pending_cycle_armor_delta = 1
    elseif id == "engine" then
        pending_cycle_engine_delta = 1
    elseif id == "smoke_color" then
        pending_cycle_smoke_delta = 1
    elseif id == "headlights" then
        pending_cycle_headlight_delta = 1
    elseif id == "weapons" then
        pending_cycle_loadout = true
    elseif id == "aim_mode" then
        pending_aim_toggle = true
    elseif id == "cm_mode" then
        local next_cm = Sim.cycle_countermeasure(cfg)
        pending_save = true
        menu_dirty = true
        trigger_custom_toast("CM: " .. next_cm, string.format("READY (%d/%d)", state.cm_ammo, cfg.max_countermeasures), if next_cm == "CHAFF" then "icon_chaff" else "icon_flares")
    elseif id == "wing_tuck_speed" and cmd.kind == "toggle" then
        cfg.wing_tuck_speed = cmd.value
        pending_save = true
        menu_dirty = true
    elseif id == "reload" then
        pending_reload = true
    elseif id == "hover_sink" then
        Sim.cycle_air_sink(cfg)
        pending_save = true
        menu_dirty = true
    elseif id == "hover_height" then
        Sim.cycle_hover_height(cfg)
        pending_save = true
        menu_dirty = true
    elseif id == "wall_hover" and cmd.kind == "toggle" then
        cfg.wall_hover = cmd.value
        pending_save = true
        menu_dirty = true
    elseif id == "speed_preset" then
        Sim.cycle_speed_preset(cfg)
        pending_save = true
        menu_dirty = true
    elseif id == "animated_wings" and cmd.kind == "toggle" then
        cfg.animated_wings = cmd.value
        pending_save = true
        menu_dirty = true
    elseif id == "infinite_missiles" and cmd.kind == "toggle" then
        cfg.infinite_missiles = cmd.value
        pending_save = true
        menu_dirty = true
    elseif id == "easy_recharge" and cmd.kind == "toggle" then
        cfg.easy_recharge = cmd.value
        pending_save = true
        menu_dirty = true
    elseif id == "show_hud" and cmd.kind == "toggle" then
        cfg.show_hud = cmd.value
        pending_save = true
        menu_dirty = true
    elseif id == "wheel_slowmo" and cmd.kind == "toggle" then
        cfg.wheel_slowmo = cmd.value
        pending_save = true
        menu_dirty = true
    elseif id == "use_mph" and cmd.kind == "toggle" then
        cfg.use_mph = cmd.value
        pending_save = true
        menu_dirty = true
    elseif id == "invert_pitch" and cmd.kind == "toggle" then
        cfg.invert_pitch = cmd.value
        pending_save = true
        menu_dirty = true
    elseif id == "thruster_lights" and cmd.kind == "toggle" then
        cfg.thruster_lights = cmd.value
        pending_save = true
        menu_dirty = true
    elseif id == "engine_audio" and cmd.kind == "toggle" then
        cfg.engine_audio = cmd.value
        pending_save = true
        menu_dirty = true
    elseif id == "use_custom_shell" and cmd.kind == "toggle" then
        cfg.use_custom_shell = cmd.value
        pending_save = true
        menu_dirty = true
    elseif id == "fallback_model" then
        local idx = 1
        for i, m in ipairs(Sim.FALLBACK_MODELS) do
            if m == cfg.fallback_model then
                idx = i
                break
            end
        end
        cfg.fallback_model = Sim.FALLBACK_MODELS[(idx % #Sim.FALLBACK_MODELS) + 1]
        pending_save = true
        menu_dirty = true
    elseif id == "restore_all" then
        pending_restore = true
    end
end

sync_vise_menu(true)

if vise.native.available() then
    vise.log("oppressor_mk2: ready (End Spawn | F6 Convert | LB/L1 or Hold Tab Wheel | X Flight | E/LS Boost | Space/A Brake | Q Weapon | Tab/RS Aim | RB/LMB Fire | G CM)")
else
    vise.log("oppressor_mk2: loaded in offline mode (natives unavailable)")
end

vise.on_tick(function(dt: number)
    local step_dt = Sim.clamp(if dt > 0.0 then dt else (1.0 / 60.0), 0.001, 0.1)
    Sim.step_timers(state, step_dt)
    if empty_sfx_cooldown_s > 0.0 then
        empty_sfx_cooldown_s = math.max(0.0, empty_sfx_cooldown_s - step_dt)
    end
    if toast_timer_s > 0.0 then
        toast_timer_s = math.max(0.0, toast_timer_s - step_dt)
    end
    poll_vise_menu()

    if pending_save then
        pending_save = false
        save_config(cfg)
        menu_dirty = true
    end

    if vise.input.just_pressed("O") then
        cfg.show_hud = not cfg.show_hud
        vise.storage.set("show_hud", cfg.show_hud)
        menu_dirty = true
    end

    if pending_restore then
        pending_restore = false
        restore_all("restore_all")
    end

    if pending_cycle_loadout then
        pending_cycle_loadout = false
        local next_lo, active_w = Sim.cycle_weapon_loadout(state, cfg)
        save_config(cfg)
        menu_dirty = true
        ui_status_text = "Loadout: " .. next_lo .. " (" .. active_w .. ")"
        emit_action("loadout_cycle", next_lo)
    end

    if pending_set_paint_id ~= nil then
        local pid = pending_set_paint_id
        pending_set_paint_id = nil
        local pdef = Sim.paint_def(pid)
        cfg.paint_color = pdef.id
        save_config(cfg)
        menu_dirty = true
        pending_swap_paint = true
        ui_status_text = "Paint: " .. pdef.label
        emit_action("paint_change", pdef.id)
    end

    if pending_cycle_paint_cat_delta ~= 0 then
        local d = pending_cycle_paint_cat_delta
        pending_cycle_paint_cat_delta = 0
        local pdef = Sim.cycle_paint_category(cfg, d)
        save_config(cfg)
        menu_dirty = true
        pending_swap_paint = true
        ui_status_text = "Paint (" .. (pdef.category or "Classic") .. "): " .. pdef.label
        emit_action("paint_change", pdef.id)
    end

    if pending_cycle_paint_delta ~= 0 then
        local delta = pending_cycle_paint_delta
        pending_cycle_paint_delta = 0
        local next_paint = Sim.cycle_paint_color(cfg, delta)
        save_config(cfg)
        menu_dirty = true
        pending_swap_paint = true
        ui_status_text = "Paint: " .. next_paint.label
        emit_action("paint_change", next_paint.id)
    end

    if pending_cycle_wing_color_delta ~= 0 then
        local delta = pending_cycle_wing_color_delta
        pending_cycle_wing_color_delta = 0
        local next_wing = Sim.cycle_wing_color(cfg, delta)
        save_config(cfg)
        menu_dirty = true
        ui_status_text = "Wing Color: " .. next_wing.label
        emit_action("wing_color_change", next_wing.id)
    end

    if pending_cycle_livery_delta ~= 0 then
        local d = pending_cycle_livery_delta
        pending_cycle_livery_delta = 0
        local liv = Sim.cycle_livery(cfg, d)
        save_config(cfg)
        menu_dirty = true
        pending_swap_paint = true
        ui_status_text = "Livery: " .. liv.label
        emit_action("livery_change", liv.id)
    end

    if pending_cycle_armor_delta ~= 0 then
        local d = pending_cycle_armor_delta
        pending_cycle_armor_delta = 0
        local lvl = Sim.cycle_armor(cfg, d)
        save_config(cfg)
        menu_dirty = true
        ui_status_text = Sim.ARMOR_LABELS[lvl] or "Stock Armor"
        emit_action("armor_change", tostring(lvl))
    end

    if pending_cycle_engine_delta ~= 0 then
        local d = pending_cycle_engine_delta
        pending_cycle_engine_delta = 0
        local lvl = Sim.cycle_engine_upgrade(cfg, d)
        save_config(cfg)
        menu_dirty = true
        ui_status_text = Sim.ENGINE_LABELS[lvl] or "Stock Engine"
        emit_action("engine_change", tostring(lvl))
    end

    if pending_cycle_smoke_delta ~= 0 then
        local d = pending_cycle_smoke_delta
        pending_cycle_smoke_delta = 0
        local sdef = Sim.cycle_smoke_color(cfg, d)
        save_config(cfg)
        menu_dirty = true
        ui_status_text = "Smoke: " .. sdef.label
        emit_action("smoke_change", sdef.id)
    end

    if pending_cycle_headlight_delta ~= 0 then
        local d = pending_cycle_headlight_delta
        pending_cycle_headlight_delta = 0
        local hdef = Sim.cycle_headlight_color(cfg, d)
        save_config(cfg)
        menu_dirty = true
        ui_status_text = "Headlights: " .. hdef.label
        emit_action("headlight_change", hdef.id)
    end

    menu_sync_accum_s += step_dt
    if menu_dirty and menu_sync_accum_s >= 0.25 then
        menu_sync_accum_s = 0.0
        sync_vise_menu(false)
    end

    if not vise.native.available() then
        ui_riding_oppressor = false
        ui_flight_active = state.flight_active
        ui_boost_charge = state.boost_charge
        ui_weapon_mode = state.weapon_mode
        ui_missiles_ammo = state.missiles_ammo
        ui_cm_mode = cfg.countermeasure_mode
        ui_cm_ammo = state.cm_ammo
        return
    end

    local ped = get_player_ped()
    if ped == nil then
        close_wheel(false, nil, nil)
        wheel_cancelled = false
        tab_was_down = false
        tab_hold_s = 0.0
        stop_boost()
        ui_riding_oppressor = false
        ui_wheel_open = false
        ui_wheel_alpha = 0.0
        ui_toast_alpha = 0.0
        return
    end

    if vise.input.just_pressed("END") or pending_trigger_spawn then
        pending_trigger_spawn = false
        begin_spawn(ped)
    end

    local current_veh = get_current_vehicle(ped)

    if pending_spawn ~= nil then
        step_pending_spawn(ped)
    end
    if pending_swap_paint then
        pending_swap_paint = false
        if cfg.use_custom_shell then
            for veh, _ in pairs(attached_shells) do
                if entity_exists(veh) then
                    begin_attach_shell(veh)
                else
                    detach_and_delete_shell(veh)
                end
            end
        end
    end
    if pending_shell ~= nil then
        step_pending_shell()
    end
    step_pending_parts(current_veh)

    if pending_reattach_shell then
        pending_reattach_shell = false
        for veh, obj in pairs(attached_shells) do
            if entity_exists(veh) and entity_exists(obj) then
                attach_shell_to_bike(obj, veh, attached_shell_models[veh])
                local pose = last_part_poses[veh]
                if pose ~= nil then
                    apply_wing_pose_to_bike(veh, pose, true)
                end
            else
                detach_and_delete_shell(veh)
            end
        end
    end

    if not cfg.use_custom_shell then
        for veh, _ in pairs(attached_shells) do
            detach_and_delete_shell(veh)
        end
    end

    -- Convert / revert current motorcycle with F6
    if (vise.input.just_pressed("F6") or pending_convert_toggle) and current_veh ~= nil then
        pending_convert_toggle = false
        if converted_bikes[current_veh] then
            converted_bikes[current_veh] = nil
            if active_bike == current_veh then
                active_bike = nil
            end
            state.flight_active = false
            state.flight_yaw_rad = nil
            state.wall_active = false
            state.inverted = false
            state.invert_hold_s = 0.0
            was_riding_oppressor = false
            close_wheel(false, nil, nil)
            wheel_cancelled = false
            tab_was_down = false
            tab_hold_s = 0.0
            detach_and_delete_shell(current_veh)
            stop_engine_audio()
            restore_vehicle_physics(current_veh, ped)
            ui_status_text = "Reverted to stock bike"
            emit_action("revert", "stock")
            vise.log("oppressor_mk2: reverted bike to stock")
        else
            converted_bikes[current_veh] = true
            active_bike = current_veh
            ui_active_model = "converted"
            configure_oppressor_bike(current_veh, ped)
            state.flight_active = true
            state.flight_yaw_rad = nil
            was_riding_oppressor = true
            holster_tick_counter = 0
            pcall(vise.native.call, "VEHICLE::SET_VEHICLE_GRAVITY", "h,b->", current_veh, false)
            ui_status_text = "Converted to Oppressor Mk II!"
            emit_action("convert", "oppressor")
            vise.log("oppressor_mk2: converted current bike")
            begin_attach_shell(current_veh)
        end
    else
        pending_convert_toggle = false
    end

    -- Dismount guard: allow brief warp grace ticks right after spawning before parking
    if active_bike ~= nil and current_veh == active_bike then
        mount_grace_ticks = 0
    elseif mount_grace_ticks > 0 then
        mount_grace_ticks -= 1
    end

    local riding_oppressor = current_veh ~= nil and converted_bikes[current_veh] == true
    ui_riding_oppressor = riding_oppressor
    local ridden_bike = if riding_oppressor then current_veh else nil
    if last_ridden_bike ~= ridden_bike then
        if last_ridden_bike ~= nil then
            Ptfx.stop_vehicle(last_ridden_bike)
        end
        last_ridden_bike = ridden_bike
        stop_boost()
        Sim.clear_lock(state)
        state.jet_heat = 0.0
        state.speed_limit_mps = nil
        state.airborne = false
        state.altitude_agl = 0.0
        state.flight_yaw_rad = nil
        state.wall_active = false
        state.inverted = false
        state.invert_hold_s = 0.0
    end

    if mount_grace_ticks == 0 and was_riding_oppressor and not riding_oppressor then
        set_rider_stunt_protection(ped, false)
        state.flight_active = false
        state.flight_yaw_rad = nil
        state.wall_active = false
        state.inverted = false
        state.invert_hold_s = 0.0
        state.jet_heat = 0.0
    end

    step_world_missiles(ped, current_veh, step_dt)
    step_world_countermeasures(step_dt, if riding_oppressor then current_veh else nil)
    step_parked_oppressors(ped, current_veh, step_dt)

    if riding_oppressor and current_veh ~= nil and cfg.use_custom_shell and attached_shells[current_veh] == nil and pending_shell == nil then
        if is_shell_model_available() then
            begin_attach_shell(current_veh)
        end
    end

    if not riding_oppressor or current_veh == nil then
        close_wheel(false, nil, nil)
        wheel_cancelled = false
        tab_was_down = false
        tab_hold_s = 0.0
        stop_engine_audio()
        was_riding_oppressor = false
        holster_tick_counter = 0
        -- Recharge boost passively while off the bike
        Sim.step_boost(state, cfg, step_dt, false, false)
        ui_speed_mps = 0.0
        ui_boost_charge = state.boost_charge
        ui_boost_active = false
        ui_flight_active = false
        ui_drive_mode = "GROUND"
        ui_lock_state = "IDLE"
        ui_lock_screen_valid = false
        ui_crosshair_valid = false
        ui_chaff_active_s = state.chaff_active_s
        ui_cm_ammo = state.cm_ammo
        ui_cm_cooldown_s = state.cm_cooldown_s
        ui_wheel_open = false
        ui_wheel_alpha = 0.0
        ui_toast_alpha = 0.0
        return
    end

    local pad_on = vise.input.pad_connected()
    if not pad_on or not vise.input.pad_is_down("RB") then
        wheel_block_rb = false
    end
    if not vise.input.is_down("E") then
        wheel_block_e = false
    end
    if not vise.input.is_down("LMB") then
        wheel_block_lmb = false
    end
    suppress_rider_weapons(ped, pad_on, not was_riding_oppressor)

    if not was_riding_oppressor then
        unfreeze_parked_bike(current_veh)
        state.flight_active = true
        pcall(vise.native.call, "VEHICLE::SET_VEHICLE_GRAVITY", "h,b->", current_veh, false)
        configure_oppressor_bike(current_veh, ped)
        if attached_shells[current_veh] ~= nil then
            pcall(vise.native.call, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", current_veh, true)
            pcall(vise.native.call, "ENTITY::SET_ENTITY_ALPHA", "h,i32,b->", current_veh, 0, false)
        end
        ui_status_text = "Oppressor Mk II Flight / Hover ENGAGED"
    end
    was_riding_oppressor = true
    active_bike = current_veh

    -- Flight mode toggle (X or controller Y/TRIANGLE if wanted via menu/event)
    if vise.input.just_pressed("X") or pending_flight_toggle then
        pending_flight_toggle = false
        state.flight_active = not state.flight_active
        state.flight_yaw_rad = nil
        pcall(vise.native.call, "VEHICLE::SET_VEHICLE_GRAVITY", "h,b->", current_veh, not state.flight_active)
        if state.flight_active then
            configure_oppressor_bike(current_veh, ped)
            ui_status_text = "Flight / Hover ENGAGED"
        else
            set_rider_stunt_protection(ped, false)
            state.wall_active = false
            state.inverted = false
            state.invert_hold_s = 0.0
            ui_status_text = "Ground Mode"
        end
        emit_action("flight_toggle", if state.flight_active then "ON" else "OFF")
    end

    -- GTA VI P-996 Lazer-style Weapon & Items Wheel (Hold LB/L1 on pad or hold Tab on KB)
    local lb_down = pad_on and vise.input.pad_is_down("LB")
    if not lb_down then
        wheel_cancelled = false
    end
    local dpad_r_chord = lb_down and (vise.input.pad_is_down("DPAD_RIGHT") or vise.input.pad_just_pressed("DPAD_RIGHT"))
    if dpad_r_chord then
        wheel_cancelled = true
        close_wheel(false, nil, nil)
    elseif lb_down and not wheel_cancelled and not wheel_open then
        wheel_open = true
        wheel_source = "pad"
        wheel_tab = "WEAPONS"
        wheel_cursor_x = 0.0
        wheel_cursor_y = 0.0
        local init_slots = Sim.build_wheel_slots("WEAPONS", cfg, state)
        wheel_hover_idx = Sim.find_wheel_slot_index(init_slots, state.weapon_mode)
    elseif wheel_open and wheel_source == "pad" and not lb_down then
        close_wheel(true, current_veh, ped)
    end

    local tab_down = vise.input.is_down("TAB")
    if tab_down then
        tab_hold_s += step_dt
        if not wheel_open and tab_hold_s >= TAB_HOLD_OPEN_S then
            wheel_open = true
            wheel_source = "kb"
            wheel_tab = "WEAPONS"
            wheel_cursor_x = 0.0
            wheel_cursor_y = 0.0
            local init_slots = Sim.build_wheel_slots("WEAPONS", cfg, state)
            wheel_hover_idx = Sim.find_wheel_slot_index(init_slots, state.weapon_mode)
        end
    else
        if wheel_open and wheel_source == "kb" then
            close_wheel(true, current_veh, ped)
        elseif tab_was_down and tab_hold_s < TAB_HOLD_OPEN_S then
            pending_aim_toggle = true
        end
        tab_hold_s = 0.0
    end
    tab_was_down = tab_down

    if wheel_open then
        for _, h in ipairs(WHEEL_LOOK_BLOCK_CONTROLS) do
            pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, h, true)
        end
        if cfg.wheel_slowmo then
            pcall(vise.native.call, "MISC::SET_TIME_SCALE", "f32->", WHEEL_TIME_SCALE)
            wheel_time_scale_active = true
        else
            restore_wheel_timescale()
        end

        local want_tab_switch = (pad_on and vise.input.pad_just_pressed("RB"))
            or vise.input.just_pressed("E")
            or vise.input.just_pressed("RMB")
        if pad_on and vise.input.pad_is_down("RB") then
            wheel_block_rb = true
        end
        if vise.input.is_down("E") then
            wheel_block_e = true
        end
        if vise.input.is_down("LMB") then
            wheel_block_lmb = true
        end
        if want_tab_switch then
            wheel_tab = if wheel_tab == "WEAPONS" then "ITEMS" else "WEAPONS"
            wheel_cursor_x = 0.0
            wheel_cursor_y = 0.0
            local next_slots = Sim.build_wheel_slots(wheel_tab, cfg, state)
            wheel_hover_idx = if wheel_tab == "WEAPONS"
                then Sim.find_wheel_slot_index(next_slots, state.weapon_mode)
                else 0
        end

        local cur_slots = Sim.build_wheel_slots(wheel_tab, cfg, state)
        if pad_on then
            local rx_axis = vise.input.pad_axis("RX")
            local ry_axis = vise.input.pad_axis("RY")
            local picked_pad = Sim.pick_wheel_slot(cur_slots, rx_axis, -ry_axis, 0.34)
            if picked_pad ~= nil then
                wheel_hover_idx = picked_pad
            end
        end

        for num_idx = 1, math.min(5, #cur_slots) do
            if vise.input.just_pressed(tostring(num_idx)) then
                wheel_hover_idx = num_idx
            end
        end

        if wheel_source == "kb" then
            local kx = 0.0
            local ky = 0.0
            if vise.input.is_down("LEFT") or vise.input.is_down("A") then kx -= 1.0 end
            if vise.input.is_down("RIGHT") or vise.input.is_down("D") then kx += 1.0 end
            if vise.input.is_down("UP") or vise.input.is_down("W") then ky -= 1.0 end
            if vise.input.is_down("DOWN") or vise.input.is_down("S") then ky += 1.0 end
            if kx ~= 0.0 or ky ~= 0.0 then
                local picked_kb = Sim.pick_wheel_slot(cur_slots, kx, ky, 0.3)
                if picked_kb ~= nil then
                    wheel_hover_idx = picked_kb
                end
            else
                local ok_lx, raw_lx = pcall(vise.native.call, "PAD::GET_CONTROL_UNBOUND_NORMAL", "i32,u32->f32", 0, INPUT_LOOK_LR)
                local ok_ly, raw_ly = pcall(vise.native.call, "PAD::GET_CONTROL_UNBOUND_NORMAL", "i32,u32->f32", 0, INPUT_LOOK_UD)
                local lx_v = if ok_lx and type(raw_lx) == "number" then raw_lx else 0.0
                local ly_v = if ok_ly and type(raw_ly) == "number" then raw_ly else 0.0
                if math.abs(lx_v) < 1e-4 then
                    local ok_nx, nx_v = pcall(vise.native.call, "PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, INPUT_LOOK_LR)
                    if ok_nx and type(nx_v) == "number" then lx_v = nx_v end
                end
                if math.abs(ly_v) < 1e-4 then
                    local ok_ny, ny_v = pcall(vise.native.call, "PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, INPUT_LOOK_UD)
                    if ok_ny and type(ny_v) == "number" then ly_v = ny_v end
                end
                if math.abs(lx_v) > 0.02 or math.abs(ly_v) > 0.02 then
                    wheel_cursor_x = Sim.clamp(wheel_cursor_x + lx_v * 0.45, -1.0, 1.0)
                    wheel_cursor_y = Sim.clamp(wheel_cursor_y + ly_v * 0.45, -1.0, 1.0)
                    local clen = math.sqrt(wheel_cursor_x * wheel_cursor_x + wheel_cursor_y * wheel_cursor_y)
                    if clen > 1.0 then
                        wheel_cursor_x /= clen
                        wheel_cursor_y /= clen
                    end
                    local picked_m = Sim.pick_wheel_slot(cur_slots, wheel_cursor_x, wheel_cursor_y, 0.35)
                    if picked_m ~= nil then
                        wheel_hover_idx = picked_m
                    end
                end
            end
        end
    end

    -- Aim mode toggle: Auto-Lock (HOMING) <-> Crosshair Free-Aim (MISSILES)
    if (pad_on and vise.input.pad_just_pressed("RS")) or pending_aim_toggle then
        pending_aim_toggle = false
        local next_w = Sim.toggle_aim_mode(state, cfg)
        menu_dirty = true
        ui_status_text = if next_w == "HOMING"
            then "Aim: AUTO-LOCK (HOMING)"
            elseif next_w == "MISSILES" then "Aim: CROSSHAIR (FREE AIM)"
            else ("Weapon locked: " .. next_w)
        trigger_weapon_toast(next_w)
        emit_action("aim_toggle", next_w)
    end

    -- Weapon cycling (Q or controller X/Square)
    if vise.input.just_pressed("Q") or (pad_on and vise.input.pad_just_pressed("X")) then
        local next_w = Sim.cycle_weapon(state, cfg)
        menu_dirty = true
        ui_status_text = "Weapon: " .. next_w
        trigger_weapon_toast(next_w)
        emit_action("weapon_cycle", next_w)
    end

    -- Reload missiles & countermeasures (R or controller D-Pad Left)
    if vise.input.just_pressed("R") or (pad_on and vise.input.pad_just_pressed("DPAD_LEFT")) or pending_reload then
        pending_reload = false
        local r_msl = Sim.reload_missiles(state, cfg)
        local r_cm = Sim.reload_countermeasures(state, cfg)
        if r_msl or r_cm then
            ui_status_text = string.format("Reloaded (%d/%d | CM %d/%d)", state.missiles_ammo, cfg.max_missiles, state.cm_ammo, cfg.max_countermeasures)
            emit_action("reload", "ok")
        end
    end

    -- Countermeasures (G or controller D-Pad Right; skip when LB is held for L1+Right menu shortcut)
    if vise.input.just_pressed("G") or (pad_on and not lb_down and vise.input.pad_just_pressed("DPAD_RIGHT")) or pending_cm then
        pending_cm = false
        execute_countermeasures(current_veh)
    end

    -- Read live pose & velocity
    local ok_pos, bx, by, bz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", current_veh, true)
    local ok_rot, rx, ry, rz = pcall(vise.native.call, "ENTITY::GET_ENTITY_ROTATION", "h,i32->v3", current_veh, ROT_ORDER_ZYX)
    local ok_hdg, hdg_rad = pcall(vise.native.call, "ENTITY::GET_ENTITY_HEADING", "h->f32", current_veh)
    local ok_sv, vx, vy, vz = pcall(vise.native.call, "ENTITY::GET_ENTITY_SPEED_VECTOR", "h,b->v3", current_veh, false)
    local ok_spd, spd_mps = pcall(vise.native.call, "ENTITY::GET_ENTITY_SPEED", "h->f32", current_veh)

    if not ok_pos then
        return
    end

    local cur_vx = if ok_sv then vx else 0.0
    local cur_vy = if ok_sv then vy else 0.0
    local cur_vz = if ok_sv then vz else 0.0
    local yaw_rad = if ok_rot then rz else (if ok_hdg then hdg_rad else 0.0)
    local pitch_rad = if ok_rot then rx else 0.0
    local roll_rad = if ok_rot then ry else 0.0

    -- Gather keyboard + gamepad (SDL3/XInput + native vehicle driver fallback when no pad)
    local throttle = 0.0
    if vise.input.is_down("W") then
        throttle += 1.0
    end
    if vise.input.is_down("S") then
        throttle -= 1.0
    end
    if pad_on then
        local rt = vise.input.pad_axis("RT")
        local lt = vise.input.pad_axis("LT")
        if rt <= 0.05 and vise.input.pad_is_down("RT") then
            rt = 1.0
        end
        if lt <= 0.05 and vise.input.pad_is_down("LT") then
            lt = 1.0
        end
        if rt > 0.08 or lt > 0.08 then
            throttle = Sim.clamp(throttle + rt - lt, -1.0, 1.0)
        end
    elseif math.abs(throttle) < 0.05 then
        local drv_thr = read_veh_control_float(current_veh, CTRL_THROTTLE_KEY)
        if drv_thr ~= nil and math.abs(drv_thr) > 0.08 then
            throttle = Sim.clamp(drv_thr, -1.0, 1.0)
        end
    end

    local steer = 0.0
    if vise.input.is_down("A") then
        steer += 1.0
    end
    if vise.input.is_down("D") then
        steer -= 1.0
    end
    if pad_on then
        local lx = Sim.apply_deadzone(vise.input.pad_axis("LX"), 0.16)
        if math.abs(lx) > 0.0 then
            steer = Sim.clamp(steer - lx, -1.0, 1.0)
        end
    elseif math.abs(steer) < 0.05 then
        local drv_str = read_veh_control_float(current_veh, CTRL_STEERING_KEY)
        if drv_str ~= nil and math.abs(drv_str) > 0.12 then
            steer = Sim.clamp(-drv_str * 2.0, -1.0, 1.0)
        end
    end

    -- Up/Down pitch: GTA Online Oppressor standard (LShift / Stick Back = Climb Up, LCtrl / Stick Forward = Dive Down)
    local climb = 0.0
    if vise.input.is_down("LSHIFT") then
        climb += 1.0
    end
    if vise.input.is_down("LCTRL") then
        climb -= 1.0
    end
    if pad_on then
        local ly = Sim.apply_deadzone(vise.input.pad_axis("LY"), 0.18)
        if math.abs(ly) > 0.0 then
            climb = Sim.clamp(climb - ly, -1.0, 1.0)
        end
    end
    if cfg.invert_pitch then
        climb = -climb
    end

    -- Only fall back to the driver's handbrake when no mapped pad is available.
    local drv_hb = if pad_on then nil else read_veh_control_float(current_veh, CTRL_HANDBRAKE_KEY)
    local airbrake = vise.input.is_down("SPACE")
        or (pad_on and vise.input.pad_is_down("A"))
        or (drv_hb ~= nil and drv_hb > 0.3)
    if pad_on and vise.input.pad_is_down("LS") then
        -- VISE observes the raw click, so also suppress the bike's horn while held.
        pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, INPUT_VEH_HORN, true)
    end
    local want_boost = (not wheel_open and not wheel_block_e)
        and (vise.input.just_pressed("E") or (pad_on and vise.input.pad_just_pressed("LS")))

    local boost_triggered, boost_active = Sim.step_boost(state, cfg, step_dt, math.abs(throttle) > 0.55, want_boost, airbrake)
    if boost_triggered then
        pcall(vise.native.call, "GRAPHICS::_PLAY_ANIMPOSTFX_STACKHASH", "u32->", POSTFX_BOOST_PUSH)
        boost_postfx_active = true
        emit_action("boost", "engaged")
    elseif not boost_active and boost_postfx_active then
        stop_boost()
    end
    step_engine_audio(bx, by, bz, throttle, boost_active, boost_triggered, airbrake)
    local horiz_speed_mps = math.sqrt(cur_vx * cur_vx + cur_vy * cur_vy)
    step_thruster_lights(current_veh, step_dt, throttle, boost_active, horiz_speed_mps)

    if cfg.armor_level > 0 then
        armor_heal_accum_s += step_dt
        if armor_heal_accum_s >= 1.0 then
            armor_heal_accum_s = 0.0
            local hp_floor = Sim.armor_health_floor(cfg)
            pcall(vise.native.call, "VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "h,f32->", current_veh, hp_floor)
            pcall(vise.native.call, "VEHICLE::SET_VEHICLE_BODY_HEALTH", "h,f32->", current_veh, hp_floor)
        end
    else
        armor_heal_accum_s = 0.0
    end

    if state.flight_active then
        set_rider_stunt_protection(ped, true)
        pcall(vise.native.call, "VEHICLE::SET_VEHICLE_GRAVITY", "h,b->", current_veh, false)
        local gz, gnx, gny, gnz, is_water = probe_surface(bx, by, bz)
        Ptfx.step_downwash(current_veh, if gz ~= nil then (bz - gz) else nil, is_water)
        local wall_probe = probe_wall_surface(current_veh, bx, by, bz, yaw_rad)
        local prev_wall = state.wall_active
        local prev_inv = state.inverted
        local out = Sim.step_flight(
            state,
            cfg,
            step_dt,
            {
                throttle = throttle,
                steer = steer,
                climb = climb,
                airbrake = airbrake,
            },
            {
                x = bx,
                y = by,
                z = bz,
                vx = cur_vx,
                vy = cur_vy,
                vz = cur_vz,
                pitch_rad = pitch_rad,
                roll_rad = roll_rad,
                yaw_rad = yaw_rad,
                ground_z = gz,
                ground_nx = gnx,
                ground_ny = gny,
                ground_nz = gnz,
                wall = wall_probe,
            },
            boost_active,
            boost_triggered
        )
        if state.wall_active ~= prev_wall then
            emit_action("wall_hover", if state.wall_active then "on" else "off")
            if state.wall_active then
                ui_status_text = "Wall Hover! Climb + gas to flip upside-down"
            end
        end
        if state.inverted ~= prev_inv then
            emit_action("inverted_flight", if state.inverted then "on" else "off")
            if state.inverted then
                ui_status_text = "Upside-Down! Hold gas + stick forward to balance (auto-rights when released)"
            end
        end
        -- GTA VI 1.0.2.1 SET_ENTITY_ROTATION zeroes vehicle velocity, so rotate FIRST and apply velocity SECOND!
        pcall(
            vise.native.call,
            "ENTITY::SET_ENTITY_ROTATION",
            "h,v3,i32,b->",
            current_veh,
            out.pitch_rad,
            out.roll_rad,
            out.yaw_rad,
            ROT_ORDER_ZYX,
            false
        )
        pcall(vise.native.call, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", current_veh, out.vx, out.vy, out.vz)
        ui_speed_mps = out.speed_mps
        ui_altitude_agl = out.altitude_agl
    else
        Ptfx.step_downwash(current_veh, nil, false)
        -- With flight off, braking affects only horizontal speed. Leave suspension to the donor.
        local limit = Sim.step_speed_limit(state, cfg, step_dt, 0.0, boost_active)
        local nvx, nvy, nvz = cur_vx, cur_vy, cur_vz
        if airbrake then
            nvx, nvy = Sim.brake_horizontal(nvx, nvy, step_dt)
        elseif boost_active and ok_sv then
            local ok_f, fx, fy, fz = pcall(vise.native.call, "ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", current_veh)
            if ok_f then
                local impulse = if boost_triggered then cfg.boost_impulse_mps else cfg.boost_impulse_mps * step_dt
                nvx += fx * impulse
                nvy += fy * impulse
                nvz += fz * impulse
            end
        end
        nvx, nvy = Sim.cap_horizontal_speed(nvx, nvy, limit)
        if ok_sv and (nvx ~= cur_vx or nvy ~= cur_vy or nvz ~= cur_vz) then
            pcall(vise.native.call, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", current_veh, nvx, nvy, nvz)
            ui_speed_mps = Sim.vec3_len(nvx, nvy, nvz)
        else
            ui_speed_mps = if ok_spd then math.max(0.0, spd_mps) else Sim.vec3_len(cur_vx, cur_vy, cur_vz)
        end
        local gz = probe_ground_z(bx, by, bz)
        ui_altitude_agl = if gz ~= nil then math.max(0.0, bz - gz) else 0.0
    end

    local reverse_flare = if state.flight_active
        and not airbrake
        and not state.wall_active
        and not state.inverted
        and math.abs(throttle) <= 0.05
        and climb > 0.05
        then climb
        else 0.0
    local wing_pose = Sim.step_wing_anim(
        state,
        cfg,
        step_dt,
        state.flight_active or ui_speed_mps > 2.0,
        state.wings_deployed,
        ui_speed_mps,
        airbrake,
        boost_active,
        steer,
        reverse_flare
    )
    if attached_parts[current_veh] ~= nil then
        apply_wing_pose_to_bike(current_veh, wing_pose, false)
    end

    -- Forward vector for lock-on & weapons
    local ok_fwd, fx, fy, fz = pcall(vise.native.call, "ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", current_veh)
    if not ok_fwd then
        fx, fy, fz = Sim.forward_from_rot(state.pitch_rad, yaw_rad)
    end

    local candidates = scan_lockon_candidates(ped, current_veh, bx, by, bz, fx, fy, fz)
    local lock_cue = Sim.evaluate_lockon(
        state,
        cfg,
        step_dt,
        { x = bx, y = by, z = bz },
        { x = fx, y = fy, z = fz },
        candidates
    )
    if lock_cue == "beep" then
        play_sfx(SFX_LOCK_BEEP)
    elseif lock_cue == "locked" then
        play_sfx(SFX_LOCK_SOLID)
    end

    -- Project lock-on reticle onto screen safely during tick
    ui_lock_screen_valid = false
    if state.lock_target ~= nil then
        local ok_sc, on_screen = pcall(
            vise.native.call,
            "GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD",
            "v3,buf,buf->b",
            state.lock_target.x,
            state.lock_target.y,
            state.lock_target.z,
            buf_screen_x,
            buf_screen_y
        )
        if ok_sc and on_screen == true then
            local sx = buffer.readf32(buf_screen_x, 0)
            local sy = buffer.readf32(buf_screen_y, 0)
            if sx == sx and sy == sy and sx >= 0.0 and sx <= 1.0 and sy >= 0.0 and sy <= 1.0 then
                ui_lock_screen_valid = true
                ui_lock_screen_nx = sx
                ui_lock_screen_ny = sy
            end
        end
    end

    local fire_fx, fire_fy, fire_fz = fx, fy, fz
    if state.weapon_mode ~= "HOMING" and state.weapon_mode ~= "UNARMED" then
        fire_fx, fire_fy, fire_fz, ui_crosshair_nx, ui_crosshair_ny = compute_manual_aim_dir(bx, by, bz, fx, fy, fz)
        ui_crosshair_valid = true
    else
        ui_crosshair_valid = false
    end

    -- Firing weapons (LMB / RCtrl / pad RB (R1) / event)
    local is_mg = state.weapon_mode == "EXPLOSIVE_MG" or state.weapon_mode == "STANDARD_MG"
    local raw_want_fire = pending_fire
        or (not wheel_block_lmb and vise.input.just_pressed("LMB"))
        or vise.input.just_pressed("RCTRL")
        or (is_mg and ((not wheel_block_lmb and vise.input.is_down("LMB")) or vise.input.is_down("RCTRL")))
        or (pad_on and not wheel_block_rb and vise.input.pad_is_down("RB"))
    pending_fire = false
    local want_fire = raw_want_fire and not wheel_open
    if want_fire then
        fire_active_weapon(ped, current_veh, yaw_rad, bx, by, bz, fire_fx, fire_fy, fire_fz, cur_vx, cur_vy, cur_vz)
    end

    -- Refresh UI snapshot
    ui_boost_charge = state.boost_charge
    ui_boost_active = boost_active
    ui_flight_active = state.flight_active
    ui_drive_mode = if not state.flight_active then "GROUND" elseif state.wall_active then "WALL HOVER" elseif state.inverted then "INVERTED" elseif state.airborne then "FLIGHT" else "HOVER"
    ui_weapon_mode = state.weapon_mode
    ui_missiles_ammo = state.missiles_ammo
    ui_max_missiles = cfg.max_missiles
    ui_infinite_missiles = cfg.infinite_missiles
    ui_cm_mode = cfg.countermeasure_mode
    ui_cm_ammo = state.cm_ammo
    ui_cm_cooldown_s = state.cm_cooldown_s
    ui_chaff_active_s = state.chaff_active_s
    ui_lock_state = state.lock_state
    ui_lock_progress = state.lock_progress

    -- Wheel & quick-switch toast snapshot
    ui_wheel_open = wheel_open
    if wheel_open then
        ui_wheel_alpha = math.min(1.0, ui_wheel_alpha + 12.0 * step_dt)
        ui_wheel_tab = wheel_tab
        ui_wheel_slots = Sim.build_wheel_slots(wheel_tab, cfg, state)
        ui_wheel_hover_idx = wheel_hover_idx
        ui_wheel_equipped_id = state.weapon_mode
        if pad_on and wheel_source ~= "kb" then
            local pt = vise.input.pad_type()
            ui_wheel_tab_prompt = if pt == "dualsense" or pt == "dualshock" then "R1" else "RB"
        else
            ui_wheel_tab_prompt = "E"
        end
    else
        ui_wheel_alpha = math.max(0.0, ui_wheel_alpha - 10.0 * step_dt)
    end
    ui_toast_alpha = if toast_timer_s > 0.0 then Sim.clamp(toast_timer_s / 0.35, 0.0, 1.0) else 0.0
end)

local function ensure_wheel_fonts()
    if wheel_fonts_attempted then
        return
    end
    wheel_fonts_attempted = true
    local ok_t, ft = pcall(vise.ui.load_font, "oppressor_mk2_ui/wheel_font.ttf", 28)
    if ok_t and type(ft) == "number" and ft > 0 then
        font_wheel_title = ft
    end
    local ok_s, fs = pcall(vise.ui.load_font, "oppressor_mk2_ui/wheel_font.ttf", 19)
    if ok_s and type(fs) == "number" and fs > 0 then
        font_wheel_sub = fs
    end
    local ok_b, fb = pcall(vise.ui.load_font, "oppressor_mk2_ui/wheel_font.ttf", 15)
    if ok_b and type(fb) == "number" and fb > 0 then
        font_wheel_tab = fb
    end
end

local function draw_centered_outlined_text(
    cx: number,
    y: number,
    text: string,
    r: number,
    g: number,
    b: number,
    a: number,
    font_id: number?,
    fallback_char_w: number
)
    local tw, _ = vise.ui.measure_text(text, font_id)
    if tw <= 0 then
        tw = #text * fallback_char_w
    end
    local x = math.floor(cx - tw * 0.5 + 0.5)
    local py = math.floor(y + 0.5)
    local sa = a * 0.85
    vise.ui.draw_text(x - 1, py + 1, text, 0.04, 0.05, 0.07, sa, font_id)
    vise.ui.draw_text(x + 1, py + 1, text, 0.04, 0.05, 0.07, sa, font_id)
    vise.ui.draw_text(x, py + 2, text, 0.02, 0.02, 0.04, sa, font_id)
    vise.ui.draw_text(x, py, text, r, g, b, a, font_id)
end

vise.ui.on_hud(function()
    local vw, vh = vise.ui.viewport_size()
    if vw <= 0 or vh <= 0 then
        vw, vh = 1920, 1080
    end
    local sc = Sim.clamp(vh / 1080.0, 0.65, 1.8)

    -- 0. World-projected 3D flare cores & shimmering metallic chaff sparks
    for _, pt in ipairs(ui_cm_fx_points) do
        local px = pt.nx * vw
        local py = pt.ny * vh
        local a = pt.alpha
        if pt.kind == "FLARES" then
            local r_out = pt.size * 1.15 * sc
            local r_mid = pt.size * 0.62 * sc
            local r_core = math.max(2.5, pt.size * 0.28 * sc)
            vise.ui.draw_rect(px - r_out, py - r_out, r_out * 2.0, r_out * 2.0, 1.0, 0.36, 0.08, 0.42 * a, r_out)
            vise.ui.draw_rect(px - r_mid, py - r_mid, r_mid * 2.0, r_mid * 2.0, 1.0, 0.72, 0.22, 0.78 * a, r_mid)
            vise.ui.draw_rect(px - r_core, py - r_core, r_core * 2.0, r_core * 2.0, 1.0, 0.98, 0.88, 0.96 * a, r_core)
        else
            for sp = 1, 4 do
                local ang = pt.seed + sp * 1.5708
                local rad = (6.0 + sp * 3.5) * sc
                local sx = px + math.cos(ang) * rad
                local sy = py + math.sin(ang * 1.3) * rad * 0.75
                local tw = math.max(2.0, (2.2 + 1.6 * math.abs(math.sin(ang * 2.1))) * sc)
                vise.ui.draw_rect(sx - tw * 0.5, sy - tw * 0.5, tw, tw, 0.82, 0.94, 1.0, 0.88 * a, tw * 0.5)
            end
        end
    end

    if not ui_riding_oppressor then
        return
    end

    ensure_wheel_fonts()

    -- 1. GTA VI P-996 Lazer-style Weapon & Items Wheel
    if ui_wheel_alpha > 0.01 then
        local wa = ui_wheel_alpha
        local drew_bg = vise.ui.draw_image("oppressor_mk2_ui/vignette.png", 0, 0, vw, vh, 1.0, 1.0, 1.0, 0.94 * wa)
        if not drew_bg then
            vise.ui.draw_rect(0, 0, vw, vh, 0.06, 0.08, 0.12, 0.68 * wa, 0.0)
        end

        local cx = vw * 0.5
        local cy = vh * 0.53
        local ring_r = 216.0 * sc
        local card_w = 186.0 * sc
        local card_h = 108.0 * sc

        vise.ui.draw_image(
            "oppressor_mk2_ui/wheel_ring.png",
            cx - ring_r,
            cy - ring_r,
            ring_r * 2.0,
            ring_r * 2.0,
            1.0,
            1.0,
            1.0,
            0.95 * wa
        )

        -- Top [R1/RB/E] badge + WEAPONS | ITEMS tab switcher
        local tab_w = 104.0 * sc
        local tab_h = 28.0 * sc
        local header_y = cy - ring_r - card_h * 0.5 - 56.0 * sc
        local badge_w = 34.0 * sc
        local badge_h = 20.0 * sc
        local badge_x = cx - badge_w * 0.5
        local badge_y = header_y - badge_h - 6.0 * sc
        vise.ui.draw_rect(badge_x, badge_y, badge_w, badge_h, 0.94, 0.95, 0.98, 0.96 * wa, 4.0 * sc)
        local bw, bh = vise.ui.measure_text(ui_wheel_tab_prompt, font_wheel_tab)
        if bw <= 0 then
            bw, bh = #ui_wheel_tab_prompt * 8.0 * sc, 15.0 * sc
        end
        vise.ui.draw_text(
            math.floor(cx - bw * 0.5 + 0.5),
            math.floor(badge_y + (badge_h - bh) * 0.5 + 0.5),
            ui_wheel_tab_prompt,
            0.08,
            0.09,
            0.12,
            wa,
            font_wheel_tab
        )

        local is_wpn_tab = ui_wheel_tab == "WEAPONS"
        local tab_x0 = cx - tab_w
        -- WEAPONS tab
        vise.ui.draw_rect(
            tab_x0,
            header_y,
            tab_w,
            tab_h,
            if is_wpn_tab then 0.95 else 0.14,
            if is_wpn_tab then 0.96 else 0.15,
            if is_wpn_tab then 0.98 else 0.21,
            (if is_wpn_tab then 0.96 else 0.84) * wa,
            0.0
        )
        local wtw, wth = vise.ui.measure_text("WEAPONS", font_wheel_sub)
        if wtw <= 0 then
            wtw, wth = 64.0 * sc, 18.0 * sc
        end
        vise.ui.draw_text(
            math.floor(tab_x0 + (tab_w - wtw) * 0.5 + 0.5),
            math.floor(header_y + (tab_h - wth) * 0.5 + 0.5),
            "WEAPONS",
            if is_wpn_tab then 0.08 else 0.94,
            if is_wpn_tab then 0.09 else 0.95,
            if is_wpn_tab then 0.12 else 0.98,
            wa,
            font_wheel_sub
        )

        -- ITEMS tab + right crimson strip
        vise.ui.draw_rect(
            cx,
            header_y,
            tab_w,
            tab_h,
            if not is_wpn_tab then 0.95 else 0.14,
            if not is_wpn_tab then 0.96 else 0.15,
            if not is_wpn_tab then 0.98 else 0.21,
            (if not is_wpn_tab then 0.96 else 0.84) * wa,
            0.0
        )
        local itw, ith = vise.ui.measure_text("ITEMS", font_wheel_sub)
        if itw <= 0 then
            itw, ith = 48.0 * sc, 18.0 * sc
        end
        vise.ui.draw_text(
            math.floor(cx + (tab_w - itw) * 0.5 + 0.5),
            math.floor(header_y + (tab_h - ith) * 0.5 + 0.5),
            "ITEMS",
            if not is_wpn_tab then 0.08 else 0.94,
            if not is_wpn_tab then 0.09 else 0.95,
            if not is_wpn_tab then 0.12 else 0.98,
            wa,
            font_wheel_sub
        )
        vise.ui.draw_rect(cx + tab_w, header_y, 3.0 * sc, tab_h, 0.78, 0.18, 0.30, 0.95 * wa, 0.0)

        -- Radial slot cards
        local center_title = if is_wpn_tab then Sim.weapon_display_name(ui_weapon_mode) else "SELECT ITEM"
        local center_sub = ""
        for idx, slot in ipairs(ui_wheel_slots) do
            local sx = cx + slot.dx * ring_r - card_w * 0.5
            local sy = cy + slot.dy * ring_r - card_h * 0.5
            local hovered = idx == ui_wheel_hover_idx
            if hovered then
                center_title = slot.label
                center_sub = slot.sublabel
            end
            local card_path = if hovered then "oppressor_mk2_ui/card_active.png" else "oppressor_mk2_ui/card_idle.png"
            local ok_card = vise.ui.draw_image(card_path, sx, sy, card_w, card_h, 1.0, 1.0, 1.0, wa)
            if not ok_card then
                vise.ui.draw_rect(
                    sx,
                    sy,
                    card_w,
                    card_h,
                    if hovered then 0.78 else 0.45,
                    if hovered then 0.82 else 0.48,
                    if hovered then 0.88 else 0.56,
                    (if hovered then 0.82 else 0.32) * wa,
                    0.0
                )
                vise.ui.draw_rect_outline(
                    sx,
                    sy,
                    card_w,
                    card_h,
                    if hovered then 1.0 else 0.25,
                    if hovered then 1.0 else 0.28,
                    if hovered then 1.0 else 0.34,
                    0.9 * wa,
                    0.0,
                    if hovered then 3.0 else 1.5
                )
            end

            if slot.accent == true and not hovered then
                vise.ui.draw_image("oppressor_mk2_ui/card_accent_glow.png", sx, sy, card_w, card_h, 1.0, 1.0, 1.0, 0.90 * wa)
            end

            local iw = card_w * 0.80
            local ih = card_h * 0.80
            vise.ui.draw_image(
                "oppressor_mk2_ui/" .. slot.icon .. ".png",
                sx + (card_w - iw) * 0.5,
                sy + (card_h - ih) * 0.5,
                iw,
                ih,
                1.0,
                1.0,
                1.0,
                (if hovered then 1.0 else 0.90) * wa
            )

            if is_wpn_tab and slot.id == ui_wheel_equipped_id and not hovered then
                local bar_w = card_w * 0.28
                vise.ui.draw_rect(sx + (card_w - bar_w) * 0.5, sy + card_h - 4.0 * sc, bar_w, 2.5 * sc, 1.0, 1.0, 1.0, 0.85 * wa, 1.0)
            end
        end

        draw_centered_outlined_text(cx, cy - 16.0 * sc, center_title, 0.96, 0.97, 0.99, wa, font_wheel_title, 13.0 * sc)
        if #center_sub > 0 then
            draw_centered_outlined_text(cx, cy + 19.0 * sc, center_sub, 0.80, 0.86, 0.94, 0.90 * wa, font_wheel_sub, 9.0 * sc)
        end
    end

    -- 2. Quick-switch P-996 Lazer toast (shown after Q / X / Tab tap / Wheel confirm)
    if not ui_wheel_open and ui_toast_alpha > 0.01 and #ui_toast_label > 0 then
        local ta = ui_toast_alpha
        local tw = 248.0 * sc
        local th = 62.0 * sc
        local tx = vw * 0.5 - tw * 0.5
        local ty = vh * 0.065
        vise.ui.draw_rect(tx, ty, tw, th, 0.10, 0.12, 0.17, 0.82 * ta, 4.0 * sc)
        vise.ui.draw_rect_outline(tx, ty, tw, th, 0.92, 0.95, 1.0, 0.78 * ta, 4.0 * sc, 1.5 * sc)
        if #ui_toast_icon > 0 then
            vise.ui.draw_image(ui_toast_icon, tx + 8.0 * sc, ty + 6.0 * sc, 88.0 * sc, 50.0 * sc, 1.0, 1.0, 1.0, ta)
        end
        vise.ui.draw_text(tx + 102.0 * sc, ty + 11.0 * sc, ui_toast_label, 0.96, 0.97, 0.99, ta, font_wheel_sub)
        if #ui_toast_sub > 0 then
            vise.ui.draw_text(tx + 102.0 * sc, ty + 34.0 * sc, ui_toast_sub, 0.72, 0.86, 0.98, 0.92 * ta, font_wheel_tab)
        end
    end

    if not cfg.show_hud then
        return
    end

    -- Active Chaff Radar-Jammer status pill
    if not ui_wheel_open and ui_chaff_active_s > 0.0 then
        local jw = 246.0 * sc
        local jh = 28.0 * sc
        local jx = vw * 0.5 - jw * 0.5
        local jy = vh * 0.145
        vise.ui.draw_rect(jx, jy, jw, jh, 0.06, 0.12, 0.20, 0.82, 4.0 * sc)
        vise.ui.draw_rect_outline(jx, jy, jw, jh, 0.35, 0.86, 1.0, 0.85, 4.0 * sc, 1.5 * sc)
        local frac = Sim.clamp(ui_chaff_active_s / 6.0, 0.0, 1.0)
        vise.ui.draw_rect(jx + 4.0 * sc, jy + jh - 5.0 * sc, (jw - 8.0 * sc) * frac, 3.0 * sc, 0.35, 0.88, 1.0, 0.95, 1.0)
        draw_centered_outlined_text(vw * 0.5, jy + 4.0 * sc, string.format("CHAFF JAMMER ACTIVE  %.1fs", ui_chaff_active_s), 0.72, 0.95, 1.0, 0.98, font_wheel_tab, 7.5 * sc)
    end

    -- Manual free-aim crosshair when switched out of HOMING auto-lock
    if ui_weapon_mode ~= "HOMING" and ui_weapon_mode ~= "UNARMED" and ui_crosshair_valid then
        local cx = ui_crosshair_nx * vw
        local cy = ui_crosshair_ny * vh
        if ui_weapon_mode == "MISSILES" then
            -- Authentic GTA Online 4-corner white bracket reticle [ ]
            local s = 15
            local leg = 7
            local th = 2
            -- Top-left
            vise.ui.draw_rect(cx - s, cy - s, leg, th, 1.0, 1.0, 1.0, 0.92, 0.0)
            vise.ui.draw_rect(cx - s, cy - s, th, leg, 1.0, 1.0, 1.0, 0.92, 0.0)
            -- Top-right
            vise.ui.draw_rect(cx + s - leg, cy - s, leg, th, 1.0, 1.0, 1.0, 0.92, 0.0)
            vise.ui.draw_rect(cx + s - th, cy - s, th, leg, 1.0, 1.0, 1.0, 0.92, 0.0)
            -- Bottom-left
            vise.ui.draw_rect(cx - s, cy + s - th, leg, th, 1.0, 1.0, 1.0, 0.92, 0.0)
            vise.ui.draw_rect(cx - s, cy + s - leg, th, leg, 1.0, 1.0, 1.0, 0.92, 0.0)
            -- Bottom-right
            vise.ui.draw_rect(cx + s - leg, cy + s - th, leg, th, 1.0, 1.0, 1.0, 0.92, 0.0)
            vise.ui.draw_rect(cx + s - th, cy + s - leg, th, leg, 1.0, 1.0, 1.0, 0.92, 0.0)
            vise.ui.draw_rect(cx - 1.5, cy - 1.5, 3, 3, 1.0, 1.0, 1.0, 0.65, 1.5)
        else
            local cr = if ui_weapon_mode == "EXPLOSIVE_MG" then 1.0 else 0.90
            local cg = if ui_weapon_mode == "EXPLOSIVE_MG" then 0.74 else 0.96
            local cb = if ui_weapon_mode == "EXPLOSIVE_MG" then 0.18 else 1.0
            local gap = 6
            local tick = 10
            local th = 2
            vise.ui.draw_rect(cx - 2, cy - 2, 4, 4, cr, cg, cb, 0.95, 2.0)
            vise.ui.draw_rect(cx - gap - tick, cy - th * 0.5, tick, th, cr, cg, cb, 0.92, 1.0)
            vise.ui.draw_rect(cx + gap, cy - th * 0.5, tick, th, cr, cg, cb, 0.92, 1.0)
            vise.ui.draw_rect(cx - th * 0.5, cy - gap - tick, th, tick, cr, cg, cb, 0.92, 1.0)
            vise.ui.draw_rect(cx - th * 0.5, cy + gap, th, tick, cr, cg, cb, 0.92, 1.0)
            vise.ui.draw_rect_outline(cx - 18, cy - 18, 36, 36, cr, cg, cb, 0.45, 4.0, 1.5)
            vise.ui.draw_text(cx - 34, cy + 22, if ui_weapon_mode == "EXPLOSIVE_MG" then "EXPLOSIVE MG" else "STANDARD MG", cr, cg, cb, 0.92)
        end
    end

    -- Lock-on reticle on locked/acquiring target
    if ui_lock_screen_valid and (ui_lock_state == "ACQUIRING" or ui_lock_state == "LOCKED") then
        local cx = ui_lock_screen_nx * vw
        local cy = ui_lock_screen_ny * vh
        local box = if ui_lock_state == "LOCKED" then 34 else 44
        local r = if ui_lock_state == "LOCKED" then 1.0 else 1.0
        local g = if ui_lock_state == "LOCKED" then 0.20 else 0.72
        local b = if ui_lock_state == "LOCKED" then 0.20 else 0.16
        vise.ui.draw_rect_outline(cx - box * 0.5, cy - box * 0.5, box, box, r, g, b, 0.95, 2.0, 2.0)
        local label = if ui_lock_state == "LOCKED"
            then "LOCKED"
            else string.format("LOCK %d%%", math.floor(ui_lock_progress * 100 + 0.5))
        vise.ui.draw_text(cx - 24, cy + box * 0.5 + 4, label, r, g, b, 0.95)
    end

    -- Compact Oppressor Mk II HUD panel (bottom-right)
    local panel_w = 308
    local panel_h = 138
    local px = vw - panel_w - 28
    local py = vh - panel_h - 32

    vise.ui.draw_rect(px, py, panel_w, panel_h, 0.05, 0.06, 0.10, 0.84, 8.0)
    vise.ui.draw_rect_outline(px, py, panel_w, panel_h, 0.18, 0.82, 0.98, 0.65, 8.0, 1.5)
    vise.ui.draw_rect(px, py, 4, panel_h, 0.18, 0.82, 0.98, 0.95, 2.0)

    local mode_r = if ui_flight_active then 0.22 else 0.72
    local mode_g = if ui_flight_active then 0.92 else 0.76
    local mode_b = if ui_flight_active then 0.98 else 0.82
    vise.ui.draw_text(px + 12, py + 8, "OPPRESSOR MK II  [" .. ui_drive_mode .. "]", mode_r, mode_g, mode_b, 1.0)

    local spd_disp = if cfg.use_mph then ui_speed_mps * 2.236936 else ui_speed_mps * 3.6
    local spd_unit = if cfg.use_mph then "MPH" else "KM/H"
    vise.ui.draw_text(
        px + 12,
        py + 30,
        string.format("SPD %.0f %s   ALT %.1f m", spd_disp, spd_unit, ui_altitude_agl),
        0.94,
        0.96,
        1.0,
        1.0
    )

    -- Boost bar
    vise.ui.draw_text(px + 12, py + 52, if ui_boost_active then "BOOST [FIRING]" else "BOOST", 0.98, 0.76, 0.24, 1.0)
    local bar_x = px + 112
    local bar_y = py + 55
    local bar_w = 148
    local bar_h = 10
    vise.ui.draw_rect(bar_x, bar_y, bar_w, bar_h, 0.16, 0.18, 0.24, 0.95, 3.0)
    local fill_w = bar_w * Sim.clamp(ui_boost_charge, 0.0, 1.0)
    if fill_w > 1.0 then
        local br = if ui_boost_active then 1.0 else 0.96
        local bg = if ui_boost_active then 0.42 else 0.76
        local bb = if ui_boost_active then 0.12 else 0.20
        vise.ui.draw_rect(bar_x, bar_y, fill_w, bar_h, br, bg, bb, 0.98, 3.0)
    end

    local ammo_str = if ui_weapon_mode == "UNARMED"
        then "OFF"
        elseif ui_weapon_mode == "EXPLOSIVE_MG" or ui_weapon_mode == "STANDARD_MG" then "INF"
        elseif ui_infinite_missiles then "INF"
        else string.format("%d/%d", ui_missiles_ammo, ui_max_missiles)
    local aim_tag = if ui_weapon_mode == "UNARMED"
        then "SAFE"
        elseif ui_weapon_mode == "HOMING" then ("AUTO-LOCK: " .. ui_lock_state)
        else "CROSSHAIR"
    vise.ui.draw_text(
        px + 12,
        py + 74,
        string.format("WPN: %s (%s) [%s]", ui_weapon_mode, ammo_str, aim_tag),
        0.88,
        0.94,
        1.0,
        1.0
    )

    local cm_status = if ui_chaff_active_s > 0.0
        then string.format("JAM %.1fs", ui_chaff_active_s)
        elseif ui_cm_cooldown_s > 0.0 then string.format("CD %.1fs", ui_cm_cooldown_s)
        else "READY"
    vise.ui.draw_text(
        px + 12,
        py + 96,
        string.format("CM: %s %d/20 (%s)", ui_cm_mode, ui_cm_ammo, cm_status),
        0.72,
        0.96,
        0.76,
        1.0
    )
    vise.ui.draw_text(px + 12, py + 116, ui_status_text, 0.65, 0.74, 0.85, 0.95)
end)

vise.ui.on_menu(function()
    vise.ui.push_color("title_bg", 0.08, 0.18, 0.28, 0.96)
    vise.ui.push_color("border", 0.18, 0.82, 0.98, 0.90)
    vise.ui.push_color("button", 0.10, 0.30, 0.44, 0.92)
    vise.ui.push_color("button_hover", 0.18, 0.68, 0.88, 0.96)

    vise.ui.window("Oppressor Mk II (VISE)", function()
        vise.ui.text(string.format("Status: %s | Model: %s", ui_status_text, ui_active_model))
        vise.ui.text(string.format("Mode: %s | Missiles: %d | Fired: %d | Boosts: %d",
            ui_drive_mode,
            state.missiles_ammo,
            state.total_missiles_fired,
            state.total_boosts
        ))
        vise.ui.text("Brake / descend: Space or A (Cross)   |   Boost: E or click LS (L3)")
        vise.ui.text("Wheel: Hold LB (L1) or Tab   |   Fire: LMB / RCtrl / RB (R1)   |   Weapon: Q / X")
        vise.ui.separator()

        if vise.ui.button("Spawn Oppressor Mk II (End)") then
            pending_trigger_spawn = true
        end
        vise.ui.same_line()
        if vise.ui.button("Convert/Revert Bike (F6)") then
            pending_convert_toggle = true
        end

        if vise.ui.button("Toggle Flight (X)") then
            pending_flight_toggle = true
        end
        vise.ui.same_line()
        if vise.ui.button("Reload Missiles (R)") then
            pending_reload = true
        end

        if vise.ui.button(if ui_weapon_mode == "HOMING" then "Aim: AUTO-LOCK (Tab / RS)" else "Aim: CROSSHAIR (Tab / RS)") then
            pending_aim_toggle = true
        end

        if vise.ui.button("CM Mode: " .. cfg.countermeasure_mode) then
            Sim.cycle_countermeasure(cfg)
            pending_save = true
        end
        vise.ui.same_line()
        if vise.ui.button("Fallback: " .. cfg.fallback_model) then
            local idx = 1
            for i, m in ipairs(Sim.FALLBACK_MODELS) do
                if m == cfg.fallback_model then
                    idx = i
                    break
                end
            end
            cfg.fallback_model = Sim.FALLBACK_MODELS[(idx % #Sim.FALLBACK_MODELS) + 1]
            pending_save = true
        end

        vise.ui.separator()
        vise.ui.text("Terrorbyte Workshop / Customization:")
        local paint_def = Sim.paint_def(cfg.paint_color)
        if vise.ui.button("Cat: " .. (paint_def.category or "Classic")) then
            pending_cycle_paint_cat_delta = 1
        end
        vise.ui.same_line()
        if vise.ui.button("< Prev") then
            pending_cycle_paint_delta = -1
        end
        vise.ui.same_line()
        vise.ui.text("Paint: " .. paint_def.label)
        vise.ui.same_line()
        if vise.ui.button("Next >") then
            pending_cycle_paint_delta = 1
        end

        local liv_def = Sim.livery_def(cfg.livery)
        if vise.ui.button("Wing / Blade Color: " .. Sim.wing_color_label(cfg.wing_color)) then
            pending_cycle_wing_color_delta = 1
        end
        if vise.ui.button("Livery: " .. liv_def.label) then
            pending_cycle_livery_delta = 1
        end

        local armor_lbl = Sim.ARMOR_LABELS[math.floor(Sim.clamp(cfg.armor_level, 0, 5))] or "Stock Armor (0%)"
        if vise.ui.button("Armor: " .. armor_lbl) then
            pending_cycle_armor_delta = 1
        end
        vise.ui.same_line()
        local eng_lbl = Sim.ENGINE_LABELS[math.floor(Sim.clamp(cfg.engine_upgrade, 0, 4))] or "Stock Engine (1.00x)"
        if vise.ui.button("Engine: " .. eng_lbl) then
            pending_cycle_engine_delta = 1
        end

        if vise.ui.button("Weapons: " .. cfg.weapon_loadout) then
            pending_cycle_loadout = true
        end

        local smoke_def = Sim.smoke_def(cfg.smoke_color)
        if vise.ui.button("Smoke: " .. smoke_def.label) then
            pending_cycle_smoke_delta = 1
        end
        vise.ui.same_line()
        local hl_def = Sim.headlight_def(cfg.headlight_color)
        if vise.ui.button("Headlights: " .. hl_def.label) then
            pending_cycle_headlight_delta = 1
        end

        local new_wings, ch_wings = vise.ui.checkbox("Animated Wings & Fins", cfg.animated_wings)
        if ch_wings then
            cfg.animated_wings = new_wings
            pending_save = true
        end

        local new_tuck, ch_tuck = vise.ui.checkbox("Wing-Tuck 208.7 km/h Air Speed", cfg.wing_tuck_speed)
        if ch_tuck then
            cfg.wing_tuck_speed = new_tuck
            pending_save = true
        end

        local new_sink, ch_sink = vise.ui.slider_float("Mid-Air Hover Sink (m/s)", cfg.air_sink_mps, 0.0, 3.0)
        if ch_sink then
            cfg.air_sink_mps = new_sink
            pending_save = true
        end

        vise.ui.separator()

        local new_hud, ch_hud = vise.ui.checkbox("Show Oppressor HUD (O)", cfg.show_hud)
        if ch_hud then
            cfg.show_hud = new_hud
            pending_save = true
        end

        local new_slowmo, ch_slowmo = vise.ui.checkbox("Weapon Wheel Slow-Motion", cfg.wheel_slowmo)
        if ch_slowmo then
            cfg.wheel_slowmo = new_slowmo
            pending_save = true
        end

        local new_mph, ch_mph = vise.ui.checkbox("Use MPH instead of KM/H", cfg.use_mph)
        if ch_mph then
            cfg.use_mph = new_mph
            pending_save = true
        end

        local new_inf, ch_inf = vise.ui.checkbox("Infinite Missiles", cfg.infinite_missiles)
        if ch_inf then
            cfg.infinite_missiles = new_inf
            pending_save = true
        end

        local new_easy, ch_easy = vise.ui.checkbox("Easy Boost Recharge (While Holding W)", cfg.easy_recharge)
        if ch_easy then
            cfg.easy_recharge = new_easy
            pending_save = true
        end

        local new_inv, ch_inv = vise.ui.checkbox("Invert Pitch (Up/Down)", cfg.invert_pitch)
        if ch_inv then
            cfg.invert_pitch = new_inv
            pending_save = true
        end

        local new_lights, ch_lights = vise.ui.checkbox("Thruster Lights (Purple Jet / Boost)", cfg.thruster_lights)
        if ch_lights then
            cfg.thruster_lights = new_lights
            pending_save = true
        end

        local new_aud, ch_aud = vise.ui.checkbox("Real GTA V Engine Audio", cfg.engine_audio)
        if ch_aud then
            cfg.engine_audio = new_aud
            pending_save = true
        end

        local unit = if cfg.use_mph then " (mph)" else " (km/h)"
        local factor = if cfg.use_mph then 2.236936 else 3.6
        local road, ch_road = vise.ui.slider_float("Road / Hover Speed" .. unit, cfg.max_road_mps * factor, 18 * factor, 95 * factor)
        local air, ch_air = vise.ui.slider_float("Flight Speed" .. unit, cfg.max_air_mps * factor, 18 * factor, 95 * factor)
        local boost, ch_boost = vise.ui.slider_float("Boost Speed" .. unit, cfg.max_boost_mps * factor, 18 * factor, 110 * factor)
        if ch_road or ch_air or ch_boost then
            if ch_road then cfg.max_road_mps = road / factor end
            if ch_air then cfg.max_air_mps = air / factor end
            if ch_boost then cfg.max_boost_mps = boost / factor end
            cfg.max_boost_mps = math.max(cfg.max_road_mps, cfg.max_air_mps, cfg.max_boost_mps)
            pending_save = true
        end

        local new_hover, ch_hover = vise.ui.slider_float("Hover Height (m)", cfg.hover_height_m, 0.65, 3.0)
        if ch_hover then
            cfg.hover_height_m = new_hover
            pending_save = true
        end

        local new_wall, ch_wall = vise.ui.checkbox("Wall Hover & Upside-Down Glitch", cfg.wall_hover)
        if ch_wall then
            cfg.wall_hover = new_wall
            pending_save = true
        end

        vise.ui.separator()

        local new_shell, ch_shell = vise.ui.checkbox("Use 3D Oppressor Shell (oppressor2_shell)", cfg.use_custom_shell)
        if ch_shell then
            cfg.use_custom_shell = new_shell
            pending_save = true
        end

        if cfg.use_custom_shell then
            local new_sx, ch_sx = vise.ui.slider_float("Shell Offset X (m)", cfg.shell_offset_x, -1.0, 1.0)
            if ch_sx then
                cfg.shell_offset_x = new_sx
                pending_save = true
                pending_reattach_shell = true
            end

            local new_sy, ch_sy = vise.ui.slider_float("Shell Offset Y (m)", cfg.shell_offset_y, -1.0, 1.0)
            if ch_sy then
                cfg.shell_offset_y = new_sy
                pending_save = true
                pending_reattach_shell = true
            end

            local new_sz, ch_sz = vise.ui.slider_float("Shell Offset Z (m)", cfg.shell_offset_z, -1.0, 1.0)
            if ch_sz then
                cfg.shell_offset_z = new_sz
                pending_save = true
                pending_reattach_shell = true
            end
        end
    end, { x = 52, y = 52, w = 420, h = 420, auto_resize = true })

    vise.ui.pop_color(4)
end)
