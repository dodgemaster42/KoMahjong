-- Core Riichi Mahjong rules for the KOReader KoMahjong plugin.
-- This module has no KOReader UI dependencies and can be tested in a Lua REPL.

local Game = {}
Game.__index = Game

local SUITED = { m = true, p = true, s = true }
local HONORS = { "E", "S", "W", "N", "WD", "GD", "RD" }
local WINDS = { "E", "S", "W", "N" }
local SANMA_WINDS = { "E", "S", "W" }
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

local function tile(kind, id, aka)
    return { kind = kind, id = id or kind, aka = aka or false }
end

local function copy_tile(source)
    return tile(source.kind, source.id, source.aka)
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

local function deep_copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[deep_copy(key)] = deep_copy(item) end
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

local function thirteen_orphans_thirteen_wait(tiles, winning_tile)
    if not winning_tile or #tiles ~= 14 or not thirteen_orphans(tiles) then return false end
    local win_index = INDEX[winning_tile.kind]
    if not win_index then return false end
    local counts = count_kinds(tiles)
    if counts[win_index] ~= 2 then return false end
    counts[win_index] = counts[win_index] - 1
    local required = { 1, 9, 10, 18, 19, 27, 28, 29, 30, 31, 32, 33, 34 }
    for _, index in ipairs(required) do if counts[index] ~= 1 then return false end end
    return true
end

local function complete_hand(tiles, meld_count)
    meld_count = meld_count or 0
    return standard_hand(tiles, meld_count)
        or (meld_count == 0 and seven_pairs(tiles))
        or (meld_count == 0 and thirteen_orphans(tiles))
end

local function decompose_all(tiles, meld_count, limit)
    if #tiles ~= 14 - 3 * meld_count then return nil end
    limit = limit or 256
    local counts = count_kinds(tiles)
    local results = {}
    local function groups_rec(left, groups)
        local first
        for i = 1, 34 do if left[i] > 0 then first = i; break end end
        if not first then
            local copy = {}
            for i, group in ipairs(groups) do copy[i] = group end
            results[#results + 1] = copy
            return #results >= limit
        end
        if left[first] >= 3 then
            left[first] = left[first] - 3
            groups[#groups + 1] = { kind = "triplet", tile = KINDS[first] }
            local stopped = groups_rec(left, groups)
            groups[#groups] = nil
            left[first] = left[first] + 3
            if stopped then return true end
        end
        local suit_pos = (first - 1) % 9
        if first <= 27 and suit_pos <= 6 and left[first + 1] > 0 and left[first + 2] > 0 then
            left[first] = left[first] - 1
            left[first + 1] = left[first + 1] - 1
            left[first + 2] = left[first + 2] - 1
            groups[#groups + 1] = { kind = "sequence", tile = KINDS[first] }
            local stopped = groups_rec(left, groups)
            groups[#groups] = nil
            left[first] = left[first] + 1
            left[first + 1] = left[first + 1] + 1
            left[first + 2] = left[first + 2] + 1
            if stopped then return true end
        end
        return nil
    end
    for pair = 1, 34 do
        if counts[pair] >= 2 then
            local before = #results
            counts[pair] = counts[pair] - 2
            groups_rec(counts, {})
            counts[pair] = counts[pair] + 2
            for i = before + 1, #results do
                results[i] = { pair = KINDS[pair], groups = results[i] }
            end
            if #results >= limit then break end
        end
    end
    return results
end

-- Return one standard-hand decomposition for callers that only need fu.
local function decompose_standard(tiles, meld_count)
    local all = decompose_all(tiles, meld_count, 1)
    return all and all[1] or nil
end

local function value_pair(kind, seat_wind, round_wind)
    return kind == "WD" or kind == "GD" or kind == "RD"
        or kind == seat_wind or kind == round_wind
end

local function ceil10(value)
    return math.ceil(value / 10) * 10
end

local is_terminal_or_honor

local function calculate_fu(tiles, melds, tsumo, seat_wind, round_wind, winning_tile, decomposition_override)
    melds = melds or {}
    if #melds == 0 and thirteen_orphans(tiles) then return 0 end
    if #melds == 0 and seven_pairs(tiles) then return 25 end

    local decomposition = decomposition_override or decompose_standard(tiles, #melds)
    if not decomposition then return 30 end
    local open = false
    for _, meld in ipairs(melds) do if meld.open then open = true end end

    local fu = 20
    if tsumo then fu = fu + 2 elseif not open then fu = fu + 10 end

    -- Pinfu has exactly 20 fu on tsumo and 30 fu on ron.  Detect its shape
    -- here as well as in yaku evaluation so the payment calculation agrees.
    local pinfu_shape = #melds == 0 and not value_pair(decomposition.pair, seat_wind, round_wind)
    if pinfu_shape then
        for _, group in ipairs(decomposition.groups) do
            if group.kind ~= "sequence" then pinfu_shape = false; break end
        end
    end
    local wait_fu = 2
    if winning_tile then
        if decomposition.pair == winning_tile.kind then
            pinfu_shape = false
        else
            local win_suit, win_rank = kind_suit(winning_tile.kind), kind_rank(winning_tile.kind)
            for _, group in ipairs(decomposition.groups) do
                if group.kind == "sequence" and kind_suit(group.tile) == win_suit then
                    local start = kind_rank(group.tile)
                    if win_rank >= start and win_rank <= start + 2 then
                        if win_rank ~= start + 1 and not (start == 1 and win_rank == 3) and not (start == 7 and win_rank == 7) then
                            wait_fu = 0
                        end
                        break
                    end
                end
            end
        end
    end
    if pinfu_shape and wait_fu == 0 then return tsumo and 20 or 30 end
    fu = fu + wait_fu
    if value_pair(decomposition.pair, seat_wind, round_wind) then
        fu = fu + 2
        if decomposition.pair == seat_wind and decomposition.pair == round_wind then fu = fu + 2 end
    end

    for _, group in ipairs(decomposition.groups) do
        if group.kind == "triplet" then
            local terminal = is_terminal_or_honor(tile(group.tile))
            -- These groups come from the concealed portion of the hand;
            -- open meld fu is added separately below.
            fu = fu + (terminal and 8 or 4)
        end
    end
    for _, meld in ipairs(melds) do
        local first = meld.tiles[1]
        local terminal = is_terminal_or_honor(first)
        if meld.kind == "kan" then
            fu = fu + (terminal and (meld.open and 16 or 32) or (meld.open and 8 or 16))
        elseif meld.kind == "pon" then
            fu = fu + (terminal and (meld.open and 4 or 8) or (meld.open and 2 or 4))
        end
    end
    return ceil10(fu)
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

is_terminal_or_honor = function(t)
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

local function is_triplet_group(group)
    return group.kind == "triplet" or group.kind == "kan"
end

local function group_has_terminal_or_honor(group)
    if is_triplet_group(group) then return is_terminal_or_honor(tile(group.tile)) end
    local suit, rank = kind_suit(group.tile), kind_rank(group.tile)
    return suit ~= "z" and (rank == 1 or rank == 7)
end

local function group_has_terminal(group)
    if is_triplet_group(group) then
        local rank = kind_rank(group.tile)
        return kind_suit(group.tile) ~= "z" and (rank == 1 or rank == 9)
    end
    return kind_suit(group.tile) ~= "z" and (kind_rank(group.tile) == 1 or kind_rank(group.tile) == 7)
end

local function sequence_exists(groups, suit, start)
    for _, group in ipairs(groups) do
        if group.kind == "sequence" and kind_suit(group.tile) == suit and kind_rank(group.tile) == start then return true end
    end
    return false
end

local function triplet_exists(groups, suit, rank)
    for _, group in ipairs(groups) do
        if is_triplet_group(group) then
            if suit == "z" and group.tile == rank then return true end
            if suit ~= "z" and kind_suit(group.tile) == suit and kind_rank(group.tile) == rank then return true end
        end
    end
    return false
end

local function wait_shape(decomposition, winning_tile)
    if not winning_tile or not decomposition then return "unknown" end
    if decomposition.pair == winning_tile.kind then return "tanki" end
    local win_suit, win_rank = kind_suit(winning_tile.kind), kind_rank(winning_tile.kind)
    for _, group in ipairs(decomposition.groups) do
        if group.kind == "sequence" and kind_suit(group.tile) == win_suit then
            local start = kind_rank(group.tile)
            if win_rank >= start and win_rank <= start + 2 then
                if win_rank == start + 1 then return "kanchan" end
                if (start == 1 and win_rank == 3) or (start == 7 and win_rank == 7) then return "penchan" end
                return "ryanmen"
            end
        end
    end
    return "unknown"
end

local function green_only(tiles)
    local allowed = { s2 = true, s3 = true, s4 = true, s6 = true, s8 = true, GD = true }
    for _, t in ipairs(tiles) do if not allowed[t.kind] then return false end end
    return true
end

local function chuuren(tiles)
    if #tiles ~= 14 then return false end
    local suit = kind_suit(tiles[1].kind)
    if suit == "z" then return false end
    local counts = {}
    for _, t in ipairs(tiles) do
        if kind_suit(t.kind) ~= suit then return false end
        local rank = kind_rank(t.kind)
        counts[rank] = (counts[rank] or 0) + 1
    end
    if (counts[1] or 0) < 3 or (counts[9] or 0) < 3 then return false end
    for rank = 2, 8 do if not counts[rank] or counts[rank] < 1 then return false end end
    return true
end

local function junsei_chuuren(tiles, winning_tile)
    if not winning_tile or not chuuren(tiles) then return false end
    local suit = kind_suit(winning_tile.kind)
    if suit == "z" then return false end
    local counts = count_kinds(tiles)
    local win_index = INDEX[winning_tile.kind]
    if not win_index or counts[win_index] < 1 then return false end
    counts[win_index] = counts[win_index] - 1
    local expected = { [1] = 3, [2] = 1, [3] = 1, [4] = 1, [5] = 1,
        [6] = 1, [7] = 1, [8] = 1, [9] = 3 }
    for index, kind in ipairs(KINDS) do
        if kind_suit(kind) == suit then
            if counts[index] ~= expected[kind_rank(kind)] then return false end
        elseif counts[index] ~= 0 then
            return false
        end
    end
    return true
end

local function hand_yaku(tiles, melds, riichi, tsumo, seat_wind, round_wind, dora_indicators, winning_tile, bonuses, forced_decomposition)
    melds = melds or {}
    if not complete_hand(tiles, #melds) then return {} end
    bonuses = bonuses or {}

    -- A hand can have more than one valid standard decomposition.  Score each
    -- shape and keep the highest-han (then highest-fu) result so ambiguous
    -- hands receive the best legal interpretation.
    if not forced_decomposition then
        local decompositions = decompose_all(tiles, #melds, 256)
        if decompositions and #decompositions > 1 then
            local best, best_han, best_fu = nil, -1, -1
            for _, candidate in ipairs(decompositions) do
                local candidate_yaku = hand_yaku(
                    tiles, melds, riichi, tsumo, seat_wind, round_wind,
                    dora_indicators, winning_tile, bonuses, candidate
                )
                local candidate_han = 0
                for _, item in ipairs(candidate_yaku) do candidate_han = candidate_han + (item.han or 0) end
                local candidate_fu = candidate_yaku.fu or 0
                if candidate_han > best_han or (candidate_han == best_han and candidate_fu > best_fu) then
                    best, best_han, best_fu = candidate_yaku, candidate_han, candidate_fu
                end
            end
            return best or {}
        end
    end

    local open, all = false, shallow_copy(tiles)
    for _, meld in ipairs(melds) do
        if meld.open then open = true end
        for _, t in ipairs(meld.tiles) do all[#all + 1] = t end
    end

    local decomposition = forced_decomposition or decompose_standard(tiles, #melds)
    local groups = {}
    if decomposition then
        for _, group in ipairs(decomposition.groups) do groups[#groups + 1] = group end
    end
    for _, meld in ipairs(melds) do
        groups[#groups + 1] = {
            kind = meld.kind == "chi" and "sequence" or "triplet",
            tile = meld.tiles[1].kind,
            open = meld.open,
        }
    end

    local yaku, yakuman = {}, {}
    local function add(name, han) yaku[#yaku + 1] = { name = name, han = han } end
    local function add_yakuman(name, units) yakuman[#yakuman + 1] = { name = name, han = 13 * (units or 1) } end

    if #melds == 0 and thirteen_orphans(tiles) then
        local units = bonuses.double_yakuman ~= false and thirteen_orphans_thirteen_wait(tiles, winning_tile) and 2 or 1
        add_yakuman("Thirteen Orphans", units)
    end
    local honors_only, terminals_only = true, true
    for _, t in ipairs(all) do
        honors_only = honors_only and kind_suit(t.kind) == "z"
        terminals_only = terminals_only and kind_suit(t.kind) ~= "z" and (kind_rank(t.kind) == 1 or kind_rank(t.kind) == 9)
    end
    if green_only(all) then add_yakuman("All Green", 1) end
    if honors_only then add_yakuman("All Honors", 1) end
    if terminals_only then add_yakuman("All Terminals", 1) end
    if #melds == 0 and chuuren(tiles) then
        local units = bonuses.double_yakuman ~= false and junsei_chuuren(tiles, winning_tile) and 2 or 1
        add_yakuman("Nine Gates", units)
    end
    if decomposition then
        local concealed_triplets = 0
        for _, group in ipairs(groups) do
            if is_triplet_group(group) and not group.open then concealed_triplets = concealed_triplets + 1 end
        end
        if not tsumo and winning_tile then
            for _, group in ipairs(groups) do
                if is_triplet_group(group) and not group.open and group.tile == winning_tile.kind then
                    concealed_triplets = concealed_triplets - 1
                    break
                end
            end
        end

        local dragon_triplets = 0
        for _, kind in ipairs({ "WD", "GD", "RD" }) do if triplet_exists(groups, "z", kind) then dragon_triplets = dragon_triplets + 1 end end
        local wind_triplets = 0
        for _, kind in ipairs({ "E", "S", "W", "N" }) do if triplet_exists(groups, "z", kind) then wind_triplets = wind_triplets + 1 end end
        if dragon_triplets == 3 then add_yakuman("Big Three Dragons", 1) end
        local pair_is_wind = decomposition.pair == "E" or decomposition.pair == "S" or decomposition.pair == "W" or decomposition.pair == "N"
        if wind_triplets == 4 then add_yakuman("Big Four Winds", bonuses.double_yakuman == false and 1 or 2)
        elseif wind_triplets == 3 and pair_is_wind then
            add_yakuman("Little Four Winds", 1)
        end
        if concealed_triplets == 4 and not open then
            local units = bonuses.double_yakuman ~= false and decomposition.pair == (winning_tile and winning_tile.kind) and 2 or 1
            add_yakuman("Four Concealed Triplets", units)
        end
        local kans = 0
        for _, meld in ipairs(melds) do if meld.kind == "kan" then kans = kans + 1 end end
        if kans == 4 then add_yakuman("Four Kans", 1) end
    end
    if #yakuman > 0 then
        yakuman.fu = 0
        return yakuman
    end

    if bonuses.double_riichi and not open then add("Double Riichi", 2)
    elseif riichi and not open then add("Riichi", 1) end
    if bonuses.ippatsu and riichi and not open then add("Ippatsu", 1) end
    if tsumo and not open then add("Menzen Tsumo", 1) end
    if bonuses.haitei then add("Haitei Raoyue", 1) end
    if bonuses.houtei then add("Houtei Raoyui", 1) end
    if bonuses.rinshan then add("Rinshan Kaihou", 1) end
    if bonuses.chankan then add("Chankan", 1) end
    if #melds == 0 and seven_pairs(tiles) then add("Seven Pairs", 2) end

    local simple = true
    for _, t in ipairs(all) do if is_terminal_or_honor(t) then simple = false; break end end
    if simple and (not open or bonuses.kuitan ~= false) then add("All Simples", 1) end

    local all_triplet_groups = true
    for _, group in ipairs(groups) do if not is_triplet_group(group) then all_triplet_groups = false; break end end
    if decomposition and all_triplet_groups then add("All Triplets", 2) end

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

    local terminals_honors = true
    for _, t in ipairs(all) do if not is_terminal_or_honor(t) then terminals_honors = false; break end end
    if terminals_honors and (all_triplet_groups or (#melds == 0 and seven_pairs(tiles))) then add("All Terminals & Honors", 2) end

    if decomposition and #melds == 0 then
        local pair_value = value_pair(decomposition.pair, seat_wind, round_wind)
        local sequences_only = true
        for _, group in ipairs(groups) do if group.kind ~= "sequence" then sequences_only = false; break end end
        local shape = wait_shape(decomposition, winning_tile)
        if sequences_only and not pair_value and shape == "ryanmen" and not seven_pairs(tiles) then add("Pinfu", 1) end

        local sequence_counts = {}
        for _, group in ipairs(groups) do
            if group.kind == "sequence" then
                local key = kind_suit(group.tile) .. tostring(kind_rank(group.tile))
                sequence_counts[key] = (sequence_counts[key] or 0) + 1
            end
        end
        local duplicate_pairs = 0
        for _, amount in pairs(sequence_counts) do duplicate_pairs = duplicate_pairs + math.floor(amount / 2) end
        if duplicate_pairs >= 2 then add("Ryanpeikou", 3)
        elseif duplicate_pairs >= 1 then add("Iipeikou", 1) end
    end

    local has_sequence, has_honor, all_outside, all_terminal_outside = false, false, true, true
    for _, group in ipairs(groups) do
        if group.kind == "sequence" then has_sequence = true end
        if group_has_terminal_or_honor(group) then else all_outside = false end
        if group_has_terminal(group) then else all_terminal_outside = false end
    end
    if decomposition then
        if is_terminal_or_honor(tile(decomposition.pair)) then else all_outside = false end
        if kind_suit(decomposition.pair) ~= "z" and (kind_rank(decomposition.pair) == 1 or kind_rank(decomposition.pair) == 9) then else all_terminal_outside = false end
        for _, t in ipairs(all) do if kind_suit(t.kind) == "z" then has_honor = true end end
        if has_sequence and all_outside and has_honor then add("Chanta", open and 1 or 2) end
        if has_sequence and all_terminal_outside and not has_honor then add("Junchan", open and 2 or 3) end
    end

    local concealed_triplet_count = 0
    for _, group in ipairs(groups) do if is_triplet_group(group) and not group.open then concealed_triplet_count = concealed_triplet_count + 1 end end
    if concealed_triplet_count >= 3 then add("Three Concealed Triplets", 2) end
    local kan_count = 0
    for _, meld in ipairs(melds) do if meld.kind == "kan" then kan_count = kan_count + 1 end end
    if kan_count >= 3 then add("Three Kans", 2) end

    local dragon_count = 0
    for _, kind in ipairs({ "WD", "GD", "RD" }) do if triplet_exists(groups, "z", kind) then dragon_count = dragon_count + 1 end end
    if dragon_count == 2 and decomposition and (decomposition.pair == "WD" or decomposition.pair == "GD" or decomposition.pair == "RD") then add("Little Three Dragons", 2) end
    if decomposition then
        for _, suit in ipairs({ "m", "p", "s" }) do
            if sequence_exists(groups, suit, 1) and sequence_exists(groups, suit, 4) and sequence_exists(groups, suit, 7) then add("Pure Straight", open and 1 or 2); break end
        end
        for start = 1, 7 do
            if sequence_exists(groups, "m", start) and sequence_exists(groups, "p", start) and sequence_exists(groups, "s", start) then add("Triple Sequence", open and 1 or 2); break end
        end
        for rank = 1, 9 do
            if triplet_exists(groups, "m", rank) and triplet_exists(groups, "p", rank) and triplet_exists(groups, "s", rank) then add("Triple Triplets", 2); break end
        end
    end

    if #yaku > 0 and dora_indicators then
        local indicators = dora_indicators.kind and { dora_indicators } or dora_indicators
        local amount = 0
        local aka_amount = 0
        for _, indicator in ipairs(indicators) do
            local dora = next_dora(indicator)
            for _, t in ipairs(all) do if same(t, dora) then amount = amount + 1 end end
        end
        for _, t in ipairs(all) do if t.aka then aka_amount = aka_amount + 1 end end
        if amount > 0 then add("Dora x" .. amount, amount) end
        if aka_amount > 0 then add("Aka Dora x" .. aka_amount, aka_amount) end
        if riichi and bonuses.ura_dora_indicators then
            local ura_amount = 0
            local limit = math.min(#dora_indicators, #bonuses.ura_dora_indicators)
            for i = 1, limit do
                local dora = next_dora(bonuses.ura_dora_indicators[i])
                for _, t in ipairs(all) do if same(t, dora) then ura_amount = ura_amount + 1 end end
            end
            if ura_amount > 0 then add("Ura Dora x" .. ura_amount, ura_amount) end
        end
    end
    yaku.fu = calculate_fu(tiles, melds, tsumo, seat_wind, round_wind, winning_tile, decomposition)
    return yaku
end

local function ceil100(value)
    return math.ceil(value / 100) * 100
end

local function score_base(han, fu, kiriage_mangan)
    local raw = fu * (2 ^ (han + 2))
    if han >= 13 then
        local units = math.max(1, math.floor(han / 13))
        local label = units == 1 and "Yakuman" or (units == 2 and "Double Yakuman" or (units .. "x Yakuman"))
        return 8000 * units, label
    end
    if han >= 11 then return 6000, "Sanbaiman" end
    if han >= 8 then return 4000, "Baiman" end
    if han >= 6 then return 3000, "Haneman" end
    if han >= 5 or raw >= 2000 or (kiriage_mangan and han == 4 and fu >= 30) then return 2000, "Mangan" end
    return math.min(2000, raw), nil
end

local function payments(han, fu, dealer, tsumo, kiriage_mangan)
    local base, limit = score_base(han, fu, kiriage_mangan)
    if not tsumo then
        local ron = ceil100(base * (dealer and 6 or 4))
        return ron, ron, limit, base
    end
    if dealer then return ceil100(base * 2), ceil100(base * 2), limit, base end
    return ceil100(base), ceil100(base * 2), limit, base
end

local function finalize_score(yaku, dealer, tsumo, rules)
    if #yaku == 0 then return yaku end
    local han = 0
    for _, item in ipairs(yaku) do han = han + item.han end
    local fu = yaku.fu or 30
    local small, large, limit, base = payments(han, fu, dealer, tsumo, rules and rules.kiriage_mangan)
    yaku.han_total, yaku.fu, yaku.limit, yaku.base_points = han, fu, limit, base
    yaku.payments = tsumo and { non_dealer = small, dealer = large } or { ron = large }
    return yaku
end

local function make_wall(aka_dora, player_count)
    local wall, serial = {}, 0
    for _, kind in ipairs(KINDS) do
        local sanma_removed = player_count == 3 and kind:sub(1, 1) == "m"
            and tonumber(kind:sub(2)) >= 2 and tonumber(kind:sub(2)) <= 8
        if not sanma_removed then
        for copy = 1, 4 do
            serial = serial + 1
            local aka = aka_dora ~= false and kind:sub(2) == "5"
                and (kind:sub(1, 1) == "m" or kind:sub(1, 1) == "p" or kind:sub(1, 1) == "s") and copy == 1
            wall[#wall + 1] = tile(kind, serial, aka)
        end
        end
    end
    shuffled(wall)
    return wall
end

local function normalize_rules(rules)
    rules = rules or {}
    return {
        aka_dora = rules.aka_dora ~= false,
        -- Open tanyao (kuitan) is a table rule, not a universal Japanese
        -- ruleset default. Start disabled unless explicitly enabled.
        kuitan = rules.kuitan == true,
        kiriage_mangan = rules.kiriage_mangan == true,
        double_yakuman = rules.double_yakuman ~= false,
        match_length = rules.match_length == "east" and "east" or "south",
        player_count = tonumber(rules.player_count) == 3 and 3 or 4,
        initial_score = tonumber(rules.initial_score) or 25000,
    }
end

local function make_player(name, wind, score, difficulty)
    return { name = name, wind = wind, score = score or 25000, difficulty = difficulty or "normal",
        hand = {}, discards = {}, melds = {}, riichi = false, double_riichi = false,
        ippatsu = false, temporary_furiten = false, nagashi_eligible = true }
end

function Game.new(names, difficulties, rules)
    local self = setmetatable({}, Game)
    self.names = names or { "Player", "Kumo", "Hoshi", "Oni" }
    self.difficulties = difficulties or { "human", "normal", "normal", "normal" }
    self.rules = normalize_rules(rules)
    self.player_count = self.rules.player_count
    self.max_rounds = self.rules.match_length == "east" and 4 or 8
    self.scores = {}
    for i = 1, self.player_count do self.scores[i] = self.rules.initial_score end
    self.round = 0
    self.honba = 0
    self.history = {}
    self.replay = {}
    self.riichi_pot = 0
    self:start_round()
    return self
end

function Game:start_round()
    self.wall = make_wall(self.rules and self.rules.aka_dora, self.player_count)
    self.dead_wall = {}
    for _ = 1, 14 do self.dead_wall[#self.dead_wall + 1] = table.remove(self.wall) end
    -- Keep indicators and replacement draws separate so a kan never consumes
    -- an unrevealed dora tile. The first indicator starts face-up; each kan
    -- reveals the next entry from the pool.
    self.dora_indicators = { self.dead_wall[5] }
    self.ura_dora_indicators = { self.dead_wall[6], self.dead_wall[8], self.dead_wall[10], self.dead_wall[12] }
    self.kan_dora_pool = { self.dead_wall[7], self.dead_wall[9], self.dead_wall[11], self.dead_wall[13] }
    self.rinshan_tiles = { self.dead_wall[14], self.dead_wall[12], self.dead_wall[10], self.dead_wall[8] }
    self.dora_indicator = self.dora_indicators[1] -- compatibility for older UI code
    self.kan_count, self.rinshan_drawn = 0, 0
    self.discard_count, self.call_count = 0, 0
    self.replay = {}
    self.first_discards = {}
    self.riichi_count = 0
    self.kan_declarers = {}
    self.round_wind = WINDS[math.min(math.floor(self.round / 4) + 1, 4)]
    local seat_winds = self.player_count == 3 and SANMA_WINDS or WINDS
    self.players = {}
    for i = 1, self.player_count do
        local wind_index = ((i - 1 - self.round) % self.player_count) + 1
        self.players[i] = make_player(self.names[i], seat_winds[wind_index], self.scores[i], self.difficulties[i])
    end
    for _ = 1, 13 do
        for _, player in ipairs(self.players) do player.hand[#player.hand + 1] = table.remove(self.wall) end
    end
    for _, player in ipairs(self.players) do sort_tiles(player.hand) end
    self.current = (self.round % self.player_count) + 1
    self.drawn_tile, self.last_discard, self.last_discarder, self.winner, self.exhaustive = nil, nil, nil, nil, nil
    self.abortive_reason, self.abortive = nil, nil
    self.round_result = nil
    self.last_live_draw, self.last_discard_was_houtei, self.rinshan_active = false, false, false
    self.phase = "draw"
    self.message = "Round begins"
end

function Game:next_round()
    local result = self.round_result or {}
    local repeat_dealer = false
    if result.type == "win" then
        repeat_dealer = result.dealer_win == true
    elseif result.type == "draw" then
        repeat_dealer = result.dealer_tenpai == true
    elseif result.type == "abortive" then
        repeat_dealer = true
    end
    self.honba = self.honba + 1
    if not repeat_dealer then
        self.round = self.round + 1
        self.honba = 0
    end
    if self.round >= (self.max_rounds or 8) then self.phase = "match_end"; return false end
    self:start_round()
    return true
end

function Game:expected_hand(player)
    return 14 - 3 * #player.melds
end

function Game:record_event(kind, data)
    local event = { kind = kind }
    for key, value in pairs(data or {}) do event[key] = value end
    self.replay = self.replay or {}
    self.replay[#self.replay + 1] = event
end

function Game:save_data()
    return deep_copy(self)
end

function Game:record_history(entry)
    entry = entry or {}
    entry.round = self.round
    entry.round_wind = self.round_wind
    entry.hand_number = (self.round % 4) + 1
    entry.honba = self.honba or 0
    entry.scores = deep_copy(self.scores)
    entry.events = deep_copy(self.replay or {})
    self.history = self.history or {}
    self.history[#self.history + 1] = entry
end

function Game.from_data(data)
    if type(data) ~= "table" or type(data.players) ~= "table" or type(data.wall) ~= "table" then return nil end
    local restored = deep_copy(data)
    restored.rules = normalize_rules(restored.rules)
    restored.player_count = restored.rules.player_count
    restored.max_rounds = restored.rules.match_length == "east" and 4 or 8
    restored.honba = tonumber(restored.honba) or 0
    restored.round_result = restored.round_result or {}
    restored.history = restored.history or {}
    restored.replay = restored.replay or {}
    restored.first_discards = restored.first_discards or {}
    restored.riichi_count = restored.riichi_count or 0
    restored.kan_declarers = restored.kan_declarers or {}
    -- Transient call prompts are rebuilt from the last discard after resume;
    -- the UI itself is not part of the serialized game object.
    if restored.phase == "ron_prompt" or restored.phase == "call_prompt" then restored.phase = "resolve" end
    return setmetatable(restored, Game)
end

function Game:draw_turn()
    if #self.wall == 0 then self:finish_exhaustive_draw(); return nil end
    local player = self.players[self.current]
    player.temporary_furiten = false
    self.last_live_draw = #self.wall == 1
    self.rinshan_active = false
    self.drawn_tile = table.remove(self.wall)
    player.hand[#player.hand + 1] = self.drawn_tile -- leave at right until a discard.
    self.phase = self.current == 1 and "human_discard" or "bot"
    self.message = player.name .. " draws"
    self:record_event("draw", { player = self.current, tile = self.drawn_tile.kind, rinshan = false })
    return self.drawn_tile
end

function Game:discard(index, declare_riichi)
    local player = self.players[self.current]
    local was_riichi = player.riichi
    if #player.hand ~= self:expected_hand(player) or not player.hand[index] then return nil, "Draw before discarding." end
    if player.riichi and player.hand[index] ~= self.drawn_tile then return nil, "After riichi, discard the drawn tile." end
    if declare_riichi then
        local legal, open = riichi_discards(player.hand, #player.melds), false
        for _, meld in ipairs(player.melds) do if meld.open then open = true end end
        local allowed = false
        for _, pos in ipairs(legal) do if pos == index then allowed = true end end
        if open or not allowed or player.score < 1000 then return nil, "That cannot declare riichi." end
        player.riichi = true
        player.double_riichi = #player.discards == 0 and self.call_count == 0
        player.ippatsu = true
        player.score = player.score - 1000
        self.riichi_pot = self.riichi_pot + 1000
    end
    local discarded = table.remove(player.hand, index)
    sort_tiles(player.hand)
    player.discards[#player.discards + 1] = discarded
    local discarded_suit, discarded_rank = kind_suit(discarded.kind), kind_rank(discarded.kind)
    if discarded_suit ~= "z" and discarded_rank ~= 1 and discarded_rank ~= 9 then player.nagashi_eligible = false end
    self.discard_count = self.discard_count + 1
    if self.discard_count <= 4 then self.first_discards[self.discard_count] = discarded.kind end
    self.riichi_count = 0
    for _, other in ipairs(self.players) do if other.riichi then self.riichi_count = self.riichi_count + 1 end end
    if self.call_count == 0 and self.discard_count == 4 then
        local first = self.first_discards[1]
        local same_wind = first == "E" or first == "S" or first == "W" or first == "N"
        if same_wind then
            for i = 2, 4 do same_wind = same_wind and self.first_discards[i] == first end
        end
        if same_wind then self.abortive_reason = "Four Winds" end
    end
    if self.call_count == 0 and self.riichi_count == 4 then self.abortive_reason = "Four Riichi" end
    self.last_discard_was_houtei = self.last_live_draw == true
    if was_riichi then player.ippatsu = false end
    self.last_live_draw = false
    self.rinshan_active = false
    self.drawn_tile, self.last_discard = nil, discarded
    self.last_discarder = self.current
    self.phase = "resolve"
    self.message = player.name .. " discards " .. discarded.kind
    self:record_event("discard", { player = self.current, tile = discarded.kind, riichi = player.riichi })
    return discarded
end

function Game:can_tsumo(player_index)
    local player = self.players[player_index]
    local bonuses = {
        double_riichi = player.double_riichi,
        ippatsu = player.ippatsu,
        haitei = self.last_live_draw,
        rinshan = self.rinshan_active,
        ura_dora_indicators = self.ura_dora_indicators,
        kuitan = self.rules.kuitan,
        double_yakuman = self.rules.double_yakuman,
    }
    return finalize_score(hand_yaku(player.hand, player.melds, player.riichi, true, player.wind, self.round_wind,
        self.dora_indicators, self.drawn_tile, bonuses), player.wind == "E", true, self.rules)
end

function Game:can_kyuushu(player_index)
    -- Kyuushu Kyuuhai is available only on the first uninterrupted turn,
    -- before any discard or call, with at least nine distinct terminals/honors.
    if player_index ~= self.current or self.discard_count ~= 0 or self.call_count ~= 0 then return false end
    local player = self.players[player_index]
    if not player or #player.discards > 0 or #player.melds > 0 then return false end
    local seen, distinct = {}, 0
    for _, t in ipairs(player.hand) do
        local suit, rank = kind_suit(t.kind), kind_rank(t.kind)
        if suit == "z" or rank == 1 or rank == 9 then
            if not seen[t.kind] then seen[t.kind] = true; distinct = distinct + 1 end
        end
    end
    return distinct >= 9
end

function Game:can_ron(player_index, discarded, extra_bonuses)
    local player = self.players[player_index]
    if player.temporary_furiten then return {} end
    for _, t in ipairs(player.discards) do if same(t, discarded) then return {} end end -- permanent furiten
    local tiles = shallow_copy(player.hand)
    tiles[#tiles + 1] = discarded
    local bonuses = {
        double_riichi = player.double_riichi,
        ippatsu = player.ippatsu,
        houtei = self.last_discard_was_houtei,
        chankan = extra_bonuses and extra_bonuses.chankan,
        ura_dora_indicators = self.ura_dora_indicators,
        kuitan = self.rules.kuitan,
        double_yakuman = self.rules.double_yakuman,
    }
    return finalize_score(hand_yaku(tiles, player.melds, player.riichi, false, player.wind, self.round_wind,
        self.dora_indicators, discarded, bonuses), player.wind == "E", false, self.rules)
end

function Game:chankan_candidate(kan_player, kan_tile)
    for offset = 1, self.player_count - 1 do
        local player_index = ((kan_player - 1 + offset) % self.player_count) + 1
        local yaku = self:can_ron(player_index, kan_tile, { chankan = true })
        if #yaku > 0 then return player_index, yaku end
    end
    return nil, nil
end

function Game:pass_ron(player_index)
    local player = self.players[player_index]
    if player then player.temporary_furiten = true end
end

function Game:ron_candidate(discarded, discarder)
    local candidates = self:ron_candidates(discarded, discarder)
    if candidates[1] then return candidates[1].index, candidates[1].yaku end
    return nil, nil
end

function Game:ron_candidates(discarded, discarder)
    local candidates = {}
    for offset = 1, self.player_count - 1 do
        local player_index = ((discarder - 1 + offset) % self.player_count) + 1
        local yaku = self:can_ron(player_index, discarded)
        if #yaku > 0 then candidates[#candidates + 1] = { index = player_index, yaku = yaku } end
    end
    return candidates
end

function Game:chi_options(player_index, discarded, discarder)
    local player = self.players[player_index]
    if not player or not discarded or not discarded.kind or not discarder
        or player.riichi or player_index ~= (discarder % self.player_count) + 1
        or kind_suit(discarded.kind) == "z" then return {} end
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
    if not player or not self.players[discarder] or not discarded or not discarded.kind then
        return nil, "Illegal call."
    end
    if kind == "chi" then
        if type(chi_meld) ~= "table" then return nil, "Illegal chi." end
        local legal = self:chi_options(player_index, discarded, discarder)
        for _, meld in ipairs(legal) do
            local match = true
            for i = 1, 3 do
                if not chi_meld[i] or meld[i].kind ~= chi_meld[i].kind then match = false; break end
            end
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
    local meld = {
        kind = kind,
        tiles = meld_tiles,
        from = discarder,
        called = copy_tile(discarded),
        open = true,
    }
    self.players[discarder].nagashi_eligible = false
    player.melds[#player.melds + 1] = meld
    self:record_event("call", { player = player_index, from = discarder, call = kind, tile = discarded.kind })
    self.call_count = self.call_count + 1
    if kind == "kan" then self.kan_declarers[player_index] = true end
    for _, other in ipairs(self.players) do other.ippatsu = false end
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
    self:record_event("call", { player = player_index, call = "kan", tile = selected.kind, concealed = true })
    self.kan_declarers[player_index] = true
    for _, other in ipairs(self.players) do other.ippatsu = false end
    self:reveal_kan_dora()
    self.drawn_tile = nil
    self.rinshan_active = false
    return meld
end

function Game:reveal_kan_dora()
    if self.kan_count >= 4 then return nil end
    local indicator = self.kan_dora_pool[self.kan_count + 1]
    if not indicator then return nil end
    self.kan_count = self.kan_count + 1
    self.dora_indicators[#self.dora_indicators + 1] = indicator
    if self.kan_count >= 4 then
        local declarers = 0
        for _ in pairs(self.kan_declarers or {}) do declarers = declarers + 1 end
        if declarers > 1 then self.abortive_reason = "Four Kans" end
    end
    return indicator
end

function Game:draw_replacement(player_index)
    local next_rinshan = self.rinshan_drawn + 1
    if player_index ~= self.current or #self.wall == 0 or next_rinshan > self.kan_count then return nil end
    self.drawn_tile = self.rinshan_tiles[next_rinshan]
    if not self.drawn_tile then return nil end
    self.rinshan_drawn = next_rinshan
    self.last_live_draw = false
    self.rinshan_active = true
    table.remove(self.wall, 1) -- the dead wall stays fourteen tiles long after a kan
    self.players[player_index].hand[#self.players[player_index].hand + 1] = self.drawn_tile
    self.phase = "human_discard"
    self:record_event("draw", { player = player_index, tile = self.drawn_tile.kind, rinshan = true })
    return self.drawn_tile
end

function Game:finish_exhaustive_draw()
    local nagashi = {}
    for i, player in ipairs(self.players) do
        if player.nagashi_eligible == true and #player.discards > 0 then nagashi[#nagashi + 1] = i end
    end
    if #nagashi == 1 then
        local yaku = { { name = "Nagashi Mangan", han = 5 } }
        yaku.han_total, yaku.fu = 5, 30
        self:finish_win(nagashi[1], nil, yaku)
        self.message = self.players[nagashi[1]].name .. " wins by NAGASHI MANGAN"
        self:record_event("round_end", { type = "nagashi_mangan", winner = nagashi[1] })
        return { nagashi = nagashi }
    end
    local tenpai, tenpai_count = {}, 0
    local dealer_index
    for i, player in ipairs(self.players) do
        if player.wind == "E" then dealer_index = i end
        tenpai[i] = #winning_tiles(player.hand, #player.melds) > 0
        if tenpai[i] then tenpai_count = tenpai_count + 1 end
    end

    local deltas = {}
    for i = 1, self.player_count do deltas[i] = 0 end
    local player_total = self.player_count or #self.players
    if tenpai_count > 0 and tenpai_count < player_total then
        local gain = 3000 / tenpai_count
        local loss = 3000 / (player_total - tenpai_count)
        for i = 1, self.player_count do
            deltas[i] = tenpai[i] and gain or -loss
            self.players[i].score = self.players[i].score + deltas[i]
        end
    end
    for i = 1, self.player_count do self.scores[i] = self.players[i].score end

    local names = {}
    for i, ready in ipairs(tenpai) do
        if ready then names[#names + 1] = self.players[i].name end
    end
    if tenpai_count == 0 then
        self.message = "Exhaustive draw - nobody tenpai"
    elseif tenpai_count == player_total then
        self.message = "Exhaustive draw - everyone tenpai"
    else
        self.message = "Exhaustive draw - tenpai: " .. table.concat(names, ", ")
    end
    self:record_event("round_end", { type = "exhaustive_draw", tenpai = tenpai_count })
    self.drawn_tile = nil
    self.exhaustive = { tenpai = tenpai, deltas = deltas, count = tenpai_count }
    self.round_result = { type = "draw", dealer_tenpai = dealer_index and tenpai[dealer_index] or false }
    self:record_history({ type = "EXHAUSTIVE DRAW", detail = self.message, deltas = deltas })
    self.phase = "round_end"
    return self.exhaustive
end

function Game:finish_abortive_draw(reason)
    self.abortive_reason = reason or self.abortive_reason or "Abortive Draw"
    self.message = "Abortive draw - " .. self.abortive_reason
    self:record_event("round_end", { type = "abortive_draw", reason = self.abortive_reason })
    self.drawn_tile = nil
    self.abortive = { reason = self.abortive_reason }
    self.round_result = { type = "abortive" }
    self:record_history({ type = "ABORTIVE DRAW", detail = self.message })
    self.phase = "round_end"
    return self.abortive
end

function Game:continue_after_discard(discarder)
    self.current = (discarder % self.player_count) + 1
    self.phase = "draw"
end

function Game:finish_win(winner, loser, yaku)
    local player = self.players[winner]
    if not yaku.han_total then
        yaku = finalize_score(yaku, player.wind == "E", loser == nil, self.rules)
    end
    local han, fu = yaku.han_total or 0, yaku.fu or 30
    local small, large, limit, base = payments(han, fu, player.wind == "E", loser == nil, self.rules.kiriage_mangan)
    local payment_info
    if loser then
        large = large + self.honba * 300
        payment_info = { ron = large }
    else
        small = small + self.honba * 100
        large = large + self.honba * 100
        payment_info = { non_dealer = small, dealer = large }
    end
    local gain = 0
    if loser then
        self.players[loser].score = self.players[loser].score - large
        gain = large
    elseif player.wind == "E" then
        for i = 1, self.player_count do if i ~= winner then self.players[i].score = self.players[i].score - large; gain = gain + large end end
    else
        for i = 1, self.player_count do
            if i ~= winner then
                local pay = self.players[i].wind == "E" and large or small
                self.players[i].score = self.players[i].score - pay
                gain = gain + pay
            end
        end
    end
    local riichi_pot = self.riichi_pot
    player.score = player.score + gain + riichi_pot
    self.riichi_pot = 0
    for i = 1, self.player_count do self.scores[i] = self.players[i].score end
    self.winner = {
        index = winner, loser = loser, yaku = yaku, gain = gain + riichi_pot, riichi_pot = riichi_pot,
        han = han, fu = fu, limit = limit, base_points = base,
        payments = payment_info, honba = self.honba, tsumo = loser == nil,
    }
    local yaku_names = {}
    for _, item in ipairs(yaku) do yaku_names[#yaku_names + 1] = item.name end
    self:record_event("round_end", { type = loser and "ron" or "tsumo", winner = winner, han = han, fu = fu })
    self:record_history({
        type = loser and "RON" or "TSUMO", winner = player.name,
        loser = loser and self.players[loser].name or nil,
        han = han, fu = fu, gain = gain + riichi_pot, yaku = yaku_names,
    })
    self.round_result = { type = "win", dealer_win = player.wind == "E" }
    self.phase = "round_end"
end

function Game:finish_multi_win(winners, loser)
    if not winners or #winners == 0 then return end
    local records, total_gain = {}, 0
    local pot = self.riichi_pot or 0
    for _, entry in ipairs(winners) do
        local winner_index, yaku = entry.index, entry.yaku
        local player = self.players[winner_index]
        if not yaku.han_total then yaku = finalize_score(yaku, player.wind == "E", false, self.rules) end
        local han, fu = yaku.han_total or 0, yaku.fu or 30
        local _, payment, limit, base = payments(han, fu, player.wind == "E", false, self.rules.kiriage_mangan)
        payment = payment + self.honba * 300
        self.players[loser].score = self.players[loser].score - payment
        player.score = player.score + payment
        total_gain = total_gain + payment
        records[#records + 1] = {
            index = winner_index, yaku = yaku, han = han, fu = fu,
            limit = limit, base_points = base, gain = payment, payments = { ron = payment }, tsumo = false,
        }
    end
    if records[1] then
        self.players[records[1].index].score = self.players[records[1].index].score + pot
        records[1].gain = records[1].gain + pot
        total_gain = total_gain + pot
    end
    self.riichi_pot = 0
    for i = 1, self.player_count do self.scores[i] = self.players[i].score end
    local first = records[1]
    self.winner = {
        index = first.index, loser = loser, yaku = first.yaku, winners = records, multi = #records > 1,
        han = first.han, fu = first.fu, limit = first.limit, base_points = first.base_points,
        payments = first.payments, gain = total_gain, riichi_pot = pot, tsumo = false,
    }
    self.winner.honba = self.honba
    local dealer_win = false
    for _, record in ipairs(records) do
        if self.players[record.index].wind == "E" then dealer_win = true; break end
    end
    local names, total_han = {}, 0
    for _, record in ipairs(records) do
        local yaku_names = {}
        for _, item in ipairs(record.yaku or {}) do yaku_names[#yaku_names + 1] = item.name end
        names[#names + 1] = self.players[record.index].name .. " (" .. table.concat(yaku_names, ", ") .. ")"
        total_han = total_han + (record.han or 0)
    end
    self:record_history({
        type = "MULTI-RON", winner = table.concat(names, " + "),
        loser = self.players[loser].name, han = total_han, fu = self.winner.fu,
        gain = total_gain,
    })
    self.round_result = { type = "win", dealer_win = dealer_win }
    self.phase = "round_end"
end

local function bot_shape_score(hand)
    local counts = {}
    for _, t in ipairs(hand) do counts[t.kind] = (counts[t.kind] or 0) + 1 end
    local score = 0
    for _, count in pairs(counts) do
        if count >= 3 then score = score + 7
        elseif count == 2 then score = score + 3 end
    end
    for _, suit in ipairs({ "m", "p", "s" }) do
        for rank = 1, 8 do
            if (counts[suit .. rank] or 0) > 0 and (counts[suit .. (rank + 1)] or 0) > 0 then
                score = score + 3
            end
        end
        for rank = 1, 7 do
            if (counts[suit .. rank] or 0) > 0 and (counts[suit .. (rank + 2)] or 0) > 0 then
                score = score + 1
            end
        end
    end
    return score
end

function Game:bot_call_value(player_index, kind, discarded, chi_meld)
    local player = self.players[player_index]
    if not player or not discarded then return -999 end
    local rest = shallow_copy(player.hand)
    local needed = chi_meld or { discarded, discarded, discarded }
    local skipped = false
    for _, required in ipairs(needed) do
        if not skipped and same(required, discarded) then
            skipped = true
        else
            remove_kind(rest, required)
        end
    end
    local value = bot_shape_score(rest) - bot_shape_score(player.hand)
    if kind == "chi" then
        value = value + 4
    elseif kind == "pon" then
        value = value + 7
    elseif kind == "kan" then
        value = value + 8
    end
    -- Value calls that complete a pair/triplet more highly, but avoid opening
    -- a weak isolated honor or edge tile merely because it is legal.
    local copies = 0
    for _, t in ipairs(player.hand) do if same(t, discarded) then copies = copies + 1 end end
    if kind == "pon" or kind == "kan" then value = value + copies * 2 end
    if kind == "chi" and (kind_rank(discarded.kind) == 1 or kind_rank(discarded.kind) == 9) then value = value - 1 end
    return value
end

function Game:bot_choose_discard(player_index)
    local player = self.players[player_index]
    if player.riichi and self.drawn_tile then
        for i, t in ipairs(player.hand) do if t == self.drawn_tile then return i, false end end
    end
    if player.difficulty == "easy" then
        return math.random(#player.hand), false
    end
    local open = false
    for _, meld in ipairs(player.melds) do if meld.open then open = true; break end end
    local riichi = open and {} or riichi_discards(player.hand, #player.melds)
    local riichi_chance = player.difficulty == "hard" and 0.90 or 0.55
    if #riichi > 0 and player.score >= 1000 and math.random() < riichi_chance then return riichi[math.random(#riichi)], true end
    local counts = {}
    for _, t in ipairs(player.hand) do counts[t.kind] = (counts[t.kind] or 0) + 1 end
    -- Visible tile map used for defensive play.  Discards and exposed melds
    -- are public information; four visible copies make a tile completely
    -- dead, while a neighbouring four-copy wall (kabe) lowers the chance of
    -- a sequence wait on that side of the suit.
    local visible = {}
    for _, public_player in ipairs(self.players) do
        for _, discarded in ipairs(public_player.discards or {}) do
            visible[discarded.kind] = (visible[discarded.kind] or 0) + 1
        end
        for _, meld in ipairs(public_player.melds or {}) do
            for _, exposed in ipairs(meld.tiles or {}) do
                visible[exposed.kind] = (visible[exposed.kind] or 0) + 1
            end
        end
    end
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
        -- Preserve shape and ukeire.  This small look-ahead is much less
        -- expensive than a full search, but stops normal/hard bots from
        -- throwing away the only tile that keeps a useful wait alive.
        local rest = {}
        for i, candidate in ipairs(player.hand) do if i ~= index then rest[#rest + 1] = candidate end end
        local base_shape = bot_shape_score(rest)
        local ukeire = 0
        for _, kind in ipairs(KINDS) do
            if (counts[kind] or 0) < 4 then
                rest[#rest + 1] = tile(kind)
                if bot_shape_score(rest) > base_shape then ukeire = ukeire + 4 - (counts[kind] or 0) end
                rest[#rest] = nil
            end
        end
        value = value - base_shape * (player.difficulty == "hard" and 2.0 or 1.35) - ukeire * 0.35
        -- Riichi opponents make defensive discards matter.  Genbutsu (a tile
        -- already discarded by the opponent) is safest; a suji-connected tile
        -- is a smaller risk than a completely unseen tile.
        if player.difficulty == "normal" or player.difficulty == "hard" then
            for opponent_index, opponent in ipairs(self.players) do
                if opponent_index ~= player_index and opponent.riichi then
                    local safe = false
                    local suji_safe = false
                    for _, discarded in ipairs(opponent.discards) do
                        if discarded.kind == t.kind then safe = true; break end
                        if kind_suit(t.kind) ~= "z" and kind_suit(discarded.kind) == kind_suit(t.kind)
                            and math.abs(kind_rank(discarded.kind) - kind_rank(t.kind)) == 3 then
                            suji_safe = true
                        end
                    end
                    if safe then
                        value = value - 6
                    elseif suji_safe then
                        value = value + (player.difficulty == "hard" and 1 or 2)
                    else
                        value = value + (player.difficulty == "hard" and 9 or 6)
                    end
                end
            end
            -- Kabe and dead-tile safety: a tile with all four copies visible
            -- cannot be used by an opponent, and tiles next to a full wall
            -- are safer than their raw shape score suggests.
            local exposed_copies = visible[t.kind] or 0
            if exposed_copies >= 4 then
                value = value - (player.difficulty == "hard" and 7 or 5)
            elseif suit ~= "z" then
                local kabe = false
                for _, neighbor_rank in ipairs({ rank - 1, rank + 1 }) do
                    if neighbor_rank >= 1 and neighbor_rank <= 9
                        and (visible[suit .. neighbor_rank] or 0) >= 4 then
                        kabe = true
                    end
                end
                if kabe then value = value - (player.difficulty == "hard" and 3 or 2) end
            end
        end
        if player.difficulty ~= "hard" then value = value + math.random() * 0.1 end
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
Game.decompose_all = decompose_all

return Game
