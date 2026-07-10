-- KoMahjong: a grayscale, touch-first Riichi Mahjong game for KOReader.

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local RenderText = require("ui/rendertext")
local RenderImage = require("ui/renderimage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Game = require("game")
local _ = require("gettext")

local Screen = Device.screen

local YAKU_PAGES = {
    { title = "1 HAN", rows = {
        "Riichi - closed tenpai", "Ippatsu - uninterrupted riichi", "Menzen Tsumo - closed self draw",
        "Pinfu - sequences and two-sided wait", "Tanyao - all simples", "Iipeikou - double sequence",
        "Yakuhai - seat / round wind", "Yakuhai - white / green / red dragon",
        "Rinshan Kaihou - kan replacement", "Chankan - rob a kan", "Haitei - final live draw", "Houtei - final discard",
    } },
    { title = "2-6 HAN", rows = {
        "Double Riichi (2)", "Chiitoitsu / Seven Pairs (2)", "Chanta (2 closed / 1 open)",
        "Ittsu / Pure Straight (2 / 1)", "Sanshoku Doujun (2 / 1)", "Toitoi / All Triplets (2)",
        "Sanankou - three concealed triplets (2)", "Sanshoku Doukou - triple triplets (2)",
        "Sankantsu - three kans (2)", "Honroutou - terminals and honors (2)", "Shousangen - little three dragons (2)",
        "Junchan (3 / 2)", "Honitsu / Half Flush (3 / 2)", "Ryanpeikou (3)", "Chinitsu / Full Flush (6 / 5)",
    } },
    { title = "YAKUMAN", rows = {
        "Kokushi Musou - thirteen orphans", "Suuankou - four concealed triplets", "Daisangen - big three dragons",
        "Shousuushii - little four winds", "Daisuushii - big four winds", "Tsuuiisou - all honors",
        "Chinroutou - all terminals", "Ryuuiisou - all green", "Chuuren Poutou - nine gates",
        "Suukantsu - four kans", "Tenhou - dealer's first hand", "Chiihou - non-dealer first draw",
    } },
    { title = "BONUS / SPECIAL", rows = {
        "Nagashi Mangan - special exhaustive draw", "Dora - +1 han; never a yaku alone", "Ura Dora - riichi bonus",
        "Aka Dora - red five bonus", "Kan Dora - extra indicator", "Kazoe Yakuman - 13+ han",
        "Double Yakuman - rule dependent", "Renhou - optional rule",
    } },
}

local function scale(value)
    return math.max(1, Screen:scaleBySize(value))
end

local function in_rect(pos, rect)
    return pos.x >= rect.x and pos.x <= rect.x + rect.w and pos.y >= rect.y and pos.y <= rect.y + rect.h
end

local function paint_outline(bb, x, y, w, h, color, thickness)
    thickness = thickness or 1
    bb:paintRect(x, y, w, thickness, color)
    bb:paintRect(x, y + h - thickness, w, thickness, color)
    bb:paintRect(x, y, thickness, h, color)
    bb:paintRect(x + w - thickness, y, thickness, h, color)
end

local function text_metrics(face, text, width)
    return RenderText:sizeUtf8Text(0, width or Screen:getWidth(), face, tostring(text), true, false)
end

local function draw_text(bb, x, y, face, text, color)
    RenderText:renderUtf8Text(bb, math.floor(x), math.floor(y), face, tostring(text), true, false, color or Blitbuffer.COLOR_BLACK)
end

local function draw_centered(bb, x, y, w, h, face, text, color)
    local m = text_metrics(face, text, w)
    local tx = x + math.floor((w - m.x) / 2)
    local baseline = y + math.floor((h + m.y_top - m.y_bottom) / 2)
    draw_text(bb, tx, baseline, face, text, color)
end

local function tile_rank(t)
    return tonumber(t.kind:sub(2)) or 0
end

local function tile_suit(t)
    local suit = t.kind:sub(1, 1)
    return (suit == "m" or suit == "p" or suit == "s") and suit or "z"
end

local function short_tile(t)
    return t.kind
end

local MANZU_GLYPHS = { [1] = "一", [2] = "二", [3] = "三", [4] = "四", [5] = "五", [6] = "六", [7] = "七", [8] = "八", [9] = "九" }
local HONOR_GLYPHS = { E = "東", S = "南", W = "西", N = "北", WD = "白", GD = "發", RD = "中" }
-- b = blank/white dragon, keeping it distinct from West's w.
local HONOR_INDICATORS = { E = "e", S = "s", W = "w", N = "n", WD = "b", GD = "g", RD = "r" }

local function svg_tile_text(text, x, y, size, weight)
    return string.format('<text x="%d" y="%d" text-anchor="middle" font-family="Noto Sans CJK SC, Noto Sans CJK JP, sans-serif" font-size="%d" font-weight="%s" fill="#171717">%s</text>',
        x, y, size, weight or "bold", text)
end

local function tile_svg(t, hidden)
    local svg = {
        '<svg xmlns="http://www.w3.org/2000/svg" width="160" height="224" viewBox="0 0 160 224">',
        '<rect x="2" y="2" width="156" height="220" rx="7" fill="#e8d4b8" stroke="#78644d" stroke-width="5"/>',
        '<rect x="10" y="10" width="140" height="204" rx="4" fill="none" stroke="#b49a78" stroke-width="2"/>'
    }
    if hidden then
        svg[#svg + 1] = '<rect x="17" y="17" width="126" height="190" rx="3" fill="#615642" stroke="#29251f" stroke-width="4"/>'
        for i = 0, 4 do
            local p = 28 + i * 26
            svg[#svg + 1] = string.format('<path d="M%d 20 V204 M20 %d H140" stroke="#9f8c6d" stroke-width="3" opacity=".65"/>', p, p + 2)
        end
        svg[#svg + 1] = '</svg>'
        return table.concat(svg)
    end

    local suit = tile_suit(t)
    local rank = tile_rank(t)
    local indicator = suit == "z" and (HONOR_INDICATORS[t.kind] or "?") or tostring(rank)
    svg[#svg + 1] = svg_tile_text(indicator, 30, 60, 60, "bold")
    if suit ~= "z" then
        if suit == "m" then
            -- Standard manzu face: Chinese numeral plus the traditional 萬 mark.
            svg[#svg + 1] = svg_tile_text(MANZU_GLYPHS[rank] or tostring(rank), 80, 113, 72, "bold")
            svg[#svg + 1] = svg_tile_text("萬", 80, 180, 30, "bold")
        elseif suit == "p" then
            for i = 1, rank do
                local col = (i - 1) % 3
                local row = math.floor((i - 1) / 3)
                local cx, cy = 48 + col * 32, 72 + row * 35
                svg[#svg + 1] = string.format('<circle cx="%d" cy="%d" r="11" fill="#202020"/><circle cx="%d" cy="%d" r="5" fill="#e8d4b8"/>', cx, cy, cx, cy)
            end
        elseif rank == 1 then
            svg[#svg + 1] = '<path d="M80 51 L61 108 L80 132 L99 108 Z" fill="#303030" stroke="#171717" stroke-width="4"/>'
            svg[#svg + 1] = '<circle cx="80" cy="71" r="7" fill="#e8d4b8"/>'
            svg[#svg + 1] = '<path d="M48 150 Q80 129 112 150 M54 168 Q80 147 106 168" fill="none" stroke="#303030" stroke-width="9" stroke-linecap="round"/>'
        else
            local cols = rank <= 6 and 2 or 3
            local rows = math.ceil(rank / cols)
            for i = 1, rank do
                local col = (i - 1) % cols
                local row = math.floor((i - 1) / cols)
                local cx = 52 + col * (56 / math.max(1, cols - 1))
                local cy = 76 + row * (92 / math.max(1, rows - 1))
                svg[#svg + 1] = string.format('<rect x="%d" y="%d" width="10" height="40" rx="5" fill="#24533b" stroke="#171717" stroke-width="2"/>', cx - 5, cy - 20)
                svg[#svg + 1] = string.format('<rect x="%d" y="%d" width="16" height="4" rx="2" fill="#171717"/>', cx - 8, cy - 3)
            end
        end
    else
        local labels = HONOR_GLYPHS
        if t.kind == "WD" then
            svg[#svg + 1] = '<rect x="34" y="56" width="92" height="112" fill="none" stroke="#171717" stroke-width="7"/>'
            svg[#svg + 1] = '<rect x="44" y="66" width="72" height="92" fill="none" stroke="#78644d" stroke-width="3"/>'
            svg[#svg + 1] = svg_tile_text(labels[t.kind], 80, 139, 78, "bold")
        elseif t.kind == "W" then
            svg[#svg + 1] = svg_tile_text(labels[t.kind], 80, 123, 78, "bold")
            svg[#svg + 1] = '<rect x="47" y="143" width="66" height="5" rx="2" fill="#171717"/>'
        else
            svg[#svg + 1] = svg_tile_text(labels[t.kind] or "?", 80, 125, 82, "bold")
            svg[#svg + 1] = '<rect x="48" y="153" width="64" height="5" rx="2" fill="#171717"/>'
        end
    end
    svg[#svg + 1] = '</svg>'
    return table.concat(svg)
end

local MahjongScreen = InputContainer:extend{}

function MahjongScreen:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.covers_fullscreen = true
    self.guide_open = false
    self.guide_page = 1
    self.riichi_armed = false
    self.pending_ron = nil
    self.pending_call = nil
    self.choosing_chi = false
    self.choosing_kan = false
    self.closed = false
    self.tile_hits, self.action_hits = {}, {}
    self.tile_images = {}
    self.title_face = Font:getFace("cfont", scale(22))
    self.label_face = Font:getFace("smallinfofont", scale(12))
    self.small_face = Font:getFace("smallinfofont", scale(9))
    self.tile_face = Font:getFace("cfont", scale(18))
    self.wind_face = Font:getFace("cfont", scale(17))
    self.tiny_face = Font:getFace("smallinfofont", scale(7))
    self.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } },
    }
    if Device:hasKeys() then self.key_events.Close = { { Device.input.group.Back } } end
end

function MahjongScreen:get_tile_image(t, w, h, hidden)
    local key = (hidden and "BACK" or t.kind) .. ":" .. w .. "x" .. h
    if self.tile_images[key] ~= nil then
        return self.tile_images[key] or nil
    end
    local svg = tile_svg(t, hidden)
    local ok, image = pcall(RenderImage.renderSVGImageDataWithCRengine, RenderImage, svg, #svg, w, h)
    if ok and image then
        -- Some KOReader renderers preserve the SVG's intrinsic size even when
        -- a target size is supplied. Normalize it before blitting so the face
        -- cannot crop or spill beyond its tile border.
        local scaled_ok, scaled = pcall(RenderImage.scaleBlitBuffer, RenderImage, image, w, h)
        if scaled_ok and scaled then image = scaled end
        self.tile_images[key] = image
        return image
    end
    self.tile_images[key] = false
    return nil
end

function MahjongScreen:getSize()
    return self.dimen
end

function MahjongScreen:onClose()
    self.closed = true
    self.plugin:onScreenClosed()
end

function MahjongScreen:onCloseWidget()
    self.closed = true
    self.plugin:onScreenClosed()
end

function MahjongScreen:onCloseKey()
    if self.guide_open then
        self.guide_open = false
        self:refresh()
    else
        self:exit_game()
    end
    return true
end

function MahjongScreen:exit_game()
    if self.closed then return end
    self.closed = true
    UIManager:close(self)
    UIManager:setDirty(nil, "full")
end

function MahjongScreen:refresh()
    UIManager:setDirty(self, "ui")
end

function MahjongScreen:schedule_flow(delay)
    UIManager:scheduleIn(delay or 0.1, function()
        if self.closed then return end
        if self.guide_open then self:schedule_flow(0.15); return end
        self:advance_flow()
    end)
end

function MahjongScreen:advance_flow()
    local game = self.game
    if game.phase ~= "draw" then return end
    local drawn = game:draw_turn()
    if not drawn then self:refresh(); return end
    if game.current == 1 then
        game.message = _("Your draw — choose a tile to discard.")
        self:refresh()
    else
        self:refresh()
        UIManager:scheduleIn(0.45, function()
            if self.closed then return end
            if self.guide_open then self:schedule_flow(0.15); return end
            self:bot_turn()
        end)
    end
end

function MahjongScreen:bot_turn()
    local game = self.game
    if game.phase ~= "bot" or self.guide_open then return end
    local player_index = game.current
    local yaku = game:can_tsumo(player_index)
    if #yaku > 0 then
        game:finish_win(player_index, nil, yaku)
        game.message = game.players[player_index].name .. " wins by TSUMO"
        self:refresh()
        return
    end
    local index, riichi = game:bot_choose_discard(player_index)
    local discarded = game:discard(index, riichi)
    game.message = riichi and (game.players[player_index].name .. " declares RIICHI")
        or (game.players[player_index].name .. " discards " .. short_tile(discarded))
    self:after_discard(discarded, player_index)
end

function MahjongScreen:after_discard(discarded, discarder)
    local game = self.game
    local candidate, yaku = game:ron_candidate(discarded, discarder)
    if candidate then
        if candidate == 1 then
            self.pending_ron = { discarder = discarder, tile = discarded, yaku = yaku }
            game.phase = "ron_prompt"
            game.message = _("Winning tile! RON or pass.")
            self:refresh()
        else
            game:finish_win(candidate, discarder, yaku)
            game.message = game.players[candidate].name .. " wins by RON"
            self:refresh()
        end
        return
    end
    self:offer_calls(discarded, discarder)
end

function MahjongScreen:offer_calls(discarded, discarder)
    local game = self.game
    if discarder == 1 or game.players[1].riichi then
        game:continue_after_discard(discarder)
        self:schedule_flow(0.25)
        self:refresh()
        return
    end
    local choices = {
        discarder = discarder,
        tile = discarded,
        chi = game:chi_options(1, discarded, discarder),
        pon = game:can_pon(1, discarded),
        kan = game:can_open_kan(1, discarded),
    }
    if #choices.chi == 0 and not choices.pon and not choices.kan then
        game:continue_after_discard(discarder)
        self:schedule_flow(0.25)
        self:refresh()
        return
    end
    self.pending_call = choices
    self.choosing_chi = false
    game.phase = "call_prompt"
    game.message = _("Call the discard, or pass.")
    self:refresh()
end

function MahjongScreen:discard_human(index)
    local game = self.game
    local player = game.players[1]
    if game.phase ~= "human_discard" then return end
    if self.riichi_armed then
        local legal, allowed = Game.riichi_discards(player.hand, #player.melds), false
        for _, pos in ipairs(legal) do if pos == index then allowed = true end end
        if not allowed then game.message = _("Choose a highlighted riichi discard."); self:refresh(); return end
    end
    local discarded, err = game:discard(index, self.riichi_armed)
    if not discarded then game.message = err; self:refresh(); return end
    self.riichi_armed = false
    self:after_discard(discarded, 1)
end

function MahjongScreen:call_ron()
    if not self.pending_ron then return end
    local pending = self.pending_ron
    self.pending_ron = nil
    self.game:finish_win(1, pending.discarder, pending.yaku)
    self.game.message = _("You win by RON")
    self:refresh()
end

function MahjongScreen:pass_ron()
    if not self.pending_ron then return end
    local pending = self.pending_ron
    self.pending_ron = nil
    self.game.message = _("Ron passed.")
    self:offer_calls(pending.tile, pending.discarder)
end

function MahjongScreen:claim_call(kind, chi_meld)
    if not self.pending_call then return end
    local pending = self.pending_call
    local meld, err = self.game:claim_discard(1, pending.discarder, pending.tile, kind, chi_meld)
    if not meld then self.game.message = err; self:refresh(); return end
    self.pending_call, self.choosing_chi, self.riichi_armed = nil, false, false
    if kind == "kan" then
        local replacement = self.game:draw_replacement(1)
        if not replacement then self.game:finish_exhaustive_draw(); self:refresh(); return end
        self.game.message = _("KAN - new dora revealed; replacement tile on the right.")
    else
        self.game.message = kind:upper() .. _(" — choose a discard.")
    end
    self:refresh()
end

function MahjongScreen:declare_concealed_kan(selected)
    local meld, err = self.game:declare_concealed_kan(1, selected)
    if not meld then self.game.message = err; self:refresh(); return end
    local replacement = self.game:draw_replacement(1)
    self.choosing_kan = false
    if not replacement then self.game:finish_exhaustive_draw()
    else self.game.message = _("CONCEALED KAN - new dora revealed.") end
    self:refresh()
end

function MahjongScreen:next_round()
    self.pending_ron, self.pending_call = nil, nil
    self.riichi_armed, self.choosing_chi, self.choosing_kan = false, false, false
    if self.game:next_round() then self:schedule_flow(0.1) end
    self:refresh()
end

function MahjongScreen:add_action(bb, x, y, w, h, label, id, payload, accent)
    local fill = accent and Blitbuffer.COLOR_LIGHT_GRAY or Blitbuffer.COLOR_GRAY_D
    bb:paintRect(x + scale(2), y + scale(2), w, h, Blitbuffer.COLOR_GRAY_4)
    bb:paintRect(x, y, w, h, fill)
    paint_outline(bb, x, y, w, h, Blitbuffer.COLOR_BLACK, scale(1))
    paint_outline(bb, x + scale(2), y + scale(2), w - scale(4), h - scale(4), Blitbuffer.COLOR_GRAY, scale(1))
    draw_centered(bb, x, y, w, h, self.label_face, label, Blitbuffer.COLOR_BLACK)
    self.action_hits[#self.action_hits + 1] = { x = x, y = y, w = w, h = h, id = id, payload = payload }
end

function MahjongScreen:draw_panel(bb, x, y, w, h, fill, thick)
    local border = thick and scale(2) or scale(1)
    bb:paintRect(x + scale(2), y + scale(3), w, h, Blitbuffer.COLOR_GRAY_4)
    bb:paintRect(x, y, w, h, fill or Blitbuffer.COLOR_WHITE)
    paint_outline(bb, x, y, w, h, Blitbuffer.COLOR_BLACK, border)
    if w > scale(18) and h > scale(18) then
        paint_outline(bb, x + scale(3), y + scale(3), w - scale(6), h - scale(6), Blitbuffer.COLOR_GRAY_4, scale(1))
    end
end

function MahjongScreen:draw_table_felt(bb, x, y, w, h)
    bb:paintRect(x, y, w, h, Blitbuffer.COLOR_GRAY_D)
    paint_outline(bb, x, y, w, h, Blitbuffer.COLOR_BLACK, scale(1))
    paint_outline(bb, x + scale(5), y + scale(5), w - scale(10), h - scale(10), Blitbuffer.COLOR_GRAY_4, scale(1))
    -- A restrained woven-grid texture remains legible without creating e-ink noise.
    local step = scale(18)
    for px = x + step, x + w - step, step do
        bb:paintRect(px, y + scale(8), scale(1), h - scale(16), Blitbuffer.COLOR_GRAY_4)
    end
    for py = y + step, y + h - step, step do
        bb:paintRect(x + scale(8), py, w - scale(16), scale(1), Blitbuffer.COLOR_GRAY_4)
    end
    local corner = scale(12)
    for _, point in ipairs({ {x + scale(9), y + scale(9)}, {x + w - corner - scale(9), y + scale(9)}, {x + scale(9), y + h - corner - scale(9)}, {x + w - corner - scale(9), y + h - corner - scale(9)} }) do
        bb:paintRect(point[1], point[2], corner, scale(2), Blitbuffer.COLOR_BLACK)
        bb:paintRect(point[1], point[2], scale(2), corner, Blitbuffer.COLOR_BLACK)
    end
end

function MahjongScreen:draw_pip(bb, x, y, size)
    bb:paintRect(x - size, y - size, size * 2 + scale(1), size * 2 + scale(1), Blitbuffer.COLOR_BLACK)
    if size >= scale(3) then
        bb:paintRect(x - size + scale(1), y - size + scale(1), size * 2 - scale(1), size * 2 - scale(1), Blitbuffer.COLOR_WHITE)
        bb:paintRect(x, y, scale(1), scale(1), Blitbuffer.COLOR_BLACK)
    end
end

function MahjongScreen:draw_bamboo_stick(bb, cx, cy, width, height, lean)
    lean = lean or 0
    local body_w = math.max(scale(1), math.floor(width / 13))
    local shift = lean * math.max(scale(1), math.floor(body_w / 2))
    bb:paintRect(cx - body_w - shift, cy - height, body_w * 2 + scale(1), height * 2, Blitbuffer.COLOR_BLACK)
    bb:paintRect(cx - math.max(1, body_w - scale(1)) - shift, cy - height + scale(1),
        math.max(scale(1), body_w * 2 - scale(1)), math.max(scale(1), height * 2 - scale(2)), Blitbuffer.COLOR_GRAY_4)
    bb:paintRect(cx - body_w - scale(1), cy - scale(1), body_w * 2 + scale(2), scale(2), Blitbuffer.COLOR_BLACK)
    bb:paintRect(cx - body_w, cy - scale(1), body_w * 2, scale(1), Blitbuffer.COLOR_WHITE)
end

function MahjongScreen:draw_tile(bb, t, x, y, w, h, hidden, highlight)
    local edge = math.max(scale(1), math.floor(w / 20))
    local border = highlight and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_GRAY_4
    bb:paintRect(x + scale(3), y + scale(4), w, h, Blitbuffer.COLOR_DARK_GRAY)
    bb:paintRect(x + scale(1), y + scale(2), w, h, Blitbuffer.COLOR_GRAY_4)
    bb:paintRect(x, y, w, h, hidden and Blitbuffer.COLOR_DARK_GRAY or Blitbuffer.COLOR_WHITE)
    local inset = math.max(scale(1), edge)
    local image_w = math.max(scale(1), w - inset * 2)
    local image_h = math.max(scale(1), h - inset * 2)
    local image = self:get_tile_image(t, image_w, image_h, hidden)
    if image then
        bb:blitFrom(image, x + inset, y + inset, 0, 0, image_w, image_h)
        paint_outline(bb, x, y, w, h, border, math.max(scale(1), edge))
        if highlight then paint_outline(bb, x, y, w, h, Blitbuffer.COLOR_BLACK, math.max(scale(2), edge)) end
        return
    end
    paint_outline(bb, x, y, w, h, border, edge)
    if not hidden and w > scale(16) then
        bb:paintRect(x + edge, y + edge, w - edge * 2, scale(1), Blitbuffer.COLOR_LIGHT_GRAY)
        bb:paintRect(x + w - edge - scale(1), y + edge, scale(1), h - edge * 2, Blitbuffer.COLOR_GRAY_D)
    end
    if hidden then
        paint_outline(bb, x + scale(4), y + scale(4), w - scale(8), h - scale(8), Blitbuffer.COLOR_GRAY, scale(1))
        bb:paintRect(x + math.floor(w / 2) - scale(1), y + scale(5), scale(2), h - scale(10), Blitbuffer.COLOR_GRAY_4)
        bb:paintRect(x + scale(5), y + math.floor(h / 2) - scale(1), w - scale(10), scale(2), Blitbuffer.COLOR_GRAY_4)
        return
    end
    local suit, rank = tile_suit(t), tile_rank(t)
    local corner = math.min(math.max(scale(9), math.floor(math.min(w, h) * .50)), math.floor(h * .38))
    local corner_face = Font:getFace("smallinfofont", corner)
    local indicator = suit == "z" and (HONOR_INDICATORS[t.kind] or "?") or rank
    draw_text(bb, x + scale(2), y + corner, corner_face, indicator, Blitbuffer.COLOR_BLACK)
    if suit == "m" then
        draw_centered(bb, x, y + h * .08, w, h * .52, self.tile_face, MANZU_GLYPHS[rank] or rank, Blitbuffer.COLOR_BLACK)
        draw_centered(bb, x, y + h * .62, w, h * .23, self.tiny_face, "萬", Blitbuffer.COLOR_BLACK)
    elseif suit == "p" then
        local pips = { [1]={{1,1}}, [2]={{0,0},{2,2}}, [3]={{0,0},{1,1},{2,2}}, [4]={{0,0},{2,0},{0,2},{2,2}}, [5]={{0,0},{2,0},{1,1},{0,2},{2,2}}, [6]={{0,0},{2,0},{0,1},{2,1},{0,2},{2,2}}, [7]={{0,0},{1,0},{2,0},{0,1},{2,1},{0,2},{2,2}}, [8]={{0,0},{2,0},{0,1},{2,1},{0,2},{2,2},{0,3},{2,3}}, [9]={{0,0},{1,0},{2,0},{0,1},{1,1},{2,1},{0,2},{1,2},{2,2}} }
        local rows = rank == 8 and 4 or 3
        local dot = math.max(scale(2), math.floor(w / 12))
        for _, pos in ipairs(pips[rank]) do
            local px = x + (pos[1] + 1) * w / 4
            local py = y + (pos[2] + 1) * h / (rows + 1)
            self:draw_pip(bb, px, py, dot)
        end
    elseif suit == "s" then
        if rank == 1 then
            -- A tiny, distinct one-bamboo bird that remains readable in grayscale.
            local cx, cy, unit = x + math.floor(w / 2), y + math.floor(h / 2), math.max(scale(1), math.floor(w / 12))
            for i = -3, 3 do
                bb:paintRect(cx + i * unit, cy - (4 - math.floor(math.abs(i) / 2)) * unit, unit, (4 - math.floor(math.abs(i) / 2)) * unit, Blitbuffer.COLOR_BLACK)
                bb:paintRect(cx + i * unit, cy - (4 - math.floor(math.abs(i) / 2)) * unit, unit, unit, Blitbuffer.COLOR_WHITE)
            end
            bb:paintRect(cx - unit, cy - unit, unit * 3, unit * 4, Blitbuffer.COLOR_BLACK)
            bb:paintRect(cx + unit, cy - unit * 5, unit, unit * 4, Blitbuffer.COLOR_BLACK)
            bb:paintRect(cx, cy - unit * 6, unit * 2, unit * 2, Blitbuffer.COLOR_BLACK)
            bb:paintRect(cx + unit * 2, cy - unit * 5, unit, unit, Blitbuffer.COLOR_GRAY_4)
        else
            local cols = rank <= 6 and 2 or 3
            local rows = math.ceil(rank / cols)
            local stick_h = math.max(scale(3), math.floor(h / (rows * 3.1)))
            for i = 1, rank do
                local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
                local px = x + (col + 1) * w / (cols + 1)
                local py = y + (row + 1) * h / (rows + 1)
                self:draw_bamboo_stick(bb, px, py, w, stick_h, ((i + row) % 2 == 0) and -1 or 1)
            end
        end
    else
        local labels = HONOR_GLYPHS
        if t.kind == "WD" then
            -- Traditional blank White Dragon: a double frame and no W glyph.
            paint_outline(bb, x + w * .19, y + h * .20, w * .62, h * .50, Blitbuffer.COLOR_BLACK, scale(2))
            paint_outline(bb, x + w * .25, y + h * .27, w * .50, h * .36, Blitbuffer.COLOR_GRAY_4, scale(1))
            draw_centered(bb, x, y + h * .23, w, h * .42, self.tile_face, labels[t.kind], Blitbuffer.COLOR_BLACK)
        elseif t.kind == "W" then
            draw_centered(bb, x, y + h * .04, w, h * .58, self.tile_face, labels[t.kind], Blitbuffer.COLOR_BLACK)
            bb:paintRect(x + w * .20, y + h * .67, w * .60, scale(2), Blitbuffer.COLOR_BLACK)
        else
            draw_centered(bb, x, y + h * .05, w, h * .60, self.tile_face, labels[t.kind] or "?", Blitbuffer.COLOR_BLACK)
            bb:paintRect(x + w * .30, y + h * .72, w * .40, scale(2), Blitbuffer.COLOR_BLACK)
        end
    end
end

function MahjongScreen:draw_river(bb, player, x, y, columns, tw, th)
    local start = math.max(1, #player.discards - 17)
    local visible = #player.discards - start + 1
    if visible > 0 then
        local rows = math.ceil(visible / columns)
        local rw = math.min(columns, visible) * (tw + scale(2)) - scale(2)
        local rh = rows * (th + scale(2)) - scale(2)
        bb:paintRect(x - scale(2), y - scale(2), rw + scale(4), rh + scale(4), Blitbuffer.COLOR_GRAY_4)
        paint_outline(bb, x - scale(2), y - scale(2), rw + scale(4), rh + scale(4), Blitbuffer.COLOR_BLACK, scale(1))
    end
    for i = start, #player.discards do
        local pos = i - start
        local rx = x + (pos % columns) * (tw + scale(2))
        local ry = y + math.floor(pos / columns) * (th + scale(2))
        self:draw_tile(bb, player.discards[i], rx, ry, tw, th, false, false)
    end
end

function MahjongScreen:draw_melds(bb, player, x, y, tw, th)
    local cursor = x
    for _, meld in ipairs(player.melds) do
        for _, t in ipairs(meld.tiles) do
            self:draw_tile(bb, t, cursor, y, tw, th, false, meld.kind == "kan")
            cursor = cursor + tw + scale(1)
        end
        cursor = cursor + scale(5)
    end
end

function MahjongScreen:draw_guide(bb)
    local w, h = self.dimen.w, self.dimen.h
    bb:paintRect(0, 0, w, h, Blitbuffer.COLOR_GRAY_D)
    local margin = scale(12)
    bb:paintRect(margin, margin, w - margin * 2, h - margin * 2, Blitbuffer.COLOR_WHITE)
    paint_outline(bb, margin, margin, w - margin * 2, h - margin * 2, Blitbuffer.COLOR_BLACK, scale(2))
    local page = YAKU_PAGES[self.guide_page]
    draw_text(bb, margin + scale(10), margin + scale(24), self.title_face, _("YAKU GUIDE: ") .. page.title, Blitbuffer.COLOR_BLACK)
    local tab_w = math.floor((w - margin * 2 - scale(12)) / 4)
    for i, item in ipairs(YAKU_PAGES) do
        self:add_action(bb, margin + (i - 1) * (tab_w + scale(4)), margin + scale(34), tab_w, scale(26), item.title, "guide_page", i, i == self.guide_page)
    end
    local y = margin + scale(82)
    for _, row in ipairs(page.rows) do
        draw_text(bb, margin + scale(12), y, self.label_face, row, Blitbuffer.COLOR_BLACK)
        y = y + scale(22)
        if y > h - scale(55) then break end
    end
    draw_text(bb, margin + scale(12), h - margin - scale(22), self.small_face, _("Reference guide. This build scores the common marked hands."), Blitbuffer.COLOR_GRAY_4)
    self:add_action(bb, w - margin - scale(90), h - margin - scale(38), scale(82), scale(28), _("CLOSE"), "guide_close", nil, true)
end

function MahjongScreen:draw_actions(bb, y)
    local game = self.game
    local list = { { label = "YAKU", id = "guide", accent = false } }
    if game.phase == "round_end" then
        list = { { label = game.round >= 7 and _("SCORES") or _("NEXT"), id = "next", accent = true } }
    elseif game.phase == "match_end" then
        list = { { label = _("CLOSE"), id = "close", accent = true } }
    elseif game.phase == "ron_prompt" then
        list[#list + 1] = { label = "PASS", id = "pass_ron" }
        list[#list + 1] = { label = "RON", id = "ron", accent = true }
    elseif game.phase == "call_prompt" then
        if self.choosing_chi then
            list = {}
            for _, meld in ipairs(self.pending_call.chi) do
                list[#list + 1] = { label = meld[1].kind .. "-" .. meld[2].kind .. "-" .. meld[3].kind, id = "chi_pick", payload = meld, accent = true }
            end
            list[#list + 1] = { label = "BACK", id = "chi_back" }
        else
            if #self.pending_call.chi > 0 then list[#list + 1] = { label = "CHI", id = "chi", accent = true } end
            if self.pending_call.pon then list[#list + 1] = { label = "PON", id = "pon", accent = true } end
            if self.pending_call.kan then list[#list + 1] = { label = "KAN", id = "open_kan", accent = true } end
            list[#list + 1] = { label = "PASS", id = "pass_call" }
        end
    elseif game.phase == "human_discard" then
        if self.choosing_kan then
            list = {}
            for _, t in ipairs(game:concealed_kan_options(1)) do list[#list + 1] = { label = t.kind, id = "concealed_kan", payload = t, accent = true } end
            list[#list + 1] = { label = "BACK", id = "kan_back" }
        else
            local yaku = game:can_tsumo(1)
            if #yaku > 0 then list[#list + 1] = { label = "TSUMO", id = "tsumo", accent = true } end
            if #game:concealed_kan_options(1) > 0 then list[#list + 1] = { label = "KAN", id = "kan" , accent = true } end
            local open, player = false, game.players[1]
            for _, meld in ipairs(player.melds) do if meld.open then open = true end end
            if not player.riichi and not open and #Game.riichi_discards(player.hand, #player.melds) > 0 then
                list[#list + 1] = { label = self.riichi_armed and "CANCEL" or "RIICHI", id = "riichi", accent = self.riichi_armed }
            end
        end
    end
    -- Keep a manual exit target available during every playable phase.
    if game.phase ~= "match_end" then
        list[#list + 1] = { label = _("EXIT"), id = "exit", accent = false }
    end
    local gap, count = scale(4), #list
    local available = self.dimen.w - scale(16) - gap * (count - 1)
    local bw = math.max(scale(44), math.floor(available / math.max(1, count)))
    local total = bw * count + gap * (count - 1)
    if total > self.dimen.w - scale(8) then
        bw = math.floor((self.dimen.w - scale(8) - gap * (count - 1)) / math.max(1, count))
        total = bw * count + gap * (count - 1)
    end
    local x = math.floor((self.dimen.w - total) / 2)
    for _, item in ipairs(list) do
        self:add_action(bb, x, y, bw, scale(30), item.label, item.id, item.payload, item.accent)
        x = x + bw + gap
    end
end

function MahjongScreen:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local w, h = self.dimen.w, self.dimen.h
    self.tile_hits, self.action_hits = {}, {}
    bb:paintRect(x, y, w, h, Blitbuffer.COLOR_WHITE)
    if self.guide_open then self:draw_guide(bb); return end

    local margin, header_h = scale(8), scale(36)
    local table_y, table_h = header_h + margin, h - header_h - margin * 2
    self:draw_panel(bb, margin, scale(4), w - margin * 2, header_h, Blitbuffer.COLOR_WHITE, true)
    draw_text(bb, margin + scale(8), scale(27), self.title_face, "KOMAHJONG", Blitbuffer.COLOR_BLACK)
    local game = self.game
    -- A bounded wall card keeps the remaining-tile count readable on narrow
    -- Kindle screens instead of letting a long header string clip.
    local wall_w = math.min(scale(104), math.floor(w * .28))
    local wall_x = w - margin - wall_w
    self:draw_panel(bb, wall_x, scale(8), wall_w, scale(25), Blitbuffer.COLOR_WHITE, false)
    draw_centered(bb, wall_x + scale(2), scale(9), wall_w - scale(4), scale(22), self.small_face,
        string.format("WALL %02d", #game.wall), Blitbuffer.COLOR_BLACK)
    self:draw_table_felt(bb, margin, table_y, w - margin * 2, table_h)

    -- Score strip. Seat winds use large plaques instead of tiny prefixes.
    for i, player in ipairs(game.players) do
        local col_w = math.floor((w - margin * 2) / 4)
        local sx = margin + (i - 1) * col_w
        local active = i == game.current
        self:draw_panel(bb, sx, table_y + scale(3), col_w - scale(3), scale(35),
            active and Blitbuffer.COLOR_GRAY_4 or Blitbuffer.COLOR_WHITE, false)
        local tint = active and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK
        local wind_w = math.min(scale(31), math.floor(col_w * .27))
        paint_outline(bb, sx + scale(3), table_y + scale(7), wind_w, scale(27), tint, scale(1))
        draw_centered(bb, sx + scale(3), table_y + scale(7), wind_w, scale(27), self.wind_face, player.wind, tint)
        local info_x, info_w = sx + wind_w + scale(7), col_w - wind_w - scale(12)
        draw_centered(bb, info_x, table_y + scale(5), info_w, scale(13), self.small_face, player.name, tint)
        draw_centered(bb, info_x, table_y + scale(17), info_w, scale(10), self.small_face,
            string.format("%d", player.score), tint)
        if game.exhaustive then
            local ready = game.exhaustive.tenpai[i]
            local delta = game.exhaustive.deltas[i]
            local status = (ready and "TENPAI " or "NOTEN ") .. string.format("%+d", delta)
            draw_centered(bb, info_x, table_y + scale(27), info_w, scale(8), self.tiny_face, status, tint)
        end
    end

    local hand_tw = math.max(scale(28), math.floor((w - margin * 2 - scale(26)) / 14))
    local hand_th = math.floor(hand_tw * 1.42)
    local mini_tw, mini_th = math.max(scale(14), math.floor(hand_tw * .52)), math.max(scale(21), math.floor(hand_th * .52))
    local hand_y = h - margin - hand_th
    local action_y = hand_y - scale(38)
    local river_y = table_y + scale(70)

    -- Opponent backs and rivers.
    local top = game.players[3]
    for i = 1, #top.hand do self:draw_tile(bb, nil, w / 2 - #top.hand * mini_tw / 2 + (i - 1) * mini_tw, table_y + scale(40), mini_tw, mini_th, true) end
    local left, right = game.players[4], game.players[2]
    for i = 1, #left.hand do self:draw_tile(bb, nil, margin + scale(2), river_y + (i - 1) * (mini_th - scale(2)), mini_th, mini_tw, true) end
    for i = 1, #right.hand do self:draw_tile(bb, nil, w - margin - mini_th - scale(2), river_y + (i - 1) * (mini_th - scale(2)), mini_th, mini_tw, true) end
    self:draw_river(bb, top, w / 2 - mini_tw * 3, table_y + mini_th + scale(46), 6, mini_tw, mini_th)
    self:draw_river(bb, left, margin + mini_th + scale(8), river_y + scale(32), 3, mini_tw, mini_th)
    self:draw_river(bb, right, w - margin - mini_th - mini_tw * 3 - scale(8), river_y + scale(32), 3, mini_tw, mini_th)
    self:draw_river(bb, game.players[1], w / 2 - mini_tw * 3, action_y - mini_th * 3 - scale(8), 6, mini_tw, mini_th)

    -- Center dashboard: round, actual dora face, stick pot, and turn message.
    local cx, cy, cw, ch = math.floor(w * .35), math.floor(h * .41), math.floor(w * .30), scale(90)
    self:draw_panel(bb, cx, cy, cw, ch, Blitbuffer.COLOR_WHITE, true)
    draw_centered(bb, cx + scale(6), cy + scale(4), cw - scale(12), scale(15), self.label_face,
        game.round_wind .. " " .. ((game.round % 4) + 1), Blitbuffer.COLOR_BLACK)
    local dora_w, dora_h = mini_tw + scale(2), mini_th + scale(3)
    local dora_x = cx + scale(9)
    local indicators = game.dora_indicators or { game.dora_indicator }
    for i, indicator in ipairs(indicators) do
        self:draw_tile(bb, indicator, dora_x + (i - 1) * (dora_w + scale(2)), cy + scale(24), dora_w, dora_h, false, false)
    end
    local dora_row_w = #indicators * (dora_w + scale(2))
    local info_x = math.min(cx + cw - scale(58), dora_x + dora_row_w + scale(5))
    draw_text(bb, info_x, cy + scale(38), self.small_face, "DORA x" .. #indicators, Blitbuffer.COLOR_BLACK)
    draw_text(bb, info_x, cy + scale(52), self.tiny_face, "POT " .. game.riichi_pot, Blitbuffer.COLOR_GRAY_4)
    draw_centered(bb, cx + scale(5), cy + ch - scale(20), cw - scale(10), scale(14), self.small_face, game.message, Blitbuffer.COLOR_GRAY_4)

    -- Player hand. The current draw is deliberately separated at the right.
    local player = game.players[1]
    local draw_gap = (game.current == 1 and game.drawn_tile and player.hand[#player.hand] == game.drawn_tile) and scale(8) or 0
    local hand_w = #player.hand * (hand_tw + scale(2)) - scale(2) + draw_gap
    local meld_w = 0
    for _, meld in ipairs(player.melds) do meld_w = meld_w + #meld.tiles * (mini_tw + scale(1)) + scale(5) end
    local hand_x = math.max(margin, math.floor((w - hand_w - meld_w) / 2))
    local legal_riichi = {}
    if self.riichi_armed then for _, pos in ipairs(Game.riichi_discards(player.hand, #player.melds)) do legal_riichi[pos] = true end end
    for index, t in ipairs(player.hand) do
        local tx = hand_x + (index - 1) * (hand_tw + scale(2))
        if draw_gap > 0 and t == game.drawn_tile then tx = tx + draw_gap end
        self:draw_tile(bb, t, tx, hand_y, hand_tw, hand_th, false, legal_riichi[index] or (player.riichi and t == game.drawn_tile))
        if game.phase == "human_discard" then self.tile_hits[#self.tile_hits + 1] = { x = tx, y = hand_y, w = hand_tw, h = hand_th, index = index } end
    end
    self:draw_melds(bb, player, hand_x + hand_w + scale(4), hand_y + scale(12), mini_tw, mini_th)
    self:draw_actions(bb, action_y)
end

function MahjongScreen:onTap(_, ges)
    if not (ges and ges.pos) then return false end
    local pos = ges.pos
    for i = #self.action_hits, 1, -1 do
        local hit = self.action_hits[i]
        if in_rect(pos, hit) then self:handle_action(hit.id, hit.payload); return true end
    end
    if not self.guide_open then
        for _, hit in ipairs(self.tile_hits) do
            if in_rect(pos, hit) then self:discard_human(hit.index); return true end
        end
    end
    return true
end

function MahjongScreen:handle_action(id, payload)
    local game = self.game
    if id == "guide" then self.guide_open = true
    elseif id == "guide_close" then self.guide_open = false
    elseif id == "guide_page" then self.guide_page = payload
    elseif id == "close" or id == "exit" then self:exit_game(); return
    elseif id == "next" then self:next_round(); return
    elseif id == "ron" then self:call_ron(); return
    elseif id == "pass_ron" then self:pass_ron(); return
    elseif id == "pass_call" then
        local discarder = self.pending_call.discarder
        self.pending_call = nil
        game:continue_after_discard(discarder)
        self:schedule_flow(0.25)
    elseif id == "chi" then
        if #self.pending_call.chi == 1 then self:claim_call("chi", self.pending_call.chi[1]) else self.choosing_chi = true end
    elseif id == "chi_pick" then self:claim_call("chi", payload)
    elseif id == "chi_back" then self.choosing_chi = false
    elseif id == "pon" then self:claim_call("pon")
    elseif id == "open_kan" then self:claim_call("kan")
    elseif id == "tsumo" then
        local yaku = game:can_tsumo(1)
        if #yaku > 0 then game:finish_win(1, nil, yaku); game.message = _("You win by TSUMO") end
    elseif id == "riichi" then self.riichi_armed = not self.riichi_armed
    elseif id == "kan" then self.choosing_kan = true
    elseif id == "concealed_kan" then self:declare_concealed_kan(payload); return
    elseif id == "kan_back" then self.choosing_kan = false
    end
    self:refresh()
end

local KoMahjong = WidgetContainer:extend{
    name = "KoMahjong",
    is_doc_only = false,
}

function KoMahjong:init()
    self.ui.menu:registerToMainMenu(self)
end

function KoMahjong:addToMainMenu(menu_items)
    menu_items.komahjong = {
        text = _("KoMahjong"),
        sorting_hint = "tools",
        callback = function() self:show_game() end,
    }
end

function KoMahjong:show_game()
    if self.screen then return end
    self.screen = MahjongScreen:new{ plugin = self, game = Game.new() }
    UIManager:show(self.screen)
    self.screen:schedule_flow(0.1)
end

function KoMahjong:onScreenClosed()
    self.screen = nil
end

return KoMahjong
