-- Core Riichi Mahjong rules for the KOReader KoMahjong plugin.
-- This module has no KOReader UI dependencies and can be tested in a Lua REPL.

local Game = {}
Game.__index = Game

local SUITED = { m = true, p = true, s = true }
local HONORS = { "E", "S", "W", "N", "WD", "GD", "RD" }
local WINDS = { "E", "S", "W", "N" }
local KINDS = {}
local INDEX = {}

for _, suit in ipairs({ "m", "p", "s" }) do
    for n = 1, 9 do
        KINDS[#KINDS + 1] = suit .. n
    end
end
for _, honor in ipairs(HONORS) do
    KINDS[#KINDS + 1] = honor
end
for i, kind in ipairs(KINDS) do
    INDEX[kind] = i
end

local function kind_suit(kind)
    local suit = kind:sub(1, 1)
    return SUITED[suit] and suit or "z"
end

local function kind_rank(kind)
    local suit = kind_suit(kind)
    return suit == "z" and 0 or tonumber(kind:sub(2))
end

local function tile(kind, id)
    return { kind = kind, id = id or kind }
end

local function copy_tile(source)
    return tile(source.kind, source.id)
end

local function same(a, b)
    return a and b and a.kind == b.kind
end

local function sort_tiles(tiles)
    table.sort(tiles, function(a, b) return INDEX[a.kind] < INDEX[b.kind] end)
end

local function shuffled(list)
    for i = #list, 2, -1 do
        local j = math.random(i)
        list[i], list[j] = list[j], list[i]
    end
end

local function shallow_copy(list)
    local result = {}
    for i, value in ipairs(list) do result[i] = value end
    return result
end

local function remove_kind(list, wanted)
    for i, held in ipairs(list) do
        if same(held, wanted) then
            return table.remove(list, i)
        end
    end
    return nil
end

local function count_kinds(tiles)
    local counts = {}
    for i = 1, #KINDS do counts[i] = 0 end
    for _, t in ipairs(tiles) do
        counts[INDEX[t.kind]] = counts[INDEX[t.kind]] + 1
    end
    return counts
end

local function count_key(counts)
    return table.concat(counts, ",")
end

local function meldable(counts, cache)
    local key = count_key(counts)
    if cache[key] ~= nil then return cache[key] end
    local first
    for i = 1, 34 do
        if counts[i] > 0 then first = i; break end
    end
    if not first then cache[key] = true; return true end

    if counts[first] >= 3 then
        counts[first] = counts[first] - 3
        if meldable(counts, cache) then
            counts[first] = counts[first] + 3
            cache[key] = true
            return true
        end
        counts[first] = counts[first] + 3
    end

    -- m/p/s each occupy an adjacent run of 9 indices.
    local suit_pos = (first - 1) % 9
    if first <= 27 and suit_pos <= 6 and counts[first + 1] > 0 and counts[first + 2] > 0 then
        counts[first] = counts[first] - 1
        counts[first + 1] = counts[first + 1] - 1
        counts[first + 2] = counts[first + 2] - 1
        if meldable(counts, cache) then
            counts[first] = counts[first] + 1
            counts[first + 1] = counts[first + 1] + 1
            counts[first + 2] = counts[first + 2] + 1
            cache[key] = true
            return true
        end
        counts[first] = counts[first] + 1
        counts[first + 1] = counts[first + 1] + 1
        counts[first + 2] = counts[first + 2] + 1
    end
    cache[key] = false
    return false
end

local function standard_hand(tiles, meld_count)
    if #tiles ~= 14 - 3 * meld_count then return false end
    local counts = count_kinds(tiles)
    for pair = 1, 34 do
        if counts[pair] >= 2 then
            counts[pair] = counts[pair] - 2
            if meldable(counts, {}) then
                counts[pair] = counts[pair] + 2
                return true
            end
            counts[pair] = counts[pair] + 2
        end
    end
    return false
end

local function seven_pairs(tiles)
    if #tiles ~= 14 then return false end
    local counts, pairs = count_kinds(tiles), 0
    for i = 1, 34 do if counts[i] == 2 then pairs = pairs + 1 end end
    return pairs == 7
end

local function thirteen_orphans(tiles)
    if #tiles ~= 14 then return false end
    local required = { 1, 9, 10, 18, 19, 27, 28, 29, 30, 31, 32, 33, 34 }
    local needed, counts = {}, count_kinds(tiles)
    for _, i in ipairs(required) do needed[i] = true end
    local pair = false
    for i = 1, 34 do
        if needed[i] then
            if counts[i] < 1 then return false end
            if counts[i] >= 2 then pair = true end
        elseif counts[i] > 0 then
            return false
        end
    end
    return pair
end

local function complete_hand(tiles, meld_count)
    meld_count = meld_count or 0
    return standard_hand(tiles, meld_count)
        or (meld_count == 0 and seven_pairs(tiles))
        or (meld_count == 0 and thirteen_orphans(tiles))
end

local function winning_tiles(tiles, meld_count)
    local result, counts = {}, count_kinds(tiles)
    if #tiles % 3 ~= 1 then return result end
    for i, kind in ipairs(KINDS) do
        if counts[i] < 4 then
            local candidate = tile(kind)
            local copy = shallow_copy(tiles)
            copy[#copy + 1] = candidate
            if complete_hand(copy, meld_count or 0) then result[#result + 1] = candidate end
        end
    end
    return result
end

local function riichi_discards(hand, meld_count)
    meld_count = meld_count or 0
    if #hand ~= 14 - 3 * meld_count then return {} end
    local result = {}
    for index = 1, #hand do
        local rest = {}
        for i, t in ipairs(hand) do if i ~= index then rest[#rest + 1] = t end end
        if #winning_tiles(rest, meld_count) > 0 then result[#result + 1] = index end
    end
    return result
end

local function is_terminal_or_honor(t)
    local suit, rank = kind_suit(t.kind), kind_rank(t.kind)
    return suit == "z" or rank == 1 or rank == 9
end

local function all_triplets(tiles)
    local counts = count_kinds(tiles)
    for pair = 1, 34 do
        if counts[pair] == 2 then
            counts[pair] = 0
            local valid = true
            for i = 1, 34 do
                if counts[i] ~= 0 and counts[i] ~= 3 then valid = false; break end
            end
            counts[pair] = 2
            if valid then return true end
        end
    end
    return false
end

local function next_dora(indicator)
    local suit, rank = kind_suit(indicator.kind), kind_rank(indicator.kind)
    if suit ~= "z" then return tile(suit .. ((rank % 9) + 1)) end
    local wind = { E = "S", S = "W", W = "N", N = "E" }
    local dragon = { WD = "GD", GD = "RD", RD = "WD" }
    return tile(wind[indicator.kind] or dragon[indicator.kind])
end

local function hand_yaku(tiles, melds, riichi, tsumo, seat_wind, round_wind, dora_indicators)
    melds = melds or {}
    if not complete_hand(tiles, #melds) then return {} end
    if #melds == 0 and thirteen_orphans(tiles) then return { { name = "Thirteen Orphans", han = 13 } } end

    local open, all = false, shallow_copy(tiles)
    for _, meld in ipairs(melds) do
        if meld.open then open = true end
        for _, t in ipairs(meld.tiles) do all[#all + 1] = t end
    end
    local yaku = {}
    local function add(name, han) yaku[#yaku + 1] = { name = name, han = han } end
    if riichi and not open then add("Riichi", 1) end
    if tsumo and not open then add("Menzen Tsumo", 1) end
    if #melds == 0 and seven_pairs(tiles) then add("Seven Pairs", 2) end

    local simple = true
    for _, t in ipairs(all) do if is_terminal_or_honor(t) then simple = false; break end end
    if simple then add("All Simples", 1) end
    local triplet_melds = true
    for _, meld in ipairs(melds) do if meld.kind == "chi" then triplet_melds = false; break end end
    if triplet_melds and all_triplets(tiles) then add("All Triplets", 2) end

    local counts = count_kinds(all)
    local value = { "WD", "GD", "RD", seat_wind, round_wind }
    local seen = {}
    for _, kind in ipairs(value) do
        if not seen[kind] and counts[INDEX[kind]] >= 3 then
            local name, han = "Value Tile", 1
            if kind == "WD" then name = "White Dragon"
            elseif kind == "GD" then name = "Green Dragon"
            elseif kind == "RD" then name = "Red Dragon"
            elseif kind == seat_wind and kind == round_wind then name, han = "Double Wind", 2
            elseif kind == seat_wind then name = "Seat Wind"
            else name = "Round Wind" end
            add(name, han)
        end
        seen[kind] = true
    end

    local suits, honors = {}, false
    for _, t in ipairs(all) do
        local suit = kind_suit(t.kind)
        if suit == "z" then honors = true else suits[suit] = true end
    end
    local suit_count = 0
    for _ in pairs(suits) do suit_count = suit_count + 1 end
    if suit_count == 1 then add(honors and "Half Flush" or "Full Flush", honors and (open and 2 or 3) or (open and 5 or 6)) end
    local terminals = true
    for _, t in ipairs(all) do if not is_terminal_or_honor(t) then terminals = false; break end end
    if terminals then add("All Terminals & Honors", 2) end

    if #yaku > 0 and dora_indicators then
        -- Accept a single indicator as well as the expanded kan-dora list.
        local indicators = dora_indicators.kind and { dora_indicators } or dora_indicators
        local amount = 0
        for _, indicator in ipairs(indicators) do
            local dora = next_dora(indicator)
            for _, t in ipairs(all) do if same(t, dora) then amount = amount + 1 end end
        end
        if amount > 0 then add("Dora x" .. amount, amount) end
    end
    return yaku
end

local function ceil100(value)
    return math.ceil(value / 100) * 100
end

local function payments(han, dealer, tsumo)
    local base
    if han >= 13 then base = 8000
    elseif han >= 11 then base = 6000
    elseif han >= 8 then base = 4000
    elseif han >= 6 then base = 3000
    elseif han >= 5 then base = 2000
    else base = math.min(2000, 30 * (2 ^ (han + 2))) end
    if not tsumo then
        local ron = ceil100(base * (dealer and 6 or 4))
        return ron, ron
    end
    if dealer then return ceil100(base * 2), ceil100(base * 2) end
    return ceil100(base), ceil100(base * 2)
end

local function make_wall()
    local wall, serial = {}, 0
    for _, kind in ipairs(KINDS) do
        for _ = 1, 4 do
            serial = serial + 1
            wall[#wall + 1] = tile(kind, serial)
        end
    end
    shuffled(wall)
    return wall
end

local function make_player(name, wind, score, difficulty)
    return { name = name, wind = wind, score = score or 25000, difficulty = difficulty or "normal",
        hand = {}, discards = {}, melds = {}, riichi = false }
end

function Game.new(names, difficulties)
    local self = setmetatable({}, Game)
    self.names = names or { "Player", "Kumo", "Hoshi", "Oni" }
    self.difficulties = difficulties or { "human", "normal", "normal", "normal" }
    self.scores = { 25000, 25000, 25000, 25000 }
    self.round = 0
    self.riichi_pot = 0
    self:start_round()
    return self
end

function Game:start_round()
    self.wall = make_wall()
    self.dead_wall = {}
    for _ = 1, 14 do self.dead_wall[#self.dead_wall + 1] = table.remove(self.wall) end
    -- Keep indicators and replacement draws separate so a kan never consumes
    -- an unrevealed dora tile. The first indicator starts face-up; each kan
    -- reveals the next entry from the pool.
    self.dora_indicators = { self.dead_wall[5] }
    self.kan_dora_pool = { self.dead_wall[7], self.dead_wall[9], self.dead_wall[11], self.dead_wall[13] }
    self.rinshan_tiles = { self.dead_wall[14], self.dead_wall[12], self.dead_wall[10], self.dead_wall[8] }
    self.dora_indicator = self.dora_indicators[1] -- compatibility for older UI code
    self.kan_count, self.rinshan_drawn = 0, 0
    self.round_wind = WINDS[math.min(math.floor(self.round / 4) + 1, 4)]
    self.players = {}
    for i = 1, 4 do
        local wind_index = ((i - 1 - self.round) % 4) + 1
        self.players[i] = make_player(self.names[i], WINDS[wind_index], self.scores[i], self.difficulties[i])
    end
    for _ = 1, 13 do
        for _, player in ipairs(self.players) do player.hand[#player.hand + 1] = table.remove(self.wall) end
    end
    for _, player in ipairs(self.players) do sort_tiles(player.hand) end
    self.current = (self.round % 4) + 1
    self.drawn_tile, self.last_discard, self.winner, self.exhaustive = nil, nil, nil, nil
    self.phase = "draw"
    self.message = "Round begins"
end

function Game:next_round()
    self.round = self.round + 1
    if self.round >= 8 then self.phase = "match_end"; return false end
    self:start_round()
    return true
end

function Game:expected_hand(player)
    return 14 - 3 * #player.melds
end

function Game:draw_turn()
    if #self.wall == 0 then self:finish_exhaustive_draw(); return nil end
    self.drawn_tile = table.remove(self.wall)
    local player = self.players[self.current]
    player.hand[#player.hand + 1] = self.drawn_tile -- leave at right until a discard.
    self.phase = self.current == 1 and "human_discard" or "bot"
    self.message = player.name .. " draws"
    return self.drawn_tile
end

function Game:discard(index, declare_riichi)
    local player = self.players[self.current]
    if #player.hand ~= self:expected_hand(player) or not player.hand[index] then return nil, "Draw before discarding." end
    if player.riichi and player.hand[index] ~= self.drawn_tile then return nil, "After riichi, discard the drawn tile." end
    if declare_riichi then
        local legal, open = riichi_discards(player.hand, #player.melds), false
        for _, meld in ipairs(player.melds) do if meld.open then open = true end end
        local allowed = false
        for _, pos in ipairs(legal) do if pos == index then allowed = true end end
        if open or not allowed or player.score < 1000 then return nil, "That cannot declare riichi." end
        player.riichi = true
        player.score = player.score - 1000
        self.riichi_pot = self.riichi_pot + 1000
    end
    local discarded = table.remove(player.hand, index)
    sort_tiles(player.hand)
    player.discards[#player.discards + 1] = discarded
    self.drawn_tile, self.last_discard = nil, discarded
    self.phase = "resolve"
    self.message = player.name .. " discards " .. discarded.kind
    return discarded
end

function Game:can_tsumo(player_index)
    local player = self.players[player_index]
    return hand_yaku(player.hand, player.melds, player.riichi, true, player.wind, self.round_wind, self.dora_indicators)
end

function Game:can_ron(player_index, discarded)
    local player = self.players[player_index]
    for _, t in ipairs(player.discards) do if same(t, discarded) then return {} end end -- permanent furiten
    local tiles = shallow_copy(player.hand)
    tiles[#tiles + 1] = discarded
    return hand_yaku(tiles, player.melds, player.riichi, false, player.wind, self.round_wind, self.dora_indicators)
end

function Game:ron_candidate(discarded, discarder)
    for offset = 1, 3 do
        local player_index = ((discarder - 1 + offset) % 4) + 1
        local yaku = self:can_ron(player_index, discarded)
        if #yaku > 0 then return player_index, yaku end
    end
    return nil, nil
end

function Game:chi_options(player_index, discarded, discarder)
    local player = self.players[player_index]
    if player.riichi or player_index ~= (discarder % 4) + 1 or kind_suit(discarded.kind) == "z" then return {} end
    local result, rank, suit = {}, kind_rank(discarded.kind), kind_suit(discarded.kind)
    for start = rank - 2, rank do
        if start >= 1 and start <= 7 then
            local meld = { tile(suit .. start), tile(suit .. (start + 1)), tile(suit .. (start + 2)) }
            local needed, available = {}, shallow_copy(player.hand)
            local removed = false
            for _, t in ipairs(meld) do
                if not removed and same(t, discarded) then removed = true else needed[#needed + 1] = t end
            end
            local valid = true
            for _, needed_tile in ipairs(needed) do
                if not remove_kind(available, needed_tile) then valid = false; break end
            end
            if valid then result[#result + 1] = meld end
        end
    end
    return result
end

function Game:can_pon(player_index, discarded)
    local player, count = self.players[player_index], 0
    if player.riichi then return false end
    for _, t in ipairs(player.hand) do if same(t, discarded) then count = count + 1 end end
    return count >= 2
end

function Game:can_open_kan(player_index, discarded)
    local player, count = self.players[player_index], 0
    if player.riichi or #self.wall == 0 or self.kan_count >= 4
        or not self.kan_dora_pool[self.kan_count + 1]
        or not self.rinshan_tiles[self.kan_count + 1] then return false end
    for _, t in ipairs(player.hand) do if same(t, discarded) then count = count + 1 end end
    return count >= 3
end

function Game:concealed_kan_options(player_index)
    local player = self.players[player_index]
    if player.riichi or #self.wall == 0 or self.kan_count >= 4 or #player.melds >= 4
        or not self.kan_dora_pool[self.kan_count + 1]
        or not self.rinshan_tiles[self.kan_count + 1] then return {} end
    local counts, result = {}, {}
    for _, t in ipairs(player.hand) do counts[t.kind] = (counts[t.kind] or 0) + 1 end
    for kind, count in pairs(counts) do if count == 4 then result[#result + 1] = tile(kind) end end
    sort_tiles(result)
    return result
end

function Game:claim_discard(player_index, discarder, discarded, kind, chi_meld)
    local player, meld_tiles = self.players[player_index], nil
    if kind == "chi" then
        local legal = self:chi_options(player_index, discarded, discarder)
        for _, meld in ipairs(legal) do
            local match = true
            for i = 1, 3 do if meld[i].kind ~= chi_meld[i].kind then match = false end end
            if match then meld_tiles = meld; break end
        end
    elseif kind == "pon" and self:can_pon(player_index, discarded) then
        meld_tiles = { copy_tile(discarded), copy_tile(discarded), copy_tile(discarded) }
    elseif kind == "kan" and self:can_open_kan(player_index, discarded) then
        meld_tiles = { copy_tile(discarded), copy_tile(discarded), copy_tile(discarded), copy_tile(discarded) }
    end
    if not meld_tiles then return nil, "Illegal call." end
    local skipped = false
    for _, required in ipairs(meld_tiles) do
        if not skipped and same(required, discarded) then skipped = true else remove_kind(player.hand, required) end
    end
    local river = self.players[discarder].discards
    if river[#river] and same(river[#river], discarded) then table.remove(river) end
    local meld = { kind = kind, tiles = meld_tiles, from = discarder, open = true }
    player.melds[#player.melds + 1] = meld
    if kind == "kan" then self:reveal_kan_dora() end
    sort_tiles(player.hand)
    self.current, self.drawn_tile = player_index, nil
    self.phase = "human_discard"
    return meld
end

function Game:declare_concealed_kan(player_index, selected)
    if player_index ~= self.current then return nil, "Not your turn." end
    local legal = false
    for _, t in ipairs(self:concealed_kan_options(player_index)) do if same(t, selected) then legal = true end end
    if not legal then return nil, "Illegal concealed kan." end
    local player = self.players[player_index]
    for _ = 1, 4 do remove_kind(player.hand, selected) end
    sort_tiles(player.hand)
    local meld = { kind = "kan", tiles = { copy_tile(selected), copy_tile(selected), copy_tile(selected), copy_tile(selected) }, open = false }
    player.melds[#player.melds + 1] = meld
    self:reveal_kan_dora()
    self.drawn_tile = nil
    return meld
end

function Game:reveal_kan_dora()
    if self.kan_count >= 4 then return nil end
    local indicator = self.kan_dora_pool[self.kan_count + 1]
    if not indicator then return nil end
    self.kan_count = self.kan_count + 1
    self.dora_indicators[#self.dora_indicators + 1] = indicator
    return indicator
end

function Game:draw_replacement(player_index)
    local next_rinshan = self.rinshan_drawn + 1
    if player_index ~= self.current or #self.wall == 0 or next_rinshan > self.kan_count then return nil end
    self.drawn_tile = self.rinshan_tiles[next_rinshan]
    if not self.drawn_tile then return nil end
    self.rinshan_drawn = next_rinshan
    table.remove(self.wall, 1) -- the dead wall stays fourteen tiles long after a kan
    self.players[player_index].hand[#self.players[player_index].hand + 1] = self.drawn_tile
    self.phase = "human_discard"
    return self.drawn_tile
end

function Game:finish_exhaustive_draw()
    local tenpai, tenpai_count = {}, 0
    for i, player in ipairs(self.players) do
        tenpai[i] = #winning_tiles(player.hand, #player.melds) > 0
        if tenpai[i] then tenpai_count = tenpai_count + 1 end
    end

    local deltas = { 0, 0, 0, 0 }
    if tenpai_count > 0 and tenpai_count < 4 then
        local gain = 3000 / tenpai_count
        local loss = 3000 / (4 - tenpai_count)
        for i = 1, 4 do
            deltas[i] = tenpai[i] and gain or -loss
            self.players[i].score = self.players[i].score + deltas[i]
        end
    end
    for i = 1, 4 do self.scores[i] = self.players[i].score end

    local names = {}
    for i, ready in ipairs(tenpai) do
        if ready then names[#names + 1] = self.players[i].name end
    end
    if tenpai_count == 0 then
        self.message = "Exhaustive draw - nobody tenpai"
    elseif tenpai_count == 4 then
        self.message = "Exhaustive draw - everyone tenpai"
    else
        self.message = "Exhaustive draw - tenpai: " .. table.concat(names, ", ")
    end
    self.drawn_tile = nil
    self.exhaustive = { tenpai = tenpai, deltas = deltas, count = tenpai_count }
    self.phase = "round_end"
    return self.exhaustive
end

function Game:continue_after_discard(discarder)
    self.current = (discarder % 4) + 1
    self.phase = "draw"
end

function Game:finish_win(winner, loser, yaku)
    local han = 0
    for _, y in ipairs(yaku) do han = han + y.han end
    local player = self.players[winner]
    local small, large = payments(han, player.wind == "E", loser == nil)
    local gain = 0
    if loser then
        self.players[loser].score = self.players[loser].score - large
        gain = large
    elseif player.wind == "E" then
        for i = 1, 4 do if i ~= winner then self.players[i].score = self.players[i].score - large; gain = gain + large end end
    else
        for i = 1, 4 do
            if i ~= winner then
                local pay = self.players[i].wind == "E" and large or small
                self.players[i].score = self.players[i].score - pay
                gain = gain + pay
            end
        end
    end
    player.score = player.score + gain + self.riichi_pot
    self.riichi_pot = 0
    for i = 1, 4 do self.scores[i] = self.players[i].score end
    self.winner = { index = winner, loser = loser, yaku = yaku, gain = gain }
    self.phase = "round_end"
end

function Game:bot_choose_discard(player_index)
    local player = self.players[player_index]
    if player.riichi and self.drawn_tile then
        for i, t in ipairs(player.hand) do if t == self.drawn_tile then return i, false end end
    end
    local riichi = riichi_discards(player.hand, #player.melds)
    if #riichi > 0 and player.score >= 1000 and math.random() < 0.55 then return riichi[math.random(#riichi)], true end
    local counts = {}
    for _, t in ipairs(player.hand) do counts[t.kind] = (counts[t.kind] or 0) + 1 end
    local best_index, best_value = 1, math.huge
    for index, t in ipairs(player.hand) do
        local value = (counts[t.kind] - 1) * 4
        local suit, rank = kind_suit(t.kind), kind_rank(t.kind)
        if suit == "z" then value = value - (counts[t.kind] == 1 and 1 or 0)
        else
            if rank == 1 or rank == 9 then value = value - 1 end
            for _, distance in ipairs({ -2, -1, 1, 2 }) do
                local other_rank = rank + distance
                if other_rank >= 1 and other_rank <= 9 then
                    value = value + math.min(1, counts[suit .. other_rank] or 0) * (math.abs(distance) == 1 and 3 or 1)
                end
            end
        end
        value = value + math.random() * 0.1
        if value < best_value then best_value, best_index = value, index end
    end
    return best_index, false
end

Game.KINDS = KINDS
Game.tile = tile
Game.same = same
Game.sort_tiles = sort_tiles
Game.riichi_discards = riichi_discards
Game.winning_tiles = winning_tiles
Game.complete_hand = complete_hand

return Game
