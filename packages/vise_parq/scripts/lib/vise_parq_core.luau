--!strict
-- vise_parq_core: everything of Parq that needs no game: the car parks and their bays, which bays are for
-- sale and what they cost, the save, the words in every language. Tested offline (tests/core_test.luau).

local Parks = require("@/vise_parq_parks")
local Plates = require("@/vise_parq_plates")
local Words = require("@/vise_parq_words")

local Core = {}
Core.PARKS = Parks :: { any }
Core.PLATES = Plates :: any

-- ------------------------------------------------------------------ bays

export type Bay = {
    key: string, -- "park:row:index" (all 1-based), stable: the save keeps it
    park: number, row: number, i: number,
    floor: number, -- 1 = the lowest floor
    no: number, -- the bay's number on its floor (1, 2, ...)
    x: number, y: number, z: number, -- the bay's middle, on the floor
    h: number, -- the row's heading (radians)
    ax: number, ay: number, -- along the row
    w: number, d: number, -- half width (along the row), half depth (across)
}

local bay_cache: { [number]: { Bay } } = {}
local bay_by_key: { [string]: Bay } = {}

-- All bays of a car park, row by row, numbered per floor.
function Core.bays(p: number): { Bay }
    local c = bay_cache[p]
    if c then
        return c
    end
    local park = Parks[p]
    local out: { Bay } = {}
    local per_floor: { [number]: number } = {}
    if park then
        for r, row in park.rows do
            local ax, ay = math.cos(row[4]), math.sin(row[4])
            local n = row[7]
            local w = 2 * row[5] / n
            for i = 1, n do
                local c0 = -row[5] + w * (i - 0.5)
                local f = row[8]
                per_floor[f] = (per_floor[f] or 0) + 1
                local b: Bay = {
                    key = p .. ":" .. r .. ":" .. i, park = p, row = r, i = i, floor = f, no = per_floor[f],
                    x = row[1] + ax * c0, y = row[2] + ay * c0, z = row[3], h = row[4], ax = ax, ay = ay,
                    w = w / 2, d = row[6],
                }
                table.insert(out, b)
                bay_by_key[b.key] = b
            end
        end
    end
    bay_cache[p] = out
    return out
end

-- The bay for a key, or nil.
function Core.bay(key: string): Bay?
    local b = bay_by_key[key]
    if b then
        return b
    end
    local p = string.match(key, "^(%d+):%d+:%d+$")
    local pn = tonumber(p)
    if pn == nil or Parks[pn] == nil or bay_cache[pn] then
        return nil
    end
    Core.bays(pn)
    return bay_by_key[key]
end

-- The bay a point lies in (within `slack` metres of its edges), or nil.
function Core.bay_at(x: number, y: number, z: number, slack: number?): Bay?
    local s = slack or 0
    for p, park in Parks do
        if (x - park.x) ^ 2 + (y - park.y) ^ 2 < 160 * 160 then
            for r, row in park.rows do
                if math.abs(z - row[3]) < 2.2 then
                    local dx, dy = x - row[1], y - row[2]
                    if dx * dx + dy * dy < (row[5] + row[6] + 1 + s) ^ 2 then
                        local ax, ay = math.cos(row[4]), math.sin(row[4])
                        local u, v = dx * ax + dy * ay, -dx * ay + dy * ax
                        if math.abs(u) <= row[5] + s and math.abs(v) <= row[6] + s then
                            local w = 2 * row[5] / row[7]
                            local i = math.clamp(math.floor((u + row[5]) / w), 0, row[7] - 1) + 1
                            return Core.bay(p .. ":" .. r .. ":" .. i)
                        end
                    end
                end
            end
        end
    end
    return nil
end

-- The floor of a car park at height z (1 = the lowest): the floor whose rows are nearest below or at z.
function Core.floor_of(p: number, z: number): number
    local park = Parks[p]
    local low: { [number]: number } = {}
    for _, row in park.rows do
        low[row[8]] = math.min(low[row[8]] or math.huge, row[3])
    end
    local best, bd = 1, math.huge
    for f, fz in low do
        local d = z - fz
        local cost = if d >= -1.0 then d else 100 - d
        if cost < bd then
            best, bd = f, cost
        end
    end
    return best
end

-- The car park nearest a point and how far (2D), or nil.
function Core.nearest_park(x: number, y: number): (number?, number)
    local best, bd = nil, math.huge
    for p, park in Parks do
        local d = math.sqrt((x - park.x) ^ 2 + (y - park.y) ^ 2)
        if d < bd then
            best, bd = p, d
        end
    end
    return best, bd
end

function Core.dist2d(ax: number, ay: number, bx: number, by: number): number
    return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end

-- ------------------------------------------------------------------ which bays are for sale

-- x * m + a, cut to 32 bits, exact: the product is worked out in 16-bit halves. (x * m as one number can pass 2^53,
-- where its low 32 bits are all 0: up to 0.3.8 that gave nearly every story save the same bays for sale.)
local function mix32(x: number, m: number, a: number): number
    x = math.floor(x) % 4294967296
    local xl, xh, ml, mh = x % 65536, x // 65536, m % 65536, m // 65536
    return ((xh * ml + xl * mh) % 65536 * 65536 + xl * ml + a) % 4294967296
end

-- A small random number source with its own seed (the same seed gives the same bays every time).
local function rng(seed: number): () -> number
    local s = mix32(seed, 2654435761, 0x9E3779B9)
    if s == 0 then
        s = 0x1234567
    end
    return function(): number
        s = bit32.bxor(s, bit32.lshift(s, 13))
        s = bit32.bxor(s, bit32.rshift(s, 17))
        s = bit32.bxor(s, bit32.lshift(s, 5))
        s = bit32.band(s, 0xFFFFFFFF)
        return s / 4294967296
    end
end

-- How likely a floor has anything for sale, per price tier (1 cheap .. 5 dear); dear car parks more often
-- have whole sections of 5 or 6 side by side.
local FLOOR_CHANCE = { 0.28, 0.36, 0.44, 0.52, 0.60 }
local SECTION_CHANCE = { 0, 0, 0.08, 0.30, 0.45 }

-- The story save's seed lays out a pool of bays per car park once; each group of bays in it gets a kind:
--   always   a permanent offer: for sale all the time
--   rotating a changing offer: each group comes and goes on its own, a few in-game days at a time
--   limited  a special offer: sections of 5-6 side by side and part of the dearest car parks. One at a time, for 3
--            to 7 in-game days, the next 1 to 4 days after; Parq sends a message when one starts and on its last day
-- Everything follows from the seed and the game's date, at random but the same for a save every time. The kind is
-- rolled on its own (per car park, floor and group), so changing the shares never moves the pool itself.
Core.KINDS = { "always", "limited", "rotating" }
local ALWAYS_SHARE = 0.45 -- of the groups that are not limited
local LIMITED_DEAR = 0.50 -- of the groups in the dearest tier that are not sections
local LIMITED_GAP = { 1, 4 } -- in-game days between one special offer and the next
local LIMITED_DAYS = { 3, 7 } -- how long one runs
local ROTATING_ON = { 2, 6 } -- a changing offer is there this many days
local ROTATING_CYCLE = { 6, 14 } -- and comes again after this many (its own, fixed), with a new length each time

local function kind_of(p: number, f: number, g: number, seed: number, size: number, tier: number): string
    local roll = rng(mix32(p * 131 + f * 17 + g, 0x85EBCA6B, mix32(seed, 0xC2B2AE35, 0x27D4EB2F)))()
    if size >= 5 or (tier == 5 and roll < LIMITED_DEAR) then
        return "limited"
    end
    roll = (if tier == 5 then (roll - LIMITED_DEAR) / (1 - LIMITED_DEAR) else roll)
    return if roll < ALWAYS_SHARE then "always" else "rotating"
end

export type Group = { id: string, park: number, floor: number, kind: string, keys: { string }, h: number? }

-- Car parks in the game's list that a player cannot use: Parq sells nothing there. They stay in the list, so the
-- numbers of the others (and the bays kept in saves) do not change; a bay bought there before stays yours.
Core.CLOSED = {
    ["Flamingo Lane Parking Deck"] = "police impound, no way in",
} :: { [string]: string }

-- The pool of a car park as its groups. `seed` changes the whole pool (the save keeps it). Some floors have none,
-- some 1, 2 or 3 side by side (sometimes two such groups), dear car parks also whole sections.
local function make_groups(p: number, seed: number): { Group }
    local park = Parks[p]
    local out: { Group } = {}
    if not park or Core.CLOSED[park.name] then
        return out
    end
    local taken: { [string]: boolean } = {}
    local rand = rng(p * 7919 + seed * 104729)
    local tier = park.tier
    for f = 1, park.floors do
        local rows = {}
        for r, row in park.rows do
            if row[8] == f then
                table.insert(rows, r)
            end
        end
        if #rows > 0 and rand() < FLOOR_CHANCE[tier] then
            local groups = 1
            if rand() < 0.25 then
                groups = 2
            end
            for g = 1, groups do
                local roll = rand()
                local size
                if rand() < SECTION_CHANCE[tier] then
                    size = if rand() < 0.5 then 5 else 6
                elseif roll < 0.45 then
                    size = 1
                elseif roll < 0.8 then
                    size = 2
                else
                    size = 3
                end
                -- a row long enough; else smaller
                local fits = {}
                while #fits == 0 and size >= 1 do
                    for _, r in rows do
                        if park.rows[r][7] >= size then
                            table.insert(fits, r)
                        end
                    end
                    if #fits == 0 then
                        size -= 1
                    end
                end
                if #fits > 0 then
                    local r = fits[1 + math.floor(rand() * #fits)]
                    local n = park.rows[r][7]
                    local start = 1 + math.floor(rand() * (n - size + 1))
                    local grp: Group = { id = p .. ":" .. f .. ":" .. g, park = p, floor = f,
                        kind = kind_of(p, f, g, seed, size, tier), keys = {} }
                    for i = start, start + size - 1 do
                        local k = p .. ":" .. r .. ":" .. i
                        if not taken[k] then -- a second group on the same bays keeps only the rest
                            taken[k] = true
                            table.insert(grp.keys, k)
                        end
                    end
                    if #grp.keys > 0 then
                        table.insert(out, grp)
                    end
                end
            end
        end
    end
    return out
end

-- Worked out once per car park and seed, and kept (for one seed: the story save's). All of them at once are too much for
-- one tick of VISE, which stops a script that takes too long: the app has Core.prepare do a few a tick first.
local pools = { seed = nil :: number?, done = 0, of = {} :: { [number]: { Group } } }
function Core.pool_groups(p: number, seed: number): { Group }
    if pools.seed ~= seed then
        pools.seed, pools.done, pools.of = seed, 0, {}
    end
    local g = pools.of[p]
    if g == nil then
        g = make_groups(p, seed)
        pools.of[p] = g
    end
    return g
end
-- The next `count` car parks of that seed; true once all are there.
function Core.prepare(seed: number, count: number): boolean
    if pools.seed ~= seed then
        pools.seed, pools.done, pools.of = seed, 0, {}
    end
    for _ = 1, count do
        if pools.done >= #Parks then
            break
        end
        pools.done += 1
        Core.bays(pools.done)
        Core.pool_groups(pools.done, seed)
    end
    return pools.done >= #Parks
end

-- The pool of a car park: bay key -> its kind.
function Core.pool(p: number, seed: number): { [string]: string }
    local out: { [string]: string } = {}
    for _, g in Core.pool_groups(p, seed) do
        for _, k in g.keys do
            out[k] = g.kind
        end
    end
    return out
end

-- The game's date as a day number (days since 1 January 2015; the game's month counts from 0).
function Core.day_number(year: number, month0: number, day: number): number
    local y, m = math.floor(year), math.floor(month0) + 1
    if m <= 2 then
        y -= 1
    end
    local era = y // 400
    local yoe = y - era * 400
    local doy = (153 * (m + (if m > 2 then -3 else 9)) + 2) // 5 + math.floor(day) - 1
    local doe = yoe * 365 + yoe // 4 - yoe // 100 + doy
    return math.max(0, era * 146097 + doe - 719468 - 16436)
end

-- The other way: "2019-09-04" for a day number.
function Core.day_text(n: number): string
    local z = math.floor(n) + 16436 + 719468
    local era = z // 146097
    local doe = z - era * 146097
    local yoe = (doe - doe // 1460 + doe // 36524 - doe // 146096) // 365
    local doy = doe - (365 * yoe + yoe // 4 - yoe // 100)
    local mp = (5 * doy + 2) // 153
    local dd = doy - (153 * mp + 2) // 5 + 1
    local mm = if mp < 10 then mp + 3 else mp - 9
    return string.format("%04d-%02d-%02d", yoe + era * 400 + (if mm <= 2 then 1 else 0), mm, dd)
end

local function between(rand: () -> number, r: { number }): number
    return r[1] + math.floor(rand() * (r[2] - r[1] + 1))
end

-- Who is on when: worked out once per seed and day for all car parks.
export type Window = { start: number, last: number }
type Plan = { seed: number, day: number, groups: { Group }, on: { [string]: Window } }
local plans = { seed = nil :: number?, days = {} :: { [number]: Plan }, n = 0, groups = {} :: { Group }, limited = {} :: { Group },
    windows = {} :: { { group: Group, start: number, last: number } }, t = -1, prev = 0, rand = nil :: (() -> number)? }

local function plan_for(seed: number, day: number): Plan
    if plans.seed ~= seed then
        plans.seed, plans.days, plans.n = seed, {}, 0
        plans.groups, plans.limited, plans.windows, plans.t, plans.prev = {}, {}, {}, -1, 0
        plans.rand = rng(mix32(seed, 0x2545F491, 0x6C8E9CF5))
        for p in Parks do
            for _, g in Core.pool_groups(p, seed) do
                table.insert(plans.groups, g)
                if g.kind == "limited" then
                    table.insert(plans.limited, g)
                end
            end
        end
    end
    local known = plans.days[day]
    if known then
        return known
    end
    local groups, limited, windows = plans.groups, plans.limited, plans.windows
    local on: { [string]: Window } = {}
    -- special offers: one at a time, each a limited group picked by the seed. The list of them grows up to the day
    -- asked for (a few hundred from 2015 on) and is kept.
    if #limited > 0 then
        local rand = plans.rand :: () -> number
        while #windows == 0 or windows[#windows].last < day do
            local start = plans.t + between(rand, LIMITED_GAP) + 1
            local last = start + between(rand, LIMITED_DAYS) - 1
            local i = 1 + math.floor(rand() * #limited)
            if i == plans.prev then
                i = i % #limited + 1
            end
            plans.prev, plans.t = i, last
            table.insert(windows, { group = limited[i], start = start, last = last })
        end
        for i = #windows, 1, -1 do
            local w = windows[i]
            if w.last < day then
                break
            end
            if w.start <= day then
                on[w.group.id] = { start = w.start, last = w.last }
                break
            end
        end
    end
    -- changing offers: each on its own cycle, there for a new number of days each time round
    for _, g in groups do
        if g.kind == "rotating" then
            local h = g.h
            if h == nil then
                h = 2166136261
                for i = 1, #g.id do
                    h = mix32(bit32.bxor(h, string.byte(g.id, i)), 16777619, 0)
                end
                h = mix32(h, 0x9E3779B1, mix32(seed, 0x7FEB352D, 0x846CA68B))
                g.h = h
            end
            local cycle = ROTATING_CYCLE[1] + h % (ROTATING_CYCLE[2] - ROTATING_CYCLE[1] + 1)
            local phase = (h // 64) % cycle
            local round = (day + phase) // cycle
            local len = ROTATING_ON[1] + mix32(round, 0x27D4EB2F, h) % (ROTATING_ON[2] - ROTATING_ON[1] + 1)
            len = math.min(len, cycle - 3)
            local into = (day + phase) % cycle
            if into < len then
                on[g.id] = { start = day - into, last = day - into + len - 1 }
            end
        end
    end
    if plans.n >= 16 then -- a week for the messages, and the days that pass while you play
        plans.days, plans.n = {}, 0
    end
    local made: Plan = { seed = seed, day = day, groups = groups, on = on }
    plans.days[day] = made
    plans.n += 1
    return made
end

-- The special offers on that day: group id -> its group and window (for the messages and the list).
-- The days Parq sends a message about a special offer: its first day, one in the middle and its last day.
function Core.special_message(e: { start: number, last: number }, day: number): string?
    if day == e.start then
        return "start"
    elseif day == e.last then
        return "last"
    elseif day == e.start + (e.last - e.start) // 2 then
        return "mid"
    end
    return nil
end

-- Parq's messages up to `day`, newest first: those of the last 7 days, at most 8, each {stamp, day, what, id,
-- park, free, keys}. A stamp grows with every message (day * 16 + its place that day). No message for an offer
-- whose bays are all yours.
Core.SMS_DAYS = 7
Core.SMS_MAX = 8
function Core.sms_list(seed: number, day: number, owned: { [string]: any }): { any }
    local out = {}
    for d = day - Core.SMS_DAYS + 1, day do
        local today = {}
        for id, e in Core.specials(seed, d) do
            local what = Core.special_message(e, d)
            if what then
                local free = 0
                for _, k in e.group.keys do
                    if not owned[k] then
                        free += 1
                    end
                end
                if free > 0 then
                    table.insert(today, { day = d, what = what, id = id, park = e.group.park, free = free, keys = e.group.keys })
                end
            end
        end
        table.sort(today, function(a, b) return a.id < b.id end)
        for i, m in today do
            if i <= 16 then
                m.stamp = d * 16 + (i - 1)
                table.insert(out, m)
            end
        end
    end
    local list = {}
    for i = #out, math.max(1, #out - Core.SMS_MAX + 1), -1 do
        table.insert(list, out[i])
    end
    return list
end

function Core.specials(seed: number, day: number): { [string]: { group: Group, start: number, last: number } }
    local pl = plan_for(seed, day)
    local out = {}
    for _, g in pl.groups do
        local w = pl.on[g.id]
        if w and g.kind == "limited" then
            out[g.id] = { group = g, start = w.start, last = w.last }
        end
    end
    return out
end

-- The bays of a car park that are for sale (key -> its kind): the permanent ones and, with the game's `day`, the
-- changing and special offers on that day. `owned` are bays the player has: never offered.
function Core.offers(p: number, seed: number, owned: { [string]: any }?, day: number?): { [string]: string }
    local out: { [string]: string } = {}
    local on = if day then plan_for(seed, day).on else nil
    for _, g in Core.pool_groups(p, seed) do
        if g.kind == "always" or (on and on[g.id]) then
            for _, k in g.keys do
                if not (owned and owned[k]) then
                    out[k] = g.kind
                end
            end
        end
    end
    return out
end

-- ------------------------------------------------------------------ prices

local BASE = { 22000, 34000, 52000, 80000, 125000 }

-- A small fixed wobble per bay (-1 .. 1), so neighbouring car parks of one tier do not all cost the same.
local function wobble(key: string): number
    local h = 2166136261
    for i = 1, #key do
        h = bit32.band(bit32.bxor(h, string.byte(key, i)) * 16777619, 0xFFFFFFFF)
    end
    return (h % 2001) / 1000 - 1
end

-- What a bay costs: the area (tier), the floor (the lowest dearer, the top one, often open to the sky,
-- cheaper), and whether the bay left or right of it can be bought too (each such neighbour adds 6 %: room to
-- grow). `buyable` holds the bays for sale and the player's own.
function Core.price(b: Bay, buyable: { [string]: any }): number
    local park = Parks[b.park]
    local v = BASE[park.tier]
    if b.floor == 1 then
        v *= 1.08
    elseif b.floor == park.floors then
        v *= 0.9
    end
    local nb = 0
    for _, i in { b.i - 1, b.i + 1 } do
        if buyable[b.park .. ":" .. b.row .. ":" .. i] then
            nb += 1
        end
    end
    v *= 1 + 0.06 * nb
    v *= 1 + 0.08 * wobble(b.key)
    return math.floor(v / 500 + 0.5) * 500
end

-- What selling pays back (80 %).
function Core.sell_price(paid: number): number
    return math.floor(paid * 0.8 / 100 + 0.5) * 100
end

-- Runs of bays side by side in the same row within a set (for "5 side by side").
function Core.run_length(b: Bay, set: { [string]: any }): number
    local n = 1
    local i = b.i - 1
    while set[b.park .. ":" .. b.row .. ":" .. i] do
        n += 1
        i -= 1
    end
    i = b.i + 1
    while set[b.park .. ":" .. b.row .. ":" .. i] do
        n += 1
        i += 1
    end
    return n
end

-- ------------------------------------------------------------------ the player's bays and the save

export type Car = { model: string, plate: string, bg: string }
-- g: the game garage (0 .. GARAGES-1) the bay's car park has; s: the bay's car slot in it (0 .. GARAGE_BAYS-1)
export type Owned = { key: string, paid: number, plate_on: boolean, car: Car?, g: number, s: number }
-- sms: Parq's messages read up to this one (a stamp, Core.sms_list), and the game conversation Parq's row sits
-- above in the phone (anchor) since which message (astamp)
export type Save = { seed: number, bays: { Owned }, sms: { read: number, anchor: number, astamp: number } }

-- A story save holds at most 4096 bytes: at most about 52 a bay, so at most this many bays (older saves could
-- hold 90: those still load).
Core.MAX_BAYS = 75
local LOAD_MAX = 90
-- The game garages (vise-parq-garage): one per car park you have bays in, so this many car parks, and this
-- many bays in each.
Core.GARAGES = 16
Core.GARAGE_BAYS = 20

local TILE_KEY: { [number]: string } = {}
for k, e in Plates.plates do
    TILE_KEY[e.tile] = k
end

local function clean(s: unknown, max: number): string
    if type(s) ~= "string" then
        return ""
    end
    local t = string.gsub(s, "[;,|%c]", " ")
    return string.sub(t, 1, max)
end

-- The save as one line: "S3;seed;key,paid/500,on,model,plate,plate picture,garage,slot;..." (model as hex without
-- 0x and leading zeros, the plate picture as its number in the atlas)
function Core.encode_save(sv: Save): string
    local parts = { "S3", tostring(math.floor(sv.seed)) }
    for _, o in sv.bays do
        local c = o.car
        local model, plate, tile = "", "", ""
        if c then
            model = string.gsub(string.upper(string.gsub(c.model, "^0[xX]", "")), "^0+", "")
            plate = clean(c.plate, 8)
            local e = Plates.plates[c.bg]
            tile = if e then tostring(e.tile) else ""
        end
        table.insert(parts, table.concat({ o.key, tostring(math.floor(o.paid / 500 + 0.5)),
            if o.plate_on then "1" else "0", model, plate, tile, tostring(o.g), tostring(o.s) }, ","))
    end
    local m = sv.sms
    if m and (m.read ~= 0 or m.anchor ~= 0) then
        table.insert(parts, string.format("M%d,%d,%d", m.read, m.anchor, m.astamp))
    end
    return table.concat(parts, ";")
end

-- The other way; a fresh save (a new seed from `seed_hint`) for anything that is not a save.
function Core.decode_save(s: unknown, seed_hint: number?): Save
    local sv: Save = { seed = math.floor((seed_hint or 1) % 1000000) + 1, bays = {}, sms = { read = 0, anchor = 0, astamp = 0 } }
    if type(s) ~= "string" then
        return sv
    end
    local parts = string.split(s, ";")
    if parts[1] ~= "S2" and parts[1] ~= "S3" then
        return sv
    end
    sv.seed = tonumber(parts[2]) or sv.seed
    local seen = {}
    for i = 3, #parts do
        local f = string.split(parts[i], ",")
        local key = f[1] or ""
        if string.sub(key, 1, 1) == "M" then
            sv.sms = { read = math.floor(tonumber(string.sub(key, 2)) or 0), anchor = math.floor(tonumber(f[2]) or 0),
                astamp = math.floor(tonumber(f[3]) or 0) }
        end
        if Core.bay(key) and not seen[key] and #sv.bays < LOAD_MAX then
            seen[key] = true
            local o: Owned = { key = key, paid = (tonumber(f[2]) or 0) * 500, plate_on = f[3] ~= "0", car = nil,
                g = tonumber(f[7]) or -1, s = tonumber(f[8]) or -1 }
            local m = f[4] or ""
            if m ~= "" and #m <= 16 and string.match(m, "^%x+$") then
                o.car = { model = "0x" .. string.rep("0", 16 - #m) .. m, plate = f[5] or "",
                    bg = TILE_KEY[tonumber(f[6]) or -1] or Core.DEFAULT_PLATE }
            end
            table.insert(sv.bays, o)
        end
    end
    Core.fix_garages(sv)
    return sv
end

-- ------------------------------------------------------------------ the game garages

local function park_of(key: string): number
    return tonumber(string.match(key, "^(%d+):")) or 0
end

-- A copy of your bays beside the story saves (scripts\.data), one line a playthrough (its seed), the newest first:
-- "seed|day|save". A save editor that writes the story save anew drops Parq's part of it (and ViceGarage's own file
-- stays): then the app offers these back.
Core.BACKUPS = 5
-- (No bays: the playthrough's line goes, so nothing you sold comes back.)
function Core.backup_put(text: string?, sv: Save, day: number?): string
    local out = {}
    if #sv.bays > 0 then
        out[1] = string.format("%d|%d|%s", math.floor(sv.seed), math.floor(day or 0), Core.encode_save(sv))
    end
    for line in string.gmatch(text or "", "[^\n]+") do
        local seed = string.match(line, "^(%d+)|%d+|")
        if seed and tonumber(seed) ~= math.floor(sv.seed) and #out < Core.BACKUPS then
            table.insert(out, line)
        end
    end
    return table.concat(out, "\n")
end
export type Backup = { seed: number, day: number, save: Save }
function Core.backup_list(text: string?, but_seed: number?): { Backup }
    local out = {}
    for line in string.gmatch(text or "", "[^\n]+") do
        local seed, day, blob = string.match(line, "^(%d+)|(%d+)|(.+)$")
        if seed and tonumber(seed) ~= but_seed then
            local sv = Core.decode_save(blob)
            if #sv.bays > 0 then
                table.insert(out, { seed = sv.seed, day = tonumber(day) :: number, save = sv })
            end
        end
    end
    return out
end

-- Where a new bay of `key` goes: its car park's garage (a free one when the player has no bay there yet) and the
-- lowest free slot in it. nil and why ("parks": bays in too many car parks, "park_full": this one is full).
function Core.place_for(sv: Save, key: string): (number?, number?, string?)
    local p = park_of(key)
    local g: number? = nil
    local used_g: { [number]: boolean } = {}
    local used_s: { [number]: boolean } = {}
    for _, o in sv.bays do
        if o.g >= 0 then
            used_g[o.g] = true
            if park_of(o.key) == p then
                g = o.g
                used_s[o.s] = true
            end
        end
    end
    if g == nil then
        for i = 0, Core.GARAGES - 1 do
            if not used_g[i] then
                g = i
                break
            end
        end
        if g == nil then
            return nil, nil, "parks"
        end
    end
    for slot = 0, Core.GARAGE_BAYS - 1 do
        if not used_s[slot] then
            return g, slot, nil
        end
    end
    return nil, nil, "park_full"
end

-- Every bay a garage and a slot of its own, one garage per car park (older saves had none). A bay that fits in
-- none keeps -1: it is a bay, but not part of a game garage.
function Core.fix_garages(sv: Save)
    local park_g: { [number]: number } = {}
    local g_park: { [number]: number } = {}
    local slots: { [number]: { [number]: boolean } } = {}
    local later: { Owned } = {}
    for _, o in sv.bays do
        local p = park_of(o.key)
        local ok = o.g >= 0 and o.g < Core.GARAGES and o.s >= 0 and o.s < Core.GARAGE_BAYS
            and (park_g[p] == nil or park_g[p] == o.g) and (g_park[o.g] == nil or g_park[o.g] == p)
            and not (slots[o.g] and slots[o.g][o.s])
        if ok then
            park_g[p], g_park[o.g] = o.g, p
            slots[o.g] = slots[o.g] or {}
            slots[o.g][o.s] = true
        else
            o.g, o.s = -1, -1
            table.insert(later, o)
        end
    end
    for _, o in later do
        local g, slot = Core.place_for(sv, o.key)
        if g and slot then
            o.g, o.s = g, slot
        end
    end
end

-- What the garage plugin needs: "g|slot,x,y,z,heading|...;g|..." for every garage in use. heading(b) is the
-- heading a car stands at in that bay (nose to the lane).
-- The sign stands on the bay's back line; the game puts a car of your garage this far from the bay's middle
-- towards the lane, so a long car (half length up to 2.75 m) still keeps 0.35 m from the sign.
Core.SIGN_IN = 0.05 -- how far inside the back line the sign's pole stands
function Core.car_shift(b: Bay): number
    return math.clamp(3.1 - (b.d - Core.SIGN_IN), 0, 1.0)
end

-- Where the sign's pole stands: depth t from the bay middle towards its back side, and the floor height there.
-- The back line, or up to SIGN_REACH behind it when a wheel stop or a kerb is in the way: the first spot with a
-- flat floor around the pole. ground(t, lat) is the floor height at depth t and lat to the side, nil while the
-- game has no floor there yet; then nil, nil: ask again later. No flat spot: the back line, floor unknown.
Core.SIGN_REACH = 1.0
local AROUND = { { 0.1, 0 }, { -0.1, 0 }, { 0, 0.1 }, { 0, -0.1 } }
function Core.sign_spot(b: Bay, ground: (number, number) -> number?): (number?, number?)
    local base = b.d - Core.SIGN_IN
    for i = 0, math.floor(Core.SIGN_REACH / 0.05 + 0.5) do
        local t = base + i * 0.05
        local z0 = ground(t, 0)
        if z0 == nil then
            return nil, nil
        end
        local lo, hi = z0, z0
        for _, d in AROUND do
            local z = ground(t + d[1], d[2])
            if z == nil then
                return nil, nil
            end
            lo, hi = math.min(lo, z), math.max(hi, z)
        end
        if hi - lo <= 0.03 and z0 - b.z > -0.15 and z0 - b.z < 0.3 then
            return t, z0
        end
    end
    return base, nil
end

function Core.garage_layout(sv: Save, heading: (Bay) -> number, spot: ((Bay) -> (number, number))?): string
    local by: { [number]: { string } } = {}
    for _, o in sv.bays do
        local b = Core.bay(o.key)
        if b and o.g >= 0 then
            local l = by[o.g] or {}
            by[o.g] = l
            local x, y = b.x, b.y
            if spot then
                x, y = spot(b)
            end
            local at = string.format("%d,%.2f,%.2f,%.2f,%.4f", o.s, x, y, b.z, heading(b))
            if b.d > 3.5 then
                at ..= string.format(",%.2f", b.d) -- a deep bay: how far from there a car still stands in it
            end
            table.insert(l, at)
        end
    end
    local out = {}
    for g = 0, Core.GARAGES - 1 do
        local l = by[g]
        if l then
            table.sort(l)
            table.insert(out, tostring(g) .. "|" .. table.concat(l, "|"))
        end
    end
    return table.concat(out, ";")
end

-- The car park whose garage you are at: `was` is the one so far. Your bays count, not the car park's middle: in
-- long car parks many bays are further than 70 m from it, or nearer to the middle of the next one. One garage at a
-- time (as the game): it stays until you leave, or stand at your bays of another car park.
function Core.garage_park(sv: Save, was: number?, x: number, y: number): number?
    local near: { [number]: number } = {} -- car park -> metres to your nearest bay there
    local best: number? = nil
    for _, o in sv.bays do
        local b = Core.bay(o.key)
        if b then
            local d = Core.dist2d(x, y, b.x, b.y)
            if d < (near[b.park] or math.huge) then
                near[b.park] = d
            end
        end
    end
    for p, d in near do
        if best == nil or d < near[best] or (d == near[best] and p < best) then
            best = p
        end
    end
    if best == nil then
        return nil
    end
    local at = near[best]
    if was and near[was] and best ~= was and at >= 12 then
        local w = Parks[was]
        if near[was] < 100 or Core.dist2d(x, y, w.x, w.y) < 100 then
            return was
        end
    end
    local c = Parks[best]
    local far = if best == was then 100 else 70
    return if at < far or Core.dist2d(x, y, c.x, c.y) < far then best else nil
end

-- The garage of a car park, if the player has bays there.
function Core.garage_of(sv: Save, p: number): number?
    for _, o in sv.bays do
        if o.g >= 0 and park_of(o.key) == p then
            return o.g
        end
    end
    return nil
end

function Core.owned_set(sv: Save): { [string]: Owned }
    local s = {}
    for _, o in sv.bays do
        s[o.key] = o
    end
    return s
end

-- The player's bays grouped by car park, nearest car park first; within one by floor and number.
function Core.my_groups(sv: Save, px: number, py: number): { { park: number, dist: number, bays: { Owned } } }
    local by: { [number]: { Owned } } = {}
    for _, o in sv.bays do
        local b = Core.bay(o.key)
        if b then
            by[b.park] = by[b.park] or {}
            table.insert(by[b.park], o)
        end
    end
    local out = {}
    for p, list in by do
        table.sort(list, function(a, b)
            local ba, bb = Core.bay(a.key) :: Bay, Core.bay(b.key) :: Bay
            if ba.floor ~= bb.floor then
                return ba.floor < bb.floor
            end
            return ba.no < bb.no
        end)
        table.insert(out, { park = p, dist = Core.dist2d(px, py, Parks[p].x, Parks[p].y), bays = list })
    end
    table.sort(out, function(a, b)
        return a.dist < b.dist
    end)
    return out
end

-- ------------------------------------------------------------------ plates

-- The plate entry for a background key (either byte order), or nil.
function Core.plate(bg: string): any
    local P = Plates.plates
    local e = P[string.upper(bg)]
    if e then
        return e, string.upper(bg)
    end
    if #bg == 16 then
        local r = {}
        for i = 15, 1, -2 do
            table.insert(r, string.sub(bg, i, i + 1))
        end
        local k = string.upper(table.concat(r))
        if P[k] then
            return P[k], k
        end
    end
    return nil, nil
end

Core.DEFAULT_PLATE = "51BD3D233BD5DCC1" -- the Leonida plate with the flamingo

-- ------------------------------------------------------------------ text

function Core.format_price(n: number): string
    local s = tostring(math.floor(math.abs(n)))
    local out = ""
    while #s > 3 do
        out = "," .. string.sub(s, -3) .. out
        s = string.sub(s, 1, -4)
    end
    return (if n < 0 then "-$" else "$") .. s .. out
end

function Core.format_distance(m: number): string
    if m < 1000 then
        return string.format("%d m", math.floor(m / 10 + 0.5) * 10)
    end
    return string.format("%.1f km", m / 1000)
end

-- Words. Latin languages first; ru, ja, ko, zh need the game's own font (the app checks that and shows
-- English where the font has no such letters).
type Lang = { [string]: string }
Core.LANGS = {
    en = {
        app = "Parq", mine = "My spots", buy = "Buy", spots = "%d spots", spot = "Spot %d", floor = "Level %d",
        free = "%d free", from = "from %s", none_mine = "No concrete in your name yet. Have a look under Buy.", here = "You are here",
        buy_now = "Buy", route = "Route", sell = "Sell", sell_ask = "Sell for %s?", yes = "Yes", no = "No",
        plate = "Plate on sign", on = "On", off = "Off", car = "Car", no_car = "Park a car here",
        bought = "Spot %d is yours. Welcome to the concrete elite!", sold = "Sold for %s. Concrete comes and goes.", no_money = "Your account says no.", no_pay = "Paying is not possible right now",
        route_set = "Route set", nothing = "All gone here. Concrete is in demand.", side = "%d side by side", taken = "taken",
        yours = "yours", for_sale = "for sale", paying = "Paying...", nearby = "Nearby", park = "Car park",
        full = "You hold the most spots there can be",
        garage_parks = "Your spots are in the most car parks there can be",
        garage_full = "This car park has the most spots there can be",
        sell_car = "A car stands there: take it out first",
        old_files = "Delete the old Parq files in plugins\\ and scripts\\ (list in vise.log)",
        restore_head = "This save has none of your Parq bays (a save editor?)", restore_row = "Bring back your bays (%d)", restore_no = "Start fresh here", restored = "Your bays are back (%d)",
        sell_there = "Drive to the car park to sell this spot",
        spots_one = "1 spot",
        you = "You",
        floor_of = "Level %d of %d",
        none_floor = "Nothing for sale on this level",
        buy_ask = "Buy spot %d for %s?",
        empire = "Your empire", parks_n = "%d car parks", parks_one = "1 car park", worth = "worth %s",
        owned_band = "Yours",
        kind_always = "Permanent offer", kind_rotating = "Changing offer", kind_limited = "Special offer",
        sms_start = "Special offer at %s: %s, only for a few days. Have a look in Parq.",
        sms_last = "Last day: the special offer at %s ends today.",
        sms_mid = "Don't forget: the special offer at %s is still on. Have a look in Parq.",
    },
    de = {
        app = "Parq", mine = "Meine Plätze", buy = "Kaufen", spots = "%d Plätze", spot = "Platz %d", floor = "Ebene %d",
        free = "%d frei", from = "ab %s", none_mine = "Noch kein Beton auf deinen Namen. Schau unter Kaufen.", here = "Du stehst hier",
        buy_now = "Kaufen", route = "Route", sell = "Verkaufen", sell_ask = "Für %s verkaufen?", yes = "Ja", no = "Nein",
        plate = "Kennzeichen am Schild", on = "An", off = "Aus", car = "Auto", no_car = "Park hier ein Auto",
        bought = "Platz %d gehört dir. Willkommen im Beton-Adel!", sold = "Für %s verkauft. Beton kommt und geht.", no_money = "Dein Konto sagt nein.", no_pay = "Bezahlen geht gerade nicht",
        route_set = "Route gesetzt", nothing = "Hier ist alles weg. Beton ist gefragt.", side = "%d nebeneinander", taken = "vergeben",
        yours = "deins", for_sale = "zu kaufen", paying = "Bezahle...", nearby = "In der Nähe", park = "Parkhaus",
        full = "Mehr Plätze gehen nicht",
        garage_parks = "Du hast schon Plätze in so vielen Parkhäusern wie möglich",
        garage_full = "In diesem Parkhaus gehen nicht mehr Plätze",
        sell_car = "Da steht ein Auto: fahr es erst raus",
        old_files = "Alte Parq-Dateien in plugins\\ und scripts\\ löschen (Liste in vise.log)",
        restore_head = "In diesem Spielstand fehlen deine Parq-Plätze (Save-Editor?)", restore_row = "Deine Plätze zurückholen (%d)", restore_no = "Hier neu anfangen", restored = "Deine Plätze sind zurück (%d)",
        sell_there = "Fahr zum Parkhaus, um den Platz zu verkaufen",
        spots_one = "1 Platz",
        you = "Du",
        floor_of = "Ebene %d von %d",
        none_floor = "Auf dieser Ebene ist nichts frei",
        buy_ask = "Platz %d für %s kaufen?",
        empire = "Dein Imperium", parks_n = "%d Parkhäuser", parks_one = "1 Parkhaus", worth = "Wert %s",
        owned_band = "Gehört dir",
        kind_always = "Dauerangebot", kind_rotating = "Wechselndes Angebot", kind_limited = "Sonderangebot",
        sms_start = "Sonderangebot in %s: %s, nur für ein paar Tage. Schau in Parq rein.",
        sms_last = "Letzter Tag: Das Sonderangebot in %s endet heute.",
        sms_mid = "Nicht vergessen: Das Sonderangebot in %s läuft noch. Schau in Parq rein.",
    },
    fr = {
        app = "Parq", mine = "Mes places", buy = "Acheter", spots = "%d places", spot = "Place %d", floor = "Niveau %d",
        free = "%d libres", from = "dès %s", none_mine = "Aucun béton à votre nom. Regardez sous Acheter.", here = "Vous êtes ici",
        buy_now = "Acheter", route = "Itinéraire", sell = "Vendre", sell_ask = "Vendre pour %s ?", yes = "Oui", no = "Non",
        plate = "Plaque sur le panneau", on = "Oui", off = "Non", car = "Voiture", no_car = "Garez une voiture ici",
        bought = "La place %d est à vous. Vous voilà magnat du béton !", sold = "Vendue pour %s. Le béton va et vient.", no_money = "Votre compte dit non.", no_pay = "Paiement impossible pour l'instant",
        route_set = "Itinéraire défini", nothing = "Tout est parti ici. Le béton s'arrache.", side = "%d côte à côte", taken = "prise",
        yours = "à vous", for_sale = "à vendre", paying = "Paiement...", nearby = "À proximité", park = "Parking",
        full = "Nombre maximal de places atteint",
        garage_parks = "Vos places sont déjà dans le nombre maximal de parkings",
        garage_full = "Ce parking a déjà le nombre maximal de places",
        sell_car = "Une voiture y est garée : sortez-la d'abord",
        old_files = "Supprimez les anciens fichiers Parq dans plugins\\ et scripts\\ (liste dans vise.log)",
        restore_head = "Cette sauvegarde n'a pas vos places Parq (éditeur de sauvegarde ?)", restore_row = "Récupérer vos places (%d)", restore_no = "Recommencer ici", restored = "Vos places sont de retour (%d)",
        sell_there = "Rendez-vous au parking pour vendre cette place",
        spots_one = "1 place",
        you = "Vous",
        floor_of = "Niveau %d sur %d",
        none_floor = "Rien à vendre à ce niveau",
        buy_ask = "Acheter la place %d pour %s ?",
        empire = "Votre empire", parks_n = "%d parkings", parks_one = "1 parking", worth = "valeur %s",
        owned_band = "À vous",
        kind_always = "Offre permanente", kind_rotating = "Offre variable", kind_limited = "Offre spéciale",
        sms_start = "Offre spéciale à %s : %s, pour quelques jours seulement. Jette un œil à Parq.",
        sms_last = "Dernier jour : l'offre spéciale à %s se termine aujourd'hui.",
        sms_mid = "N'oublie pas : l'offre spéciale à %s est toujours là. Jette un œil à Parq.",
    },
    es = {
        app = "Parq", mine = "Mis plazas", buy = "Comprar", spots = "%d plazas", spot = "Plaza %d", floor = "Planta %d",
        free = "%d libres", from = "desde %s", none_mine = "Aún no hay hormigón a tu nombre. Mira en Comprar.", here = "Estás aquí",
        buy_now = "Comprar", route = "Ruta", sell = "Vender", sell_ask = "¿Vender por %s?", yes = "Sí", no = "No",
        plate = "Matrícula en el cartel", on = "Sí", off = "No", car = "Coche", no_car = "Aparca un coche aquí",
        bought = "La plaza %d es tuya. ¡Ya eres magnate del hormigón!", sold = "Vendida por %s. El hormigón va y viene.", no_money = "Tu cuenta dice que no.", no_pay = "Ahora no se puede pagar",
        route_set = "Ruta marcada", nothing = "Aquí se agotó todo. El hormigón vuela.", side = "%d juntas", taken = "ocupada",
        yours = "tuya", for_sale = "en venta", paying = "Pagando...", nearby = "Cerca", park = "Aparcamiento",
        full = "Ya tienes el máximo de plazas",
        garage_parks = "Ya tienes plazas en el máximo de aparcamientos",
        garage_full = "Este aparcamiento ya tiene el máximo de plazas",
        sell_car = "Hay un coche aparcado: sácalo primero",
        old_files = "Borra los archivos antiguos de Parq en plugins\\ y scripts\\ (lista en vise.log)",
        restore_head = "Esta partida no tiene tus plazas de Parq (¿editor de partidas?)", restore_row = "Recuperar tus plazas (%d)", restore_no = "Empezar de cero aquí", restored = "Tus plazas han vuelto (%d)",
        sell_there = "Ve al aparcamiento para vender esta plaza",
        spots_one = "1 plaza",
        you = "Tú",
        floor_of = "Planta %d de %d",
        none_floor = "Nada en venta en esta planta",
        buy_ask = "¿Comprar la plaza %d por %s?",
        empire = "Tu imperio", parks_n = "%d aparcamientos", parks_one = "1 aparcamiento", worth = "valor %s",
        owned_band = "Tuya",
        kind_always = "Oferta permanente", kind_rotating = "Oferta cambiante", kind_limited = "Oferta especial",
        sms_start = "Oferta especial en %s: %s, solo unos días. Echa un vistazo en Parq.",
        sms_last = "Último día: la oferta especial en %s termina hoy.",
        sms_mid = "No lo olvides: la oferta especial en %s sigue en pie. Echa un vistazo en Parq.",
    },
    it = {
        app = "Parq", mine = "I miei posti", buy = "Compra", spots = "%d posti", spot = "Posto %d", floor = "Piano %d",
        free = "%d liberi", from = "da %s", none_mine = "Ancora nessun cemento a tuo nome. Guarda in Compra.", here = "Sei qui",
        buy_now = "Compra", route = "Percorso", sell = "Vendi", sell_ask = "Vendere per %s?", yes = "Sì", no = "No",
        plate = "Targa sul cartello", on = "Sì", off = "No", car = "Auto", no_car = "Parcheggia un'auto qui",
        bought = "Il posto %d è tuo. Ora sei un magnate del cemento!", sold = "Venduto per %s. Il cemento va e viene.", no_money = "Il tuo conto dice di no.", no_pay = "Pagamento non possibile ora",
        route_set = "Percorso impostato", nothing = "Qui è tutto esaurito. Il cemento va a ruba.", side = "%d affiancati", taken = "occupato",
        yours = "tuo", for_sale = "in vendita", paying = "Pagamento...", nearby = "Vicino", park = "Parcheggio",
        full = "Hai già il numero massimo di posti",
        garage_parks = "Hai già posti nel numero massimo di parcheggi",
        garage_full = "Questo parcheggio ha già il numero massimo di posti",
        sell_car = "C'è un'auto parcheggiata: portala via prima",
        old_files = "Elimina i vecchi file di Parq in plugins\\ e scripts\\ (elenco in vise.log)",
        restore_head = "Questo salvataggio non ha i tuoi posti Parq (editor di salvataggi?)", restore_row = "Recupera i tuoi posti (%d)", restore_no = "Ricomincia da qui", restored = "I tuoi posti sono tornati (%d)",
        sell_there = "Vai al parcheggio per vendere questo posto",
        spots_one = "1 posto",
        you = "Tu",
        floor_of = "Piano %d di %d",
        none_floor = "Niente in vendita su questo piano",
        buy_ask = "Comprare il posto %d per %s?",
        empire = "Il tuo impero", parks_n = "%d parcheggi", parks_one = "1 parcheggio", worth = "valore %s",
        owned_band = "Tuo",
        kind_always = "Offerta fissa", kind_rotating = "Offerta variabile", kind_limited = "Offerta speciale",
        sms_start = "Offerta speciale a %s: %s, solo per pochi giorni. Dai un'occhiata su Parq.",
        sms_last = "Ultimo giorno: l'offerta speciale a %s finisce oggi.",
        sms_mid = "Non dimenticare: l'offerta speciale a %s è ancora attiva. Dai un'occhiata a Parq.",
    },
    pt = {
        app = "Parq", mine = "Minhas vagas", buy = "Comprar", spots = "%d vagas", spot = "Vaga %d", floor = "Piso %d",
        free = "%d livres", from = "a partir de %s", none_mine = "Nenhum concreto no seu nome ainda. Veja em Comprar.", here = "Você está aqui",
        buy_now = "Comprar", route = "Rota", sell = "Vender", sell_ask = "Vender por %s?", yes = "Sim", no = "Não",
        plate = "Placa no letreiro", on = "Sim", off = "Não", car = "Carro", no_car = "Estacione um carro aqui",
        bought = "A vaga %d é sua. Agora você é magnata do concreto!", sold = "Vendida por %s. Concreto vem e vai.", no_money = "Sua conta diz não.", no_pay = "Pagamento indisponível agora",
        route_set = "Rota definida", nothing = "Acabou tudo aqui. Concreto está em alta.", side = "%d lado a lado", taken = "ocupada",
        yours = "sua", for_sale = "à venda", paying = "Pagando...", nearby = "Por perto", park = "Estacionamento",
        full = "Você já tem o máximo de vagas",
        garage_parks = "Você já tem vagas no máximo de estacionamentos",
        garage_full = "Este estacionamento já tem o máximo de vagas",
        sell_car = "Há um carro ali: tire-o primeiro",
        old_files = "Apague os arquivos antigos do Parq em plugins\\ e scripts\\ (lista em vise.log)",
        restore_head = "Este save não tem as suas vagas do Parq (editor de save?)", restore_row = "Recuperar suas vagas (%d)", restore_no = "Começar do zero aqui", restored = "Suas vagas voltaram (%d)",
        sell_there = "Vá ao estacionamento para vender esta vaga",
        spots_one = "1 vaga",
        you = "Você",
        floor_of = "Piso %d de %d",
        none_floor = "Nada à venda neste piso",
        buy_ask = "Comprar a vaga %d por %s?",
        empire = "Seu império", parks_n = "%d estacionamentos", parks_one = "1 estacionamento", worth = "valor %s",
        owned_band = "Sua",
        kind_always = "Oferta permanente", kind_rotating = "Oferta rotativa", kind_limited = "Oferta especial",
        sms_start = "Oferta especial em %s: %s, só por alguns dias. Dá uma olhada no Parq.",
        sms_last = "Último dia: a oferta especial em %s termina hoje.",
        sms_mid = "Não te esqueças: a oferta especial em %s ainda está a decorrer. Dá uma olhadela no Parq.",
    },
    pl = {
        app = "Parq", mine = "Moje miejsca", buy = "Kup", spots = "%d miejsc", spot = "Miejsce %d", floor = "Poziom %d",
        free = "%d wolne", from = "od %s", none_mine = "Jeszcze żadnego betonu na twoje nazwisko. Zajrzyj do Kup.", here = "Jesteś tutaj",
        buy_now = "Kup", route = "Trasa", sell = "Sprzedaj", sell_ask = "Sprzedać za %s?", yes = "Tak", no = "Nie",
        plate = "Tablica na znaku", on = "Wł.", off = "Wył.", car = "Auto", no_car = "Zaparkuj tu auto",
        bought = "Miejsce %d jest twoje. Witaj wśród betonowych magnatów!", sold = "Sprzedane za %s. Beton przychodzi i odchodzi.", no_money = "Twoje konto mówi nie.", no_pay = "Płatność teraz niemożliwa",
        route_set = "Trasa ustawiona", nothing = "Tu wszystko wykupione. Beton idzie jak woda.", side = "%d obok siebie", taken = "zajęte",
        yours = "twoje", for_sale = "na sprzedaż", paying = "Płacę...", nearby = "W pobliżu", park = "Parking",
        full = "Masz już maksymalną liczbę miejsc",
        garage_parks = "Masz już miejsca w maksymalnej liczbie parkingów",
        garage_full = "Ten parking ma już maksymalną liczbę miejsc",
        sell_car = "Stoi tam auto: najpierw je wyprowadź",
        old_files = "Usuń stare pliki Parq w plugins\\ i scripts\\ (lista w vise.log)",
        restore_head = "W tym zapisie brak twoich miejsc Parq (edytor zapisów?)", restore_row = "Przywróć swoje miejsca (%d)", restore_no = "Zacznij tu od nowa", restored = "Twoje miejsca wróciły (%d)",
        sell_there = "Jedź na parking, aby sprzedać to miejsce",
        spots_one = "1 miejsce",
        you = "Ty",
        floor_of = "Poziom %d z %d",
        none_floor = "Na tym poziomie nic nie ma",
        buy_ask = "Kupić miejsce %d za %s?",
        empire = "Twoje imperium", parks_n = "Parkingi: %d", parks_one = "1 parking", worth = "wartość %s",
        owned_band = "Twoje",
        kind_always = "Stała oferta", kind_rotating = "Zmienna oferta", kind_limited = "Oferta specjalna",
        sms_start = "Oferta specjalna w %s: %s, tylko przez kilka dni. Zajrzyj do Parq.",
        sms_last = "Ostatni dzień: oferta specjalna w %s kończy się dziś.",
        sms_mid = "Nie zapomnij: oferta specjalna w %s wciąż trwa. Zajrzyj do Parq.",
    },
    ru = {
        app = "Parq", mine = "Мои места", buy = "Купить", spots = "Мест: %d", spot = "Место %d", floor = "Уровень %d",
        free = "Свободно: %d", from = "от %s", none_mine = "На тебя пока не записано ни метра бетона. Загляни в Купить.", here = "Вы здесь",
        buy_now = "Купить", route = "Маршрут", sell = "Продать", sell_ask = "Продать за %s?", yes = "Да", no = "Нет",
        plate = "Номер на табличке", on = "Вкл.", off = "Выкл.", car = "Машина", no_car = "Поставьте сюда машину",
        bought = "Место %d твоё. Добро пожаловать в бетонную элиту!", sold = "Продано за %s. Бетон приходит и уходит.", no_money = "Твой счёт говорит нет.", no_pay = "Оплата сейчас невозможна",
        route_set = "Маршрут проложен", nothing = "Здесь всё раскупили. Бетон нарасхват.", side = "%d подряд", taken = "занято",
        yours = "ваше", for_sale = "продаётся", paying = "Оплата...", nearby = "Рядом", park = "Парковка",
        full = "Больше мест купить нельзя",
        garage_parks = "У вас уже места в максимальном числе парковок",
        garage_full = "На этой парковке уже максимум мест",
        sell_car = "Там стоит машина: сначала уберите её",
        old_files = "Удалите старые файлы Parq в plugins\\ и scripts\\ (список в vise.log)",
        restore_head = "В этом сохранении нет ваших мест Parq (редактор сохранений?)", restore_row = "Вернуть ваши места (%d)", restore_no = "Начать здесь заново", restored = "Ваши места вернулись (%d)",
        sell_there = "Приезжайте на парковку, чтобы продать это место",
        spots_one = "1 место",
        you = "Вы",
        floor_of = "Уровень %d из %d",
        none_floor = "На этом уровне ничего не продаётся",
        buy_ask = "Купить место %d за %s?",
        empire = "Твоя империя", parks_n = "Парковок: %d", parks_one = "1 парковка", worth = "стоимость %s",
        owned_band = "Твоё",
        kind_always = "Постоянное предложение", kind_rotating = "Меняющееся предложение", kind_limited = "Спецпредложение",
        sms_start = "Спецпредложение в %s: %s, всего несколько дней. Загляните в Parq.",
        sms_last = "Последний день: спецпредложение в %s заканчивается сегодня.",
        sms_mid = "Не забудь: спецпредложение в %s всё ещё действует. Загляни в Parq.",
    },
    ja = {
        app = "Parq", mine = "マイ駐車枠", buy = "購入", spots = "%d枠", spot = "%d番", floor = "%d階",
        free = "空き%d", from = "%sから", none_mine = "まだあなた名義のコンクリートはありません。「購入」を見てみよう。", here = "現在地",
        buy_now = "購入", route = "ルート", sell = "売却", sell_ask = "%sで売却しますか？", yes = "はい", no = "いいえ",
        plate = "看板にナンバー", on = "オン", off = "オフ", car = "車", no_car = "ここに車を停めてください",
        bought = "%d番はあなたのもの。ようこそ、コンクリート界のエリートへ!", sold = "%sで売却。コンクリートは巡るもの。", no_money = "口座が「無理」と言っています。", no_pay = "現在支払いできません",
        route_set = "ルートを設定しました", nothing = "ここは完売。コンクリートは大人気。", side = "%d枠並び", taken = "使用中",
        yours = "所有", for_sale = "販売中", paying = "支払い中...", nearby = "付近", park = "立体駐車場",
        full = "これ以上は購入できません",
        garage_parks = "これ以上の立体駐車場では購入できません",
        garage_full = "この立体駐車場ではこれ以上購入できません",
        sell_car = "車が停まっています。先に出してください",
        old_files = "plugins\\ と scripts\\ の古いParqファイルを削除してください（一覧は vise.log）",
        restore_head = "このセーブにParqの駐車枠がありません（セーブエディタ？）", restore_row = "駐車枠を戻す（%d）", restore_no = "ここで最初から", restored = "駐車枠が戻りました（%d）",
        sell_there = "この区画を売るには立体駐車場へ行ってください",
        spots_one = "1枠",
        you = "現在地",
        floor_of = "%d階 / %d",
        none_floor = "この階に売り枠はありません",
        buy_ask = "%d番を%sで購入しますか？",
        empire = "あなたの帝国", parks_n = "駐車場 %d か所", parks_one = "駐車場 1 か所", worth = "価値 %s",
        owned_band = "あなたのもの",
        kind_always = "常設", kind_rotating = "入れ替わり", kind_limited = "期間限定",
        sms_start = "期間限定：%s で %s、数日間だけ。Parq をチェック。",
        sms_last = "最終日：%s の期間限定オファーは今日で終了。",
        sms_mid = "お忘れなく：%s の期間限定オファーはまだ開催中。Parq をチェック。",
    },
    ko = {
        app = "Parq", mine = "내 주차칸", buy = "구매", spots = "%d칸", spot = "%d번", floor = "%d층",
        free = "빈칸 %d", from = "%s부터", none_mine = "아직 당신 명의의 콘크리트가 없어요. 구매에서 둘러보세요.", here = "현재 위치",
        buy_now = "구매", route = "경로", sell = "판매", sell_ask = "%s에 판매할까요?", yes = "예", no = "아니요",
        plate = "표지판 번호판", on = "켬", off = "끔", car = "차량", no_car = "여기에 차를 세우세요",
        bought = "%d번은 이제 당신 것. 콘크리트 엘리트가 되신 걸 환영해요!", sold = "%s에 팔렸어요. 콘크리트는 돌고 돌아요.", no_money = "계좌가 안 된대요.", no_pay = "지금은 결제할 수 없습니다",
        route_set = "경로 설정됨", nothing = "여기는 매진. 콘크리트가 인기예요.", side = "%d칸 연속", taken = "사용 중",
        yours = "소유", for_sale = "판매 중", paying = "결제 중...", nearby = "근처", park = "주차 빌딩",
        full = "더 이상 구매할 수 없습니다",
        garage_parks = "더 많은 주차 빌딩에서는 구매할 수 없습니다",
        garage_full = "이 주차 빌딩에서는 더 이상 구매할 수 없습니다",
        sell_car = "차가 주차되어 있습니다. 먼저 빼 주세요",
        old_files = "plugins\\ 및 scripts\\의 오래된 Parq 파일을 삭제하세요(목록: vise.log)",
        restore_head = "이 세이브에 Parq 주차 칸이 없습니다(세이브 에디터?)", restore_row = "주차 칸 되돌리기 (%d)", restore_no = "여기서 새로 시작", restored = "주차 칸이 돌아왔습니다 (%d)",
        sell_there = "이 자리를 팔려면 주차 빌딩으로 가세요",
        spots_one = "1칸",
        you = "나",
        floor_of = "%d층 / %d",
        none_floor = "이 층에는 판매 중인 칸이 없습니다",
        buy_ask = "%d번을 %s에 구매할까요?",
        empire = "당신의 제국", parks_n = "주차장 %d곳", parks_one = "주차장 1곳", worth = "가치 %s",
        owned_band = "당신 것",
        kind_always = "상시 판매", kind_rotating = "순환 판매", kind_limited = "특별 판매",
        sms_start = "특별 판매: %s의 %s, 단 며칠간만. Parq에서 확인하세요.",
        sms_last = "마지막 날: %s 특별 판매가 오늘 끝납니다.",
        sms_mid = "잊지 마세요: %s 특별 판매가 아직 진행 중입니다. Parq에서 확인하세요.",
    },
    zh = {
        app = "Parq", mine = "我的车位", buy = "购买", spots = "%d个车位", spot = "%d号", floor = "%d层",
        free = "空%d个", from = "%s起", none_mine = "你名下还没有水泥地。去“购买”看看。", here = "你在这里",
        buy_now = "购买", route = "路线", sell = "出售", sell_ask = "以%s出售？", yes = "是", no = "否",
        plate = "牌子上显示车牌", on = "开", off = "关", car = "车辆", no_car = "在这里停一辆车",
        bought = "%d号车位归你了。欢迎加入水泥精英!", sold = "以%s卖出。水泥地来来去去。", no_money = "你的账户说不行。", no_pay = "现在无法付款",
        route_set = "已设置路线", nothing = "这里卖光了。水泥地很抢手。", side = "%d个相连", taken = "已占用",
        yours = "你的", for_sale = "出售中", paying = "付款中...", nearby = "附近", park = "停车楼",
        full = "车位数量已达上限",
        garage_parks = "车位所在的停车楼数量已达上限",
        garage_full = "此停车楼的车位数量已达上限",
        sell_car = "那里停着一辆车：请先开走",
        old_files = "请删除 plugins\\ 和 scripts\\ 中的旧 Parq 文件（列表见 vise.log）",
        restore_head = "此存档中没有你的 Parq 车位（存档编辑器？）", restore_row = "找回你的车位（%d）", restore_no = "在此重新开始", restored = "你的车位已找回（%d）",
        sell_there = "请前往停车楼出售此车位",
        spots_one = "1个车位",
        you = "你",
        floor_of = "%d层 / 共%d层",
        none_floor = "这一层没有出售的车位",
        buy_ask = "购买%d号，价格%s？",
        empire = "你的帝国", parks_n = "%d个停车场", parks_one = "1个停车场", worth = "价值%s",
        owned_band = "归你",
        kind_always = "常驻", kind_rotating = "轮换", kind_limited = "限时",
        sms_start = "限时优惠：%s 的 %s，仅限几天。快去 Parq 看看。",
        sms_last = "最后一天：%s 的限时优惠今天结束。",
        sms_mid = "别忘了：%s 的限时优惠仍在进行。去 Parq 看看。",
    },
    zt = {
        app = "Parq", mine = "我的車位", buy = "購買", spots = "%d個車位", spot = "%d號", floor = "%d樓",
        free = "空%d個", from = "%s起", none_mine = "你名下還沒有水泥地。去「購買」看看。", here = "你在這裡",
        buy_now = "購買", route = "路線", sell = "出售", sell_ask = "以%s出售？", yes = "是", no = "否",
        plate = "牌子上顯示車牌", on = "開", off = "關", car = "車輛", no_car = "在這裡停一輛車",
        bought = "%d號車位歸你了。歡迎加入水泥菁英!", sold = "以%s賣出。水泥地來來去去。", no_money = "你的帳戶說不行。", no_pay = "現在無法付款",
        route_set = "已設定路線", nothing = "這裡賣光了。水泥地很搶手。", side = "%d個相連", taken = "已佔用",
        yours = "你的", for_sale = "出售中", paying = "付款中...", nearby = "附近", park = "停車樓",
        full = "車位數量已達上限",
        garage_parks = "車位所在的停車樓數量已達上限",
        garage_full = "此停車樓的車位數量已達上限",
        sell_car = "那裡停著一輛車：請先開走",
        old_files = "請刪除 plugins\\ 和 scripts\\ 中的舊 Parq 檔案（清單見 vise.log）",
        restore_head = "此存檔中沒有你的 Parq 車位（存檔編輯器？）", restore_row = "找回你的車位（%d）", restore_no = "在此重新開始", restored = "你的車位已找回（%d）",
        sell_there = "請前往停車樓出售此車位",
        spots_one = "1個車位",
        you = "你",
        floor_of = "%d樓 / 共%d樓",
        none_floor = "這一層沒有出售的車位",
        buy_ask = "購買%d號，價格%s？",
        empire = "你的帝國", parks_n = "%d個停車場", parks_one = "1個停車場", worth = "價值%s",
        owned_band = "歸你",
        kind_always = "常駐", kind_rotating = "輪換", kind_limited = "限時",
        sms_start = "限時優惠：%s 的 %s，僅限幾天。快去 Parq 看看。",
        sms_last = "最後一天：%s 的限時優惠今天結束。",
        sms_mid = "別忘了：%s 的限時優惠仍在進行。去 Parq 看看。",
    },
} :: { [string]: Lang }

Core.LATIN = { en = true, de = true, fr = true, es = true, it = true, pt = true, pl = true }

local lang: Lang = Core.LANGS.en
Core.language = "en"

-- The game's string hash (joaat, lower case).
function Core.joaat(s: string): number
    local h = 0
    for i = 1, #s do
        h = bit32.band(h + string.byte(string.lower(string.sub(s, i, i))), 0xFFFFFFFF)
        h = bit32.band(h + bit32.lshift(h, 10), 0xFFFFFFFF)
        h = bit32.bxor(h, bit32.rshift(h, 6))
    end
    h = bit32.band(h + bit32.lshift(h, 3), 0xFFFFFFFF)
    h = bit32.bxor(h, bit32.rshift(h, 11))
    return bit32.band(h + bit32.lshift(h, 15), 0xFFFFFFFF)
end

-- The title reports the language as the hash of its code; older numbering (as the previous title) as a fallback.
local GAME_LANGS = { [0] = "en", [1] = "fr", [2] = "de", [3] = "it", [4] = "es", [5] = "pt", [6] = "pl", [7] = "ru",
    [8] = "ko", [9] = "zt", [10] = "ja", [11] = "es", [12] = "zh" }
local LANG_HASHES: { [number]: string } = {}
for code, ours in { en = "en", ["en-us"] = "en", ["en-gb"] = "en", de = "de", ["de-de"] = "de", fr = "fr",
    ["fr-fr"] = "fr", ["fr-ca"] = "fr", es = "es", ["es-es"] = "es", ["es-mx"] = "es", mx = "es", it = "it",
    ["it-it"] = "it", pt = "pt", ["pt-br"] = "pt", ["pt-pt"] = "pt", br = "pt", pl = "pl", ["pl-pl"] = "pl",
    ru = "ru", ["ru-ru"] = "ru", ja = "ja", ["ja-jp"] = "ja", jp = "ja", ko = "ko", ["ko-kr"] = "ko", kr = "ko",
    zh = "zh", ["zh-cn"] = "zh", ["zh-hans"] = "zh", cn = "zh", ["zh-tw"] = "zt", ["zh-hant"] = "zt", tw = "zt",
    ["zh-hk"] = "zt" } do
    LANG_HASHES[Core.joaat(code)] = ours
end
function Core.language_from_game(n: unknown): string
    if type(n) ~= "number" then
        return "en"
    end
    return LANG_HASHES[n % 4294967296] or GAME_LANGS[n] or "en"
end

function Core.set_language(code: string): string
    local l = Core.LANGS[code]
    if l == nil then
        code, l = "en", Core.LANGS.en
    end
    lang = l
    Core.language = code
    return code
end

-- The first letter as a capital (Latin and Cyrillic; other scripts have none): "for sale" at the start of a line.
-- UTF-8 by hand: VISE's Luau has no utf8 library.
function Core.cap(s: string): string
    local a, b = string.byte(s, 1, 2)
    if a == nil then
        return s
    end
    local c, len = a, 1
    if a >= 0xC2 and a <= 0xDF and b ~= nil and b >= 0x80 and b <= 0xBF then
        c, len = (a - 0xC0) * 64 + (b - 0x80), 2
    elseif a >= 0x80 then
        return s -- three bytes or more: no such letters there
    end
    local u = c
    if (c >= 0x61 and c <= 0x7A) or (c >= 0xE0 and c <= 0xFE and c ~= 0xF7) or (c >= 0x430 and c <= 0x44F) then
        u = c - 0x20
    elseif c >= 0x450 and c <= 0x45F then
        u = c - 0x50
    end
    if u == c then
        return s
    end
    local first = if u < 0x80 then string.char(u) else string.char(0xC0 + u // 64, 0x80 + u % 64)
    return first .. string.sub(s, len + 1)
end

function Core.tr(key: string, ...: any): string
    local f = lang[key] or Core.LANGS.en[key] or key
    if select("#", ...) == 0 then
        return f
    end
    return string.format(f, ...)
end

-- The agent's voice (vise_parq_words): the line of `list` for `n` (any whole number), in the language shown.
function Core.words(list: string, n: number): string
    local l = Words[Core.language] or Words.en
    local t = (l :: any)[list] or (Words.en :: any)[list]
    if t == nil or #t == 0 then
        return ""
    end
    return t[(math.floor(n) % #t) + 1]
end
Core.WORDS = Words

-- A bay's own line: the same every time, for its key.
function Core.pitch(key: string): string
    return Core.words("pitch", Core.joaat("parq:" .. key))
end

-- ------------------------------------------------------------------ lists

function Core.move(count: number, sel: number, delta: number): number
    if count <= 0 then
        return 1
    end
    return (sel - 1 + delta) % count + 1
end

function Core.scroll_for(sel: number, scroll: number, visible: number, count: number): number
    if sel <= scroll then
        scroll = sel - 1
    elseif sel > scroll + visible then
        scroll = sel - visible
    end
    return math.clamp(scroll, 0, math.max(0, count - visible))
end

return Core
