-- Runs packages/vise_parq/scripts/vise_parq.luau against a fake VISE and a fake world: the phone icon, opening the app in a
-- bay for sale, buying it, the car parked there and its plate on the sign, the pages, selling, the save.
-- VISE opens no utf8, os or debug library: without them here too, a use of one fails in the test and not in the game.
utf8 = nil :: any
os = nil :: any
debug = nil :: any
local VERBOSE = false
-- A runner that counts a tick's steps as VISE does (loops and calls; VISE stops the script at 120000) gives them here.
local STEPS = (_G :: any).__steps
local DUMP = (_G :: any).DUMP_PIECES == true
local passed, failed = 0, 0
local function check(c: any, what: string)
    if c then passed += 1 else failed += 1 print("  FAIL: " .. what) end
end

local NO = string.rep("\0", 16)
local PLAYER = "PLAYER-PED-00001"
local PHONE = "PHONE-0000000001"
local PHONE_MODEL = 0x5150AB01
local CAR = "VEH-CAR-00000001"
local CAR_MODEL = "0x00000000B1A5F00D"

local W: any = {
    ents = {} :: { [string]: any }, next = 1, sets = {} :: { [number]: { string } }, next_set = 1,
    phone_open = false, launches = 0, pad = {}, held = {}, keys = {}, frame = {} :: { string },
    objectives = {} :: { string }, listeners = {} :: { [string]: { any } }, sent = {} :: { any }, answers = {} :: { any },
    payload = "S2;77", gen = 1, garage_msgs = {} :: { any }, sets_done = 0, cash = 400000, last_vehicle = nil :: string?, in_vehicle = nil :: string?,
    lang = 0, routes = 0, wp = nil :: { number }?, gens_off = 0, gens_on = 0, deleted = 0, logs = {} :: { string },
}
W.ents[PLAYER] = { kind = "ped", x = 0, y = 0, z = 0, model = "0x00000000000000AA" }
W.ents[PHONE] = { kind = "phone", x = 0, y = 0, z = 0, model = PHONE_MODEL }

local function hex_model(m: string): string
    return m
end

local function new_obj(kind: string, model: string, x: number, y: number, z: number): string
    local h = string.format("OBJ-%012d", W.next)
    W.next += 1
    W.ents[h] = { kind = kind, model = model, x = x, y = y, z = z, h = 0 }
    return h
end

local function joaat(t: string): number
    local h = 0
    for i = 1, #t do
        h = (h + string.byte(t, i)) % 4294967296
        h = (h + bit32.lshift(h, 10)) % 4294967296
        h = bit32.bxor(h, bit32.rshift(h, 6))
    end
    h = (h + bit32.lshift(h, 3)) % 4294967296
    h = bit32.bxor(h, bit32.rshift(h, 11))
    return (h + bit32.lshift(h, 15)) % 4294967296
end
local SLOTS = {}
for i = 0, 19 do SLOTS[i] = joaat("slotid_vehicle_" .. i) end

local function native(name: string, sig: string, ...: any): ...any
    local a = { ... }
    if name == "PLAYER::PLAYER_PED_ID" then return PLAYER end
    -- the floor: flat at the probe's height - 1.5 (the bay's floor), W.floor(x, y, z) = height or nil to change it
    if name == "SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE" then
        W.probe = { a[1], a[2], a[3] - 1.5 }
        return 77
    end
    if name == "SHAPETEST::GET_SHAPE_TEST_RESULT" then
        local p = W.probe
        local z = if W.floor then W.floor(p[1], p[2], p[3]) else p[3]
        if z == nil then
            return 2
        end
        buffer.writei32(a[2], 0, 1)
        buffer.writef32(a[3], 8, z)
        return 2
    end
    -- the game's garage books: W.books[garage][slot] = a car id (a number), nil = empty; no W.books = unreadable
    if name == "ENTITY::FREEZE_ENTITY_POSITION" and W.ents[a[1]] and W.ents[a[1]].kind == "veh" then
        W.ents[a[1]].frozen = a[2]
    end
    if name == "INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED" then return -1073741821 end
    if name == "INVENTORY::INVENTORY_GET_GUID_FROM_ITEMID" then
        local g = a[3] - 0x5D0F1000
        if W.books and g >= 0 and g < 16 and W.books[g] then
            buffer.writeu32(a[5], 12, g * 4)
            buffer.writeu8(a[5], 3, 0x80)
            return true
        end
        return false
    end
    if name == "INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_WITH_GUID" then return 1 end
    if name == "INVENTORY::INVENTORY_GET_CHILDREN_IN_SLOT_COUNT" or name == "INVENTORY::_INVENTORY_GET_CHILDREN_IN_SLOT_ITEM" then
        local hb = a[2]
        local g = (buffer.readu32(hb, 12) - 2) // 4
        local slot = -1
        for i = 0, 19 do if SLOTS[i] == a[3] then slot = i end end
        local id = W.books and W.books[g] and W.books[g][slot]
        if name == "INVENTORY::INVENTORY_GET_CHILDREN_IN_SLOT_COUNT" then return if id then 1 else 0 end
        if not id then return false end
        buffer.writeu32(a[5], 0, id)
        buffer.copy(a[5], 0x14, hb, 0, 16)
        return true
    end
    if name == "VISE::_ADD_CASH" then
        local d = a[2]
        if W.cash + d < 0 then d = -W.cash end
        W.cash += d
        return W.cash
    end
    if name == "ENTITY::GET_ENTITY_COORDS" then
        local e = W.ents[a[1]]
        if e then return e.x, e.y, e.z end
        return 0, 0, 0
    end
    if name == "LOCALIZATION::GET_CURRENT_LANGUAGE" then return W.lang end
    if name == "PATH::GET_STREET_NAME_AT_COORD" then buffer.writeu32(a[4], 0, 0xABCD1234) return end
    if name == "VISE::_GET_TEXT_LABEL" then
        local t = if a[1] == 0xABCD1234 then "Ocean Drive" elseif a[1] == 0x11112222 then "Banshee" else ""
        if t == "" then return 0 end
        buffer.writestring(a[2], 0, t)
        return #t
    end
    if name == "VEHICLE::GET_DISPLAY_NAME_FROM_VEHICLE_MODEL" then return 0x11112222 end
    if name == "MOBILE::_GET_MOBILE_PHONE_MODEL_FOR_PED" then return PHONE_MODEL end
    if name == "ENTITY::_GET_ENTITY_ATTACHED_TO_PED_RIGHT_HAND" then return if W.phone_open then PHONE else NO end
    if name == "ENTITY::_GET_ENTITY_ATTACHED_TO_PED_LEFT_HAND" then return NO end
    if name == "ENTITY::GET_ENTITY_MODEL" then
        local e = W.ents[a[1]]
        if e == nil then return 0 end
        if sig == "h->u32" then return if type(e.model) == "number" then e.model else 0 end
        return e.model
    end
    if name == "GRAPHICS::_ALLOCATE_RENDER_TARGET" then return 9 end
    if name == "HUD::_GET_ENTITY_RENDER_TARGET_ID" then return 3 end
    if name == "HUD::GET_DEFAULT_SCRIPT_RENDERTARGET_RENDER_ID" then return 1 end
    if name == "GRAPHICS::GET_ACTUAL_SCREEN_RESOLUTION" then buffer.writei32(a[1], 0, 1920) buffer.writei32(a[2], 0, 1080) return end
    if name == "VISE::_SHOW_OBJECTIVE" then table.insert(W.objectives, buffer.readstring(a[1], 0, buffer.len(a[1]) - 1)) return 1 end
    if name == "CLOCK::GET_CLOCK_DAY_OF_MONTH" then return if W.date then W.date[3] else nil end
    if name == "CLOCK::GET_CLOCK_MONTH" then return if W.date then W.date[2] else nil end
    if name == "CLOCK::GET_CLOCK_YEAR" then return if W.date then W.date[1] else nil end
    if name == "VISE::_CLEAR_OBJECTIVE" then W.objectives_cleared = (W.objectives_cleared or 0) + 1 return true end
    if name == "VISE::_CREATE_OBJECT" then
        new_obj("obj", a[1], a[2], a[3], a[4])
        return 1
    end
    if name == "ITEMSETS::CREATE_ITEMSET" then
        local id = W.next_set
        W.next_set += 1
        W.sets[id] = {}
        return id
    end
    if name == "ENTITY::_GET_ENTITIES_NEAR_POINT" then
        local x, y, z, r, set, kind = a[1], a[2], a[3], a[4], a[5], a[6]
        for h, e in W.ents do
            local want = if kind == 2 then e.kind == "veh" else (kind == 4 and e.kind == "obj")
            if want and (e.x - x) ^ 2 + (e.y - y) ^ 2 + (e.z - z) ^ 2 <= r * r then
                table.insert(W.sets[set], h)
            end
        end
        table.sort(W.sets[set])
        return #W.sets[set]
    end
    if name == "ITEMSETS::GET_ITEMSET_SIZE" then return #(W.sets[a[1]] or {}) end
    if name == "ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET" then return a[2] * 1000 + a[1] end
    if name == "MISC::_GET_OBJECT_FROM_INDEXED_ITEM" or name == "MISC::_GET_VEHICLE_FROM_INDEXED_ITEM" then
        local set, i = a[1] // 1000, a[1] % 1000
        return (W.sets[set] or {})[i + 1] or NO
    end
    if name == "ITEMSETS::DESTROY_ITEMSET" then W.sets[a[1]] = nil return end
    if name == "ENTITY::SET_ENTITY_COORDS" then
        local e = W.ents[a[1]]
        if e then e.x, e.y, e.z = a[2], a[3], a[4] end
        return
    end
    if name == "ENTITY::SET_ENTITY_HEADING" then local e = W.ents[a[1]] if e then e.h = a[2] end return end
    if name == "ENTITY::SET_ENTITY_COLLISION" then local e = W.ents[a[1]] if e then e.solid = a[2] end return end
    if name == "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS" then
        local e = W.ents[a[1]]
        local c, s = math.cos(e.h), math.sin(e.h)
        return e.x + a[2] * c - a[3] * s, e.y + a[2] * s + a[3] * c, e.z + a[4]
    end
    if name == "OBJECT::DELETE_OBJECT" or name == "VEHICLE::DELETE_VEHICLE" then
        local h = buffer.readstring(a[1], 0, 16)
        if W.ents[h] then W.ents[h] = nil W.deleted += 1 end
        return
    end
    if name == "PLAYER::GET_PLAYERS_LAST_VEHICLE" then return W.last_vehicle or NO end
    if name == "PED::GET_VEHICLE_PED_IS_USING" then return W.in_vehicle or NO end
    if name == "ENTITY::GET_ENTITY_POPULATION_TYPE" then local e = W.ents[a[1]] return if e and e.pop then e.pop else 6 end
    if name == "ENTITY::IS_ENTITY_A_MISSION_ENTITY" then local e = W.ents[a[1]] return e ~= nil and e.pop == 8 end
    if name == "MAP::GET_BLIP_FROM_ENTITY" then return 0 end
    if name == "MAP::BLIP_ADD_FOR_COORDS" then W.blip_next = (W.blip_next or 0x4000) + 0x101 W.blips = (W.blips or 0) + 1
        W.blip_at = W.blip_at or {} W.blip_at[W.blip_next] = { a[2], a[3], a[4] } return W.blip_next end
    if name == "MAP::GET_BLIP_COORDS" then
        local b = (W.blip_at or {})[a[1]]
        if b then return b[1], b[2], b[3] end
        return 0, 0, 0
    end
    if name == "MAP::REMOVE_BLIP" then (W.blip_at or {})[buffer.readi32(a[1], 0)] = nil buffer.writei32(a[1], 0, 0) W.blips = (W.blips or 0) - 1 W.blips_gone = (W.blips_gone or 0) + 1 return end
    if name == "VEHICLE::SET_ALL_VEHICLE_GENERATORS_ACTIVE_IN_AREA" then
        if a[7] then W.gens_on += 1 else W.gens_off += 1 end
        return
    end
    if name == "HUD::_SET_NEW_WAYPOINT_AT_COORD" then W.routes += 1 W.wp = { a[1], a[2] } return end
    if name == "MAP::IS_WAYPOINT_ACTIVE" then return W.wp ~= nil end
    if name == "MAP::_GET_WAYPOINT_COORDS" then if W.wp then return W.wp[1], W.wp[2], 0 end return 0, 0, 0 end
    if name == "MAP::SET_WAYPOINT_OFF" then W.wp = nil return end
    if name == "MAP::_PLAYER_ADD_ROUTE_TO_COORD" then return false end
    if name == "GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD" then
        buffer.writef32(a[4], 0, 0.5) buffer.writef32(a[5], 0, 0.5) return true
    end
    return nil
end

local v: any = {}
v.log = function(s: string)
    table.insert(W.logs, s)
    if VERBOSE then print("    log: " .. s) end
end
v.joaat = function(s: string) return 0 end
v.test_text = function(s: string) table.insert(W.frame, s) end
v.ticks, v.unloads = {}, {}
v.on_tick = function(f) table.insert(v.ticks, f) end
v.on_unload = function(f) table.insert(v.unloads, f) end
v.native = {
    available = function() return true end,
    handle_valid = function(h) return type(h) == "string" and #h == 16 and h ~= NO and (W.ents[h] ~= nil or h == PLAYER) end,
    call = native,
}
W.store = {} :: { [string]: any }
v.storage = { get = function(k) return W.store[k] end, set = function(k, val) W.store[k] = val return true end,
    remove = function(k) W.store[k] = nil return true end }
W.sounds = {} :: { string }
v.audio = { play = function(path: string) table.insert(W.sounds, path) return true end }
v.input = {
    is_key_down = function() return false end,
    pad_axis = function() return 0 end,
    pad_just_pressed = function(b) return W.pad[b] == true end,
    pad_is_down = function(b) return W.held[b] == true end,
    just_pressed = function() return false end,
}
v.events = {
    on = function(name, f) W.listeners[name] = W.listeners[name] or {} table.insert(W.listeners[name], f) return 1 end,
    emit = function(name, payload) table.insert(W.sent, { name = name, payload = payload }) return 0 end,
}
v.gameui = {
    available = function() return true end,
    text_key = function(text: string) W.texts = W.texts or {} local k = 0x4C410000 + #W.texts W.texts[k] = text W.texts[#W.texts + 1] = text return k end,
    text_set = function(hash: number, text: string) return true end,
    picture_load = function(path, name) return "0x00000000000000" .. string.format("%02X", #name) end,
    game_atlas = function() return nil, "building" end,
    save_get = function(name) return W.gen, W.payload, if W.payload == nil then "empty" else nil end,
    save_set = function(name, gen, payload)
        assert(#payload <= 4096, "a save is at most 4096 bytes")
        W.payload = payload
        W.sets_done += 1
        return true
    end,
    phone = {
        app_add = function() W.app_adds = (W.app_adds or 0) + 1 return 0x51 end,
        app_remove = function() return true end,
        app_poll = function() local n = W.launches W.launches = 0 return n end,
        is_open = function() return W.phone_open end,
        message_send = function(thread: string, body: string) W.sms = W.sms or {} table.insert(W.sms, { thread, body }) return 1 end,
    },
}

local env = setmetatable({ vise = v }, { __index = _G })
local modules = {}
-- run from packages/vise_parq/scripts: our modules in lib/ ("@/name" in the package), VISE's UI kit (ui_kit_*.luau from
-- its scripts\\lib) in vise-lib/
local DIRS = { "", "lib/", "vise-lib/" }
env.require = function(name: string)
    name = string.gsub(name, "^@/", "")
    if modules[name] == nil then
        local chunk = nil
        for _, d in DIRS do
            local ok, c = pcall(__load_script, d .. name .. ".luau", env)
            if ok then chunk = c break end
        end
        assert(chunk, "module not found: " .. name)
        modules[name] = chunk()
    end
    return modules[name]
end
local Draw = env.require("ui_kit_draw")
Draw.use("record")
local Core = env.require("vise_parq_core")
__load_script("vise_parq.luau", env)()

local function tick(n: number?)
    for _ = 1, n or 1 do
        local answers = W.answers
        W.answers = {}
        for _, m in answers do
            for _, f in W.listeners[m.name] or {} do f(m.payload) end
        end
        local sent = W.sent
        W.sent = {}
        for _, m in sent do
            local p = m.payload
            if string.sub(m.name, 1, 10) == "vise-parq:" then table.insert(W.garage_msgs, m) end
            if m.name == "vise-trailer-cash:book" then
                local ok = W.cash + p.delta >= 0
                if ok then W.cash += p.delta end
                table.insert(W.answers, { name = "vise-trailer-cash:booked", payload = { n = p.n, ok = ok, why = if ok then nil else "funds", balance = W.cash } })
            elseif m.name == "vise-trailer-cash:ask" then
                table.insert(W.answers, { name = "vise-trailer-cash:account", payload = { balance = W.cash } })
            elseif m.name == "vise-plate:copy" then
                W.copies = (W.copies or 0) + 1
                if W.stray then
                    -- another script's question answered first: another car
                    table.insert(W.answers, { name = "vise-plate:copied", payload = { ok = true, veh = string.rep("ab", 16), text = "WRONG1", keys = "AAAA,0BAC40AB8CFB0C90" } })
                end
                if (W.plate_fail or 0) > 0 then
                    W.plate_fail -= 1 -- the game just put the car out: no plate on it yet
                    table.insert(W.answers, { name = "vise-plate:copied", payload = { ok = false, why = "car_plate", veh = p.veh, text = "", keys = "" } })
                else
                    table.insert(W.answers, { name = "vise-plate:copied", payload = { ok = true, veh = p.veh, text = "II4060", keys = "AAAA,51BD3D233BD5DCC1" } })
                end
            end
        end
        W.frame = {}
        if STEPS then STEPS() end
        for _, f in v.ticks do f(W.dt or 0.1) end
        if STEPS then W.steps = math.max(W.steps or 0, STEPS()) end
        W.pad = {}
    end
end
local function shows(s: string): boolean
    for _, t in W.frame do
        if string.find(t, s, 1, true) then return true end
    end
    return false
end
local function dump(name: string)
    if not DUMP then return end
    for _, q in (Draw :: any).state.record do
        print(string.format("PIECE %s|%s|%.2f|%.2f|%.2f|%.2f|%d|%d|%d|%.3f|%s|%.5f|%.5f|%.5f|%.5f|%.2f", name, q[1], q[2], q[3], q[4], q[5],
            q[6], q[7], q[8], q[9], tostring(q[10]), q[12], q[13], q[14], q[15], q[16]))
    end
end
local function press(b: string)
    W.pad[b] = true
    tick()
    tick()
end

-- 1. the icon (the game in German)
W.lang = Core.joaat("de")
tick(40) -- (what is for sale is worked out over the first 27 ticks)
check(W.app_adds == 1, "phone icon added once")

-- 2. into a bay for sale (German)
W.lang = Core.joaat("de")
local P, bay = 0, nil :: any
for p = 1, #Core.PARKS do
    local o = Core.offers(p, 77)
    local best = nil
    for k in o do
        local b = Core.bay(k) :: any
        if Core.run_length(b, o) >= 2 then best = b end
    end
    if best then P, bay = p, best break end
end
check(bay ~= nil, "a park with bays side by side")
W.ents[PLAYER].x, W.ents[PLAYER].y, W.ents[PLAYER].z = bay.x, bay.y, bay.z
tick(10)
check(W.gens_off > 0, "bays near you held (generators off): " .. W.gens_off)
check(#W.objectives > 0 and string.find(W.objectives[#W.objectives], "Zu kaufen", 1, true) ~= nil, "message in the bay for sale: " .. tostring(W.objectives[#W.objectives]))
-- out of the bay: the line goes (the game would keep it as the objective, on the HUD button and the map)
W.objectives_cleared = 0
W.ents[PLAYER].x += 30
tick(6)
check(W.objectives_cleared == 1, "the bay's message taken away when you leave the bay")
W.ents[PLAYER].x -= 30
tick(6)

-- 3. open the app there: the bay's page in the car park
W.phone_open = true
W.launches = 1
tick(3)
-- the start screen first: the barrier, the word mark, a line of the agent, the barrier's sound
check(shows("splash") and not shows(Core.PARKS[P].name), "the start screen shows first")
check(W.sounds[#W.sounds] == "@/assets/vise_parq_open.wav", "the barrier sounds")
local line_ok = false
for _, t in Core.WORDS.de.tagline do if shows(t) then line_ok = true end end
check(line_ok, "one of the agent's lines on the start screen")
tick(9)
dump("0_splash")
tick(7)
check(not shows("splash"), "the start screen goes by itself")
dump("1_park")
check(shows(Core.PARKS[P].name), "car park named: " .. Core.PARKS[P].name)
check(shows("Ebene " .. bay.floor .. " von"), "the floor of the bay")
check(shows("Platz " .. bay.no), "the bay you stand in is listed")
check(shows("nebeneinander"), "the section is shown: side by side")
local price = Core.price(bay, (function()
    local s = table.clone(Core.offers(P, 77)) return s end)())
check(shows(Core.format_price(price)), "its price " .. Core.format_price(price))
-- a holder left by an earlier run, at the back line on both sides: the one where the sign comes goes away
local strays = {
    new_obj("obj", "0x2D1F35929C823C3F", bay.x - bay.ay * bay.d, bay.y + bay.ax * bay.d, bay.z + 0.5),
    new_obj("obj", "0x2D1F35929C823C3F", bay.x + bay.ay * bay.d, bay.y - bay.ax * bay.d, bay.z + 0.5),
}
-- 4. buy: A on the bay asks, "Nein" first
local cash0 = W.cash
press("A")
check(shows("kaufen?"), "buying asks: " .. table.concat(W.frame, "|"))
dump("1b_ask")
press("A")
check(W.cash == cash0, "a second press does not buy")
press("A")
press("DPAD_UP")
press("A")
tick(3)
check(W.cash == cash0 - price, "paid " .. price .. " (" .. (cash0 - W.cash) .. ")")
check(shows("Route") and shows("Verkaufen") and shows("Kennzeichen am Schild"), "the bay's own page")
check(shows("stamp"), "the stamp lands on the bought bay")
check(W.sounds[#W.sounds] == "@/assets/vise_parq_bought.wav", "the till rings")
check(shows(Core.pitch(bay.key)), "the agent's line about the bay")
dump("2_bought")
check(W.sets_done > 0 and string.find(W.payload, bay.key, 1, true) ~= nil, "in the story save: " .. tostring(W.payload))
-- 5. close, park a car there, get out: the plate goes on the sign
press("B")
press("B")
W.ents[CAR] = { kind = "veh", model = CAR_MODEL, x = bay.x + 0.3, y = bay.y, z = bay.z }
W.last_vehicle = CAR
W.phone_open = false
tick(40)
check(W.copies == 1, "the plugin was asked for the car's plate once")
check(string.find(W.payload, "II4060", 1, true) ~= nil, "car and plate saved")
local signs, letters = 0, 0
for _, e in W.ents do
    if e.model == "0x1DF2474A8E400C44" then signs += 1 end
    if type(e.model) == "string" and Core.PLATES.glyphs["0I" .. "F7A36823"] and e.model == Core.PLATES.glyphs["0I" .. "F7A36823"] then letters += 1 end
end
check(signs == 1, "one sign at the bay: " .. signs)
check((W.ents[strays[1]] == nil) ~= (W.ents[strays[2]] == nil), "the holder left by an earlier run beside the sign is taken away")
local solid_ok = true
for _, e in W.ents do
    if e.kind == "obj" and (e.solid == true) ~= (e.model == "0x1DF2474A8E400C44") then solid_ok = false end
end
check(solid_ok, "only the sign's pole is solid, not its plate or holder")
do -- the sign stands at the back of its bay, facing the lane: on the side its heading says
    local sg: any = nil
    for _, e in W.ents do if e.model == "0x1DF2474A8E400C44" then sg = e end end
    local v = -(sg.x - bay.x) * bay.ay + (sg.y - bay.y) * bay.ax
    local fh = math.abs(math.sin(sg.h - bay.h)) < 1e-3 and math.cos(sg.h - bay.h) > 0
    check((v > 0) == fh, "the sign faces the way its side says")
end
check(W.ents[CAR] ~= nil, "your car was not swept away")
local parts = 0
for _, e in W.ents do if e.kind == "obj" then parts += 1 end end
check(parts >= 3, "sign, holder, plate and letters made: " .. parts)
-- an NPC car in another held bay goes
local list = {}
for k in Core.offers(P, 77) do if k ~= bay.key then table.insert(list, k) end end
local other = Core.bay(list[1]) :: any
W.ents["VEH-NPC-00000001"] = { kind = "veh", model = "0x0000000000000BAD", x = other.x, y = other.y, z = other.z }
tick(25)
check(W.ents["VEH-NPC-00000001"] == nil, "a car of the game in a bay for sale is taken away")

-- 6. app again: the bay of yours where you stand
W.phone_open = true
W.launches = 1
tick(3)
press("A") -- a press skips the start screen
check(not shows("splash"), "a press skips the start screen")
check(shows("II4060") and shows("Banshee"), "the car's plate and name on the bay's page")
dump("3_bay")
-- toggle plate, route
press("DPAD_DOWN")
press("A")
tick()
check(shows("Aus"), "plate on the sign switched off")
press("DPAD_UP")
press("A")
check(W.routes == 1, "route set")
-- back to the list
press("B")
check(shows("Meine Plätze") and shows("Dein Imperium") and shows("1 Parkhaus"), "my spots list, with your empire")
dump("4_mine")
press("DPAD_RIGHT")
check(shows("ab $"), "car parks to buy in, with prices")
check(not shows("Parkhaus 1"), "no numbered car parks")
dump("5_near")
press("DPAD_LEFT")
-- 6a. the game puts a car out of your garage into your bay (a mission car, type 8): it stays, and its plate
-- goes on the sign
W.ents[CAR] = nil
W.last_vehicle = nil
W.ents["VEH-GARAGE-00001"] = { kind = "veh", model = "0x00000000000000AB", pop = 8, x = bay.x + 0.2, y = bay.y, z = bay.z }
local copies0 = W.copies
tick(40)
check(W.ents["VEH-GARAGE-00001"] ~= nil, "the garage's car in your bay stays")
check(W.copies == copies0 + 1, "its plate read for the sign")
check(string.find(W.payload, ",AB,", 1, true) ~= nil, "the sign's car is the garage's: " .. W.payload)
W.ents[CAR] = W.ents["VEH-GARAGE-00001"]
W.ents["VEH-GARAGE-00001"] = nil
W.last_vehicle = CAR
-- 6b. the game garage: Parq tells the plugin where the bay is, and that you are in that car park
local lay, entered = nil, nil
for _, e in W.garage_msgs do
    if e.name == "vise-parq:garages" then lay = e.payload.s end
    if e.name == "vise-parq:enter" then entered = e.payload.g end
end
check(type(lay) == "string" and string.match(lay, "^0|0,[%-%d.]+,[%-%d.]+,[%-%d.]+,[%-%d.]+$") ~= nil, "the garage layout sent: " .. tostring(lay))
check(entered == 0, "the plugin told the player came into garage 0's car park")
-- the garage plugin hears whether you are at your bays, and whether in a car
local spots = nil
for _, e in W.garage_msgs do if e.name == "vise-parq:spots" then spots = e.payload end end
check(spots ~= nil and spots.g == 0 and spots.on == true and spots.car == false, "on foot at the bays: at the spots of garage 0, not in a car")
W.in_vehicle = CAR
tick(40)
for _, e in W.garage_msgs do if e.name == "vise-parq:spots" then spots = e.payload end end
check(spots ~= nil and spots.g == 0 and spots.on == true and spots.car == true, "in a car at the bays: the plugin told so")
W.in_vehicle = nil
tick(40)
for _, e in W.garage_msgs do if e.name == "vise-parq:spots" then spots = e.payload end end
check(spots ~= nil and spots.g == 0 and spots.on == true and spots.car == false, "got out there: still at the spots, no longer in a car")
local held = nil
for _, e in W.garage_msgs do if e.name == "vise-parq:held" then held = e.payload.s end end
check(type(held) == "string" and #string.split(held, ";") > 100, "the bays to keep free sent to the plugin")
check(string.find(W.payload, bay.key .. ",", 1, true) ~= nil and string.match(W.payload, ",0,0$") ~= nil, "garage and slot in the save")
-- 6c. you drive the bay's car away: the bay forgets it, its plate comes off
local car = W.ents[CAR]
car.x += 40
tick(30)
check(string.find(W.payload, "II4060", 1, true) == nil, "the car drove off: the plate came off: " .. W.payload)
-- back in its bay: read again, and another script's answer for another car does not count
car.x -= 40
W.stray = true
tick(30)
W.stray = false
check(string.find(W.payload, "II4060", 1, true) ~= nil and string.find(W.payload, "WRONG1", 1, true) == nil,
    "back: its own plate, not another script's car: " .. W.payload)
-- the game took the car elsewhere (delivery, another garage): the bay stays empty while you are there
W.ents[CAR] = nil
tick(40)
check(string.find(W.payload, "II4060", 1, true) == nil, "an empty bay loses the plate: " .. W.payload)
-- the car turns up somewhere else and you sit in it: it is not that bay's car any more (already gone here)
W.ents[CAR] = car
W.last_vehicle = CAR
tick(30)
check(string.find(W.payload, "II4060", 1, true) ~= nil, "the car is back in its bay: its plate again")
-- 6c2. the game puts the car out and its plate is not there yet: asked again a little later, never saved empty
W.ents[CAR] = nil
tick(40)
W.ents[CAR] = car
W.plate_fail = 1
local cf = W.copies
tick(100)
check(W.copies >= cf + 2 and string.find(W.payload, "II4060", 1, true) ~= nil, "a plate not there yet is read again: " .. (W.copies - cf) .. " reads")
-- 6d. the game's garage books: the bay's car is the one booked in its garage slot, wherever it is
W.books = { [0] = { [0] = 77 } }
tick(30)
check(string.find(W.payload, "II4060", 1, true) ~= nil, "books: the car in the bay is the booked one")
car.x += 40 -- you drive it away: it is still booked here, so the sign keeps its plate
tick(30)
check(string.find(W.payload, "II4060", 1, true) ~= nil, "books: driving the car keeps its plate (still booked here)")
W.books[0][0] = nil -- the game parked it in another garage
tick(30)
check(string.find(W.payload, "II4060", 1, true) == nil, "books: the slot is empty: the plate comes off")
W.books[0][0] = 77 -- it comes back (the game put it here again), you are not there to see it
tick(30)
check(string.find(W.payload, "II4060", 1, true) ~= nil, "books: the known car is back: its plate from afar")
W.books[0][0] = 78 -- another car of yours, never seen: no plate yet
tick(30)
check(string.find(W.payload, "II4060", 1, true) == nil, "books: another car: the old plate comes off")
W.books[0][0] = 77
car.x -= 40
tick(30)
-- you get into your car in your bay: it is let go (a garage car could stay fixed in place)
car.frozen = true
W.in_vehicle = CAR
tick(30)
check(car.frozen == false, "the car you sit in, in your bay, is let go")
W.in_vehicle = nil
-- the car's place in the game garage: off the middle towards the lane, clear of the sign
local lay2 = nil
for _, e in W.garage_msgs do if e.name == "vise-parq:garages" then lay2 = e.payload.s end end
local gx, gy = string.match(lay2 or "", "^0|0,([%-%d.]+),([%-%d.]+),")
local off = if gx then math.sqrt((tonumber(gx) - bay.x) ^ 2 + (tonumber(gy) - bay.y) ^ 2) else -1
check(math.abs(off - Core.car_shift(bay)) < 0.02, string.format("the car's place is %.2f m off the middle (%.2f)", off, Core.car_shift(bay)))
-- 7. sell: not while a car stands there, then yes
press("A")
press("DPAD_DOWN")
press("DPAD_DOWN")
press("A")
check(not shows("verkaufen?") and shows("Da steht ein Auto"), "no selling while a car stands there")
W.ents[CAR] = nil
W.last_vehicle = nil
-- away from the car park the game has your garage's cars put away: no selling from afar
local me = W.ents[PLAYER]
local hx, hy = me.x, me.y
me.x, me.y = me.x + 500, me.y + 500
tick(10)
press("A")
check(not shows("verkaufen?") and shows("Fahr zum Parkhaus"), "no selling from afar")
me.x, me.y = hx, hy
tick(30)
press("A")
check(not shows("verkaufen?"), "not right after you came back: the game may still put the cars out")
tick(90)
press("A")
check(shows("verkaufen?"), "sell asks")
dump("6_sell")
local back_ = Core.sell_price(price)
local c1 = W.cash
press("A")
tick(3)
check(W.cash == c1 + back_, "sold for " .. back_)
check(string.find(W.payload, bay.key, 1, true) == nil, "gone from the save")
tick(5)
local signs2 = 0
for _, e in W.ents do if e.model == "0x1DF2474A8E400C44" then signs2 += 1 end end
check(signs2 == 0, "the sign is gone")

-- 8. English, unload
W.lang = Core.joaat("en")
tick(40)
check(shows("My spots") or shows("Buy"), "English words")
W.lang = Core.joaat("ja")
tick(40)
check(Core.language == "en", "Japanese without the game's font: English for now")
-- every press has its sound: back its own
local function heard(f: () -> ()): string?
    local n = #W.sounds
    f()
    return if #W.sounds > n then W.sounds[n + 1] else nil
end
check(heard(function() press("B") end) == "@/assets/vise_parq_back.wav", "back has its own sound")

-- 8b. the game's days: changing and special offers follow the date, a special offer is announced by message
local function date_of(n: number): { number }
    local y, m, d = 2019, 7, 26 -- the game's month counts from 0
    local dim = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
    for _ = 1, n do
        d += 1
        if d > dim[m + 1] + (if m == 1 and y % 4 == 0 then 1 else 0) then
            d, m = 1, m + 1
            if m > 11 then m, y = 0, y + 1 end
        end
    end
    return { y, m, d }
end
check(Core.day_number(2019, 7, 26) + 40 == Core.day_number(table.unpack(date_of(40))), "day numbers count on across months")
local base = Core.day_number(2019, 7, 26)
local start_n, last_n, sid = nil :: number?, nil :: number?, nil :: string?
for n = 1, 60 do
    for id, e in Core.specials(77, base + n) do
        if e.start == base + n and e.last > e.start and not start_n then start_n, last_n, sid = n, e.last - base, id end
    end
end
check(start_n ~= nil, "a special offer within 60 days")
-- Parq's messages: what goes to vise-parq-sms (event "vise-parq:sms", VISE text keys, newest first)
local function last_sms(): any
    for _, q in { W.sent, W.garage_msgs } do
        for i = #q, 1, -1 do
            if q[i].name == "vise-parq:sms" then
                return q[i].payload
            end
        end
    end
    return nil
end
local function has_sms(p: any, word: string): boolean
    for i = 1, if p then p.n else 0 do
        if string.find((W.texts or {})[p["m" .. i]] or "", word, 1, true) == 1 then
            return true
        end
    end
    return false
end
W.date = date_of(start_n :: number)
tick(6)
local sp = last_sms()
check(sp ~= nil and sp.n >= 1 and sp.unread == true and has_sms(sp, "Special offer"), "a message when a special offer starts")
check(sp ~= nil and sp.preview == sp.m1 and sp.n <= Core.SMS_MAX, "the newest one is the preview")
check(sp ~= nil and type(sp.load) == "number" and sp.load >= 1, "the message plugin hears which story load it is")
check(sp ~= nil and type(sp.p1) == "number" and sp.p1 ~= 0 and type(sp.l1) == "number" and sp.x1 == nil, "the message carries the map pin of its car park")
local routes_before = W.routes
for _, f in W.listeners["vise-parq:sms-state"] or {} do
    f({ stamp = sp.stamp, anchor = 0x938DC279, opened = true })
end
tick(12)
local sp2 = last_sms()
check(sp2 ~= nil and sp2.unread == false and sp2.anchor == 0x938DC279 and sp2.anchor_stamp == sp.stamp, "read once the chat was opened; the place kept")
check(W.routes == routes_before and sp2.p1 == sp.p1, "opening the chat sets no route; the pin stays the same")
local mid_n = (start_n :: number) + ((last_n :: number) - (start_n :: number)) // 2
W.date = date_of(mid_n)
tick(6)
local sp3 = last_sms()
check(sp3 ~= nil and sp3.unread == true and has_sms(sp3, "Don't forget") and has_sms(sp3, "Special offer"), "a reminder in the middle, the first message still there")
W.date = date_of(last_n :: number)
tick(6)
check(has_sms(last_sms(), "Last day"), "a message on its last day")
W.date = date_of((last_n :: number) + 1)
tick(6)
local spx = last_sms()
local expired = false
for i = 1, if spx then spx.n else 0 do
    if spx["x" .. i] == 1 and spx["p" .. i] == nil then expired = true end
end
check(expired and (W.blips_gone or 0) >= 1, "after the offer its messages show an expired pin, and its blip is gone")
W.date = date_of(last_n :: number)
tick(40)
check(string.find(W.payload or "", ";M", 1, true) ~= nil, "the save keeps how far the messages were read: " .. tostring(W.payload))
-- a story load takes every blip away: the pins get new ones, and a number that is another's by then is let be
do
    local function pin(): number?
        local p = last_sms()
        for i = 1, if p then p.n else 0 do if p["p" .. i] then return p["p" .. i] end end
        return nil
    end
    local old = pin() :: number
    check(old ~= nil and W.blip_at[old] ~= nil, "a pin before the load")
    W.blip_at = { [old] = { 1, 2, 3 } }
    W.gen += 1
    tick(60)
    local new = pin()
    check(new ~= nil and new ~= old and W.blip_at[new] ~= nil and last_sms().load == W.gen, "a new map pin after loading a save again")
    check(W.blip_at[old] ~= nil, "a blip of someone else is not taken away")
    W.blip_at = {} -- gone a little after the load too
    tick(60)
    check(pin() ~= nil and pin() ~= new and W.blip_at[pin()] ~= nil, "and when it goes only after that")
    local same = pin()
    tick(60)
    check(pin() == same, "a pin that is still there stays")
end
W.date = date_of(start_n :: number)
tick(2)
-- standing in a bay of the special offer: the line at the bottom says what kind of offer it is
local sb = Core.bay((Core.specials(77, base + (start_n :: number))[sid :: string]).group.keys[1]) :: any
local px, py, pz = W.ents[PLAYER].x, W.ents[PLAYER].y, W.ents[PLAYER].z
W.ents[PLAYER].x, W.ents[PLAYER].y, W.ents[PLAYER].z = sb.x, sb.y, sb.z
tick(6)
check(string.find(W.objectives[#W.objectives], "Special offer", 1, true) ~= nil, "a bay of the special offer says so: " .. tostring(W.objectives[#W.objectives]))
-- the app: a golden star behind the name of that car park, on its page and in the Buy list, only while the offer is on
do
    W.phone_open, W.launches = true, 1
    tick(3)
    press("A") -- past the start screen
    tick(12)
    local function after_name(): boolean
        for i, t in W.frame do
            if string.find(t, Core.PARKS[sb.park].name, 1, true) then return W.frame[i + 1] == "star" end
        end
        return false
    end
    local function stars(): number
        local n = 0
        for _, t in W.frame do if t == "star" then n += 1 end end
        return n
    end
    check(after_name() and stars() == 1, "a star behind the car park's name on its page: " .. table.concat(W.frame, "|"))
    dump("8_star_park")
    press("B")
    tick(14)
    check(after_name() and stars() == 1, "a star behind its name in the Buy list, and only there: " .. table.concat(W.frame, "|"))
    dump("8_star_list")
    local on_next = next(Core.specials(77, base + (last_n :: number) + 1)) ~= nil
    W.date = date_of((last_n :: number) + 1)
    tick(80)
    check(on_next or stars() == 0, "no star once the offer is over")
    press("B")
    press("B")
    W.phone_open = false
    W.date = date_of(start_n :: number)
    tick(6)
end
W.ents[PLAYER].x, W.ents[PLAYER].y, W.ents[PLAYER].z = px, py, pz
tick(6)
W.date = nil

-- 9. Another garage mod (ViceGarage and the like): the garage plugin says where its car slots are; Parq keeps running
-- and does not sell those bays
local tp, tk = nil :: number?, nil :: string?
for p = 1, #Core.PARKS do
    for k in Core.offers(p, 77, {}, nil) do
        tp, tk = p, k
        break
    end
    if tk then break end
end
local tb = Core.bay(tk :: string) :: any
for _, f in W.listeners["vise-parq:garage"] or {} do
    f({ ready = true, owned = "", taken = string.format("%.1f,%.1f,%.1f;", tb.x, tb.y, tb.z), old = "plugins\\vise-plate.asi" })
end
tick(2)
local said_taken = false
for _, l in W.logs do if string.find(l, "other mods' garages: 1", 1, true) then said_taken = true end end
check(said_taken, "the car slots of another mod's garage are heard")
W.phone_open = true
W.launches = 1
tick(3)
check(shows("splash") or shows("My spots") or shows("Buy"), "Parq stays on with another garage mod")
local said_old = false
for _, l in W.logs do if string.find(l, "old Parq files beside the package", 1, true) then said_old = true end end
check(said_old, "old Parq files beside the package are said in the log")
local saw_old = false
for _ = 1, 80 do tick(1) if shows("Delete the old Parq files") then saw_old = true break end end
check(saw_old, "the app says which old Parq files to delete")
-- 10. A save editor wrote the story save anew without Parq's part: the copy in scripts\.data brings the bays back
check(Core.backup_list(W.store.backup) [1] == nil, "no copy left of bays you sold")
local before = Core.decode_save(nil, 1)
before.seed = 4242
for i = 1, 2 do table.insert(before.bays, { key = Core.bays(tp :: number)[i].key, paid = 20000, plate_on = true, g = 0, s = i - 1 }) end
W.gen += 1
W.payload = Core.encode_save(before) -- a story save with bays (from an older Parq too): a copy is made at once
tick(3)
check(Core.backup_list(W.store.backup)[1] ~= nil and Core.backup_list(W.store.backup)[1].seed == 4242, "a copy of the bays beside the saves")
W.phone_open = false
tick(2)
W.gen += 1
W.payload = nil
tick(3)
W.phone_open = true
W.launches = 1
tick(3)
press("A") -- past the start screen
local saw_restore = false
for _ = 1, 20 do tick(1) if shows("This save has none of your Parq bays") then saw_restore = true break end end
check(saw_restore and shows("Bring back your bays (" .. #before.bays .. ")") and shows("Start fresh here"), "the app offers the bays back")
press("A")
tick(3)
local back = Core.decode_save(W.payload, 1)
check(back.seed == before.seed and #back.bays == #before.bays and back.bays[1].key == before.bays[1].key,
    "the bays and the seed are back in the story save")
check(not shows("This save has none"), "the offer is gone once taken")
-- a load with slow ticks, many bays of yours and 200 car slots of another garage mod; the day changes, the Buy page is open
do
    W.phone_open = false
    tick(3)
    local full = Core.decode_save(nil, 1)
    full.seed = 987654321
    for i = 1, 60 do table.insert(full.bays, { key = Core.bays(1 + (i - 1) % 16)[1 + (i - 1) // 16].key, paid = 20000, plate_on = true, g = (i - 1) % 16, s = (i - 1) // 16 }) end
    local taken = {}
    for i = 1, 200 do table.insert(taken, string.format("%.1f,%.1f,%.1f;", i * 31, i * -17, 5)) end
    table.insert(W.answers, { name = "vise-parq:garage", payload = { ready = 16, owned = 16, taken = table.concat(taken) } })
    W.steps, W.dt = 0, 0.6
    W.gen += 1
    W.payload = Core.encode_save(full)
    W.date = { 2019, 8, 7 }
    tick(40)
    W.date = { 2019, 8, 8 }
    tick(4)
    W.phone_open, W.launches = true, 1
    tick(30)
    press("DPAD_RIGHT")
    W.date = { 2019, 8, 9 }
    tick(12)
    W.dt = nil
    check(W.steps == nil or W.steps < 60000, "no tick near VISE's limit of 120000 steps: " .. tostring(W.steps))
    if STEPS then print("most steps in a tick: " .. W.steps) end
end
for _, f in v.unloads do f("reload") end
check(W.gens_on > 0, "bays let go on unload")

for _, l in W.logs do if string.find(l, "failed", 1, true) then print("  log: " .. l) end end
print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then error("tests failed") end
