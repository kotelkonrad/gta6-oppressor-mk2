--!strict
-- Oppressor Mk II native GTA VI PTFX lifecycle & effect emitters (`lib/oppressor_mk2_ptfx.luau`)

local Sim = require("oppressor_mk2_sim")

local Ptfx = {}

Ptfx.CONST = {
    ASSET_VEH_CORE = 0x8D7EEA35,     -- joaat("veh_core"), persistent in GTA VI 1.0.2.1 ptfxassetinfo
    ASSET_CORE = 0xC27BFEA1,         -- joaat("core"), persistent in GTA VI 1.0.2.1 fxlists
    ASSET_WEAP_CORE = 0xB6383A18,    -- joaat("weap_core"), persistent weapon trail fxlist
    FX_AFTERBURNER = 0xF9CAF3EA,     -- joaat("veh_plane_afterburner"), P-996 Lazer jet afterburner
    FX_NITROUS = 0xFBD74AF1,         -- joaat("veh_exhaust_nitrous"), boost nitrous flare
    FX_JET_EXHAUST = 0x2B726105,     -- joaat("veh_plane_exhaust_jet"), idle jet heat-haze distortion
    FX_DOWNWASH_DUST = 0xD296C62A,   -- joaat("veh_grd_disturb_dust_plane_jet"), silent hover dust PTFX
    FX_DOWNWASH_WATER = 0x29CD0159,  -- joaat("veh_grd_disturb_water_plane_jet"), silent hover water PTFX
    FX_CHAFF_SPARKS = 0x72704B89,    -- joaat("veh_damage_console_electric_sparks"), silent chaff sparks
    FX_SMOKE_TRAIL = 0xC839B2AF,     -- joaat("ped_parachute_smoke_trail"), tintable smoke trail
    FX_MISSILE_TRAIL = 0xDD6CD84F,   -- joaat("proj_trail_missile"), native homing/dumbfire missile plume
    FX_FLARE_TRAIL = 0x49F42BA9,     -- joaat("proj_trail_flare"), native flare smoke/spark trail
    EVO_THROTTLE = 0xEA0151DC,       -- joaat("throttle"), verified evolution on veh_plane_afterburner
}

export type PtfxState = {
    jet: { [string]: number },
    boost: { [string]: number },
    nitrous: { [string]: number },
    heat_haze: { [string]: number },
    host: { [string]: string },
    downwash: { [string]: number },
    downwash_kind: { [string]: string },
    smoke_handle: number?,
    smoke_entity: string?,
    smoke_accum_s: number,
    missile_handles: { [number]: number },
    cm_handles: { [number]: number },
}

function Ptfx.new_state(): PtfxState
    return {
        jet = {},
        boost = {},
        nitrous = {},
        heat_haze = {},
        host = {},
        downwash = {},
        downwash_kind = {},
        smoke_handle = nil,
        smoke_entity = nil,
        smoke_accum_s = 0.0,
        missile_handles = {},
        cm_handles = {},
    }
end

function Ptfx.restore_hot(st: PtfxState, hot: any)
    if type(hot) ~= "table" then
        return
    end
    if type(hot.ptfx_jet) == "table" then
        for k, v in pairs(hot.ptfx_jet) do
            if type(k) == "string" and type(v) == "number" then st.jet[k] = v end
        end
    end
    if type(hot.ptfx_boost) == "table" then
        for k, v in pairs(hot.ptfx_boost) do
            if type(k) == "string" and type(v) == "number" then st.boost[k] = v end
        end
    end
    if type(hot.ptfx_nitrous) == "table" then
        for k, v in pairs(hot.ptfx_nitrous) do
            if type(k) == "string" and type(v) == "number" then st.nitrous[k] = v end
        end
    end
    if type(hot.ptfx_heat_haze) == "table" then
        for k, v in pairs(hot.ptfx_heat_haze) do
            if type(k) == "string" and type(v) == "number" then st.heat_haze[k] = v end
        end
    end
    if type(hot.ptfx_host) == "table" then
        for k, v in pairs(hot.ptfx_host) do
            if type(k) == "string" and type(v) == "string" then st.host[k] = v end
        end
    end
    if type(hot.ptfx_downwash) == "table" then
        for k, v in pairs(hot.ptfx_downwash) do
            if type(k) == "string" and type(v) == "number" then st.downwash[k] = v end
        end
    end
    if type(hot.ptfx_downwash_kind) == "table" then
        for k, v in pairs(hot.ptfx_downwash_kind) do
            if type(k) == "string" and type(v) == "string" then st.downwash_kind[k] = v end
        end
    end
    if type(hot.ptfx_smoke_handle) == "number" then
        st.smoke_handle = hot.ptfx_smoke_handle
    end
    if type(hot.ptfx_smoke_entity) == "string" then
        st.smoke_entity = hot.ptfx_smoke_entity
    end
    if type(hot.ptfx_missile_handles) == "table" then
        for k, v in pairs(hot.ptfx_missile_handles) do
            if type(k) == "number" and type(v) == "number" then st.missile_handles[k] = v end
        end
    end
    if type(hot.ptfx_cm_handles) == "table" then
        for k, v in pairs(hot.ptfx_cm_handles) do
            if type(k) == "number" and type(v) == "number" then st.cm_handles[k] = v end
        end
    end
end

function Ptfx.export_hot(st: PtfxState): { [string]: any }
    return {
        ptfx_jet = st.jet,
        ptfx_boost = st.boost,
        ptfx_nitrous = st.nitrous,
        ptfx_heat_haze = st.heat_haze,
        ptfx_host = st.host,
        ptfx_downwash = st.downwash,
        ptfx_downwash_kind = st.downwash_kind,
        ptfx_smoke_handle = st.smoke_handle,
        ptfx_smoke_entity = st.smoke_entity,
        ptfx_missile_handles = st.missile_handles,
        ptfx_cm_handles = st.cm_handles,
    }
end

function Ptfx.stop_handle(handle: number?)
    if handle == nil or handle <= 0 then
        return
    end
    pcall(vise.native.call, "GRAPHICS::STOP_PARTICLE_FX_LOOPED", "i32,b->", handle, false)
    pcall(vise.native.call, "GRAPHICS::REMOVE_PARTICLE_FX", "i32,b->", handle, false)
end

function Ptfx.stop_smoke(st: PtfxState)
    if st.smoke_handle ~= nil then
        Ptfx.stop_handle(st.smoke_handle)
        st.smoke_handle = nil
    end
    st.smoke_entity = nil
    st.smoke_accum_s = 0.0
end

function Ptfx.stop_missile(st: PtfxState, missile_id: number)
    local h = st.missile_handles[missile_id]
    if h ~= nil then
        Ptfx.stop_handle(h)
        st.missile_handles[missile_id] = nil
    end
end

function Ptfx.stop_vehicle(st: PtfxState, veh: string)
    Ptfx.stop_handle(st.jet[veh])
    Ptfx.stop_handle(st.boost[veh])
    Ptfx.stop_handle(st.nitrous[veh])
    Ptfx.stop_handle(st.heat_haze[veh])
    Ptfx.stop_handle(st.downwash[veh])
    st.jet[veh] = nil
    st.boost[veh] = nil
    st.nitrous[veh] = nil
    st.heat_haze[veh] = nil
    st.host[veh] = nil
    st.downwash[veh] = nil
    st.downwash_kind[veh] = nil
    if st.smoke_entity == veh then
        Ptfx.stop_smoke(st)
    end
end

function Ptfx.stop_all(st: PtfxState)
    for veh, h in pairs(st.jet) do
        Ptfx.stop_handle(h)
        st.jet[veh] = nil
    end
    for veh, h in pairs(st.boost) do
        Ptfx.stop_handle(h)
        st.boost[veh] = nil
    end
    for veh, h in pairs(st.nitrous) do
        Ptfx.stop_handle(h)
        st.nitrous[veh] = nil
    end
    for veh, h in pairs(st.heat_haze) do
        Ptfx.stop_handle(h)
        st.heat_haze[veh] = nil
    end
    for veh, h in pairs(st.downwash) do
        Ptfx.stop_handle(h)
        st.downwash[veh] = nil
    end
    for mid, h in pairs(st.missile_handles) do
        Ptfx.stop_handle(h)
        st.missile_handles[mid] = nil
    end
    for cid, h in pairs(st.cm_handles) do
        Ptfx.stop_handle(h)
        st.cm_handles[cid] = nil
    end
    st.host = {}
    st.downwash_kind = {}
    Ptfx.stop_smoke(st)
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

function Ptfx.is_alive(handle: number?): boolean
    if handle == nil or handle <= 0 then
        return false
    end
    local ok_ex, exists = pcall(vise.native.call, "GRAPHICS::DOES_PARTICLE_FX_LOOPED_EXIST", "i32->b", handle)
    return ok_ex and exists == true
end

function Ptfx.start_looped_on_entity(
    asset_hash: number,
    fx_hash: number,
    ent: string,
    ox: number,
    oy: number,
    oz: number,
    rx: number,
    ry: number,
    rz: number,
    scale: number,
    allow_core_fallback: boolean?
): number?
    local asset = Ptfx.ensure_asset(asset_hash)
    if asset == nil and allow_core_fallback == true and asset_hash ~= Ptfx.CONST.ASSET_CORE then
        asset = Ptfx.ensure_asset(Ptfx.CONST.ASSET_CORE)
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
    if allow_core_fallback == true and asset ~= Ptfx.CONST.ASSET_CORE then
        local fallback = Ptfx.ensure_asset(Ptfx.CONST.ASSET_CORE)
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

function Ptfx.start_looped_at_coord(
    asset_hash: number,
    fx_hash: number,
    x: number,
    y: number,
    z: number,
    rx: number,
    ry: number,
    rz: number,
    scale: number
): number?
    local asset = Ptfx.ensure_asset(asset_hash)
    if asset == nil then
        return nil
    end
    pcall(vise.native.call, "GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", asset)
    local ok, handle = pcall(
        vise.native.call,
        "GRAPHICS::_START_PTFX_LOOPED_AT_COORD",
        "u32,v3,v3,f32,b,b,b,b,i32->i32",
        fx_hash,
        x,
        y,
        z,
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
    return nil
end

function Ptfx.step_downwash(st: PtfxState, cfg: Sim.OppressorConfig, veh: string, agl: number?, is_water: boolean)
    if agl == nil or agl > cfg.hover_height_m + 0.55 then
        if st.downwash[veh] ~= nil then
            Ptfx.stop_handle(st.downwash[veh])
            st.downwash[veh] = nil
            st.downwash_kind[veh] = nil
        end
        return
    end
    local want_kind = if is_water then "water" else "dust"
    local fx_hash = if is_water then Ptfx.CONST.FX_DOWNWASH_WATER else Ptfx.CONST.FX_DOWNWASH_DUST
    local dz = -Sim.clamp(agl, 0.2, 2.2) + 0.06
    if st.downwash_kind[veh] ~= want_kind or not Ptfx.is_alive(st.downwash[veh]) then
        Ptfx.stop_handle(st.downwash[veh])
        local dh = Ptfx.start_looped_on_entity(Ptfx.CONST.ASSET_VEH_CORE, fx_hash, veh, 0.0, 0.0, dz, 0.0, 0.0, 0.0, 0.42, true)
        st.downwash[veh] = dh :: number
        st.downwash_kind[veh] = if dh ~= nil then want_kind else (nil :: any)
    else
        local dh = st.downwash[veh]
        if dh ~= nil and dh > 0 then
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_OFFSETS", "i32,v3,v3->", dh, 0.0, 0.0, dz, 0.0, 0.0, 0.0)
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_SCALE", "i32,f32->", dh, 0.42)
        end
    end
end

function Ptfx.step_thruster_fx(
    st: PtfxState,
    cfg: Sim.OppressorConfig,
    state: Sim.OppressorState,
    veh: string,
    nozzle: string,
    step_dt: number,
    throttle: number,
    boost_active: boolean,
    horiz_speed_mps: number
)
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
        Ptfx.stop_vehicle(st, veh)
        return
    end
    if st.host[veh] ~= nil and st.host[veh] ~= nozzle then
        Ptfx.stop_vehicle(st, veh)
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
        if not Ptfx.is_alive(st.jet[veh]) then
            Ptfx.stop_handle(st.jet[veh])
            local h = Ptfx.start_looped_on_entity(
                Ptfx.CONST.ASSET_VEH_CORE,
                Ptfx.CONST.FX_AFTERBURNER,
                nozzle,
                0.0, -1.18, -0.07,
                0.0, 0.0, 0.0,
                0.30,
                true
            )
            st.jet[veh] = h :: number
            if h ~= nil then
                st.host[veh] = nozzle
            end
        end
        local jh = st.jet[veh]
        if jh ~= nil and jh > 0 then
            local jet_scale = if boost_active then 0.48 else Sim.lerp(0.22, 0.44, state.jet_heat)
            local cr = Sim.lerp(0.95, 0.72, state.jet_heat)
            local cg = Sim.lerp(0.32, 0.12, state.jet_heat)
            local cb = Sim.lerp(0.85, 1.00, state.jet_heat)
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_SCALE", "i32,f32->", jh, jet_scale)
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_EVOLUTION", "i32,u32,f32,b->", jh, Ptfx.CONST.EVO_THROTTLE, state.jet_heat, false)
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_COLOUR", "i32,f32,f32,f32,b->", jh, cr, cg, cb, false)
        end
    else
        Ptfx.stop_handle(st.jet[veh])
        st.jet[veh] = nil
    end

    -- Subtle native jet heat-haze while turbine runs (when not boosting)
    if not boost_active then
        if not Ptfx.is_alive(st.heat_haze[veh]) then
            Ptfx.stop_handle(st.heat_haze[veh])
            local hh = Ptfx.start_looped_on_entity(
                Ptfx.CONST.ASSET_VEH_CORE,
                Ptfx.CONST.FX_JET_EXHAUST,
                nozzle,
                0.0, -1.18, -0.07,
                0.0, 0.0, 0.0,
                Sim.lerp(0.28, 0.38, state.jet_heat),
                false
            )
            st.heat_haze[veh] = hh :: number
            if hh ~= nil then
                st.host[veh] = nozzle
            end
        end
        local hh = st.heat_haze[veh]
        if hh ~= nil and hh > 0 then
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_SCALE", "i32,f32->", hh, Sim.lerp(0.28, 0.38, state.jet_heat))
        end
    else
        Ptfx.stop_handle(st.heat_haze[veh])
        st.heat_haze[veh] = nil
    end

    -- Upper boost afterburner + nitrous flare: ignite ONLY while boost is active
    if boost_active then
        if not Ptfx.is_alive(st.boost[veh]) then
            Ptfx.stop_handle(st.boost[veh])
            local bh = Ptfx.start_looped_on_entity(
                Ptfx.CONST.ASSET_VEH_CORE,
                Ptfx.CONST.FX_AFTERBURNER,
                nozzle,
                0.0, -0.89, 0.242,
                0.0, 0.0, 0.0,
                0.34,
                true
            )
            st.boost[veh] = bh :: number
            if bh ~= nil then
                st.host[veh] = nozzle
            end
        end
        local bh = st.boost[veh]
        if bh ~= nil and bh > 0 then
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_SCALE", "i32,f32->", bh, 0.34)
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_EVOLUTION", "i32,u32,f32,b->", bh, Ptfx.CONST.EVO_THROTTLE, 1.0, false)
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_COLOUR", "i32,f32,f32,f32,b->", bh, 1.0, 0.48, 0.06, false)
        end

        if not Ptfx.is_alive(st.nitrous[veh]) then
            Ptfx.stop_handle(st.nitrous[veh])
            local nh = Ptfx.start_looped_on_entity(
                Ptfx.CONST.ASSET_VEH_CORE,
                Ptfx.CONST.FX_NITROUS,
                nozzle,
                0.0, -0.89, 0.242,
                0.0, 0.0, 0.0,
                0.45,
                true
            )
            st.nitrous[veh] = nh :: number
            if nh ~= nil then
                st.host[veh] = nozzle
            end
        end
        local nh = st.nitrous[veh]
        if nh ~= nil and nh > 0 then
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_COLOUR", "i32,f32,f32,f32,b->", nh, 1.0, 0.55, 0.12, false)
        end
    else
        Ptfx.stop_handle(st.boost[veh])
        Ptfx.stop_handle(st.nitrous[veh])
        st.boost[veh] = nil
        st.nitrous[veh] = nil
    end

    if st.jet[veh] == nil and st.boost[veh] == nil and st.nitrous[veh] == nil and st.heat_haze[veh] == nil then
        st.host[veh] = nil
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

function Ptfx.step_smoke_trail(
    st: PtfxState,
    cfg: Sim.OppressorConfig,
    state: Sim.OppressorState,
    riding_bike: string?,
    step_dt: number
)
    if state.smoke_active_s <= 0.0 or riding_bike == nil then
        Ptfx.stop_smoke(st)
        return
    end
    if st.smoke_entity ~= nil and st.smoke_entity ~= riding_bike then
        Ptfx.stop_smoke(st)
    end

    st.smoke_accum_s += step_dt
    if st.smoke_accum_s >= 0.35 then
        st.smoke_accum_s = 0.0
        state.smoke_cycle_idx += 1
    end

    if not Ptfx.is_alive(st.smoke_handle) then
        Ptfx.stop_handle(st.smoke_handle)
        local sh = Ptfx.start_looped_on_entity(
            Ptfx.CONST.ASSET_CORE,
            Ptfx.CONST.FX_SMOKE_TRAIL,
            riding_bike,
            0.0, -1.35, 0.05,
            0.0, 0.0, 0.0,
            0.95,
            false
        )
        st.smoke_handle = sh
        st.smoke_entity = if sh ~= nil then riding_bike else nil
    end

    local sr, sg, sb = Sim.smoke_rgb(cfg, state)
    local sh = st.smoke_handle
    if sh ~= nil and sh > 0 then
        pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_COLOUR", "i32,f32,f32,f32,b->", sh, sr / 255.0, sg / 255.0, sb / 255.0, false)
        pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_SCALE", "i32,f32->", sh, 0.95)
    end

    local ok_s, sx, sy, sz = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", riding_bike, 0.0, -1.65, 0.15)
    if ok_s then
        pcall(vise.native.call, "GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", sx, sy, sz, sr, sg, sb, 5.5, 45.0)
    end
end

function Ptfx.step_missile_trails(
    st: PtfxState,
    missiles: { Sim.ActiveMissile },
    detonations: { Sim.MissileDetonation }
): { [number]: boolean }
    for _, det in ipairs(detonations) do
        Ptfx.stop_missile(st, det.id)
    end

    local alive_ids: { [number]: boolean } = {}
    for _, m in ipairs(missiles) do
        alive_ids[m.id] = true
    end
    for mid, h in pairs(st.missile_handles) do
        if not alive_ids[mid] then
            Ptfx.stop_handle(h)
            st.missile_handles[mid] = nil
        end
    end

    local active_by_id: { [number]: boolean } = {}
    for _, m in ipairs(missiles) do
        local horiz = math.sqrt(m.vx * m.vx + m.vy * m.vy)
        local yaw = if horiz > 0.05 then math.atan2(-m.vx, m.vy) else 0.0
        local pitch = if horiz > 0.05 or math.abs(m.vz) > 0.05 then math.atan2(m.vz, math.max(0.05, horiz)) else 0.0
        local h: number? = st.missile_handles[m.id]
        if not Ptfx.is_alive(h) then
            Ptfx.stop_handle(h)
            h = Ptfx.start_looped_at_coord(
                Ptfx.CONST.ASSET_WEAP_CORE,
                Ptfx.CONST.FX_MISSILE_TRAIL,
                m.x, m.y, m.z,
                pitch, 0.0, yaw,
                0.75
            )
            st.missile_handles[m.id] = h :: number
        elseif h ~= nil and h > 0 then
            pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_OFFSETS", "i32,v3,v3->", h, m.x, m.y, m.z, pitch, 0.0, yaw)
        end
        if h ~= nil and h > 0 then
            active_by_id[m.id] = true
        end
    end
    return active_by_id
end

function Ptfx.step_cm_trails(st: PtfxState, cm_fx: { Sim.ActiveCountermeasureFx }): boolean
    local alive_seeds: { [number]: boolean } = {}
    for _, fx in ipairs(cm_fx) do
        if fx.kind == "FLARES" or fx.kind == "CHAFF" then
            alive_seeds[fx.seed] = true
        end
    end
    for seed, h in pairs(st.cm_handles) do
        if not alive_seeds[seed] then
            Ptfx.stop_handle(h)
            st.cm_handles[seed] = nil
        end
    end

    local any_active = false
    for _, fx in ipairs(cm_fx) do
        if fx.kind == "FLARES" or fx.kind == "CHAFF" then
            local asset = if fx.kind == "FLARES" then Ptfx.CONST.ASSET_WEAP_CORE else Ptfx.CONST.ASSET_VEH_CORE
            local fx_hash = if fx.kind == "FLARES" then Ptfx.CONST.FX_FLARE_TRAIL else Ptfx.CONST.FX_CHAFF_SPARKS
            local sc = if fx.kind == "FLARES" then 0.65 else 0.55
            local h: number? = st.cm_handles[fx.seed]
            if not Ptfx.is_alive(h) then
                Ptfx.stop_handle(h)
                h = Ptfx.start_looped_at_coord(asset, fx_hash, fx.x, fx.y, fx.z, 0.0, 0.0, 0.0, sc)
                st.cm_handles[fx.seed] = h :: number
            elseif h ~= nil and h > 0 then
                pcall(vise.native.call, "GRAPHICS::SET_PARTICLE_FX_LOOPED_OFFSETS", "i32,v3,v3->", h, fx.x, fx.y, fx.z, 0.0, 0.0, 0.0)
            end
            if h ~= nil and h > 0 then
                any_active = true
            end
        end
    end
    return any_active
end

return Ptfx
