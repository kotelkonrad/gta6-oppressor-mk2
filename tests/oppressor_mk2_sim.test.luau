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

    T.truthy(out.vz > 0.0, "expected positive upward hover force when below 0.9m")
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
    T.near(Sim.cycle_hover_height(cfg), 1.2, 1e-4)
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

T.test("sim climb requires throttle and ground hover keeps wings retracted until airborne", function()
    local cfg = Sim.clone_defaults()
    local state = Sim.new_state(cfg)
    state.flight_active = true

    -- 1. Near ground with climb=1.0, throttle=0.0, no handbrake: stays hovering, drifts gently backward, wings retracted
    local pose: Sim.BikePose = {
        x = 0.0,
        y = 0.0,
        z = 10.9,
        vx = 0.0,
        vy = 0.0,
        vz = 0.0,
        pitch_rad = 0.0,
        roll_rad = 0.0,
        yaw_rad = 0.0,
        ground_z = 10.0,
    }
    local no_gas_climb: Sim.FlightInput = { throttle = 0.0, steer = 0.0, climb = 1.0, airbrake = false }
    local out_nogas = Sim.step_flight(state, cfg, 1.0 / 60.0, no_gas_climb, pose, false, false)
    for _ = 1, 20 do
        out_nogas = Sim.step_flight(state, cfg, 1.0 / 60.0, no_gas_climb, pose, false, false)
        pose.vx, pose.vy, pose.vz = out_nogas.vx, out_nogas.vy, out_nogas.vz
    end
    T.near(out_nogas.vz, 0.0, 0.15, "without throttle, pulling back must keep bike hovering over ground")
    T.truthy(out_nogas.vy < -0.5 and math.abs(out_nogas.vy) <= 4.6, "without throttle or handbrake, pulling back must drift gently backward")
    T.truthy(out_nogas.pitch_rad > 0.02 and out_nogas.pitch_rad <= 0.18, "without throttle, pulling back tilts nose back only subtly")
    T.equal(state.airborne, false)

    -- 1b. With handbrake (Space/A) held while pulling back, movement locks/brakes and never climbs upward
    local hb_climb: Sim.FlightInput = { throttle = 0.0, steer = 0.0, climb = 1.0, airbrake = true }
    local out_hb = out_nogas
    for _ = 1, 15 do
        out_hb = Sim.step_flight(state, cfg, 1.0 / 60.0, hb_climb, pose, false, false)
        pose.vx, pose.vy, pose.vz = out_hb.vx, out_hb.vy, out_hb.vz
    end
    T.truthy(out_hb.vz <= 0.1, "with handbrake held, pulling back must never climb upward")
    T.truthy(math.abs(out_hb.vy) < math.abs(out_nogas.vy), "handbrake must brake backward drift instead of reversing")

    local w_ground = Sim.step_wing_anim(state, cfg, 0.05, true, false, 45.0, false, true, 0.0)
    for _ = 1, 40 do
        w_ground = Sim.step_wing_anim(state, cfg, 0.05, true, false, 45.0, false, true, 0.0)
    end
    T.truthy(w_ground.fins_l_dx > 0.16, "upper left wing must stay retracted while hugging the ground even fast/boosted")
    T.truthy(w_ground.fins_r_dx < -0.16, "upper right wing must stay retracted while hugging the ground")

    -- 1c. Pulling stick back without throttle or handbrake flares upper winglets partway outward
    local w_rev = Sim.step_wing_anim(state, cfg, 0.05, true, false, 3.0, false, false, 0.0, 1.0)
    for _ = 1, 40 do
        w_rev = Sim.step_wing_anim(state, cfg, 0.05, true, false, 3.0, false, false, 0.0, 1.0)
    end
    T.truthy(w_rev.fins_l_dx < 0.08 and w_rev.fins_l_dx > 0.0, "expected partial outward flare on left winglet during stick-back reverse")
    T.truthy(w_rev.fins_r_dx > -0.08 and w_rev.fins_r_dx < 0.0, "expected partial outward flare on right winglet during stick-back reverse")

    local w_rev_hb = Sim.step_wing_anim(state, cfg, 0.05, true, false, 0.0, true, false, 0.0, 1.0)
    for _ = 1, 40 do
        w_rev_hb = Sim.step_wing_anim(state, cfg, 0.05, true, false, 0.0, true, false, 0.0, 1.0)
    end
    T.truthy(w_rev_hb.fins_l_dx > 0.16, "handbrake must keep upper winglets retracted even when pulling stick back")

    -- 2. In mid-air without throttle, pulling back must NOT climb
    pose.z = 30.0
    pose.vx = 0.0
    pose.vy = 0.0
    pose.vz = 0.0
    local out_air_nogas = Sim.step_flight(state, cfg, 0.05, no_gas_climb, pose, false, false)
    T.truthy(out_air_nogas.vz < 0.0, "in mid-air without throttle, pulling back must not climb")

    -- 3. With throttle=1.0 and climb=1.0 from ground hover, bike climbs clear of ground and wings deploy outward
    pose.z = 10.9
    pose.vx = 0.0
    pose.vy = 0.0
    pose.vz = 0.0
    local gas_climb: Sim.FlightInput = { throttle = 1.0, steer = 0.0, climb = 1.0, airbrake = false }
    for _ = 1, 60 do
        local out_go = Sim.step_flight(state, cfg, 1.0 / 30.0, gas_climb, pose, false, false)
        pose.vz = out_go.vz
        pose.z += pose.vz * (1.0 / 30.0)
    end
    T.truthy(pose.z > 10.0 + cfg.hover_height_m + 1.65, "expected throttle + climb to lift clear of ground")
    T.equal(state.airborne, true)

    local w_air = Sim.step_wing_anim(state, cfg, 0.05, true, true, 20.0, false, false, 0.0)
    for _ = 1, 40 do
        w_air = Sim.step_wing_anim(state, cfg, 0.05, true, true, 20.0, false, false, 0.0)
    end
    T.truthy(w_air.fins_l_dx < -0.11, "upper left wing must extend outward once lifted away from ground")
    T.truthy(w_air.fins_r_dx > 0.11, "upper right wing must extend outward once lifted away from ground")

    -- 4. Diving toward the road is cushioned at hover height
    pose.z = 11.4
    pose.vz = -8.0
    local dive_in: Sim.FlightInput = { throttle = 0.0, steer = 0.0, climb = -1.0, airbrake = false }
    for _ = 1, 60 do
        local out_d = Sim.step_flight(state, cfg, 1.0 / 60.0, dive_in, pose, false, false)
        pose.vz = out_d.vz
        pose.z += pose.vz * (1.0 / 60.0)
        T.truthy(pose.z >= 10.0 + cfg.hover_height_m - 0.15, "diving must not slam below hover cushion")
    end
end)

T.test("sim low hover default, legacy 1.7 migration, vertical wall hover, and upside-down glitch", function()
    local def = Sim.clone_defaults()
    T.near(def.hover_height_m, 0.90, 1e-4)
    T.equal(def.wall_hover, true)
    T.near(Sim.sanitize_config({ hover_height_m = 1.7 }).hover_height_m, 0.90, 1e-4, "legacy 1.7 default must migrate once to 0.90")
    T.near(Sim.sanitize_config({ hover_height_m = 1.7, wall_hover = true }).hover_height_m, 1.7, 1e-4, "explicit 1.7 after migration stays preserved")

    local state = Sim.new_state(def)
    state.flight_active = true

    -- 1. Approaching a vertical North skyscraper wall (normal = (0, -1, 0)) engages WALL HOVER & pitches ~vertical
    local pose: Sim.BikePose = {
        x = 0.0,
        y = 0.0,
        z = 15.0,
        vx = 0.0,
        vy = 8.0,
        vz = 0.0,
        pitch_rad = 0.0,
        roll_rad = 0.0,
        yaw_rad = 0.0,
        ground_z = 0.0,
        wall = { dist = 1.4, nx = 0.0, ny = -1.0, nz = 0.0 },
    }
    local thrust_only: Sim.FlightInput = { throttle = 1.0, steer = 0.0, climb = 0.0, airbrake = false }
    local out_w = Sim.step_flight(state, def, 0.05, thrust_only, pose, false, false)
    for _ = 1, 15 do
        out_w = Sim.step_flight(state, def, 0.05, thrust_only, pose, false, false)
        pose.vx, pose.vy, pose.vz = out_w.vx, out_w.vy, out_w.vz
    end
    T.equal(state.wall_active, true, "expected bike to latch onto skyscraper wall")
    T.truthy(out_w.pitch_rad > 1.2, "expected vertical nose-up pitch along skyscraper wall")
    T.truthy(out_w.vz > 10.0, "expected throttle on wall to drive Oppressor vertically up")

    -- Releasing throttle holds stationary vertical wall hover (vz ~ 0)
    local idle_in: Sim.FlightInput = { throttle = 0.0, steer = 0.0, climb = 0.0, airbrake = false }
    for _ = 1, 25 do
        out_w = Sim.step_flight(state, def, 0.05, idle_in, pose, false, false)
        pose.vx, pose.vy, pose.vz = out_w.vx, out_w.vy, out_w.vz
    end
    T.near(out_w.vz, 0.0, 0.4, "idle on wall must hover vertically without falling")
    local w_wall = Sim.step_wing_anim(state, def, 0.05, true, state.airborne, 20.0, false, false, 0.0)
    T.truthy(w_wall.fins_l_dx > 0.14, "upper wings stay retracted while clinging to wall")

    -- 2. Sustained climb + throttle on wall arcs over zenith onto its back facing AWAY from wall
    local peel_in: Sim.FlightInput = { throttle = 1.0, steer = 0.0, climb = 1.0, airbrake = false }
    local out_inv = out_w
    for _ = 1, 10 do
        out_inv = Sim.step_flight(state, def, 0.05, peel_in, pose, false, false)
        pose.vx, pose.vy, pose.vz = out_inv.vx, out_inv.vy, out_inv.vz
        pose.yaw_rad = out_inv.yaw_rad
    end
    T.equal(state.wall_active, false)
    T.equal(state.inverted, true, "expected sustained climb + throttle on wall to engage upside-down flight")
    T.truthy(math.abs(Sim.angle_diff(out_inv.yaw_rad, math.pi)) < 0.25, "wall peel must orient Oppressor away from North wall")
    T.truthy(out_inv.vy < -5.0, "holding throttle after wall peel must fly away from the building")
    T.truthy(math.abs(out_inv.roll_rad) > 2.7, "expected smooth continuous roll near +-pi radians")
    local inv_hold: Sim.FlightInput = { throttle = 1.0, steer = 0.0, climb = -0.6, airbrake = false }
    for _ = 1, 10 do
        out_inv = Sim.step_flight(state, def, 0.05, inv_hold, pose, false, false)
        pose.vx, pose.vy, pose.vz = out_inv.vx, out_inv.vy, out_inv.vz
    end
    T.equal(state.inverted, true, "active gas + stick forward must sustain inverted balance")
    T.truthy(math.abs(out_inv.roll_rad) > 2.7, "expected roll near +-pi radians upside-down")
    T.near(Sim.step_speed_limit(state, def, 0.05, 40.0, false), def.max_road_mps, 0.5, "inverted glitch keeps fast hover air cap")

    -- 3. Releasing controls while upside-down automatically self-rights back to upright flight
    local idle_air: Sim.FlightInput = { throttle = 0.0, steer = 0.0, climb = 0.0, airbrake = false }
    local out_rec = out_inv
    for _ = 1, 25 do
        out_rec = Sim.step_flight(state, def, 0.05, idle_air, pose, false, false)
        pose.vx, pose.vy, pose.vz = out_rec.vx, out_rec.vy, out_rec.vz
    end
    T.equal(state.inverted, false, "releasing controls upside down must automatically self-right")
    T.truthy(math.abs(out_rec.roll_rad) < 0.35, "expected automatic roll back upright")

    -- 4. Handbrake while inverted never ascends upward even if pulling stick back
    pose.z = 30.0
    pose.vz = 0.0
    state.inverted = true
    state.roll_rad = math.pi
    local hb_inv: Sim.FlightInput = { throttle = 0.0, steer = 0.0, climb = 1.0, airbrake = true }
    local out_hb = Sim.step_flight(state, def, 0.05, hb_inv, pose, false, false)
    for _ = 1, 8 do
        out_hb = Sim.step_flight(state, def, 0.05, hb_inv, pose, false, false)
        pose.vz = out_hb.vz
    end
    T.equal(state.inverted, false, "handbrake must exit inverted flight and lock upright")
    T.truthy(out_hb.vz <= 0.0, "handbrake while inverted must never rocket upward (+Z)")
end)

T.test("sim slope alignment, asymmetric damping, and sustained mid-air climb safety", function()
    local cfg = Sim.clone_defaults()
    local state = Sim.new_state(cfg)
    state.flight_active = true

    -- 1. Hovering near an upward ramp normal aligns nose pitch naturally with terrain slope
    local slope_pose: Sim.BikePose = {
        x = 0.0,
        y = 0.0,
        z = 10.9,
        vx = 0.0,
        vy = 0.0,
        vz = 0.0,
        pitch_rad = 0.0,
        roll_rad = 0.0,
        yaw_rad = 0.0,
        ground_z = 10.0,
        ground_nx = 0.0,
        ground_ny = -0.35,
        ground_nz = 0.936,
    }
    local idle_in: Sim.FlightInput = { throttle = 0.0, steer = 0.0, climb = 0.0, airbrake = false }
    local out_slope = Sim.step_flight(state, cfg, 0.05, idle_in, slope_pose, false, false)
    for _ = 1, 10 do
        out_slope = Sim.step_flight(state, cfg, 0.05, idle_in, slope_pose, false, false)
    end
    T.truthy(out_slope.pitch_rad > 0.15, "expected hover cushion near slope normal to pitch bike upward cleanly")

    -- 2. Asymmetric linear damping sheds lateral drift much faster than longitudinal glide
    local s_lat = Sim.new_state(cfg)
    s_lat.flight_active = true
    local p_lat: Sim.BikePose = {
        x = 0.0, y = 0.0, z = 30.0, vx = 1.8, vy = 0.0, vz = 0.0,
        pitch_rad = 0.0, roll_rad = 0.0, yaw_rad = 0.0, ground_z = 0.0,
    }
    local s_fwd = Sim.new_state(cfg)
    s_fwd.flight_active = true
    local p_fwd: Sim.BikePose = {
        x = 0.0, y = 0.0, z = 30.0, vx = 0.0, vy = 1.8, vz = 0.0,
        pitch_rad = 0.0, roll_rad = 0.0, yaw_rad = 0.0, ground_z = 0.0,
    }
    local out_lat, out_fwd
    for _ = 1, 5 do
        out_lat = Sim.step_flight(s_lat, cfg, 0.05, idle_in, p_lat, false, false)
        p_lat.vx, p_lat.vy, p_lat.vz = out_lat.vx, out_lat.vy, out_lat.vz
        out_fwd = Sim.step_flight(s_fwd, cfg, 0.05, idle_in, p_fwd, false, false)
        p_fwd.vx, p_fwd.vy, p_fwd.vz = out_fwd.vx, out_fwd.vy, out_fwd.vz
    end
    T.truthy(out_fwd.vy > out_lat.vx * 1.8, "expected lateral drift to damp much faster than forward coasting")

    -- 3. Sustained mid-air climb (throttle + climb) never triggers accidental upside-down inversion
    local s_air = Sim.new_state(cfg)
    s_air.flight_active = true
    s_air.airborne = true
    local p_air: Sim.BikePose = {
        x = 0.0, y = 0.0, z = 30.0, vx = 0.0, vy = 25.0, vz = 0.0,
        pitch_rad = 0.0, roll_rad = 0.0, yaw_rad = 0.0, ground_z = 0.0,
    }
    local climb_in: Sim.FlightInput = { throttle = 1.0, steer = 0.0, climb = 1.0, airbrake = false }
    local out_climb = Sim.step_flight(s_air, cfg, 0.05, climb_in, p_air, false, false)
    for _ = 1, 40 do
        out_climb = Sim.step_flight(s_air, cfg, 0.05, climb_in, p_air, false, false)
        p_air.vx, p_air.vy, p_air.vz = out_climb.vx, out_climb.vy, out_climb.vz
        p_air.z += out_climb.vz * 0.05
    end
    T.equal(s_air.inverted, false, "normal sustained mid-air climb must never accidentally flip upside down")
    T.truthy(math.abs(out_climb.roll_rad) < 0.25, "expected upright roll throughout sustained open-air climb")
end)

T.test("sim 3D pitched boost, low-altitude wing deploy, dive glide, and 0.15s homing delay", function()
    local cfg = Sim.clone_defaults()
    local state = Sim.new_state(cfg)
    state.flight_active = true
    state.airborne = true

    -- 1. Pitched nose-up boost pushes along 3D nose vector (+vz)
    state.pitch_rad = 0.45
    local pose_up: Sim.BikePose = {
        x = 0.0, y = 0.0, z = 25.0, vx = 0.0, vy = 10.0, vz = 0.0,
        pitch_rad = 0.45, roll_rad = 0.0, yaw_rad = 0.0, ground_z = 0.0,
    }
    local out_b = Sim.step_flight(state, cfg, 0.05, { throttle = 1.0, steer = 0.0, climb = 1.0, airbrake = false }, pose_up, true, true)
    T.truthy(out_b.vz > 6.0, "expected nose-up pitched boost to add vertical +Z thrust")

    -- 2. Low-altitude wing deployment hysteresis (~2.15m deploy / ~1.50m retract while still < 2.55m airborne speed threshold)
    local s_w = Sim.new_state(cfg)
    s_w.flight_active = true
    local p_low: Sim.BikePose = {
        x = 0.0, y = 0.0, z = 12.25, vx = 0.0, vy = 10.0, vz = 0.0,
        pitch_rad = 0.0, roll_rad = 0.0, yaw_rad = 0.0, ground_z = 10.0,
    }
    Sim.step_flight(s_w, cfg, 0.05, { throttle = 1.0, steer = 0.0, climb = 0.0, airbrake = false }, p_low, false, false)
    T.equal(s_w.airborne, false, "2.25m AGL stays on fast hover speed cap")
    T.equal(s_w.wings_deployed, true, "upper wings deploy by ~2.15m AGL")
    p_low.z = 11.40
    Sim.step_flight(s_w, cfg, 0.05, { throttle = 1.0, steer = 0.0, climb = 0.0, airbrake = false }, p_low, false, false)
    T.equal(s_w.wings_deployed, false, "upper wings tuck back when descending below ~1.50m AGL")

    -- 3. Diving nose-down off-throttle adds forward cruise speed vs flat coasting
    local s_dive = Sim.new_state(cfg)
    s_dive.flight_active = true
    s_dive.airborne = true
    local p_dive: Sim.BikePose = {
        x = 0.0, y = 0.0, z = 40.0, vx = 0.0, vy = 18.0, vz = -6.0,
        pitch_rad = -0.3, roll_rad = 0.0, yaw_rad = 0.0, ground_z = 0.0,
    }
    local s_coast = Sim.new_state(cfg)
    s_coast.flight_active = true
    s_coast.airborne = true
    local p_coast: Sim.BikePose = {
        x = 0.0, y = 0.0, z = 40.0, vx = 0.0, vy = 18.0, vz = -6.0,
        pitch_rad = 0.0, roll_rad = 0.0, yaw_rad = 0.0, ground_z = 0.0,
    }
    local out_d, out_c
    for _ = 1, 5 do
        out_d = Sim.step_flight(s_dive, cfg, 0.05, { throttle = 0.0, steer = 0.0, climb = -1.0, airbrake = false }, p_dive, false, false)
        p_dive.vy, p_dive.vz = out_d.vy, out_d.vz
        out_c = Sim.step_flight(s_coast, cfg, 0.05, { throttle = 0.0, steer = 0.0, climb = 0.0, airbrake = false }, p_coast, false, false)
        p_coast.vy, p_coast.vz = out_c.vy, out_c.vz
    end
    T.truthy(out_d.vy > out_c.vy + 0.5, "diving nose down off-throttle must preserve/gain forward speed")

    -- 4. Homing missiles enforce 0.15s initial flight delay before steering toward off-axis targets
    local s_m = Sim.new_state(cfg)
    local ok_m, m = Sim.spawn_missile(s_m, cfg, { x = 0, y = 0, z = 12 }, { x = 0, y = 1, z = 0 }, { x = 0, y = 0, z = 0 }, "tgt_offaxis", true)
    T.equal(ok_m, true)
    local tmap = { tgt_offaxis = { x = 40.0, y = 60.0, z = 12.0 } }
    Sim.step_missiles(s_m, cfg, 0.05, tmap, nil)
    Sim.step_missiles(s_m, cfg, 0.05, tmap, nil)
    if m ~= nil then
        T.near(m.vx, 0.0, 1e-4, "missile must fly straight during initial 0.15s ignition delay")
    end
    Sim.step_missiles(s_m, cfg, 0.05, tmap, nil)
    Sim.step_missiles(s_m, cfg, 0.05, tmap, nil)
    if m ~= nil then
        T.truthy(m.vx > 5.0, "missile must begin homing turn once past 0.15s delay")
    end
end)

T.test("sim full GTA VI paint catalog, armor/EMS upgrades, smoke/headlights & wing-tuck", function()
    local cfg = Sim.clone_defaults()
    -- 1. Catalog completeness & legacy 14 stability
    T.truthy(#Sim.PAINT_COLORS >= 66, "expected >= 66 official GTA VI paints")
    T.equal(Sim.PAINT_COLORS[1].id, "black")
    T.equal(Sim.PAINT_COLORS[1].model, "oppressor2_shell")
    T.equal(Sim.PAINT_COLORS[14].id, "teal")
    local cat_jump = Sim.cycle_paint_category(cfg, 1)
    T.equal(cat_jump.category, "Metallic")

    -- 2. Body shell & weapon pods
    T.equal(Sim.shell_model_for_config(cfg), cat_jump.model)
    T.equal(Sim.weapon_pod_model("ALL"), "oppressor2_pod_rockets")
    T.equal(Sim.weapon_pod_model("EXPLOSIVE_CANNON"), "oppressor2_pod_cannon")
    T.equal(Sim.weapon_pod_model("STANDARD_MG"), "oppressor2_pod_mg")

    -- 2b. Colored wings & upper extendable aero blades
    T.equal(Sim.wing_color_label("match"), "Match Body")
    T.equal(Sim.wing_color_label("red"), "Red")
    T.equal(Sim.part_model_for_config("wing_l", cfg), Sim.part_model_for_config("wing_l", { paint_color = cfg.paint_color, wing_color = "match" } :: any))
    cfg.wing_color = "red"
    T.equal(Sim.part_model_for_config("wing_l", cfg), "oppressor2_wing_l_red")
    cfg.paint_color = "matte_blue"
    cfg.wing_color = "match"
    T.equal(Sim.part_model_for_config("fins_l", cfg), "oppressor2_fins_l_matte_blue")
    T.equal(Sim.part_model_for_config("wing_r", cfg), "oppressor2_wing_r_matte_blue")
    local wc = Sim.cycle_wing_color(cfg, 1)
    T.equal(wc.id, "black")
    T.equal(Sim.part_model_for_config("fins_r", cfg), "oppressor2_fins_r")
    local wc2 = Sim.cycle_wing_color(cfg, 1)
    T.equal(wc2.id, "white")
    T.equal(Sim.part_model_for_config("fins_l", cfg), "oppressor2_fins_l_white")
    T.equal(Sim.cycle_wing_color(cfg, -1).id, "black")
    T.equal(Sim.cycle_wing_color(cfg, -1).id, "match")
    local san_wc = Sim.sanitize_config({ wing_color = "red" })
    T.equal(san_wc.wing_color, "red")
    local san_bad_wc = Sim.sanitize_config({ wing_color = "nonexistent_paint" })
    T.equal(san_bad_wc.wing_color, "match")

    -- 3. Armor floor & EMS engine scaling
    T.equal(Sim.armor_health_floor(cfg), 0.0)
    Sim.cycle_armor(cfg, 1)
    T.equal(Sim.armor_health_floor(cfg), 1200.0)
    T.near(Sim.engine_accel_mult(cfg), 1.0, 1e-4)
    Sim.cycle_engine_upgrade(cfg, -1)
    T.equal(cfg.engine_upgrade, 4)
    T.near(Sim.engine_accel_mult(cfg), 1.20, 1e-4)

    -- 4. Countermeasures FLARES -> CHAFF -> SMOKE -> NONE -> FLARES + Patriot smoke + Headlights
    T.equal(Sim.cycle_countermeasure(cfg), "CHAFF")
    T.equal(Sim.cycle_countermeasure(cfg), "SMOKE")
    T.equal(Sim.cycle_countermeasure(cfg), "NONE")
    local state = Sim.new_state(cfg)
    local ok_none, _ = Sim.deploy_countermeasure(state, cfg)
    T.equal(ok_none, false)
    T.equal(Sim.cycle_countermeasure(cfg), "FLARES")
    cfg.countermeasure_mode = "SMOKE"
    cfg.smoke_color = "patriot"
    local r1, g1, b1 = Sim.smoke_rgb(cfg, state)
    state.smoke_cycle_idx = 1
    local r2, g2, b2 = Sim.smoke_rgb(cfg, state)
    state.smoke_cycle_idx = 2
    local r3, g3, b3 = Sim.smoke_rgb(cfg, state)
    T.truthy(r1 > 200 and b1 < 80, "Patriot step 1 Red")
    T.truthy(r2 > 220 and g2 > 220 and b2 > 220, "Patriot step 2 White")
    T.truthy(b3 > 200 and r3 < 80, "Patriot step 3 Blue")
    T.truthy(#Sim.SMOKE_COLORS == 11 and #Sim.HEADLIGHT_COLORS == 14)

    -- 5. Optional Wing-Tuck 208.7 km/h air speed toggle
    cfg.wing_tuck_speed = true
    local s_wt = Sim.new_state(cfg)
    s_wt.flight_active = true
    s_wt.airborne = true
    local p_wt: Sim.BikePose = {
        x = 0, y = 0, z = 40, vx = 0, vy = 56.0, vz = 0,
        pitch_rad = 0, roll_rad = 0, yaw_rad = 0, ground_z = 0,
    }
    local out_wt = Sim.step_flight(s_wt, cfg, 0.05, { throttle = 1.0, steer = 0.0, climb = 0.0, airbrake = true }, p_wt, false, false)
    T.truthy(out_wt.vy > cfg.max_air_mps + 5.0 and out_wt.vy <= cfg.max_road_mps + 0.1, "wing-tuck must unlock road top speed in mid-air")
    T.equal(s_wt.wings_deployed, false)

    -- 6. Compact vs Full HUD style defaults & sanitization
    local def_cfg = Sim.clone_defaults()
    T.equal(def_cfg.hud_style, "compact")
    T.equal(Sim.hud_style_label(def_cfg.hud_style), "COMPACT")
    T.equal(Sim.toggle_hud_style(def_cfg), "full")
    T.equal(Sim.hud_style_label(def_cfg.hud_style), "FULL")
    T.equal(Sim.sanitize_config({ hud_style = "full" }).hud_style, "full")
    T.equal(Sim.sanitize_config({ hud_style = "invalid_hud" }).hud_style, "compact")
end)

T.test("sim consume_missile_shot enforces cooldown, ammo, pod alternation, and infinite_missiles", function()
    local cfg = Sim.clone_defaults()
    cfg.infinite_missiles = false
    local st = Sim.new_state(cfg)
    local start_ammo = st.missiles_ammo

    local ok1, sign1 = Sim.consume_missile_shot(st, cfg)
    T.equal(ok1, true)
    T.equal(sign1, -1.0)
    T.equal(st.missiles_ammo, start_ammo - 1)
    T.equal(st.total_missiles_fired, 1)

    local ok_cd, _ = Sim.consume_missile_shot(st, cfg)
    T.equal(ok_cd, false, "cooldown must block back-to-back shot")

    st.weapon_cooldown_s = 0.0
    local ok2, sign2 = Sim.consume_missile_shot(st, cfg)
    T.equal(ok2, true)
    T.equal(sign2, 1.0, "pod sign must alternate on consecutive shots")
    T.equal(st.missiles_ammo, start_ammo - 2)

    st.weapon_cooldown_s = 0.0
    st.missiles_ammo = 0
    local ok_empty, _ = Sim.consume_missile_shot(st, cfg)
    T.equal(ok_empty, false, "empty magazine must block shot when infinite_missiles is false")

    cfg.infinite_missiles = true
    local ok_inf, sign_inf = Sim.consume_missile_shot(st, cfg)
    T.equal(ok_inf, true)
    T.equal(sign_inf, -1.0)
    T.equal(st.missiles_ammo, 0)
    T.equal(st.total_missiles_fired, 3)
end)

T.test("sim distinct_paints, paint targets, randomize_paint_combo, and 3-page VISE Menu JSON budget", function()
    local distinct = Sim.distinct_paints()
    T.equal(#distinct, 33)

    local seen_models: { [string]: boolean } = {}
    local matte_started = false
    local glossy_count = 0
    local matte_count = 0
    for _, p in ipairs(distinct) do
        T.truthy(not seen_models[p.model], "duplicate model in distinct_paints: " .. p.model)
        seen_models[p.model] = true
        if p.category == "Matte" then
            matte_started = true
            matte_count += 1
        else
            T.truthy(not matte_started, "non-matte finish must precede matte finishes")
            glossy_count += 1
        end
    end
    T.equal(glossy_count, 25)
    T.equal(matte_count, 8)

    T.equal(Sim.cycle_paint_target("BOTH"), "BODY")
    T.equal(Sim.cycle_paint_target("BODY"), "WINGS")
    T.equal(Sim.cycle_paint_target("WINGS"), "BOTH")
    T.equal(Sim.paint_target_label("BOTH"), "Body + Wings")
    T.equal(Sim.paint_target_label("BODY"), "Body Only")
    T.equal(Sim.paint_target_label("WINGS"), "Wings & Blades")

    local cfg = Sim.clone_defaults()
    cfg.paint_color = "black"
    cfg.wing_color = "match"

    Sim.apply_paint_selection(cfg, "matte_red", "WINGS")
    T.equal(cfg.paint_color, "black")
    T.equal(cfg.wing_color, "matte_red")

    Sim.apply_paint_selection(cfg, "gold", "BODY")
    T.equal(cfg.paint_color, "gold")
    T.equal(cfg.wing_color, "matte_red")

    Sim.apply_paint_selection(cfg, "blue", "BOTH")
    T.equal(cfg.paint_color, "blue")
    T.equal(cfg.wing_color, "match")

    local r_body, r_wing = Sim.randomize_paint_combo(cfg, 42)
    T.truthy(r_body.model ~= r_wing.model, "randomized body and wing finishes must differ")
    T.equal(cfg.paint_color, r_body.id)
    T.equal(cfg.wing_color, r_wing.id)

    local main_items: { Sim.MenuItemDef } = {}
    for i = 1, 24 do
        table.insert(main_items, {
            id = "main_" .. tostring(i),
            label = "Main Action " .. tostring(i),
            description = "Main menu item description.",
            kind = if i % 2 == 0 then "toggle" else "action",
            value = if i % 2 == 0 then false else nil,
        })
    end
    local paint_items: { Sim.MenuItemDef } = {
        { id = "paint_target", label = "Target: Body + Wings (Black / Match)", description = "Cycle target.", kind = "action" },
        { id = "paint_match_wings", label = "[*] Match Wings & Blades to Body", description = "Match wings.", kind = "action" },
        { id = "paint_random", label = "Randomize Color Combo (Body + Wings)", description = "Randomize.", kind = "action" },
    }
    for _, p in ipairs(distinct) do
        local tag = if p.category == "Matte" then "Matte" else "Glossy"
        table.insert(paint_items, {
            id = "set_paint_" .. p.id,
            label = p.label .. " [" .. tag .. "]",
            description = "Apply to Body + Wings.",
            kind = "action",
        })
    end
    local workshop_items: { Sim.MenuItemDef } = {}
    for _, lo in ipairs(Sim.WEAPON_LOADOUTS) do
        table.insert(workshop_items, { id = "set_wpn_" .. lo, label = "Weapons: " .. lo, description = "Switch loadout.", kind = "action" })
    end
    for _, cm in ipairs({ "FLARES", "CHAFF", "SMOKE", "NONE" }) do
        table.insert(workshop_items, { id = "set_cm_" .. cm, label = "CM: " .. cm, description = "Select CM.", kind = "action" })
    end
    for _, id in ipairs({ "armor", "engine", "smoke_color", "headlights", "reload" }) do
        table.insert(workshop_items, { id = id, label = "Cycle " .. id, description = "Cycle mod.", kind = "action" })
    end

    local json = Sim.encode_vise_menus_json({
        { id = "oppressor_mk2", title = "Oppressor Mk II", description = "Spawn, flight, weapons, HUD & audio settings", items = main_items },
        { id = "oppressor_mk2_paint", title = "Oppressor: Paint & Colors", description = "33 distinct glossy & matte finishes", items = paint_items },
        { id = "oppressor_mk2_workshop", title = "Oppressor: Workshop & Mods", description = "Weapons, countermeasures & upgrades", items = workshop_items },
    })

    T.truthy(string.find(json, '"id":"oppressor_mk2"', 1, true) ~= nil)
    T.truthy(string.find(json, '"id":"oppressor_mk2_paint"', 1, true) ~= nil)
    T.truthy(string.find(json, '"id":"oppressor_mk2_workshop"', 1, true) ~= nil)
    T.truthy(#json < 24576, "3-page menu JSON must stay well below 32 KiB limit (got " .. tostring(#json) .. ")")

    -- Approximate node budget matching vise-luau's parse_json (root + menus array + 5 per page + 5 per action + 6 per toggle)
    local approx_nodes = 2 + 3 * 5
    for _, it in ipairs(main_items) do
        approx_nodes += if it.kind == "toggle" then 6 else 5
    end
    approx_nodes += #paint_items * 5 + #workshop_items * 5
    T.truthy(approx_nodes < 700, "3-page menu JSON nodes must stay well below 1024 cap (got " .. tostring(approx_nodes) .. ")")
end)
