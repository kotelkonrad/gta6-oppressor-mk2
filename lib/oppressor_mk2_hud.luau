--!strict
-- Oppressor Mk II 2D HUD, Lazer Weapon Wheel & Reticle Renderer (`lib/oppressor_mk2_hud.luau`)
-- Pure `vise.ui.*` canvas code only: zero native calls.

local Sim = require("oppressor_mk2_sim")

local Hud = {}

export type ProjectedCmFx = {
    kind: Sim.CountermeasureMode,
    nx: number,
    ny: number,
    size: number,
    alpha: number,
    seed: number,
}

export type View = {
    show_hud: boolean,
    hud_style: Sim.HudStyle,
    use_mph: boolean,
    riding_oppressor: boolean,
    speed_mps: number,
    altitude_agl: number,
    boost_charge: number,
    boost_active: boolean,
    flight_active: boolean,
    drive_mode: string,
    weapon_mode: Sim.WeaponMode,
    missiles_ammo: number,
    max_missiles: number,
    infinite_missiles: boolean,
    cm_mode: Sim.CountermeasureMode,
    cm_ammo: number,
    cm_cooldown_s: number,
    chaff_active_s: number,
    lock_state: Sim.LockState,
    lock_progress: number,
    lock_screen_valid: boolean,
    lock_screen_nx: number,
    lock_screen_ny: number,
    crosshair_valid: boolean,
    crosshair_nx: number,
    crosshair_ny: number,
    status_text: string,
    wheel_open: boolean,
    wheel_alpha: number,
    wheel_tab: Sim.WheelTab,
    wheel_slots: { Sim.WheelSlot },
    wheel_hover_idx: number,
    wheel_equipped_id: string,
    wheel_tab_prompt: string,
    toast_alpha: number,
    toast_label: string,
    toast_sub: string,
    toast_icon: string,
    cm_fx_points: { ProjectedCmFx },
}

-- Lazy-loaded fonts for HUD overlay (read/created on render thread only)
local wheel_fonts_attempted = false
local font_wheel_title: number? = nil
local font_wheel_sub: number? = nil
local font_wheel_tab: number? = nil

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

local function render_cm_fx(vw: number, vh: number, sc: number, points: { ProjectedCmFx })
    for _, pt in ipairs(points) do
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
end

local function render_lazer_wheel(vw: number, vh: number, sc: number, v: View)
    if v.wheel_alpha <= 0.01 then
        return
    end
    local wa = v.wheel_alpha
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

    local tab_w = 104.0 * sc
    local tab_h = 28.0 * sc
    local header_y = cy - ring_r - card_h * 0.5 - 56.0 * sc
    local badge_w = 34.0 * sc
    local badge_h = 20.0 * sc
    local badge_x = cx - badge_w * 0.5
    local badge_y = header_y - badge_h - 6.0 * sc
    vise.ui.draw_rect(badge_x, badge_y, badge_w, badge_h, 0.94, 0.95, 0.98, 0.96 * wa, 4.0 * sc)
    local bw, bh = vise.ui.measure_text(v.wheel_tab_prompt, font_wheel_tab)
    if bw <= 0 then
        bw, bh = #v.wheel_tab_prompt * 8.0 * sc, 15.0 * sc
    end
    vise.ui.draw_text(
        math.floor(cx - bw * 0.5 + 0.5),
        math.floor(badge_y + (badge_h - bh) * 0.5 + 0.5),
        v.wheel_tab_prompt,
        0.08,
        0.09,
        0.12,
        wa,
        font_wheel_tab
    )

    local is_wpn_tab = v.wheel_tab == "WEAPONS"
    local tab_x0 = cx - tab_w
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

    local center_title = if is_wpn_tab then Sim.weapon_display_name(v.weapon_mode) else "SELECT ITEM"
    local center_sub = ""
    for idx, slot in ipairs(v.wheel_slots) do
        local sx = cx + slot.dx * ring_r - card_w * 0.5
        local sy = cy + slot.dy * ring_r - card_h * 0.5
        local hovered = idx == v.wheel_hover_idx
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

        if is_wpn_tab and slot.id == v.wheel_equipped_id and not hovered then
            local bar_w = card_w * 0.28
            vise.ui.draw_rect(sx + (card_w - bar_w) * 0.5, sy + card_h - 4.0 * sc, bar_w, 2.5 * sc, 1.0, 1.0, 1.0, 0.85 * wa, 1.0)
        end
    end

    draw_centered_outlined_text(cx, cy - 16.0 * sc, center_title, 0.96, 0.97, 0.99, wa, font_wheel_title, 13.0 * sc)
    if #center_sub > 0 then
        draw_centered_outlined_text(cx, cy + 19.0 * sc, center_sub, 0.80, 0.86, 0.94, 0.90 * wa, font_wheel_sub, 9.0 * sc)
    end
end

local function render_quick_toast(vw: number, vh: number, sc: number, v: View)
    if v.wheel_open or v.toast_alpha <= 0.01 or #v.toast_label == 0 then
        return
    end
    local ta = v.toast_alpha
    local tw = 248.0 * sc
    local th = 62.0 * sc
    local tx = vw * 0.5 - tw * 0.5
    local ty = vh * 0.065
    vise.ui.draw_rect(tx, ty, tw, th, 0.10, 0.12, 0.17, 0.82 * ta, 4.0 * sc)
    vise.ui.draw_rect_outline(tx, ty, tw, th, 0.92, 0.95, 1.0, 0.78 * ta, 4.0 * sc, 1.5 * sc)
    if #v.toast_icon > 0 then
        vise.ui.draw_image(v.toast_icon, tx + 8.0 * sc, ty + 6.0 * sc, 88.0 * sc, 50.0 * sc, 1.0, 1.0, 1.0, ta)
    end
    vise.ui.draw_text(tx + 102.0 * sc, ty + 11.0 * sc, v.toast_label, 0.96, 0.97, 0.99, ta, font_wheel_sub)
    if #v.toast_sub > 0 then
        vise.ui.draw_text(tx + 102.0 * sc, ty + 34.0 * sc, v.toast_sub, 0.72, 0.86, 0.98, 0.92 * ta, font_wheel_tab)
    end
end

local function render_chaff_banner(vw: number, vh: number, sc: number, v: View)
    if v.wheel_open or v.chaff_active_s <= 0.0 then
        return
    end
    local jw = 246.0 * sc
    local jh = 28.0 * sc
    local jx = vw * 0.5 - jw * 0.5
    local jy = vh * 0.145
    vise.ui.draw_rect(jx, jy, jw, jh, 0.06, 0.12, 0.20, 0.82, 4.0 * sc)
    vise.ui.draw_rect_outline(jx, jy, jw, jh, 0.35, 0.86, 1.0, 0.85, 4.0 * sc, 1.5 * sc)
    local frac = Sim.clamp(v.chaff_active_s / 6.0, 0.0, 1.0)
    vise.ui.draw_rect(jx + 4.0 * sc, jy + jh - 5.0 * sc, (jw - 8.0 * sc) * frac, 3.0 * sc, 0.35, 0.88, 1.0, 0.95, 1.0)
    draw_centered_outlined_text(vw * 0.5, jy + 4.0 * sc, string.format("CHAFF JAMMER ACTIVE  %.1fs", v.chaff_active_s), 0.72, 0.95, 1.0, 0.98, font_wheel_tab, 7.5 * sc)
end

local function render_reticles(vw: number, vh: number, v: View)
    if v.weapon_mode ~= "HOMING" and v.weapon_mode ~= "UNARMED" and v.crosshair_valid then
        local cx = v.crosshair_nx * vw
        local cy = v.crosshair_ny * vh
        if v.weapon_mode == "MISSILES" then
            local s = 15
            local leg = 7
            local th = 2
            vise.ui.draw_rect(cx - s, cy - s, leg, th, 1.0, 1.0, 1.0, 0.92, 0.0)
            vise.ui.draw_rect(cx - s, cy - s, th, leg, 1.0, 1.0, 1.0, 0.92, 0.0)
            vise.ui.draw_rect(cx + s - leg, cy - s, leg, th, 1.0, 1.0, 1.0, 0.92, 0.0)
            vise.ui.draw_rect(cx + s - th, cy - s, th, leg, 1.0, 1.0, 1.0, 0.92, 0.0)
            vise.ui.draw_rect(cx - s, cy + s - th, leg, th, 1.0, 1.0, 1.0, 0.92, 0.0)
            vise.ui.draw_rect(cx - s, cy + s - leg, th, leg, 1.0, 1.0, 1.0, 0.92, 0.0)
            vise.ui.draw_rect(cx + s - leg, cy + s - th, leg, th, 1.0, 1.0, 1.0, 0.92, 0.0)
            vise.ui.draw_rect(cx + s - th, cy + s - leg, th, leg, 1.0, 1.0, 1.0, 0.92, 0.0)
            vise.ui.draw_rect(cx - 1.5, cy - 1.5, 3, 3, 1.0, 1.0, 1.0, 0.65, 1.5)
        else
            local cr = if v.weapon_mode == "EXPLOSIVE_MG" then 1.0 else 0.90
            local cg = if v.weapon_mode == "EXPLOSIVE_MG" then 0.74 else 0.96
            local cb = if v.weapon_mode == "EXPLOSIVE_MG" then 0.18 else 1.0
            local gap = 6
            local tick = 10
            local th = 2
            vise.ui.draw_rect(cx - 2, cy - 2, 4, 4, cr, cg, cb, 0.95, 2.0)
            vise.ui.draw_rect(cx - gap - tick, cy - th * 0.5, tick, th, cr, cg, cb, 0.92, 1.0)
            vise.ui.draw_rect(cx + gap, cy - th * 0.5, tick, th, cr, cg, cb, 0.92, 1.0)
            vise.ui.draw_rect(cx - th * 0.5, cy - gap - tick, th, tick, cr, cg, cb, 0.92, 1.0)
            vise.ui.draw_rect(cx - th * 0.5, cy + gap, th, tick, cr, cg, cb, 0.92, 1.0)
            vise.ui.draw_rect_outline(cx - 18, cy - 18, 36, 36, cr, cg, cb, 0.45, 4.0, 1.5)
            vise.ui.draw_text(cx - 34, cy + 22, if v.weapon_mode == "EXPLOSIVE_MG" then "EXPLOSIVE MG" else "STANDARD MG", cr, cg, cb, 0.92)
        end
    end

    if v.lock_screen_valid and (v.lock_state == "ACQUIRING" or v.lock_state == "LOCKED") then
        local cx = v.lock_screen_nx * vw
        local cy = v.lock_screen_ny * vh
        local box = if v.lock_state == "LOCKED" then 34 else 44
        local r = 1.0
        local g = if v.lock_state == "LOCKED" then 0.20 else 0.72
        local b = if v.lock_state == "LOCKED" then 0.20 else 0.16
        vise.ui.draw_rect_outline(cx - box * 0.5, cy - box * 0.5, box, box, r, g, b, 0.95, 2.0, 2.0)
        local label = if v.lock_state == "LOCKED"
            then "LOCKED"
            else string.format("LOCK %d%%", math.floor(v.lock_progress * 100 + 0.5))
        vise.ui.draw_text(cx - 24, cy + box * 0.5 + 4, label, r, g, b, 0.95)
    end
end

local function render_compact_hud_panel(vw: number, vh: number, sc: number, v: View)
    local pill_w = 248.0 * sc
    local pill_h = 64.0 * sc
    local px = vw - pill_w - 28.0 * sc
    local py = vh - pill_h - 28.0 * sc

    -- Sleek translucent GTA VI-style glass pill with thin accent rail
    vise.ui.draw_rect(px, py, pill_w, pill_h, 0.04, 0.05, 0.08, 0.78, 8.0 * sc)
    vise.ui.draw_rect_outline(px, py, pill_w, pill_h, 0.34, 0.84, 0.98, 0.42, 8.0 * sc, 1.0 * sc)
    local mode_r = if v.boost_active then 1.0 elseif v.flight_active then 0.24 else 0.72
    local mode_g = if v.boost_active then 0.56 elseif v.flight_active then 0.90 else 0.76
    local mode_b = if v.boost_active then 0.16 elseif v.flight_active then 1.00 else 0.84
    vise.ui.draw_rect(px, py + 6.0 * sc, 3.0 * sc, pill_h - 12.0 * sc, mode_r, mode_g, mode_b, 0.95, 1.5 * sc)

    -- Row 1: Crisp speed readout + compact mode badge
    local spd_disp = if v.use_mph then v.speed_mps * 2.236936 else v.speed_mps * 3.6
    local spd_unit = if v.use_mph then "MPH" else "KM/H"
    vise.ui.draw_text(
        math.floor(px + 11.0 * sc + 0.5),
        math.floor(py + 6.0 * sc + 0.5),
        string.format("%.0f %s", spd_disp, spd_unit),
        0.96,
        0.98,
        1.0,
        0.98,
        font_wheel_sub
    )

    local badge_text = if v.boost_active then "BOOST" else v.drive_mode
    local bw, _ = vise.ui.measure_text(badge_text, font_wheel_tab)
    if bw <= 0 then
        bw = #badge_text * 7.5 * sc
    end
    local pill_bw = bw + 14.0 * sc
    local pill_bx = px + pill_w - pill_bw - 10.0 * sc
    local pill_by = py + 6.0 * sc
    vise.ui.draw_rect(pill_bx, pill_by, pill_bw, 18.0 * sc, mode_r * 0.22, mode_g * 0.22, mode_b * 0.24, 0.88, 4.0 * sc)
    vise.ui.draw_rect_outline(pill_bx, pill_by, pill_bw, 18.0 * sc, mode_r, mode_g, mode_b, 0.65, 4.0 * sc, 1.0 * sc)
    vise.ui.draw_text(
        math.floor(pill_bx + 7.0 * sc + 0.5),
        math.floor(pill_by + 2.0 * sc + 0.5),
        badge_text,
        mode_r,
        mode_g,
        mode_b,
        0.98,
        font_wheel_tab
    )

    -- Row 2: Slim boost progress bar
    local bar_x = px + 11.0 * sc
    local bar_y = py + 31.0 * sc
    local bar_w = pill_w - 22.0 * sc
    local bar_h = 4.5 * sc
    vise.ui.draw_rect(bar_x, bar_y, bar_w, bar_h, 0.16, 0.19, 0.25, 0.88, 2.0 * sc)
    local charge = Sim.clamp(v.boost_charge, 0.0, 1.0)
    local fill_w = bar_w * charge
    if fill_w > 1.0 then
        local br = if v.boost_active then 1.0 elseif charge >= 0.99 then 0.24 else 0.96
        local bg = if v.boost_active then 0.44 elseif charge >= 0.99 then 0.90 else 0.76
        local bb = if v.boost_active then 0.14 elseif charge >= 0.99 then 0.98 else 0.20
        vise.ui.draw_rect(bar_x, bar_y, fill_w, bar_h, br, bg, bb, 0.96, 2.0 * sc)
    end

    -- Row 3: Weapon + ammo badge & countermeasure badge
    local w_short = if v.weapon_mode == "HOMING"
        then "HOMING"
        elseif v.weapon_mode == "MISSILES" then "MISSILES"
        elseif v.weapon_mode == "EXPLOSIVE_MG" then "CANNON"
        elseif v.weapon_mode == "STANDARD_MG" then "MG"
        else "SAFE"
    local ammo_short = if v.weapon_mode == "UNARMED"
        then "OFF"
        elseif v.weapon_mode == "EXPLOSIVE_MG" or v.weapon_mode == "STANDARD_MG" or v.infinite_missiles then "INF"
        else string.format("%d/%d", v.missiles_ammo, v.max_missiles)
    local wr = if v.lock_state == "LOCKED" or v.lock_state == "ACQUIRING" then 1.0 else 0.88
    local wg = if v.lock_state == "LOCKED" then 0.24 elseif v.lock_state == "ACQUIRING" then 0.72 else 0.94
    local wb = if v.lock_state == "LOCKED" or v.lock_state == "ACQUIRING" then 0.18 else 1.0
    vise.ui.draw_text(
        math.floor(px + 11.0 * sc + 0.5),
        math.floor(py + 41.0 * sc + 0.5),
        string.format("%s %s", w_short, ammo_short),
        wr,
        wg,
        wb,
        0.96,
        font_wheel_tab
    )

    local cm_text = if v.cm_mode == "NONE"
        then "CM OFF"
        elseif v.chaff_active_s > 0.0 then string.format("JAM %.1fs", v.chaff_active_s)
        elseif v.cm_mode == "FLARES" then string.format("FLARES %d", v.cm_ammo)
        elseif v.cm_mode == "CHAFF" then string.format("CHAFF %d", v.cm_ammo)
        else string.format("SMOKE %d", v.cm_ammo)
    local cm_r = if v.chaff_active_s > 0.0 then 0.42 else 0.72
    local cm_g = if v.chaff_active_s > 0.0 then 0.94 else 0.95
    local cm_b = if v.chaff_active_s > 0.0 then 1.00 else 0.78
    local cmw, _ = vise.ui.measure_text(cm_text, font_wheel_tab)
    if cmw <= 0 then
        cmw = #cm_text * 7.2 * sc
    end
    vise.ui.draw_text(
        math.floor(px + pill_w - cmw - 11.0 * sc + 0.5),
        math.floor(py + 41.0 * sc + 0.5),
        cm_text,
        cm_r,
        cm_g,
        cm_b,
        0.96,
        font_wheel_tab
    )
end

local function render_full_hud_panel(vw: number, vh: number, v: View)
    local panel_w = 308
    local panel_h = 138
    local px = vw - panel_w - 28
    local py = vh - panel_h - 32

    vise.ui.draw_rect(px, py, panel_w, panel_h, 0.05, 0.06, 0.10, 0.84, 8.0)
    vise.ui.draw_rect_outline(px, py, panel_w, panel_h, 0.18, 0.82, 0.98, 0.65, 8.0, 1.5)
    vise.ui.draw_rect(px, py, 4, panel_h, 0.18, 0.82, 0.98, 0.95, 2.0)

    local mode_r = if v.flight_active then 0.22 else 0.72
    local mode_g = if v.flight_active then 0.92 else 0.76
    local mode_b = if v.flight_active then 0.98 else 0.82
    vise.ui.draw_text(px + 12, py + 8, "OPPRESSOR MK II  [" .. v.drive_mode .. "]", mode_r, mode_g, mode_b, 1.0)

    local spd_disp = if v.use_mph then v.speed_mps * 2.236936 else v.speed_mps * 3.6
    local spd_unit = if v.use_mph then "MPH" else "KM/H"
    vise.ui.draw_text(
        px + 12,
        py + 30,
        string.format("SPD %.0f %s   ALT %.1f m", spd_disp, spd_unit, v.altitude_agl),
        0.94,
        0.96,
        1.0,
        1.0
    )

    vise.ui.draw_text(px + 12, py + 52, if v.boost_active then "BOOST [FIRING]" else "BOOST", 0.98, 0.76, 0.24, 1.0)
    local bar_x = px + 112
    local bar_y = py + 55
    local bar_w = 148
    local bar_h = 10
    vise.ui.draw_rect(bar_x, bar_y, bar_w, bar_h, 0.16, 0.18, 0.24, 0.95, 3.0)
    local fill_w = bar_w * Sim.clamp(v.boost_charge, 0.0, 1.0)
    if fill_w > 1.0 then
        local br = if v.boost_active then 1.0 else 0.96
        local bg = if v.boost_active then 0.42 else 0.76
        local bb = if v.boost_active then 0.12 else 0.20
        vise.ui.draw_rect(bar_x, bar_y, fill_w, bar_h, br, bg, bb, 0.98, 3.0)
    end

    local ammo_str = if v.weapon_mode == "UNARMED"
        then "OFF"
        elseif v.weapon_mode == "EXPLOSIVE_MG" or v.weapon_mode == "STANDARD_MG" then "INF"
        elseif v.infinite_missiles then "INF"
        else string.format("%d/%d", v.missiles_ammo, v.max_missiles)
    local aim_tag = if v.weapon_mode == "UNARMED"
        then "SAFE"
        elseif v.weapon_mode == "HOMING" then ("AUTO-LOCK: " .. v.lock_state)
        else "CROSSHAIR"
    vise.ui.draw_text(
        px + 12,
        py + 74,
        string.format("WPN: %s (%s) [%s]", v.weapon_mode, ammo_str, aim_tag),
        0.88,
        0.94,
        1.0,
        1.0
    )

    local cm_status = if v.chaff_active_s > 0.0
        then string.format("JAM %.1fs", v.chaff_active_s)
        elseif v.cm_cooldown_s > 0.0 then string.format("CD %.1fs", v.cm_cooldown_s)
        else "READY"
    vise.ui.draw_text(
        px + 12,
        py + 96,
        string.format("CM: %s %d/20 (%s)", v.cm_mode, v.cm_ammo, cm_status),
        0.72,
        0.96,
        0.76,
        1.0
    )
    vise.ui.draw_text(px + 12, py + 116, v.status_text, 0.65, 0.74, 0.85, 0.95)
end

function Hud.render(v: View)
    local vw, vh = vise.ui.viewport_size()
    if vw <= 0 or vh <= 0 then
        vw, vh = 1920, 1080
    end
    local sc = Sim.clamp(vh / 1080.0, 0.65, 1.8)

    render_cm_fx(vw, vh, sc, v.cm_fx_points)
    if not v.riding_oppressor then
        return
    end

    ensure_wheel_fonts()
    render_lazer_wheel(vw, vh, sc, v)
    render_quick_toast(vw, vh, sc, v)

    if not v.show_hud then
        return
    end

    render_chaff_banner(vw, vh, sc, v)
    render_reticles(vw, vh, v)
    if v.hud_style == "full" then
        render_full_hud_panel(vw, vh, v)
    else
        render_compact_hud_panel(vw, vh, sc, v)
    end
end

return Hud
