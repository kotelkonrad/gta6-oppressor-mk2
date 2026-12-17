--!strict
-- Pure simulation unit tests for lib/oppressor_mk2_sim.luau
local T = require("vise_test")
local Sim = require("oppressor_mk2_sim")

T.test("sim hover stabilizer lifts bike toward hover height and caps speed", function()
    local cfg = Sim.clone_defaults()
    local state = Sim.new_state(cfg)
    state.flight_active = true

    local pose: Sim.BikePose = {
        x = 0.0,
        y = 0.0,
        z = 10.4, -- 0.4m above ground, below 1.7m hover target
        vx = 0.0,
        vy = 0.0,
        vz = 0.0,
        pitch_rad = 0.0,
        roll_rad = 0.0,
        yaw_rad = 0.0,
        ground_z = 10.0,
    }
    local out = Sim.step_flight(state, cfg, 1.0 / 60.0, {
        throttle = 0.0,
        steer = 0.0,
        climb = 0.0,
        airbrake = false,
    }, pose, false, false)

    T.truthy(out.vz > 0.0, "expected positive upward hover force when below 1.7m")
    T.near(out.altitude_agl, 0.4, 1e-4)

    -- Low hover uses the road limit, even with flight enabled.
    pose.vy = 200.0
    local capped = Sim.step_flight(state, cfg, 1.0 / 60.0, {
        throttle = 1.0,
        steer = 0.0,
        climb = 0.0,
        airbrake = false,
    }, pose, false, false)
    local hspd = math.sqrt(capped.vx * capped.vx + capped.vy * capped.vy)
    T.near(hspd, cfg.max_road_mps, 1e-3)
end)

T.test("sim braking descends to hover height without pushing through the road", function()
    local cfg = Sim.clone_defaults()
    local controls = { throttle = 1.0, steer = 0.0, climb = 1.0, airbrake = true }
    for _, fps in ipairs({ 10, 30, 60, 120 }) do
        local state = Sim.new_state(cfg)
        local dt = 1 / fps
        local pose: Sim.BikePose = {
            x = 0, y = 0, z = 25, vx = 0, vy = 25, vz = 0,
            pitch_rad = 0, roll_rad = 0, yaw_rad = 0, ground_z = 10,
        }
        for _ = 1, 4 * fps do
            local out = Sim.step_flight(state, cfg, dt, controls, pose, false, false)
            pose.vy, pose.vz = out.vy, out.vz
            pose.z += pose.vz * dt
            T.truthy(pose.z >= 10 + cfg.hover_height_m - 1e-4, "overshot hover height")
        end
        T.near(pose.z, 10 + cfg.hover_height_m, 0.01)
        T.near(pose.vy, 0.0, 0.01)
        T.near(pose.vz, 0.0, 0.01)
    end
end)

T.test("sim speed defaults replace old presets and preserve custom legacy values", function()
    local cfg = Sim.clone_defaults()
    T.near(cfg.max_road_mps * 3.6, 208.7, 1e-4)
    T.near(cfg.max_air_mps * 3.6, 175.0, 1e-4)
    T.near(cfg.max_boost_mps / 0.44704, 135.0, 1e-4)

    local old = Sim.sanitize_config({ max_cruise_mps = 35, max_boost_mps = 54 })
    T.equal(old.max_road_mps, cfg.max_road_mps)
    T.equal(old.max_air_mps, cfg.max_air_mps)
    T.equal(old.max_boost_mps, cfg.max_boost_mps)
    local custom = Sim.sanitize_config({ max_cruise_mps = 43, max_boost_mps = 65 })
    T.equal(custom.max_air_mps, 43)
    T.equal(custom.max_boost_mps, 65)
end)

T.test("sim speed mode uses separate takeoff and landing thresholds and tolerates missing ground", function()
    local cfg = Sim.sanitize_config({ hover_height_m = 3.0 })
    local state = Sim.new_state(cfg)
    local function airborne(agl: number?): boolean
        Sim.step_speed_limit(state, cfg, 0.05, agl, false)
        return state.airborne
    end
    T.equal(airborne(nil), true)
    T.equal(airborne(cfg.hover_height_m + 0.85), false)
    T.equal(airborne(nil), false)
    T.equal(airborne(cfg.hover_height_m + 1.64), false)
    T.equal(airborne(cfg.hover_height_m + 1.65), true)
    T.equal(airborne(nil), true)
    T.equal(airborne(cfg.hover_height_m + 0.86), true)
    T.equal(airborne(cfg.hover_height_m + 0.85), false)
end)

T.test("sim takeoff and boost release lower the speed cap smoothly at different frame rates", function()
    local cfg = Sim.clone_defaults()
    for _, fps in ipairs({ 30, 120 }) do
        local state = Sim.new_state(cfg)
        local dt = 1.0 / fps
        local limit = Sim.step_speed_limit(state, cfg, dt, 1.0, false)
        T.equal(limit, cfg.max_road_mps)
        for frame = 1, fps do
            limit = Sim.step_speed_limit(state, cfg, dt, 20.0, false)
            if frame == fps / 2 then
                T.near(limit, cfg.max_road_mps - 6.0, 1e-4)
            end
        end
        T.near(limit, cfg.max_air_mps, 1e-4)
        T.equal(Sim.step_speed_limit(state, cfg, dt, 20.0, true), cfg.max_boost_mps)
        T.near(Sim.step_speed_limit(state, cfg, dt, 20.0, false), cfg.max_boost_mps - 12.0 * dt, 1e-4)
    end
end)

T.test("sim custom road and air limits override legacy settings and bound boost", function()
    local cfg = Sim.sanitize_config({ max_cruise_mps = 45, max_road_mps = 30, max_air_mps = 75, max_boost_mps = 54 })
    local state = Sim.new_state(cfg)
    T.equal(Sim.step_speed_limit(state, cfg, 0.05, 0.5, false), 30)
    T.equal(Sim.step_speed_limit(state, cfg, 0.05, 10.0, false), 75)
    T.equal(cfg.max_boost_mps, 75)
    T.equal(Sim.sanitize_config({ max_road_mps = 85 }).max_boost_mps, 85)
    T.equal(Sim.sanitize_config({ max_boost_mps = 200 }).max_boost_mps, 110)
    local vx, vy = Sim.cap_horizontal_speed(-90, 120, cfg.max_boost_mps)
    T.near(vx, -45, 1e-4)
    T.near(vy, 60, 1e-4)
end)

T.test("sim boost depletes on fire and recharges only off-throttle unless easy_recharge", function()
    local cfg = Sim.clone_defaults()
    local state = Sim.new_state(cfg)

    local triggered, active = Sim.step_boost(state, cfg, 0.05, true, true)
    T.equal(triggered, true)
    T.equal(active, true)
    T.equal(state.boost_charge, 0.0)

    -- Exhaust boost duration
    for _ = 1, 40 do
        Sim.step_boost(state, cfg, 0.05, true, false)
    end
    T.equal(state.boost_remaining_s, 0.0)
    -- Holding throttle blocks recharge in authentic mode
    for _ = 1, 10 do
        Sim.step_boost(state, cfg, 0.05, true, false)
    end
    T.near(state.boost_charge, 0.0, 1e-4)

    -- Releasing throttle recharges boost (20 * 0.05s = 1.0s -> +0.35)
    for _ = 1, 20 do
        Sim.step_boost(state, cfg, 0.05, false, false)
    end
    T.truthy(state.boost_charge > 0.3)
end)

T.test("sim lock-on transitions IDLE -> ACQUIRING -> LOCKED and missile hits target", function()
    local cfg = Sim.clone_defaults()
    local state = Sim.new_state(cfg)

    local cands: { Sim.LockCandidate } = {
        { handle = "target1", x = 0.0, y = 80.0, z = 12.0, vx = 0.0, vy = 0.0, vz = 0.0, kind = "vehicle" },
    }
    local origin = { x = 0.0, y = 0.0, z = 12.0 }
    local fwd = { x = 0.0, y = 1.0, z = 0.0 }

    local cue1 = Sim.evaluate_lockon(state, cfg, 0.05, origin, fwd, cands)
    T.equal(cue1, "beep")
    T.equal(state.lock_state, "ACQUIRING")

    local locked_cue: string? = nil
    for _ = 1, 15 do
        local c = Sim.evaluate_lockon(state, cfg, 0.05, origin, fwd, cands)
        if c == "locked" then
            locked_cue = c
        end
    end
    T.equal(locked_cue, "locked")
    T.equal(state.lock_state, "LOCKED")

    local ok, _m = Sim.spawn_missile(state, cfg, origin, fwd, { x = 0, y = 0, z = 0 }, "target1", true)
    T.equal(ok, true)
    T.equal(state.missiles_ammo, cfg.max_missiles - 1)

    local hit = false
    for _ = 1, 60 do
        local dets = Sim.step_missiles(state, cfg, 0.05, { target1 = { x = 0.0, y = 80.0, z = 12.0 } }, nil)
        if #dets > 0 then
            T.equal(dets[1].reason, "target_hit")
            hit = true
            break
        end
    end
    T.truthy(hit, "expected homing missile to intercept target")
end)

T.test("sim countermeasures track ammo, cooldown, and chaff timer", function()
    local cfg = Sim.clone_defaults()
    cfg.countermeasure_mode = "CHAFF"
    local state = Sim.new_state(cfg)

    local ok1, mode1 = Sim.deploy_countermeasure(state, cfg)
    T.equal(ok1, true)
    T.equal(mode1, "CHAFF")
    T.equal(state.cm_ammo, 19)
    T.truthy(state.chaff_active_s > 5.0)

    local ok2, _ = Sim.deploy_countermeasure(state, cfg)
    T.equal(ok2, false) -- blocked by cooldown
end)

T.test("sim toggle_aim_mode switches between HOMING and manual MISSILES and clears lock", function()
    local cfg = Sim.clone_defaults()
    local state = Sim.new_state(cfg)
    state.weapon_mode = "HOMING"
    state.lock_state = "LOCKED"
    state.lock_progress = 1.0
    state.lock_target = { handle = "t1", x = 0, y = 50, z = 12, vx = 0, vy = 0, vz = 0, kind = "vehicle" }

    local mode1 = Sim.toggle_aim_mode(state)
    T.equal(mode1, "MISSILES")
    T.equal(state.lock_state, "IDLE")
    T.equal(state.lock_progress, 0.0)
    T.equal(state.lock_target, nil)

    local mode2 = Sim.toggle_aim_mode(state)
    T.equal(mode2, "HOMING")
end)

T.test("sim mid-air idle hover sinks gently until caught by hover cushion", function()
    local cfg = Sim.clone_defaults()
    local state = Sim.new_state(cfg)
    state.flight_active = true

    local pose: Sim.BikePose = {
        x = 0.0,
        y = 0.0,
        z = 40.0,
        vx = 0.0,
        vy = 0.0,
        vz = 0.0,
        pitch_rad = 0.0,
        roll_rad = 0.0,
        yaw_rad = 0.0,
        ground_z = 10.0,
    }
    local idle_input: Sim.FlightInput = {
        throttle = 0.0,
        steer = 0.0,
        climb = 0.0,
        airbrake = false,
    }
    for _ = 1, 60 do
        local out = Sim.step_flight(state, cfg, 1.0 / 30.0, idle_input, pose, false, false)
        pose.vz = out.vz
        pose.z += pose.vz * (1.0 / 30.0)
    end
    T.near(pose.vz, -cfg.air_sink_mps, 0.05)
    T.truthy(pose.z < 40.0, "expected slow mid-air sink when hovering idle")

    -- Simulate down to ground effect cushion and verify hover stops sinking
    pose.z = 11.2
    for _ = 1, 90 do
        local out = Sim.step_flight(state, cfg, 1.0 / 60.0, idle_input, pose, false, false)
        pose.vz = out.vz
        pose.z += pose.vz * (1.0 / 60.0)
    end
    T.near(pose.z, 10.0 + cfg.hover_height_m, 0.08)
    T.near(pose.vz, 0.0, 0.1)
end)

T.test("sim weapon loadouts restrict cycling and toggle_aim_mode properly", function()
    local cfg = Sim.clone_defaults()
    local state = Sim.new_state(cfg)

    cfg.weapon_loadout = "MISSILES"
    Sim.apply_weapon_loadout(state, cfg)
    T.equal(Sim.cycle_weapon(state, cfg), "MISSILES")
    T.equal(Sim.cycle_weapon(state, cfg), "HOMING")
    T.equal(Sim.toggle_aim_mode(state, cfg), "MISSILES")
    T.equal(Sim.toggle_aim_mode(state, cfg), "HOMING")

    cfg.weapon_loadout = "EXPLOSIVE_CANNON"
    Sim.apply_weapon_loadout(state, cfg)
    T.equal(state.weapon_mode, "EXPLOSIVE_MG")
    T.equal(Sim.cycle_weapon(state, cfg), "EXPLOSIVE_MG")
    T.equal(Sim.toggle_aim_mode(state, cfg), "EXPLOSIVE_MG")

    local lo, wm = Sim.cycle_weapon_loadout(state, cfg)
    T.equal(lo, "STANDARD_MG")
    T.equal(wm, "STANDARD_MG")
    T.equal(Sim.can_fire(state, cfg), true)
    T.equal(Sim.cycle_weapon(state, cfg), "STANDARD_MG")
end)

T.test("sim wing animation and paint cycling behave consistently", function()
    local cfg = Sim.clone_defaults()
    local state = Sim.new_state(cfg)

    local park = Sim.step_wing_anim(state, cfg, 0.05, false, false, 0.0, false, false, 0.0)
    for _ = 1, 40 do
        park = Sim.step_wing_anim(state, cfg, 0.05, false, false, 0.0, false, false, 0.0)
    end
    T.near(park.wing_l_roll_rad, 0.0, 1e-4)
    T.near(park.wing_r_roll_rad, 0.0, 1e-4)
    T.near(park.fins_l_dx, 0.18, 0.01)
    T.near(park.fins_r_dx, -0.18, 0.01)

    local boost_p = Sim.step_wing_anim(state, cfg, 0.05, true, true, 55.0, false, true, 0.0)
    for _ = 1, 40 do
        boost_p = Sim.step_wing_anim(state, cfg, 0.05, true, true, 55.0, false, true, 0.0)
    end
    T.near(boost_p.wing_l_roll_rad, 0.0, 1e-4, "lower wings must stay rigidly fixed")
    T.near(boost_p.wing_r_roll_rad, 0.0, 1e-4, "lower wings must stay rigidly fixed")
    T.truthy(boost_p.fins_l_dx < -0.11, "expected upper extendable wings expanded outward left in flight/boost")
    T.truthy(boost_p.fins_r_dx > 0.11, "expected upper extendable wings expanded outward right in flight/boost")

    local brake_p = Sim.step_wing_anim(state, cfg, 0.05, true, true, 25.0, true, false, 0.0)
    for _ = 1, 40 do
        brake_p = Sim.step_wing_anim(state, cfg, 0.05, true, true, 25.0, true, false, 0.0)
    end
    T.truthy(brake_p.fins_l_dx > 0.15, "expected upper wings retracted inward when braking")
    T.near(brake_p.wing_l_roll_rad, 0.0, 1e-4, "lower wings remain unrotated when braking")

    local p1 = Sim.cycle_paint_color(cfg, 1)
    T.equal(p1.id, "white")
    T.equal(Sim.shell_model_for_paint(p1.id), "oppressor2_shell_white")
    local p0 = Sim.cycle_paint_color(cfg, -1)
    T.equal(p0.id, "black")
    T.equal(Sim.shell_model_for_paint(p0.id), "oppressor2_shell")
end)

T.test("sim vise-menu JSON serialization, command parsing, and preset cycles", function()
    local cfg = Sim.clone_defaults()
    local json = Sim.encode_vise_menu_json("oppressor_mk2", "Oppressor Mk II", "Desc \"quote\"", {
        { id = "spawn", label = "Spawn", description = "Spawn bike", kind = "action" },
        { id = "wings", label = "Wings", description = "Move wings", kind = "toggle", value = true },
    })
    T.truthy(string.find(json, '"menus":[{', 1, true) ~= nil)
    T.truthy(string.find(json, '"id":"oppressor_mk2"', 1, true) ~= nil)
    T.truthy(string.find(json, '"type":"action"', 1, true) ~= nil)
    T.truthy(string.find(json, '"type":"toggle","value":true', 1, true) ~= nil)

    local cmd_a = Sim.parse_vise_menu_cmd('{"session":"s1","seq":3,"menu_id":"oppressor_mk2","item_id":"paint_next","type":"action"}')
    T.truthy(cmd_a ~= nil)
    if cmd_a ~= nil then
        T.equal(cmd_a.seq, 3)
        T.equal(cmd_a.menu_id, "oppressor_mk2")
        T.equal(cmd_a.item_id, "paint_next")
        T.equal(cmd_a.kind, "action")
    end

    local cmd_t = Sim.parse_vise_menu_cmd('{"session":"s1","seq":4,"menu_id":"oppressor_mk2","item_id":"animated_wings","type":"toggle","value":false}')
    T.truthy(cmd_t ~= nil)
    if cmd_t ~= nil then
        T.equal(cmd_t.kind, "toggle")
        T.equal(cmd_t.value, false)
    end

    T.equal(Sim.parse_vise_menu_cmd('{"seq":0,"menu_id":"a","item_id":"b","type":"action"}'), nil)
    T.equal(Sim.parse_vise_menu_cmd('{"seq":1,"menu_id":"a","item_id":"b","type":"toggle"}'), nil)

    T.near(Sim.cycle_air_sink(cfg), 1.5, 1e-4)
    T.near(Sim.cycle_hover_height(cfg), 2.3, 1e-4)
    local sp_label = Sim.cycle_speed_preset(cfg)
    T.equal(sp_label, "Fast (250/215)")
    T.equal(Sim.speed_preset_label(cfg), "Fast (250/215)")
end)

T.test("sim apply_deadzone and authoritative flight_yaw_rad prevent RT yaw drift", function()
    T.equal(Sim.apply_deadzone(0.15, 0.16), 0.0)
    T.equal(Sim.apply_deadzone(-0.16, 0.16), 0.0)
    T.near(Sim.apply_deadzone(1.0, 0.16), 1.0, 1e-4)
    T.near(Sim.apply_deadzone(-0.58, 0.16), -0.5, 1e-4)

    local cfg = Sim.clone_defaults()
    local state = Sim.new_state(cfg)
    state.flight_active = true

    local pose: Sim.BikePose = {
        x = 0.0,
        y = 0.0,
        z = 12.0,
        vx = 0.0,
        vy = 10.0,
        vz = 0.0,
        pitch_rad = 0.0,
        roll_rad = 0.0,
        yaw_rad = 0.0,
        ground_z = 10.0,
    }
    local straight: Sim.FlightInput = { throttle = 1.0, steer = 0.0, climb = 0.0, airbrake = false }
    local out1 = Sim.step_flight(state, cfg, 1.0 / 60.0, straight, pose, false, false)
    T.near(out1.yaw_rad, 0.0, 1e-5)

    -- Even if donor bike heading jitters +-0.08 rad from torque/suspension, flight yaw holds 0.0!
    pose.yaw_rad = 0.08
    pose.vx = out1.vx
    pose.vy = out1.vy
    local out2 = Sim.step_flight(state, cfg, 1.0 / 60.0, straight, pose, false, false)
    T.near(out2.yaw_rad, 0.0, 1e-5)
    T.near(out2.vx, 0.0, 1e-4)

    -- Large crash/impact deviation (> 0.65 rad) resyncs to vehicle heading cleanly
    pose.yaw_rad = 1.2
    local out3 = Sim.step_flight(state, cfg, 1.0 / 60.0, straight, pose, false, false)
    T.near(out3.yaw_rad, 1.2, 1e-4)
end)

T.test("sim weapon wheel slots, deadzone selection, UNARMED guard, and wheel_slowmo config", function()
    local cfg_def = Sim.sanitize_config(nil)
    T.equal(cfg_def.wheel_slowmo, true)
    local cfg_off = Sim.sanitize_config({ wheel_slowmo = false })
    T.equal(cfg_off.wheel_slowmo, false)

    local state = Sim.new_state(cfg_def)
    local slots_all = Sim.build_wheel_slots("WEAPONS", cfg_def, state)
    T.equal(#slots_all, 5)
    T.equal(Sim.find_wheel_slot_index(slots_all, "UNARMED"), 3)

    T.equal(Sim.pick_wheel_slot(slots_all, 0.15, 0.15), nil, "inside deadzone returns nil")
    local top_i = Sim.pick_wheel_slot(slots_all, 0.0, -1.0)
    local left_i = Sim.pick_wheel_slot(slots_all, -1.0, 0.0)
    local right_i = Sim.pick_wheel_slot(slots_all, 1.0, 0.0)
    local bl_i = Sim.pick_wheel_slot(slots_all, -0.8, 0.8)
    local br_i = Sim.pick_wheel_slot(slots_all, 0.8, 0.8)
    T.equal(top_i, 1)
    T.equal(left_i, 2)
    T.equal(right_i, 3)
    T.equal(bl_i, 4)
    T.equal(br_i, 5)

    -- MISSILES loadout reproduces the 3-card P-996 Lazer layout
    cfg_def.weapon_loadout = "MISSILES"
    local slots_msl = Sim.build_wheel_slots("WEAPONS", cfg_def, state)
    T.equal(#slots_msl, 3)
    T.equal(slots_msl[1].id, "HOMING")
    T.equal(slots_msl[2].id, "MISSILES")
    T.equal(slots_msl[3].id, "UNARMED")

    cfg_def.weapon_loadout = "EXPLOSIVE_CANNON"
    T.equal(#Sim.build_wheel_slots("WEAPONS", cfg_def, state), 2)
    cfg_def.weapon_loadout = "STANDARD_MG"
    T.equal(#Sim.build_wheel_slots("WEAPONS", cfg_def, state), 2)

    local items = Sim.build_wheel_slots("ITEMS", cfg_def, state)
    T.equal(#items, 4)
    T.equal(items[1].id, "DEPLOY_CM")
    T.equal(items[2].id, "SWAP_CM")
    T.equal(items[3].id, "RELOAD")
    T.equal(items[4].id, "TOGGLE_FLIGHT")

    -- UNARMED blocks firing, stays intact across loadout changes, toggles cleanly back
    state.weapon_mode = "UNARMED"
    T.equal(Sim.can_fire(state, cfg_def), false)
    cfg_def.weapon_loadout = "ALL"
    T.equal(Sim.apply_weapon_loadout(state, cfg_def), "UNARMED")
    T.equal(Sim.toggle_aim_mode(state, cfg_def), "HOMING")
    state.weapon_mode = "UNARMED"
    T.equal(Sim.cycle_weapon(state, cfg_def), "HOMING")
end)

T.test("sim countermeasure 3D FX: flares fall, divert missiles, emit puffs, chaff expands & reloads", function()
    local cfg = Sim.clone_defaults()
    local state = Sim.new_state(cfg)

    -- Spawn one incoming missile so we verify FLARES break its lock
    local ok_m = Sim.spawn_missile(state, cfg, { x = 0, y = 20, z = 15 }, { x = 0, y = -1, z = 0 }, { x = 0, y = 0, z = 0 }, "tgt_1", true)
    T.equal(ok_m, true)
    T.equal(state.missiles[1].homing, true)

    local ok_dep, mode_f = Sim.deploy_countermeasure(state, cfg)
    T.equal(ok_dep, true)
    T.equal(mode_f, "FLARES")
    Sim.spawn_countermeasure_fx(state, "FLARES", { x = 0, y = 0, z = 15 }, { x = 0, y = 1, z = 0 }, { x = 1, y = 0, z = 0 }, { x = 0, y = 10, z = 0 })
    T.equal(#state.cm_fx, 2)
    T.equal(state.missiles[1].homing, false, "flares must break nearby missile homing")

    local total_puffs = 0
    local vz0 = state.cm_fx[1].vz
    for _ = 1, 20 do
        local puffs = Sim.step_countermeasure_fx(state, 0.05)
        total_puffs += #puffs
    end
    T.truthy(total_puffs >= 4, "expected flare smoke puffs along falling arc")
    T.truthy(state.cm_fx[1].vz < vz0, "expected gravity to pull flares downward")

    -- Fast-forward expiry
    for _ = 1, 50 do
        Sim.step_countermeasure_fx(state, 0.05)
    end
    T.equal(#state.cm_fx, 0, "expected flares to expire after max_age_s")

    -- Chaff spawns 6 expanding clusters and reloads cleanly
    Sim.spawn_countermeasure_fx(state, "CHAFF", { x = 0, y = 0, z = 15 }, { x = 0, y = 1, z = 0 }, { x = 1, y = 0, z = 0 }, { x = 0, y = 0, z = 0 })
    T.equal(#state.cm_fx, 6)
    T.equal(Sim.reload_countermeasures(state, cfg), true)
    T.equal(state.cm_ammo, cfg.max_countermeasures)
end)
