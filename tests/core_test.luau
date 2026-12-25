-- run from packages/vise_parq/scripts: our modules in lib/ (the package form "@/name" is the same file)
-- VISE opens no utf8, os or debug library: without them here too, a use of one fails in the test and not in the game.
utf8 = nil :: any
os = nil :: any
debug = nil :: any
local plain_require = require
require = function(name: string) return plain_require((string.gsub(name, "^@/", ""))) end
local Core = require("@/vise_parq_core")
local passed, failed = 0, 0
local function check(c: any, what: string) if c then passed += 1 else failed += 1 print("  FAIL: " .. what) end end
-- bays
local total, parks = 0, #Core.PARKS
for p = 1, parks do total += #Core.bays(p) end
check(parks == 80, "80 car parks") check(total == 14157, "14157 bays: " .. total)
local b = Core.bays(1)[1]
check(Core.bay(b.key) ~= nil and Core.bay(b.key).key == b.key, "bay by key")
local at = Core.bay_at(b.x, b.y, b.z)
check(at ~= nil and at.key == b.key, "bay_at finds the bay's own middle")
check(Core.bay("0:1:1") == nil and Core.bay("x") == nil and Core.bay("1:999:1") == nil, "bad keys")
-- offers: deterministic, varied, sections in dear parks
local all, sections, empty_floors, floors = 0, 0, 0, 0
for p = 1, parks do
    local o1, o2 = Core.offers(p, 7), Core.offers(p, 7)
    local n = 0 for k in o1 do n += 1 check(o2[k], "same seed same offer") end
    all += n
    local seen = {}
    for k in o1 do local bb = Core.bay(k) :: any if Core.run_length(bb, o1) >= 5 then sections += 1 end seen[bb.floor] = true end
    for f = 1, Core.PARKS[p].floors do floors += 1 if not seen[f] then empty_floors += 1 end end
end
print(string.format("offers: %d bays for sale in 80 parks, %d bays in runs of 5+, %d of %d floors with none", all, sections, empty_floors, floors))
check(all > 50 and all < 1200, "a sensible number for sale")
check(sections == 0, "no sections for sale from the start (they are limited offers)")
-- the pool: sections are limited, every kind is there, the offer is the pool's "always" bays
local kinds, pool_sections = { always = 0, limited = 0, rotating = 0 }, 0
for p = 1, parks do
    local pool = Core.pool(p, 7)
    local off = Core.offers(p, 7)
    local lim: { [string]: boolean } = {}
    for k, kind in pool do kinds[kind] += 1 if kind == "limited" then lim[k] = true end check((kind == "always") == (off[k] == "always"), "offer = always") end
    for k in lim do if Core.run_length(Core.bay(k) :: any, lim) >= 5 then pool_sections += 1 end end
end
check(kinds.always > 0 and kinds.limited > 0 and kinds.rotating > 0, "all three kinds in the pool")
check(pool_sections > 0, "sections of 5-6 in the pool, as limited")
-- another save, another offer (up to 0.3.8 big seeds all gave the same bays)
local function offer_list(seed: number): string
    local keys = {}
    for p = 1, parks do for k in Core.offers(p, seed) do table.insert(keys, k) end end
    table.sort(keys)
    return table.concat(keys, ",")
end
local seen_offers: { [string]: boolean } = {}
local distinct = 0
for _, seed in { 123456, 654321, 999999, 500001, 271828, 314159, 777777, 42 } do
    local l = offer_list(seed)
    if not seen_offers[l] then distinct += 1 seen_offers[l] = true end
end
check(distinct == 8, "eight big seeds, eight different offers: " .. distinct)
-- special offers: one at a time, 3-7 days each, 1-4 days apart; changing offers come and go
do
    local base = Core.day_number(2019, 7, 26)
    check(Core.day_number(2015, 0, 1) == 0 and Core.day_number(2016, 2, 1) - Core.day_number(2016, 1, 28) == 2, "day numbers (leap year)")
    local runs: { { start: number, last: number } } = {}
    local prev: string? = nil
    local most = 0
    local rot_days: { [string]: number } = {}
    for d = base, base + 120 do
        local n = 0
        for id, e in Core.specials(424242, d) do
            n += 1
            check(e.start <= d and d <= e.last, "a special offer is on in its window")
            if id .. e.start ~= prev then table.insert(runs, { start = e.start, last = e.last }) prev = id .. e.start end
        end
        most = math.max(most, n)
        for p = 1, 12 do for k, kind in Core.offers(p, 424242, nil, d) do if kind == "rotating" then rot_days[k] = (rot_days[k] or 0) + 1 end end end
    end
    check(most == 1, "one special offer at a time")
    local ok_len, ok_gap = true, true
    for i, r in runs do
        local len = r.last - r.start + 1
        if len < 3 or len > 7 then ok_len = false end
        if i > 1 then local gap = r.start - runs[i - 1].last - 1 if gap < 1 or gap > 4 then ok_gap = false end end
    end
    check(#runs >= 10 and ok_len and ok_gap, "special offers last 3-7 days, 1-4 days apart: " .. #runs)
    local some, never_all = 0, true
    for _, n in rot_days do some += 1 if n == 121 then never_all = false end end
    check(some > 0 and never_all, "changing offers come and go")
    local a1, a2 = Core.specials(424242, base + 50), Core.specials(424242, base + 50)
    for id in a1 do check(a2[id] ~= nil, "the same every time") end
end
check(empty_floors > floors * 0.3, "many floors with none")
local o3 = Core.offers(1, 8)
-- owned never offered
local o = Core.offers(5, 7) local k1 = next(o)
if k1 then local o4 = Core.offers(5, 7, { [k1] = true }) check(o4[k1] == nil, "owned bay not offered") end
-- prices
local minp, maxp = math.huge, 0
for p = 1, parks do local off = Core.offers(p, 7) for k in off do local pr = Core.price(Core.bay(k) :: any, off) minp = math.min(minp, pr) maxp = math.max(maxp, pr) check(pr % 500 == 0, "price in 500s") end end
print("prices from " .. Core.format_price(minp) .. " to " .. Core.format_price(maxp))
check(minp >= 15000 and maxp <= 200000, "price range")
-- save
local sv = { seed = 42, bays = {} }
local function add_bay(bb: any, model: string, plate: string, bg: string)
    local g, sl = Core.place_for(sv :: any, bb.key)
    table.insert(sv.bays, { key = bb.key, paid = 161500, plate_on = true, g = g or -1, s = sl or -1,
        car = { model = model, plate = plate, bg = bg } })
end
for p = 1, 15 do local bl = Core.bays(p) for i = 0, 4 do add_bay(bl[#bl - i], "0x00F3A1BB2C9D7E11", "II4060AB", "D8FF193CAD469906") end end
-- 15 car parks x 5 = 75: the most there can be, the worst case for the size
local text = Core.encode_save(sv :: any)
print("save of " .. #sv.bays .. " bays: " .. #text .. " bytes")
check(#sv.bays == Core.MAX_BAYS, "the most bays")
check(#text <= 4096, "the most bays fit a story save")
local back = Core.decode_save(text)
check(back.seed == 42 and #back.bays == Core.MAX_BAYS, "save round trip")
check((back.bays[1].car :: any).model == "0x00F3A1BB2C9D7E11" and (back.bays[1].car :: any).bg == "D8FF193CAD469906", "car kept")
check(back.bays[75].paid == 161500 and back.bays[75].g == 14 and back.bays[75].s == 4, "garage and slot kept")
check(back.bays[1].g == 0 and back.bays[1].s == 0 and back.bays[5].s == 4 and back.bays[6].g == 1, "a garage per car park, slots from 0")
-- the game garages
do
    local g16 = { seed = 1, bays = {} } :: any
    for p = 1, 16 do local bb = Core.bays(p)[1] local g, sl = Core.place_for(g16, bb.key) table.insert(g16.bays, { key = bb.key, paid = 0, plate_on = false, g = g, s = sl }) end
    local g, _, why = Core.place_for(g16, Core.bays(17)[1].key)
    check(g == nil and why == "parks", "a 17th car park: no garage left")
    local g2, s2 = Core.place_for(g16, Core.bays(3)[2].key)
    check(g2 == 2 and s2 == 1, "another bay in a car park with a garage")
    local full = { seed = 1, bays = {} } :: any
    local bl = Core.bays(1)
    for i = 1, Core.GARAGE_BAYS do local g3, s3 = Core.place_for(full, bl[i].key) table.insert(full.bays, { key = bl[i].key, paid = 0, plate_on = false, g = g3, s = s3 }) end
    local g4, _, why4 = Core.place_for(full, bl[Core.GARAGE_BAYS + 1].key)
    check(g4 == nil and why4 == "park_full", "21st bay in one car park")
    -- an older save (S2): garages and slots given on load
    local old = "S2;7;" .. Core.bays(4)[1].key .. ",50,1,,,;" .. Core.bays(9)[2].key .. ",50,1,,,;" .. Core.bays(4)[3].key .. ",50,0,,,"
    local ov = Core.decode_save(old)
    check(#ov.bays == 3 and ov.bays[1].g == 0 and ov.bays[1].s == 0 and ov.bays[2].g == 1 and ov.bays[3].g == 0 and ov.bays[3].s == 1, "an S2 save gets garages")
    -- a broken save: two bays in one slot
    local dup = "S3;7;" .. Core.bays(4)[1].key .. ",50,1,,,,0,0;" .. Core.bays(4)[2].key .. ",50,1,,,,0,0"
    local dv = Core.decode_save(dup)
    check(dv.bays[1].s == 0 and dv.bays[2].g == 0 and dv.bays[2].s == 1, "a slot twice: the second moves")
    local lay = Core.garage_layout(ov, function() return 1.5 end)
    check(string.match(lay, "^0|0,[%-%d.]+,[%-%d.]+,[%-%d.]+,1%.5000|1,") ~= nil and string.find(lay, ";1|0,", 1, true) ~= nil, "garage layout")
    check(Core.garage_of(ov, 4) == 0 and Core.garage_of(ov, 9) == 1 and Core.garage_of(ov, 5) == nil, "garage of a car park")
    -- the garage you are at goes by your bays: found at every bay there is, however far from the car park's middle
    local missed, wide = 0, 0
    for p = 1, #Core.PARKS do
        for _, bb in Core.bays(p) do
            local one = { seed = 1, bays = { { key = bb.key, paid = 0, plate_on = false, g = 0, s = 0 } } } :: any
            if Core.garage_park(one, nil, bb.x, bb.y) ~= p then missed += 1 end
            if #string.split(string.split(Core.garage_layout(one, function() return 0 end), "|")[2], ",") == 6 then wide += 1 end
        end
    end
    check(missed == 0, "the garage is found at every bay: " .. missed .. " missed")
    check(wide == 253, "the 253 bays deeper than usual say how deep they are: " .. wide)
    local b4, b9 = Core.bays(4)[1], Core.bays(9)[2]
    check(Core.garage_park(ov, nil, b4.x + 5000, b4.y + 9000) == nil, "far away: at no garage")
    check(Core.garage_park(ov, 9, b4.x, b4.y) == 4 and Core.garage_park(ov, 4, b9.x, b9.y) == 9, "at a bay of another car park: that one")
    check(Core.garage_park({ seed = 1, bays = {} } :: any, 4, b4.x, b4.y) == nil, "no bays: no garage")
    -- it stays until you are 100 m from both your bay and the middle, and comes at 70
    local pk = Core.PARKS[4]
    local dx, dy = b4.x - pk.x, b4.y - pk.y
    local len = math.sqrt(dx * dx + dy * dy)
    local ux, uy = dx / len, dy / len
    local solo = { seed = 1, bays = { { key = b4.key, paid = 0, plate_on = false, g = 0, s = 0 } } } :: any
    local function out(m: number, was: number?) return Core.garage_park(solo, was, b4.x + ux * m, b4.y + uy * m) end
    check(out(60, nil) == 4 and out(85, nil) == nil and out(85, 4) == 4 and out(110, 4) == nil, "comes at 70 m, leaves at 100 m")
end
check(#Core.decode_save("junk", 5).bays == 0, "junk gives a fresh save")
-- plates
check(Core.plate("51BD3D233BD5DCC1") ~= nil, "plate lookup") check(Core.plate("C1DCD53B233DBD51") ~= nil, "plate other byte order")
-- language
check(Core.language_from_game(Core.joaat("de")) == "de" and Core.language_from_game(Core.joaat("ja")) == "ja", "language hashes")
for code, l in Core.LANGS do for key in Core.LANGS.en do check(l[key] ~= nil, code .. " has " .. key) end end
check(Core.cap("for sale") == "For sale" and Core.cap("à vendre") == "À vendre" and Core.cap("продаётся") == "Продаётся" and Core.cap("販売中") == "販売中" and Core.cap("") == "" and Core.cap("ёлка") == "Ёлка" and Core.cap("ярд") == "Ярд" and Core.cap("÷") == "÷" and Core.cap("\xC3") == "\xC3" and Core.cap("Ab") == "Ab", "a capital at the start of a line")
Core.set_language("de") check(Core.tr("spot", 14) == "Platz 14", "words")
check(Core.format_price(125000) == "$125,000", "price text")
-- the agent's voice: every language has every list, each as long as the English one; a bay keeps its line
for code in Core.LANGS do
    local w = Core.WORDS[code]
    check(w ~= nil, code .. " has words")
    if w then
        for list, en in Core.WORDS.en do check(#((w :: any)[list] or {}) == #en, code .. " " .. list .. " has " .. #en .. " lines") end
    end
end
Core.set_language("de")
check(Core.pitch("6:1:3") == Core.pitch("6:1:3") and Core.pitch("6:1:3") ~= "", "a bay's line stays")
check(Core.words("tagline", 0) == "Beton. Aber deiner.", "German tagline")
Core.set_language("en")
check(Core.words("tagline", 9) == Core.WORDS.en.tagline[2], "lines wrap round")
-- the sign's spot: the measured floor at bay 1:2:1 (wheel stop 2.55..2.75 m, kerb from 3.4 m, 15 cm high)
do
    local b = Core.bay("1:2:1") :: Core.Bay
    local function measured(t: number, lat: number): number?
        if (t >= 2.55 and t <= 2.75) or t >= 3.4 then return b.z + 0.15 end
        return b.z
    end
    local t, z = Core.sign_spot(b, measured)
    check(t ~= nil and t > 2.8 and t < 2.95 and z == b.z, "sign stands behind the wheel stop on the floor: " .. tostring(t))
    t, z = Core.sign_spot(b, function(t: number, lat: number): number? return b.z end)
    check(t ~= nil and math.abs(t - (b.d - Core.SIGN_IN)) < 1e-6 and z == b.z, "clear back line: the sign stays there")
    t, z = Core.sign_spot(b, function(t: number, lat: number): number? return b.z + t * 0.3 end)
    check(t ~= nil and math.abs(t - (b.d - Core.SIGN_IN)) < 1e-6 and z == nil, "no flat floor: the back line, floor unknown")
    t, z = Core.sign_spot(b, function(t: number, lat: number): number? return nil end)
    check(t == nil and z == nil, "no floor yet: ask again later")
    t, z = Core.sign_spot(b, function(t: number, lat: number): number? return if t > 2.7 then b.z + 0.12 else b.z end)
    check(t ~= nil and t > 2.75 and t < 2.85 and z == b.z + 0.12, "kerb right behind the line: the sign stands on it")
end
-- the message days of a special offer: first, middle, last, and never two on one day
for len = 2, 6 do
    local e = { start = 100, last = 100 + len }
    local seen = {}
    for d = 99, 100 + len + 1 do
        local w = Core.special_message(e, d)
        if w then seen[w] = (seen[w] or 0) + 1 end
    end
    check(seen.start == 1 and seen.mid == 1 and seen.last == 1, "three messages for " .. (len + 1) .. " days")
end
check(Core.special_message({ start = 5, last = 8 }, 6) == "mid", "middle of four days")
-- Parq's messages: newest first, at most SMS_MAX, stamps that grow; the save keeps how far they were read
do
    local base = Core.day_number(2019, 7, 26)
    local list = Core.sms_list(77, base + 30, {})
    local ok = #list <= Core.SMS_MAX
    for i = 2, #list do
        ok = ok and list[i - 1].stamp > list[i].stamp and list[i].day >= base + 30 - Core.SMS_DAYS + 1
    end
    check(ok and #list > 0, "messages newest first: " .. #list)
    local sv = Core.decode_save(nil, 5)
    sv.sms = { read = list[1].stamp, anchor = 0x938DC279, astamp = list[1].stamp }
    local back = Core.decode_save(Core.encode_save(sv), 1)
    check(back.sms.read == list[1].stamp and back.sms.anchor == 0x938DC279 and back.sms.astamp == list[1].stamp, "the save keeps the messages' state")
    check(Core.decode_save("S3;12", 1).sms.read == 0, "an older save: nothing read")
end
do -- a closed car park (police impound) sells nothing, and the others keep their numbers
    local closed = 0
    for p, park in Core.PARKS do
        if Core.CLOSED[park.name] then
            closed = p
            local n = 0
            for seed = 1, 40 do
                for day = 4000, 4060, 3 do for _ in Core.offers(p, seed, nil, day) do n += 1 end end
                n += #Core.pool_groups(p, seed)
            end
            check(n == 0, "nothing for sale in " .. park.name)
        end
    end
    check(closed == 31 and #Core.PARKS == 80, "Flamingo Lane Parking Deck is still car park 31 of 80")
    local sp = Core.specials(424242, 4100)
    for _, e in sp do check(not Core.CLOSED[Core.PARKS[e.group.park].name], "no special offer in a closed car park") end
end
do -- the copy of your bays beside the saves: one line a playthrough, the newest first, at most Core.BACKUPS
    check(Core.day_text(Core.day_number(2019, 8, 4)) == "2019-09-04" and Core.day_text(Core.day_number(2024, 1, 29)) == "2024-02-29",
        "day_text is day_number backwards")
    local function save(seed: number, n: number): Core.Save
        local sv = Core.decode_save(nil, seed)
        sv.seed = seed
        for i = 1, n do table.insert(sv.bays, { key = "1:1:" .. i, paid = 5000, plate_on = true, g = 0, s = i - 1 }) end
        return sv
    end
    local text = Core.backup_put(nil, save(11, 2), 1700)
    text = Core.backup_put(text, save(22, 3), 1710)
    text = Core.backup_put(text, save(11, 4), 1720) -- the same playthrough again: its line moves up, not twice
    local l = Core.backup_list(text)
    check(#l == 2 and l[1].seed == 11 and #l[1].save.bays == 4 and l[1].day == 1720 and l[2].seed == 22 and #l[2].save.bays == 3,
        "backup: newest first, one line a playthrough")
    check(l[1].save.bays[4].key == "1:1:4" and l[1].save.bays[4].s == 3, "backup keeps the bays as they were")
    check(#Core.backup_list(text, 11) == 1 and Core.backup_list(text, 11)[1].seed == 22, "backup: not the save's own playthrough")
    for seed = 100, 110 do text = Core.backup_put(text, save(seed, 1), seed) end
    check(#Core.backup_list(text) == Core.BACKUPS, "backup: at most " .. Core.BACKUPS .. " playthroughs")
    check(#Core.backup_list(Core.backup_put(text, save(110, 0), 1)) == Core.BACKUPS - 1, "backup: a playthrough with no bays left loses its line")
    check(#Core.backup_list(Core.backup_put(nil, save(5, 0), 1)) == 0 and #Core.backup_list("junk\n1|x|y") == 0,
        "backup: nothing to bring back from no bays or junk")
end
-- worked out a few car parks at a time, not all in one tick
do
    check(not Core.prepare(515151, 3), "prepare: 3 car parks are not all")
    local n = 1
    while not Core.prepare(515151, 3) do n += 1 end
    check(n == 26, "prepare: all 80 after 27 goes: " .. n + 1)
    check(Core.prepare(515151, 0), "prepare: ready stays ready")
    check(not Core.prepare(515152, 0), "prepare: another save's seed starts again")
    -- the same offers whatever day was asked before
    local function text(day: number): string
        local out = {}
        for id, e in Core.specials(515152, day) do table.insert(out, id .. e.start .. "-" .. e.last) end
        for p = 1, 80 do for k, kind in Core.offers(p, 515152, nil, day) do table.insert(out, k .. kind) end end
        table.sort(out)
        return table.concat(out, ",")
    end
    local first = text(1711)
    for d = 1690, 1730 do text(d) end
    Core.offers(1, 9, nil, 3)
    check(text(1711) == first, "a day's offers do not depend on the days asked before")
end
print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then error("tests failed") end
