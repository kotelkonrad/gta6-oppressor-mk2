--!strict
-- End-to-end offline tests for oppressor_mk2.luau (`tests/oppressor_mk2.test.luau`)
local T = require("vise_test")

local PED_HANDLE = 101
local BIKE_SPAWN_1 = 202
local BIKE_SPAWN_2 = 203
local BIKE_CONVERT = 204
local BIKE_SHELL = 205
local BIKE_SHELL_2 = 206
local SHELL_OBJ_1 = 305
local SHELL_OBJ_2 = 306
local TARGET_VEH_HANDLE = 303

local function setup_base_world()
    T.reset()
    T.clear_events()
    T.fake("PLAYER::PLAYER_PED_ID", "h", PED_HANDLE)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::IS_ENTITY_A_VEHICLE", "b", true)
    T.fake("ENTITY::IS_ENTITY_DEAD", "b", false)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 0.0, 0.0, 12.0)
    T.fake("ENTITY::GET_ENTITY_HEADING", "f32", 0.0)
    T.fake("ENTITY::GET_ENTITY_ROTATION", "v3", 0.0, 0.0, 0.0)
    T.fake("ENTITY::GET_ENTITY_FORWARD_VECTOR", "v3", 0.0, 1.0, 0.0)
    T.fake("ENTITY::GET_ENTITY_SPEED", "f32", 0.0)
    T.fake("ENTITY::GET_ENTITY_SPEED_VECTOR", "v3", 0.0, 0.0, 0.0)
    -- Packed v3 occupies slots 1 and 2, so the ground height buffer is slot 3.
    T.fake_out_buf("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", 3, "f32", 10.0)
    T.fake("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "b", true)
end

T.test("boots and ticks in offline/fake host", function()
    T.wait(80)
    T.logged("oppressor_mk2: ready")
end)

T.test("spawns fallback pulsebike when oppressor2 is not streamed", function()
    setup_base_world()
    T.fake("STREAMING::IS_MODEL_VALID", "b", false)
    T.fake_seq("STREAMING::HAS_MODEL_LOADED", "b", { false, true })
    T.fake("VISE::_CREATE_VEHICLE", "i32", 1)
    T.fake("VEHICLE::GET_CLOSEST_VEHICLE", "h", BIKE_SPAWN_1)

    T.press("END")
    T.wait(120)

    local find_calls = T.calls("VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32")
    T.truthy(#find_calls >= 1)
    T.equal(find_calls[1][4], 71)

    local create_calls = T.calls("VISE::_CREATE_VEHICLE", "u64,v3,f32")
    T.equal(#create_calls, 1)
    T.equal(create_calls[1][1], tonumber(vise.mm3_64("pulsebike")))

    local warp_calls = T.calls("TASK::TASK_WARP_PED_INTO_VEHICLE", "h,h,i32")
    T.equal(#warp_calls, 1)
    T.equal(warp_calls[1][1], PED_HANDLE)
    T.equal(warp_calls[1][2], BIKE_SPAWN_1)
    T.equal(#T.calls("VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE", "h,u32"), 0, "spawn must leave donor nitrous uninstalled")

    -- Within mount_grace_ticks (~45 ticks), flight gravity=false must NOT be immediately reverted!
    local grav_calls = T.calls("VEHICLE::SET_VEHICLE_GRAVITY", "h,b")
    T.truthy(#grav_calls >= 1)
    T.equal(grav_calls[1][2], false)
    T.equal(grav_calls[#grav_calls][2], false)
    T.logged("spawned & mounted pulsebike")
    vise.events.emit("vise.mods.restore_all")
    T.wait(40)
end)

T.test("automatically prefers oppressor2 when custom model is valid", function()
    setup_base_world()
    T.fake("STREAMING::IS_MODEL_VALID", "b", true)
    T.fake("STREAMING::HAS_MODEL_LOADED", "b", true)
    T.fake("VISE::_CREATE_VEHICLE", "i32", 1)
    T.fake("VEHICLE::GET_CLOSEST_VEHICLE", "h", BIKE_SPAWN_2)

    T.press("END")
    T.wait(100)

    local create_calls = T.calls("VISE::_CREATE_VEHICLE", "u64,v3,f32")
    T.equal(#create_calls, 1)
    T.equal(create_calls[1][1], tonumber(vise.mm3_64("oppressor2")))
    T.logged("spawned & mounted oppressor2")
    vise.events.emit("vise.mods.restore_all")
    T.wait(40)
end)

T.test("hover stabilization, flight thrust, and rocket boost work while riding", function()
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_CONVERT)
    T.fake("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "v3", 0.0, -1.2, 12.0)

    -- Convert current bike with F6 -> enables flight mode
    T.press("F6")
    T.wait(60)
    T.logged("converted current bike")

    T.hold("W")
    T.hold("LSHIFT")
    T.wait(120)
    T.release("W")
    T.release("LSHIFT")

    local rot_calls = T.calls("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b")
    T.truthy(#rot_calls >= 1)
    T.equal(rot_calls[#rot_calls][4], false)

    local vel_calls = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    T.truthy(#vel_calls >= 1)
    local last_vel = vel_calls[#vel_calls][2]
    T.truthy(last_vel.y > 0.5, "expected positive forward velocity along +Y")
    T.truthy(last_vel.z > 0.5, "expected positive climb velocity along +Z on LSHIFT")

    -- Test DualSense/Xbox RT trigger throttle + stick-back climb (LY = -1.0 -> climb UP)
    T.pad_axis("RT", 1.0)
    T.pad_axis("LY", -1.0)
    T.wait(100)
    T.pad_axis("RT", 0.0)
    T.pad_axis("LY", 0.0)
    local pad_vels = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    T.truthy(#pad_vels > #vel_calls)
    T.truthy(pad_vels[#pad_vels][2].y > 0.5, "expected RT pad trigger forward velocity along +Y")
    T.truthy(pad_vels[#pad_vels][2].z > 0.5, "expected stick-back (LY=-1) climb velocity along +Z")

    -- Let the normal jet warm up, then check only the frames after E.
    T.hold("W")
    T.wait(450)
    T.release("W")
    local normal = T.calls("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32")
    local jet = normal[#normal]
    T.truthy(jet[4] >= 180 and jet[3] <= 100, "expected purple jet during normal thrust")
    local frames = #T.calls("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b")
    T.press("E")
    T.wait(100)

    local lights = T.calls("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32")
    local boosted_frames = #T.calls("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b") - frames
    T.truthy(boosted_frames > 0)
    T.equal(#lights - #normal, boosted_frames, "one glow per boosted frame")
    for i = #normal + 1, #lights do
        local lc = lights[i]
        T.truthy(lc[2] >= 240 and lc[3] >= 140 and lc[4] <= 50 and lc[5] >= 6.0, "orange boost light")
    end
    T.equal(#T.calls("FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32"), 0, "no exhaust explosions")

    local pfx_calls = T.calls("GRAPHICS::_PLAY_ANIMPOSTFX_STACKHASH", "u32")
    T.equal(#pfx_calls, 1, "expected one CamPushInNeutral postfx call on boost")
    T.equal(pfx_calls[#pfx_calls][1], 0x15B714F1)

    local boost_events = T.events("oppressor_mk2:action")
    local saw_boost = false
    for _, ev in ipairs(boost_events) do
        if ev.payload ~= nil and ev.payload.kind == "boost" then
            saw_boost = true
            break
        end
    end
    T.truthy(saw_boost, "expected oppressor_mk2:action boost event")
end)

local function fire_at_hostile_vehicle()
    T.fake("VEHICLE::GET_RANDOM_VEHICLE_IN_SPHERE", "h", TARGET_VEH_HANDLE)
    T.fake("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h", 401)
    T.fake("PED::IS_PED_IN_COMBAT", "b", true)

    -- Alternate bike coords (0,0,12) and target vehicle coords (0,65,12) in small batches
    for _ = 1, 3 do
        local seq: { { number } } = {}
        for _ = 1, 20 do
            table.insert(seq, { 0.0, 0.0, 12.0 }) -- bike coords
            table.insert(seq, { 0.0, 65.0, 12.0 }) -- target coords
        end
        T.fake_seq("ENTITY::GET_ENTITY_COORDS", "v3", seq)
        T.wait(260)
    end

    -- Fire homing missile -> let missile step and intercept target at (0,65,12)
    T.fake_seq("ENTITY::GET_ENTITY_COORDS", "v3", {
        { 0.0, 0.0, 12.0 }, -- bike coords on fire tick
        { 0.0, 65.0, 12.0 }, -- target coords (clamps here for missile tracking)
    })
    T.press("LMB")
end

T.test("weapons cycle, homing lock-on fires and detonates, MG shoots, and R reloads", function()
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_CONVERT)
    fire_at_hostile_vehicle()
    T.wait(850)

    local exp_calls = T.calls("FIRE::ADD_OWNED_EXPLOSION", "h,v3,i32,f32,b,b,f32")
    T.truthy(#exp_calls >= 1, "expected missile detonation via FIRE::ADD_OWNED_EXPLOSION")
    T.equal(exp_calls[1][3], 38) -- EXP_TAG_ROCKET
    T.near(exp_calls[1][2].y, 65.0, 0.1)

    -- Cycle weapon Q -> MISSILES -> EXPLOSIVE_MG
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 0.0, 0.0, 12.0)
    T.press("Q")
    T.wait(40)
    T.press("Q")
    T.wait(40)
    T.press("LMB")
    T.wait(60)
    local mg_calls = T.calls("MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS", "v3,v3,i32,b,u32,h,b,f32,b")
    T.truthy(#mg_calls >= 1, "expected explosive MG bullet call")

    -- Cycle Q -> STANDARD_MG (no extra explosion) -> HOMING and test reload (R)
    local exp_before_std = #T.calls("FIRE::ADD_OWNED_EXPLOSION", "h,v3,i32,f32,b,b,f32")
    local mg_before_std = #T.calls("MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS", "v3,v3,i32,b,u32,h,b,f32,b")
    T.press("Q")
    T.wait(40)
    T.press("LMB")
    T.wait(60)
    local mg_after_std = #T.calls("MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS", "v3,v3,i32,b,u32,h,b,f32,b")
    local exp_after_std = #T.calls("FIRE::ADD_OWNED_EXPLOSION", "h,v3,i32,f32,b,b,f32")
    T.truthy(mg_after_std > mg_before_std, "expected STANDARD_MG non-explosive bullet call")
    T.equal(exp_after_std, exp_before_std, "STANDARD_MG must not spawn explosions")

    T.press("Q")
    T.wait(40)
    T.clear_events()
    T.press("R")
    T.wait(60)
    local evs = T.events("oppressor_mk2:action")
    local saw_reload = false
    for _, ev in ipairs(evs) do
        if ev.payload ~= nil and ev.payload.kind == "reload" then
            saw_reload = true
            break
        end
    end
    T.truthy(saw_reload, "expected reload event")
end)

T.test("deploys countermeasures with G and restores gravity on restore_all and hot reload", function()
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_CONVERT)
    T.fake("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "v3", 1.2, -1.6, 12.2)

    T.press("G")
    T.wait(60)
    local flare_calls = T.calls("FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32")
    T.truthy(#flare_calls >= 2, "expected dual flare explosions")
    T.equal(flare_calls[1][2], 37) -- EXP_TAG_FLARE

    T.reset()
    T.fake("PLAYER::PLAYER_PED_ID", "h", PED_HANDLE)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    vise.events.emit("vise.mods.restore_all")
    T.wait(80)
    local grav_calls = T.calls("VEHICLE::SET_VEHICLE_GRAVITY", "h,b")
    T.truthy(#grav_calls >= 1)
    T.equal(grav_calls[#grav_calls][2], true)

    -- Verify hot reload preserves script health
    local reloaded = T.reload("oppressor_mk2")
    T.truthy(reloaded >= 1)
    T.logged("oppressor_mk2: ready")
end)

T.test("mounts oppressor2_shell over converted bike when streamed and cleans up on F6 revert", function()
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_SHELL)
    T.fake("STREAMING::IS_MODEL_VALID", "b", true)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", tonumber(vise.mm3_64("oppressor2_shell")))
    T.fake("VISE::_CREATE_OBJECT", "i32", 1)
    T.fake("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", SHELL_OBJ_1)
    T.fake("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "b", true)

    T.press("F6")
    T.wait(120)

    local obj_calls = T.calls("VISE::_CREATE_OBJECT", "u64,v3,b")
    T.truthy(#obj_calls >= 1)
    T.equal(obj_calls[1][1], tonumber(vise.mm3_64("oppressor2_shell")))

    local col_calls = T.calls("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b")
    T.truthy(#col_calls >= 1)
    T.equal(col_calls[1][1], SHELL_OBJ_1)
    T.equal(col_calls[1][2], false)

    local att_calls = T.calls("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32")
    T.truthy(#att_calls >= 1)
    T.equal(att_calls[1][1], SHELL_OBJ_1)
    T.equal(att_calls[1][2], BIKE_SHELL)
    local offsets = T.calls("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3")
    T.equal(offsets[#offsets][1], SHELL_OBJ_1, "light follows the visible shell")
    T.near(offsets[#offsets][2].x, 0.0, 1e-4, "nozzle is centred")

    local alpha_calls = T.calls("ENTITY::SET_ENTITY_ALPHA", "h,i32,b")
    T.truthy(#alpha_calls >= 1)
    T.equal(alpha_calls[1][1], BIKE_SHELL)
    T.equal(alpha_calls[1][2], 0)
    T.equal(alpha_calls[1][3], false)

    local vis_calls = T.calls("ENTITY::SET_ENTITY_VISIBLE", "h,b")
    local saw_shell_visible = false
    for _, vc in ipairs(vis_calls) do
        if vc[1] == BIKE_SHELL then
            T.equal(vc[2], true, "donor bike must stay SET_ENTITY_VISIBLE=true so attached shell/ped remain visible")
        elseif vc[1] == SHELL_OBJ_1 and vc[2] == true then
            saw_shell_visible = true
        end
    end
    T.truthy(saw_shell_visible, "expected SET_ENTITY_VISIBLE=true on shell object")
    T.logged("attached 3D shell oppressor2_shell")

    -- Revert with F6 -> must detach, delete shell object, and reset alpha/visibility
    T.press("F6")
    T.wait(80)

    local det_calls = T.calls("ENTITY::DETACH_ENTITY", "h,b,b")
    T.truthy(#det_calls >= 1)
    T.equal(det_calls[#det_calls][1], SHELL_OBJ_1)

    local del_calls = T.calls("OBJECT::DELETE_OBJECT", "buf")
    T.truthy(#del_calls >= 1)

    local reset_calls = T.calls("ENTITY::RESET_ENTITY_ALPHA", "h")
    local saw_reset_bike = false
    for _, rc in ipairs(reset_calls) do
        if rc[1] == BIKE_SHELL then
            saw_reset_bike = true
            break
        end
    end
    T.truthy(saw_reset_bike, "expected RESET_ENTITY_ALPHA on donor bike")

    local vis_after = T.calls("ENTITY::SET_ENTITY_VISIBLE", "h,b")
    T.equal(vis_after[#vis_after - 1][1], BIKE_SHELL)
    T.equal(vis_after[#vis_after - 1][2], true)
end)

T.test("attaches oppressor2_shell on END fallback spawn and deletes on restore_all", function()
    setup_base_world()
    T.fake_seq("STREAMING::IS_MODEL_VALID", "b", { false, true })
    T.fake("STREAMING::HAS_MODEL_LOADED", "b", true)
    T.fake("VISE::_CREATE_VEHICLE", "i32", 1)
    T.fake("VEHICLE::GET_CLOSEST_VEHICLE", "h", BIKE_SHELL_2)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", tonumber(vise.mm3_64("oppressor2_shell")))
    T.fake("VISE::_CREATE_OBJECT", "i32", 1)
    T.fake("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", SHELL_OBJ_2)
    T.fake("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "b", true)

    T.press("END")
    T.wait(160)
    T.logged("spawned & mounted pulsebike")
    T.logged("attached 3D shell oppressor2_shell")

    vise.events.emit("vise.mods.restore_all")
    T.wait(80)

    local del_calls = T.calls("OBJECT::DELETE_OBJECT", "buf")
    T.truthy(#del_calls >= 1)
    local reset_calls = T.calls("ENTITY::RESET_ENTITY_ALPHA", "h")
    local saw_reset = false
    for _, rc in ipairs(reset_calls) do
        if rc[1] == BIKE_SHELL_2 then
            saw_reset = true
            break
        end
    end
    T.truthy(saw_reset, "expected RESET_ENTITY_ALPHA on BIKE_SHELL_2")
end)

T.test("dismount parks Oppressor Mk II upright with hidden donor and remount restores flight", function()
    local BIKE_DISMOUNT = 207
    local SHELL_OBJ_3 = 307
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_DISMOUNT)
    T.fake("STREAMING::IS_MODEL_VALID", "b", true)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", tonumber(vise.mm3_64("oppressor2_shell")))
    T.fake("VISE::_CREATE_OBJECT", "i32", 1)
    T.fake("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", SHELL_OBJ_3)
    T.fake("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "b", true)

    T.press("F6")
    T.wait(120)
    T.logged("attached 3D shell oppressor2_shell")

    local reset_before_cnt = 0
    for _, rc in ipairs(T.calls("ENTITY::RESET_ENTITY_ALPHA", "h")) do
        if rc[1] == BIKE_DISMOUNT then
            reset_before_cnt += 1
        end
    end

    -- Dismount while Oppressor Mk II stays spawned nearby
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", 0)
    T.wait(100)

    local reset_after_cnt = 0
    for _, rc in ipairs(T.calls("ENTITY::RESET_ENTITY_ALPHA", "h")) do
        if rc[1] == BIKE_DISMOUNT then
            reset_after_cnt += 1
        end
    end
    T.equal(reset_after_cnt, reset_before_cnt, "dismount must NOT reset alpha and reveal donor bike")

    local grav_calls = T.calls("VEHICLE::SET_VEHICLE_GRAVITY", "h,b")
    local last_grav: boolean? = nil
    for _, gc in ipairs(grav_calls) do
        if gc[1] == BIKE_DISMOUNT then
            last_grav = gc[2]
        end
    end
    T.equal(last_grav, false, "parked Oppressor must keep gravity=false so hidden donor stays upright")

    local rot_calls = T.calls("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b")
    local last_rot = nil
    for _, rc in ipairs(rot_calls) do
        if rc[1] == BIKE_DISMOUNT then
            last_rot = rc
        end
    end
    T.truthy(last_rot ~= nil)
    if last_rot ~= nil then
        T.near(last_rot[2].x, 0.0, 1e-4)
        T.near(last_rot[2].y, 0.0, 1e-4)
    end

    local vel_calls_parked = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    local last_vel_parked = nil
    for _, vc in ipairs(vel_calls_parked) do
        if vc[1] == BIKE_DISMOUNT then
            last_vel_parked = vc
        end
    end
    T.truthy(last_vel_parked ~= nil)
    if last_vel_parked ~= nil then
        T.near(last_vel_parked[2].x, 0.0, 1e-4)
        T.near(last_vel_parked[2].y, 0.0, 1e-4)
    end

    -- Remount and press W without pressing X -> flight automatically re-engages!
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_DISMOUNT)
    T.hold("W")
    T.wait(100)
    T.release("W")

    local vel_calls_remount = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    T.truthy(#vel_calls_remount > #vel_calls_parked)
    T.truthy(vel_calls_remount[#vel_calls_remount][2].y > 0.5, "remounting must auto-restore flight without pressing X")

    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)
T.test("speed cap follows altitude and X ground mode preserves vertical velocity and normal driving", function()
    local bike = 208
    local road_mps = 208.7 / 3.6
    local air_mps = 175.0 / 3.6
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", bike)
    -- Keep feeding an overspeed vector so the final write exposes the active cap.
    T.fake("ENTITY::GET_ENTITY_SPEED_VECTOR", "v3", 0.0, 100.0, 3.0)
    T.press("F6")
    T.wait(1000) -- 2 m above the road, still in hover mode
    local hover = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    T.truthy(#hover > 0)
    T.equal(hover[#hover][1], bike)
    T.near(hover[#hover][2].y, road_mps, 0.01)

    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 0.0, 0.0, 40.0)
    T.wait(1000) -- 30 m above the road, no manual mode toggle
    local air = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    T.truthy(#air > #hover)
    T.near(air[#air][2].y, air_mps, 0.01)

    T.press("X")
    T.wait(1000)
    local road = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    T.truthy(#road > #air)
    T.near(road[#road][2].y, road_mps, 0.01)
    T.near(road[#road][2].z, 3.0, 1e-4)

    T.fake("ENTITY::GET_ENTITY_SPEED_VECTOR", "v3", 0.0, 20.0, 3.0)
    T.wait(100)
    local normal = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    T.equal(#normal, #road, "ground mode must leave driving below the cap to the game")

    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)

-- A projected reticle means the target passed both the native filter and the aim cone.
local function expect_reticle(visible: boolean, reason: string)
    local projection = "GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD"
    local before = #T.calls(projection, "v3,buf,buf")
    local coords: { { number } } = {}
    for _ = 1, 8 do
        table.insert(coords, { 0, 0, 12 })
        table.insert(coords, { 0, 65, 12 })
    end
    T.fake_seq("ENTITY::GET_ENTITY_COORDS", "v3", coords)
    T.wait(50)
    T.equal(#T.calls(projection, "v3,buf,buf") > before, visible, reason)
end

T.test("homing requires a live enemy or another player inside a vehicle", function()
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", 209)
    T.press("F6")
    T.fake("VEHICLE::GET_RANDOM_VEHICLE_IN_SPHERE", "h", TARGET_VEH_HANDLE)
    T.fake("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h", 0)
    expect_reticle(false, "empty car")
    T.fake("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h", 401)
    T.fake("PED::GET_RELATIONSHIP_BETWEEN_PEDS", "i32", 4)
    expect_reticle(false, "ordinary traffic and mere dislike")
    T.fake("PED::IS_PED_A_PLAYER", "b", true)
    expect_reticle(true, "other player driving")
    T.fake("VEHICLE::GET_RANDOM_VEHICLE_IN_SPHERE", "h", 0)
    expect_reticle(true, "valid target retained between random probes")
    T.fake("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h", 0)
    expect_reticle(false, "occupant exited, lose lock immediately")
    T.fake("VEHICLE::GET_RANDOM_VEHICLE_IN_SPHERE", "h", TARGET_VEH_HANDLE)
    T.fake("VEHICLE::GET_VEHICLE_NUMBER_OF_PASSENGERS", "i32", 1)
    T.fake("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "i32", 3)
    T.fake_seq("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h", { 0, 0, 0, 402, 0 })
    expect_reticle(true, "player in rear passenger seat")
    T.fake("ENTITY::IS_ENTITY_DEAD", "b", true)
    expect_reticle(false, "destroyed vehicle")
    T.fake("ENTITY::IS_ENTITY_DEAD", "b", false)
    T.fake("VEHICLE::GET_RANDOM_VEHICLE_IN_SPHERE", "h", 209)
    expect_reticle(false, "own bike")
    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)
T.test("homing ignores civilians and players on foot but recognizes hostile NPCs and police pursuit", function()
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", 210)
    T.press("F6")
    T.fake_out_buf("PED::GET_CLOSEST_PED", 6, "u64,u64", 403, 0)
    T.fake("PED::GET_CLOSEST_PED", "b", true)
    expect_reticle(false, "civilian on foot")
    T.fake("PED::IS_PED_A_PLAYER", "b", true)
    T.fake("PED::IS_PED_IN_COMBAT", "b", true)
    expect_reticle(false, "player on foot even during combat")
    T.fake("PED::IS_PED_A_PLAYER", "b", false)
    expect_reticle(true, "NPC in combat with rider")
    T.fake("PED::IS_PED_IN_ANY_VEHICLE", "b", true)
    expect_reticle(false, "seated NPC is not an independent target")
    T.fake("PED::IS_PED_IN_ANY_VEHICLE", "b", false)
    T.fake("PED::IS_PED_IN_COMBAT", "b", false)
    T.fake("PED::GET_RELATIONSHIP_BETWEEN_PEDS", "i32", 5)
    expect_reticle(true, "hostile faction")
    T.fake("PED::_IS_PED_A_COP", "b", true)
    T.fake("PLAYER::GET_PLAYER_WANTED_LEVEL", "i32", 0)
    expect_reticle(false, "police without pursuit")
    T.fake("PLAYER::GET_PLAYER_WANTED_LEVEL", "i32", 2)
    expect_reticle(true, "police while wanted")
    T.fake("PLAYER::GET_PLAYER_WANTED_LEVEL", "i32", 0)
    expect_reticle(false, "pursuit ended")
    T.fake("PLAYER::GET_PLAYER_WANTED_LEVEL", "i32", 2)
    expect_reticle(true, "new pursuit")
    T.fake("PED::GET_CLOSEST_PED", "b", false)
    local conversions = T.log_count("converted current bike")
    T.press("F6")
    T.wait(60)
    T.press("F6")
    T.wait(60)
    T.equal(T.log_count("converted current bike"), conversions + 1)
    expect_reticle(false, "re-conversion must forget the old target")
    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)
T.test("a launched missile permanently drops tracking when its vehicle is vacated", function()
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", 211)
    T.press("F6")
    fire_at_hostile_vehicle()
    T.fake("VEHICLE::GET_RANDOM_VEHICLE_IN_SPHERE", "h", 0)
    T.fake("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h", 0)
    T.wait(100)
    T.fake("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h", 401)
    T.wait(750)
    T.truthy(#T.calls("FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32") > 0, "missile trail expected")
    T.equal(#T.calls("FIRE::ADD_OWNED_EXPLOSION", "h,v3,i32,f32,b,b,f32"), 0, "no guided hit after losing target")
    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)
T.test("A brakes and descends, LS alone fires once, braking cancels boost", function()
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", 212)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 0.0, 0.0, 30.0)
    T.fake("ENTITY::GET_ENTITY_SPEED_VECTOR", "v3", 0.0, 20.0, 0.0)
    T.press("F6")
    T.wait(60)

    local function expect_braking()
        local vels = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
        local v = vels[#vels][2]
        T.truthy(v.y > 0 and v.y < 20.0, "brake must overcome throttle")
        T.truthy(v.z < 0, "A must descend at altitude")
    end
    T.pad_axis("RT", 1.0)
    T.pad_hold("A")
    T.wait(60)
    expect_braking()
    T.pad_press("LS")
    T.wait(60)
    expect_braking()
    T.pad_release("A")
    T.wait(60)
    T.equal(#T.calls("GRAPHICS::_PLAY_ANIMPOSTFX_STACKHASH", "u32"), 0, "A wins, no queued boost")

    T.pad_axis("RT", 0.0)
    T.fake("ENTITY::GET_ENTITY_SPEED_VECTOR", "v3", 0.0, 0.0, 0.0)
    T.pad_hold("L3")
    T.wait(80)
    local boosted = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    T.truthy(boosted[#boosted][2].y > 0.0, "LS alone must supply thrust")
    local masked = T.calls("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b")
    T.equal(masked[#masked][2], 0x63A0D258, "suppress donor horn while LS is held")
    T.equal(#T.calls("GRAPHICS::_PLAY_ANIMPOSTFX_STACKHASH", "u32"), 1)
    T.fake("ENTITY::GET_ENTITY_SPEED_VECTOR", "v3", 0.0, 20.0, 0.0)
    T.pad_hold("A")
    T.wait(60)
    expect_braking()
    T.equal(#T.calls("GRAPHICS::_STOP_ANIMPOSTFX_STACKHASH", "u32"), 1)
    T.pad_release("A")
    T.wait(3400) -- Keep LS held across a full recharge.
    T.pad_release("L3")
    local boosts = 0
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil and ev.payload.kind == "boost" then
            boosts += 1
        end
    end
    T.equal(boosts, 1, "holding LS must not auto-fire again")
    T.equal(#T.calls("VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE", "h,u32"), 0)
    T.equal(#T.calls("VEHICLE::_SET_NITROUS_LEVEL", "h,f32"), 0)
    T.equal(#T.calls("VEHICLE::_OVERRIDE_NITROUS_CAPACITY", "h,f32"), 0)
    T.equal(#T.calls("FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32"), 0)

    T.press("X")
    T.wait(60)
    T.pad_press("LS")
    T.wait(60)
    T.equal(#T.calls("GRAPHICS::_PLAY_ANIMPOSTFX_STACKHASH", "u32"), 2, "fresh click works on the road")
    T.pad_hold("A")
    T.wait(60)
    local stopped = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    T.truthy(stopped[#stopped][2].y < 20.0, "ground brake cancels boost")
    T.near(stopped[#stopped][2].z, 0.0, 1e-4)
    T.pad_release("A")
    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)
T.test("riding suppresses ped guns/wheel, RB fires instead of LB, and TAB/RS toggles auto-lock vs crosshair", function()
    local BIKE_AIM = 212
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_AIM)
    T.fake("WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH", "u32", 0xA2719263)

    T.press("F6")
    T.wait(60)

    local firing_calls = T.calls("PLAYER::DISABLE_PLAYER_FIRING", "u64,b")
    T.truthy(#firing_calls >= 1 and firing_calls[#firing_calls][2] == true, "expected drive-by firing disabled")

    local holster_calls = T.calls("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32")
    T.truthy(#holster_calls >= 1 and holster_calls[1][2] == 0xA2719263, "expected unarmed weapon holster on mount")

    local dis_calls = T.calls("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b")
    local seen_hashes: { [number]: boolean } = {}
    for _, dc in ipairs(dis_calls) do
        seen_hashes[dc[2]] = true
    end
    T.truthy(seen_hashes[0xAC4BD4F1], "expected weapon wheel control suppressed")
    T.truthy(seen_hashes[0x07CE1E61], "expected attack control suppressed")
    T.truthy(seen_hashes[0x65D24C98], "expected bike handbrake suppressed for RB fire")
    T.truthy(seen_hashes[0x889A626F], "expected stock vehicle weapon control suppressed")

    -- LB is occupied by game weapon wheel and must NOT fire Oppressor missiles
    T.clear_events()
    T.pad_press("LB")
    T.wait(40)
    local lb_fire = false
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil and ev.payload.kind == "fire_missile" then
            lb_fire = true
        end
    end
    T.equal(lb_fire, false, "LB must not fire missiles anymore")

    -- RB (R1) MUST fire Oppressor missiles
    T.clear_events()
    T.pad_press("RB")
    T.wait(60)
    local rb_fire = false
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil and ev.payload.kind == "fire_missile" then
            rb_fire = true
        end
    end
    T.truthy(rb_fire, "RB (R1) must fire missiles")

    -- TAB toggles to Crosshair ("MISSILES"), RS toggles back to Auto-Lock ("HOMING")
    T.clear_events()
    T.press("TAB")
    T.wait(40)
    local tab_evs = T.events("oppressor_mk2:action")
    T.truthy(#tab_evs >= 1 and tab_evs[#tab_evs].payload.kind == "aim_toggle")
    T.equal(tab_evs[#tab_evs].payload.detail, "MISSILES")

    T.clear_events()
    T.pad_press("RS")
    T.wait(40)
    local rs_evs = T.events("oppressor_mk2:action")
    T.truthy(#rs_evs >= 1 and rs_evs[#rs_evs].payload.kind == "aim_toggle")
    T.equal(rs_evs[#rs_evs].payload.detail, "HOMING")

    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)
T.test("mounts animated wings/fins, swaps paint live, restricts Terrorbyte loadouts, and cleans all 5 objects", function()
    local BIKE_MOD = 213
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_MOD)
    T.fake("STREAMING::IS_MODEL_VALID", "b", true)
    T.fake("STREAMING::HAS_MODEL_LOADED", "b", true)
    T.fake("VISE::_CREATE_OBJECT", "i32", 1)
    T.fake("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "b", true)

    T.fake_seq("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", {
        401, 402, 403, 404, 405, 406, 407, 408, 409, 410, 411,
    })
    T.fake_seq("ENTITY::GET_ENTITY_MODEL", "u64", {
        tonumber(vise.mm3_64("pulsebike")), -- begin_attach_shell is_vehicle_model_name
        tonumber(vise.mm3_64("oppressor2_shell")),
        tonumber(vise.mm3_64("oppressor2_wing_l")),
        tonumber(vise.mm3_64("oppressor2_wing_r")),
        tonumber(vise.mm3_64("oppressor2_fins_l")),
        tonumber(vise.mm3_64("oppressor2_fins_r")),
        tonumber(vise.mm3_64("oppressor2_pod_rockets")),
        tonumber(vise.mm3_64("pulsebike")), -- cycle_paint begin_attach_shell check
        tonumber(vise.mm3_64("oppressor2_shell_white")),
        tonumber(vise.mm3_64("oppressor2_wing_l_white")),
        tonumber(vise.mm3_64("oppressor2_wing_r_white")),
        tonumber(vise.mm3_64("oppressor2_fins_l_white")),
        tonumber(vise.mm3_64("oppressor2_fins_r_white")),
    })

    T.press("F6")
    T.wait(800)
    T.logged("attached 3D shell oppressor2_shell")

    local att = T.calls("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32")
    local seen_objs: { [number]: boolean } = {}
    for _, ac in ipairs(att) do
        seen_objs[ac[1]] = true
    end
    T.truthy(seen_objs[401] and seen_objs[402] and seen_objs[403] and seen_objs[404] and seen_objs[405], "expected body + 4 wing/fin attachments")

    -- Trigger wing animation changes via airborne high-speed flight (35 m/s at 20m AGL)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 0.0, 0.0, 30.0)
    T.fake("ENTITY::GET_ENTITY_SPEED_VECTOR", "v3", 0.0, 35.0, 0.0)
    T.hold("W")
    T.wait(220)
    T.release("W")
    local att_after_anim = T.calls("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32")
    T.truthy(#att_after_anim > #att, "expected animated wing/fin transforms to update attachments")
    local saw_upper_outward = false
    local saw_lower_roll = false
    for i = #att + 1, #att_after_anim do
        local ac = att_after_anim[i]
        if ac[1] == 404 and ac[4].x < -0.05 then
            saw_upper_outward = true
        end
        if (ac[1] == 402 or ac[1] == 403) and math.abs(ac[5].y) > 0.01 then
            saw_lower_roll = true
        end
    end
    T.truthy(saw_upper_outward, "expected upper extendable left wing to slide outward negative X during flight")
    T.equal(saw_lower_roll, false, "lower landing skids must stay rigidly unrotated")
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 0.0, 0.0, 12.0)
    T.fake("ENTITY::GET_ENTITY_SPEED_VECTOR", "v3", 0.0, 0.0, 0.0)

    -- Live paint cycle -> oppressor2_shell_white
    T.clear_events()
    vise.events.emit("oppressor_mk2:cycle_paint")
    T.wait(250)
    local paint_ok = false
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil and ev.payload.kind == "paint_change" and ev.payload.detail == "white" then
            paint_ok = true
        end
    end
    T.truthy(paint_ok, "expected live paint_change to white")
    T.logged("attached 3D shell oppressor2_shell_white")

    -- Terrorbyte loadout cycle: ALL -> MISSILES -> EXPLOSIVE_CANNON -> STANDARD_MG
    T.clear_events()
    vise.events.emit("oppressor_mk2:cycle_loadout") -- MISSILES
    T.wait(40)
    vise.events.emit("oppressor_mk2:cycle_loadout") -- EXPLOSIVE_CANNON
    T.wait(40)
    T.press("Q") -- locked in EXPLOSIVE_MG
    T.wait(40)
    vise.events.emit("oppressor_mk2:cycle_loadout") -- STANDARD_MG
    T.wait(40)
    T.press("TAB") -- stays STANDARD_MG
    T.wait(40)

    local last_loadout = ""
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil and ev.payload.kind == "loadout_cycle" then
            last_loadout = ev.payload.detail
        elseif ev.payload ~= nil and ev.payload.kind == "aim_toggle" then
            T.equal(ev.payload.detail, "STANDARD_MG")
        end
    end
    T.equal(last_loadout, "STANDARD_MG")

    -- Revert loadout to ALL and paint to black, then restore cleanly
    vise.events.emit("oppressor_mk2:set_paint", "black")
    T.wait(40)
    vise.events.emit("oppressor_mk2:cycle_loadout")
    T.wait(40)
    vise.events.emit("vise.mods.restore_all")
    T.wait(80)
    local del_calls = T.calls("OBJECT::DELETE_OBJECT", "buf")
    T.truthy(#del_calls >= 5, "expected body + animated/addon objects deleted on restore")
end)

T.test("RT drives straight without donor steering contamination or heading jitter drift", function()
    local BIKE_STRAIGHT = 214
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_STRAIGHT)
    T.fake("VEHICLE::_TRY_GET_VEHICLE_CONTROL_INPUT_VALUE", "b", true)
    T.fake_out_buf("VEHICLE::_TRY_GET_VEHICLE_CONTROL_INPUT_VALUE", 4, "f32", 0.25)

    -- Simulate active gamepad before mounting (matches real hardware controller connected)
    T.pad_axis("LX", 0.0)
    T.press("F6")
    T.wait(60)

    -- Feed RT throttle + minor LX drift inside 0.16 deadzone + noisy entity yaw
    local ctrl_before = #T.calls("VEHICLE::_TRY_GET_VEHICLE_CONTROL_INPUT_VALUE", "h,u64,buf")
    T.fake_seq("ENTITY::GET_ENTITY_ROTATION", "v3", {
        { 0.0, 0.0, 0.05 },
        { 0.0, 0.0, -0.05 },
        { 0.0, 0.0, 0.04 },
        { 0.0, 0.0, 0.0 },
    })
    T.pad_axis("RT", 1.0)
    T.pad_axis("LX", 0.10)
    T.wait(120)
    T.pad_axis("RT", 0.0)
    T.pad_axis("LX", 0.0)

    local ctrl_after = #T.calls("VEHICLE::_TRY_GET_VEHICLE_CONTROL_INPUT_VALUE", "h,u64,buf")
    T.equal(ctrl_after, ctrl_before, "gamepad active must bypass donor bike steering/throttle fallback")

    local rot_calls = T.calls("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b")
    T.truthy(#rot_calls >= 1)
    T.near(rot_calls[#rot_calls][2].z, 0.0, 0.06)

    local vel_calls = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    T.truthy(#vel_calls >= 1)
    T.near(vel_calls[#vel_calls][2].x, 0.0, 0.15)
    T.truthy(vel_calls[#vel_calls][2].y > 0.5, "expected straight forward velocity along +Y on RT")

    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)
T.test("Lazer weapon wheel (LB/Tab hold): slowmo, camera lock, ITEMS tab, UNARMED safety, and L1+Right guard", function()
    local BIKE_WHEEL = 215
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_WHEEL)
    T.fake("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "v3", 1.2, -1.6, 12.2)

    T.press("F6")
    T.wait(60)

    -- 1. Hold LB -> opens wheel, slows time, blocks camera look; RX=+1 selects UNARMED on release
    T.clear_events()
    T.pad_hold("LB")
    T.wait(50)

    local ts_calls = T.calls("MISC::SET_TIME_SCALE", "f32")
    T.truthy(#ts_calls >= 1, "expected slow-mo SET_TIME_SCALE while wheel is open")
    T.near(ts_calls[#ts_calls][1], 0.30, 0.01)

    local dis_calls = T.calls("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b")
    local blocked: { [number]: boolean } = {}
    for _, dc in ipairs(dis_calls) do
        blocked[dc[2]] = true
    end
    T.truthy(blocked[0xA987235F], "expected INPUT_LOOK_LR blocked while wheel open")
    T.truthy(blocked[0xD2047988], "expected INPUT_LOOK_UD blocked while wheel open")

    T.pad_axis("RX", 1.0)
    T.pad_axis("RY", 0.0)
    T.wait(40)
    T.pad_release("LB")
    T.pad_axis("RX", 0.0)
    T.wait(40)

    local ts_after = T.calls("MISC::SET_TIME_SCALE", "f32")
    T.near(ts_after[#ts_after][1], 1.0, 1e-4, "releasing LB must restore normal time scale 1.0")

    local saw_unarmed = false
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil and ev.payload.kind == "weapon_wheel" and ev.payload.detail == "UNARMED" then
            saw_unarmed = true
        end
    end
    T.truthy(saw_unarmed, "expected weapon_wheel UNARMED selection on release")

    -- 2. While UNARMED, firing RB or LMB must produce zero shots/missiles
    T.wait(180)
    T.clear_events()
    local mg_before = #T.calls("MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS", "v3,v3,i32,b,u32,h,b,f32,b")
    T.pad_press("RB")
    T.press("LMB")
    T.wait(60)
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil then
            T.truthy(ev.payload.kind ~= "fire_missile" and ev.payload.kind ~= "fire_mg" and ev.payload.kind ~= "fire_standard_mg")
        end
    end
    T.equal(#T.calls("MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS", "v3,v3,i32,b,u32,h,b,f32,b"), mg_before)

    -- 3. Switch back to HOMING via wheel TOP, fire 1 missile, then use LB + RB (ITEMS tab) + RY=-1 (RELOAD)
    T.pad_hold("LB")
    T.pad_axis("RY", 1.0)
    T.wait(40)
    T.pad_release("LB")
    T.pad_axis("RY", 0.0)
    T.wait(180)

    T.press("LMB")
    T.wait(40)

    T.clear_events()
    T.pad_hold("LB")
    T.wait(40)
    T.pad_press("RB")
    T.wait(40)
    T.pad_axis("RY", -1.0)
    T.wait(40)
    T.pad_release("LB")
    T.pad_axis("RY", 0.0)
    T.wait(40)

    local saw_reload = false
    local fired_on_tab_switch = false
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil then
            if ev.payload.kind == "reload" then saw_reload = true end
            if ev.payload.kind == "fire_missile" then fired_on_tab_switch = true end
        end
    end
    T.equal(fired_on_tab_switch, false, "RB on open wheel switches tab instead of firing")
    T.truthy(saw_reload, "expected ITEMS RELOAD on release")

    -- 4. Holding LB + DPAD_RIGHT (vise-menu chord) cancels wheel and must NOT deploy countermeasures
    T.clear_events()
    T.pad_hold("LB")
    T.wait(40)
    T.pad_press("DPAD_RIGHT")
    T.wait(50)
    local ts_cancel = T.calls("MISC::SET_TIME_SCALE", "f32")
    T.near(ts_cancel[#ts_cancel][1], 1.0, 1e-4, "LB+DPAD_RIGHT must restore time scale")
    T.pad_release("LB")
    T.wait(40)
    local saw_cm_on_chord = false
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil and ev.payload.kind == "countermeasure" then
            saw_cm_on_chord = true
        end
    end
    T.equal(saw_cm_on_chord, false, "LB+DPAD_RIGHT must not deploy countermeasures")

    -- 5. Holding TAB >= 200ms opens KB wheel, exercises mouse-look cursor math, and pressing "2" + release selects EXPLOSIVE_MG
    T.clear_events()
    T.hold("TAB")
    T.wait(220)
    T.fake("PAD::GET_CONTROL_UNBOUND_NORMAL", "f32", -1.0)
    T.wait(50)
    T.fake("PAD::GET_CONTROL_UNBOUND_NORMAL", "f32", 0.0)
    T.press("2")
    T.wait(40)
    T.release("TAB")
    T.wait(40)
    local saw_cannon = false
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil and ev.payload.kind == "weapon_wheel" and ev.payload.detail == "EXPLOSIVE_MG" then
            saw_cannon = true
        end
    end
    T.truthy(saw_cannon, "expected hold Tab + 2 to commit EXPLOSIVE_MG")

    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)
T.test("parked Oppressor anchors XY, freezes on ground, unfreezes on remount, and renders visible Flares & Chaff", function()
    local BIKE_PARK_CM = 216
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_PARK_CM)
    T.fake("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "v3", 1.2, -1.8, 12.25)

    -- 1. Mount via F6, then deploy FLARES -> visible explosion + dynamic orange flare lights
    T.press("F6")
    T.wait(60)
    T.clear_events()
    T.press("G")
    T.wait(120)

    local flare_exps = T.calls("FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32")
    local saw_visible_flare = false
    for _, ec in ipairs(flare_exps) do
        if ec[2] == 37 and ec[3] >= 0.99 then
            saw_visible_flare = true
            break
        end
    end
    T.truthy(saw_visible_flare, "expected EXP_TAG_FLARE with non-zero damageScale=1.0 for visible FX")

    local lights = T.calls("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32")
    local saw_flare_light = false
    for _, lc in ipairs(lights) do
        if lc[2] >= 240 and lc[4] <= 40 and lc[5] >= 15.0 then
            saw_flare_light = true
            break
        end
    end
    T.truthy(saw_flare_light, "expected active 3D flare world light")

    -- Switch CM to CHAFF via wheel ITEMS -> SWAP_CM, wait out CM cooldown (5s), then deploy Chaff
    T.pad_hold("LB")
    T.wait(40)
    T.pad_press("RB")
    T.wait(40)
    T.pad_axis("RX", -1.0)
    T.pad_axis("RY", 0.0)
    T.wait(40)
    T.pad_release("LB")
    T.pad_axis("RX", 0.0)
    T.wait(5100)

    T.press("G")
    T.wait(100)
    local chaff_exps = T.calls("FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32")
    local saw_visible_chaff = false
    for _, ec in ipairs(chaff_exps) do
        if ec[2] == 13 and ec[3] >= 0.99 then
            saw_visible_chaff = true
            break
        end
    end
    T.truthy(saw_visible_chaff, "expected EXP_TAG_SMOKEGRENADE with damageScale=1.0 for Chaff cloud")

    -- 2. Dismount near ground at (0,0,10.56), then simulate game sideways drift -> must pin XY and freeze
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", 0)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 0.0, 0.0, 10.56)
    T.wait(100)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 2.4, -1.7, 10.56)
    T.wait(120)

    local pin_calls = T.calls("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32")
    T.truthy(#pin_calls >= 1, "expected SET_ENTITY_COORDS_NO_OFFSET to counter sideways drift")
    T.near(pin_calls[#pin_calls][2].x, 0.0, 1e-4)
    T.near(pin_calls[#pin_calls][2].y, 0.0, 1e-4)

    local frz_calls = T.calls("ENTITY::FREEZE_ENTITY_POSITION", "h,b")
    T.truthy(#frz_calls >= 1 and frz_calls[#frz_calls][1] == BIKE_PARK_CM and frz_calls[#frz_calls][2] == true, "expected settled parked Oppressor to freeze")

    -- 3. Player starts entering bike -> must immediately unfreeze!
    T.fake("PED::GET_VEHICLE_PED_IS_ENTERING", "h", BIKE_PARK_CM)
    T.wait(60)
    local unfrz_calls = T.calls("ENTITY::FREEZE_ENTITY_POSITION", "h,b")
    T.equal(unfrz_calls[#unfrz_calls][1], BIKE_PARK_CM)
    T.equal(unfrz_calls[#unfrz_calls][2], false, "expected bike to unfreeze immediately when player approaches/enters")

    -- Remount to reset CM back from CHAFF -> SMOKE -> NONE -> FLARES cleanly before restore_all
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_PARK_CM)
    T.wait(40)
    for _ = 1, 3 do
        T.pad_hold("LB"); T.wait(40); T.pad_press("RB"); T.wait(40)
        T.pad_axis("RX", -1.0); T.pad_axis("RY", 0.0); T.wait(40); T.pad_release("LB"); T.pad_axis("RX", 0.0)
        T.wait(40)
    end
    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)
T.test("without RT/W gas bike hugs ground with retracted wings; gas and climb lifts off and extends wings", function()
    local BIKE_GATED = 761
    setup_base_world()
    T.fake("STREAMING::IS_MODEL_VALID", "b", true)
    T.fake("STREAMING::HAS_MODEL_LOADED", "b", true)
    T.fake("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 0.0, 0.0, 10.9)
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_GATED)
    T.fake("VISE::_CREATE_OBJECT", "i32", 1)

    T.fake_seq("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", { 401, 402, 403, 404, 405, 406 })
    T.fake_seq("ENTITY::GET_ENTITY_MODEL", "u64", {
        tonumber(vise.mm3_64("pulsebike")), -- begin_attach_shell is_vehicle_model_name
        tonumber(vise.mm3_64("oppressor2_shell")),
        tonumber(vise.mm3_64("oppressor2_wing_l")),
        tonumber(vise.mm3_64("oppressor2_wing_r")),
        tonumber(vise.mm3_64("oppressor2_fins_l")),
        tonumber(vise.mm3_64("oppressor2_fins_r")),
        tonumber(vise.mm3_64("oppressor2_pod_rockets")),
    })

    T.press("F6")
    T.wait(800)
    T.logged("attached 3D shell oppressor2_shell")

    -- 1. Hold RT=1.0 on ground hover (z=10.9) -> forward thrust while upper left wing stays retracted (positive X)
    local att0 = #T.calls("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32")
    T.fake("ENTITY::GET_ENTITY_SPEED_VECTOR", "v3", 0.0, 25.0, 0.0)
    T.pad_axis("RT", 1.0)
    T.wait(140)
    local vels_ground = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    T.truthy(vels_ground[#vels_ground][2].y > 0.5, "expected RT forward velocity on ground hover")
    local att_ground = T.calls("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32")
    local saw_outward_on_ground = false
    for i = att0 + 1, #att_ground do
        local ac = att_ground[i]
        if ac[1] == 404 and ac[4].x < 0.0 then
            saw_outward_on_ground = true
        end
    end
    T.equal(saw_outward_on_ground, false, "upper wings must remain retracted while hugging ground")

    -- 2. Hold RT=1.0 + LY=-1.0 -> climbs (+Z), then once lifted away from ground (6m AGL) wings extend outward
    T.pad_axis("LY", -1.0)
    T.wait(100)
    local vels_climb = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    T.truthy(vels_climb[#vels_climb][2].z > 1.0, "expected positive climb velocity when holding RT + stick back")

    local att_before_air = #T.calls("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32")
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 0.0, 0.0, 16.0)
    T.wait(220)
    T.pad_axis("RT", 0.0)
    T.pad_axis("LY", 0.0)

    local att_air = T.calls("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32")
    local saw_extended_in_air = false
    for i = att_before_air + 1, #att_air do
        local ac = att_air[i]
        if ac[1] == 404 and ac[4].x < -0.05 then
            saw_extended_in_air = true
            break
        end
    end
    T.truthy(saw_extended_in_air, "expected upper wings to extend outward once lifted away from ground")

    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)

T.test("skyscraper vertical wall-hover, upside-down flight glitch, and anti-knockoff protection", function()
    local BIKE_WALL = 762
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_WALL)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 0.0, 0.0, 15.0)
    T.fake_out_buf("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", 3, "f32", 0.0)
    T.fake("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "i32", 99)
    T.fake("SHAPETEST::GET_SHAPE_TEST_RESULT", "u32", 2)
    T.fake_out_buf("SHAPETEST::GET_SHAPE_TEST_RESULT", 2, "i32", 1)
    T.fake_out_buf("SHAPETEST::GET_SHAPE_TEST_RESULT", 3, "v3", 0.0, 1.3, 15.0)
    T.fake_out_buf("SHAPETEST::GET_SHAPE_TEST_RESULT", 4, "v3", 0.0, -1.0, 0.0)

    T.press("F6")
    T.wait(60)

    local ko_calls = T.calls("PED::SET_PED_CAN_BE_KNOCKED_OFF_VEHICLE", "h,i32")
    T.truthy(#ko_calls >= 1 and ko_calls[#ko_calls][2] == 1, "expected anti-knockoff enabled while mounted")
    local pcf_calls = T.calls("PED::SET_PED_CONFIG_FLAG", "h,i32,b")
    local saw_upside_safe = false
    for _, pc in ipairs(pcf_calls) do
        if pc[2] == 37 and pc[3] == false then
            saw_upside_safe = true
            break
        end
    end
    T.truthy(saw_upside_safe, "expected PCF_CanActivateRagdollWhenVehicleUpsideDown disabled during flight")

    -- 1. Hold W into skyscraper wall -> enters WALL HOVER with vertical nose-up pitch & upward thrust
    T.clear_events()
    T.hold("W")
    T.wait(220)
    local wall_on = false
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil and ev.payload.kind == "wall_hover" and ev.payload.detail == "on" then
            wall_on = true
        end
    end
    T.truthy(wall_on, "expected wall_hover on event when riding up vertical wall")
    local wall_rots = T.calls("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b")
    local wall_vels = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    T.truthy(wall_rots[#wall_rots][2].x > 1.0, "expected steep nose-up pitch along skyscraper wall")
    T.truthy(wall_vels[#wall_vels][2].z > 5.0, "expected upward climb velocity along vertical wall")

    -- 2. Hold W + LSHIFT on wall -> rolls smoothly into INVERTED flight!
    T.clear_events()
    T.hold("LSHIFT")
    T.wait(520)
    T.release("LSHIFT")
    T.release("W")
    local inv_on = false
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil and ev.payload.kind == "inverted_flight" and ev.payload.detail == "on" then
            inv_on = true
        end
    end
    T.truthy(inv_on, "expected inverted_flight on event after sustained W + LSHIFT peel on wall")
    local inv_rots = T.calls("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b")
    T.truthy(math.abs(inv_rots[#inv_rots][2].y) > 2.5, "expected upside-down roll (~pi) in inverted glitch flight")
    local inv_vels = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    T.truthy(inv_vels[#inv_vels][2].y < -1.0, "expected wall peel with W held to fly away from North wall")

    -- 3. Release controls while airborne -> automatically self-rights back to upright flight
    T.clear_events()
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 0.0, 10.0, 30.0)
    T.wait(850)
    local inv_off = false
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil and ev.payload.kind == "inverted_flight" and ev.payload.detail == "off" then
            inv_off = true
        end
    end
    T.truthy(inv_off, "expected releasing controls upside down to automatically self-right")
    local rec_rots = T.calls("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b")
    T.truthy(math.abs(rec_rots[#rec_rots][2].y) < 0.8, "expected automatic roll recovery back upright")

    -- 5. Restore -> anti-knockoff & upside-down ragdoll protection must reset to default
    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
    local ko_after = T.calls("PED::SET_PED_CAN_BE_KNOCKED_OFF_VEHICLE", "h,i32")
    T.equal(ko_after[#ko_after][2], 0, "expected anti-knockoff restored on restore_all")
    local pcf_after = T.calls("PED::SET_PED_CONFIG_FLAG", "h,i32,b")
    local saw_upside_restored = false
    for i = #pcf_calls + 1, #pcf_after do
        if pcf_after[i][2] == 37 and pcf_after[i][3] == true then
            saw_upside_restored = true
            break
        end
    end
    T.truthy(saw_upside_restored, "expected PCF_CanActivateRagdollWhenVehicleUpsideDown restored")
end)

T.test("hovers over water surface via WATER::GET_WATER_HEIGHT and aligns pitch to terrain slopes", function()
    local BIKE_ENV = 763
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_ENV)
    -- Seafloor at z=0.0 while water surface is at z=12.0; bike at z=12.2 needs hover lift toward 12.9
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 0.0, 0.0, 12.2)
    T.fake_out_buf("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", 3, "f32", 0.0)
    T.fake_out_buf("WATER::GET_WATER_HEIGHT", 3, "f32", 12.0)
    T.fake("WATER::GET_WATER_HEIGHT", "b", true)

    T.press("F6")
    T.wait(120)
    local vels_water = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    T.truthy(#vels_water >= 1 and vels_water[#vels_water][2].z > 0.2, "expected upward hover lift over water surface instead of sinking to seafloor")

    -- Disable water and test ramp/slope normal pitch alignment near ground hover (z=10.9 over ground z=10.0)
    T.fake("WATER::GET_WATER_HEIGHT", "b", false)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 0.0, 0.0, 10.9)
    T.fake_out_buf("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", 3, "f32", 10.0)
    T.fake_out_buf("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", 4, "v3", 0.0, -0.35, 0.936)
    T.wait(200)
    local rots_slope = T.calls("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b")
    T.truthy(#rots_slope >= 1 and rots_slope[#rots_slope][2].x > 0.12, "expected bike nose pitch to follow upward terrain slope normal")

    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)

T.test("stick-back without gas gently reverses and flares upper winglets; handbrake locks climb", function()
    local BIKE_REV = 764
    setup_base_world()
    T.fake("STREAMING::IS_MODEL_VALID", "b", true)
    T.fake("STREAMING::HAS_MODEL_LOADED", "b", true)
    T.fake("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 0.0, 0.0, 10.9)
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_REV)
    T.fake("VISE::_CREATE_OBJECT", "i32", 1)

    T.fake_seq("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", { 501, 502, 503, 504, 505, 506 })
    T.fake_seq("ENTITY::GET_ENTITY_MODEL", "u64", {
        tonumber(vise.mm3_64("pulsebike")),
        tonumber(vise.mm3_64("oppressor2_shell")),
        tonumber(vise.mm3_64("oppressor2_wing_l")),
        tonumber(vise.mm3_64("oppressor2_wing_r")),
        tonumber(vise.mm3_64("oppressor2_fins_l")),
        tonumber(vise.mm3_64("oppressor2_fins_r")),
        tonumber(vise.mm3_64("oppressor2_pod_rockets")),
    })

    T.press("F6")
    T.wait(800)
    T.logged("attached 3D shell oppressor2_shell")

    local att0 = #T.calls("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32")
    local vel0 = #T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    T.pad_axis("LY", -1.0)
    T.wait(160)
    T.pad_axis("LY", 0.0)
    local vels_nogas = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    T.truthy(#vels_nogas > vel0)
    T.truthy(vels_nogas[#vels_nogas][2].z <= 0.35, "without RT gas, pulling stick back must not climb")
    T.truthy(vels_nogas[#vels_nogas][2].y < -0.05, "without RT/SPACE, pulling stick back must drift gently backward")
    local att_rev = T.calls("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32")
    local saw_partial_flare = false
    for i = att0 + 1, #att_rev do
        local ac = att_rev[i]
        if ac[1] == 504 and ac[4].x < 0.14 and ac[4].x >= 0.0 then
            saw_partial_flare = true
            break
        end
    end
    T.truthy(saw_partial_flare, "expected stick-back gentle reverse to flare upper winglets partway outward")

    local vel_hb0 = #vels_nogas
    T.hold("SPACE")
    T.pad_axis("LY", -1.0)
    T.wait(80)
    T.release("SPACE")
    T.pad_axis("LY", 0.0)
    local vels_hb = T.calls("ENTITY::SET_ENTITY_VELOCITY", "h,v3")
    T.truthy(#vels_hb > vel_hb0)
    T.truthy(vels_hb[#vels_hb][2].z <= 0.35, "with handbrake held, pulling stick back must not climb")
    T.truthy(math.abs(vels_hb[#vels_hb][2].y) <= 0.05, "with handbrake held, stick back must lock/brake instead of reversing")

    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)

T.test("explosive cannon hits SHAPETEST target at raycast point and half-throttle RT recharges boost", function()
    local BIKE_POLISH = 765
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_POLISH)
    T.press("F6")
    T.wait(60)

    -- 1. Switch to EXPLOSIVE_MG and verify SHAPETEST hit spawns explosion at hit coords (95m) vs no explosion on sky miss
    T.press("Q")
    T.wait(40)
    T.press("Q")
    T.wait(40)

    T.fake("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "i32", 77)
    T.fake("SHAPETEST::GET_SHAPE_TEST_RESULT", "u32", 2)
    T.fake_out_buf("SHAPETEST::GET_SHAPE_TEST_RESULT", 2, "i32", 1)
    T.fake_out_buf("SHAPETEST::GET_SHAPE_TEST_RESULT", 3, "v3", 0.0, 95.0, 12.0)

    T.press("LMB")
    T.wait(60)
    local exp_hit = T.calls("FIRE::ADD_OWNED_EXPLOSION", "h,v3,i32,f32,b,b,f32")
    T.equal(#exp_hit, 1, "expected explosive cannon hit at raycast impact")
    T.equal(exp_hit[1][3], 19) -- EXP_TAG_VEHICLE_BULLET
    T.near(exp_hit[1][2].y, 95.0, 0.1)

    -- Wait past 0.25s cannon cooldown, fake miss (hit=0), shoot open sky -> zero phantom explosion
    T.wait(300)
    T.fake_out_buf("SHAPETEST::GET_SHAPE_TEST_RESULT", 2, "i32", 0)
    T.press("LMB")
    T.wait(60)
    local exp_miss = T.calls("FIRE::ADD_OWNED_EXPLOSION", "h,v3,i32,f32,b,b,f32")
    T.equal(#exp_miss, 1, "aiming explosive cannon into empty sky must not detonate in thin air")

    -- 2. Half-throttle trigger (RT=0.40 < 0.55) allows boost recharge while moving
    T.pad_press("LS")
    T.wait(60)
    T.equal(#T.calls("GRAPHICS::_PLAY_ANIMPOSTFX_STACKHASH", "u32"), 1)
    T.pad_axis("RT", 0.40)
    T.wait(4300)
    T.pad_axis("RT", 0.0)
    T.pad_press("LS")
    T.wait(60)
    T.equal(#T.calls("GRAPHICS::_PLAY_ANIMPOSTFX_STACKHASH", "u32"), 2, "easing RT below 55% must recharge boost for a second pulse")

    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)

T.test("Terrorbyte Workshop: wing colors, EMS supercharger, Lazer PTFX afterburner, and headlights", function()
    local BIKE_WS = 766
    -- Wait for boost capacitor recharge from prior test before T.reset() clears native call logs
    T.wait(3600)
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_WS)
    T.fake("STREAMING::IS_MODEL_VALID", "b", true)
    T.fake("STREAMING::HAS_MODEL_LOADED", "b", true)
    T.fake("STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "b", true)
    T.fake_seq("GRAPHICS::_START_PTFX_LOOPED_ON_ENTITY", "i32", { 11, 12, 13, 14, 15 })
    T.fake("GRAPHICS::DOES_PARTICLE_FX_LOOPED_EXIST", "b", true)
    T.fake("VISE::_CREATE_OBJECT", "i32", 1)
    T.fake("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "b", true)
    T.fake_seq("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", {
        601, 602, 603, 604, 605, 606, 607, 608, 609, 610, 611, 612,
    })
    T.fake_seq("ENTITY::GET_ENTITY_MODEL", "u64", {
        tonumber(vise.mm3_64("pulsebike")),
        tonumber(vise.mm3_64("oppressor2_shell")),
        tonumber(vise.mm3_64("oppressor2_wing_l")),
        tonumber(vise.mm3_64("oppressor2_wing_r")),
        tonumber(vise.mm3_64("oppressor2_fins_l")),
        tonumber(vise.mm3_64("oppressor2_fins_r")),
        tonumber(vise.mm3_64("oppressor2_pod_rockets")),
        tonumber(vise.mm3_64("pulsebike")),
        tonumber(vise.mm3_64("oppressor2_engine_a")),
        tonumber(vise.mm3_64("oppressor2_wing_l")),
        tonumber(vise.mm3_64("oppressor2_wing_r")),
        tonumber(vise.mm3_64("oppressor2_fins_l")),
        tonumber(vise.mm3_64("oppressor2_fins_r")),
    })

    T.press("F6")
    T.wait(900)
    T.logged("attached 3D shell oppressor2_shell")

    -- At 0 km/h idle hover without throttle/boost, subtle jet heat-haze runs cleanly with zero afterburner/nitrous flame
    local ptfx_idle = T.calls("GRAPHICS::_START_PTFX_LOOPED_ON_ENTITY", "u32,h,v3,v3,f32,b,b,b,b,i32")
    local idle_ab_count, idle_haze_count = 0, 0
    for _, pc in ipairs(ptfx_idle) do
        if pc[1] == 0xF9CAF3EA or pc[1] == 0xFBD74AF1 then
            idle_ab_count += 1
        elseif pc[1] == 0x2B726105 then
            idle_haze_count += 1
        end
    end
    T.equal(idle_ab_count, 0, "idle hover at 0 km/h must not emit afterburner or nitrous PTFX")
    T.truthy(idle_haze_count >= 1, "idle hover must emit subtle jet heat-haze PTFX (veh_plane_exhaust_jet)")

    T.clear_events()
    vise.events.emit("oppressor_mk2:cycle_wing_color")
    T.wait(200)
    local wing_action = false
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil and ev.payload.kind == "wing_color_change" and ev.payload.detail == "black" then
            wing_action = true
            break
        end
    end
    T.truthy(wing_action, "expected wing_color_change event")

    T.clear_events()
    vise.events.emit("oppressor_mk2:cycle_engine")
    T.wait(200)
    local eng_action = false
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil and ev.payload.kind == "engine_change" and ev.payload.detail == "1" then
            eng_action = true
            break
        end
    end
    T.truthy(eng_action, "expected EMS upgrade event engine_change=1")

    -- Boost must start Lazer afterburner + nitrous PTFX on rear exhaust nozzles (pointed along -Y via rz=0)
    T.press("E")
    T.wait(80)
    local boost_pfx = T.calls("GRAPHICS::_PLAY_ANIMPOSTFX_STACKHASH", "u32")
    T.equal(#boost_pfx, 1, "expected E to trigger boost in Terrorbyte Workshop test")
    local ptfx_started = T.calls("GRAPHICS::_START_PTFX_LOOPED_ON_ENTITY", "u32,h,v3,v3,f32,b,b,b,b,i32")
    local saw_main_ab, saw_boost_ab, saw_nitrous = false, false, false
    for _, pc in ipairs(ptfx_started) do
        if pc[1] == 0xF9CAF3EA and pc[3].z < 0.0 and math.abs(pc[4].z) < 0.05 then
            saw_main_ab = true
        elseif pc[1] == 0xF9CAF3EA and pc[3].z > 0.15 and math.abs(pc[4].z) < 0.05 then
            saw_boost_ab = true
        elseif pc[1] == 0xFBD74AF1 and pc[3].z > 0.15 and math.abs(pc[4].z) < 0.05 then
            saw_nitrous = true
        end
    end
    T.truthy(saw_main_ab and saw_boost_ab and saw_nitrous, "expected Lazer afterburner & nitrous PTFX on rear nozzles")
    T.truthy(#T.calls("GRAPHICS::SET_PARTICLE_FX_LOOPED_COLOUR", "i32,f32,f32,f32,b") >= 2, "expected PTFX color updates")
    T.truthy(#T.calls("GRAPHICS::SET_PARTICLE_FX_LOOPED_EVOLUTION", "i32,u32,f32,b") >= 2, "expected PTFX throttle evolution updates")
    T.truthy(#T.calls("CAMERA::SHAKE_GAMEPLAY_CAM", "u32,f32") >= 1, "expected boost camera shake kick")

    vise.events.emit("oppressor_mk2:cycle_headlight")
    T.wait(60)
    local lights = T.calls("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32")
    T.truthy(#lights >= 2, "expected colored headlight beams")

    for _ = 1, 75 do vise.events.emit("oppressor_mk2:cycle_wing_color"); T.wait(1) end
    for _ = 1, 4 do vise.events.emit("oppressor_mk2:cycle_engine"); T.wait(10) end
    for _ = 1, 13 do vise.events.emit("oppressor_mk2:cycle_headlight"); T.wait(10) end
    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
    T.truthy(#T.calls("GRAPHICS::STOP_PARTICLE_FX_LOOPED", "i32,b") >= 2, "restore must stop active looped PTFX handles")
    T.truthy(#T.calls("CAMERA::STOP_GAMEPLAY_CAM_SHAKING", "b") >= 1, "restore/stop_boost must stop camera shake cleanly")
end)

T.test("hover downwash dust/water spray and smoke countermeasure screen", function()
    local BIKE_FX = 767
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_FX)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 0.0, 0.0, 11.1)
    T.fake("STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "b", true)
    T.fake_seq("GRAPHICS::_START_PTFX_LOOPED_ON_ENTITY", "i32", { 21, 22, 23, 24 })
    T.fake("GRAPHICS::DOES_PARTICLE_FX_LOOPED_EXIST", "b", true)
    T.press("F6")
    T.wait(180)

    local land_exp = T.calls("FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32")
    T.equal(#land_exp, 0, "silent native PTFX downwash must not emit noisy FIRE::ADD_EXPLOSION calls")

    local ptfx_land = T.calls("GRAPHICS::_START_PTFX_LOOPED_ON_ENTITY", "u32,h,v3,v3,f32,b,b,b,b,i32")
    local saw_dust = false
    for _, pc in ipairs(ptfx_land) do
        if pc[1] == 0xD296C62A and pc[3].z < 0.0 then
            saw_dust = true
            break
        end
    end
    T.truthy(saw_dust, "expected silent native ground dust downwash PTFX (veh_grd_disturb_dust_plane_jet)")

    T.fake("WATER::GET_WATER_HEIGHT", "b", true)
    T.fake_out_buf("WATER::GET_WATER_HEIGHT", 3, "f32", 10.2)
    T.wait(160)
    local water_exp = T.calls("FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32")
    T.equal(#water_exp, 0, "silent water downwash must not emit FIRE::ADD_EXPLOSION calls")
    local ptfx_water = T.calls("GRAPHICS::_START_PTFX_LOOPED_ON_ENTITY", "u32,h,v3,v3,f32,b,b,b,b,i32")
    local saw_spray = false
    for _, pc in ipairs(ptfx_water) do
        if pc[1] == 0x29CD0159 and pc[3].z < 0.0 then
            saw_spray = true
            break
        end
    end
    T.truthy(saw_spray, "expected silent native water spray downwash PTFX (veh_grd_disturb_water_plane_jet)")

    T.pad_hold("LB"); T.wait(40); T.pad_press("RB"); T.wait(40)
    T.pad_axis("RX", -1.0); T.pad_axis("RY", 0.0); T.wait(40); T.pad_release("LB"); T.pad_axis("RX", 0.0)
    T.wait(40)
    T.pad_hold("LB"); T.wait(40); T.pad_press("RB"); T.wait(40)
    T.pad_axis("RX", -1.0); T.pad_axis("RY", 0.0); T.wait(40); T.pad_release("LB"); T.pad_axis("RX", 0.0)
    T.wait(40)

    T.press("G")
    T.wait(260)
    T.logged("deployed SMOKE")
    local ptfx_smoke = T.calls("GRAPHICS::_START_PTFX_LOOPED_ON_ENTITY", "u32,h,v3,v3,f32,b,b,b,b,i32")
    local saw_smoke_ptfx = false
    for _, pc in ipairs(ptfx_smoke) do
        if pc[1] == 0xC839B2AF then
            saw_smoke_ptfx = true
            break
        end
    end
    T.truthy(saw_smoke_ptfx, "expected native ped_parachute_smoke_trail PTFX on SMOKE countermeasure")
    T.truthy(#T.calls("GRAPHICS::SET_PARTICLE_FX_LOOPED_COLOUR", "i32,f32,f32,f32,b") >= 1, "expected smoke PTFX color tinting")

    T.pad_hold("LB"); T.wait(40); T.pad_press("RB"); T.wait(40)
    T.pad_axis("RX", -1.0); T.pad_axis("RY", 0.0); T.wait(40); T.pad_release("LB"); T.pad_axis("RX", 0.0)
    T.wait(40)
    T.pad_hold("LB"); T.wait(40); T.pad_press("RB"); T.wait(40)
    T.pad_axis("RX", -1.0); T.pad_axis("RY", 0.0); T.wait(40); T.pad_release("LB"); T.pad_axis("RX", 0.0)
    T.wait(40)

    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)

T.test("MC Recall teleports parked Oppressor nearby (or spawns if none) and toggles Compact/Full HUD", function()
    local BIKE_RECALL = 788
    setup_base_world()

    -- With no existing bike, MC Recall falls back cleanly to spawning
    T.clear_events()
    vise.events.emit("oppressor_mk2:recall")
    T.wait(60)
    T.truthy(#T.calls("STREAMING::REQUEST_MODEL", "u64") >= 1, "recall with no bike must fall back to begin_spawn")
    vise.events.emit("vise.mods.restore_all")
    T.wait(40)

    -- Convert a bike, dismount at a new position, and verify recall teleports the parked bike
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_RECALL)
    T.press("F6")
    T.wait(80)
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", 0)
    T.wait(120)

    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 100.0, 200.0, 10.0)
    T.fake("ENTITY::GET_ENTITY_HEADING", "f32", 0.0)
    T.clear_events()
    vise.events.emit("oppressor_mk2:recall")
    T.wait(80)

    local recalled = false
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil and ev.payload.kind == "recall" then
            recalled = true
            break
        end
    end
    T.truthy(recalled, "expected recall action event")
    local tp_calls = T.calls("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32")
    local saw_near_player = false
    for _, tc in ipairs(tp_calls) do
        if math.abs(tc[2].x - 100.0) < 1.0 and math.abs(tc[2].y - 204.5) < 1.0 then
            saw_near_player = true
            break
        end
    end
    T.truthy(saw_near_player, "expected MC Recall to teleport Oppressor ~4.5m ahead of player")

    -- Toggle HUD Style COMPACT <-> FULL via event
    T.clear_events()
    vise.events.emit("oppressor_mk2:toggle_hud_style")
    T.wait(60)
    local hud_full = false
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil and ev.payload.kind == "hud_style" and ev.payload.detail == "full" then
            hud_full = true
            break
        end
    end
    T.truthy(hud_full, "expected hud_style=full action event")

    T.clear_events()
    vise.events.emit("oppressor_mk2:toggle_hud_style")
    T.wait(60)
    local hud_compact = false
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil and ev.payload.kind == "hud_style" and ev.payload.detail == "compact" then
            hud_compact = true
            break
        end
    end
    T.truthy(hud_compact, "expected hud_style=compact action event")

    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)

T.test("native PTFX missile & flare trails update offsets and clean up on restore", function()
    local BIKE_PTFX = 799
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_PTFX)
    T.fake("STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "b", true)
    T.fake_seq("GRAPHICS::_START_PTFX_LOOPED_AT_COORD", "i32", { 41, 42, 43, 44 })
    T.fake("GRAPHICS::DOES_PARTICLE_FX_LOOPED_EXIST", "b", true)

    T.press("F6")
    T.wait(60)
    T.press("R")
    T.wait(40)

    -- Deploy flares -> proj_trail_flare coord PTFX
    T.press("G")
    T.wait(120)
    local coord_fx = T.calls("GRAPHICS::_START_PTFX_LOOPED_AT_COORD", "u32,v3,v3,f32,b,b,b,b,i32")
    local saw_flare_trail = false
    for _, pc in ipairs(coord_fx) do
        if pc[1] == 0x49F42BA9 then
            saw_flare_trail = true
            break
        end
    end
    T.truthy(saw_flare_trail, "expected native proj_trail_flare PTFX on falling flares")

    -- Switch to dumbfire missiles and launch -> proj_trail_missile coord PTFX + offset updates
    T.press("Q")
    T.wait(40)
    vise.events.emit("oppressor_mk2:fire")
    T.wait(120)
    local msl_fx = T.calls("GRAPHICS::_START_PTFX_LOOPED_AT_COORD", "u32,v3,v3,f32,b,b,b,b,i32")
    local saw_missile_trail = false
    for _, pc in ipairs(msl_fx) do
        if pc[1] == 0xDD6CD84F then
            saw_missile_trail = true
            break
        end
    end
    T.truthy(saw_missile_trail, "expected native proj_trail_missile PTFX on active missile")
    T.truthy(#T.calls("GRAPHICS::SET_PARTICLE_FX_LOOPED_OFFSETS", "i32,v3,v3") >= 2, "expected offset updates for moving trails")

    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
    T.truthy(#T.calls("GRAPHICS::STOP_PARTICLE_FX_LOOPED", "i32,b") >= 3, "expected flare & missile trail PTFX cleanup on restore")
end)

T.test("rapid paint swaps coalesce intermediate colors, reap late in-flight parts, and retry stubborn deletes", function()
    local BIKE_RAPID = 789
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_RAPID)
    T.fake("STREAMING::IS_MODEL_VALID", "b", true)
    T.fake("STREAMING::HAS_MODEL_LOADED", "b", true)
    T.fake("VISE::_CREATE_OBJECT", "i32", 1)
    T.fake("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "b", true)

    -- 1. Mount initial black Oppressor Mk II shell and all parts (701..706)
    T.fake_seq("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", { 701, 702, 703, 704, 705, 706 })
    T.fake_seq("ENTITY::GET_ENTITY_MODEL", "u64", {
        tonumber(vise.mm3_64("pulsebike")),
        tonumber(vise.mm3_64("oppressor2_shell")),
        tonumber(vise.mm3_64("oppressor2_wing_l")),
        tonumber(vise.mm3_64("oppressor2_wing_r")),
        tonumber(vise.mm3_64("oppressor2_fins_l")),
        tonumber(vise.mm3_64("oppressor2_fins_r")),
        tonumber(vise.mm3_64("oppressor2_pod_rockets")),
    })
    T.press("F6")
    T.wait(800)
    T.logged("attached 3D shell oppressor2_shell")

    -- 2. Cycle to White -> attach shell 707, then leave oppressor2_wing_l_white unmaterialized in "finding"
    T.fake_seq("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", { 707, 0, 0, 0, 0, 0, 0, 0 })
    T.fake_seq("ENTITY::GET_ENTITY_MODEL", "u64", {
        tonumber(vise.mm3_64("pulsebike")),
        tonumber(vise.mm3_64("oppressor2_shell_white")),
    })
    vise.events.emit("oppressor_mk2:cycle_paint")
    T.wait(150)
    T.logged("attached 3D shell oppressor2_shell_white")

    -- 3. Rapidly cycle Red -> Blue -> Gold while white wing_l is still in flight
    T.fake("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", 0)
    local create_before_burst = #T.calls("VISE::_CREATE_OBJECT", "u64,v3,b")
    vise.events.emit("oppressor_mk2:set_paint", "red")
    T.wait(20)
    vise.events.emit("oppressor_mk2:set_paint", "blue")
    T.wait(20)
    vise.events.emit("oppressor_mk2:set_paint", "gold")
    T.wait(20)
    T.equal(#T.calls("VISE::_CREATE_OBJECT", "u64,v3,b"), create_before_burst, "rapid paint burst must coalesce before calling _CREATE_OBJECT")

    -- 4. Late-arriving white wing_l (799) materializes during settle window -> must be reaped, never attached
    local del_before_reap = #T.calls("OBJECT::DELETE_OBJECT", "buf")
    local vis_before_reap = #T.calls("ENTITY::SET_ENTITY_VISIBLE", "h,b")
    local mis_before_reap = #T.calls("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b")
    local def_before_reap = #T.calls("ENTITY::_DELETE_ENTITY_DEFERRED", "h")
    T.fake("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", 799)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", tonumber(vise.mm3_64("oppressor2_wing_l_white")))
    T.wait(100)
    T.fake("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", 0)

    local all_att = T.calls("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32")
    for _, ac in ipairs(all_att) do
        T.truthy(ac[1] ~= 799, "stale late-arriving handle 799 must never be attached")
    end

    T.truthy(#T.calls("OBJECT::DELETE_OBJECT", "buf") > del_before_reap, "expected orphan handle 799 deleted immediately")
    local vis_calls = T.calls("ENTITY::SET_ENTITY_VISIBLE", "h,b")
    local hid_orphan = false
    for i = vis_before_reap + 1, #vis_calls do
        if vis_calls[i][1] == 799 and vis_calls[i][2] == false then
            hid_orphan = true
            break
        end
    end
    T.truthy(hid_orphan, "expected orphan handle 799 hidden immediately before delete")

    local mis_calls = T.calls("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b")
    local claimed_orphan = false
    for i = mis_before_reap + 1, #mis_calls do
        if mis_calls[i][1] == 799 and mis_calls[i][2] == true and mis_calls[i][3] == true then
            claimed_orphan = true
            break
        end
    end
    T.truthy(claimed_orphan, "expected SET_ENTITY_AS_MISSION_ENTITY(true, true) before deleting orphan")

    local def_calls = T.calls("ENTITY::_DELETE_ENTITY_DEFERRED", "h")
    local deferred_orphan = false
    for i = def_before_reap + 1, #def_calls do
        if def_calls[i][1] == 799 then
            deferred_orphan = true
            break
        end
    end
    T.truthy(deferred_orphan, "expected _DELETE_ENTITY_DEFERRED fallback when entity still exists")

    -- 5. After settle window, final Gold shell (708) + parts (709..712) attach and stubborn deletes retry
    T.fake_seq("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", { 708, 709, 710, 711, 712 })
    T.fake_seq("ENTITY::GET_ENTITY_MODEL", "u64", {
        tonumber(vise.mm3_64("pulsebike")),
        tonumber(vise.mm3_64("oppressor2_shell_gold")),
        tonumber(vise.mm3_64("oppressor2_wing_l_gold")),
        tonumber(vise.mm3_64("oppressor2_wing_r_gold")),
        tonumber(vise.mm3_64("oppressor2_fins_l_gold")),
        tonumber(vise.mm3_64("oppressor2_fins_r_gold")),
    })
    T.wait(1000)
    T.logged("attached 3D shell oppressor2_shell_gold")

    local red_hash = tonumber(vise.mm3_64("oppressor2_shell_red"))
    local blue_hash = tonumber(vise.mm3_64("oppressor2_shell_blue"))
    for _, cc in ipairs(T.calls("VISE::_CREATE_OBJECT", "u64,v3,b")) do
        T.truthy(cc[1] ~= red_hash and cc[1] ~= blue_hash, "intermediate red/blue shells must never be spawned")
    end

    local retry_del_entity = T.calls("ENTITY::DELETE_ENTITY", "buf")
    T.truthy(#retry_del_entity >= 1, "expected stubborn delete reaper to retry ENTITY::DELETE_ENTITY when DOES_ENTITY_EXIST stays true")

    vise.events.emit("oppressor_mk2:set_paint", "black")
    T.wait(40)
    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)

T.test("fires native GTA VI Lazer rocket (0x45EAE10D) on dumbfire, SM-69 (0x3DB03763) on MG, and keeps steered homing on lock", function()
    local BIKE_LAZER = 790
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_LAZER)
    T.fake("WEAPON::IS_WEAPON_VALID", "b", true)
    T.fake("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "i32", 88)
    T.fake("SHAPETEST::GET_SHAPE_TEST_RESULT", "u32", 2)
    T.fake_out_buf("SHAPETEST::GET_SHAPE_TEST_RESULT", 2, "i32", 1)
    T.fake_out_buf("SHAPETEST::GET_SHAPE_TEST_RESULT", 3, "v3", 0.0, 140.0, 12.0)

    T.press("F6")
    T.wait(60)

    -- 1. Dumbfire MISSILES -> fires native Lazer rocket (0x45EAE10D) cleared ahead of nose toward LOS hit
    T.press("Q")
    T.wait(40)
    T.press("LMB")
    T.wait(60)

    local shots = T.calls("MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS", "v3,v3,i32,b,u32,h,b,f32,b")
    T.truthy(#shots >= 1, "expected SHOOT_SINGLE_BULLET_BETWEEN_COORDS call for native Lazer rocket")
    local lr = shots[#shots]
    T.equal(lr[5], 0x45EAE10D)
    T.equal(lr[3], 90)
    T.equal(lr[6], PED_HANDLE)
    T.near(lr[8], -1.0, 1e-4)
    T.truthy(lr[1].y >= 3.0, "expected speed-cleared launch origin ahead of bike nose")
    T.near(lr[2].y, 140.0, 0.1)

    -- 2. STANDARD_MG -> uses verified native SM-69 gun hash (0x3DB03763) when valid
    T.press("Q")
    T.wait(40)
    T.press("Q")
    T.wait(40)
    T.press("LMB")
    T.wait(60)

    local mg_shots = T.calls("MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS", "v3,v3,i32,b,u32,h,b,f32,b")
    T.truthy(#mg_shots > #shots, "expected SM-69 bullet shot")
    local sm = mg_shots[#mg_shots]
    T.equal(sm[5], 0x3DB03763)
    T.near(sm[8], -1.0, 1e-4)

    -- 3. HOMING locked onto hostile vehicle -> stays on steered homing sim + casts warm rocket glow + detonates
    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_LAZER)
    T.fake("WEAPON::IS_WEAPON_VALID", "b", true)
    T.press("F6")
    T.wait(60)

    local bullets_before_lock = #T.calls("MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS", "v3,v3,i32,b,u32,h,b,f32,b")
    fire_at_hostile_vehicle()
    T.wait(850)

    local bullets_after_lock = #T.calls("MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS", "v3,v3,i32,b,u32,h,b,f32,b")
    T.equal(bullets_after_lock, bullets_before_lock, "locked homing shot must use steered missile sim instead of unguided Lazer bullet")

    local lights = T.calls("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "u64,u64,i32,i32,i32")
    local saw_rocket_glow = false
    for _, lc in ipairs(lights) do
        if lc[3] == 255 and lc[4] == 165 and lc[5] == 55 then
            saw_rocket_glow = true
            break
        end
    end
    T.truthy(saw_rocket_glow, "expected warm orange rocket motor glow along steered homing trajectory")

    local exps = T.calls("FIRE::ADD_OWNED_EXPLOSION", "h,v3,i32,f32,b,b,f32")
    T.truthy(#exps >= 1, "expected guided missile detonation")
    T.equal(exps[#exps][3], 38)
    T.near(exps[#exps][2].y, 65.0, 0.1)

    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)

T.test("targeted paint selection applies WINGS, BODY, and BOTH independently", function()
    local BIKE_PAINT = 791
    setup_base_world()
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", BIKE_PAINT)
    T.fake("STREAMING::IS_MODEL_VALID", "b", true)
    T.fake("STREAMING::HAS_MODEL_LOADED", "b", true)
    T.fake("VISE::_CREATE_OBJECT", "i32", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "b", true)

    T.fake_seq("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", {
        810, 811, 812, 813, 814, 815,
        821, 822, 823, 824,
        830,
        840, 841, 842, 843, 844,
    })
    T.fake_seq("ENTITY::GET_ENTITY_MODEL", "u64", {
        tonumber(vise.mm3_64("pulsebike")),
        tonumber(vise.mm3_64("oppressor2_shell")),
        tonumber(vise.mm3_64("oppressor2_wing_l")),
        tonumber(vise.mm3_64("oppressor2_wing_r")),
        tonumber(vise.mm3_64("oppressor2_fins_l")),
        tonumber(vise.mm3_64("oppressor2_fins_r")),
        tonumber(vise.mm3_64("oppressor2_pod_rockets")),
        tonumber(vise.mm3_64("oppressor2_wing_l_matte_red")),
        tonumber(vise.mm3_64("oppressor2_wing_r_matte_red")),
        tonumber(vise.mm3_64("oppressor2_fins_l_matte_red")),
        tonumber(vise.mm3_64("oppressor2_fins_r_matte_red")),
        tonumber(vise.mm3_64("oppressor2_shell_gold")),
        tonumber(vise.mm3_64("oppressor2_shell_blue")),
        tonumber(vise.mm3_64("oppressor2_wing_l_blue")),
        tonumber(vise.mm3_64("oppressor2_wing_r_blue")),
        tonumber(vise.mm3_64("oppressor2_fins_l_blue")),
        tonumber(vise.mm3_64("oppressor2_fins_r_blue")),
    })
    T.press("F6")
    T.wait(900)
    T.logged("attached 3D shell oppressor2_shell")

    -- 1. Apply matte_red to WINGS only -> emits wing_color_change and swaps wings without respawning body shell
    T.clear_events()
    local creates_before_wings = #T.calls("VISE::_CREATE_OBJECT", "u64,v3,b")
    vise.events.emit("oppressor_mk2:set_paint", { id = "matte_red", target = "WINGS" })
    T.wait(900)

    local wing_hash = tonumber(vise.mm3_64("oppressor2_wing_l_matte_red"))
    local body_black_hash = tonumber(vise.mm3_64("oppressor2_shell"))
    local saw_wing_matte_red = false
    local created_after_wings = T.calls("VISE::_CREATE_OBJECT", "u64,v3,b")
    for i = creates_before_wings + 1, #created_after_wings do
        local h = created_after_wings[i][1]
        if h == wing_hash then
            saw_wing_matte_red = true
        end
        T.truthy(h ~= body_black_hash, "WINGS target must not respawn body shell")
    end
    T.truthy(saw_wing_matte_red, "expected oppressor2_wing_l_matte_red spawn for WINGS target")

    local saw_wing_ev = false
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil and ev.payload.kind == "wing_color_change" and ev.payload.detail == "matte_red" then
            saw_wing_ev = true
            break
        end
    end
    T.truthy(saw_wing_ev, "expected wing_color_change event for matte_red")

    -- 2. Apply gold to BODY only -> emits paint_change and spawns gold body shell
    T.clear_events()
    local creates_before_body = #created_after_wings
    T.fake_seq("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", { 830 })
    T.fake_seq("ENTITY::GET_ENTITY_MODEL", "u64", {
        tonumber(vise.mm3_64("pulsebike")),
        tonumber(vise.mm3_64("oppressor2_shell_gold")),
    })
    vise.events.emit("oppressor_mk2:set_paint", { id = "gold", target = "BODY" })
    T.wait(450)

    local gold_shell_hash = tonumber(vise.mm3_64("oppressor2_shell_gold"))
    local saw_gold_shell = false
    local created_after_body = T.calls("VISE::_CREATE_OBJECT", "u64,v3,b")
    for i = creates_before_body + 1, #created_after_body do
        if created_after_body[i][1] == gold_shell_hash then
            saw_gold_shell = true
            break
        end
    end
    T.truthy(saw_gold_shell, "expected oppressor2_shell_gold spawn for BODY target")

    local saw_gold_ev = false
    for _, ev in ipairs(T.events("oppressor_mk2:action")) do
        if ev.payload ~= nil and ev.payload.kind == "paint_change" and ev.payload.detail == "gold" then
            saw_gold_ev = true
            break
        end
    end
    T.truthy(saw_gold_ev, "expected paint_change event for gold")

    -- 3. Apply blue to BOTH -> resets wings to match blue and spawns blue shell + blue wing
    T.clear_events()
    local creates_before_both = #created_after_body
    T.fake_seq("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", { 840, 841, 842, 843, 844 })
    T.fake_seq("ENTITY::GET_ENTITY_MODEL", "u64", {
        tonumber(vise.mm3_64("pulsebike")),
        tonumber(vise.mm3_64("oppressor2_shell_blue")),
        tonumber(vise.mm3_64("oppressor2_wing_l_blue")),
        tonumber(vise.mm3_64("oppressor2_wing_r_blue")),
        tonumber(vise.mm3_64("oppressor2_fins_l_blue")),
        tonumber(vise.mm3_64("oppressor2_fins_r_blue")),
    })
    vise.events.emit("oppressor_mk2:set_paint", { id = "blue", target = "BOTH" })
    T.wait(1000)

    local blue_shell_hash = tonumber(vise.mm3_64("oppressor2_shell_blue"))
    local blue_wing_hash = tonumber(vise.mm3_64("oppressor2_wing_l_blue"))
    local saw_blue_shell = false
    local saw_blue_wing = false
    local created_after_both = T.calls("VISE::_CREATE_OBJECT", "u64,v3,b")
    for i = creates_before_both + 1, #created_after_both do
        local h = created_after_both[i][1]
        if h == blue_shell_hash then saw_blue_shell = true end
        if h == blue_wing_hash then saw_blue_wing = true end
    end
    T.truthy(saw_blue_shell, "expected oppressor2_shell_blue spawn for BOTH target")
    T.truthy(saw_blue_wing, "expected oppressor2_wing_l_blue spawn for BOTH target")

    vise.events.emit("oppressor_mk2:set_paint", { id = "black", target = "BOTH" })
    T.wait(40)
    vise.events.emit("vise.mods.restore_all")
    T.wait(60)
end)
