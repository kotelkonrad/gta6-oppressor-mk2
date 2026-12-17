--!strict
-- Oppressor Mk II pure-Luau simulation module (`lib/oppressor_mk2_sim.luau`)
-- Zero native calls: safe to require at init, on_tick, UI callbacks, and offline unit tests.

local Sim = {}

export type WeaponMode = "HOMING" | "MISSILES" | "EXPLOSIVE_MG" | "STANDARD_MG" | "UNARMED"
export type WeaponLoadout = "ALL" | "MISSILES" | "EXPLOSIVE_CANNON" | "STANDARD_MG"
export type CountermeasureMode = "FLARES" | "CHAFF"
export type LockState = "IDLE" | "ACQUIRING" | "LOCKED"
export type WheelTab = "WEAPONS" | "ITEMS"

export type WheelSlot = {
    id: string,
    label: string,
    sublabel: string,
    icon: string,
    dx: number,
    dy: number,
    accent: boolean?,
}

export type PaintColorDef = {
    id: string,
    label: string,
    model: string,
}

export type WingPose = {
    wing_l_roll_rad: number,
    wing_r_roll_rad: number,
    fins_l_dx: number,
    fins_r_dx: number,
}

export type MenuItemDef = {
    id: string,
    label: string,
    description: string,
    kind: "action" | "toggle",
    value: boolean?,
}

export type MenuCommand = {
    session: string?,
    seq: number,
    menu_id: string,
    item_id: string,
    kind: "action" | "toggle",
    value: boolean,
}

export type Vec3 = {
    x: number,
    y: number,
    z: number,
}

export type WallProbe = {
    dist: number,
    nx: number,
    ny: number,
    nz: number,
}

export type OppressorConfig = {
    max_road_mps: number,
    max_air_mps: number,
    max_boost_mps: number,
    hover_height_m: number,
    hover_spring: number,
    hover_damping: number,
    flight_accel_mps2: number,
    flight_reverse_mps2: number,
    climb_speed_mps: number,
    dive_speed_mps: number,
    air_sink_mps: number,
    yaw_rate_rad_s: number,
    max_pitch_rad: number,
    max_bank_rad: number,
    boost_impulse_mps: number,
    boost_duration_s: number,
    boost_recharge_rate: number,
    easy_recharge: boolean,
    lockon_range_m: number,
    lockon_half_angle_rad: number,
    lockon_acquire_s: number,
    max_missiles: number,
    infinite_missiles: boolean,
    missile_speed_mps: number,
    missile_turn_rad_s: number,
    missile_lifetime_s: number,
    missile_hit_radius_m: number,
    missile_cooldown_s: number,
    mg_cooldown_s: number,
    standard_mg_cooldown_s: number,
    weapon_loadout: WeaponLoadout,
    max_countermeasures: number,
    cm_cooldown_s: number,
    chaff_duration_s: number,
    countermeasure_mode: CountermeasureMode,
    fallback_model: string,
    use_custom_shell: boolean,
    paint_color: string,
    animated_wings: boolean,
    invert_pitch: boolean,
    thruster_lights: boolean,
    engine_audio: boolean,
    shell_offset_x: number,
    shell_offset_y: number,
    shell_offset_z: number,
    show_hud: boolean,
    use_mph: boolean,
    wheel_slowmo: boolean,
    wall_hover: boolean,
}

export type FlightInput = {
    throttle: number, -- -1..1 (W/S)
    steer: number, -- -1..1 (A=left +1 or -1: here +1 turns left/CCW in GTA VI radians)
    climb: number, -- -1..1 (+1 climb, -1 dive)
    airbrake: boolean, -- Space / pad A: brake & descend
}

export type BikePose = {
    x: number,
    y: number,
    z: number,
    vx: number,
    vy: number,
    vz: number,
    pitch_rad: number,
    roll_rad: number,
    yaw_rad: number,
    ground_z: number?,
    ground_nx: number?,
    ground_ny: number?,
    ground_nz: number?,
    wall: WallProbe?,
}

export type FlightOutput = {
    vx: number,
    vy: number,
    vz: number,
    pitch_rad: number,
    roll_rad: number,
    yaw_rad: number,
    altitude_agl: number,
    speed_mps: number,
    boost_active: boolean,
}

export type TargetKind = "vehicle" | "ped"

export type LockCandidate = {
    handle: string,
    x: number,
    y: number,
    z: number,
    vx: number,
    vy: number,
    vz: number,
    kind: TargetKind,
}

export type ActiveMissile = {
    id: number,
    x: number,
    y: number,
    z: number,
    vx: number,
    vy: number,
    vz: number,
    age_s: number,
    trail_accum_s: number,
    homing: boolean,
    target_handle: string?,
    target_kind: TargetKind?,
}

export type MissileDetonation = {
    id: number,
    x: number,
    y: number,
    z: number,
    reason: string, -- "target_hit" | "ground_hit" | "expired"
}

export type ActiveCountermeasureFx = {
    kind: CountermeasureMode,
    x: number,
    y: number,
    z: number,
    vx: number,
    vy: number,
    vz: number,
    age_s: number,
    max_age_s: number,
    puff_accum_s: number,
    seed: number,
}

export type CountermeasurePuff = {
    kind: CountermeasureMode,
    x: number,
    y: number,
    z: number,
}

export type OppressorState = {
    flight_active: boolean,
    boost_charge: number, -- 0..1
    boost_remaining_s: number,
    weapon_mode: WeaponMode,
    missiles_ammo: number,
    weapon_cooldown_s: number,
    lock_state: LockState,
    lock_progress: number, -- 0..1
    lock_target: LockCandidate?,
    lock_beep_accum_s: number,
    cm_ammo: number,
    cm_cooldown_s: number,
    chaff_active_s: number,
    cm_fx: { ActiveCountermeasureFx },
    next_missile_id: number,
    missiles: { ActiveMissile },
    altitude_agl: number,
    airborne: boolean,
    wings_deployed: boolean,
    wall_active: boolean,
    wall_nx: number,
    wall_ny: number,
    wall_dist: number,
    inverted: boolean,
    invert_hold_s: number,
    invert_grace_s: number,
    speed_limit_mps: number?,
    pitch_rad: number,
    roll_rad: number,
    flight_yaw_rad: number?,
    wing_fold: number,
    fin_retract: number,
    wing_bank_rad: number,
    mg_barrel_toggle: boolean,
    missile_pod_toggle: boolean,
    jet_heat: number,
    total_missiles_fired: number,
    total_boosts: number,
}

local TWO_PI = math.pi * 2.0

Sim.WING_HINGE_X = 0.085
Sim.WING_HINGE_Z = -0.255

Sim.WEAPON_ORDER = { "HOMING", "MISSILES", "EXPLOSIVE_MG", "STANDARD_MG" } :: { WeaponMode }

Sim.WEAPON_LOADOUTS = { "ALL", "MISSILES", "EXPLOSIVE_CANNON", "STANDARD_MG" } :: { WeaponLoadout }

Sim.PAINT_COLORS = {
    { id = "black", label = "Black", model = "oppressor2_shell" },
    { id = "white", label = "White", model = "oppressor2_shell_white" },
    { id = "silver", label = "Silver", model = "oppressor2_shell_silver" },
    { id = "red", label = "Red", model = "oppressor2_shell_red" },
    { id = "darkred", label = "Dark Red", model = "oppressor2_shell_darkred" },
    { id = "blue", label = "Blue", model = "oppressor2_shell_blue" },
    { id = "cyan", label = "Cyan", model = "oppressor2_shell_cyan" },
    { id = "purple", label = "Purple", model = "oppressor2_shell_purple" },
    { id = "pink", label = "Pink", model = "oppressor2_shell_pink" },
    { id = "green", label = "Green", model = "oppressor2_shell_green" },
    { id = "gold", label = "Gold", model = "oppressor2_shell_gold" },
    { id = "yellow", label = "Yellow", model = "oppressor2_shell_yellow" },
    { id = "amber", label = "Amber", model = "oppressor2_shell_amber" },
    { id = "teal", label = "Teal", model = "oppressor2_shell_teal" },
} :: { PaintColorDef }

Sim.FALLBACK_MODELS = { "pulsebike", "carbonrs", "lectro", "sanchez" } :: { string }

Sim.DEFAULTS = {
    max_road_mps = 208.7 / 3.6,
    max_air_mps = 175.0 / 3.6,
    max_boost_mps = 135.0 * 0.44704, -- 135 mph
    hover_height_m = 0.90,
    hover_spring = 20.0,
    hover_damping = 7.2,
    flight_accel_mps2 = 28.0,
    flight_reverse_mps2 = 14.0,
    climb_speed_mps = 12.0,
    dive_speed_mps = 14.5,
    air_sink_mps = 1.05,
    yaw_rate_rad_s = 2.45,
    max_pitch_rad = 0.56,
    max_bank_rad = 0.52,
    boost_impulse_mps = 26.0,
    boost_duration_s = 1.15,
    boost_recharge_rate = 0.35,
    easy_recharge = false,
    lockon_range_m = 300.0,
    lockon_half_angle_rad = 0.4363323, -- 25 deg
    lockon_acquire_s = 0.65,
    max_missiles = 20,
    infinite_missiles = false,
    missile_speed_mps = 115.0,
    missile_turn_rad_s = 4.6,
    missile_lifetime_s = 5.0,
    missile_hit_radius_m = 4.2,
    missile_cooldown_s = 1.0,
    mg_cooldown_s = 0.25,
    standard_mg_cooldown_s = 0.06,
    weapon_loadout = "ALL" :: WeaponLoadout,
    max_countermeasures = 20,
    cm_cooldown_s = 5.0,
    chaff_duration_s = 6.0,
    countermeasure_mode = "FLARES" :: CountermeasureMode,
    fallback_model = "pulsebike",
    use_custom_shell = true,
    paint_color = "black",
    animated_wings = true,
    invert_pitch = false,
    thruster_lights = true,
    engine_audio = true,
    shell_offset_x = 0.0,
    shell_offset_y = 0.0,
    shell_offset_z = 0.0,
    show_hud = true,
    use_mph = false,
    wheel_slowmo = true,
    wall_hover = true,
} :: OppressorConfig

function Sim.clamp(v: number, lo: number, hi: number): number
    if v ~= v or v < lo then
        return lo
    end
    if v > hi then
        return hi
    end
    return v
end

function Sim.lerp(a: number, b: number, t: number): number
    return a + (b - a) * t
end

function Sim.normalize_angle(rad: number): number
    if rad ~= rad then
        return 0.0
    end
    local w = rad % TWO_PI
    if w >= math.pi then
        w -= TWO_PI
    elseif w < -math.pi then
        w += TWO_PI
    end
    return w
end

function Sim.angle_diff(from_rad: number, to_rad: number): number
    return Sim.normalize_angle(to_rad - from_rad)
end

function Sim.apply_deadzone(v: number, deadzone: number): number
    if v ~= v or math.abs(v) <= deadzone then
        return 0.0
    end
    local span = math.max(1e-4, 1.0 - deadzone)
    local mag = (math.abs(v) - deadzone) / span
    return Sim.clamp(if v >= 0.0 then mag else -mag, -1.0, 1.0)
end

function Sim.vec3_len(x: number, y: number, z: number): number
    return math.sqrt(x * x + y * y + z * z)
end

function Sim.vec3_normalize(x: number, y: number, z: number): (number, number, number)
    local len = Sim.vec3_len(x, y, z)
    if len <= 1e-8 then
        return 0.0, 0.0, 0.0
    end
    return x / len, y / len, z / len
end

-- GTA VI convention: heading 0 = North (+Y), +pi/2 = West (-X).
function Sim.forward_from_rot(pitch_rad: number, yaw_rad: number): (number, number, number)
    local cp = math.cos(pitch_rad)
    local fx = -math.sin(yaw_rad) * cp
    local fy = math.cos(yaw_rad) * cp
    local fz = math.sin(pitch_rad)
    return Sim.vec3_normalize(fx, fy, fz)
end

function Sim.right_from_yaw(yaw_rad: number): (number, number, number)
    return math.cos(yaw_rad), math.sin(yaw_rad), 0.0
end

local function is_valid_fallback(model: any): boolean
    if type(model) ~= "string" then
        return false
    end
    for _, name in ipairs(Sim.FALLBACK_MODELS) do
        if model == name then
            return true
        end
    end
    return false
end

local function is_valid_loadout(v: any): boolean
    if type(v) ~= "string" then
        return false
    end
    for _, lo in ipairs(Sim.WEAPON_LOADOUTS) do
        if v == lo then
            return true
        end
    end
    return false
end

local function is_valid_paint(v: any): boolean
    if type(v) ~= "string" then
        return false
    end
    for _, p in ipairs(Sim.PAINT_COLORS) do
        if p.id == v then
            return true
        end
    end
    return false
end

function Sim.paint_def(paint_id: string): PaintColorDef
    for _, p in ipairs(Sim.PAINT_COLORS) do
        if p.id == paint_id then
            return p
        end
    end
    return Sim.PAINT_COLORS[1]
end

function Sim.shell_model_for_paint(paint_id: string): string
    return Sim.paint_def(paint_id).model
end

function Sim.cycle_paint_color(cfg: OppressorConfig, delta: number?): PaintColorDef
    local step = if delta ~= nil and delta < 0 then -1 else 1
    local idx = 1
    for i, p in ipairs(Sim.PAINT_COLORS) do
        if p.id == cfg.paint_color then
            idx = i
            break
        end
    end
    local count = #Sim.PAINT_COLORS
    local next_idx = ((idx - 1 + step) % count) + 1
    local next_def = Sim.PAINT_COLORS[next_idx]
    cfg.paint_color = next_def.id
    return next_def
end

function Sim.clone_defaults(): OppressorConfig
    local d = Sim.DEFAULTS
    return {
        max_road_mps = d.max_road_mps,
        max_air_mps = d.max_air_mps,
        max_boost_mps = d.max_boost_mps,
        hover_height_m = d.hover_height_m,
        hover_spring = d.hover_spring,
        hover_damping = d.hover_damping,
        flight_accel_mps2 = d.flight_accel_mps2,
        flight_reverse_mps2 = d.flight_reverse_mps2,
        climb_speed_mps = d.climb_speed_mps,
        dive_speed_mps = d.dive_speed_mps,
        air_sink_mps = d.air_sink_mps,
        yaw_rate_rad_s = d.yaw_rate_rad_s,
        max_pitch_rad = d.max_pitch_rad,
        max_bank_rad = d.max_bank_rad,
        boost_impulse_mps = d.boost_impulse_mps,
        boost_duration_s = d.boost_duration_s,
        boost_recharge_rate = d.boost_recharge_rate,
        easy_recharge = d.easy_recharge,
        lockon_range_m = d.lockon_range_m,
        lockon_half_angle_rad = d.lockon_half_angle_rad,
        lockon_acquire_s = d.lockon_acquire_s,
        max_missiles = d.max_missiles,
        infinite_missiles = d.infinite_missiles,
        missile_speed_mps = d.missile_speed_mps,
        missile_turn_rad_s = d.missile_turn_rad_s,
        missile_lifetime_s = d.missile_lifetime_s,
        missile_hit_radius_m = d.missile_hit_radius_m,
        missile_cooldown_s = d.missile_cooldown_s,
        mg_cooldown_s = d.mg_cooldown_s,
        standard_mg_cooldown_s = d.standard_mg_cooldown_s,
        weapon_loadout = d.weapon_loadout,
        max_countermeasures = d.max_countermeasures,
        cm_cooldown_s = d.cm_cooldown_s,
        chaff_duration_s = d.chaff_duration_s,
        countermeasure_mode = d.countermeasure_mode,
        fallback_model = d.fallback_model,
        use_custom_shell = d.use_custom_shell,
        paint_color = d.paint_color,
        animated_wings = d.animated_wings,
        invert_pitch = d.invert_pitch,
        thruster_lights = d.thruster_lights,
        engine_audio = d.engine_audio,
        shell_offset_x = d.shell_offset_x,
        shell_offset_y = d.shell_offset_y,
        shell_offset_z = d.shell_offset_z,
        show_hud = d.show_hud,
        use_mph = d.use_mph,
        wheel_slowmo = d.wheel_slowmo,
        wall_hover = d.wall_hover,
    }
end

function Sim.sanitize_config(raw: { [string]: any }?): OppressorConfig
    local cfg = Sim.clone_defaults()
    if type(raw) ~= "table" then
        return cfg
    end

    -- Migrate the old single cruise slider once. Keep custom values, replace v2 defaults.
    local legacy = raw.max_air_mps == nil and raw.max_road_mps == nil
    local air = if legacy and raw.max_cruise_mps ~= 35.0 then raw.max_cruise_mps else raw.max_air_mps
    if type(air) == "number" then
        cfg.max_air_mps = Sim.clamp(air, 18.0, 95.0)
    end
    if type(raw.max_road_mps) == "number" then
        cfg.max_road_mps = Sim.clamp(raw.max_road_mps, 18.0, 95.0)
    end
    if type(raw.max_boost_mps) == "number" and not (legacy and raw.max_boost_mps == 54.0) then
        cfg.max_boost_mps = raw.max_boost_mps
    end
    cfg.max_boost_mps = Sim.clamp(cfg.max_boost_mps, math.max(cfg.max_air_mps, cfg.max_road_mps), 110.0)
    -- Migrate legacy 1.7m hover cushion default once to GTA Online's low ground-skid hover (0.90m).
    if type(raw.hover_height_m) == "number" then
        if raw.wall_hover == nil and math.abs(raw.hover_height_m - 1.7) < 0.005 then
            cfg.hover_height_m = 0.90
        else
            cfg.hover_height_m = Sim.clamp(raw.hover_height_m, 0.65, 4.0)
        end
    end
    if type(raw.air_sink_mps) == "number" then
        cfg.air_sink_mps = Sim.clamp(raw.air_sink_mps, 0.0, 3.5)
    end
    if is_valid_loadout(raw.weapon_loadout) then
        cfg.weapon_loadout = raw.weapon_loadout :: WeaponLoadout
    end
    if type(raw.easy_recharge) == "boolean" then
        cfg.easy_recharge = raw.easy_recharge
    end
    if type(raw.infinite_missiles) == "boolean" then
        cfg.infinite_missiles = raw.infinite_missiles
    end
    if type(raw.countermeasure_mode) == "string" then
        if raw.countermeasure_mode == "CHAFF" or raw.countermeasure_mode == "FLARES" then
            cfg.countermeasure_mode = raw.countermeasure_mode :: CountermeasureMode
        end
    end
    if is_valid_fallback(raw.fallback_model) then
        cfg.fallback_model = raw.fallback_model :: string
    end
    if type(raw.use_custom_shell) == "boolean" then
        cfg.use_custom_shell = raw.use_custom_shell
    end
    if is_valid_paint(raw.paint_color) then
        cfg.paint_color = raw.paint_color :: string
    end
    if type(raw.animated_wings) == "boolean" then
        cfg.animated_wings = raw.animated_wings
    end
    if type(raw.invert_pitch) == "boolean" then
        cfg.invert_pitch = raw.invert_pitch
    end
    if type(raw.thruster_lights) == "boolean" then
        cfg.thruster_lights = raw.thruster_lights
    end
    if type(raw.engine_audio) == "boolean" then
        cfg.engine_audio = raw.engine_audio
    end
    if type(raw.shell_offset_x) == "number" then
        cfg.shell_offset_x = Sim.clamp(raw.shell_offset_x, -2.0, 2.0)
    end
    if type(raw.shell_offset_y) == "number" then
        cfg.shell_offset_y = Sim.clamp(raw.shell_offset_y, -2.0, 2.0)
    end
    if type(raw.shell_offset_z) == "number" then
        cfg.shell_offset_z = Sim.clamp(raw.shell_offset_z, -2.0, 2.0)
    end
    if type(raw.show_hud) == "boolean" then
        cfg.show_hud = raw.show_hud
    end
    if type(raw.use_mph) == "boolean" then
        cfg.use_mph = raw.use_mph
    end
    if type(raw.wheel_slowmo) == "boolean" then
        cfg.wheel_slowmo = raw.wheel_slowmo
    end
    if type(raw.wall_hover) == "boolean" then
        cfg.wall_hover = raw.wall_hover
    end
    return cfg
end

function Sim.new_state(cfg: OppressorConfig): OppressorState
    local s: OppressorState = {
        flight_active = false,
        boost_charge = 1.0,
        boost_remaining_s = 0.0,
        weapon_mode = "HOMING",
        missiles_ammo = cfg.max_missiles,
        weapon_cooldown_s = 0.0,
        lock_state = "IDLE",
        lock_progress = 0.0,
        lock_target = nil,
        lock_beep_accum_s = 0.0,
        cm_ammo = cfg.max_countermeasures,
        cm_cooldown_s = 0.0,
        chaff_active_s = 0.0,
        cm_fx = {},
        next_missile_id = 1,
        missiles = {},
        altitude_agl = 0.0,
        airborne = false,
        wings_deployed = false,
        wall_active = false,
        wall_nx = 0.0,
        wall_ny = 0.0,
        wall_dist = 0.0,
        inverted = false,
        invert_hold_s = 0.0,
        invert_grace_s = 0.0,
        speed_limit_mps = nil,
        pitch_rad = 0.0,
        roll_rad = 0.0,
        flight_yaw_rad = nil,
        wing_fold = 0.0,
        fin_retract = 1.0,
        wing_bank_rad = 0.0,
        mg_barrel_toggle = false,
        missile_pod_toggle = false,
        jet_heat = 0.0,
        total_missiles_fired = 0,
        total_boosts = 0,
    }
    Sim.apply_weapon_loadout(s, cfg)
    return s
end

-- Authentic Oppressor Mk II rocket boost:
-- Fires when charge >= 0.99 and boost is pressed; recharges while off throttle (or always if easy_recharge).
function Sim.step_boost(
    state: OppressorState,
    cfg: OppressorConfig,
    dt: number,
    throttle_active: boolean,
    want_boost: boolean,
    braking: boolean?
): (boolean, boolean)
    local step_dt = Sim.clamp(dt, 0.001, 0.1)
    local triggered = false

    if braking then
        -- A held brake cancels thrust immediately and discards simultaneous boost presses.
        state.boost_remaining_s = 0.0
    elseif want_boost and state.boost_remaining_s <= 0.0 and state.boost_charge >= 0.99 then
        state.boost_remaining_s = cfg.boost_duration_s
        state.boost_charge = 0.0
        state.total_boosts += 1
        triggered = true
    end

    if state.boost_remaining_s > 0.0 then
        state.boost_remaining_s = math.max(0.0, state.boost_remaining_s - step_dt)
        return triggered, true
    end

    local can_recharge = cfg.easy_recharge or not throttle_active
    if can_recharge and state.boost_charge < 1.0 then
        state.boost_charge = Sim.clamp(state.boost_charge + cfg.boost_recharge_rate * step_dt, 0.0, 1.0)
    end

    return triggered, false
end

-- The hover cushion and the speed profile share a landing threshold. The higher
-- takeoff threshold prevents repeated mode switches over bumps or noisy probes.
local HOVER_MARGIN_M = 0.85
local TAKEOFF_MARGIN_M = 1.65

function Sim.step_speed_limit(
    state: OppressorState, cfg: OppressorConfig, dt: number, agl: number?, boost_active: boolean
): number
    if agl ~= nil then
        if agl <= cfg.hover_height_m + HOVER_MARGIN_M then
            state.airborne = false
        elseif agl >= cfg.hover_height_m + TAKEOFF_MARGIN_M then
            state.airborne = true
        end
    elseif state.speed_limit_mps == nil then
        state.airborne = true
    end

    local limit = if state.inverted then cfg.max_road_mps elseif state.airborne then cfg.max_air_mps else cfg.max_road_mps
    local previous = state.speed_limit_mps
    if boost_active then
        limit = cfg.max_boost_mps
    elseif previous ~= nil then
        -- Ease out of boost and into a lower limit. Thrust still controls acceleration.
        limit = math.max(limit, previous - 12.0 * dt)
    end
    state.speed_limit_mps = limit
    return limit
end

function Sim.cap_horizontal_speed(vx: number, vy: number, limit: number): (number, number)
    local sq = vx * vx + vy * vy
    if sq > limit * limit then
        local scale = limit / math.sqrt(sq)
        return vx * scale, vy * scale
    end
    return vx, vy
end

function Sim.brake_horizontal(vx: number, vy: number, dt: number): (number, number)
    local decay = math.exp(-5.5 * dt)
    return vx * decay, vy * decay
end

function Sim.step_flight(
    state: OppressorState,
    cfg: OppressorConfig,
    dt: number,
    input: FlightInput,
    pose: BikePose,
    boost_active: boolean,
    boost_triggered: boolean
): FlightOutput
    local step_dt = Sim.clamp(dt, 0.001, 0.1)

    local throttle = Sim.clamp(input.throttle, -1.0, 1.0)
    local steer = Sim.clamp(input.steer, -1.0, 1.0)
    local climb = Sim.clamp(input.climb, -1.0, 1.0)

    -- Authoritative flight yaw prevents donor torque/Euler jitter from drifting straight-line flight
    local base_yaw = state.flight_yaw_rad
    if base_yaw == nil or (not state.inverted and state.invert_grace_s <= 0.0 and math.abs(Sim.angle_diff(base_yaw, pose.yaw_rad)) > 0.65) then
        base_yaw = Sim.normalize_angle(pose.yaw_rad)
    end
    local yaw_rad = Sim.normalize_angle(base_yaw + steer * cfg.yaw_rate_rad_s * step_dt)
    state.flight_yaw_rad = yaw_rad

    local fx, fy, _fz = Sim.forward_from_rot(0.0, yaw_rad)
    local rx, ry, _rz = Sim.right_from_yaw(yaw_rad)
    local measured_agl = if pose.ground_z ~= nil then math.max(0.0, pose.z - pose.ground_z) else nil
    local agl = measured_agl or state.altitude_agl
    state.altitude_agl = agl

    local vx = pose.vx
    local vy = pose.vy
    local vz = pose.vz

    -- Validate vertical skyscraper wall probe (steep vertical surface normal).
    local wall = pose.wall
    local wnx = 0.0
    local wny = 0.0
    local wall_valid = false
    if cfg.wall_hover and wall ~= nil and math.abs(wall.nz) < 0.35 then
        local h_len = math.sqrt(wall.nx * wall.nx + wall.ny * wall.ny)
        if h_len >= 0.85 and wall.dist >= 0.1 then
            wnx = wall.nx / h_len
            wny = wall.ny / h_len
            wall_valid = true
        end
    end

    if not cfg.wall_hover then
        state.wall_active = false
        state.inverted = false
        state.invert_hold_s = 0.0
        state.invert_grace_s = 0.0
    end

    if input.airbrake then
        state.wall_active = false
        state.inverted = false
        state.invert_hold_s = 0.0
        state.invert_grace_s = 0.0
        state.wings_deployed = false
    end

    -- Enter vertical skyscraper wall-hover when riding into a vertical building wall.
    if cfg.wall_hover and not state.wall_active and not state.inverted and not input.airbrake and wall_valid and wall ~= nil and wall.dist <= 2.35 then
        local facing_dot = fx * wnx + fy * wny
        if facing_dot < -0.50 and (throttle > 0.10 or boost_active or climb > 0.15) then
            state.wall_active = true
            state.wall_nx = wnx
            state.wall_ny = wny
            state.wall_dist = wall.dist
            state.invert_hold_s = 0.0
        end
    end

    -- Active vertical wall-hover step (ride/hover vertically along skyscrapers + peel off upside-down).
    if state.wall_active then
        local stay_on_wall = wall_valid and wall ~= nil and wall.dist <= 4.2 and not input.airbrake
        if stay_on_wall and measured_agl ~= nil and throttle < -0.05 and measured_agl <= cfg.hover_height_m + 0.15 then
            stay_on_wall = false
        end
        if not stay_on_wall then
            state.wall_active = false
            state.invert_hold_s = 0.0
        else
            local w_alpha = Sim.clamp(10.0 * step_dt, 0.0, 1.0)
            local snx = Sim.lerp(state.wall_nx, wnx, w_alpha)
            local sny = Sim.lerp(state.wall_ny, wny, w_alpha)
            local slen = math.sqrt(snx * snx + sny * sny)
            if slen > 1e-5 then
                state.wall_nx = snx / slen
                state.wall_ny = sny / slen
            end
            if wall ~= nil then
                state.wall_dist = wall.dist
            end

            -- Sustained climb + forward thrust along the wall peels upside down.
            if climb > 0.55 and (throttle > 0.25 or boost_active) then
                state.invert_hold_s += step_dt
            else
                state.invert_hold_s = math.max(0.0, state.invert_hold_s - 2.0 * step_dt)
            end

            if state.invert_hold_s >= 0.35 then
                state.wall_active = false
                state.inverted = true
                state.airborne = true
                state.wings_deployed = true
                state.invert_hold_s = 0.0
                state.invert_grace_s = 0.55
                vx = state.wall_nx * 14.0
                vy = state.wall_ny * 14.0
                vz = math.max(vz, 6.5)
                yaw_rad = Sim.normalize_angle(math.atan2(-state.wall_nx, state.wall_ny))
                state.flight_yaw_rad = yaw_rad
                state.roll_rad = math.pi
                state.pitch_rad = 1.42
                fx, fy, _fz = Sim.forward_from_rot(0.0, yaw_rad)
                rx, ry, _rz = Sim.right_from_yaw(yaw_rad)
            else
                -- Perpendicular wall cushion + horizontal facade strafe + vertical wall thrust.
                local peel_t = Sim.clamp(state.invert_hold_s / 0.35, 0.0, 1.0)
                local target_dist = Sim.clamp(cfg.hover_height_m + 0.15, 0.95, 1.55) + peel_t * 0.35
                local dist_err = target_dist - state.wall_dist
                local v_norm = vx * state.wall_nx + vy * state.wall_ny
                local wall_push = Sim.clamp(dist_err * 14.0 - v_norm * 5.0, -10.0, 12.0)

                local tx = -state.wall_ny
                local ty = state.wall_nx
                local v_tang = vx * tx + vy * ty
                local new_v_tang = Sim.lerp(v_tang, -steer * 12.0, Sim.clamp(6.0 * step_dt, 0.0, 1.0))

                vx = state.wall_nx * wall_push + tx * new_v_tang
                vy = state.wall_ny * wall_push + ty * new_v_tang

                local target_vz = 0.0
                if boost_active then
                    target_vz = 34.0
                elseif throttle > 0.05 then
                    target_vz = throttle * 22.0
                elseif throttle < -0.05 then
                    target_vz = throttle * 16.0
                end
                vz = Sim.lerp(vz, target_vz, Sim.clamp(7.5 * step_dt, 0.0, 1.0))
                vz = Sim.clamp(vz, -18.0, 36.0)

                local wall_yaw = Sim.normalize_angle(math.atan2(state.wall_nx, -state.wall_ny))
                yaw_rad = Sim.normalize_angle(yaw_rad + Sim.angle_diff(yaw_rad, wall_yaw) * Sim.clamp(10.0 * step_dt, 0.0, 1.0))
                state.flight_yaw_rad = yaw_rad

                local att_w = Sim.clamp(9.0 * step_dt, 0.0, 1.0)
                local target_wall_pitch = Sim.lerp(1.32, 1.54, peel_t)
                local pitch_w = Sim.lerp(state.pitch_rad, target_wall_pitch, att_w)
                local roll_w = Sim.normalize_angle(state.roll_rad + Sim.angle_diff(state.roll_rad, -steer * 0.25) * att_w)
                state.pitch_rad = pitch_w
                state.roll_rad = roll_w
                state.airborne = false
                state.wings_deployed = false

                local spd_w = math.sqrt(vx * vx + vy * vy + vz * vz)
                return {
                    vx = vx,
                    vy = vy,
                    vz = vz,
                    pitch_rad = pitch_w,
                    roll_rad = roll_w,
                    yaw_rad = yaw_rad,
                    altitude_agl = agl,
                    speed_mps = spd_w,
                    boost_active = boost_active,
                }
            end
        end
    end

    -- Low ground proximity flips upside-down flight back upright.
    if state.inverted and measured_agl ~= nil and measured_agl <= cfg.hover_height_m + 0.85 then
        state.inverted = false
        state.invert_hold_s = 0.0
    end

    -- GTA Online authentic climb gating: ascending requires active forward thrust (throttle or boost) and no handbrake.
    -- Without throttle/boost/handbrake, pulling back tilts the nose subtly and drifts gently backward instead of climbing.
    local has_thrust = throttle > 0.05 or boost_active
    local gentle_reverse = (not input.airbrake) and (not state.inverted) and (math.abs(throttle) <= 0.05) and (climb > 0.05)
    local effective_climb = 0.0
    if not input.airbrake then
        if climb > 0.05 then
            if has_thrust then
                local thrust_scale = if boost_active then 1.0 else Sim.clamp((throttle - 0.05) / 0.25, 0.25, 1.0)
                effective_climb = climb * thrust_scale
            end
        elseif climb < -0.05 then
            effective_climb = climb
        end
    end

    -- Target visual pitch & bank angles (radians)
    local target_pitch = Sim.clamp(effective_climb * 0.48 - throttle * 0.06, -cfg.max_pitch_rad, cfg.max_pitch_rad)
    if gentle_reverse then
        target_pitch = Sim.clamp(climb * 0.14, -cfg.max_pitch_rad, cfg.max_pitch_rad)
    end
    local target_roll = Sim.clamp(-steer * cfg.max_bank_rad, -cfg.max_bank_rad, cfg.max_bank_rad)
    if not state.wall_active and not state.inverted and measured_agl ~= nil and agl < cfg.hover_height_m + HOVER_MARGIN_M and pose.ground_nz ~= nil and pose.ground_nz > 0.45 then
        local gnx = pose.ground_nx or 0.0
        local gny = pose.ground_ny or 0.0
        local gnz = pose.ground_nz
        local slope_w = Sim.clamp(1.0 - math.max(0.0, agl - cfg.hover_height_m) / HOVER_MARGIN_M, 0.0, 1.0)
        local slope_pitch = Sim.clamp(math.atan(-(fx * gnx + fy * gny) / gnz), -0.45, 0.45)
        local slope_roll = Sim.clamp(math.atan((rx * gnx + ry * gny) / gnz), -0.35, 0.35)
        target_pitch = Sim.clamp(target_pitch + slope_pitch * slope_w, -cfg.max_pitch_rad, cfg.max_pitch_rad)
        target_roll = Sim.clamp(target_roll + slope_roll * slope_w, -cfg.max_bank_rad, cfg.max_bank_rad)
    end
    local inv_pitch_input = 0.0
    local holding_balance = false
    local roll_alpha = Sim.clamp(if input.airbrake then (6.5 * step_dt) else (8.5 * step_dt), 0.0, 1.0)
    local pitch_alpha = roll_alpha

    if state.inverted then
        local inv_sign = if state.roll_rad < 0.0 then -1.0 else 1.0
        state.invert_grace_s = math.max(0.0, state.invert_grace_s - step_dt)
        local peel_grace = (not input.airbrake) and (state.invert_grace_s > 0.0) and (throttle > 0.20 or boost_active)
        holding_balance = (not input.airbrake)
            and (peel_grace or ((throttle > 0.20 or boost_active) and (climb < -0.15) and (math.abs(steer) <= 0.85)))
            and (measured_agl == nil or measured_agl > cfg.hover_height_m + 0.85)
        if holding_balance then
            inv_pitch_input = if peel_grace and climb >= -0.15 then 0.15 else -climb
            target_pitch = Sim.clamp(inv_pitch_input * 0.95, -1.15, 0.95)
            target_roll = Sim.normalize_angle(inv_sign * math.pi + steer * cfg.max_bank_rad)
            roll_alpha = Sim.clamp(11.0 * step_dt, 0.0, 1.0)
            pitch_alpha = Sim.clamp(6.5 * step_dt, 0.0, 1.0)
        else
            -- Automatic self-righting: smoothly roll back upright when not actively balancing upside down.
            roll_alpha = Sim.clamp(if input.airbrake then (7.0 * step_dt) else (3.8 * step_dt), 0.0, 1.0)
            pitch_alpha = roll_alpha
        end
    end

    local pitch_rad = Sim.lerp(state.pitch_rad, target_pitch, pitch_alpha)
    local roll_rad = Sim.normalize_angle(state.roll_rad + Sim.angle_diff(state.roll_rad, target_roll) * roll_alpha)
    if state.inverted and not holding_balance and (math.abs(roll_rad) < 1.85 or input.airbrake) then
        state.inverted = false
        state.invert_hold_s = 0.0
        state.invert_grace_s = 0.0
    end
    state.pitch_rad = pitch_rad
    state.roll_rad = roll_rad

    if input.airbrake then
        vx, vy = Sim.brake_horizontal(vx, vy, step_dt)
    else
        if throttle > 0.05 then
            local hover_thrust_mult = if not state.airborne then 1.18 else 1.0
            vx += fx * throttle * cfg.flight_accel_mps2 * hover_thrust_mult * step_dt
            vy += fy * throttle * cfg.flight_accel_mps2 * hover_thrust_mult * step_dt
        elseif throttle < -0.05 then
            vx += fx * throttle * cfg.flight_reverse_mps2 * step_dt
            vy += fy * throttle * cfg.flight_reverse_mps2 * step_dt
        elseif gentle_reverse then
            local v_fwd = (vx * fx + vy * fy) * math.exp(-0.95 * step_dt)
            local v_lat = (vx * rx + vy * ry) * math.exp(-4.0 * step_dt)
            vx = fx * v_fwd + rx * v_lat
            vy = fy * v_fwd + ry * v_lat
            local back_x = -fx
            local back_y = -fy
            local back_accel = climb * 6.0 * step_dt
            vx += back_x * back_accel
            vy += back_y * back_accel
            local new_back_speed = vx * back_x + vy * back_y
            local max_back_speed = climb * 4.5
            if new_back_speed > max_back_speed then
                local excess = new_back_speed - max_back_speed
                vx -= back_x * excess
                vy -= back_y * excess
            end
        else
            -- Asymmetric aerodynamic damping matching GTA V vecLinearDamping (lateral 4.0 vs longitudinal 0.95).
            local v_fwd = (vx * fx + vy * fy) * math.exp(-0.95 * step_dt)
            local v_lat = (vx * rx + vy * ry) * math.exp(-4.0 * step_dt)
            vx = fx * v_fwd + rx * v_lat
            vy = fy * v_fwd + ry * v_lat
        end
    end

    local bfx, bfy, bfz = Sim.forward_from_rot(pitch_rad, yaw_rad)
    if boost_triggered then
        vx += bfx * cfg.boost_impulse_mps
        vy += bfy * cfg.boost_impulse_mps
        if math.abs(bfz) > 0.06 then
            vz += bfz * (cfg.boost_impulse_mps * 0.65)
        end
    elseif boost_active then
        vx += bfx * (cfg.boost_impulse_mps * 1.25) * step_dt
        vy += bfy * (cfg.boost_impulse_mps * 1.25) * step_dt
        if math.abs(bfz) > 0.06 then
            vz += bfz * (cfg.boost_impulse_mps * 0.75) * step_dt
        end
    end

    if state.airborne and not input.airbrake and not state.inverted and climb < -0.15 and vz < -1.0 then
        local dive_fwd = (-climb) * 8.5 * step_dt
        vx += fx * dive_fwd
        vy += fy * dive_fwd
    end

    -- Align lateral slip quickly when flying straight and smoothly when carving turns
    local horiz_speed = math.sqrt(vx * vx + vy * vy)
    if horiz_speed > 2.0 then
        local forward_dot = vx * fx + vy * fy
        local sign = if forward_dot >= -0.5 then 1.0 else -1.0
        local aligned_vx = fx * horiz_speed * sign
        local aligned_vy = fy * horiz_speed * sign
        local carve_rate = if math.abs(steer) < 0.05 then 8.5 else 4.2
        local carve = Sim.clamp(carve_rate * step_dt, 0.0, 1.0)
        vx = Sim.lerp(vx, aligned_vx, carve)
        vy = Sim.lerp(vy, aligned_vy, carve)
    end

    local limit = Sim.step_speed_limit(state, cfg, step_dt, measured_agl, boost_active)
    if state.inverted then
        state.airborne = true
    end
    if input.airbrake then
        state.wings_deployed = false
    elseif state.airborne or state.inverted then
        state.wings_deployed = true
    elseif measured_agl ~= nil then
        if measured_agl >= cfg.hover_height_m + 1.25 then
            state.wings_deployed = true
        elseif measured_agl <= cfg.hover_height_m + 0.60 then
            state.wings_deployed = false
        end
    end
    vx, vy = Sim.cap_horizontal_speed(vx, vy, limit)

    -- Altitude & vertical control
    if input.airbrake then
        -- Handbrake strictly brakes & descends toward hover cushion; never ascends.
        vz = Sim.lerp(vz, -11.0, Sim.clamp(7.0 * step_dt, 0.0, 1.0))
        if measured_agl ~= nil then
            local hover_vz = Sim.clamp((cfg.hover_height_m - measured_agl) * 3.0, -11.0, 4.0)
            vz = math.max(vz, hover_vz)
        end
    elseif state.inverted then
        if holding_balance and math.abs(inv_pitch_input) > 0.05 then
            local target_inv_vz = if inv_pitch_input > 0.0 then inv_pitch_input * 16.0 else inv_pitch_input * 17.5
            vz = Sim.lerp(vz, target_inv_vz, Sim.clamp(6.5 * step_dt, 0.0, 1.0))
        else
            vz = Sim.lerp(vz, -0.6, Sim.clamp(6.0 * step_dt, 0.0, 1.0))
        end
    elseif boost_active and math.abs(bfz) > 0.06 then
        if bfz < 0.0 and measured_agl ~= nil then
            local hover_floor = Sim.clamp((cfg.hover_height_m - measured_agl) * 3.5, -cfg.dive_speed_mps, 6.0)
            vz = math.max(vz, hover_floor)
        end
    elseif math.abs(effective_climb) > 0.05 then
        local target_vz = if effective_climb > 0 then effective_climb * cfg.climb_speed_mps else effective_climb * cfg.dive_speed_mps
        vz = Sim.lerp(vz, target_vz, Sim.clamp(6.5 * step_dt, 0.0, 1.0))
        if effective_climb < 0 and measured_agl ~= nil then
            local hover_floor = Sim.clamp((cfg.hover_height_m - measured_agl) * 3.5, -cfg.dive_speed_mps, 6.0)
            vz = math.max(vz, hover_floor)
        end
    elseif pose.ground_z ~= nil and agl < cfg.hover_height_m + HOVER_MARGIN_M then
        -- Ground-effect hover cushion
        local height_err = cfg.hover_height_m - agl
        local spring_acc = height_err * cfg.hover_spring - vz * cfg.hover_damping
        vz = Sim.clamp(vz + spring_acc * step_dt, -8.0, 12.0)
    else
        -- Mid-air hands-off drift: gently sink toward -air_sink_mps until caught by hover cushion
        local target_sink = -math.max(0.0, cfg.air_sink_mps)
        vz = Sim.lerp(vz, target_sink, Sim.clamp(4.0 * step_dt, 0.0, 1.0))
    end

    vz = Sim.clamp(vz, -24.0, 22.0)

    local total_speed = math.sqrt(vx * vx + vy * vy + vz * vz)
    return {
        vx = vx,
        vy = vy,
        vz = vz,
        pitch_rad = pitch_rad,
        roll_rad = roll_rad,
        yaw_rad = yaw_rad,
        altitude_agl = agl,
        speed_mps = total_speed,
        boost_active = boost_active,
    }
end

function Sim.step_wing_anim(
    state: OppressorState,
    cfg: OppressorConfig,
    dt: number,
    active: boolean,
    airborne: boolean,
    speed_mps: number,
    airbrake: boolean,
    boost_active: boolean,
    _steer: number,
    reverse_flare: number?
): WingPose
    local step_dt = Sim.clamp(dt, 0.001, 0.1)
    local alpha = Sim.clamp(5.5 * step_dt, 0.0, 1.0)

    -- Lower skids stay rigidly fixed; only the 4 upper extendable wings animate.
    state.wing_fold = 0.0
    state.wing_bank_rad = 0.0

    if not cfg.animated_wings then
        state.fin_retract = Sim.lerp(state.fin_retract, 0.0, alpha)
        return {
            wing_l_roll_rad = 0.0,
            wing_r_roll_rad = 0.0,
            fins_l_dx = 0.0,
            fins_r_dx = 0.0,
        }
    end

    -- Upper extendable wings stay retracted on ground hover or braking,
    -- flare partway during stick-back gentle reverse, and extend fully once airborne.
    local target_retract = 1.0
    if active and not airbrake then
        if airborne then
            target_retract = 0.0
        elseif reverse_flare ~= nil and reverse_flare > 0.05 then
            local flare = Sim.clamp(reverse_flare, 0.0, 1.0)
            target_retract = 1.0 - flare * 0.48
        end
    end

    state.fin_retract = Sim.lerp(state.fin_retract, target_retract, alpha)

    return {
        wing_l_roll_rad = 0.0,
        wing_r_roll_rad = 0.0,
        fins_l_dx = Sim.lerp(-0.14, 0.18, state.fin_retract),
        fins_r_dx = Sim.lerp(0.14, -0.18, state.fin_retract),
    }
end

function Sim.clear_lock(state: OppressorState)
    state.lock_state = "IDLE"
    state.lock_progress = 0.0
    state.lock_target = nil
    state.lock_beep_accum_s = 0.0
end

local ALLOWED_WEAPONS_MAP: { [WeaponLoadout]: { WeaponMode } } = {
    ALL = Sim.WEAPON_ORDER,
    MISSILES = { "HOMING", "MISSILES" },
    EXPLOSIVE_CANNON = { "EXPLOSIVE_MG" },
    STANDARD_MG = { "STANDARD_MG" },
}

function Sim.allowed_weapons(loadout: WeaponLoadout): { WeaponMode }
    return ALLOWED_WEAPONS_MAP[loadout] or Sim.WEAPON_ORDER
end

function Sim.apply_weapon_loadout(state: OppressorState, cfg: OppressorConfig): WeaponMode
    if state.weapon_mode == "UNARMED" then
        Sim.clear_lock(state)
        return "UNARMED"
    end
    local allowed = Sim.allowed_weapons(cfg.weapon_loadout)
    local valid = false
    for _, w in ipairs(allowed) do
        if w == state.weapon_mode then
            valid = true
            break
        end
    end
    if not valid then
        state.weapon_mode = allowed[1]
    end
    if state.weapon_mode ~= "HOMING" then
        Sim.clear_lock(state)
    end
    return state.weapon_mode
end

function Sim.cycle_weapon_loadout(state: OppressorState, cfg: OppressorConfig): (WeaponLoadout, WeaponMode)
    local idx = 1
    for i, lo in ipairs(Sim.WEAPON_LOADOUTS) do
        if lo == cfg.weapon_loadout then
            idx = i
            break
        end
    end
    local next_lo = Sim.WEAPON_LOADOUTS[(idx % #Sim.WEAPON_LOADOUTS) + 1]
    cfg.weapon_loadout = next_lo
    local active_mode = Sim.apply_weapon_loadout(state, cfg)
    return next_lo, active_mode
end

function Sim.cycle_weapon(state: OppressorState, cfg: OppressorConfig?): WeaponMode
    local order = if cfg ~= nil then Sim.allowed_weapons(cfg.weapon_loadout) else Sim.WEAPON_ORDER
    if state.weapon_mode == "UNARMED" then
        state.weapon_mode = order[1]
        if state.weapon_mode ~= "HOMING" then
            Sim.clear_lock(state)
        end
        return state.weapon_mode
    end
    local idx = 1
    for i, mode in ipairs(order) do
        if mode == state.weapon_mode then
            idx = i
            break
        end
    end
    local next_mode = order[(idx % #order) + 1]
    state.weapon_mode = next_mode
    state.weapon_cooldown_s = math.min(state.weapon_cooldown_s, 0.05)
    if next_mode ~= "HOMING" then
        Sim.clear_lock(state)
    end
    return next_mode
end

function Sim.toggle_aim_mode(state: OppressorState, cfg: OppressorConfig?): WeaponMode
    if cfg ~= nil and (cfg.weapon_loadout == "EXPLOSIVE_CANNON" or cfg.weapon_loadout == "STANDARD_MG") then
        if state.weapon_mode == "UNARMED" then
            state.weapon_mode = Sim.allowed_weapons(cfg.weapon_loadout)[1]
        end
        return Sim.apply_weapon_loadout(state, cfg)
    end
    if state.weapon_mode == "UNARMED" then
        state.weapon_mode = "HOMING"
    elseif state.weapon_mode == "HOMING" then
        state.weapon_mode = "MISSILES"
        Sim.clear_lock(state)
    else
        state.weapon_mode = "HOMING"
    end
    return state.weapon_mode
end

function Sim.cycle_countermeasure(cfg: OppressorConfig): CountermeasureMode
    if cfg.countermeasure_mode == "FLARES" then
        cfg.countermeasure_mode = "CHAFF"
    else
        cfg.countermeasure_mode = "FLARES"
    end
    return cfg.countermeasure_mode
end

-- Scores candidates in forward cone and updates homing lock state.
-- Returns cue event: "beep" | "locked" | nil
function Sim.evaluate_lockon(
    state: OppressorState,
    cfg: OppressorConfig,
    dt: number,
    origin: Vec3,
    forward: Vec3,
    candidates: { LockCandidate }
): string?
    local step_dt = Sim.clamp(dt, 0.001, 0.1)
    if state.weapon_mode ~= "HOMING" then
        Sim.clear_lock(state)
        return nil
    end

    local fnx, fny, fnz = Sim.vec3_normalize(forward.x, forward.y, forward.z)
    local cos_limit = math.cos(cfg.lockon_half_angle_rad)

    local best: LockCandidate? = nil
    local best_score = math.huge

    for _, cand in ipairs(candidates) do
        local dx = cand.x - origin.x
        local dy = cand.y - origin.y
        local dz = cand.z - origin.z
        local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
        if dist >= 3.0 and dist <= cfg.lockon_range_m then
            local dir_x, dir_y, dir_z = dx / dist, dy / dist, dz / dist
            local dot = dir_x * fnx + dir_y * fny + dir_z * fnz
            if dot >= cos_limit then
                local angle_penalty = (1.0 - dot) * 400.0
                local stick_bonus = if state.lock_target ~= nil and state.lock_target.handle == cand.handle
                    then -28.0
                    else 0.0
                local kind_bonus = if cand.kind == "vehicle" then -15.0 else 0.0
                local score = dist + angle_penalty + stick_bonus + kind_bonus
                if score < best_score then
                    best_score = score
                    best = cand
                end
            end
        end
    end

    if best == nil then
        Sim.clear_lock(state)
        return nil
    end

    local same_target = state.lock_target ~= nil and state.lock_target.handle == best.handle
    state.lock_target = best

    if not same_target then
        state.lock_state = "ACQUIRING"
        state.lock_progress = 0.0
        state.lock_beep_accum_s = 0.0
        return "beep"
    end

    if state.lock_state == "LOCKED" then
        state.lock_progress = 1.0
        return nil
    end

    state.lock_state = "ACQUIRING"
    local rate = 1.0 / math.max(0.1, cfg.lockon_acquire_s)
    state.lock_progress = Sim.clamp(state.lock_progress + rate * step_dt, 0.0, 1.0)
    if state.lock_progress >= 1.0 then
        state.lock_state = "LOCKED"
        state.lock_beep_accum_s = 0.0
        return "locked"
    end

    state.lock_beep_accum_s += step_dt
    if state.lock_beep_accum_s >= 0.22 then
        state.lock_beep_accum_s = 0.0
        return "beep"
    end
    return nil
end

function Sim.compute_lead_point(origin: Vec3, target: LockCandidate, projectile_speed: number): Vec3
    local dx = target.x - origin.x
    local dy = target.y - origin.y
    local dz = target.z - origin.z
    local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
    local t_flight = Sim.clamp(dist / math.max(20.0, projectile_speed), 0.0, 1.2)
    return {
        x = target.x + target.vx * t_flight,
        y = target.y + target.vy * t_flight,
        z = target.z + target.vz * t_flight,
    }
end

function Sim.can_fire(state: OppressorState, cfg: OppressorConfig): boolean
    if state.weapon_mode == "UNARMED" then
        return false
    end
    if state.weapon_cooldown_s > 0.0 then
        return false
    end
    if state.weapon_mode == "EXPLOSIVE_MG" or state.weapon_mode == "STANDARD_MG" then
        return true
    end
    return cfg.infinite_missiles or state.missiles_ammo > 0
end

function Sim.spawn_missile(
    state: OppressorState,
    cfg: OppressorConfig,
    origin: Vec3,
    forward: Vec3,
    bike_vel: Vec3,
    target_handle: string?,
    homing: boolean
): (boolean, ActiveMissile?)
    if state.weapon_cooldown_s > 0.0 then
        return false, nil
    end
    if not cfg.infinite_missiles and state.missiles_ammo <= 0 then
        return false, nil
    end

    if not cfg.infinite_missiles then
        state.missiles_ammo -= 1
    end
    state.weapon_cooldown_s = cfg.missile_cooldown_s
    state.missile_pod_toggle = not state.missile_pod_toggle
    state.total_missiles_fired += 1

    local fx, fy, fz = Sim.vec3_normalize(forward.x, forward.y, forward.z)
    local base_speed = math.max(cfg.missile_speed_mps, Sim.vec3_len(bike_vel.x, bike_vel.y, bike_vel.z) + 35.0)
    local id = state.next_missile_id
    state.next_missile_id += 1

    local m: ActiveMissile = {
        id = id,
        x = origin.x + fx * 2.2,
        y = origin.y + fy * 2.2,
        z = origin.z + fz * 2.2 + 0.35,
        vx = fx * base_speed,
        vy = fy * base_speed,
        vz = fz * base_speed,
        age_s = 0.0,
        trail_accum_s = 0.0,
        homing = homing and target_handle ~= nil,
        target_handle = target_handle,
        target_kind = if state.lock_target and state.lock_target.handle == target_handle then state.lock_target.kind else nil,
    }
    table.insert(state.missiles, m)
    return true, m
end

function Sim.step_missiles(
    state: OppressorState,
    cfg: OppressorConfig,
    dt: number,
    target_positions: { [string]: Vec3 },
    ground_heights: { [number]: number }?
): ({ MissileDetonation }, { Vec3 })
    local step_dt = Sim.clamp(dt, 0.001, 0.1)
    local detonations: { MissileDetonation } = {}
    local trails: { Vec3 } = {}
    local kept: { ActiveMissile } = {}

    for _, m in ipairs(state.missiles) do
        m.age_s += step_dt
        local speed = math.max(cfg.missile_speed_mps, Sim.vec3_len(m.vx, m.vy, m.vz))
        local dir_x, dir_y, dir_z = Sim.vec3_normalize(m.vx, m.vy, m.vz)

        if m.homing and m.target_handle ~= nil then
            local tpos = target_positions[m.target_handle]
            if tpos ~= nil then
                local tx, ty, tz = tpos.x - m.x, tpos.y - m.y, tpos.z - m.z
                local tdist = math.sqrt(tx * tx + ty * ty + tz * tz)
                if tdist <= cfg.missile_hit_radius_m then
                    table.insert(detonations, {
                        id = m.id,
                        x = tpos.x,
                        y = tpos.y,
                        z = tpos.z,
                        reason = "target_hit",
                    })
                    continue
                end
                if m.age_s >= 0.15 then
                    local want_x, want_y, want_z = tx / tdist, ty / tdist, tz / tdist
                    local steer_alpha = Sim.clamp(cfg.missile_turn_rad_s * step_dt, 0.0, 1.0)
                    dir_x, dir_y, dir_z = Sim.vec3_normalize(
                        Sim.lerp(dir_x, want_x, steer_alpha),
                        Sim.lerp(dir_y, want_y, steer_alpha),
                        Sim.lerp(dir_z, want_z, steer_alpha)
                    )
                    m.vx = dir_x * speed
                    m.vy = dir_y * speed
                    m.vz = dir_z * speed
                end
            end
        end

        m.x += m.vx * step_dt
        m.y += m.vy * step_dt
        m.z += m.vz * step_dt

        -- Re-check target proximity after advancing
        if m.homing and m.target_handle ~= nil then
            local tpos = target_positions[m.target_handle]
            if tpos ~= nil then
                local dx, dy, dz = tpos.x - m.x, tpos.y - m.y, tpos.z - m.z
                if (dx * dx + dy * dy + dz * dz) <= (cfg.missile_hit_radius_m * cfg.missile_hit_radius_m) then
                    table.insert(detonations, {
                        id = m.id,
                        x = tpos.x,
                        y = tpos.y,
                        z = tpos.z,
                        reason = "target_hit",
                    })
                    continue
                end
            end
        end

        -- Check ground collision if caller provided ground height sample
        if ground_heights ~= nil then
            local gz = ground_heights[m.id]
            if gz ~= nil and m.z <= gz + 0.35 then
                table.insert(detonations, {
                    id = m.id,
                    x = m.x,
                    y = m.y,
                    z = gz,
                    reason = "ground_hit",
                })
                continue
            end
        end

        if m.age_s >= cfg.missile_lifetime_s then
            table.insert(detonations, {
                id = m.id,
                x = m.x,
                y = m.y,
                z = m.z,
                reason = "expired",
            })
            continue
        end

        m.trail_accum_s += step_dt
        if m.trail_accum_s >= 0.045 then
            m.trail_accum_s = 0.0
            table.insert(trails, { x = m.x, y = m.y, z = m.z })
        end

        table.insert(kept, m)
    end

    state.missiles = kept
    return detonations, trails
end

function Sim.reload_missiles(state: OppressorState, cfg: OppressorConfig): boolean
    if state.missiles_ammo >= cfg.max_missiles then
        return false
    end
    state.missiles_ammo = cfg.max_missiles
    return true
end

function Sim.reload_countermeasures(state: OppressorState, cfg: OppressorConfig): boolean
    if state.cm_ammo >= cfg.max_countermeasures then
        return false
    end
    state.cm_ammo = cfg.max_countermeasures
    return true
end

function Sim.deploy_countermeasure(state: OppressorState, cfg: OppressorConfig): (boolean, CountermeasureMode?)
    if state.cm_cooldown_s > 0.0 or state.cm_ammo <= 0 then
        return false, nil
    end
    state.cm_ammo -= 1
    state.cm_cooldown_s = cfg.cm_cooldown_s
    if cfg.countermeasure_mode == "CHAFF" then
        state.chaff_active_s = cfg.chaff_duration_s
    end
    return true, cfg.countermeasure_mode
end

function Sim.spawn_countermeasure_fx(
    state: OppressorState,
    mode: CountermeasureMode,
    origin: Vec3,
    forward: Vec3,
    right: Vec3,
    bike_vel: Vec3
)
    local fnx, fny, fnz = Sim.vec3_normalize(forward.x, forward.y, forward.z)
    local rnx, rny, rnz = Sim.vec3_normalize(right.x, right.y, right.z)

    if mode == "FLARES" then
        for idx, side in ipairs({ -1.0, 1.0 }) do
            table.insert(state.cm_fx, {
                kind = "FLARES",
                x = origin.x - fnx * 1.8 + rnx * (side * 1.1),
                y = origin.y - fny * 1.8 + rny * (side * 1.1),
                z = origin.z - fnz * 1.8 + rnz * (side * 1.1) + 0.25,
                vx = bike_vel.x * 0.35 - fnx * 7.0 + rnx * (side * 8.5),
                vy = bike_vel.y * 0.35 - fny * 7.0 + rny * (side * 8.5),
                vz = bike_vel.z * 0.35 - fnz * 7.0 + 3.0,
                age_s = 0.0,
                max_age_s = 2.8,
                puff_accum_s = 0.0,
                seed = idx * 1.7,
            })
        end
        -- Flares divert nearby incoming homing missiles
        for _, m in ipairs(state.missiles) do
            if m.homing then
                local dx, dy, dz = m.x - origin.x, m.y - origin.y, m.z - origin.z
                if (dx * dx + dy * dy + dz * dz) <= 8100.0 then
                    m.homing = false
                    m.target_handle = nil
                    m.target_kind = nil
                end
            end
        end
    else
        local pattern: { { number } } = {
            { -1.8, -0.7, 0.3 },
            { 1.8, 0.7, 0.3 },
            { -1.3, 0.9, 1.1 },
            { 1.3, -0.9, 1.1 },
            { -2.4, -0.4, -0.6 },
            { 2.4, 0.4, -0.6 },
        }
        for idx, pat in ipairs(pattern) do
            local back = 2.0 + idx * 0.22
            local side_off = pat[1] * 0.55
            local up_off = 0.2 + pat[3] * 0.35
            table.insert(state.cm_fx, {
                kind = "CHAFF",
                x = origin.x - fnx * back + rnx * side_off,
                y = origin.y - fny * back + rny * side_off,
                z = origin.z - fnz * back + rnz * side_off + up_off,
                vx = bike_vel.x * 0.2 - fnx * 4.5 + rnx * (pat[1] * 3.8),
                vy = bike_vel.y * 0.2 - fny * 4.5 + rny * (pat[1] * 3.8),
                vz = pat[3] * 2.4,
                age_s = 0.0,
                max_age_s = 2.0,
                puff_accum_s = 0.0,
                seed = idx * 2.3,
            })
        end
    end
end

function Sim.step_countermeasure_fx(state: OppressorState, dt: number): { CountermeasurePuff }
    local step_dt = Sim.clamp(dt, 0.001, 0.1)
    local puffs: { CountermeasurePuff } = {}
    local kept: { ActiveCountermeasureFx } = {}

    for _, fx in ipairs(state.cm_fx) do
        fx.age_s += step_dt
        if fx.age_s >= fx.max_age_s then
            continue
        end

        if fx.kind == "FLARES" then
            fx.vz -= 7.8 * step_dt
            local drag = math.exp(-0.55 * step_dt)
            fx.vx *= drag
            fx.vy *= drag
            fx.x += fx.vx * step_dt
            fx.y += fx.vy * step_dt
            fx.z += fx.vz * step_dt

            fx.puff_accum_s += step_dt
            if fx.puff_accum_s >= 0.18 then
                fx.puff_accum_s = 0.0
                table.insert(puffs, { kind = "FLARES", x = fx.x, y = fx.y, z = fx.z })
            end
        else
            local drag = math.exp(-2.8 * step_dt)
            fx.vx *= drag
            fx.vy *= drag
            fx.vz = fx.vz * drag - 0.35 * step_dt
            fx.x += fx.vx * step_dt
            fx.y += fx.vy * step_dt
            fx.z += fx.vz * step_dt

            fx.puff_accum_s += step_dt
            if fx.age_s <= 0.75 and fx.puff_accum_s >= 0.28 then
                fx.puff_accum_s = 0.0
                table.insert(puffs, { kind = "CHAFF", x = fx.x, y = fx.y, z = fx.z })
            end
        end

        table.insert(kept, fx)
    end

    state.cm_fx = kept
    return puffs
end

function Sim.step_timers(state: OppressorState, dt: number)
    local step_dt = Sim.clamp(dt, 0.001, 0.1)
    if state.weapon_cooldown_s > 0.0 then
        state.weapon_cooldown_s = math.max(0.0, state.weapon_cooldown_s - step_dt)
    end
    if state.cm_cooldown_s > 0.0 then
        state.cm_cooldown_s = math.max(0.0, state.cm_cooldown_s - step_dt)
    end
    if state.chaff_active_s > 0.0 then
        state.chaff_active_s = math.max(0.0, state.chaff_active_s - step_dt)
    end
end

function Sim.escape_json(text: string): string
    local escaped = string.gsub(text, '[%z\1-\31\\"]', function(ch: string): string
        if ch == "\\" then
            return "\\\\"
        elseif ch == '"' then
            return '\\"'
        elseif ch == "\b" then
            return "\\b"
        elseif ch == "\f" then
            return "\\f"
        elseif ch == "\n" then
            return "\\n"
        elseif ch == "\r" then
            return "\\r"
        elseif ch == "\t" then
            return "\\t"
        end
        return string.format("\\u%04x", string.byte(ch))
    end)
    return escaped
end

function Sim.encode_vise_menu_json(menu_id: string, title: string, description: string, items: { MenuItemDef }): string
    local chunks: { string } = {}
    for i, item in ipairs(items) do
        if item.kind == "toggle" then
            chunks[i] = string.format(
                '{"id":"%s","label":"%s","description":"%s","type":"toggle","value":%s}',
                Sim.escape_json(item.id),
                Sim.escape_json(item.label),
                Sim.escape_json(item.description),
                if item.value == true then "true" else "false"
            )
        else
            chunks[i] = string.format(
                '{"id":"%s","label":"%s","description":"%s","type":"action"}',
                Sim.escape_json(item.id),
                Sim.escape_json(item.label),
                Sim.escape_json(item.description)
            )
        end
    end
    return string.format(
        '{"menus":[{"id":"%s","title":"%s","description":"%s","items":[%s]}]}',
        Sim.escape_json(menu_id),
        Sim.escape_json(title),
        Sim.escape_json(description),
        table.concat(chunks, ",")
    )
end

local function unescape_json_str(raw: string): string
    local out: { string } = {}
    local i = 1
    local len = #raw
    while i <= len do
        local ch = string.sub(raw, i, i)
        if ch == "\\" and i < len then
            local nxt = string.sub(raw, i + 1, i + 1)
            if nxt == '"' or nxt == "\\" or nxt == "/" then
                table.insert(out, nxt)
                i += 2
            elseif nxt == "n" then
                table.insert(out, "\n")
                i += 2
            elseif nxt == "r" then
                table.insert(out, "\r")
                i += 2
            elseif nxt == "t" then
                table.insert(out, "\t")
                i += 2
            elseif nxt == "b" then
                table.insert(out, "\b")
                i += 2
            elseif nxt == "f" then
                table.insert(out, "\f")
                i += 2
            else
                table.insert(out, nxt)
                i += 2
            end
        else
            table.insert(out, ch)
            i += 1
        end
    end
    return table.concat(out)
end

local function extract_json_str(raw: string, key: string): string?
    local key_token = '"' .. key .. '"'
    local start_idx = 1
    while true do
        local kpos, kend = string.find(raw, key_token, start_idx, true)
        if not kpos or not kend then
            return nil
        end
        local colon = string.match(raw, "^%s*:%s*()", kend + 1)
        if colon and string.sub(raw, colon, colon) == '"' then
            local i = colon + 1
            local len = #raw
            while i <= len do
                local c = string.sub(raw, i, i)
                if c == "\\" then
                    i += 2
                elseif c == '"' then
                    return unescape_json_str(string.sub(raw, colon + 1, i - 1))
                else
                    i += 1
                end
            end
            return nil
        end
        start_idx = kend + 1
    end
end

local function extract_json_num(raw: string, key: string): number?
    local key_token = '"' .. key .. '"'
    local start_idx = 1
    while true do
        local kpos, kend = string.find(raw, key_token, start_idx, true)
        if not kpos or not kend then
            return nil
        end
        local num_str = string.match(raw, "^%s*:%s*(-?%d+%.?%d*)", kend + 1)
        if num_str then
            return tonumber(num_str)
        end
        start_idx = kend + 1
    end
end

local function extract_json_bool_val(raw: string, key: string): boolean?
    local key_token = '"' .. key .. '"'
    local start_idx = 1
    while true do
        local kpos, kend = string.find(raw, key_token, start_idx, true)
        if not kpos or not kend then
            return nil
        end
        local bstr = string.match(raw, "^%s*:%s*(%a+)", kend + 1)
        if bstr == "true" then
            return true
        elseif bstr == "false" then
            return false
        end
        start_idx = kend + 1
    end
end

function Sim.parse_vise_menu_cmd(raw: string): MenuCommand?
    if type(raw) ~= "string" or #raw == 0 then
        return nil
    end
    local seq = extract_json_num(raw, "seq")
    local menu_id = extract_json_str(raw, "menu_id")
    local item_id = extract_json_str(raw, "item_id")
    local cmd_type = extract_json_str(raw, "type")
    if seq == nil or seq <= 0 or seq > 9007199254740991 or seq ~= math.floor(seq)
        or menu_id == nil or menu_id == "" or item_id == nil or item_id == ""
        or (cmd_type ~= "toggle" and cmd_type ~= "action") then
        return nil
    end
    local val = extract_json_bool_val(raw, "value")
    if cmd_type == "toggle" and val == nil then
        return nil
    end
    return {
        session = extract_json_str(raw, "session"),
        seq = seq,
        menu_id = menu_id,
        item_id = item_id,
        kind = cmd_type :: ("action" | "toggle"),
        value = val == true,
    }
end

local AIR_SINK_STEPS = { 0.0, 0.7, 1.05, 1.5, 2.2 }
local HOVER_HEIGHT_STEPS = { 0.75, 0.90, 1.20, 1.70 }

type SpeedPreset = {
    label: string,
    road: number,
    air: number,
    boost: number,
}

local SPEED_PRESETS: { SpeedPreset } = {
    { label = "GTA Online (209/175)", road = 208.7 / 3.6, air = 175.0 / 3.6, boost = 135.0 * 0.44704 },
    { label = "Fast (250/215)", road = 250.0 / 3.6, air = 215.0 / 3.6, boost = 275.0 / 3.6 },
    { label = "Chill (155/130)", road = 155.0 / 3.6, air = 130.0 / 3.6, boost = 185.0 / 3.6 },
}

function Sim.cycle_air_sink(cfg: OppressorConfig): number
    local next_val = AIR_SINK_STEPS[1]
    for i, v in ipairs(AIR_SINK_STEPS) do
        if cfg.air_sink_mps < v - 0.04 then
            next_val = v
            break
        elseif i == #AIR_SINK_STEPS then
            next_val = AIR_SINK_STEPS[1]
        end
    end
    cfg.air_sink_mps = next_val
    return next_val
end

function Sim.cycle_hover_height(cfg: OppressorConfig): number
    local next_val = HOVER_HEIGHT_STEPS[1]
    for i, v in ipairs(HOVER_HEIGHT_STEPS) do
        if cfg.hover_height_m < v - 0.05 then
            next_val = v
            break
        elseif i == #HOVER_HEIGHT_STEPS then
            next_val = HOVER_HEIGHT_STEPS[1]
        end
    end
    cfg.hover_height_m = next_val
    return next_val
end

function Sim.speed_preset_label(cfg: OppressorConfig): string
    for _, p in ipairs(SPEED_PRESETS) do
        if math.abs(cfg.max_road_mps - p.road) < 0.8 and math.abs(cfg.max_air_mps - p.air) < 0.8 then
            return p.label
        end
    end
    if cfg.use_mph then
        return string.format("Custom (%.0f/%.0f mph)", cfg.max_road_mps * 2.236936, cfg.max_air_mps * 2.236936)
    end
    return string.format("Custom (%.0f/%.0f km/h)", cfg.max_road_mps * 3.6, cfg.max_air_mps * 3.6)
end

function Sim.cycle_speed_preset(cfg: OppressorConfig): string
    local idx = 0
    for i, p in ipairs(SPEED_PRESETS) do
        if math.abs(cfg.max_road_mps - p.road) < 0.8 and math.abs(cfg.max_air_mps - p.air) < 0.8 then
            idx = i
            break
        end
    end
    local next_p = SPEED_PRESETS[(idx % #SPEED_PRESETS) + 1]
    cfg.max_road_mps = next_p.road
    cfg.max_air_mps = next_p.air
    cfg.max_boost_mps = next_p.boost
    return next_p.label
end

function Sim.weapon_display_name(mode: WeaponMode): string
    if mode == "HOMING" then
        return "HOMING MISSILES"
    elseif mode == "MISSILES" then
        return "MISSILES (NO LOCK)"
    elseif mode == "EXPLOSIVE_MG" then
        return "EXPLOSIVE CANNON"
    elseif mode == "STANDARD_MG" then
        return "STANDARD MG"
    end
    return "UNARMED"
end

function Sim.weapon_icon_name(mode: WeaponMode): string
    if mode == "HOMING" then
        return "icon_missile_homing"
    elseif mode == "MISSILES" then
        return "icon_missile_free"
    elseif mode == "EXPLOSIVE_MG" then
        return "icon_cannon"
    elseif mode == "STANDARD_MG" then
        return "icon_mg"
    end
    return "icon_unarmed"
end

function Sim.build_wheel_slots(tab: WheelTab, cfg: OppressorConfig, state: OppressorState): { WheelSlot }
    local missile_sub = if cfg.infinite_missiles
        then "INF"
        else string.format("%d / %d", state.missiles_ammo, cfg.max_missiles)

    if tab == "ITEMS" then
        return {
            {
                id = "DEPLOY_CM",
                label = if cfg.countermeasure_mode == "CHAFF" then "DEPLOY CHAFF" else "DEPLOY FLARES",
                sublabel = string.format("%d / %d", state.cm_ammo, cfg.max_countermeasures),
                icon = if cfg.countermeasure_mode == "CHAFF" then "icon_chaff" else "icon_flares",
                dx = 0.0,
                dy = -1.0,
            },
            {
                id = "SWAP_CM",
                label = if cfg.countermeasure_mode == "CHAFF" then "SWITCH TO FLARES" else "SWITCH TO CHAFF",
                sublabel = "CURRENT: " .. cfg.countermeasure_mode,
                icon = if cfg.countermeasure_mode == "CHAFF" then "icon_flares" else "icon_chaff",
                dx = -1.0,
                dy = 0.0,
            },
            {
                id = "RELOAD",
                label = "RELOAD MISSILES",
                sublabel = missile_sub,
                icon = "icon_reload",
                dx = 0.0,
                dy = 1.0,
            },
            {
                id = "TOGGLE_FLIGHT",
                label = if state.flight_active then "SWITCH TO GROUND" else "ENGAGE HOVER FLIGHT",
                sublabel = if state.flight_active then "ACTIVE: FLIGHT" else "ACTIVE: GROUND",
                icon = "icon_flight",
                dx = 1.0,
                dy = 0.0,
                accent = true,
            },
        }
    end

    local slot_homing: WheelSlot = {
        id = "HOMING",
        label = "HOMING MISSILES",
        sublabel = missile_sub,
        icon = "icon_missile_homing",
        dx = 0.0,
        dy = -1.0,
    }
    local slot_cannon_left: WheelSlot = {
        id = "EXPLOSIVE_MG",
        label = "EXPLOSIVE CANNON",
        sublabel = "INF",
        icon = "icon_cannon",
        dx = -1.0,
        dy = 0.0,
    }
    local slot_cannon_top: WheelSlot = {
        id = "EXPLOSIVE_MG",
        label = "EXPLOSIVE CANNON",
        sublabel = "INF",
        icon = "icon_cannon",
        dx = 0.0,
        dy = -1.0,
    }
    local slot_unarmed: WheelSlot = {
        id = "UNARMED",
        label = "UNARMED",
        sublabel = "WEAPONS OFF",
        icon = "icon_unarmed",
        dx = 1.0,
        dy = 0.0,
        accent = true,
    }

    if cfg.weapon_loadout == "MISSILES" then
        return {
            slot_homing,
            {
                id = "MISSILES",
                label = "MISSILES (NO LOCK)",
                sublabel = missile_sub,
                icon = "icon_missile_free",
                dx = -1.0,
                dy = 0.0,
            },
            slot_unarmed,
        }
    elseif cfg.weapon_loadout == "EXPLOSIVE_CANNON" then
        return { slot_cannon_top, slot_unarmed }
    elseif cfg.weapon_loadout == "STANDARD_MG" then
        return {
            {
                id = "STANDARD_MG",
                label = "STANDARD MG",
                sublabel = "INF",
                icon = "icon_mg",
                dx = 0.0,
                dy = -1.0,
            },
            slot_unarmed,
        }
    end

    return {
        slot_homing,
        slot_cannon_left,
        slot_unarmed,
        {
            id = "STANDARD_MG",
            label = "STANDARD MG",
            sublabel = "INF",
            icon = "icon_mg",
            dx = -0.7071,
            dy = 0.7071,
        },
        {
            id = "MISSILES",
            label = "MISSILES (NO LOCK)",
            sublabel = missile_sub,
            icon = "icon_missile_free",
            dx = 0.7071,
            dy = 0.7071,
        },
    }
end

function Sim.find_wheel_slot_index(slots: { WheelSlot }, id: string): number
    for i, slot in ipairs(slots) do
        if slot.id == id then
            return i
        end
    end
    return 0
end

function Sim.pick_wheel_slot(slots: { WheelSlot }, dx: number, dy: number, deadzone: number?): number?
    local dz = deadzone or 0.32
    if dx ~= dx or dy ~= dy then
        return nil
    end
    local mag = math.sqrt(dx * dx + dy * dy)
    if mag < dz then
        return nil
    end
    local nx = dx / mag
    local ny = dy / mag
    local best_idx: number? = nil
    local best_dot = 0.45
    for i, slot in ipairs(slots) do
        local dot = nx * slot.dx + ny * slot.dy
        if dot >= best_dot then
            best_dot = dot
            best_idx = i
        end
    end
    return best_idx
end

return Sim
