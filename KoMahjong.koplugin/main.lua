-- KoMahjong: a grayscale, touch-first Riichi Mahjong game for KOReader.

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local RenderText = require("ui/rendertext")
-- Older KOReader releases may not ship ui/renderimage. Load it lazily so the
-- plugin can still start cleanly and use the vector fallback when absent.
local RenderImage
local render_image_checked = false
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Game = require("game")
local DataStorage = require("datastorage")
local _ = require("gettext")

local Screen = Device.screen
local SAVE_PATH = DataStorage:getSettingsDir() .. "/komahjong_save.lua"
local SAVE_BACKUP_PATH = SAVE_PATH .. ".bak"
local SAVE_VERSION = 2

local function serialize_value(value)
    local value_type = type(value)
    if value == nil then return "nil" end
    if value_type == "string" then return string.format("%q", value) end
    if value_type == "number" or value_type == "boolean" then return tostring(value) end
    if value_type ~= "table" then return "nil" end
    local parts = { "{" }
    for key, item in pairs(value) do
        parts[#parts + 1] = "[" .. serialize_value(key) .. "]=" .. serialize_value(item) .. ","
    end
    parts[#parts + 1] = "}"
    return table.concat(parts)
end

local YAKU_PAGES = {
    { title = "1 HAN", rows = {
        { name = "Riichi", han = "1 HAN", desc = "Closed hand; declare tenpai and pay 1,000 points." },
        { name = "Ippatsu", han = "1 HAN", desc = "Win within one uninterrupted turn after riichi." },
        { name = "Menzen Tsumo", han = "1 HAN", desc = "Closed hand wins by self-draw." },
        { name = "Pinfu", han = "1 HAN", desc = "Four sequences, a non-value pair, and an open wait." },
        { name = "Tanyao", han = "1 HAN", desc = "All simples: no terminals or honor tiles." },
        { name = "Iipeikou", han = "1 HAN", desc = "Two identical sequences in a closed hand." },
        { name = "Yakuhai: Dragons", han = "1 HAN each", desc = "Triplet or kan of white, green, or red dragons." },
        { name = "Yakuhai: Seat Wind", han = "1 HAN", desc = "Triplet or kan matching the player's seat wind." },
        { name = "Yakuhai: Round Wind", han = "1 HAN", desc = "Triplet or kan matching the current round wind." },
        { name = "Haitei Raoyue", han = "1 HAN", desc = "Self-draw on the final live-wall tile." },
        { name = "Houtei Raoyui", han = "1 HAN", desc = "Win on the final discard of the live wall." },
        { name = "Rinshan Kaihou", han = "1 HAN", desc = "Win by self-draw from a kan replacement tile." },
        { name = "Chankan", han = "1 HAN", desc = "Win by robbing another player's added or open kan." },
    } },
    { title = "2 HAN", rows = {
        { name = "Double Riichi", han = "2 HAN", desc = "Riichi declared on the first uninterrupted discard." },
        { name = "Chiitoitsu", han = "2 HAN", desc = "Seven different pairs; closed hand only." },
        { name = "Chanta", han = "2 / 1 HAN", desc = "Every group and the pair contains a terminal or honor; closed/open." },
        { name = "Toitoi", han = "2 HAN", desc = "Four triplets or kans and one pair; no sequences." },
        { name = "Sanankou", han = "2 HAN", desc = "Three concealed triplets or kans." },
        { name = "Sanshoku Doukou", han = "2 HAN", desc = "Triplets of the same number in all three suits." },
        { name = "Sankantsu", han = "2 HAN", desc = "Three kans, open or closed." },
        { name = "Honroutou", han = "2 HAN", desc = "Only terminals and honors; combines with Toitoi or Chiitoitsu." },
        { name = "Shousangen", han = "2 HAN", desc = "Two dragon triplets and a pair of the third dragon." },
    } },
    { title = "3-6 HAN", rows = {
        { name = "Ittsu / Pure Straight", han = "2 / 1 HAN", desc = "123, 456, and 789 in one suit; closed/open." },
        { name = "Sanshoku Doujun", han = "2 / 1 HAN", desc = "The same sequence in all three suits; closed/open." },
        { name = "Junchan", han = "3 / 2 HAN", desc = "Every group and pair contains a terminal; no honors; closed/open." },
        { name = "Honitsu / Half Flush", han = "3 / 2 HAN", desc = "One suit plus honors; closed/open." },
        { name = "Ryanpeikou", han = "3 HAN", desc = "Two separate identical-sequence pairs; closed only." },
        { name = "Chinitsu / Full Flush", han = "6 / 5 HAN", desc = "Tiles from one suit only; closed/open." },
        { name = "Kazoe Yakuman", han = "13+ HAN", desc = "Thirteen or more counted han; rule-dependent limit." },
    } },
    { title = "YAKUMAN", rows = {
        { name = "Kokushi Musou", han = "YAKUMAN", desc = "All thirteen terminals and honors, with one duplicate." },
        { name = "Suuankou", han = "YAKUMAN", desc = "Four concealed triplets or kans; closed hand." },
        { name = "Daisangen", han = "YAKUMAN", desc = "Triplets or kans of all three dragons." },
        { name = "Shousuushii", han = "YAKUMAN", desc = "Three wind triplets and a pair of the fourth wind." },
        { name = "Daisuushii", han = "DOUBLE YAKUMAN", desc = "Triplets or kans of all four winds." },
        { name = "Tsuuiisou", han = "YAKUMAN", desc = "A hand made entirely of honor tiles." },
        { name = "Chinroutou", han = "YAKUMAN", desc = "A hand made entirely of terminal tiles." },
        { name = "Ryuuiisou", han = "YAKUMAN", desc = "Only green tiles: 2, 3, 4, 6, 8 sou and green dragon." },
        { name = "Chuuren Poutou", han = "YAKUMAN", desc = "1112345678999 plus one tile in the same suit; closed." },
        { name = "Suukantsu", han = "YAKUMAN", desc = "Four kans and a pair." },
        { name = "Tenhou", han = "YAKUMAN", desc = "Dealer wins on the initial fourteen tiles." },
        { name = "Chiihou", han = "YAKUMAN", desc = "Non-dealer wins on the first self-draw." },
        { name = "Renhou", han = "OPTIONAL", desc = "House rule: non-dealer wins before taking a turn." },
    } },
    { title = "DOUBLE YAKUMAN", tab = "DOUBLE", rows = {
        { name = "Daisuushii / Big Four Winds", han = "DOUBLE YAKUMAN", desc = "Four wind triplets or kans. Some rules count this as one yakuman." },
        { name = "Suuankou Tanki", han = "DOUBLE YAKUMAN", desc = "Four concealed triplets with the pair wait: the winning tile completes the pair." },
        { name = "Kokushi 13-Sided Wait", han = "DOUBLE YAKUMAN", desc = "Thirteen terminals and honors, waiting on all thirteen unique kinds." },
        { name = "Junsei Chuuren Poutou", han = "DOUBLE YAKUMAN", desc = "Pure nine gates: 1112345678999 plus one tile, waiting on all nine ranks." },
        { name = "Rule Variation", han = "OPTIONAL", desc = "Double-yakuman treatment varies; check the selected table rules before scoring." },
    } },
    { title = "RULES", rows = {
        { name = "East / South Game", han = "MATCH", desc = "East games use four hands; South games use eight hands and continue through South 4." },
        { name = "Ren / Honba", han = "+300 / +100", desc = "Each continuation adds 300 to ron or 100 from each tsumo payer; a non-dealer win resets it." },
        { name = "Kyotaku", han = "1,000 EACH", desc = "Riichi sticks stay on the table until a winner claims them; the winner takes the whole pool." },
        { name = "Furiten", han = "RULE", desc = "A player cannot ron on a tile already discarded by that player; passing ron also creates temporary furiten." },
        { name = "Kuikae", han = "RULE", desc = "After calling chi or pon, the player cannot immediately discard a tile that recreates the same forbidden shape." },
        { name = "Multiple Ron", han = "RULE", desc = "More than one player may win on the same discard; table rules decide atamahane or multiple payments." },
        { name = "Abortive Draws", han = "ROUND", desc = "Includes Kyuushu Kyuuhai, four identical first wind discards, four riichi, and four kans by different players." },
        { name = "Exhaustive Draw", han = "ROUND", desc = "When the live wall ends, tenpai players receive the standard 3,000-point noten pool." },
        { name = "Chombo", han = "PENALTY", desc = "A serious illegal action or false win penalty; amount and round continuation are rule-set dependent." },
        { name = "Pao", han = "PENALTY", desc = "Responsibility payment: the player who enabled a limit hand may pay all or part of the loss." },
        { name = "Sanma", han = "VARIANT", desc = "Three-player mahjong removes most 2-8 man tiles and uses a shortened seat and wall rotation." },
    } },
    { title = "BONUS / RULES", rows = {
        { name = "Dora", han = "+1 HAN EACH", desc = "Each tile matching a revealed dora successor; not a yaku alone." },
        { name = "Ura Dora", han = "+1 HAN EACH", desc = "Hidden indicators revealed only after a riichi win." },
        { name = "Aka Dora", han = "+1 HAN EACH", desc = "One red five in each suit is worth one bonus han." },
        { name = "Kan Dora", han = "+1 HAN EACH", desc = "Additional dora indicators revealed after each kan." },
        { name = "Nagashi Mangan", han = "MANGAN", desc = "Exhaustive draw special: all discards are terminals or honors and none are called." },
        { name = "Double Yakuman", han = "RULE-DEPENDENT", desc = "Common examples: Daisuushii, Suuankou tanki, Kokushi 13-sided, and Junsei Chuuren." },
        { name = "Open-Hand Reminder", han = "RULE", desc = "Riichi, Iipeikou, Ryanpeikou, Menzen Tsumo, and Chuuren require a closed hand." },
        { name = "Minimum Win", han = "RULE", desc = "A winning hand normally needs at least one yaku; dora cannot replace a yaku." },
        { name = "Fu", han = "SCORING", desc = "Base points from waits, pairs, triplets, kans, and win method; rounded to tens." },
        { name = "Han + Fu", han = "SCORING", desc = "Combined with dealer status and tsumo/ron to determine payment limits." },
        { name = "Ren / Honba", han = "+300 / +100", desc = "A continuation counter: each ron gains 300 points and each tsumo payment gains 100 per ren." },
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

local function wait_label(kind)
    local suit = kind:sub(1, 1)
    if suit == "m" or suit == "p" or suit == "s" then
        return kind:sub(2) .. suit
    end
    return ({ WD = "B", GD = "G", RD = "R" })[kind] or kind
end

local MANZU_GLYPHS = { [1] = "一", [2] = "二", [3] = "三", [4] = "四", [5] = "五", [6] = "六", [7] = "七", [8] = "八", [9] = "九" }
local HONOR_GLYPHS = { E = "東", S = "南", W = "西", N = "北", WD = "白", GD = "發", RD = "中" }
local WIND_GLYPHS = { E = "東", S = "南", W = "西", N = "北" }
-- b = blank/white dragon, keeping it distinct from West's w.
local HONOR_INDICATORS = { E = "e", S = "s", W = "w", N = "n", WD = "b", GD = "g", RD = "r" }

local function svg_tile_text(text, x, y, size, weight)
    return string.format('<text x="%d" y="%d" text-anchor="middle" font-family="Noto Sans CJK SC, Noto Sans CJK JP, sans-serif" font-size="%d" font-weight="%s" fill="#171717">%s</text>',
        x, y, size, weight or "bold", text)
end

local function tile_svg(t, hidden, orientation)
    local rotated = orientation == "cw" or orientation == "ccw"
    local svg = {
        string.format('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">',
            rotated and 224 or 160, rotated and 160 or 224, rotated and 224 or 160, rotated and 160 or 224)
    }
    if orientation == "cw" then
        svg[#svg + 1] = '<g transform="matrix(0 1 -1 0 224 0)">'
    elseif orientation == "ccw" then
        svg[#svg + 1] = '<g transform="matrix(0 -1 1 0 0 160)">'
    end
    svg[#svg + 1] = '<rect x="2" y="2" width="156" height="220" rx="7" fill="#e8d4b8" stroke="#78644d" stroke-width="5"/>'
    svg[#svg + 1] = '<rect x="10" y="10" width="140" height="204" rx="4" fill="none" stroke="#b49a78" stroke-width="2"/>'
    if hidden then
        svg[#svg + 1] = '<rect x="17" y="17" width="126" height="190" rx="3" fill="#615642" stroke="#29251f" stroke-width="4"/>'
        for i = 0, 4 do
            local p = 28 + i * 26
            svg[#svg + 1] = string.format('<path d="M%d 20 V204 M20 %d H140" stroke="#9f8c6d" stroke-width="3" opacity=".65"/>', p, p + 2)
        end
        if rotated then svg[#svg + 1] = '</g>' end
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
    if rotated then svg[#svg + 1] = '</g>' end
    svg[#svg + 1] = '</svg>'
    return table.concat(svg)
end

local MahjongScreen = InputContainer:extend{}

function MahjongScreen:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.covers_fullscreen = true
    self.guide_open = false
    self.guide_page = 1
    self.history_open = false
    self.history_page = 1
    self.history_detail = nil
    self.history_event_page = 1
    self.settings_open = false
    self.riichi_armed = false
    self.pending_ron = nil
    self.pending_call = nil
    self.choosing_chi = false
    self.choosing_kan = false
    self.closed = false
    self.exiting = false
    self.suspended = false
    self.resume_pending = false
    self.save_scheduled = false
    self.screen_saver_seen = Device.screen_saver_mode == true
    self.score_popup = false
    self.selected_discard = nil
    self.feedback_text = nil
    self.feedback_until = 0
    self.setup_open = self.setup_open or false
    self.bot_difficulties = self.bot_difficulties or { "normal", "normal", "normal" }
    self.rule_options = self.rule_options or {
        aka_dora = true,
        kuitan = false,
        kiriage_mangan = false,
        match_length = "south",
        player_count = 4,
    }
    self.accessibility_options = self.accessibility_options or {
        large_text = false,
        high_contrast = false,
        slow_bots = false,
        large_tiles = false,
        reduced_flicker = false,
    }
    self.tile_hits, self.action_hits = {}, {}
    self.tile_images = {}
    self:apply_accessibility()
    self.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } },
    }
    if Device:hasKeys() then self.key_events.Close = { { Device.input.group.Back } } end
    UIManager:scheduleIn(0.5, function() self:watch_screen_saver() end)
end

function MahjongScreen:apply_accessibility()
    local bump = self.accessibility_options.large_text and 2 or 0
    self.title_face = Font:getFace("cfont", scale(14 + bump))
    self.label_face = Font:getFace("smallinfofont", scale(12 + bump))
    self.small_face = Font:getFace("smallinfofont", scale(9 + bump))
    self.tile_face = Font:getFace("cfont", scale(18 + bump))
    self.wind_face = Font:getFace("cfont", scale(17 + bump))
    self.tiny_face = Font:getFace("smallinfofont", scale(7 + (bump > 0 and 1 or 0)))
end

function MahjongScreen:bot_delay(seconds)
    return self.accessibility_options.slow_bots and seconds * 1.8 or seconds
end

function MahjongScreen:show_feedback(text, duration)
    duration = duration or 1.0
    self.feedback_text = text
    self.feedback_until = os.clock() + duration
    self:refresh()
    UIManager:scheduleIn(duration, function()
        if not self.closed and not self.exiting and self.feedback_until <= os.clock() then
            self.feedback_text = nil
            self:refresh()
        end
    end)
end

function MahjongScreen:get_tile_image(t, w, h, hidden, orientation)
    if not render_image_checked then
        render_image_checked = true
        pcall(function() RenderImage = require("ui/renderimage") end)
    end
    if not RenderImage then return nil end
    local key = (hidden and "BACK" or t.kind) .. ":" .. w .. "x" .. h .. ":" .. (orientation or "normal")
    if self.tile_images[key] ~= nil then
        return self.tile_images[key] or nil
    end
    local svg = tile_svg(t, hidden, orientation)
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
    -- KOReader can close/recycle widgets while entering the screensaver.  Do
    -- not discard the live game object unless the player explicitly pressed
    -- EXIT; the matching onResume hook puts the same screen back on top.
    if self.exiting then
        self.closed = true
        self.plugin:onScreenClosed()
    else
        self.suspended = true
        self.closed = true
    end
end

function MahjongScreen:onCloseWidget()
    if self.exiting then
        self.closed = true
        self.plugin:onScreenClosed()
    else
        self.suspended = true
        self.closed = true
    end
end

function MahjongScreen:onSuspend()
    if self.exiting then return end
    self:save_game()
    self.suspended = true
    self.closed = true
    self.resume_pending = false
end

function MahjongScreen:onResume()
    if not self.suspended or self.exiting then return end
    self.suspended = false
    self.closed = false
    if self.resume_pending then return end
    self.resume_pending = true
    -- KOReader may place its homescreen above fullscreen widgets while the
    -- screensaver is closing.  Re-register this widget on the next UI tick so
    -- the game is restored to the top without mutating the stack mid-event.
    UIManager:nextTick(function()
        if self.exiting or self.closed or self.suspended then return end
        self.resume_pending = false
        UIManager:show(self)
        UIManager:setDirty(nil, "full")
        self:refresh()
        if not self.setup_open and (self.game.phase == "draw" or self.game.phase == "bot") then
            self:schedule_flow(0.1)
        end
        UIManager:scheduleIn(0.25, function()
            if not self.closed and not self.suspended then UIManager:setDirty(nil, "full") end
        end)
    end)
end

function MahjongScreen:watch_screen_saver()
    if self.exiting then return end
    local sleeping = Device.screen_saver_mode == true
    if sleeping then
        self.screen_saver_seen = true
    elseif self.screen_saver_seen then
        -- Kindle's powerd path closes the screensaver without broadcasting a
        -- Resume event to fullscreen widgets.  Re-enter the normal resume
        -- path when the device flag falls back to false.
        self.screen_saver_seen = false
        self.suspended = true
        self.closed = true
        self:onResume()
    end
    UIManager:scheduleIn(0.5, function() self:watch_screen_saver() end)
end

function MahjongScreen:onCloseKey()
    if self.settings_open then
        self.settings_open = false
        self:refresh()
    elseif self.history_open then
        if self.history_detail then self.history_detail = nil else self.history_open = false end
        self:refresh()
    elseif self.guide_open then
        self.guide_open = false
        self:refresh()
    else
        self:exit_game()
    end
    return true
end

function MahjongScreen:exit_game()
    if self.closed then return end
    self:save_game()
    self.exiting = true
    self.closed = true
    self.plugin:onScreenClosed()
    UIManager:close(self)
    UIManager:setDirty(nil, "full")
end

function MahjongScreen:save_game()
    if not self.game or self.setup_open or self.game.phase == "match_end" then return false end
    local data = self.game:save_data()
    data._save_version = SAVE_VERSION
    data._saved_at = os.time()
    -- Accessibility belongs to the active screen, but must travel with the
    -- game so a sleep/crash restore keeps the same readable presentation.
    data.accessibility = self.accessibility_options
    local temp_path = SAVE_PATH .. ".tmp"
    local file = io.open(temp_path, "w")
    if not file then return false end
    file:write("return ", serialize_value(data), "\n")
    file:close()
    -- Keep one known-good generation.  A sleep or power loss during rename can
    -- now fall back to the previous save instead of losing the whole match.
    pcall(os.remove, SAVE_BACKUP_PATH)
    pcall(os.rename, SAVE_PATH, SAVE_BACKUP_PATH)
    local renamed_call, renamed = pcall(os.rename, temp_path, SAVE_PATH)
    if not renamed_call or not renamed then
        pcall(os.remove, SAVE_PATH)
        pcall(os.rename, SAVE_BACKUP_PATH, SAVE_PATH)
        return false
    end
    return true
end

function MahjongScreen:start_new_game()
    self.pending_ron, self.pending_call = nil, nil
    self.score_popup = false
    self.settings_open = false
    self.game = nil
    self.setup_open = true
    self.riichi_armed, self.choosing_chi, self.choosing_kan, self.selected_discard = false, false, false, nil
    pcall(os.remove, SAVE_PATH)
    self:refresh()
end

function MahjongScreen:queue_save()
    if self.save_scheduled or self.exiting then return end
    self.save_scheduled = true
    UIManager:scheduleIn(0.2, function()
        self.save_scheduled = false
        if not self.exiting then self:save_game() end
    end)
end

function MahjongScreen:refresh()
    self:queue_save()
    UIManager:setDirty(self, self.accessibility_options.reduced_flicker and "partial" or "ui")
end

function MahjongScreen:schedule_flow(delay)
    UIManager:scheduleIn(delay or 0.1, function()
        if self.closed or self.suspended then return end
        if self.guide_open then self:schedule_flow(0.15); return end
        self:advance_flow()
    end)
end

function MahjongScreen:auto_riichi_discard()
    local game = self.game
    if not game or game.phase ~= "human_discard" or game.current ~= 1 then return end
    local player = game.players[1]
    if not player or not player.riichi then return end
    local yaku = game:can_tsumo(1)
    if #yaku > 0 then
        game:finish_win(1, nil, yaku)
        game.message = _("You win by TSUMO")
        self.score_popup = true
        self:refresh()
        return
    end
    local drawn_index
    for index, tile in ipairs(player.hand) do
        if tile == game.drawn_tile then drawn_index = index; break end
    end
    if not drawn_index then
        game.message = _("Riichi draw could not be resolved.")
        game.phase = "draw"
        self:refresh()
        self:schedule_flow(0.15)
        return
    end
    local discarded, err = game:discard(drawn_index, false)
    if not discarded then
        game.message = err or _("Riichi auto-discard failed; turn reset.")
        game.phase = "draw"
        self:refresh()
        self:schedule_flow(0.15)
        return
    end
    game.message = _("RIICHI AUTO-DISCARD") .. "  " .. short_tile(discarded)
    self:show_feedback("RIICHI AUTO-DISCARD", 0.8)
    self:refresh()
    UIManager:scheduleIn(0.3, function()
        if self.closed or self.suspended then return end
        if self.game and self.game.phase == "resolve" then
            self:after_discard(discarded, 1)
        end
    end)
end

function MahjongScreen:advance_flow()
    local game = self.game
    if game.phase ~= "draw" then return end
    local drawn = game:draw_turn()
    if not drawn then self:refresh(); return end
    if game.current == 1 then
        local player = game.players[1]
        -- Riichi locks the hand.  Once the declaration discard is complete,
        -- every later draw is discarded automatically until tsumo is found.
        -- This keeps the Kindle flow faithful to a real furiten-safe riichi
        -- hand and prevents accidental post-riichi tile choices.
        if player.riichi then
            self:auto_riichi_discard()
            return
        end
        game.message = _("Your turn.")
        self:refresh()
    else
        self:show_feedback(game.players[game.current].name .. _(" DRAWS"), 0.8)
        self:refresh()
        UIManager:scheduleIn(self:bot_delay(0.45), function()
            if self.closed or self.suspended then return end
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
        self.score_popup = true
        self:refresh()
        return
    end
    local index, riichi = game:bot_choose_discard(player_index)
    local discarded, err = game:discard(index, riichi)
    if not discarded then
        -- A bot can be interrupted by a call between scheduling and acting.
        -- Never pass a failed discard into after_discard; retry without riichi
        -- once, then safely return the turn to the normal draw flow.
        local fallback_index = math.min(index or 1, #game.players[player_index].hand)
        discarded, err = game:discard(fallback_index, false)
    end
    if not discarded then
        game.message = err or _("Bot could not discard; turn reset.")
        game.phase = "draw"
        self:schedule_flow(0.15)
        self:refresh()
        return
    end
    game.message = riichi and (game.players[player_index].name .. " declares RIICHI")
        or (game.players[player_index].name .. " discards " .. short_tile(discarded))
    self:show_feedback(riichi and "RIICHI" or (game.players[player_index].name .. " DISCARD"), 0.8)
    self:after_discard(discarded, player_index)
end

function MahjongScreen:after_discard(discarded, discarder)
    local game = self.game
    if game.abortive_reason then
        game:finish_abortive_draw()
        self:refresh()
        return
    end
    local candidates = game:ron_candidates(discarded, discarder)
    if #candidates > 0 then
        local human_entry
        for _, entry in ipairs(candidates) do if entry.index == 1 then human_entry = entry end end
        if human_entry then
            self.pending_ron = { discarder = discarder, tile = discarded, candidates = candidates }
            game.phase = "ron_prompt"
            game.message = #candidates > 1 and _("Multiple players can RON. Choose RON or pass.")
                or _("Winning tile! RON or pass.")
            self:refresh()
        else
            game:finish_multi_win(candidates, discarder)
            local names = {}
            for _, entry in ipairs(candidates) do names[#names + 1] = game.players[entry.index].name end
            game.message = table.concat(names, " + ") .. " wins by RON"
            self.score_popup = true
            self:refresh()
        end
        return
    end
    self:offer_calls(discarded, discarder)
end

function MahjongScreen:offer_calls(discarded, discarder)
    local game = self.game
    if discarder ~= 1 and not game.players[1].riichi then
        local choices = {
            discarder = discarder,
            tile = discarded,
            chi = game:chi_options(1, discarded, discarder),
            pon = game:can_pon(1, discarded),
            kan = game:can_open_kan(1, discarded),
        }
        if #choices.chi > 0 or choices.pon or choices.kan then
            self.pending_call = choices
            self.choosing_chi = false
            game.phase = "call_prompt"
            game.message = _("Call the discard, or pass.")
            self:refresh()
            return
        end
    end
    local bot_ok, bot_called = pcall(function() return self:bot_call(discarded, discarder) end)
    if bot_ok and bot_called then return end
    if not bot_ok then game.message = _("Bot call skipped safely.") end
    game:continue_after_discard(discarder)
    self:schedule_flow(0.25)
    self:refresh()
end

function MahjongScreen:bot_call(discarded, discarder)
    local game = self.game
    local function attempt(kind, player_index, chi_meld)
        local meld = game:claim_discard(player_index, discarder, discarded, kind, chi_meld)
        if not meld then return false end
        if game.abortive_reason then
            game:finish_abortive_draw()
            self:refresh()
            return true
        end
        if kind == "kan" then
            local replacement = game:draw_replacement(player_index)
            if not replacement then game:finish_exhaustive_draw(); self:refresh(); return true end
        end
        game.phase = "bot"
        game.message = game.players[player_index].name .. " calls " .. kind:upper()
        self:show_feedback(game.players[player_index].name .. " " .. kind:upper(), 1.0)
        self:refresh()
        UIManager:scheduleIn(self:bot_delay(0.35), function()
            if not self.closed and not self.suspended then self:bot_turn() end
        end)
        return true
    end

    -- Pon/kan outrank chi, so evaluate those calls before the next player's chi.
    for _, kind in ipairs({ "kan", "pon" }) do
        for offset = 1, game.player_count - 1 do
            local player_index = ((discarder - 1 + offset) % game.player_count) + 1
            local player = game.players[player_index]
            if player_index ~= 1 and not player.riichi and player.difficulty ~= "easy" then
                local legal = kind == "kan" and game:can_open_kan(player_index, discarded) or game:can_pon(player_index, discarded)
                local value = legal and game:bot_call_value(player_index, kind, discarded) or -999
                local threshold = player.difficulty == "hard" and -1 or 1
                local chance = player.difficulty == "hard" and 0.92 or (kind == "kan" and 0.58 or 0.45)
                chance = math.min(1, chance + math.max(0, value) * 0.035)
                if legal and value >= threshold and math.random() < chance then return attempt(kind, player_index) end
            end
        end
    end

    local next_player = (discarder % game.player_count) + 1
    local player = game.players[next_player]
    if next_player ~= 1 and not player.riichi and player.difficulty ~= "easy" then
        local options = game:chi_options(next_player, discarded, discarder)
        local best, best_value = nil, -math.huge
        for _, option in ipairs(options) do
            local value = game:bot_call_value(next_player, "chi", discarded, option)
            if value > best_value then best, best_value = option, value end
        end
        local threshold = player.difficulty == "hard" and -1 or 1
        local chance = player.difficulty == "hard" and 0.76 or 0.30
        chance = math.min(1, chance + math.max(0, best_value) * 0.03)
        if best and best_value >= threshold and math.random() < chance then return attempt("chi", next_player, best) end
    end
    return false
end

function MahjongScreen:continue_after_call_pass(discarded, discarder)
    local game = self.game
    local bot_ok, bot_called = pcall(function() return self:bot_call(discarded, discarder) end)
    if bot_ok and bot_called then return end
    if not bot_ok then game.message = _("Bot call skipped safely.") end
    game:continue_after_discard(discarder)
    self:schedule_flow(0.25)
    self:refresh()
end

function MahjongScreen:discard_human(index)
    local game = self.game
    local player = game.players[1]
    if game.phase ~= "human_discard" then return end
    if player.riichi then
        -- The post-riichi draw is handled by auto_riichi_discard; do not let
        -- a touch interrupt the locked hand during its short display delay.
        return
    end
    if self.riichi_armed then
        local legal, allowed = Game.riichi_discards(player.hand, #player.melds), false
        for _, pos in ipairs(legal) do if pos == index then allowed = true end end
        if not allowed then
            self.selected_discard = nil
            game.message = _("Choose a highlighted riichi discard.")
            self:refresh()
            return
        end
    end
    if self.selected_discard ~= index then
        self.selected_discard = index
        game.message = _("Selected tile. Tap it again to discard.")
        self:refresh()
        return
    end
    local discarded, err = game:discard(index, self.riichi_armed)
    if not discarded then game.message = err; self:refresh(); return end
    self.selected_discard = nil
    self.riichi_armed = false
    self:show_feedback(discarded.kind .. _(" DISCARD"), 0.8)
    self:after_discard(discarded, 1)
end

function MahjongScreen:call_ron()
    if not self.pending_ron then return end
    local pending = self.pending_ron
    self.pending_ron = nil
    self.game:finish_multi_win(pending.candidates, pending.discarder)
    self.game.message = #pending.candidates > 1 and _("Multiple winners by RON") or _("You win by RON")
    self.score_popup = true
    self:refresh()
end

function MahjongScreen:pass_ron()
    if not self.pending_ron then return end
    local pending = self.pending_ron
    self.pending_ron = nil
    self.game:pass_ron(1)
    local remaining = {}
    for _, entry in ipairs(pending.candidates) do if entry.index ~= 1 then remaining[#remaining + 1] = entry end end
    if #remaining > 0 then
        self.game:finish_multi_win(remaining, pending.discarder)
        self.game.message = _("Ron passed; another player wins.")
        self.score_popup = true
        self:refresh()
    else
        self.game.message = _("Ron passed.")
        self:offer_calls(pending.tile, pending.discarder)
    end
end

function MahjongScreen:claim_call(kind, chi_meld)
    if not self.pending_call then return end
    local pending = self.pending_call
    if kind == "kan" then
        local candidate, yaku = self.game:chankan_candidate(1, pending.tile)
        if candidate then
            self.pending_call = nil
            self.game:finish_win(candidate, 1, yaku)
            self.game.message = self.game.players[candidate].name .. " wins by CHANKAN"
            self.score_popup = true
            self:refresh()
            return
        end
    end
    local meld, err = self.game:claim_discard(1, pending.discarder, pending.tile, kind, chi_meld)
    if not meld then self.game.message = err; self:refresh(); return end
    if self.game.abortive_reason then
        self.pending_call, self.choosing_chi = nil, false
        self.game:finish_abortive_draw()
        self:refresh()
        return
    end
    self.pending_call, self.choosing_chi, self.riichi_armed, self.selected_discard = nil, false, false, nil
    self:show_feedback(kind:upper(), 1.0)
    if kind == "kan" then
        local replacement = self.game:draw_replacement(1)
        if not replacement then self.game:finish_exhaustive_draw(); self:refresh(); return end
        self.game.message = _("KAN - new dora revealed; replacement tile on the right.")
        self:show_feedback("KAN", 1.0)
    else
        self.game.message = kind:upper() .. _(" — choose a discard.")
    end
    self:refresh()
end

function MahjongScreen:declare_concealed_kan(selected)
    local candidate, yaku = self.game:chankan_candidate(1, selected)
    if candidate then
        self.choosing_kan = false
        self.game:finish_win(candidate, 1, yaku)
        self.game.message = self.game.players[candidate].name .. " wins by CHANKAN"
        self.score_popup = true
        self:refresh()
        return
    end
    local meld, err = self.game:declare_concealed_kan(1, selected)
    if not meld then self.game.message = err; self:refresh(); return end
    if self.game.abortive_reason then
        self.choosing_kan = false
        self.game:finish_abortive_draw()
        self:refresh()
        return
    end
    local replacement = self.game:draw_replacement(1)
    self.choosing_kan = false
    if not replacement then self.game:finish_exhaustive_draw()
    else self.game.message = _("CONCEALED KAN - new dora revealed.") end
    self:refresh()
end

function MahjongScreen:next_round()
    self.pending_ron, self.pending_call = nil, nil
    self.riichi_armed, self.choosing_chi, self.choosing_kan, self.selected_discard = false, false, false, nil
    self.score_popup = false
    if self.game:next_round() then self:schedule_flow(0.1) end
    self:refresh()
end

function MahjongScreen:add_action(bb, x, y, w, h, label, id, payload, accent)
    local fill = accent and Blitbuffer.COLOR_LIGHT_GRAY or Blitbuffer.COLOR_GRAY_D
    if self.accessibility_options.high_contrast then
        fill = accent and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_GRAY
    end
    bb:paintRect(x + scale(2), y + scale(2), w, h, Blitbuffer.COLOR_GRAY_4)
    bb:paintRect(x, y, w, h, fill)
    local outline = self.accessibility_options.high_contrast and scale(2) or scale(1)
    paint_outline(bb, x, y, w, h, Blitbuffer.COLOR_BLACK, outline)
    paint_outline(bb, x + scale(2), y + scale(2), w - scale(4), h - scale(4), Blitbuffer.COLOR_GRAY_4, scale(1))
    -- Setup buttons can become narrow on compact Kindle viewports.  Select a
    -- smaller face when the label would otherwise run into its border or the
    -- neighbouring control.
    local face = self.label_face
    local text_w = math.max(scale(8), w - scale(8))
    if text_metrics(face, label, text_w).x > text_w then face = self.small_face end
    if text_metrics(face, label, text_w).x > text_w then face = self.tiny_face end
    draw_centered(bb, x, y, w, h, face, label, Blitbuffer.COLOR_BLACK)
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

    -- Subtle woven texture: alternating lines and short breaks keep the mat
    -- decorative without competing with tiles on an e-ink display.
    local step, thread = scale(16), scale(1)
    for px = x + scale(10), x + w - scale(10), step do
        bb:paintRect(px, y + scale(10), thread, h - scale(20), Blitbuffer.COLOR_GRAY_4)
        if px + step / 2 < x + w - scale(10) then
            bb:paintRect(px + math.floor(step / 2), y + scale(10), thread, h - scale(20), Blitbuffer.COLOR_GRAY_D)
        end
    end
    for py = y + scale(10), y + h - scale(10), step do
        bb:paintRect(x + scale(10), py, w - scale(20), thread, Blitbuffer.COLOR_GRAY_4)
        if py + step / 2 < y + h - scale(10) then
            bb:paintRect(x + scale(10), py + math.floor(step / 2), w - scale(20), thread, Blitbuffer.COLOR_GRAY_D)
        end
    end

    -- Stepped seigaiha waves along each edge form a readable pixel-art frame.
    local unit, wave_w, wave_h = scale(2), scale(24), scale(12)
    local function wave_row(row_y, invert)
        for px = x + scale(12), x + w - scale(12) - wave_w, wave_w do
            local yy = invert and row_y - wave_h or row_y
            bb:paintRect(px + unit * 2, yy + unit * 0, wave_w - unit * 4, unit, Blitbuffer.COLOR_GRAY_4)
            bb:paintRect(px + unit, yy + unit * 2, wave_w - unit * 2, unit, Blitbuffer.COLOR_GRAY_4)
            bb:paintRect(px, yy + unit * 4, wave_w, unit, Blitbuffer.COLOR_GRAY_4)
            bb:paintRect(px + unit * 3, yy + unit * 6, wave_w - unit * 6, unit, Blitbuffer.COLOR_GRAY_4)
        end
    end
    wave_row(y + scale(8), false)
    wave_row(y + h - scale(8), true)

    local function wave_column(column_x, invert)
        for py = y + scale(24), y + h - scale(24) - wave_w, wave_w do
            local xx = invert and column_x - wave_h or column_x
            bb:paintRect(xx + unit * 0, py + unit * 2, unit, wave_w - unit * 4, Blitbuffer.COLOR_GRAY_4)
            bb:paintRect(xx + unit * 2, py + unit, unit, wave_w - unit * 2, Blitbuffer.COLOR_GRAY_4)
            bb:paintRect(xx + unit * 4, py, unit, wave_w, Blitbuffer.COLOR_GRAY_4)
        end
    end
    wave_column(x + scale(8), false)
    wave_column(x + w - scale(8), true)

    -- A low-contrast stepped diamond marks the center of the mat while leaving
    -- the dashboard and tile faces easy to read above it.
    local cx, cy, span = x + math.floor(w / 2), y + math.floor(h / 2), scale(28)
    for row = 0, 5 do
        local inset = row * unit
        local width = math.max(unit, span - inset * 2)
        bb:paintRect(cx - math.floor(width / 2), cy - span + row * unit, width, unit, Blitbuffer.COLOR_GRAY_4)
        bb:paintRect(cx - math.floor(width / 2), cy + span - row * unit, width, unit, Blitbuffer.COLOR_GRAY_4)
    end
    for _, point in ipairs({
        {x + scale(14), y + scale(14)}, {x + w - scale(14), y + scale(14)},
        {x + scale(14), y + h - scale(14)}, {x + w - scale(14), y + h - scale(14)},
    }) do
        bb:paintRect(point[1] - unit, point[2], unit * 2 + scale(1), unit, Blitbuffer.COLOR_WHITE)
        bb:paintRect(point[1], point[2] - unit, unit, unit * 2 + scale(1), Blitbuffer.COLOR_WHITE)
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

function MahjongScreen:draw_tile(bb, t, x, y, w, h, hidden, highlight, orientation)
    local edge = math.max(scale(1), math.floor(w / 20))
    local border = highlight and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_GRAY_4
    if highlight then
        -- A thick filled frame survives Kindle partial-refresh dithering and
        -- makes matching river tiles obvious even at miniature sizes.
        bb:paintRect(x - scale(2), y - scale(2), w + scale(4), h + scale(4), Blitbuffer.COLOR_BLACK)
        bb:paintRect(x, y, w, h, Blitbuffer.COLOR_GRAY_D)
    end
    bb:paintRect(x + scale(3), y + scale(4), w, h, Blitbuffer.COLOR_DARK_GRAY)
    bb:paintRect(x + scale(1), y + scale(2), w, h, Blitbuffer.COLOR_GRAY_4)
    bb:paintRect(x, y, w, h, hidden and Blitbuffer.COLOR_DARK_GRAY or Blitbuffer.COLOR_WHITE)
    local inset = math.max(scale(1), edge)
    local image_w = math.max(scale(1), w - inset * 2)
    local image_h = math.max(scale(1), h - inset * 2)
    local image = self:get_tile_image(t, image_w, image_h, hidden, orientation)
    if image then
        local blit_ok = pcall(function()
            bb:blitFrom(image, x + inset, y + inset, 0, 0, image_w, image_h)
        end)
        if blit_ok then
            paint_outline(bb, x, y, w, h, border, math.max(scale(1), edge))
            if highlight then
                paint_outline(bb, x, y, w, h, Blitbuffer.COLOR_BLACK, math.max(scale(3), edge * 2))
                bb:paintRect(x, y, w, math.max(scale(3), edge * 2), Blitbuffer.COLOR_BLACK)
                bb:paintRect(x, y + h - math.max(scale(3), edge * 2), w, math.max(scale(3), edge * 2), Blitbuffer.COLOR_BLACK)
            end
            if t and t.aka then bb:paintRect(x + w - scale(6), y + scale(2), scale(4), scale(4), Blitbuffer.COLOR_BLACK) end
            return
        end
    end
    paint_outline(bb, x, y, w, h, border, highlight and math.max(scale(3), edge * 2) or edge)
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
    if highlight then
        bb:paintRect(x, y, w, math.max(scale(3), edge * 2), Blitbuffer.COLOR_BLACK)
        bb:paintRect(x, y + h - math.max(scale(3), edge * 2), w, math.max(scale(3), edge * 2), Blitbuffer.COLOR_BLACK)
    end
    if t and t.aka then bb:paintRect(x + w - scale(6), y + scale(2), scale(4), scale(4), Blitbuffer.COLOR_BLACK) end
end

function MahjongScreen:draw_river(bb, player, x, y, columns, tw, th, highlight_kind)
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
        local highlighted = highlight_kind and player.discards[i].kind == highlight_kind
        self:draw_tile(bb, player.discards[i], rx, ry, tw, th, false, highlighted)
    end
end

function MahjongScreen:visible_tile_count(game, kind)
    local seen = 0
    local function count_tiles(list)
        for _, t in ipairs(list or {}) do
            if t and t.kind == kind then seen = seen + 1 end
        end
    end
    for i, player in ipairs(game.players) do
        -- Opponent concealed hands are backs on screen and remain unknown.
        if i == 1 then count_tiles(player.hand) end
        count_tiles(player.discards)
        for _, meld in ipairs(player.melds or {}) do count_tiles(meld.tiles) end
    end
    count_tiles(game.dora_indicators)
    return math.max(0, 4 - seen)
end

function MahjongScreen:get_tenpai_waits(game, selected_index)
    local player = game.players[1]
    if not selected_index or not player.hand[selected_index] then return {} end
    local found = {}
    local rest = {}
    for i, t in ipairs(player.hand) do
        if i ~= selected_index then rest[#rest + 1] = t end
    end
    for _, winning in ipairs(Game.winning_tiles(rest, #player.melds)) do
        found[winning.kind] = true
    end
    local waits = {}
    for _, kind in ipairs(Game.KINDS or {}) do
        if found[kind] then
            local furiten = player.temporary_furiten == true
            for _, discarded in ipairs(player.discards or {}) do
                if discarded.kind == kind then furiten = true; break end
            end
            waits[#waits + 1] = {
                kind = kind, remaining = self:visible_tile_count(game, kind), furiten = furiten,
            }
        end
    end
    return waits
end

function MahjongScreen:draw_tenpai_info(bb, game, x, y, w, h)
    if game.phase ~= "human_discard" then return end
    local waits = self:get_tenpai_waits(game, self.selected_discard)
    if not self.selected_discard or #waits == 0 then return end
    local furiten = false
    for _, wait in ipairs(waits) do furiten = furiten or wait.furiten end
    local status = furiten and "FURITEN" or "NOT FURITEN"
    draw_centered(bb, x + scale(4), y, w - scale(8), scale(11), self.tiny_face,
        "WAITING TILES  " .. status, furiten and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_GRAY_4)
    local gap = scale(2)
    local tile_w = math.max(scale(14), math.min(scale(18), math.floor((w - scale(12)) / math.min(#waits, 7)) - gap))
    local tile_h = math.max(scale(22), math.floor(tile_w * 1.45))
    local per_row = math.max(1, math.min(7, math.floor((w - scale(8)) / (tile_w + gap))))
    for index, wait in ipairs(waits) do
        local row = math.floor((index - 1) / per_row)
        local column = (index - 1) % per_row
        local row_count = math.min(per_row, #waits - row * per_row)
        local row_w = row_count * tile_w + (row_count - 1) * gap
        local tx = x + math.floor((w - row_w) / 2) + column * (tile_w + gap)
        local ty = y + scale(12) + row * (tile_h + scale(10))
        self:draw_tile(bb, { kind = wait.kind }, tx, ty, tile_w, tile_h, false, wait.furiten)
        draw_centered(bb, tx, ty + tile_h, tile_w, scale(8), self.tiny_face,
            "x" .. tostring(wait.remaining), Blitbuffer.COLOR_BLACK)
    end
end

function MahjongScreen:draw_ren_indicator(bb, game, x, y, w)
    local ren = game.honba or 0
    if ren <= 0 then return end
    draw_text(bb, x, y + scale(8), self.tiny_face, "REN " .. tostring(ren), Blitbuffer.COLOR_BLACK)
    local start_x = x + scale(38)
    for index = 1, math.min(ren, 8) do
        local stick_x = start_x + (index - 1) * scale(10)
        bb:paintRect(stick_x, y + scale(4), scale(7), scale(2), Blitbuffer.COLOR_BLACK)
        bb:paintRect(stick_x + scale(2), y + scale(4), scale(1), scale(2), Blitbuffer.COLOR_WHITE)
    end
    if ren > 8 then draw_text(bb, start_x + scale(84), y + scale(8), self.tiny_face, "+", Blitbuffer.COLOR_BLACK) end
end

function MahjongScreen:draw_melds(bb, player, x, y, tw, th, game)
    local cursor = x
    for _, meld in ipairs(player.melds) do
        local called_drawn = false
        for _, t in ipairs(meld.tiles) do
            local called = meld.open and meld.called and not called_drawn and t.kind == meld.called.kind
            self:draw_tile(bb, t, cursor, y, tw, th, false, meld.kind == "kan" or called)
            if called then
                bb:paintRect(cursor, y + th - scale(2), tw, scale(2), Blitbuffer.COLOR_BLACK)
                local source = meld.from and game and game.players[meld.from] and game.players[meld.from].wind
                if source then
                    draw_centered(bb, cursor, y - scale(7), tw, scale(8), self.tiny_face,
                        WIND_GLYPHS[source] or source, Blitbuffer.COLOR_BLACK)
                end
                called_drawn = true
            end
            cursor = cursor + tw + scale(1)
        end
        cursor = cursor + scale(5)
    end
end

-- Opponent calls are public information too.  Keep concealed tiles as backs,
-- but render every chi/pon/kan face-up beside them so the player can read the
-- exact tiles used by a bot.  Side seats use a vertical stack to match the
-- existing side-hand layout and avoid covering the discard rivers.
function MahjongScreen:draw_opponent_hand(bb, player, position, margin, table_y, w, mini_tw, mini_th, game)
    if not player then return end
    local meld_count, meld_width = 0, 0
    for _, meld in ipairs(player.melds or {}) do
        meld_count = meld_count + #meld.tiles
        meld_width = meld_width + #meld.tiles * (mini_tw + scale(1)) + scale(5)
    end
    local concealed = #player.hand
    if position == "top" then
        -- Called groups use a larger face than concealed backs, matching the
        -- human meld size closely enough to read tile art at a glance.
        local meld_tw = mini_tw + scale(4)
        local meld_th = mini_th + scale(6)
        local group_gap = scale(8)
        local large_width = 0
        for _, meld in ipairs(player.melds or {}) do
            large_width = large_width + #meld.tiles * (meld_tw + scale(2)) + group_gap
        end
        local gap = meld_count > 0 and scale(7) or 0
        local total = large_width + gap + concealed * mini_tw
        if total > w - margin * 2 then
            meld_tw, meld_th, large_width = mini_tw, mini_th, meld_width
            total = large_width + (meld_count > 0 and scale(5) or 0) + concealed * mini_tw
            group_gap = scale(5)
        end
        local start = math.floor((w - total) / 2)
        local cursor = start
        for _, meld in ipairs(player.melds or {}) do
            local called_drawn = false
            for _, t in ipairs(meld.tiles) do
                local called = meld.open and meld.called and not called_drawn and t.kind == meld.called.kind
                self:draw_tile(bb, t, cursor, table_y + scale(50), meld_tw, meld_th, false, meld.kind == "kan" or called)
                if called then
                    bb:paintRect(cursor, table_y + scale(50) + meld_th - scale(2), meld_tw, scale(2), Blitbuffer.COLOR_BLACK)
                    local source = meld.from and game and game.players[meld.from] and game.players[meld.from].wind
                    if source then
                        draw_centered(bb, cursor, table_y + scale(42), meld_tw, scale(8), self.tiny_face,
                            WIND_GLYPHS[source] or source, Blitbuffer.COLOR_BLACK)
                    end
                    called_drawn = true
                end
                cursor = cursor + meld_tw + scale(2)
            end
            cursor = cursor + group_gap
        end
        cursor = cursor + gap
        for i = 1, concealed do
            self:draw_tile(bb, nil, cursor + (i - 1) * mini_tw, table_y + scale(54), mini_tw, mini_th, true)
        end
    else
        local meld_side_w = mini_th + scale(6)
        local meld_side_h = mini_tw + scale(5)
        local orientation = position == "left" and "ccw" or "cw"
        local x = position == "left" and margin + scale(2) or w - margin - meld_side_w - scale(2)
        local y = table_y + scale(54)
        local step = math.max(scale(14), meld_side_h + scale(1))
        for _, meld in ipairs(player.melds or {}) do
            local called_drawn = false
            for _, t in ipairs(meld.tiles) do
                local called = meld.open and meld.called and not called_drawn and t.kind == meld.called.kind
                self:draw_tile(bb, t, x, y, meld_side_w, meld_side_h, false, meld.kind == "kan" or called, orientation)
                if called then
                    bb:paintRect(x, y + meld_side_h - scale(2), meld_side_w, scale(2), Blitbuffer.COLOR_BLACK)
                    local source = meld.from and game and game.players[meld.from] and game.players[meld.from].wind
                    if source then
                        draw_centered(bb, x, y, meld_side_w, scale(8), self.tiny_face,
                            WIND_GLYPHS[source] or source, Blitbuffer.COLOR_BLACK)
                    end
                    called_drawn = true
                end
                y = y + step
            end
            y = y + scale(4)
        end
        for i = 1, concealed do
            self:draw_tile(bb, nil, x, y + (i - 1) * step, mini_th, mini_tw, true, false, orientation)
        end
    end
end

function MahjongScreen:draw_riichi_stick(bb, x, y, horizontal)
    local long, thick = scale(46), scale(7)
    bb:paintRect(x + scale(2), y + scale(2), horizontal and long or thick, horizontal and thick or long, Blitbuffer.COLOR_GRAY_4)
    bb:paintRect(x, y, horizontal and long or thick, horizontal and thick or long, Blitbuffer.COLOR_BLACK)
    if horizontal then
        bb:paintRect(x + scale(4), y + scale(2), long - scale(8), scale(1), Blitbuffer.COLOR_WHITE)
    else
        bb:paintRect(x + scale(2), y + scale(4), scale(1), long - scale(8), Blitbuffer.COLOR_WHITE)
        bb:paintRect(x + scale(2), y + long - scale(8), scale(3), scale(3), Blitbuffer.COLOR_WHITE)
    end
end

function MahjongScreen:draw_riichi_indicators(bb, game, margin, table_y, river_y, w, mini_tw, mini_th, action_y)
    -- Keep this helper safe for older KOReader plugin copies that may call it
    -- without the final action_y argument during a repaint.
    action_y = action_y or (self.dimen.h - scale(8))
    local top, left, right, bottom = game.players[3], game.players[4], game.players[2], game.players[1]
    -- Reserve the complete river footprint from the start.  This keeps the
    -- riichi sticks and seat plaques anchored while discard rows fill in.
    local top_rows = math.ceil(17 / 6)
    local side_rows = math.ceil(17 / 3)
    if top and top.riichi then
        local y = table_y + mini_th + scale(46) + top_rows * (mini_th + scale(2)) + scale(5)
        self:draw_riichi_stick(bb, math.floor(w / 2 - scale(23)), y, true)
    end
    if bottom and bottom.riichi then
        local y = action_y - mini_th * 3 - scale(8) - scale(12)
        self:draw_riichi_stick(bb, math.floor(w / 2 - scale(23)), y, true)
    end
    if left and left.riichi then
        local x = margin + mini_th + scale(8) + 3 * (mini_tw + scale(2)) + scale(6)
        local y = river_y + scale(32) + math.floor(side_rows * (mini_th + scale(2)) / 2) - scale(23)
        self:draw_riichi_stick(bb, x, y, false)
    end
    if right and right.riichi then
        local x = w - margin - mini_th - mini_tw * 3 - scale(8) - scale(6) - scale(7)
        local y = river_y + scale(32) + math.floor(side_rows * (mini_th + scale(2)) / 2) - scale(23)
        self:draw_riichi_stick(bb, x, y, false)
    end
end

function MahjongScreen:draw_seat_wind_marker(bb, x, y, player)
    local size = scale(46)
    self:draw_panel(bb, x, y, size, size, Blitbuffer.COLOR_WHITE, false)
    draw_centered(bb, x + scale(2), y + scale(4), size - scale(4), scale(23), self.wind_face, player.wind, Blitbuffer.COLOR_BLACK)
    draw_centered(bb, x + scale(3), y + scale(28), size - scale(6), scale(12), self.tiny_face,
        WIND_GLYPHS[player.wind] or player.wind, Blitbuffer.COLOR_BLACK)
end

function MahjongScreen:draw_seat_winds(bb, game, margin, table_y, table_h, w, mini_tw, mini_th, river_y, action_y)
    -- The bottom plaque is still useful if a stale widget callback omits the
    -- optional action row coordinate; never let that turn into a Lua crash.
    action_y = action_y or (self.dimen.h - scale(8))
    local size = scale(46)
    -- These are mat coordinates, not content-flow coordinates: keep them at
    -- the final river footprint so the plaques never drift as tiles are added.
    local top_rows = math.ceil(17 / 6)
    local top_y = table_y + mini_th + scale(60) + top_rows * (mini_th + scale(2)) + scale(8)
    local bottom_y = action_y - mini_th * 3 - scale(8) - size - scale(10)
    local side_rows = math.ceil(17 / 3)
    local side_end = river_y + scale(32) + side_rows * (mini_th + scale(2))
    local side_y = side_end + scale(12)
    if game.players[3] then self:draw_seat_wind_marker(bb, math.floor(w / 2 - size / 2), top_y, game.players[3]) end
    self:draw_seat_wind_marker(bb, math.floor(w / 2 - size / 2), bottom_y, game.players[1])
    if game.players[4] then
        self:draw_seat_wind_marker(bb, margin + mini_th + mini_tw * 3 + scale(22), side_y, game.players[4])
    end
    if game.players[2] then
        self:draw_seat_wind_marker(bb, w - margin - mini_th - mini_tw * 3 - scale(22) - size, side_y, game.players[2])
    end
end

function MahjongScreen:draw_guide(bb)
    local w, h = self.dimen.w, self.dimen.h
    bb:paintRect(0, 0, w, h, Blitbuffer.COLOR_GRAY_D)
    local margin = scale(12)
    local panel_w, panel_h = w - margin * 2, h - margin * 2
    bb:paintRect(margin, margin, panel_w, panel_h, Blitbuffer.COLOR_WHITE)
    paint_outline(bb, margin, margin, w - margin * 2, h - margin * 2, Blitbuffer.COLOR_BLACK, scale(2))
    local page = YAKU_PAGES[self.guide_page]
    local header_x, header_y = margin + scale(12), margin + scale(22)
    draw_text(bb, header_x, header_y, self.title_face, _("YAKU GUIDE  /  ") .. page.title, Blitbuffer.COLOR_BLACK)
    draw_text(bb, header_x, header_y + scale(20), self.small_face,
        string.format("Page %d of %d  -  han values and rule notes", self.guide_page, #YAKU_PAGES), Blitbuffer.COLOR_GRAY_4)

    local tab_gap = scale(4)
    local tab_w = math.floor((panel_w - scale(24) - tab_gap * (#YAKU_PAGES - 1)) / #YAKU_PAGES)
    local tab_y = margin + scale(48)
    for i, item in ipairs(YAKU_PAGES) do
        self:add_action(bb, margin + scale(12) + (i - 1) * (tab_w + tab_gap), tab_y, tab_w, scale(30), item.tab or item.title, "guide_page", i, i == self.guide_page)
    end

    -- Use the full page as a two-column reference card layout.  This keeps
    -- each yaku readable while fitting the complete category without clipping.
    local content_x = margin + scale(12)
    local content_y = tab_y + scale(40)
    local footer_h = scale(48)
    local content_w = panel_w - scale(24)
    local content_h = h - margin - content_y - footer_h
    local column_gap = scale(10)
    local column_w = math.floor((content_w - column_gap) / 2)
    local rows_per_column = math.max(1, math.ceil(#page.rows / 2))
    local card_gap = scale(6)
    local card_h = math.max(scale(44), math.floor((content_h - card_gap * (rows_per_column - 1)) / rows_per_column))
    local desc_face = card_h >= scale(64) and self.small_face or self.tiny_face
    local desc_line_h = desc_face == self.small_face and scale(14) or scale(10)
    local max_desc_lines = card_h >= scale(78) and 2 or 1
    for index, row in ipairs(page.rows) do
        local column = index <= rows_per_column and 0 or 1
        local row_index = column == 0 and index or index - rows_per_column
        local card_x = content_x + column * (column_w + column_gap)
        local card_y = content_y + (row_index - 1) * (card_h + card_gap)
        bb:paintRect(card_x + scale(2), card_y + scale(2), column_w, card_h, Blitbuffer.COLOR_GRAY_4)
        bb:paintRect(card_x, card_y, column_w, card_h,
            index % 2 == 0 and Blitbuffer.COLOR_GRAY or Blitbuffer.COLOR_WHITE)
        paint_outline(bb, card_x, card_y, column_w, card_h, Blitbuffer.COLOR_BLACK, scale(1))
        bb:paintRect(card_x, card_y, scale(5), card_h, Blitbuffer.COLOR_BLACK)

        local title = row.name or tostring(row)
        local value = row.han or ""
        local description = row.desc or ""
        draw_text(bb, card_x + scale(14), card_y + scale(17), self.label_face, title, Blitbuffer.COLOR_BLACK)
        local value_metrics = text_metrics(self.tiny_face, value, column_w)
        draw_text(bb, card_x + column_w - scale(10) - value_metrics.x, card_y + scale(17), self.tiny_face, value, Blitbuffer.COLOR_BLACK)
        local desc_lines, current = {}, ""
        for word in description:gmatch("%S+") do
            local candidate = current == "" and word or (current .. " " .. word)
            if current ~= "" and text_metrics(desc_face, candidate, column_w - scale(28)).x > column_w - scale(28) then
                desc_lines[#desc_lines + 1] = current
                current = word
            else
                current = candidate
            end
        end
        if current ~= "" then desc_lines[#desc_lines + 1] = current end
        for line_index = 1, math.min(max_desc_lines, #desc_lines) do
            draw_text(bb, card_x + scale(14), card_y + scale(36) + (line_index - 1) * desc_line_h,
                desc_face, desc_lines[line_index], Blitbuffer.COLOR_GRAY_4)
        end
    end
    draw_text(bb, content_x, h - margin - scale(28), self.small_face,
        _("Closed-hand values, open-hand reductions, yakuman, bonus tiles, and scoring notes."), Blitbuffer.COLOR_GRAY_4)
    self:add_action(bb, w - margin - scale(96), h - margin - scale(40), scale(86), scale(30), _("CLOSE"), "guide_close", nil, true)
end

function MahjongScreen:draw_setup(bb)
    local w, h = self.dimen.w, self.dimen.h
    local margin = scale(18)
    bb:paintRect(0, 0, w, h, Blitbuffer.COLOR_WHITE)
    self:draw_panel(bb, margin, margin, w - margin * 2, h - margin * 2, Blitbuffer.COLOR_WHITE, true)
    draw_centered(bb, margin + scale(12), margin + scale(20), w - margin * 2 - scale(24), scale(28), self.title_face,
        _("KOMAHJONG SETUP"), Blitbuffer.COLOR_BLACK)
    draw_centered(bb, margin + scale(12), margin + scale(52), w - margin * 2 - scale(24), scale(18), self.small_face,
        _("Choose bots, players, and rules"), Blitbuffer.COLOR_GRAY_4)

    local names = { "Kumo", "Hoshi", "Oni" }
    local choices = { "easy", "normal", "hard" }
    local gap = scale(4)
    local label_x = margin + scale(22)
    local choice_x = label_x + scale(112)
    local choice_w = math.floor((w - margin - scale(22) - choice_x - gap * 2) / 3)
    local row_y = margin + scale(96)
    for bot = 1, 3 do
        draw_text(bb, label_x, row_y + scale(18), self.label_face, names[bot], Blitbuffer.COLOR_BLACK)
        for index, difficulty in ipairs(choices) do
            self:add_action(bb, choice_x + (index - 1) * (choice_w + gap), row_y, choice_w, scale(34),
                difficulty:upper(), "setup_diff", { bot = bot, difficulty = difficulty },
                self.bot_difficulties[bot] == difficulty)
        end
        row_y = row_y + scale(58)
    end
    draw_text(bb, label_x, row_y + scale(12), self.label_face, _("RULES"), Blitbuffer.COLOR_BLACK)
    local rule_y = row_y + scale(24)
    local rule_w = math.floor((w - margin * 2 - scale(44)) / 3)
    local rule_gap = scale(8)
    local rule_x = label_x
    local rule_items = {
        { key = "aka_dora", label = "RED FIVES" },
        { key = "kuitan", label = "OPEN TANYAO" },
        { key = "kiriage_mangan", label = "KIRIAGE" },
    }
    for _, item in ipairs(rule_items) do
        self:add_action(bb, rule_x, rule_y, rule_w, scale(34), item.label, "setup_rule", item.key,
            self.rule_options[item.key] == true)
        rule_x = rule_x + rule_w + rule_gap
    end
    local length_y = rule_y + scale(48)
    draw_text(bb, label_x, length_y + scale(12), self.label_face, _("MATCH LENGTH"), Blitbuffer.COLOR_BLACK)
    local length_x = label_x + scale(112)
    local length_w = math.floor((w - margin - scale(22) - length_x - gap) / 2)
    self:add_action(bb, length_x, length_y, length_w, scale(34), "EAST 4", "setup_length", "east",
        self.rule_options.match_length == "east")
    self:add_action(bb, length_x + length_w + gap, length_y, length_w, scale(34), "SOUTH 8", "setup_length", "south",
        self.rule_options.match_length ~= "east")
    local players_y = length_y + scale(48)
    draw_text(bb, label_x, players_y + scale(12), self.label_face, _("PLAYERS"), Blitbuffer.COLOR_BLACK)
    local players_x = label_x + scale(112)
    self:add_action(bb, players_x, players_y, length_w, scale(34), "3 PLAYER", "setup_players", 3,
        self.rule_options.player_count == 3)
    self:add_action(bb, players_x + length_w + gap, players_y, length_w, scale(34), "4 PLAYER", "setup_players", 4,
        self.rule_options.player_count ~= 3)
    self:add_action(bb, math.floor(w / 2) - scale(100), h - margin - scale(54), scale(92), scale(32),
        _("START"), "setup_start", nil, true)
    self:add_action(bb, math.floor(w / 2) + scale(8), h - margin - scale(54), scale(92), scale(32),
        _("EXIT"), "setup_exit", nil, false)
end

function MahjongScreen:draw_score_popup(bb)
    local winner = self.game.winner
    if not winner then return end
    local yaku = winner.yaku or {}
    local score_rows = {}
    if winner.winners then
        for _, record in ipairs(winner.winners) do
            local name = self.game.players[record.index].name
            for _, item in ipairs(record.yaku or {}) do
                score_rows[#score_rows + 1] = { name = name .. ": " .. item.name, han = item.han }
            end
        end
    else
        score_rows = yaku
    end
    local w, h = self.dimen.w, self.dimen.h
    local margin = scale(10)
    local px, py = margin, margin
    local panel_w, panel_h = w - margin * 2, h - margin * 2

    -- The result screen is a full-viewport report rather than a small card.
    -- This gives every yaku, fu/han total, and payment line a stable row on
    -- both compact and large Kindle screens.
    bb:paintRect(0, 0, w, h, Blitbuffer.COLOR_WHITE)
    self:draw_panel(bb, px, py, panel_w, panel_h, Blitbuffer.COLOR_WHITE, true)
    draw_centered(bb, px + scale(12), py + scale(8), panel_w - scale(24), scale(24), self.title_face,
        _("WINNING HAND"), Blitbuffer.COLOR_BLACK)
    local winner_name = self.game.players[winner.index].name
    if winner.winners and #winner.winners > 1 then
        local names = {}
        for _, record in ipairs(winner.winners) do names[#names + 1] = self.game.players[record.index].name end
        winner_name = table.concat(names, " + ")
    end
    draw_centered(bb, px + scale(12), py + scale(34), panel_w - scale(24), scale(16), self.label_face,
        winner_name .. (winner.tsumo and "  TSUMO" or "  RON"), Blitbuffer.COLOR_BLACK)

    draw_text(bb, px + scale(18), py + scale(56), self.tiny_face, "WINNING HAND", Blitbuffer.COLOR_GRAY_4)
    local winning_tiles = {}
    for _, t in ipairs(self.game.players[winner.index].hand or {}) do winning_tiles[#winning_tiles + 1] = t end
    if not winner.tsumo and self.game.last_discard then winning_tiles[#winning_tiles + 1] = self.game.last_discard end
    local result_gap = scale(2)
    local result_tw = math.min(scale(28), math.max(scale(14),
        math.floor((panel_w - scale(44)) / math.max(1, #winning_tiles)) - result_gap))
    local result_th = math.max(scale(22), math.floor(result_tw * 1.48))
    local result_total = #winning_tiles * (result_tw + result_gap) - result_gap
    local result_x = px + math.max(scale(12), math.floor((panel_w - result_total) / 2))
    for index, t in ipairs(winning_tiles) do
        self:draw_tile(bb, t, result_x + (index - 1) * (result_tw + result_gap), py + scale(64), result_tw, result_th, false, false)
    end

    local summary_h = scale(102)
    local summary_y = py + panel_h - summary_h
    local row_h = scale(20)
    -- Anchor the yaku table below the actual tile row.  The previous fixed
    -- y-coordinate was safe at 1x scale but allowed enlarged tile faces to
    -- collide with the first yaku rows.
    local tile_bottom = py + scale(64) + result_th
    local list_top = tile_bottom + scale(18)
    local list_bottom = summary_y - scale(10)
    local rows_per_col = math.max(1, math.floor((list_bottom - list_top) / row_h))
    local col_gap = scale(14)
    local col_w = math.floor((panel_w - scale(36) - col_gap) / 2)
    draw_text(bb, px + scale(18), list_top - scale(4), self.tiny_face, "YAKU", Blitbuffer.COLOR_GRAY_4)
    for index, item in ipairs(score_rows) do
        local column = math.floor((index - 1) / rows_per_col)
        local row = (index - 1) % rows_per_col
        if column > 1 then break end
        local x = px + scale(18) + column * (col_w + col_gap)
        local y = list_top + row * row_h
        bb:paintRect(x - scale(3), y - scale(10), col_w, row_h - scale(2),
            row % 2 == 0 and Blitbuffer.COLOR_GRAY or Blitbuffer.COLOR_WHITE)
        local label = tostring(item.name or "")
        local han = tostring(item.han or 0) .. " HAN"
        local metrics = text_metrics(self.small_face, han, col_w)
        local label_limit = math.max(scale(12), col_w - metrics.x - scale(20))
        while #label > 3 and text_metrics(self.small_face, label, col_w).x > label_limit do
            label = label:sub(1, -2)
        end
        if #label > 3 and text_metrics(self.small_face, label .. "...", col_w).x <= label_limit then
            label = label .. "..."
        end
        draw_text(bb, x, y + scale(2), self.small_face, label, Blitbuffer.COLOR_BLACK)
        draw_text(bb, x + col_w - scale(10) - metrics.x, y + scale(2), self.small_face, han, Blitbuffer.COLOR_BLACK)
    end

    local limit = winner.limit or "Standard"
    bb:paintRect(px + scale(12), summary_y - scale(8), panel_w - scale(24), scale(1), Blitbuffer.COLOR_GRAY_4)
    draw_text(bb, px + scale(18), summary_y + scale(8), self.label_face,
        string.format("TOTAL  %d HAN   %d FU", winner.han or 0, winner.fu or 0), Blitbuffer.COLOR_BLACK)
    draw_text(bb, px + scale(18), summary_y + scale(30), self.small_face,
        limit .. "  |  BASE " .. (winner.base_points or 0), Blitbuffer.COLOR_BLACK)
    local payments = winner.payments or {}
    local payment_text
    if winner.tsumo then
        payment_text = string.format("TSUMO  dealer %d / others %d", payments.dealer or 0, payments.non_dealer or 0)
    else
        local loser_name = winner.loser and self.game.players[winner.loser] and self.game.players[winner.loser].name or "discarder"
        payment_text = "RON  " .. loser_name .. " pays " .. (payments.ron or 0)
    end
    draw_text(bb, px + scale(18), summary_y + scale(51), self.small_face, payment_text, Blitbuffer.COLOR_BLACK)
    draw_text(bb, px + scale(18), summary_y + scale(70), self.small_face,
        "GAIN  +" .. (winner.gain or 0) .. "   HONBA " .. (winner.honba or 0)
            .. "   (including riichi pot)", Blitbuffer.COLOR_BLACK)
    self:add_action(bb, px + panel_w - scale(92), py + panel_h - scale(36), scale(82), scale(28),
        _("CLOSE"), "score_close", nil, true)
end

function MahjongScreen:draw_match_end(bb)
    local w, h = self.dimen.w, self.dimen.h
    local margin = scale(18)
    bb:paintRect(0, 0, w, h, Blitbuffer.COLOR_WHITE)
    self:draw_panel(bb, margin, margin, w - margin * 2, h - margin * 2, Blitbuffer.COLOR_WHITE, true)
    draw_centered(bb, margin + scale(12), margin + scale(20), w - margin * 2 - scale(24), scale(28),
        self.title_face, _("MATCH COMPLETE"), Blitbuffer.COLOR_BLACK)
    draw_centered(bb, margin + scale(12), margin + scale(52), w - margin * 2 - scale(24), scale(18),
        self.small_face, _("FINAL STANDINGS"), Blitbuffer.COLOR_GRAY_4)

    local standings = {}
    for index, player in ipairs(self.game.players or {}) do
        standings[#standings + 1] = { index = index, name = player.name, score = player.score }
    end
    table.sort(standings, function(a, b) return a.score > b.score end)
    local row_y = margin + scale(92)
    local row_h = scale(42)
    for rank, entry in ipairs(standings) do
        local y = row_y + (rank - 1) * row_h
        bb:paintRect(margin + scale(18), y, w - margin * 2 - scale(36), row_h - scale(4),
            rank % 2 == 0 and Blitbuffer.COLOR_GRAY or Blitbuffer.COLOR_WHITE)
        draw_text(bb, margin + scale(30), y + scale(24), self.label_face,
            string.format("%d. %s", rank, entry.name), Blitbuffer.COLOR_BLACK)
        local score = string.format("%d", entry.score)
        local metrics = text_metrics(self.label_face, score, w)
        draw_text(bb, w - margin - scale(30) - metrics.x, y + scale(24), self.label_face, score, Blitbuffer.COLOR_BLACK)
        if rank == 1 then paint_outline(bb, margin + scale(18), y, w - margin * 2 - scale(36), row_h - scale(4), Blitbuffer.COLOR_BLACK, scale(2)) end
    end
    self:draw_actions(bb, h - margin - scale(44))
end

function MahjongScreen:draw_history(bb)
    local w, h = self.dimen.w, self.dimen.h
    local margin = scale(16)
    local history = self.game.history or {}
    local page_size = 8
    local page_count = math.max(1, math.ceil(#history / page_size))
    self.history_page = math.min(math.max(1, self.history_page), page_count)
    local first = (self.history_page - 1) * page_size + 1

    bb:paintRect(0, 0, w, h, Blitbuffer.COLOR_WHITE)
    self:draw_panel(bb, margin, margin, w - margin * 2, h - margin * 2, Blitbuffer.COLOR_WHITE, true)
    draw_centered(bb, margin + scale(10), margin + scale(14), w - margin * 2 - scale(20), scale(26),
        self.title_face, _("MATCH HISTORY"), Blitbuffer.COLOR_BLACK)
    draw_centered(bb, margin + scale(10), margin + scale(44), w - margin * 2 - scale(20), scale(16),
        self.small_face, string.format("PAGE %d / %d   TAP A HAND FOR DETAILS", self.history_page, page_count), Blitbuffer.COLOR_GRAY_4)

    if self.history_detail then
        local entry = history[self.history_detail]
        if not entry then self.history_detail = nil else
            draw_centered(bb, margin + scale(18), margin + scale(78), w - margin * 2 - scale(36), scale(22),
                self.label_face, entry.type or "HAND REPLAY", Blitbuffer.COLOR_BLACK)
            draw_centered(bb, margin + scale(18), margin + scale(102), w - margin * 2 - scale(36), scale(16),
                self.small_face, entry.winner or entry.detail or "EVENT LOG", Blitbuffer.COLOR_GRAY_4)
            local events = entry.events or {}
            local event_page_size = 10
            local event_page_count = math.max(1, math.ceil(#events / event_page_size))
            self.history_event_page = math.min(math.max(1, self.history_event_page), event_page_count)
            local first_event = (self.history_event_page - 1) * event_page_size + 1
            local last_event = math.min(#events, first_event + event_page_size - 1)
            draw_centered(bb, margin + scale(18), margin + scale(120), w - margin * 2 - scale(36), scale(14), self.tiny_face,
                string.format("EVENTS %d / %d", self.history_event_page, event_page_count), Blitbuffer.COLOR_GRAY_4)
            local row_y, row_h = margin + scale(128), scale(26)
            if #events == 0 then
                draw_centered(bb, margin + scale(16), row_y, w - margin * 2 - scale(32), scale(28), self.small_face,
                    "No replay events were recorded.", Blitbuffer.COLOR_GRAY_4)
            else
                for event_index = first_event, last_event do
                    local event = events[event_index]
                    local text = string.format("%02d  %s", event_index, event.kind or "EVENT")
                    if event.player then text = text .. "  P" .. tostring(event.player) end
                    if event.from then text = text .. "  FROM P" .. tostring(event.from) end
                    if event.tile then text = text .. "  " .. tostring(event.tile) end
                    if event.call then text = text .. "  " .. string.upper(event.call) end
                    if event.rinshan then text = text .. "  RINSHAN" end
                    if event.riichi then text = text .. "  RIICHI" end
                    if event.reason then text = text .. "  " .. tostring(event.reason) end
                    if event.type then text = text .. "  " .. string.upper(event.type) end
                    draw_text(bb, margin + scale(24), row_y + (event_index - first_event) * row_h + scale(17),
                        self.small_face, text, Blitbuffer.COLOR_BLACK)
                end
            end
            self:add_action(bb, margin + scale(12), h - margin - scale(40), scale(72), scale(30),
                "BACK", "history_detail_close", nil, true)
            self:add_action(bb, margin + scale(90), h - margin - scale(40), scale(72), scale(30),
                "PREV", "history_event_prev", nil, false)
            self:add_action(bb, margin + scale(168), h - margin - scale(40), scale(72), scale(30),
                "NEXT", "history_event_next", nil, false)
            return
        end
    end

    local row_y, row_h = margin + scale(76), scale(48)
    if #history == 0 then
        draw_centered(bb, margin + scale(12), row_y, w - margin * 2 - scale(24), scale(30), self.label_face,
            _("No completed hands yet."), Blitbuffer.COLOR_GRAY_4)
    else
        for row = 0, page_size - 1 do
            local entry = history[first + row]
            if not entry then break end
            local y = row_y + row * row_h
            bb:paintRect(margin + scale(12), y, w - margin * 2 - scale(24), row_h - scale(4),
                row % 2 == 0 and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_GRAY)
            local title = string.format("%s%d-%d  %s", entry.round_wind or "", entry.hand_number or 0,
                entry.honba or 0, entry.type or "HAND")
            draw_text(bb, margin + scale(22), y + scale(17), self.label_face, title, Blitbuffer.COLOR_BLACK)
            local detail = entry.winner or entry.detail or ""
            if entry.han then detail = detail .. string.format("  %d HAN / %d FU", entry.han, entry.fu or 0) end
            draw_text(bb, margin + scale(22), y + scale(35), self.small_face, detail, Blitbuffer.COLOR_GRAY_4)
            self.action_hits[#self.action_hits + 1] = {
                x = margin + scale(12), y = y, w = w - margin * 2 - scale(24),
                h = row_h - scale(4), id = "history_view", payload = first + row,
            }
        end
    end
    self:add_action(bb, margin + scale(12), h - margin - scale(40), scale(78), scale(30), _("CLOSE"), "history_close", nil, true)
    self:add_action(bb, margin + scale(98), h - margin - scale(40), scale(78), scale(30), _("PREV"), "history_prev", nil, false)
    self:add_action(bb, margin + scale(184), h - margin - scale(40), scale(78), scale(30), _("NEXT"), "history_next", nil, false)
end

function MahjongScreen:draw_settings(bb)
    local w, h = self.dimen.w, self.dimen.h
    local margin = scale(18)
    bb:paintRect(0, 0, w, h, Blitbuffer.COLOR_WHITE)
    self:draw_panel(bb, margin, margin, w - margin * 2, h - margin * 2, Blitbuffer.COLOR_WHITE, true)
    draw_centered(bb, margin + scale(12), margin + scale(18), w - margin * 2 - scale(24), scale(28),
        self.title_face, _("SETTINGS"), Blitbuffer.COLOR_BLACK)
    draw_centered(bb, margin + scale(12), margin + scale(50), w - margin * 2 - scale(24), scale(16),
        self.small_face, _("ACCESSIBILITY"), Blitbuffer.COLOR_GRAY_4)

    local access_items = {
        { key = "large_text", label = "LARGE TEXT" },
        { key = "high_contrast", label = "HIGH CONTRAST" },
        { key = "slow_bots", label = "SLOW BOTS" },
        { key = "large_tiles", label = "LARGE TILES" },
        { key = "reduced_flicker", label = "LESS FLICKER" },
    }
    local gap, button_w = scale(8), math.floor((w - margin * 2 - scale(36)) / 2)
    local x, y = margin + scale(12), margin + scale(78)
    for index, item in ipairs(access_items) do
        local column = (index - 1) % 2
        local row = math.floor((index - 1) / 2)
        self:add_action(bb, x + column * (button_w + gap), y + row * scale(40), button_w, scale(34), item.label,
            "settings_accessibility", item.key, self.accessibility_options[item.key] == true)
    end

    local action_y = y + scale(124)
    self:add_action(bb, margin + scale(12), action_y, scale(94), scale(34), _("SAVE"), "settings_save", nil, true)
    self:add_action(bb, margin + scale(112), action_y, scale(108), scale(34), _("RESTART"), "settings_restart", nil, false)
    self:add_action(bb, margin + scale(228), action_y, scale(86), scale(34), _("EXIT"), "settings_exit", nil, false)
    self:add_action(bb, w - margin - scale(94), h - margin - scale(40), scale(82), scale(30), _("CLOSE"),
        "settings_close", nil, true)
end

function MahjongScreen:draw_actions(bb, y)
    local game = self.game
    local list = {}
    if game.phase == "round_end" then
        list = { { label = game.round >= (game.max_rounds or 8) - 1 and _("SCORES") or _("NEXT"), id = "next", accent = true },
            { label = _("NEW"), id = "new_game" } }
    elseif game.phase == "match_end" then
        list = { { label = _("NEW"), id = "new_game", accent = true }, { label = _("CLOSE"), id = "close" } }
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
        if game.players[1] and game.players[1].riichi then return end
        if self.choosing_kan then
            list = {}
            for _, t in ipairs(game:concealed_kan_options(1)) do list[#list + 1] = { label = t.kind, id = "concealed_kan", payload = t, accent = true } end
            list[#list + 1] = { label = "BACK", id = "kan_back" }
        else
            if game:can_kyuushu(1) then
                list[#list + 1] = { label = "KYUUSHU", id = "kyuushu", accent = true }
            end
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

function MahjongScreen:draw_feedback(bb, x, y, w)
    if not self.feedback_text or self.feedback_until <= os.clock() then return end
    local h = scale(24)
    bb:paintRect(x, y, w, h, Blitbuffer.COLOR_BLACK)
    paint_outline(bb, x, y, w, h, Blitbuffer.COLOR_WHITE, scale(1))
    draw_centered(bb, x + scale(4), y + scale(2), w - scale(8), h - scale(4), self.label_face,
        self.feedback_text, Blitbuffer.COLOR_WHITE)
end

function MahjongScreen:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local w, h = self.dimen.w, self.dimen.h
    -- Re-read dimensions on every full paint.  KOReader can change the
    -- viewport after rotation, a document-mode switch, or screensaver wake.
    local screen_w, screen_h = Screen:getWidth(), Screen:getHeight()
    if screen_w ~= self.dimen.w or screen_h ~= self.dimen.h then
        self.dimen.w, self.dimen.h = screen_w, screen_h
        w, h = screen_w, screen_h
        self:apply_accessibility()
    end
    self.tile_hits, self.action_hits = {}, {}
    bb:paintRect(x, y, w, h, Blitbuffer.COLOR_WHITE)
    if self.setup_open then self:draw_setup(bb); return end
    if self.guide_open then self:draw_guide(bb); return end
    if self.settings_open then self:draw_settings(bb); return end
    if self.history_open then self:draw_history(bb); return end
    if self.game and self.game.phase == "match_end" then self:draw_match_end(bb); return end

    local margin, header_h = scale(8), scale(36)
    local table_y, table_h = header_h + margin, h - header_h - margin * 2
    self:draw_panel(bb, margin, scale(4), w - margin * 2, header_h, Blitbuffer.COLOR_WHITE, true)
    local game = self.game
    -- A bounded wall card keeps the remaining-tile count readable on narrow
    -- Kindle screens instead of letting a long header string clip.
    local wall_w = math.min(scale(104), math.floor(w * .28))
    local wall_x = w - margin - wall_w
    self:draw_panel(bb, wall_x, scale(8), wall_w, scale(25), Blitbuffer.COLOR_WHITE, false)
    draw_centered(bb, wall_x + scale(2), scale(9), wall_w - scale(4), scale(22), self.small_face,
        string.format("WALL %02d", #game.wall), Blitbuffer.COLOR_BLACK)
    -- Keep the global controls inside the header; the title is intentionally
    -- omitted so the Kindle header stays uncluttered.
    local top_gap = scale(3)
    local controls_x = margin + scale(8)
    local controls_w = wall_x - controls_x - scale(4)
    local top_bw = math.max(scale(30), math.floor((controls_w - top_gap * 2) / 3))
    if top_bw * 3 + top_gap * 2 > controls_w then
        top_bw = math.max(scale(1), math.floor((controls_w - top_gap * 2) / 3))
    end
    self:add_action(bb, controls_x, scale(9), top_bw, scale(24), _("YAKU"), "guide", nil, false)
    self:add_action(bb, controls_x + top_bw + top_gap, scale(9), top_bw, scale(24), _("HIST"), "history", nil, false)
    self:add_action(bb, controls_x + (top_bw + top_gap) * 2, scale(9), top_bw, scale(24), _("SETTINGS"), "settings", nil, false)
    self:draw_table_felt(bb, margin, table_y, w - margin * 2, table_h)

    -- Score strip. Seat winds use large plaques instead of tiny prefixes.
    for i, player in ipairs(game.players) do
        local col_w = math.floor((w - margin * 2) / (game.player_count or 4))
        local sx = margin + (i - 1) * col_w
        local active = i == game.current
        self:draw_panel(bb, sx, table_y + scale(3), col_w - scale(3), scale(46),
            active and Blitbuffer.COLOR_GRAY_4 or Blitbuffer.COLOR_WHITE, false)
        local tint = active and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK
        local wind_w = math.min(scale(40), math.floor(col_w * .30))
        paint_outline(bb, sx + scale(3), table_y + scale(8), wind_w, scale(30), tint, scale(1))
        draw_centered(bb, sx + scale(4), table_y + scale(9), wind_w - scale(2), scale(27), self.wind_face, player.wind, tint)
        local info_x, info_w = sx + wind_w + scale(7), col_w - wind_w - scale(12)
        draw_centered(bb, info_x, table_y + scale(10), info_w, scale(10), self.small_face, player.name, tint)
        draw_centered(bb, info_x, table_y + scale(24), info_w, scale(10), self.small_face,
            string.format("%d", player.score), tint)
        if game.exhaustive then
            local ready = game.exhaustive.tenpai[i]
            local delta = game.exhaustive.deltas[i]
            local status = (ready and "TENPAI " or "NOTEN ") .. string.format("%+d", delta)
            draw_centered(bb, info_x, table_y + scale(37), info_w, scale(7), self.tiny_face, status, tint)
        end
    end

    local player = game.players[1]
    local selected_kind = self.selected_discard and player.hand[self.selected_discard] and player.hand[self.selected_discard].kind or nil
    local tile_min = self.accessibility_options.large_tiles and scale(30) or scale(28)
    local hand_tw = math.max(tile_min, math.floor((w - margin * 2 - scale(26)) / 14))
    local hand_step = hand_tw + scale(2)
    local hand_th = math.floor(hand_tw * 1.55)
    local mini_tw, mini_th = math.max(scale(16), math.floor(hand_tw * .60)), math.max(scale(24), math.floor(hand_th * .60))
    local river_y = table_y + scale(70)
    local action_y = tonumber(h - margin - hand_th - scale(38)) or h

    -- Opponent backs and rivers.
    local top = game.players[3]
    self:draw_opponent_hand(bb, top, "top", margin, table_y, w, mini_tw, mini_th, game)
    local left, right = game.players[4], game.players[2]
    self:draw_opponent_hand(bb, left, "left", margin, table_y, w, mini_tw, mini_th, game)
    self:draw_opponent_hand(bb, right, "right", margin, table_y, w, mini_tw, mini_th, game)
    if top then self:draw_river(bb, top, w / 2 - mini_tw * 3, table_y + mini_th + scale(60), 6, mini_tw, mini_th, selected_kind) end
    if left then self:draw_river(bb, left, margin + mini_th + scale(8), river_y + scale(32), 3, mini_tw, mini_th, selected_kind) end
    if right then self:draw_river(bb, right, w - margin - mini_th - mini_tw * 3 - scale(8), river_y + scale(32), 3, mini_tw, mini_th, selected_kind) end
    self:draw_river(bb, game.players[1], w / 2 - mini_tw * 3, action_y - mini_th * 3 - scale(8), 6, mini_tw, mini_th, selected_kind)
    self:draw_seat_winds(bb, game, margin, table_y, table_h, w, mini_tw, mini_th, river_y, action_y)

    -- Center dashboard: each status element has a dedicated row.  The old
    -- compact card placed tenpai, ren, and the turn message on top of one
    -- another on smaller Kindle viewports.
    local cx, cy, cw, ch = math.floor(w * .35), math.floor(h * .39), math.floor(w * .30), scale(150)
    self:draw_panel(bb, cx, cy, cw, ch, Blitbuffer.COLOR_WHITE, true)
    local round_label = game.round_wind .. " " .. ((game.round % 4) + 1)
    if (game.honba or 0) > 0 then round_label = round_label .. "  " .. game.honba .. " HONBA" end
    draw_centered(bb, cx + scale(10), cy + scale(7), cw - scale(20), scale(12), self.small_face,
        round_label, Blitbuffer.COLOR_BLACK)
    local dora_w, dora_h = mini_tw + scale(2), mini_th + scale(3)
    local indicators = game.dora_indicators or { game.dora_indicator }
    local dora_row_w = #indicators * dora_w + math.max(0, #indicators - 1) * scale(2)
    local dora_x = cx + math.floor((cw - dora_row_w) / 2)
    for i, indicator in ipairs(indicators) do
        self:draw_tile(bb, indicator, dora_x + (i - 1) * (dora_w + scale(2)), cy + scale(24), dora_w, dora_h, false, false)
    end
    if not self.selected_discard then
        self:draw_ren_indicator(bb, game, cx + scale(10), cy + scale(56), cw - scale(20))
    end
    self:draw_tenpai_info(bb, game, cx, cy + (self.selected_discard and scale(64) or scale(70)), cw, scale(70))
    local center_message = self.selected_discard and "" or tostring(game.message or "")
    if #center_message > 30 then center_message = center_message:sub(1, 27) .. "..." end
    draw_centered(bb, cx + scale(5), cy + scale(104), cw - scale(10), scale(13), self.tiny_face,
        center_message, Blitbuffer.COLOR_GRAY_4)

    -- Player hand. Reserve space for the separated draw and any open melds so
    -- the right-most tile never crosses the screen edge.
    local draw_gap = (game.current == 1 and game.drawn_tile and player.hand[#player.hand] == game.drawn_tile) and scale(8) or 0
    local meld_w = 0
    for _, meld in ipairs(player.melds) do meld_w = meld_w + #meld.tiles * (mini_tw + scale(1)) + scale(5) end
    local meld_gap = scale(4)
    local board_w = w - margin * 2
    local tile_count = math.max(1, #player.hand)
    local available = board_w - meld_w - meld_gap - draw_gap
    local fit_tw = math.floor((available + scale(2)) / tile_count) - scale(2)
    if self.accessibility_options.large_tiles and tile_count > 1 then
        -- Make the faces genuinely larger while using a small horizontal
        -- overlap so all fourteen tiles still fit on the Kindle screen.
        hand_tw = math.max(scale(24), math.floor(math.max(scale(24), fit_tw) * 1.12))
        hand_step = math.floor((available - hand_tw) / (tile_count - 1))
        if hand_step < scale(18) then
            hand_tw = math.max(scale(24), fit_tw)
            hand_step = hand_tw + scale(2)
        end
    else
        hand_tw = math.max(scale(24), fit_tw)
        hand_step = hand_tw + scale(2)
    end
    hand_th = math.floor(hand_tw * 1.55)
    local hand_w = (tile_count - 1) * hand_step + hand_tw + draw_gap
    local hand_x = margin + math.max(0, math.floor((board_w - hand_w - meld_w - meld_gap) / 2))
    local hand_y = h - margin - hand_th
    action_y = hand_y - scale(38)
    local legal_riichi = {}
    if self.riichi_armed then for _, pos in ipairs(Game.riichi_discards(player.hand, #player.melds)) do legal_riichi[pos] = true end end
    for index, t in ipairs(player.hand) do
        local tx = hand_x + (index - 1) * hand_step
        if draw_gap > 0 and t == game.drawn_tile then tx = tx + draw_gap end
        local selected = self.selected_discard == index
        self:draw_tile(bb, t, tx, hand_y, hand_tw, hand_th, false,
            selected or legal_riichi[index] or (player.riichi and t == game.drawn_tile))
        if game.phase == "human_discard" then self.tile_hits[#self.tile_hits + 1] = { x = tx, y = hand_y, w = hand_tw, h = hand_th, index = index } end
    end
    self:draw_melds(bb, player, hand_x + hand_w + scale(4), hand_y + scale(12), mini_tw, mini_th, game)
    self:draw_riichi_indicators(bb, game, margin, table_y, river_y, w, mini_tw, mini_th, action_y)
    self:draw_actions(bb, action_y)
    if self.score_popup and game.winner then self:draw_score_popup(bb) end
end

function MahjongScreen:onTap(_, ges)
    if not (ges and ges.pos) then return false end
    -- Some Kindle builds do not broadcast a Resume event to fullscreen
    -- widgets after the screensaver closes.  Treat the first touch as a
    -- wake-up as well, so the game cannot remain paused indefinitely.
    if self.suspended then self:onResume() end
    local pos = ges.pos
    if self.score_popup then
        for i = #self.action_hits, 1, -1 do
            local hit = self.action_hits[i]
            if hit.id == "score_close" and in_rect(pos, hit) then
                self:handle_action(hit.id, hit.payload)
                return true
            end
        end
        return true
    end
    for i = #self.action_hits, 1, -1 do
        local hit = self.action_hits[i]
        if in_rect(pos, hit) then self:handle_action(hit.id, hit.payload); return true end
    end
    if not self.guide_open then
        for i = #self.tile_hits, 1, -1 do
            local hit = self.tile_hits[i]
            if in_rect(pos, hit) then self:discard_human(hit.index); return true end
        end
    end
    return true
end

function MahjongScreen:handle_action(id, payload)
    local game = self.game
    if id == "setup_diff" then
        self.bot_difficulties[payload.bot] = payload.difficulty
    elseif id == "setup_rule" then
        self.rule_options[payload] = not self.rule_options[payload]
    elseif id == "setup_length" then
        self.rule_options.match_length = payload
    elseif id == "setup_players" then
        self.rule_options.player_count = payload
    elseif id == "settings_accessibility" then
        self.accessibility_options[payload] = not self.accessibility_options[payload]
        self:apply_accessibility()
    elseif id == "setup_start" then
        self.game = Game.new(nil, { "human", self.bot_difficulties[1], self.bot_difficulties[2], self.bot_difficulties[3] }, self.rule_options)
        self.game.accessibility = self.accessibility_options
        self.setup_open = false
        self:schedule_flow(0.1)
        self:refresh()
        return
    elseif id == "save" then
        self:save_game()
        game.message = _("Game saved.")
    elseif id == "settings_save" then
        self:save_game()
        if game then game.message = _("Game saved.") end
    elseif id == "settings_restart" then
        self:start_new_game()
        return
    elseif id == "settings_exit" then
        self:exit_game()
        return
    elseif id == "new_game" then
        self:start_new_game()
        return
    elseif id == "setup_exit" then self:exit_game(); return
    elseif id == "guide" then self.guide_open = true
    elseif id == "guide_close" then self.guide_open = false
    elseif id == "guide_page" then self.guide_page = payload
    elseif id == "settings" then self.settings_open = true
    elseif id == "settings_close" then self.settings_open = false
    elseif id == "history" then self.history_open = true; self.history_page = 1; self.history_detail = nil; self.history_event_page = 1
    elseif id == "history_close" then self.history_open = false
    elseif id == "history_view" then self.history_detail = payload; self.history_event_page = 1
    elseif id == "history_detail_close" then self.history_detail = nil
    elseif id == "history_event_prev" then self.history_event_page = math.max(1, self.history_event_page - 1)
    elseif id == "history_event_next" then
        local entry = game.history and game.history[self.history_detail]
        local event_count = entry and #(entry.events or {}) or 0
        local event_pages = math.max(1, math.ceil(event_count / 10))
        self.history_event_page = math.min(event_pages, self.history_event_page + 1)
    elseif id == "history_prev" then self.history_page = math.max(1, self.history_page - 1)
    elseif id == "history_next" then
        local page_count = math.max(1, math.ceil(#(game.history or {}) / 8))
        self.history_page = math.min(page_count, self.history_page + 1)
    elseif id == "close" or id == "exit" then self:exit_game(); return
    elseif id == "next" then self:next_round(); return
    elseif id == "ron" then self:call_ron(); return
    elseif id == "pass_ron" then self:pass_ron(); return
    elseif id == "pass_call" then
        local discarder = self.pending_call.discarder
        local discarded = self.pending_call.tile
        self.pending_call = nil
        self:continue_after_call_pass(discarded, discarder)
    elseif id == "chi" then
        if #self.pending_call.chi == 1 then self:claim_call("chi", self.pending_call.chi[1]) else self.choosing_chi = true end
    elseif id == "chi_pick" then self:claim_call("chi", payload)
    elseif id == "chi_back" then self.choosing_chi = false
    elseif id == "pon" then self:claim_call("pon")
    elseif id == "open_kan" then self:claim_call("kan")
    elseif id == "tsumo" then
        local yaku = game:can_tsumo(1)
        if #yaku > 0 then
            game:finish_win(1, nil, yaku)
            game.message = _("You win by TSUMO")
            self.score_popup = true
        end
    elseif id == "kyuushu" then
        if game:can_kyuushu(1) then
            game:finish_abortive_draw("Kyuushu Kyuuhai")
            game.message = _("Abortive draw: KYUUSHU KYUUHAI")
        end
    elseif id == "score_close" then self.score_popup = false
    elseif id == "riichi" then
        self.riichi_armed = not self.riichi_armed
        self.selected_discard = nil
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

function KoMahjong:load_saved_game()
    local function read_save(path)
        local file = io.open(path, "r")
        if not file then return nil end
        file:close()
        local chunk = loadfile(path)
        if not chunk then return nil end
        local ok, data = pcall(chunk)
        if not ok then return nil end
        return Game.from_data(data)
    end
    local saved = read_save(SAVE_PATH)
    if saved then return saved end
    -- Recover the last complete generation when the primary file was cut off
    -- by a screensaver, battery loss, or a filesystem error.
    saved = read_save(SAVE_BACKUP_PATH)
    if saved then
        pcall(os.remove, SAVE_PATH)
        pcall(os.rename, SAVE_BACKUP_PATH, SAVE_PATH)
    end
    return saved
end

function KoMahjong:show_game()
    if self.screen then
        if self.screen.suspended then
            self.screen:onResume()
            return
        end
        if not self.screen.closed and not self.screen.exiting then return end
        self.screen = nil
    end
    local saved_game = self:load_saved_game()
    if saved_game and saved_game.phase == "match_end" then saved_game = nil end
    local active_game = saved_game or Game.new(nil, { "human", "normal", "normal", "normal" })
    local accessibility_options = saved_game and saved_game.accessibility or {
        large_text = false, high_contrast = false, slow_bots = false,
        large_tiles = false, reduced_flicker = false,
    }
    self.screen = MahjongScreen:new{
        plugin = self,
        game = active_game,
        setup_open = saved_game == nil,
        bot_difficulties = { "normal", "normal", "normal" },
        rule_options = { aka_dora = true, kuitan = false, kiriage_mangan = false, match_length = "south", player_count = 4 },
        accessibility_options = accessibility_options,
    }
    UIManager:show(self.screen)
    if saved_game then
        if saved_game.phase == "draw" or saved_game.phase == "bot" then
            self.screen:schedule_flow(0.15)
        elseif saved_game.phase == "human_discard" and saved_game.current == 1
            and saved_game.players[1] and saved_game.players[1].riichi then
            -- A screensaver can occur after the draw but before the delayed
            -- automatic riichi discard. Resume that locked turn directly.
            UIManager:scheduleIn(0.15, function()
                if self.screen and not self.screen.closed then self.screen:auto_riichi_discard() end
            end)
        elseif saved_game.phase == "resolve" and saved_game.last_discard and saved_game.last_discarder then
            self.screen:after_discard(saved_game.last_discard, saved_game.last_discarder)
        end
    end
end

function KoMahjong:onScreenClosed()
    self.screen = nil
end

return KoMahjong
