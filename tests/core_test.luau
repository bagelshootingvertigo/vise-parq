local Core = require("vise_parq_core")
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
check(sections > 0, "some sections of 5-6")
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
end
check(#Core.decode_save("junk", 5).bays == 0, "junk gives a fresh save")
-- plates
check(Core.plate("51BD3D233BD5DCC1") ~= nil, "plate lookup") check(Core.plate("C1DCD53B233DBD51") ~= nil, "plate other byte order")
-- language
check(Core.language_from_game(Core.joaat("de")) == "de" and Core.language_from_game(Core.joaat("ja")) == "ja", "language hashes")
for code, l in Core.LANGS do for key in Core.LANGS.en do check(l[key] ~= nil, code .. " has " .. key) end end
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
print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then error("tests failed") end
