--!strict
-- Parq (was SpotHog): buy single parking bays in the game's multi-storey car parks with game money, from the phone.
-- Bays for sale stand empty (no car of the game parks there); a bay of yours gets the reserved sign with the
-- plate of the car you parked in it. Drive there first and look, or buy from anywhere.
-- Needs VISE 0.8.0 (paying: VISE::_ADD_CASH onto BuckMe), vise-parq-garage (the game garages) and vise-plate (the car's plate on the sign).

local Core = require("@/vise_parq_core")
local Draw = require("ui_kit_draw")

local VERSION = "0.4.2"
local APP_NAME = "vise_parq"
local SAVE_NAME = "vise_spothog" -- the name in the story saves since SpotHog: kept, so the bays bought then stay
local STORE_KEY = "save"
-- One picture (2048 x 1024) holds the word mark, the cards, the pictograms, the stamp and the barrier's 16 frames
-- (the game holds 16 pictures for every mod together).
local ART = "@/assets/vise_parq_art.png"
local ART_UV = {
    logo = { 0, 0, 0.3584, 0.27832, 734 / 285 }, -- u0, v0, u1, v1, width / height
    hazard = { 0, 0.28906, 0.5, 0.3125, 1024 / 24 },
    stamp = { 0, 0.32031, 0.25, 0.82031, 1 },
    card = { 0.25, 0.32812, 0.5, 0.45312, 4 }, -- the game apps' card, white: tinted when drawn
    ring = { 0.25, 0.46094, 0.5, 0.58594, 4 }, -- the ring round the chosen card
    pill = { 0.25, 0.59375, 0.375, 0.64062, 256 / 48 },
    car = { 0.25, 0.64844, 0.28125, 0.71094, 1 },
    pin = { 0.285155, 0.64844, 0.316405, 0.71094, 1 },
    psign = { 0.32031, 0.64844, 0.35156, 0.71094, 1 },
    route = { 0.35547, 0.64844, 0.38672, 0.71094, 1 },
    plate = { 0.390625, 0.64844, 0.421875, 0.71094, 1 },
    tag = { 0.42578, 0.64844, 0.45703, 0.71094, 1 },
    star = { 0.4609375, 0.6484375, 0.4921875, 0.7109375, 1 },
}
local SOUND = {
    tap = "@/assets/vise_parq_tap.wav", bought = "@/assets/vise_parq_bought.wav", sold = "@/assets/vise_parq_sold.wav",
    open = "@/assets/vise_parq_open.wav", back = "@/assets/vise_parq_back.wav", move = "@/assets/vise_parq_move.wav",
    tab = "@/assets/vise_parq_tab.wav",
}
local SPLASH_SECONDS = 1.7

local SETTINGS = {
    language = "auto", -- "auto" = the game's; or en, de, fr, es, it, pt, pl, ru, ja, ko, zh, zt
    plate_default = true, -- a new bay shows the car's plate on its sign
    markers = true, -- the game's own marker over bays near you: grey for sale, teal yours
    near = 300, -- metres: car parks this near have their bays held (no cars of the game in them)
    sign_near = 110, -- metres: signs of your bays stand this near
    max_signs = 16, -- at most this many signs at once (nearest first)
    route_done = 12,
}

local SIGN = "0x1DF2474A8E400C44" -- vise_parking_permit_short
local HOLDER = "0x2D1F35929C823C3F" -- vise_plate_holder4
local OFF_Y, OFF_Z = -0.083, 0.50 -- the plate's middle in the sign's frame
local HOLDER_Z = 0
local SIGN_FOOT = 0.14 -- the pole's bolted flange sits this far above the model's middle: it stands on the floor
local PW, PH = 0.146342, 0.072615 -- half width / height of the plate
local FONT_U0, FONT_U1, FONT_V = 0.073, 0.927, 0.492

local clock = 0.0
local said: { [string]: boolean } = {}
local function log(s: string)
    vise.log("vise_parq: " .. s)
end
local function log_once(k: string, s: string)
    if not said[k] then
        said[k] = true
        log(s)
    end
end
local function play(name: string)
    local a: any = (vise :: any).audio
    if type(a) == "table" and type(a.play) == "function" then
        pcall(a.play, SOUND[name])
    end
end
local function call(name: string, sig: string, ...: any): (boolean, ...any)
    return pcall(vise.native.call, name, sig, ...)
end
local function valid(h: any): boolean
    if type(h) ~= "string" then
        return false
    end
    local ok, r = pcall(vise.native.handle_valid, h)
    return ok and r == true
end
local function hbuf(h: string): buffer
    local b = buffer.create(16)
    buffer.writestring(b, 0, h)
    return b
end
local function tbuf(s: string): buffer
    local b = buffer.create(#s + 1)
    buffer.writestring(b, 0, s)
    return b
end
local function handle_hex(h: string): string
    local parts = table.create(16)
    for i = 1, 16 do
        parts[i] = string.format("%02x", string.byte(h, i) or 0)
    end
    return table.concat(parts)
end
local ZERO16 = string.rep("\0", 16) -- "no entity" for a handle argument

local function player_ped(): string?
    local ok, ped = call("PLAYER::PLAYER_PED_ID", "->h")
    return if ok and valid(ped) then ped else nil
end
local function coords(h: string): (number?, number?, number?)
    local ok, x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    if ok and type(x) == "number" then
        return x, y, z
    end
    return nil, nil, nil
end

-- Is this blip still ours? A story load takes every blip away, and its number can then be another's.
type Blip = { id: number, x: number, y: number, z: number }
local function blip_there(b: Blip): boolean
    local ok, x, y = call("MAP::GET_BLIP_COORDS", "i32->v3", b.id)
    if not ok or type(x) ~= "number" or type(y) ~= "number" then
        return true -- not to be told: left as it is
    end
    return math.abs(x - b.x) < 1.5 and math.abs(y - b.y) < 1.5
end

-- ------------------------------------------------------------------ the game's font, languages

-- The kit's own font has Latin letters only. For Russian, Japanese, Korean and Chinese the draw kit is let
-- ask VISE for the game's font; until it is there, or where it lacks the letters, the words are English.
local want_game_font = false
;(Draw :: any).hooks.game_atlas = function()
    if not want_game_font then
        return nil, "off in vise_parq (Latin language)"
    end
    local g: any = vise.gameui
    if type(g) ~= "table" or type(g.game_atlas) ~= "function" then
        return nil, "no game_atlas"
    end
    return g.game_atlas()
end

local PLAIN: { [string]: string } = {
    ["ß"] = "ss", ["Ä"] = "Ae", ["Ö"] = "Oe", ["Ü"] = "Ue",
    ["á"] = "a", ["â"] = "a", ["ã"] = "a", ["Á"] = "A", ["À"] = "A", ["Â"] = "A", ["Ã"] = "A",
    ["ê"] = "e", ["ë"] = "e", ["É"] = "E", ["È"] = "E", ["Ê"] = "E",
    ["í"] = "i", ["ì"] = "i", ["î"] = "i", ["ï"] = "i", ["Í"] = "I", ["Ì"] = "I",
    ["ó"] = "o", ["ò"] = "o", ["ô"] = "o", ["õ"] = "o", ["Ó"] = "O", ["Ò"] = "O", ["Ô"] = "O", ["Õ"] = "O",
    ["ú"] = "u", ["ù"] = "u", ["û"] = "u", ["Ú"] = "U", ["Ù"] = "U",
    ["Ç"] = "C", ["Ñ"] = "N", ["¿"] = "", ["¡"] = "", ["«"] = "\"", ["»"] = "\"",
    ["ą"] = "a", ["ć"] = "c", ["ę"] = "e", ["ł"] = "l", ["ń"] = "n", ["ś"] = "s", ["ź"] = "z", ["ż"] = "z",
    ["Ą"] = "A", ["Ć"] = "C", ["Ę"] = "E", ["Ł"] = "L", ["Ń"] = "N", ["Ś"] = "S", ["Ź"] = "Z", ["Ż"] = "Z",
}
local function plain(s: string): string
    if Draw.font_source() == "game" then
        return s
    end
    return (string.gsub(s, "[\xC2-\xC5][\x80-\xBF]", PLAIN))
end

local function ncodes(s: string): number
    local n = 0
    for i = 1, #s do
        local b = string.byte(s, i)
        if b < 0x80 or b >= 0xC0 then
            n += 1
        end
    end
    return n
end

-- Does the font in use have the letters of these words? (a missing letter is drawn as "?")
local function font_has(words: string): boolean
    local q = string.rep("?", ncodes(words))
    return math.abs(Draw.measure(words, 24) - Draw.measure(q, 24)) > 0.5
end

local game_lang = "en" -- what the game is set to
local lang_timer = 0.0
local lang_raw: any = "unset"
local names_lang = "" -- the language the car park names were read in
local function language_step(dt: number)
    lang_timer -= dt
    if lang_timer > 0 then
        return
    end
    lang_timer = 3
    if SETTINGS.language ~= "auto" then
        game_lang = SETTINGS.language
    else
        local ok, n = call("LOCALIZATION::GET_CURRENT_LANGUAGE", "->i32")
        if ok and n ~= lang_raw then
            lang_raw = n
            game_lang = Core.language_from_game(n)
            log("game language " .. tostring(n) .. ": '" .. game_lang .. "'")
        end
    end
    local code = game_lang
    if not Core.LATIN[code] and Core.LANGS[code] then
        want_game_font = true
        if Draw.font_source() ~= "game" or not font_has(Core.LANGS[code].mine) then
            log_once("font" .. code, "the game's font is not there (yet) for '" .. code .. "': English until it is")
            code = "en"
        end
    end
    if code ~= Core.language then
        Core.set_language(code)
        log("words: '" .. code .. "'")
    end
end

-- ------------------------------------------------------------------ save

local sv: Core.Save = Core.decode_save(nil, 1)
local owned: { [string]: Core.Owned } = {}
local slot: string? = nil -- "save" (story save) or "storage"
local gen: number? = nil
local dirty = false
local save_timer = 0.0
local offers_cache: { [number]: { [string]: string } } = {}
-- the game's day (Core.day_number) the offers are for; nil until read after a load. `messages`: Parq's messages to
-- the phone (vise-parq-sms), set further down
local today = { day = nil :: number?, messages = function() end, pin_style = function(): number
    return 0xD5287ECC
end } -- pin_style: Parq's own blip style for the messages' map pins, once the map part below has made it
local world_reset: () -> () = function() end
-- car slots of other mods' garages (ViceGarage and the like), from the garage plugin: bays there are not for sale
-- old: Parq files left from before the package; backup: the copy of your bays in scripts\.data (Core.backup_put),
-- restore: what it can bring back into a story save that has none of Parq's part (a save editor dropped it)
-- spots: the garage whose bays you are at (vise-parq:spots), -1 for none
-- grid: the slots by the 3 m square they are in; ready: the save's bays for sale are worked out (Core.prepare)
local foreign = { text = "", slots = {} :: { { number } }, grid = {} :: { [number]: { { number } } }, ready = false, old = "", backup = nil :: string?, restore = nil :: { Core.Backup }?,
    keep = function() end, spots = -1, car = false, said_at = -100.0 }
local car_in_bay: (Core.Bay) -> boolean = function(_) return false end
local car_at: (Core.Bay) -> string? = function(_) return nil end
local sell_block: (Core.Bay) -> string? = function(_) return nil end

local function refresh()
    owned = Core.owned_set(sv)
    table.clear(offers_cache)
end

local function offers(p: number): { [string]: string }
    local o = offers_cache[p]
    if o == nil then
        o = Core.offers(p, sv.seed, owned, today.day)
        if #foreign.slots > 0 then
            for k in o do
                local b = Core.bay(k)
                local cx, cy = if b then b.x // 3 else 0, if b then b.y // 3 else 0
                for i = 0, if b then 8 else -1 do -- the slots in the 3 m squares around
                    for _, f in foreign.grid[(cx + i % 3 - 1) * 100000 + cy + i // 3 - 1] or {} do
                        if b and math.abs(f[1] - b.x) < 3 and math.abs(f[2] - b.y) < 3 and math.abs(f[3] - b.z) < 2.5 then
                            o[k] = nil
                        end
                    end
                end
            end
        end
        offers_cache[p] = o
    end
    return o
end

-- Bays for sale plus yours: what counts as "can be bought next to it" for the price.
local function buyable(p: number): { [string]: any }
    local s = table.clone(offers(p)) :: { [string]: any }
    for k in owned do
        local b = Core.bay(k)
        if b and b.park == p then
            s[k] = true
        end
    end
    return s
end

-- The copy of your bays beside the saves (scripts\.data), for a save editor that drops Parq's part of a story save.
foreign.keep = function()
    if foreign.backup == nil then
        local okb, raw = pcall(vise.storage.get, "backup")
        foreign.backup = if okb and type(raw) == "string" then raw else ""
    end
    local b = Core.backup_put(foreign.backup, sv, today.day)
    if b ~= foreign.backup and pcall(vise.storage.set, "backup", b) then
        foreign.backup = b
    end
end

local function write_save(): boolean
    local text = Core.encode_save(sv)
    if slot == "save" then
        if gen == nil then
            return false
        end
        local ok, set, why = pcall(vise.gameui.save_set, SAVE_NAME, gen, text)
        if ok and set == true then
            dirty = false
            foreign.keep()
            return true
        end
        log_once("saveset", "could not put the bays into the story save (" .. tostring(if ok then why else set) .. "); will retry")
        return false
    end
    local ok, stored = pcall(vise.storage.set, STORE_KEY, text)
    if ok and stored ~= false then
        dirty = false
        return true
    end
    return false
end

local function slot_step()
    local gu: any = vise.gameui
    local get = if type(gu) == "table" then gu.save_get else nil
    local function load_storage()
        local ok, raw = pcall(vise.storage.get, STORE_KEY)
        sv = Core.decode_save(if ok then raw else nil, math.floor(clock * 1000) + 7)
        refresh()
        world_reset()
        log(string.format("%d bays (scripts/.data)", #sv.bays))
    end
    if type(get) ~= "function" then
        if slot == nil then
            slot = "storage"
            load_storage()
        end
        return
    end
    local ok, g, payload, why = pcall(get, SAVE_NAME)
    if not ok or type(g) ~= "number" then
        if slot == nil then
            slot = "storage"
            load_storage()
        end
        return
    end
    if g == gen then
        return
    end
    if payload == nil and why == "not_read" then
        log_once("notread" .. g, "the story save could not be read: bays left as they are")
        return
    end
    slot, gen = "save", g
    today.day = nil -- another save: its day is read again, without messages for what is on already
    sv = Core.decode_save(payload, g * 7919 + math.floor(clock * 1000))
    foreign.restore = nil
    if payload == nil then
        dirty = true -- a new save: its seed is kept from now on
        -- or one a save editor wrote anew without Parq's part: the app offers the bays of the copy back
        foreign.keep() -- (reads the copy; a fresh save with no bays changes nothing in it)
        local list = Core.backup_list(foreign.backup, sv.seed)
        if #list > 0 then
            foreign.restore = list
            log(string.format("this story save has no Parq part: %d copies of bays to bring back in the app", #list))
        end
    elseif #sv.bays > 0 then
        foreign.keep() -- a save with bays (from an older Parq too): its copy, before anything can drop them
    end
    refresh()
    world_reset()
    log(string.format("story save load %d: %d bays", g, #sv.bays))
end

-- ------------------------------------------------------------------ paying (BuckMe)

-- Paying goes onto your BuckMe account, through VISE's own booking (VISE::_ADD_CASH on the bank pathset: the game's
-- inventory code, checked byte for byte by VISE; the HUD's totals follow). Up to Parq 0.1.0 it went through the
-- plugin vise-trailer-cash, which from one game start on no longer found the player's account.
local BANK = 0x545AA73A -- PATHSET_PLAYER_CURRENCY_BANK
local paying: any = nil
local account: number? = nil

local function events(): any
    local ev: any = vise.events
    return if type(ev) == "table" and type(ev.emit) == "function" and type(ev.on) == "function" then ev else nil
end
local function emit(name: string, payload: any): boolean
    local ev = events()
    return ev ~= nil and (pcall(ev.emit, name, payload))
end

local function bank_balance(): number?
    local ok, bal = call("VISE::_ADD_CASH", "u32,i64->i64", BANK, 0)
    if ok and type(bal) == "number" and bal >= 0 then
        return bal
    end
    return nil
end

local function ask_account()
    account = bank_balance()
end

local function book(delta: number, done: (boolean, string?) -> ())
    local bal = bank_balance()
    if bal == nil then
        done(false, "no_account")
        return
    end
    if delta < 0 and bal + delta < 0 then
        account = bal
        done(false, "money")
        return
    end
    local ok, after = call("VISE::_ADD_CASH", "u32,i64->i64", BANK, delta)
    if not ok or type(after) ~= "number" or after < 0 then
        log("booking " .. delta .. " failed: " .. tostring(after))
        done(false, "fault")
        return
    end
    account = after
    if after ~= bal + delta then
        log(string.format("booked %d: the account went from %d to %d", delta, bal, after))
    end
    done(true)
end

local function paying_step() end

-- ------------------------------------------------------------------ car park names (the street, as the game names it)

-- Every car park has its own fixed name (vise_parq_parks.luau): the game names none of them.
local function park_name(p: number): string
    local park = Core.PARKS[p]
    return if park and park.name then park.name else Core.tr("park") .. " " .. p
end

-- ------------------------------------------------------------------ messages

-- The game keeps the line as the current objective after it fades (the HUD button and the map show it again), so
-- Parq takes its own line away again: after its time, and the bay's line when you leave the bay.
local objective_on = { id = 0, until_t = 0.0, bay = false, clear = function() end }
local function objective(text: string, bay: boolean?)
    local ok, id = call("VISE::_SHOW_OBJECTIVE", "buf,i32->u32", tbuf(text), 5000)
    if not ok or type(id) ~= "number" or id == 0 then
        log("message not shown: " .. text)
        objective_on.id = 0
        return
    end
    objective_on.id, objective_on.until_t, objective_on.bay = id, clock + 5.5, bay == true
end
objective_on.clear = function()
    if objective_on.id ~= 0 then
        call("VISE::_CLEAR_OBJECTIVE", "u32->b", objective_on.id)
        objective_on.id = 0
    end
end

local note_text, note_until, note_at = "", 0.0, 0.0
local app_open = false
local function note(text: string)
    if app_open then
        note_text, note_until, note_at = text, clock + 4, clock
    else
        objective(text)
    end
end

-- ------------------------------------------------------------------ objects in the world

-- objects of `model` within r of a point
local function near(model: string, x: number, y: number, z: number, r: number): { string }
    local out = {}
    for _, kind in { 4, 3 } do
        local ok, set = call("ITEMSETS::CREATE_ITEMSET", "b->i32", true)
        if not ok or type(set) ~= "number" or set <= 0 then
            return out
        end
        call("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,i32,i32->i32", x, y, z, r, set, kind)
        local _, n = call("ITEMSETS::GET_ITEMSET_SIZE", "i32->i32", set)
        for i = 0, math.min(tonumber(n) or 0, 64) - 1 do
            local _, item = call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", i, set)
            local _, obj = call("MISC::_GET_OBJECT_FROM_INDEXED_ITEM", "i32->h", item)
            if valid(obj) then
                local _, m = call("ENTITY::GET_ENTITY_MODEL", "h->u64", obj)
                if type(m) == "string" and string.upper(m) == string.upper(model) then
                    table.insert(out, obj)
                end
            end
        end
        call("ITEMSETS::DESTROY_ITEMSET", "i32->", set)
        if #out > 0 then
            return out
        end
    end
    return out
end

local claimed: { [string]: boolean } = {} -- objects one of our signs holds


-- Removes the objects of ours within r of a point that no sign holds: left by an earlier run of this script (a
-- reload keeps the game's objects) or asked for and dropped before they came.
local clear_ours: (number, number, number, number) -> number
do
-- Every model a sign is made of (pole, holder, plate backgrounds, letters).
local OURS: { [string]: boolean } = { [string.upper(SIGN)] = true, [string.upper(HOLDER)] = true }
for _, v in Core.PLATES.plates do
    OURS[string.upper(v.model)] = true
end
for _, m in Core.PLATES.glyphs do
    OURS[string.upper(m)] = true
end
clear_ours = function(x: number, y: number, z: number, r: number): number
    local gone = 0
    for _, kind in { 4, 3 } do
        local ok, set = call("ITEMSETS::CREATE_ITEMSET", "b->i32", true)
        if not ok or type(set) ~= "number" or set <= 0 then
            return gone
        end
        call("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,i32,i32->i32", x, y, z, r, set, kind)
        local _, n = call("ITEMSETS::GET_ITEMSET_SIZE", "i32->i32", set)
        local found = {}
        for i = 0, math.min(tonumber(n) or 0, 64) - 1 do
            local _, item = call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", i, set)
            local _, obj = call("MISC::_GET_OBJECT_FROM_INDEXED_ITEM", "i32->h", item)
            if valid(obj) and not claimed[obj] then
                local _, m = call("ENTITY::GET_ENTITY_MODEL", "h->u64", obj)
                if type(m) == "string" and OURS[string.upper(m)] then
                    table.insert(found, obj)
                end
            end
        end
        call("ITEMSETS::DESTROY_ITEMSET", "i32->", set)
        for _, e in found do
            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", e, true, true)
            local okd = call("OBJECT::DELETE_OBJECT", "buf->", hbuf(e))
            if not okd then
                call("ENTITY::DELETE_ENTITY", "buf->", hbuf(e))
            end
            gone += 1
        end
        if #found > 0 then
            return gone
        end
    end
    return gone
end
end

-- solid: the sign's pole, which you and cars bump into; its plate and holder are not, so they never push it.
local function put(e: string, x: number, y: number, z: number, heading: number, exact: boolean, solid: boolean)
    call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", e, true, true)
    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", e, true)
    call("ENTITY::SET_ENTITY_COLLISION", "h,b,b->", e, solid, false)
    call("ENTITY::SET_ENTITY_HEADING", "h,f32->", e, heading)
    local sx, sy, sz = x, y, z
    for _ = 1, if exact then 3 else 1 do
        call("ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,b->", e, sx, sy, sz, false, false, false, false)
        local gx, gy, gz = coords(e)
        if gx == nil then
            break
        end
        local dx, dy, dz = gx - x, (gy :: number) - y, (gz :: number) - z
        if dx * dx + dy * dy + dz * dz < 1e-6 then
            break
        end
        sx, sy, sz = sx - dx, sy - dy, sz - dz
    end
end

local function delete_object(e: string?)
    if e and valid(e) then
        claimed[e] = nil
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", e, true, true)
        local ok = call("OBJECT::DELETE_OBJECT", "buf->", hbuf(e))
        if not ok then
            call("ENTITY::DELETE_ENTITY", "buf->", hbuf(e))
        end
    elseif e then
        claimed[e] = nil
    end
end

-- Which side of a row the sign goes: the back, away from the lane. Rows stand back to back, or with their
-- back to a wall: a row of the same floor right behind one side marks that side as the back. A row in the same
-- line (beside it, not behind it) says nothing about the back: it once turned the sign of such rows round.
local back_side: { [string]: number } = {}
local function sign_side(b: Core.Bay): number
    local k = b.park .. ":" .. b.row
    local s = back_side[k]
    if s then
        return s
    end
    s = 1
    local park = Core.PARKS[b.park]
    local row = park.rows[b.row]
    local best = math.huge
    for r, o in park.rows do
        if r ~= b.row and o[8] == row[8] then
            local dx, dy = o[1] - row[1], o[2] - row[2]
            local u, v = dx * b.ax + dy * b.ay, -dx * b.ay + dy * b.ax
            local par = math.abs(math.sin(o[4] - row[4])) < 0.2
            if par and math.abs(u) < row[5] + o[5] and math.abs(v) > row[6] and math.abs(v) < row[6] + o[6] + 3
                and math.abs(v) < best then
                best = math.abs(v)
                s = if v > 0 then 1 else -1
            end
        end
    end
    back_side[k] = s
    return s
end

type Part = { model: string, x: number, y: number, z: number, h: number, ent: string? }
type Shown = {
    key: string, bay: Core.Bay, sx: number, sy: number, sz: number, sh: number,
    sign: string?, asked: number, tries: number,
    plate_for: string, parts: { Part }, find_until: number,
    spotted: boolean, spot_since: number,
    late: { Part }?, late_until: number, -- parts asked for but not found when they were dropped: removed when they come
}
local shown: { [string]: Shown } = {}

local function plate_wanted(o: Core.Owned): string
    if not o.plate_on or o.car == nil or (o.car :: Core.Car).plate == "" then
        return ""
    end
    local c = o.car :: Core.Car
    return c.plate .. "|" .. c.bg
end

local function drop_parts(s: Shown)
    for _, p in s.parts do
        if p.ent then
            delete_object(p.ent)
        elseif clock < s.find_until then
            -- asked for, not there yet: when the game makes it, it would stand there on its own
            s.late = s.late or {}
            table.insert(s.late :: { Part }, p)
            s.late_until = s.find_until + 10
        end
    end
    s.parts = {}
    s.find_until = 0
    s.plate_for = ""
end

local function drop_shown(s: Shown)
    drop_parts(s)
    delete_object(s.sign)
    s.sign = nil
    shown[s.key] = nil
end

local function make_shown(o: Core.Owned): Shown?
    local b = Core.bay(o.key)
    if b == nil then
        return nil
    end
    local side = sign_side(b)
    local px, py = -b.ay * side, b.ax * side
    local s: Shown = {
        key = o.key, bay = b, sx = b.x + px * (b.d - Core.SIGN_IN), sy = b.y + py * (b.d - Core.SIGN_IN), sz = b.z - SIGN_FOOT,
        sh = if side > 0 then b.h else b.h + math.pi,
        sign = nil, asked = 0, tries = 0, plate_for = "", parts = {}, find_until = 0,
        spotted = false, spot_since = 0, late = nil, late_until = 0,
    }
    shown[o.key] = s
    return s
end

local function build_plate(s: Shown, o: Core.Owned)
    drop_parts(s)
    local want = plate_wanted(o)
    s.plate_for = want
    if want == "" or s.sign == nil then
        return
    end
    local c = o.car :: Core.Car
    local info = Core.plate(c.bg)
    if info == nil then
        info = Core.plate(Core.DEFAULT_PLATE)
    end
    local function at(a: number, y: number, z: number): (number, number, number)
        local _, wx, wy, wz = call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", s.sign, a, y, z)
        return tonumber(wx) or s.sx, tonumber(wy) or s.sy, tonumber(wz) or s.sz
    end
    local hx, hy, hz = at(0, 0, OFF_Z - HOLDER_Z)
    table.insert(s.parts, { model = HOLDER, x = hx, y = hy, z = hz, h = s.sh + math.pi / 2 })
    local px, py, pz = at(0, OFF_Y, OFF_Z)
    table.insert(s.parts, { model = info.model, x = px, y = py, z = pz, h = s.sh - math.pi / 2 })
    local text = string.upper(c.plate)
    for i = 1, math.min(#text, 8) do
        local ch = string.sub(text, i, i)
        local m = Core.PLATES.glyphs[info.font .. ch .. info.colour]
        if m then
            local u = FONT_U0 + (i - 0.5) * (FONT_U1 - FONT_U0) / 8
            local lx, ly, lz = at((u - 0.5) * 2 * PW, OFF_Y, OFF_Z + (0.5 - FONT_V) * 2 * PH)
            table.insert(s.parts, { model = m, x = lx, y = ly, z = lz, h = s.sh - math.pi / 2 })
        end
    end
    for _, p in s.parts do
        call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", p.model, p.x, p.y, p.z, false)
    end
    s.find_until = clock + 15
end

local spot_sign: (Shown) -> boolean
do
    -- The floor under a point, from the game's own map collision (not cars, people or our objects); nil: none yet.
    local ZERO_HANDLE = string.rep("\0", 16)
    local function floor_at(x: number, y: number, z: number): number?
        local ok, h = call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32",
            x, y, z + 1.5, x, y, z - 1.0, 1, ZERO_HANDLE, 7)
        if not ok or type(h) ~= "number" or h == 0 then
            return nil
        end
        local hit, at, nrm, ent = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
        local ok2, st = call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", h, hit, at, nrm, ent, false)
        if not ok2 or st ~= 2 or buffer.readi32(hit, 0) == 0 then
            return nil
        end
        return buffer.readf32(at, 8)
    end

    -- The sign's place, clear of a wheel stop or kerb on the back line (once the game has the floor there).
    local spots: { [string]: { t: number, z: number? } } = {}
    function spot_sign(s: Shown): boolean
        local b = s.bay
        local side = sign_side(b)
        local px, py = -b.ay * side, b.ax * side
        local got = spots[s.key]
        if got == nil then
            local t, z = Core.sign_spot(b, function(d: number, lat: number): number?
                return floor_at(b.x + px * d + b.ax * lat, b.y + py * d + b.ay * lat, b.z)
            end)
            if t == nil then
                if s.spot_since == 0 then
                    s.spot_since = clock
                end
                if clock - s.spot_since < 6 then
                    return false
                end
                t = b.d - Core.SIGN_IN
                log(string.format("bay %s: no floor found for the sign: on the back line", s.key))
            elseif t > b.d - Core.SIGN_IN + 0.01 then
                log(string.format("bay %s: the back line is not clear: the sign stands %.2f m further back", s.key, t - (b.d - Core.SIGN_IN)))
            end
            got = { t = t :: number, z = z }
            spots[s.key] = got
        end
        s.sx, s.sy = b.x + px * got.t, b.y + py * got.t
        s.sz = (got.z or b.z) - SIGN_FOOT
        s.spotted = true
        return true
    end
end

-- One step for one sign: made, found, its plate made and its parts found.
local function shown_step(s: Shown)
    local o = owned[s.key]
    if o == nil then
        drop_shown(s)
        return
    end
    if s.sign == nil then
        if s.tries >= 3 then
            return
        end
        if s.asked == 0 then
            if s.spot_since == 0 and not s.spotted then
                -- first the parts of an old sign go (once, before the spot is measured)
                local gone = clear_ours(s.sx, s.sy, s.sz + 0.5, 1.5)
                if gone > 0 then
                    log(string.format("bay %s: %d parts of an old sign taken away", s.key, gone))
                end
            end
            if not s.spotted and not spot_sign(s) then
                return
            end
            local ok, r = call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", SIGN, s.sx, s.sy, s.sz, false)
            if not ok or r ~= 1 then
                s.tries += 1
                log_once("signmake", "the sign was not made (" .. tostring(r) .. ")")
                return
            end
            s.asked = clock
            return
        end
        for _, e in near(SIGN, s.sx, s.sy, s.sz, 1.5) do
            if not claimed[e] then
                claimed[e] = true
                s.sign = e
                put(e, s.sx, s.sy, s.sz, s.sh, true, true) -- the game lifts new objects onto the floor: put it back down
                break
            end
        end
        if s.sign == nil and clock - s.asked > 10 then
            s.asked, s.tries = 0, s.tries + 1
        end
        return
    end
    if not valid(s.sign) then
        s.sign, s.asked = nil, 0
        drop_parts(s)
        return
    end
    if s.late then
        -- parts of the last plate still to come: take them away as they come, then the new plate
        clear_ours(s.sx, s.sy, s.sz + 0.5, 1.5)
        if clock >= s.late_until then
            s.late = nil
        end
        return
    end
    local want = plate_wanted(o)
    if want ~= s.plate_for then
        build_plate(s, o)
        return
    end
    if clock < s.find_until then
        local missing = 0
        for _, p in s.parts do
            if not p.ent then
                local best, bd = nil :: string?, 1e9
                for _, e in near(p.model, p.x, p.y, p.z, 2.5) do
                    if not claimed[e] then
                        local ex, ey, ez = coords(e)
                        if ex then
                            local d = (ex - p.x) ^ 2 + ((ey :: number) - p.y) ^ 2 + ((ez :: number) - p.z) ^ 2
                            if d < bd then
                                best, bd = e, d
                            end
                        end
                    end
                end
                if best then
                    claimed[best] = true
                    p.ent = best
                    put(best, p.x, p.y, p.z, p.h, true, false)
                else
                    missing += 1
                end
            end
        end
        if missing == 0 then
            s.find_until = 0
        end
    end
end

-- ------------------------------------------------------------------ cars

-- A car's model as "0x" and 16 hex digits.
local function car_model(veh: string): string
    local okm, raw = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
    local digits = if okm and type(raw) == "string" then string.match(raw, "^0[xX](%x+)$") else nil
    if digits == nil or #digits > 16 then
        return ""
    end
    return "0x" .. string.rep("0", 16 - #digits) .. string.upper(digits)
end
-- The game's name of a model in its language ("" when it has none); kept per language.
local model_names: { [string]: string } = {}
local model_names_lang = ""
local function model_name(model: string): string
    if model_names_lang ~= Core.language then
        model_names_lang = Core.language
        table.clear(model_names)
    end
    local n = model_names[model]
    if n then
        return n
    end
    n = ""
    local ok, label = call("VEHICLE::GET_DISPLAY_NAME_FROM_VEHICLE_MODEL", "u64->u32", model)
    if ok and type(label) == "number" and label ~= 0 then
        local out = buffer.create(256)
        local ok2, len = call("VISE::_GET_TEXT_LABEL", "u32,buf,i32->i32", label, out, 256)
        if ok2 and type(len) == "number" and len > 0 then
            n = buffer.readstring(out, 0, math.min(len, 40))
        end
    end
    model_names[model] = n
    return n
end

-- ------------------------------------------------------------------ holding bays (no cars of the game)

local function generators(b: Core.Bay, on: boolean)
    local r = math.max(b.w, b.d) * 0.8
    call("VEHICLE::SET_ALL_VEHICLE_GENERATORS_ACTIVE_IN_AREA", "v3,v3,b,b->",
        b.x - r, b.y - r, b.z - 1.5, b.x + r, b.y + r, b.z + 3, on, false)
end

local held_parks: { [number]: { [string]: boolean } } = {} -- car park -> bays held now

local function hold_park(p: number)
    local now: { [string]: boolean } = {}
    for k in offers(p) do
        now[k] = true
    end
    for k in owned do
        local b = Core.bay(k)
        if b and b.park == p then
            now[k] = true
        end
    end
    local was = held_parks[p] or {}
    for k in now do
        if not was[k] then
            generators(Core.bay(k) :: Core.Bay, false)
        end
    end
    for k in was do
        if not now[k] then
            local b = Core.bay(k)
            if b then
                generators(b, true)
            end
        end
    end
    held_parks[p] = now
end

local function release_park(p: number)
    for k in held_parks[p] or {} do
        local b = Core.bay(k)
        if b then
            generators(b, true)
        end
    end
    held_parks[p] = nil
end

-- Cars the game parked in a held bay go (its parked cars, population type 6); yours stay: the one you drove
-- last, any with a map blip, and the cars the game puts out of your garage (mission cars).
-- The car standing in this bay, or nil.
car_at = function(b: Core.Bay): string?
    local found: string? = nil
    local ok, set = call("ITEMSETS::CREATE_ITEMSET", "b->i32", true)
    if ok and type(set) == "number" and set > 0 then
        call("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,i32,i32->i32", b.x, b.y, b.z, math.max(b.w, b.d), set, 2)
        local _, n = call("ITEMSETS::GET_ITEMSET_SIZE", "i32->i32", set)
        for i = 0, math.min(tonumber(n) or 0, 8) - 1 do
            local _, item = call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", i, set)
            local _, veh = call("MISC::_GET_VEHICLE_FROM_INDEXED_ITEM", "i32->h", item)
            if valid(veh) then
                local x, y = coords(veh)
                local inb = if x then Core.bay_at(x, y :: number, b.z) else nil
                if found == nil and inb ~= nil and inb.key == b.key then
                    found = veh
                end
            end
        end
        call("ITEMSETS::DESTROY_ITEMSET", "i32->", set)
    end
    return found
end
car_in_bay = function(b: Core.Bay): boolean
    return car_at(b) ~= nil
end

local function sweep_park(p: number, me: string?)
    local _, last = call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
    for k in held_parks[p] or {} do
        local b = Core.bay(k) :: Core.Bay
        local ok, set = call("ITEMSETS::CREATE_ITEMSET", "b->i32", true)
        if ok and type(set) == "number" and set > 0 then
            call("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,i32,i32->i32", b.x, b.y, b.z, math.max(b.w, b.d), set, 2)
            local _, n = call("ITEMSETS::GET_ITEMSET_SIZE", "i32->i32", set)
            for i = 0, math.min(tonumber(n) or 0, 8) - 1 do
                local _, item = call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", i, set)
                local _, veh = call("MISC::_GET_VEHICLE_FROM_INDEXED_ITEM", "i32->h", item)
                if valid(veh) and veh ~= me and veh ~= last then
                    local x, y = coords(veh)
                    local inb = if x then Core.bay_at(x, y :: number, b.z) else nil
                    if inb and inb.key == k then
                        local _, pop = call("ENTITY::GET_ENTITY_POPULATION_TYPE", "h->i32", veh)
                        local _, blip = call("MAP::GET_BLIP_FROM_ENTITY", "h->i32", veh)
                        local _, mission = call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", veh)
                        -- the game's own parked cars are type 6; the cars it puts out of your garage are
                        -- mission cars (type 8), like the one you drive
                        local keep = pop == 7 or pop == 8 or mission == true or (type(blip) == "number" and blip ~= 0)
                        if not keep then
                            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", veh, true, true)
                            call("VEHICLE::DELETE_VEHICLE", "buf->", hbuf(veh))
                        end
                    end
                end
            end
            call("ITEMSETS::DESTROY_ITEMSET", "i32->", set)
        end
    end
end

world_reset = function()
    for _, s in shown do
        drop_shown(s)
    end
    for p in held_parks do
        release_park(p)
    end
end

-- ------------------------------------------------------------------ the car in a bay of yours

local garage_park: number? = nil -- the car park whose game garage you are at (set in garage_step)
local garage_since = 0.0

-- The plugin vise-plate reads a car's plate. One question at a time; an answer for another car (another
-- script asked) is not ours: vise-plate 0.2.1 names the car it read, older ones do not.
local copy_req: any = nil -- { h = handle, veh = handle hex, k = bay key or nil, model = string, at = clock }
local bay_read: { [string]: string } = {} -- bay key -> the car (handle hex) whose plate it has
-- bay key -> not before then: a car the game just put out has no plate yet; "#" .. car (handle hex) -> how often
-- its plate could not be read
local retry_at: { [string]: number } = {}
local booked: { [string]: string } = {} -- bay key -> the car id the game's garage books had at the last look ("" = empty)
local remember_car: (string, Core.Car) -> () = function(_, _) end -- set with the books below

do
    local ev = events()
    if ev then
        pcall(ev.on, "vise-plate:copied", function(p: any)
            local r = copy_req
            if r == nil or type(p) ~= "table" then
                return
            end
            if type(p.veh) == "string" and p.veh ~= "" and string.lower(p.veh) ~= r.veh then
                return -- another script's car
            end
            copy_req = nil
            local text, bg = "", Core.DEFAULT_PLATE
            if p.ok == true then
                text = tostring(p.text or "")
                local keys = string.split(tostring(p.keys or ""), ",")
                if keys[2] and keys[2] ~= "" then
                    bg = keys[2]
                end
            else
                -- A car the game just put out has no plate yet; some (bikes) have none at all, or it was taken off:
                -- after 4 tries the car is the bay's car without a plate.
                local n = (retry_at["#" .. r.veh] or 0) + 1
                retry_at["#" .. r.veh] = n
                if p.why ~= "car_plate" or n < 4 then
                    log("the car's plate was not read: " .. tostring(p.why) .. " (again in 3 s)")
                    if r.k then
                        retry_at[r.k] = clock + 3
                    end
                    return
                end
                log("the car has no plate")
            end
            local _, key = Core.plate(bg)
            key = key or Core.DEFAULT_PLATE
            if r.k then
                local o = owned[r.k]
                if o == nil then
                    return
                end
                o.car = { model = r.model, plate = text, bg = key }
                bay_read[r.k] = r.veh
                dirty = true
                local id = booked[r.k]
                if id and id ~= "" and text ~= "" then
                    remember_car(id, o.car :: Core.Car)
                end
                log(string.format("bay %s: car %s, plate '%s' (%s)", r.k, r.model, text, key))
            end
        end)
    end
end

local function ask_plate(k: string?, veh: string, model: string): boolean
    if k and clock < (retry_at[k] or 0) then
        return false
    end
    local hx = handle_hex(veh)
    copy_req = { h = veh, veh = hx, k = k, model = model, at = clock }
    if not emit("vise-plate:copy", { veh = hx }) then
        copy_req = nil
        return false
    end
    return true
end

local function copy_busy(): boolean
    if copy_req and clock - copy_req.at > 3 then
        copy_req = nil -- no answer: ask again later
    end
    return copy_req ~= nil
end

-- ------------------------------------------------------------------ the game's garage books

-- Which car belongs in which bay, as the game keeps it (the garage pin on the map says the same). Each garage of
-- vise-parq-garage is an item in the player's inventory (0x5D0F1000 + n); the item made right after it (its id
-- + 2: the game makes the garage's items in one go) holds the car slots "slotid_vehicle_0".."_19", and a car of
-- yours lies in one of them: its own id, the same while it stays yours. A car stays in its slot while you drive
-- it; it moves to another garage's slot when the game parks it there (you take another car from the delivery app,
-- you park it in another garage). The game keeps no plate there: Parq learns a car's plate when it stands in one
-- of your bays, and keeps it by that id (vise.storage "cars"), so a bay knows its car from anywhere.
local books_step: (string) -> () = function(_) end
do
local GARAGE_ITEM = 0x5D0F1000
local SLOT_NAMES: { number } = {}
for i = 0, 19 do
    SLOT_NAMES[i] = Core.joaat("slotid_vehicle_" .. i)
end
local ZERO_GUID = buffer.create(16)

-- story save's seed .. "/" .. car id -> its plate. The game gives cars of another story save the same ids, so a
-- car is known per save: else a car of one save showed up with the model and plate of another.
local known_cars: { [string]: Core.Car } = {}
local function kc(id: string): string
    return tostring(math.floor(sv.seed)) .. "/" .. id
end
do
    local ok, t = pcall(vise.storage.get, "cars")
    if ok and type(t) == "table" then
        for id, v in t do
            if type(id) == "string" and type(v) == "table" and type(v.model) == "string" and type(v.plate) == "string" and type(v.bg) == "string" then
                known_cars[id] = { model = v.model, plate = v.plate, bg = v.bg }
            end
        end
    end
end
remember_car = function(id: string, c: Core.Car)
    local k = known_cars[kc(id)]
    if k and k.model == c.model and k.plate == c.plate and k.bg == c.bg then
        return
    end
    known_cars[kc(id)] = { model = c.model, plate = c.plate, bg = c.bg }
    pcall(vise.storage.set, "cars", known_cars)
end

local function guid_hex(b: buffer, o: number): string
    local t = table.create(16)
    for i = 0, 15 do
        t[i + 1] = string.format("%02x", buffer.readu8(b, o + i))
    end
    return table.concat(t)
end

local holders: { [number]: buffer } = {} -- garage -> its slot holder's id (looked up once)
local book_inv: number? = nil
-- The id of the car in garage g's slot s: a hex string, "" when the slot is empty, nil when the books cannot be
-- read (no such garage item, no holder).
local function booked_car(g: number, s: number): string?
    local inv = book_inv
    if inv == nil or SLOT_NAMES[s] == nil then
        return nil
    end
    local h = holders[g]
    if h == nil then
        local gg = buffer.create(16)
        local ok, found = call("INVENTORY::INVENTORY_GET_GUID_FROM_ITEMID", "i32,buf,u32,u32,buf->b", inv, ZERO_GUID, GARAGE_ITEM + g, 0, gg)
        if not ok or found ~= true then
            return nil
        end
        local c = buffer.create(16)
        buffer.copy(c, 0, gg, 0, 16)
        buffer.writeu32(c, 12, (buffer.readu32(gg, 12) + 2) % 4294967296)
        local okq, q = call("INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_WITH_GUID", "i32,buf,b->i64", inv, c, true)
        if not okq or q ~= 1 then
            return nil
        end
        holders[g] = c
        h = c
    end
    local ok, n = call("INVENTORY::INVENTORY_GET_CHILDREN_IN_SLOT_COUNT", "i32,buf,u32->i32", inv, h, SLOT_NAMES[s])
    if not ok or type(n) ~= "number" then
        return nil
    end
    if n <= 0 then
        return ""
    end
    local d = buffer.create(128)
    local okc, got = call("INVENTORY::_INVENTORY_GET_CHILDREN_IN_SLOT_ITEM", "i32,buf,u32,i32,buf->b", inv, h, SLOT_NAMES[s], 0, d)
    if not okc or got ~= true then
        return nil
    end
    -- the child: +0 its id, +0x14 the id of what it lies in (must be this holder)
    for i = 0, 15 do
        if buffer.readu8(d, 0x14 + i) ~= buffer.readu8(h, i) then
            holders[g] = nil -- not that holder after all: look again next time
            return nil
        end
    end
    return guid_hex(d, 0)
end

local said_slots = "" -- the slots below as last said
books_step = function(ped: string)
    local ok, inv = call("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", "h->i32", ped)
    if not ok or type(inv) ~= "number" or inv == 0 or inv == -1 then
        return
    end
    if inv ~= book_inv then
        book_inv = inv
        table.clear(holders)
    end
    -- For bug reports: every car slot of the garages your bays use, as the game's books have it, said when it
    -- changes.
    do
        local used: { [number]: { [number]: string } } = {}
        for _, o in sv.bays do
            if o.g >= 0 then
                used[o.g] = used[o.g] or {}
                used[o.g][o.s] = o.key
            end
        end
        local all = true
        local lines = {}
        for g, bays in used do
            local parts = {}
            for sl = 0, Core.GARAGE_BAYS - 1 do
                local id = booked_car(g, sl)
                if id == nil then
                    all = false
                    break
                end
                if id ~= "" or bays[sl] then
                    local k = if id ~= "" then known_cars[kc(id)] else nil
                    table.insert(parts, string.format("slot %d%s: %s", sl, if bays[sl] then " (bay " .. bays[sl] .. ")" else " (no bay)",
                        if id == "" then "empty" else id .. (if k then " '" .. k.plate .. "'" else "")))
                end
            end
            table.insert(lines, string.format("garage %d in the game's books: %s", g, table.concat(parts, ", ")))
        end
        local text = table.concat(lines, "\n")
        if all and text ~= said_slots then
            said_slots = text
            for _, l in lines do
                log(l)
            end
        end
    end
    for _, o in sv.bays do
        if o.g >= 0 then
            local id = booked_car(o.g, o.s)
            if id == nil then
                booked[o.key] = nil
            else
                local was = booked[o.key]
                booked[o.key] = id
                if id == "" then
                    -- A car you see standing in the bay keeps its plate on the sign even when the game's books do not
                    -- have it (yet): otherwise seeing it and the books took turns putting the plate on and off.
                    if o.car and bay_read[o.key] == nil then
                        log(string.format("bay %s: no car of yours belongs here now: the plate comes off", o.key))
                        o.car = nil
                        dirty = true
                    end
                elseif known_cars[kc(id)] then
                    local k = known_cars[kc(id)]
                    local c = o.car
                    if c == nil or c.model ~= k.model or c.plate ~= k.plate or c.bg ~= k.bg then
                        log(string.format("bay %s: its car is '%s'", o.key, k.plate))
                        o.car = { model = k.model, plate = k.plate, bg = k.bg }
                        dirty = true
                    end
                elseif was == nil and o.car then
                    -- first look since Parq knows the books: the car it showed is the one there
                    remember_car(id, o.car :: Core.Car)
                elseif o.car then
                    log(string.format("bay %s: another car belongs here now: its plate when it is seen", o.key))
                    o.car = nil
                    dirty = true
                end
            end
        end
    end
end

end

-- The cars in your bays of the car park you are in (the game puts your garage's cars there): their plates
-- go on the signs, and the books learn them. Without the books: a bay that stays empty a while after you came
-- has no car any more.
local function bays_step(park: number?, px: number, py: number, pz: number)
    if park == nil or copy_busy() then
        return
    end
    for _, o in sv.bays do
        local b = Core.bay(o.key)
        if b and b.park == park then
            local veh = car_at(b)
            if veh then
                local model = car_model(veh)
                if model ~= "" and (o.car == nil or (o.car :: Core.Car).model ~= model or bay_read[o.key] ~= handle_hex(veh)) then
                    if ask_plate(o.key, veh, model) then
                        return
                    end
                end
            else
                bay_read[o.key] = nil -- the car seen there has gone: the books may take the plate off again
            end
            if not veh and booked[o.key] == nil and o.car and garage_park == park and clock - garage_since > 12
                and (b.x - px) ^ 2 + (b.y - py) ^ 2 + (b.z - pz) ^ 2 < 50 * 50 then
                log(string.format("bay %s: no car in it: the plate comes off", o.key))
                o.car = nil
                bay_read[o.key] = nil
                dirty = true
            end
        end
    end
end

local assign_timer = 0.0

-- Got out: the car you came in, standing in a bay of yours, is that bay's car.
-- Got in: a car of your garage the game put into a bay of yours could stay fixed in place (seen once: engine on,
-- wheels still); the car you sit in, in a bay of yours, is let go once.
local freed: string? = nil
local function cars_step(ped: string)
    local _, inveh = call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
    if valid(inveh) then
        local hx = handle_hex(inveh)
        if freed ~= hx then
            freed = hx
            local x, y, z = coords(inveh)
            local b = if x then Core.bay_at(x, y :: number, z :: number) else nil
            if b and owned[b.key] then
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", inveh, false)
                call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", inveh, false)
                log(string.format("bay %s: you sit in its car: let go", b.key))
            end
        end
        return
    end
    freed = nil
    if copy_busy() then
        return
    end
    local _, last = call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
    if valid(last) then
        local x, y, z = coords(last)
        local b = if x then Core.bay_at(x, y :: number, z :: number) else nil
        local o = if b then owned[b.key] else nil
        if b and o then
            local model = car_model(last)
            local c = o.car
            if model ~= "" and (c == nil or c.model ~= model or bay_read[b.key] ~= handle_hex(last)) then
                ask_plate(b.key, last, model)
            end
        end
    end
end

-- ------------------------------------------------------------------ the world, twice a second

-- ------------------------------------------------------------------ the game garages (vise-parq-garage)

-- The heading a car stands at in a bay: nose to the lane, its back to the sign.
local function car_heading(b: Core.Bay): number
    local side = sign_side(b)
    local nx, ny = b.ay * side, -b.ax * side
    return math.atan2(-nx, ny)
end

-- Where the game puts a car of your garage in a bay: off the bay's middle towards the lane, clear of the sign.
local function car_spot(b: Core.Bay): (number, number)
    local side = sign_side(b)
    local k = Core.car_shift(b)
    return b.x + b.ay * side * k, b.y - b.ax * side * k
end

local garage_sent, garage_sent_at = "", -100.0
local garage_in: number? = nil
local held_sent, held_key, held_at = "", "", -100.0
local function garage_step(np: number?, nd: number, x: number, y: number)
    if np and nd < 70 then
        if garage_park ~= np then
            garage_since = clock
        end
        garage_park = np
    elseif garage_park then
        local gp = Core.PARKS[garage_park]
        if gp == nil or Core.dist2d(x, y, gp.x, gp.y) > 100 then
            garage_park = nil
        end
    end
    local park = garage_park
    local lay = Core.garage_layout(sv, car_heading, car_spot)
    local hk = lay .. "/" .. tostring(sv.seed) .. "/" .. tostring(today.day) -- (the offers change with the game's day)
    if hk ~= held_key then
        held_key = hk
        local pts = {}
        for pk = 1, #Core.PARKS do
            for k in offers(pk) do
                local b = Core.bay(k)
                if b then
                    table.insert(pts, string.format("%.1f,%.1f,%.1f", b.x, b.y, b.z))
                end
            end
        end
        for _, o in sv.bays do
            local b = Core.bay(o.key)
            if b then
                table.insert(pts, string.format("%.1f,%.1f,%.1f", b.x, b.y, b.z))
            end
        end
        held_sent = table.concat(pts, ";")
        held_at = -100
    end
    if clock - held_at > 30 and emit("vise-parq:held", { s = held_sent }) then
        held_at = clock
    end
    if lay ~= garage_sent or clock - garage_sent_at > 10 then
        if emit("vise-parq:garages", { s = lay }) then
            garage_sent, garage_sent_at = lay, clock
        end
    end
    -- the game puts a garage's cars out when it hears that you came: Parq says so for its car parks
    local g = if park then Core.garage_of(sv, park) else nil
    if g ~= garage_in then
        if garage_in then
            emit("vise-parq:leave", { g = garage_in })
        end
        if g then
            emit("vise-parq:enter", { g = g })
        end
        garage_in = g
    end
    -- for the garage plugin: at your bays there (within 12 m), and whether in a car
    local at = -1
    local ped0 = player_ped()
    local sat = nil
    if ped0 then
        local _, v = call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped0, false)
        sat = v
    end
    if g and park then
        local ped = ped0
        local _, _, pz = if ped then coords(ped) else nil, nil, nil
        for _, o in sv.bays do
            local b = Core.bay(o.key)
            if b and b.park == park and Core.dist2d(x, y, b.x, b.y) < 12 and (pz == nil or math.abs(pz - b.z) < 3) then
                at = g
                break
            end
        end
    end
    local car = at >= 0 and valid(sat)
    if at ~= foreign.spots or car ~= foreign.car then
        if foreign.spots >= 0 and at ~= foreign.spots then
            emit("vise-parq:spots", { g = foreign.spots, on = false, car = false })
        end
        if at >= 0 then
            emit("vise-parq:spots", { g = at, on = true, car = car })
        end
        foreign.spots, foreign.car = at, car
    end
    -- said again now and then: a garage plugin loaded anew (a reload while the game runs) knows none of it
    if clock - foreign.said_at > 5 then
        foreign.said_at = clock
        if garage_in then
            emit("vise-parq:enter", { g = garage_in })
        end
        if foreign.spots >= 0 then
            emit("vise-parq:spots", { g = foreign.spots, on = true, car = foreign.car })
        end
    end
end

do
    local ev = events()
    if ev then
        pcall(ev.on, "vise-parq:garage", function(p: any)
            if type(p) ~= "table" then
                return
            end
            log("the game's garages: listed " .. tostring(p.ready) .. ", owned " .. tostring(p.owned))
            -- another mod's garages: their car slots are not for sale here
            local text = if type(p.taken) == "string" then p.taken else ""
            if text ~= foreign.text then
                local list: { { number } } = {}
                for x, y, z in string.gmatch(text, "([%-%d%.]+),([%-%d%.]+),([%-%d%.]+);") do
                    table.insert(list, { tonumber(x) :: number, tonumber(y) :: number, tonumber(z) :: number })
                end
                foreign.text, foreign.slots, foreign.grid = text, list, {}
                for _, f in list do
                    local c = f[1] // 3 * 100000 + f[2] // 3
                    foreign.grid[c] = foreign.grid[c] or {}
                    table.insert(foreign.grid[c], f)
                end
                refresh()
                log("car slots of other mods' garages: " .. #list)
            end
            local old = if type(p.old) == "string" then p.old else ""
            if old ~= foreign.old then
                foreign.old = old
                if old ~= "" then
                    log("old Parq files beside the package, delete them: " .. old)
                end
            end
        end)
    end
end

-- Why a bay of yours cannot be sold now, or nil. The game keeps a car of your garage in its slot while you are
-- away and puts it out when you come: so only there, a little after you came, and only with no car in it.
sell_block = function(b: Core.Bay): string?
    local o = owned[b.key]
    if o and o.g >= 0 and (garage_park ~= b.park or clock - garage_since < 8) then
        return "sell_there"
    end
    if car_in_bay(b) then
        return "sell_car"
    end
    return nil
end

local in_bay: string? = nil -- the bay for sale you stand (or sit) in
local in_bay_since = 0.0
local in_park: number? = nil
local world_timer, sweep_timer = 0.0, 0.0
local sign_turn = 0

local function world_step(ped: string)
    local px, py, pz = coords(ped)
    if px == nil then
        return
    end
    local x, y, z = px :: number, py :: number, pz :: number
    -- car parks near: their bays held
    local nearp: { [number]: boolean } = {}
    for p, park in Core.PARKS do
        if Core.dist2d(x, y, park.x, park.y) < SETTINGS.near then
            nearp[p] = true
        end
    end
    for p in nearp do
        hold_park(p)
    end
    for p in held_parks do
        if not nearp[p] and Core.dist2d(x, y, Core.PARKS[p].x, Core.PARKS[p].y) > SETTINGS.near + 50 then
            release_park(p)
        end
    end
    sweep_timer -= 0.5
    if sweep_timer <= 0 then
        sweep_timer = 2
        local _, veh = call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
        for p in held_parks do
            if Core.dist2d(x, y, Core.PARKS[p].x, Core.PARKS[p].y) < 160 then
                sweep_park(p, if valid(veh) then veh else nil)
            end
        end
    end
    -- signs of your bays near you (the nearest first)
    local want: { { o: Core.Owned, d: number } } = {}
    for k, o in owned do
        local b = Core.bay(k)
        if b then
            local d = math.sqrt((b.x - x) ^ 2 + (b.y - y) ^ 2 + ((b.z - z) * 2) ^ 2)
            if d < SETTINGS.sign_near then
                table.insert(want, { o = o, d = d })
            end
        end
    end
    table.sort(want, function(a, b)
        return a.d < b.d
    end)
    local keep: { [string]: boolean } = {}
    for i = 1, math.min(#want, SETTINGS.max_signs) do
        local k = want[i].o.key
        keep[k] = true
        if shown[k] == nil then
            make_shown(want[i].o)
        end
    end
    for k, s in shown do
        if not keep[k] then
            drop_shown(s)
        end
    end
    -- the game's day: changing and special offers follow it; a special offer that starts or has its last day while
    -- you play gets a message from Parq (first day, one in the middle, last day)
    local okd, dd = call("CLOCK::GET_CLOCK_DAY_OF_MONTH", "->i32")
    local okm, mm = call("CLOCK::GET_CLOCK_MONTH", "->i32")
    local oky, yy = call("CLOCK::GET_CLOCK_YEAR", "->i32")
    if okd and okm and oky and type(dd) == "number" and type(mm) == "number" and type(yy) == "number" and yy > 2000 then
        local day = Core.day_number(yy, mm, dd)
        if day ~= today.day then
            local before = today.day
            today.day = day
            table.clear(offers_cache)
            for id, e in Core.specials(sv.seed, day) do
                local what = Core.special_message(e, day)
                if what and before ~= nil then
                    log(string.format("special offer %s (%s, day %d to %d): a message from Parq", id, what, e.start, e.last))
                end
            end
            if before == nil then
                local n = 0
                for _ in Core.specials(sv.seed, day) do
                    n += 1
                end
                log(string.format("game day %d (%d-%02d-%02d): %d special offer(s) on", day, yy, mm + 1, dd, n))
            end
        end
    end
    today.messages()
    -- where you are: a bay for sale, a car park
    local b = Core.bay_at(x, y, z, 0.3)
    local k = if b and offers(b.park)[b.key] then b.key else nil
    if k ~= in_bay then
        in_bay, in_bay_since = k, clock
        if objective_on.bay then
            objective_on.clear()
        end
        if k and not app_open then
            local bb = b :: Core.Bay
            local kind = offers(bb.park)[bb.key]
            local label = if kind == "always" then Core.cap(Core.tr("for_sale")) else Core.tr("kind_" .. kind)
            objective(Core.tr("spot", bb.no) .. "  ·  " .. label .. "  " .. Core.format_price(Core.price(bb, buyable(bb.park))) .. "  ·  " .. Core.tr("app"), true)
        end
    elseif objective_on.id ~= 0 and clock > objective_on.until_t then
        objective_on.clear()
    end
    local np, nd = Core.nearest_park(x, y)
    in_park = if np and nd < 70 then np else nil
    garage_step(np, nd, x, y)
    assign_timer -= 0.5
    if assign_timer <= 0 then
        assign_timer = 1
        books_step(ped)
        bays_step(in_park, x, y, z)
        cars_step(ped)
    end
end

-- ------------------------------------------------------------------ route

local route_to: string? = nil
-- The route is the game's own waypoint (the blue pin you set on the map), not a route of a script (the pink one):
-- the game's taxis and everything else that follows your waypoint then go where you are going.
local function waypoint_at(b: Core.Bay): boolean
    local _, on = call("MAP::IS_WAYPOINT_ACTIVE", "->b")
    if on ~= true then
        return false
    end
    local ok, x, y = call("MAP::_GET_WAYPOINT_COORDS", "->v3")
    return ok and type(x) == "number" and Core.dist2d(x, y :: number, b.x, b.y) < 2
end
local function route(b: Core.Bay): boolean
    -- As the map does it (tried in the game): the old waypoint and its route out of slot 0, the new waypoint, then
    -- the player's route to it, so the GPS draws the line in the waypoint's own colour.
    call("PATH::_STOP_ROUTE_IN_GPS_SLOT", "i32->", 0)
    call("MAP::SET_WAYPOINT_OFF", "->")
    call("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32->", b.x, b.y)
    call("MAP::_PLAYER_ADD_ROUTE_TO_COORD", "f32,f32,f32->b", b.x, b.y, b.z)
    if waypoint_at(b) then
        route_to = b.key
        return true
    end
    log("no route: the game set no waypoint")
    return false
end
local function route_stop()
    if route_to then
        local b = Core.bay(route_to)
        route_to = nil
        if b and waypoint_at(b) then -- only ours: a waypoint you set since stays
            call("MAP::SET_WAYPOINT_OFF", "->")
        end
    end
end
local function route_step(ped: string)
    if route_to == nil then
        return
    end
    local b = Core.bay(route_to)
    local x, y = coords(ped)
    if b == nil or (x and Core.dist2d(x, y :: number, b.x, b.y) < SETTINGS.route_done) then
        route_stop()
    end
end

-- ------------------------------------------------------------------ messages
-- Parq's text messages, in the phone's Messages app through vise-parq-sms: the plugin shows what this sends (VISE
-- text keys) and says when its chat was opened. The messages follow from the special offers (Core.sms_list); the
-- save keeps only how far they were read and where Parq's conversation sits. Each message carries the game's map pin
-- of its car park while the offer is on (a blip of ours, which the pin points to: you select it in the chat as any
-- pin of the game's messages), and the game's "Map Pin Expired" after.

do
    local SMS_NAME = vise.joaat("parq_sms_contact_name")
    local sms_keys: { [string]: number } = {}
    local sms_sent_at = -100.0
    local sms_day: number? = nil -- the day sent last: a new day is sent at once
    local sms_named = false
    local sms_pins: { [string]: Blip } = {} -- special offer id -> the blip its map pin points to

    -- the pin's blip: at a bay of the offer that is still for sale
    local function sms_pin(id: string, e: any): number
        local have = sms_pins[id]
        if have and blip_there(have) then
            return have.id
        end
        sms_pins[id] = nil -- none yet, or gone with a story load: a new one
        local at: Core.Bay? = nil
        for _, k in e.group.keys do
            local b = Core.bay(k)
            if b and not owned[k] then
                at = b
                break
            end
        end
        at = at or Core.bay(e.group.keys[1])
        if at == nil then
            return 0
        end
        local ok, h = call("MAP::BLIP_ADD_FOR_COORDS", "u32,v3->i32", today.pin_style(), at.x, at.y, at.z + 0.1)
        if ok and type(h) == "number" and h ~= 0 then
            sms_pins[id] = { id = h, x = at.x, y = at.y, z = at.z + 0.1 }
            return h
        end
        log_once("smspin", "the map pin's blip was not made (" .. tostring(h) .. ")")
        return 0
    end

    -- pins of offers that are over go (their messages show "Map Pin Expired")
    local function sms_pins_drop(on: { [string]: any })
        for id, pin in sms_pins do
            if not on[id] and not blip_there(pin) then
                sms_pins[id] = nil
            elseif not on[id] then
                local b = buffer.create(4)
                buffer.writei32(b, 0, pin.id)
                local ok = call("MAP::REMOVE_BLIP", "buf->", b)
                if ok and buffer.readi32(b, 0) == 0 then
                    sms_pins[id] = nil
                end
            end
        end
    end

    local function sms_key(text: string): number
        local k = sms_keys[text]
        if k == nil then
            local ok, v = pcall((vise.gameui :: any).text_key, text)
            k = if ok and type(v) == "number" then v else 0
            sms_keys[text] = k
        end
        return k :: number
    end

    local function sms_text(m: any): string
        if m.what == "start" then
            return Core.tr("sms_start", park_name(m.park), if m.free == 1 then Core.tr("spots_one") else Core.tr("spots", m.free))
        end
        return Core.tr("sms_" .. m.what, park_name(m.park))
    end

    today.messages = function()
        if slot == nil or today.day == nil or (clock - sms_sent_at < 2 and today.day == sms_day) then
            return
        end
        sms_sent_at, sms_day = clock, today.day
        if not sms_named then
            local ok, set = pcall((vise.gameui :: any).text_set, SMS_NAME, "Parq")
            sms_named = ok and set == true
        end
        local list = Core.sms_list(sv.seed, today.day :: number, owned)
        local p: { [string]: any } = { name = SMS_NAME, n = #list, stamp = 0, preview = 0, unread = false,
            anchor = sv.sms.anchor, anchor_stamp = sv.sms.astamp, load = gen or 0 }
        local on = Core.specials(sv.seed, today.day :: number)
        sms_pins_drop(on)
        for i, m in list do
            p["m" .. i] = sms_key(sms_text(m))
            local e = on[m.id]
            if e then
                p["p" .. i] = sms_pin(m.id, e)
                p["l" .. i] = sms_key(park_name(m.park))
            else
                p["x" .. i] = 1
            end
        end
        if list[1] then
            p.stamp, p.preview, p.unread = list[1].stamp, p.m1, list[1].stamp > sv.sms.read
        end
        emit("vise-parq:sms", p)
    end

    -- Opened: the messages are read. The way there is the pin in the message, as in the game's own.
    local function sms_opened()
        local day = today.day
        if day == nil or not foreign.ready then
            return
        end
        local list = Core.sms_list(sv.seed, day, owned)
        if list[1] and list[1].stamp > sv.sms.read then
            sv.sms.read = list[1].stamp
            dirty = true
        end
        sms_sent_at = -100
    end

    local ev = events()
    if ev then
        pcall(ev.on, "vise-parq:sms-state", function(p: any)
            if type(p) ~= "table" then
                return
            end
            local a, st = tonumber(p.anchor), tonumber(p.stamp)
            if a and st and (sv.sms.anchor ~= a or sv.sms.astamp ~= st) then
                sv.sms.anchor, sv.sms.astamp = a, st
                dirty = true
            end
            if p.opened == true then
                sms_opened()
            end
        end)
    end
end

-- ------------------------------------------------------------------ the app: pages

-- special: a special offer on now (a yellow frame, at the top)
type Row = { kind: string, key: string?, park: number?, text: string?, detail: string?, danger: boolean?, badge: string?,
    special: boolean? }
local app = {
    view = "mine", -- mine, near, park, bay, sell
    tab = "mine",
    sel = 1,
    scroll = 0,
    park = 0, -- the car park on "park"
    floor = 1, -- its floor shown
    bay = "", -- the bay on "park" (chosen) and "bay"
    release = false,
    splash_until = 0.0, -- the start screen shows until then
    splash_line = "",
    opened_at = 0.0,
    trans_at = -10.0, -- a page came in then, from the right (1) or the left (-1)
    trans_dir = 1,
    stamp_at = -10.0, -- the stamp landed then
    hl_y = -1.0, -- the highlight's place, gliding to the chosen row
    hl_view = "",
    sub_at = -10.0, -- what is under a page's fixed head changed then (another tab, another level), from that side
    sub_dir = 1,
    tab_x = -1.0, -- the tab line's place, gliding
    frame_dt = 0.0, -- the last frame's time, for the gliding parts
    bal = -1.0, -- the money as shown, counting to the account
}
local rows: { Row } = {}
local summary: { [number]: { free: number, mine: number, from: number, special: boolean } } = {}
local summary_at, summary_n = -1e9, -1

local function park_offer_list(p: number): { Core.Bay }
    local list = {}
    local o = offers(p)
    for _, b in Core.bays(p) do
        if o[b.key] then
            table.insert(list, b)
        end
    end
    return list
end

local function build_rows()
    rows = {}
    local ped = player_ped()
    local x, y = 0, 0
    if ped then
        local px, py = coords(ped)
        x, y = px or 0, py or 0
    end
    if app.view == "mine" then
        if foreign.restore then
            table.insert(rows, { kind = "head", text = Core.tr("restore_head") })
            for i, e in foreign.restore do
                if i <= 3 then
                    table.insert(rows, { kind = "restore", key = tostring(i), text = Core.tr("restore_row", #e.save.bays),
                        detail = if e.day > 0 then Core.day_text(e.day) else nil })
                end
            end
            table.insert(rows, { kind = "restore_no", text = Core.tr("restore_no") })
        end
        for _, g in Core.my_groups(sv, x, y) do
            table.insert(rows, { kind = "head", park = g.park, text = park_name(g.park), detail = Core.format_distance(g.dist) })
            for _, o in g.bays do
                table.insert(rows, { kind = "mine", key = o.key })
            end
        end
    elseif app.view == "near" and foreign.ready then
        local list = {}
        if summary_at < clock - 5 or summary_n ~= #sv.bays then
            summary_at, summary_n = clock, #sv.bays
            table.clear(summary)
            local mine: { [number]: number } = {}
            for k in owned do
                local b = Core.bay(k)
                if b then
                    mine[b.park] = (mine[b.park] or 0) + 1
                end
            end
            for p in Core.PARKS do
                local free, cheapest, special = 0, math.huge, false
                local buy = buyable(p)
                for k, kind in offers(p) do
                    free += 1
                    special = special or kind == "limited"
                    cheapest = math.min(cheapest, Core.price(Core.bay(k) :: Core.Bay, buy))
                end
                summary[p] = { free = free, mine = mine[p] or 0, from = cheapest, special = special }
            end
        end
        for p, park in Core.PARKS do
            local e = summary[p]
            if e and (e.free > 0 or e.mine > 0) then
                table.insert(list, { p = p, d = Core.dist2d(x, y, park.x, park.y), free = e.free, mine = e.mine, from = e.from,
                    special = e.special })
            end
        end
        table.sort(list, function(a, b) -- special offers on now first, then the nearest
            if a.special ~= b.special then
                return a.special
            end
            return a.d < b.d
        end)
        for _, e in list do
            local parts = { if e.p == in_park then Core.tr("here") else Core.format_distance(e.d) }
            if e.mine > 0 then
                table.insert(parts, e.mine .. " " .. Core.tr("yours"))
            end
            table.insert(parts, Core.tr("free", e.free))
            if e.special then
                table.insert(parts, Core.tr("kind_limited"))
            end
            table.insert(rows, { kind = "park", park = e.p, text = park_name(e.p), detail = table.concat(parts, "  ·  "),
                danger = false, key = if e.free > 0 then Core.tr("from", Core.format_price(e.from)) else nil, special = e.special })
        end
    elseif app.view == "park" then
        local o = offers(app.park)
        local list = {}
        for _, b in Core.bays(app.park) do
            if b.floor == app.floor and o[b.key] then
                table.insert(list, b)
            end
        end
        local buy = buyable(app.park)
        local at: { [string]: number } = {}
        for i, b in list do
            at[b.key] = i + (if o[b.key] == "limited" then 0 else 100000) -- special offers on now first
        end
        table.sort(list, function(a, b)
            return at[a.key] < at[b.key]
        end)
        for _, b in list do
            local run = Core.run_length(b, o)
            table.insert(rows, { kind = "offer", key = b.key,
                text = Core.tr("spot", b.no) .. (if run >= 2 then "  ·  " .. Core.tr("side", run) else ""),
                detail = Core.format_price(Core.price(b, buy)), badge = o[b.key], special = o[b.key] == "limited" })
        end
        if #list == 0 then
            table.insert(rows, { kind = "head", text = Core.tr("none_floor") })
        end
        table.insert(rows, { kind = "route", key = if list[1] then list[1].key else (Core.bays(app.park)[1] or {} :: any).key,
            text = Core.tr("route") })
    elseif app.view == "buy" then
        local b = Core.bay(app.bay)
        if b then
            table.insert(rows, { kind = "buy", key = b.key, text = Core.tr("yes"),
                detail = Core.format_price(Core.price(b, buyable(b.park))) })
            table.insert(rows, { kind = "buy_no", key = b.key, text = Core.tr("no") })
        end
    elseif app.view == "bay" then
        local o = owned[app.bay]
        if o then
            table.insert(rows, { kind = "route", key = o.key, text = Core.tr("route") })
            table.insert(rows, { kind = "plate", key = o.key, text = Core.tr("plate"), detail = Core.tr(if o.plate_on then "on" else "off") })
            table.insert(rows, { kind = "sell", key = o.key, text = Core.tr("sell"), detail = Core.format_price(Core.sell_price(o.paid)), danger = true })
        end
    elseif app.view == "sell" then
        table.insert(rows, { kind = "sell_yes", key = app.bay, text = Core.tr("yes"), danger = true })
        table.insert(rows, { kind = "sell_no", key = app.bay, text = Core.tr("no") })
    end
end

local function selectable(r: Row?): boolean
    return r ~= nil and r.kind ~= "head"
end

local function fix_sel()
    if #rows == 0 then
        app.sel = 1
        return
    end
    app.sel = math.clamp(app.sel, 1, #rows)
    if not selectable(rows[app.sel]) then
        for i = app.sel, #rows do
            if selectable(rows[i]) then
                app.sel = i
                return
            end
        end
        for i = app.sel, 1, -1 do
            if selectable(rows[i]) then
                app.sel = i
                return
            end
        end
    end
end

local DEPTH = { mine = 0, near = 0, park = 1, bay = 1, buy = 2, sell = 2 }
local function go(view: string, keep_sel: boolean?)
    if view ~= app.view then
        local tabs = (view == "mine" or view == "near") and (app.view == "mine" or app.view == "near")
        if tabs then
            -- a tab: the head and the tabs stay, what is under them changes
            app.sub_at, app.sub_dir = clock, if view == "near" then 1 else -1
        else
            local d = (DEPTH[view] or 0) - (DEPTH[app.view] or 0)
            app.trans_at, app.trans_dir = clock, if d < 0 then -1 else 1
        end
    end
    app.view = view
    if view == "mine" or view == "near" then
        app.tab = view
    end
    if not keep_sel then
        app.sel, app.scroll = 1, 0
    end
    build_rows()
    fix_sel()
end

local function open_park(p: number, bay: string?, floor: number?)
    app.park = p
    local b = if bay then Core.bay(bay) else nil
    if b then
        app.floor = b.floor
    elseif floor then
        app.floor = floor
    else
        local list = park_offer_list(p)
        app.floor = if list[1] then list[1].floor else 1
    end
    go("park")
    if b then
        for i, r in rows do
            if r.key == b.key and r.kind == "offer" then
                app.sel = i
            end
        end
    end
end

-- The app opens where you are: in a bay for sale on it, in a bay of yours on it, in a car park on its plan.
local function open_where_you_are()
    ask_account()
    local ped = player_ped()
    if ped then
        local x, y, z = coords(ped)
        if x then
            local b = Core.bay_at(x, y :: number, z :: number, 0.3)
            if b and owned[b.key] then
                app.bay = b.key
                go("bay")
                return
            elseif b and offers(b.park)[b.key] then
                open_park(b.park, b.key)
                return
            elseif in_park then
                open_park(in_park, nil, Core.floor_of(in_park, z :: number))
                return
            end
        end
    end
    go(if #sv.bays > 0 then "mine" else "near")
end

local function step_floor(dir: number)
    local n = Core.PARKS[app.park].floors
    app.floor = Core.move(n, app.floor, dir)
    go("park")
    app.sub_at, app.sub_dir = clock, dir -- the car park's name stays, the level changes under it
end

local function act(r: Row)
    play("tap")
    if r.kind == "mine" then
        app.bay = r.key :: string
        go("bay")
    elseif r.kind == "park" then
        open_park(r.park :: number)
    elseif r.kind == "offer" then
        app.bay = r.key :: string
        go("buy")
        app.sel = 2 -- "No" first: a second press does not buy
    elseif r.kind == "buy_no" then
        local k = app.bay
        go("park")
        for i, q in rows do
            if q.key == k and q.kind == "offer" then
                app.sel = i
            end
        end
    elseif r.kind == "route" then
        local b = if r.key then Core.bay(r.key) else nil
        if b and route(b) then
            note(Core.tr("route_set"))
        end
    elseif r.kind == "plate" then
        local o = owned[r.key :: string]
        if o then
            o.plate_on = not o.plate_on
            dirty = true
            go("bay", true)
        end
    elseif r.kind == "sell" then
        local b = Core.bay(r.key :: string)
        local why = if b then sell_block(b) else nil
        if why then
            note(Core.tr(why))
            return
        end
        go("sell")
    elseif r.kind == "sell_no" then
        go("bay")
    elseif r.kind == "restore" then
        local e = if foreign.restore then foreign.restore[tonumber(r.key) or 0] else nil
        if e then
            sv = e.save
            foreign.restore = nil
            dirty = true
            refresh()
            world_reset()
            write_save()
            log(string.format("brought back %d bays (seed %d, day %d) into this story save", #sv.bays, sv.seed, e.day))
            note(Core.tr("restored", #sv.bays))
            play("bought")
            go("mine", false)
        end
    elseif r.kind == "restore_no" then
        foreign.restore = nil
        log("bays not brought back: this story save starts fresh")
        go("mine", false)
    elseif r.kind == "sell_yes" then
        local o = owned[r.key :: string]
        if o == nil or paying then
            return
        end
        local ob = Core.bay(o.key)
        local why = if ob then sell_block(ob) else nil
        if why then
            note(Core.tr(why))
            go("bay")
            return
        end
        local back = Core.sell_price(o.paid)
        note(Core.tr("paying"))
        book(back, function(ok: boolean, why: string?)
            if not ok then
                note(Core.tr("no_pay"))
                log("selling not booked: " .. tostring(why))
                return
            end
            for i, e in sv.bays do
                if e.key == o.key then
                    table.remove(sv.bays, i)
                    break
                end
            end
            local s = shown[o.key]
            if s then
                drop_shown(s)
            end
            refresh()
            dirty = true
            write_save()
            note(Core.tr("sold", Core.format_price(back)))
            go(if #sv.bays > 0 then "mine" else "near")
            play("sold")
        end)
    elseif r.kind == "buy" then
        local b = Core.bay(r.key :: string)
        if b == nil or paying or not offers(b.park)[b.key] then
            return
        end
        local cost = Core.price(b, buyable(b.park))
        if #sv.bays >= Core.MAX_BAYS then
            note(Core.tr("full"))
            return
        end
        local gg, _, gwhy = Core.place_for(sv, b.key)
        if gg == nil then
            note(Core.tr(if gwhy == "parks" then "garage_parks" else "garage_full"))
            return
        end
        if account and account < cost then
            note(Core.tr("no_money"))
            return
        end
        note(Core.tr("paying"))
        book(-cost, function(ok: boolean, why: string?)
            if not ok then
                note(Core.tr(if why == "funds" or why == "money" or why == "short" then "no_money" else "no_pay"))
                log("buying not booked: " .. tostring(why))
                return
            end
            local g, slot = Core.place_for(sv, b.key)
            table.insert(sv.bays, { key = b.key, paid = cost, plate_on = SETTINGS.plate_default, car = nil,
                g = g or -1, s = slot or -1 })
            refresh()
            dirty = true
            write_save()
            log(string.format("bought bay %s for $%d (garage %s, slot %s)", b.key, cost, tostring(g), tostring(slot)))
            note(Core.tr("bought", b.no))
            app.bay = b.key
            go("bay")
            app.stamp_at = clock
            play("bought")
        end)
    end
end

local function back()
    if app.view == "bay" then
        go("mine")
    elseif app.view == "sell" then
        go("bay")
    elseif app.view == "park" then
        go(app.tab)
    elseif app.view == "buy" then
        open_park(app.park, app.bay)
    else
        return false
    end
    return true
end

-- ------------------------------------------------------------------ the phone

local function phone_api(): any
    local g: any = vise.gameui
    if type(g) ~= "table" or type(g.phone) ~= "table" then
        return nil
    end
    local ok, avail = pcall(g.available)
    if not ok or avail ~= true then
        return nil
    end
    return g.phone
end

local function phone_is_open(): boolean
    local ph = phone_api()
    if ph then
        local ok, open = pcall(ph.is_open)
        return ok and open == true
    end
    return false
end

local BLOCK = {
    0x911CB09E, 0x0DC15ADD, 0x6319DB71, 0x4403F97F, 0xB1DA5574, 0x05CA7C52,
    0xAD7FCC5B, 0x1AF81D9E, 0xA65EBAB4, 0x65F9EC5B, 0x82A9B758, 0xDEB34313,
    0x43DBF61F, 0x37933367, 0xC7B5340A, 0x308588E6, 0x22A3B800, 0x156F7119,
    0xD596CFB0, 0x771D6E13, 0x7C0162C0, 0x4CF871D0,
}
-- the game's menu buttons: up, down, accept, back, left, right (three families each)
local MENU = {
    { 0x911CB09E, 0x0DC15ADD, 0x6319DB71 }, { 0x4403F97F, 0xB1DA5574, 0x05CA7C52 },
    { 0x43DBF61F, 0x37933367, 0xC7B5340A }, { 0x308588E6, 0x22A3B800, 0x156F7119 },
    { 0xAD7FCC5B, 0x1AF81D9E, 0xA65EBAB4 }, { 0x65F9EC5B, 0x82A9B758, 0xDEB34313 },
}

local RT_W, RT_H = 690, 1206
local phone = { ent = nil :: string?, rt = -1, on = nil :: string?, was = -1, fails = 0, warm = 0 }

local function phone_entity(): string?
    local ped = player_ped()
    if ped == nil then
        return nil
    end
    local okm, model = call("MOBILE::_GET_MOBILE_PHONE_MODEL_FOR_PED", "h->u32", ped)
    for _, name in { "ENTITY::_GET_ENTITY_ATTACHED_TO_PED_RIGHT_HAND", "ENTITY::_GET_ENTITY_ATTACHED_TO_PED_LEFT_HAND" } do
        local ok, e = call(name, "h->h", ped)
        if ok and valid(e) then
            local ok2, m = call("ENTITY::GET_ENTITY_MODEL", "h->u32", e)
            if ok2 and okm and type(m) == "number" and m ~= 0 and m == model then
                return e
            end
        end
    end
    return nil
end

local function phone_attach(): boolean
    if phone.rt >= 0 and phone.on ~= nil and valid(phone.on) then
        return true
    end
    if phone.fails >= 3 then
        return false
    end
    local e = phone_entity()
    if e == nil then
        return false
    end
    if phone.rt < 0 then
        local ok, id = call("GRAPHICS::_ALLOCATE_RENDER_TARGET", "i32,i32,i32,b->i32", RT_W, RT_H, 28, false)
        if not ok or type(id) ~= "number" or id < 0 then
            phone.fails += 1
            log("no render target for the phone (" .. tostring(id) .. ")")
            return false
        end
        phone.rt = id
    end
    if phone.on ~= e and phone.warm < 3 then
        phone.ent = e
        return true
    end
    if phone.on ~= e then
        local ok, was = call("HUD::_GET_ENTITY_RENDER_TARGET_ID", "h,i32->i32", e, 0)
        phone.was = if ok and type(was) == "number" and was ~= phone.rt then was else -1
        call("GRAPHICS::_UPDATE_RENDER_TARGET_ON_ENTITY", "h,i32,i32->i32", e, 0, phone.rt)
        phone.on = e
    end
    phone.ent = e
    return true
end

local function phone_detach()
    if phone.on and phone.was > 0 and valid(phone.on) then
        call("GRAPHICS::_UPDATE_RENDER_TARGET_ON_ENTITY", "h,i32,i32->i32", phone.on, 0, phone.was)
    end
    if phone.rt >= 0 then
        call("GRAPHICS::_DEALLOCATE_RENDER_TARGET", "i32->", phone.rt)
    end
    phone.rt, phone.on, phone.was, phone.warm = -1, nil, -1, 0
end

local function close_app()
    phone_detach()
    app_open = false
    app.release = true
end

local function open_app()
    -- Which controller VISE reads (for bug reports): said when it is not what was said before.
    local i: any = vise.input
    local function ask(name: string): string
        local f = i[name]
        if type(f) ~= "function" then
            return "?"
        end
        local ok, v = pcall(f)
        return if ok then tostring(v) else "?"
    end
    local pad = "controller: " .. (if ask("pad_connected") == "true" then "connected" else "none") .. ", type "
        .. ask("pad_type") .. ", read through " .. ask("pad_backend") .. ", name " .. ask("pad_name")
    if said.pad ~= pad then
        said.pad = pad :: any
        log(pad)
    end
    open_where_you_are()
    if foreign.restore then -- bays to bring back: they come first
        go("mine")
    end
    app_open = true
    app.opened_at = clock
    app.splash_until = clock + SPLASH_SECONDS
    app.splash_line = Core.words("tagline", math.random(0, 9999))
    if foreign.old ~= "" then -- files of an older Parq beside the package: say which, after the splash
        note_text, note_at, note_until = Core.tr("old_files"), app.splash_until, app.splash_until + 15
    end
    app.trans_at, app.hl_y, app.bal = -10, -1, -1
    play("open")
    phone.warm = 0
    if not phone_attach() then
        log_once("nophone", "the phone's display is out of reach: the app shows when it is")
    end
end

-- input
local function call_down(list: { number }): boolean
    for _, h in list do
        local ok, v = call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, h)
        if ok and v == true then
            return true
        end
    end
    return false
end
local function pad(name: string): boolean
    local ok, p = pcall(vise.input.pad_just_pressed, name)
    return ok and p == true
end
local function pad_down(name: string): boolean
    local ok, p = pcall(vise.input.pad_is_down, name)
    return ok and p == true
end
local function key(vk: number): boolean
    local ok, p = pcall(vise.input.just_pressed, vk)
    return ok and p == true
end
local function key_down(vk: number): boolean
    local ok, v = pcall(vise.input.is_key_down, vk)
    return ok and v == true
end
local function stick(axis: string): number
    local ok, v = pcall(vise.input.pad_axis, axis)
    return if ok and type(v) == "number" then v else 0
end

local gm = { held = { false, false, false, false, false, false }, press = { false, false, false, false, false, false } }
local function game_menu_step()
    local use = not (key_down(0x26) or key_down(0x28) or key_down(0x25) or key_down(0x27) or key_down(0x0D)
        or key_down(0x08) or key_down(0x1B))
        and not (pad_down("DPAD_UP") or pad_down("DPAD_DOWN") or pad_down("DPAD_LEFT") or pad_down("DPAD_RIGHT")
        or pad_down("A") or pad_down("B"))
        and math.abs(stick("LEFT_Y")) < 0.3 and math.abs(stick("LEFT_X")) < 0.3
    for i = 1, 6 do
        local down = call_down(MENU[i])
        gm.press[i] = use and down and not gm.held[i]
        gm.held[i] = down
    end
end

local stk = { y = 0, x = 0, ny = 0.0, nx = 0.0 }
local function stick_dir(axis: string, field: string, nfield: string, flip: number): number
    local v = stick(axis) * flip
    local dir = if v > 0.5 then 1 elseif v < -0.5 then -1 else 0
    local s: any = stk
    if dir == 0 then
        s[field] = 0
        return 0
    end
    if dir ~= s[field] then
        s[field], s[nfield] = dir, clock + 0.45
        return dir
    elseif clock >= s[nfield] then
        s[nfield] = clock + 0.15
        return dir
    end
    return 0
end

local function move_sel(dir: number)
    if #rows == 0 then
        return
    end
    local i = app.sel
    for _ = 1, #rows do
        i = Core.move(#rows, i, dir)
        if selectable(rows[i]) then
            if i ~= app.sel then
                play("move")
            end
            app.sel = i
            return
        end
    end
end

local function app_input()
    if clock < app.splash_until then
        -- the start screen: a press goes straight to the app
        if pad("A") or pad("B") or key(0x0D) or key(0x08) or key(0x1B) or gm.press[3] or gm.press[4] then
            app.splash_until = clock
        end
        return
    end
    local sy = stick_dir("LEFT_Y", "y", "ny", -1)
    local sx = stick_dir("LEFT_X", "x", "nx", 1)
    local p = gm.press
    local up = pad("DPAD_UP") or key(0x26) or sy < 0 or p[1]
    local down = pad("DPAD_DOWN") or key(0x28) or sy > 0 or p[2]
    local left = pad("DPAD_LEFT") or key(0x25) or sx < 0 or p[5]
    local right = pad("DPAD_RIGHT") or key(0x27) or sx > 0 or p[6]
    if up then
        move_sel(-1)
    elseif down then
        move_sel(1)
    elseif left or right then
        local d = if left then -1 else 1
        if app.view == "mine" or app.view == "near" then
            play("tab")
            go(if app.view == "mine" then "near" else "mine")
        elseif app.view == "park" then
            play("tab")
            step_floor(d)
        end
    elseif pad("A") or key(0x0D) or p[3] then
        local r = rows[app.sel]
        if selectable(r) then
            act(r :: Row)
        end
    elseif pad("B") or key(0x08) or key(0x1B) or p[4] then
        play("back")
        if not back() then
            close_app()
        end
    end
end

local app_id: number? = nil
local app_tried = false
local function app_step()
    local ph = phone_api()
    if ph and not app_tried and (type(ph.app_poll) == "function" or phone_is_open()) then
        app_tried = true
        local icon: any = nil
        local okp, k = pcall(vise.gameui.picture_load, "@/assets/vise_parq_icon.png", "vise_parq_icon")
        if okp and type(k) == "string" then
            icon = k
        end
        local ok, id, err = pcall(ph.app_add, APP_NAME, Core.tr("app"), icon)
        if ok and type(id) == "number" then
            app_id = id
            log("phone icon added")
        else
            log("phone icon not added: " .. tostring(if ok then err else id))
        end
    end
    local launched = false
    if ph and app_id and type(ph.app_poll) == "function" then
        local okp, n = pcall(ph.app_poll, app_id)
        launched = okp and type(n) == "number" and n > 0 and not app_open
    end
    local open = phone_is_open()
    if app_open then
        game_menu_step()
        for _, h in BLOCK do
            call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, h, false)
        end
        if not open then
            close_app()
        else
            app_input()
        end
        return
    end
    if app.release then
        if pad_down("B") or pad_down("A") then
            for _, h in BLOCK do
                call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, h, false)
            end
        else
            app.release = false
        end
    end
    if launched then
        open_app()
    end
end

-- ------------------------------------------------------------------ drawing

local C = {
    bg = { 22, 21, 25, 1 }, -- the dark ground of the game's own apps
    card = { 40, 39, 45, 1 },
    card_hi = { 52, 50, 58, 1 },
    ink = { 243, 239, 231, 1 }, -- their warm white
    muted = { 166, 161, 171, 1 },
    line = { 64, 61, 70, 1 },
    ring = { 243, 239, 231, 1 },
    blue = { 255, 201, 40, 1 }, -- Parq's colour: floor-paint yellow (the name is from the first look)
    blue_soft = { 52, 50, 58, 1 },
    red = { 255, 108, 96, 1 },
    taken = { 76, 73, 82, 1 },
    plan = { 40, 39, 45, 1 },
    note = { 58, 56, 64, 1 },
    white = { 255, 255, 255, 1 },
    dark = { 30, 26, 18, 1 },
    barrier = { 232, 62, 62, 1 },
}

local function ease(k: number): number
    k = math.clamp(k, 0, 1)
    return 1 - (1 - k) ^ 3
end
local function art(): any
    return Draw.picture(ART, "vise_parq_art")
end
local function art_draw(part: string, x: number, y: number, w: number, h: number, c: any?): boolean
    local pic = art()
    if pic == nil then
        return false
    end
    local u = ART_UV[part]
    Draw.image(pic, x, y, w, h, c, { u[1], u[2], u[3], u[4] })
    return true
end
-- a card as the game's apps draw them; one piece (the picture), or a drawn round box without it
local function card(x: number, y: number, w: number, h: number, c: any)
    if not art_draw("card", x, y, w, h, c) then
        Draw.round_rect(x, y, w, h, 18, c)
    end
end
local function ring(x: number, y: number, w: number, h: number, c: any)
    if not art_draw("ring", x, y, w, h, c) then
        Draw.frame(x, y, w, h, 3, c)
    end
end
local function icon(name: string, x: number, y: number, size: number, c: any)
    art_draw(name, x, y, size, size, c)
end
local test_text: any = (vise :: any).test_text
local function star(x: number, y: number, size: number)
    if test_text then
        test_text("star")
    end
    icon("star", x, y, size, C.blue)
end

local function T(s: string, x: number, y: number, o: any): (number, number)
    if test_text then
        test_text(s)
    end
    return Draw.text(plain(s), x, y, o)
end

local function rgb(n: number): { number }
    return { bit32.rshift(n, 16) % 256, bit32.rshift(n, 8) % 256, n % 256, 1 }
end

-- The car's plate as the game draws it: the plate's own picture, its letters in the plate's colours.
local function draw_plate(car: Core.Car?, x: number, y: number, w: number)
    local h = w / 2
    if car == nil then
        Draw.round_rect(x, y, w, h, h * 0.12, C.line)
        return
    end
    local info, _ = Core.plate(car.bg)
    if info == nil then
        info = Core.plate(Core.DEFAULT_PLATE)
    end
    local A = Core.PLATES.atlas
    local pic = Draw.picture(A.file, "vise_parq_plates")
    if pic then
        local col, row = info.tile % A.per_row, info.tile // A.per_row
        local u0, v0 = col * A.tile_w / A.w, row * A.tile_h / A.h
        Draw.image(pic, x, y, w, h, nil, { u0, v0, u0 + A.tile_w / A.w, v0 + A.tile_h / A.h })
    else
        Draw.round_rect(x, y, w, h, h * 0.12, C.taken)
    end
    if car.plate ~= "" then
        local size = h * 0.46
        local cx, cy = x + w / 2, y + h * FONT_V - size * 0.42
        if info.rim >= 0 then
            for _, d in { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } } do
                T(car.plate, cx + d[1] * size * 0.05, cy + d[2] * size * 0.05,
                    { size = size, face = "condensed", color = rgb(info.rim), align = "center", max_width = w * 0.86 })
            end
        end
        T(car.plate, cx, cy, { size = size, face = "condensed", color = rgb(info.fill), align = "center", max_width = w * 0.86 })
    end
end

-- The floor of a car park from above: every bay a small box (taken grey, for sale white with a blue
-- frame, yours blue, the chosen one dark), you as a blue dot when you are on this floor.
local function draw_plan(p: number, floor: number, chosen: string?, X: number, Y: number, W: number, H: number)
    local park = Core.PARKS[p]
    Draw.round_rect(X, Y, W, H, 18, C.plan)
    -- turned so the floor's rows run across the screen, its long side lying (most phones show it wider than high)
    local sx_, sy_, nb = 0, 0, 0
    for _, row in park.rows do
        if row[8] == floor then
            sx_ += math.cos(2 * row[4]) * row[7]
            sy_ += math.sin(2 * row[4]) * row[7]
            nb += row[7]
        end
    end
    if nb == 0 then
        return
    end
    local turn = math.atan2(sy_, sx_) / 2
    local function extents(t: number): (number, number, number, number)
        local c, sn = math.cos(-t), math.sin(-t)
        local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
        for _, row in park.rows do
            if row[8] == floor then
                local ax, ay = math.cos(row[4]), math.sin(row[4])
                for _, q in { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } do
                    local wx = row[1] + ax * row[5] * q[1] - ay * row[6] * q[2]
                    local wy = row[2] + ay * row[5] * q[1] + ax * row[6] * q[2]
                    local u, v = wx * c - wy * sn, wx * sn + wy * c
                    x0, x1, y0, y1 = math.min(x0, u), math.max(x1, u), math.min(y0, v), math.max(y1, v)
                end
            end
        end
        return x0, y0, x1, y1
    end
    local minx, miny, maxx, maxy = extents(turn)
    if (maxy - miny) > (maxx - minx) * (H / W) then
        turn += math.pi / 2
        minx, miny, maxx, maxy = extents(turn)
    end
    local tc, ts = math.cos(-turn), math.sin(-turn)
    local pad_ = 22
    local k = math.min((W - 2 * pad_) / math.max(1, maxx - minx), (H - 2 * pad_) / math.max(1, maxy - miny))
    local mx, my = X + W / 2, Y + H / 2
    local cx0, cy0 = (minx + maxx) / 2, (miny + maxy) / 2
    local function scr(x: number, y: number): (number, number)
        local u, v = x * tc - y * ts, x * ts + y * tc
        return mx + (u - cx0) * k, my - (v - cy0) * k
    end
    -- a box round a middle, `along` and `across` a row of heading h (radians); square turns as plain boxes
    local function box(sx: number, sy: number, along: number, across: number, h: number, c: { number })
        local q = h / (math.pi / 2)
        local n = math.floor(q + 0.5)
        if math.abs(q - n) < 0.06 then
            if n % 2 ~= 0 then
                along, across = across, along
            end
            Draw.rect(sx - along / 2, sy - across / 2, along, across, c)
        else
            -- the screen's y points down: a turn to the left in the world shows as a clockwise sprite turn
            Draw.rect(sx - along / 2, sy - across / 2, along, across, c, math.deg(h))
        end
    end
    local o = offers(p)
    local each = nb <= 230 -- the game draws at most 360 pieces a frame: big floors draw their rows whole
    if not each then
        for _, row in park.rows do
            if row[8] == floor then
                local sx, sy = scr(row[1], row[2])
                box(sx, sy, row[5] * 2 * k, row[6] * 2 * k * 0.9, row[4] - turn, C.taken)
            end
        end
    end
    for _, b in Core.bays(p) do
        if b.floor == floor then
            local mine, sale = owned[b.key] ~= nil, o[b.key] ~= nil
            if each or mine or sale then
                local sx, sy = scr(b.x, b.y)
                local w, h = b.w * 2 * k * 0.8, b.d * 2 * k * 0.86
                if b.key == chosen then
                    local pulse = 0.5 + 0.5 * math.sin(clock * 5)
                    box(sx, sy, w + 8 + 6 * pulse, h + 8 + 6 * pulse, b.h - turn, { 255, 201, 40, 0.45 + 0.4 * pulse })
                    box(sx, sy, w, h, b.h - turn, C.white)
                elseif mine then
                    box(sx, sy, w, h, b.h - turn, C.blue)
                elseif sale then
                    box(sx, sy, w, h, b.h - turn, C.blue)
                    box(sx, sy, w - 6, h - 6, b.h - turn, C.plan)
                else
                    box(sx, sy, w, h, b.h - turn, C.taken)
                end
            end
        end
    end
    -- you
    local ped = player_ped()
    if ped then
        local x, y, z = coords(ped)
        if x and Core.dist2d(x, y :: number, park.x, park.y) < 150 and Core.floor_of(p, z :: number) == floor then
            local sx, sy = scr(x, y :: number)
            if sx > X and sx < X + W and sy > Y and sy < Y + H then
                local k = (clock * 0.8) % 1
                local r = 13 + 22 * k
                Draw.shape("circle", sx - r, sy - r, 2 * r, 2 * r, { 255, 255, 255, 0.5 * (1 - k) })
                Draw.shape("circle", sx - 13, sy - 13, 26, 26, C.dark)
                Draw.shape("circle", sx - 10, sy - 10, 20, 20, C.white)
            end
        end
    end
end

-- What the colours of the plan mean, in one line under it.
local function draw_legend(X: number, Y: number, W: number, s: number)
    local items = {
        { "sale", Core.tr("for_sale") }, { "mine", Core.tr("yours") }, { "taken", Core.tr("taken") }, { "you", Core.tr("you") },
    }
    local x = X + 34 * s
    local q = 20 * s
    for _, it in items do
        if it[1] == "you" then
            Draw.shape("circle", x, Y, q, q, C.white)
        elseif it[1] == "sale" then
            Draw.rect(x, Y, q, q, C.blue)
            Draw.rect(x + 3 * s, Y + 3 * s, q - 6 * s, q - 6 * s, C.bg)
        else
            Draw.rect(x, Y, q, q, if it[1] == "mine" then C.blue else C.taken)
        end
        local w = T(it[2], x + q + 8 * s, Y - 2 * s, { size = 20 * s, color = C.muted }) or 0
        x += q + 8 * s + w + 22 * s
    end
end

-- A message: a light card sliding up from the foot, gone after a few seconds.
local function draw_note(X: number, W: number, bottom: number, s: number): number
    if note_text == "" or clock >= note_until then
        return bottom
    end
    local two = Draw.measure(plain(note_text), 24 * s, "bold") > W - 130 * s
    local nh = (if two then 104 else 76) * s
    local k = ease((clock - note_at) / 0.22)
    local y = bottom - nh - 10 * s + (1 - k) * 60 * s
    Draw.set_alpha(math.clamp((note_until - clock) / 0.3, 0, 1))
    card(X + 24 * s, y, W - 48 * s, nh, C.note)
    Draw.shape("circle", X + 46 * s, y + nh / 2 - 8 * s, 16 * s, 16 * s, C.blue)
    T(note_text, X + 80 * s, y + (if two then 20 else nh / 2 - 14) * s, { size = 24 * s, face = "bold", color = C.ink,
        wrap = W - 130 * s })
    Draw.set_alpha(1)
    return y - 8 * s
end

-- Each row as a card of the game's apps (its height has the gap under it); the chosen one gets the light ring.
local GAP = 10
local ROW_H = { head = 58, mine = 112, park = 128, offer = 84, route = 84, plate = 84, sell = 84, buy = 84, sell_yes = 84,
    buy_no = 70, sell_no = 70, restore = 84, restore_no = 70 }
local function draw_row(r: Row, x: number, y: number, w: number, h: number, s: number)
    local mid = y + h / 2
    if r.kind == "mine" then
        card(x, y, w, h, C.card)
        local o = owned[r.key :: string]
        local b = Core.bay(r.key :: string)
        if o and b then
            draw_plate(o.car, x + 20 * s, mid - 36 * s, 144 * s)
            T(Core.tr("spot", b.no), x + 186 * s, mid - 32 * s, { size = 30 * s, face = "bold", color = C.ink })
            T(Core.tr("floor", b.floor), x + 186 * s, mid + 8 * s, { size = 22 * s, color = C.muted })
            local cn = if o.car then model_name(o.car.model) else ""
            T(cn, x + w - 22 * s, mid - 12 * s, { size = 22 * s, color = C.muted, align = "right", max_width = 150 * s })
        end
    elseif r.kind == "park" then
        -- as the map app's places: a name over a line, the distance under it and the price on the right
        card(x, y, w, h, C.card)
        local top = y + h * 0.5
        icon("psign", x + 20 * s, y + 18 * s, 30 * s, C.blue)
        local tw = T(r.text or "", x + 62 * s, y + 18 * s, { size = 27 * s, face = "bold", color = C.ink,
            max_width = w - (if r.special then 126 else 84) * s }) or 0
        if r.special then -- a golden star behind the name: a special offer is on there
            star(x + 72 * s + tw, y + 17 * s, 32 * s)
        end
        Draw.rect(x + 20 * s, top, w - 40 * s, math.max(1, 1.5 * s), C.line)
        local rw = 0
        if r.key then
            rw = T(r.key, x + w - 22 * s, top + 14 * s, { size = 24 * s, face = "bold", color = C.blue, align = "right" }) or 0
        end
        T(r.detail or "", x + 20 * s, top + 15 * s, { size = 22 * s, color = C.muted, max_width = w - 60 * s - rw })
    elseif r.kind == "buy" or r.kind == "sell_yes" then
        -- the coin app's big button
        local fill = if r.kind == "buy" then C.blue else C.red
        card(x, y, w, h, fill)
        local label = if r.kind == "buy" then Core.tr("buy_now") .. (if r.detail then "  ·  " .. r.detail else "")
            else Core.tr("sell")
        T(label, x + w / 2, mid - 15 * s, { size = 28 * s, face = "bold", color = C.dark, align = "center", max_width = w - 40 * s })
    elseif r.kind == "buy_no" or r.kind == "sell_no" or r.kind == "restore_no" then
        T(r.text or "", x + w / 2, mid - 15 * s, { size = 28 * s, face = "bold", color = C.muted, align = "center" })
    else
        card(x, y, w, h, C.card)
        local ic = if r.kind == "route" then "route" elseif r.kind == "plate" then "plate" elseif r.kind == "sell" then "tag" else nil
        local tx = x + 22 * s
        if ic then
            icon(ic, x + 20 * s, mid - 17 * s, 34 * s, if r.danger then C.red else C.ink)
            tx = x + 70 * s
        end
        local rw = 0
        if r.detail then
            rw = T(r.detail, x + w - 22 * s, mid - 14 * s, { size = 26 * s, face = "bold",
                color = if r.danger then C.red else C.blue, align = "right" }) or 0
        end
        if r.badge then -- the kind of offer: a small pill left of the price
            local label = Core.tr("kind_" .. r.badge)
            local bw = Draw.measure(plain(label), 17 * s, "bold") + 22 * s
            local bx = x + w - 22 * s - rw - 14 * s - bw
            local fill = if r.badge == "limited" then C.blue elseif r.badge == "rotating" then C.line else C.card_hi
            Draw.round_rect(bx, mid - 15 * s, bw, 30 * s, 15 * s, fill)
            T(label, bx + bw / 2, mid - 10 * s, { size = 17 * s, face = "bold", align = "center",
                color = if r.badge == "limited" then C.dark else C.muted })
            rw += bw + 14 * s
        end
        T(r.text or "", tx, mid - 15 * s, { size = 28 * s, face = "bold", color = if r.danger then C.red else C.ink,
            max_width = x + w - tx - 30 * s - rw })
    end
    if r.special then -- a special offer on now: Parq's yellow round the card
        ring(x, y, w, h, C.blue)
    end
end

local function draw_list(X: number, Y: number, W: number, bottom: number, s: number)
    local hgt = function(i: number): number
        return (ROW_H[rows[i].kind] or 84) * s + (if rows[i].kind == "head" then 0 else GAP * s)
    end
    -- rows that fit, the chosen one in view
    if app.sel <= app.scroll then
        app.scroll = math.max(0, app.sel - 1)
        if app.scroll > 0 and rows[app.scroll].kind == "head" then
            app.scroll -= 1
        end
    end
    while true do
        local used = 0
        for i = app.scroll + 1, app.sel do
            used += hgt(i)
        end
        if used <= bottom - Y or app.scroll >= app.sel - 1 then
            break
        end
        app.scroll += 1
    end
    local x, w = X + 24 * s, W - 48 * s
    local y = Y
    local i = app.scroll + 1
    local sel_y: number? = nil
    while i <= #rows and y + hgt(i) <= bottom + 1 do
        local r = rows[i]
        local h = hgt(i)
        if r.kind == "head" then
            T(r.text or "", x + 4 * s, y + 18 * s, { size = 26 * s, face = "bold", color = C.ink, max_width = w - 140 * s })
            T(r.detail or "", x + w - 4 * s, y + 20 * s, { size = 22 * s, color = C.muted, align = "right" })
        else
            draw_row(r, x, y, w, h - GAP * s, s)
            if i == app.sel then
                sel_y = y
            end
        end
        y += h
        i += 1
    end
    -- the ring glides to the chosen card instead of jumping
    if sel_y then
        if app.hl_view ~= app.view or app.hl_y < 0 or clock - app.trans_at < 0.25 or clock - app.sub_at < 0.22 then
            app.hl_y = sel_y
        else
            app.hl_y += (sel_y - app.hl_y) * math.min(1, app.frame_dt * 16)
        end
        app.hl_view = app.view
        ring(x - 4 * s, app.hl_y - 4 * s, w + 8 * s, hgt(app.sel) - GAP * s + 8 * s, C.ring)
    end
    if i <= #rows then
        Draw.shape("tri_down", X + W / 2 - 12 * s, bottom - 2 * s, 24 * s, 18 * s, C.muted)
    end
end

-- A page's title, as the game's apps write it: bold, the line under it quieter.
local function draw_header(X: number, Y: number, W: number, s: number, title: string, sub: string?, special: boolean): number
    local top = Y + 44 * s
    local tw = T(title, X + 30 * s, top, { size = 34 * s, face = "bold", color = C.ink,
        max_width = W - (if special then 112 else 60) * s }) or 0
    if special then
        star(X + 42 * s + tw, top - 1 * s, 40 * s)
    end
    if sub and sub ~= "" then
        T(sub, X + 30 * s, top + 46 * s, { size = 22 * s, color = C.muted, max_width = W - 60 * s })
        return top + 86 * s
    end
    return top + 56 * s
end

-- The bar on the main pages: the word mark on the left (as the bank app's), the money on the right.
local function draw_brand(X: number, Y: number, W: number, s: number, sub: string?): number
    local top = Y + 38 * s
    local lh = 44 * s
    if not art_draw("logo", X + 28 * s, top, lh * ART_UV.logo[5], lh) then
        T(Core.tr("app"), X + 30 * s, top + 2 * s, { size = 36 * s, face = "bold", color = C.ink })
    end
    if sub and sub ~= "" then
        T(sub, X + W - 30 * s, top + 8 * s, { size = 28 * s, face = "bold", color = C.ink, align = "right", max_width = W * 0.5 })
    end
    return top + lh + 24 * s
end

local function draw_tabs(X: number, Y: number, W: number, s: number): number
    local labels = { { "mine", Core.tr("mine") }, { "near", Core.tr("buy") } }
    local tw = (W - 60 * s) / 2
    local target = X + 30 * s + (if app.view == "near" then tw else 0) + tw * 0.3
    for i, t in labels do
        local x = X + 30 * s + (i - 1) * tw
        local on = app.view == t[1]
        T(t[2], x + tw / 2, Y, { size = 25 * s, face = "bold", color = if on then C.ink else C.muted, align = "center", max_width = tw - 10 * s })
    end
    if app.tab_x < 0 or clock - app.opened_at < 0.1 then
        app.tab_x = target
    else
        app.tab_x += (target - app.tab_x) * math.min(1, app.frame_dt * 14)
    end
    Draw.rect(app.tab_x, Y + 40 * s, tw * 0.4, 4 * s, C.blue)
    Draw.rect(X + 30 * s, Y + 44 * s, W - 60 * s, math.max(1, 1.5 * s), C.line)
    return Y + 62 * s
end

-- The money as shown: it counts to the account instead of jumping.
local function shown_money(): number?
    if account == nil then
        return nil
    end
    if app.bal < 0 then
        app.bal = account
    end
    app.bal += (account - app.bal) * math.min(1, app.frame_dt * 5)
    if math.abs(account - app.bal) < 1 then
        app.bal = account
    end
    return math.floor(app.bal + 0.5)
end

-- Your empire as the bank app's account card: yellow, the word mark faint behind, what it is worth in big, a pill
-- with how many bays in how many car parks. It counts up when the app opens.
local function draw_empire(X: number, y: number, W: number, s: number): number
    local parks: { [number]: boolean } = {}
    local np, worth = 0, 0
    for _, e in sv.bays do
        local b = Core.bay(e.key)
        if b and not parks[b.park] then
            parks[b.park] = true
            np += 1
        end
        worth += e.paid or 0
    end
    local k = ease((clock - app.splash_until) / 0.9)
    local x, w, h = X + 24 * s, W - 48 * s, 196 * s
    card(x, y, w, h, C.blue)
    local wm = 150 * s
    art_draw("logo", x + 14 * s, y + h - wm / ART_UV.logo[5] * 1.05, wm, wm / ART_UV.logo[5], { 30, 26, 18, 0.10 })
    T(Core.tr("empire"), x + 26 * s, y + 20 * s, { size = 24 * s, face = "bold", color = C.dark, max_width = w - 52 * s })
    T(Core.format_price(math.floor(worth * k / 100 + 0.5) * 100), x + w - 26 * s, y + 52 * s,
        { size = 60 * s, face = "bold", color = C.dark, align = "right", max_width = w - 52 * s })
    local n = math.floor(#sv.bays * k + 0.5)
    local label = (if n == 1 then Core.tr("spots_one") else Core.tr("spots", n)) .. "  ·  "
        .. (if np == 1 then Core.tr("parks_one") else Core.tr("parks_n", np))
    local lw = Draw.measure(plain(label), 21 * s, "bold") + 44 * s
    local ph = 40 * s
    if not art_draw("pill", x + w - 26 * s - lw, y + h - ph - 18 * s, lw, ph, C.dark) then
        Draw.frame(x + w - 26 * s - lw, y + h - ph - 18 * s, lw, ph, 2, C.dark)
    end
    T(label, x + w - 26 * s - lw / 2, y + h - ph - 18 * s + 8 * s, { size = 21 * s, face = "bold", color = C.dark, align = "center" })
    return y + h + 16 * s
end

-- A bay as the property app shows a listing: the picture (here the plate), a coloured band, then what it is.
local function draw_listing(X: number, y: number, W: number, s: number, o: any, b: any, band: string, band_c: any): number
    local x, w = X + 24 * s, W - 48 * s
    local pw = w - 200 * s
    local plate_h = pw / 2
    local h = 24 * s + plate_h + 20 * s + 44 * s + 150 * s
    card(x, y, w, h, C.card)
    draw_plate(o.car, x + (w - pw) / 2, y + 24 * s, pw)
    local by = y + 24 * s + plate_h + 20 * s
    Draw.rect(x, by, w, 44 * s, band_c)
    T(band, x + w / 2, by + 9 * s, { size = 24 * s, face = "bold", color = C.dark, align = "center", max_width = w - 40 * s })
    local iy = by + 44 * s + 18 * s
    icon("car", x + 22 * s, iy, 30 * s, C.muted)
    T(if o.car then model_name(o.car.model) else Core.tr("no_car"), x + 64 * s, iy + 2 * s,
        { size = 25 * s, face = "bold", color = if o.car then C.ink else C.muted, max_width = w - 90 * s })
    iy += 44 * s
    icon("pin", x + 22 * s, iy, 30 * s, C.muted)
    T(park_name(b.park) .. "  ·  " .. Core.tr("floor", b.floor), x + 64 * s, iy + 3 * s,
        { size = 22 * s, color = C.muted, max_width = w - 90 * s })
    iy += 44 * s
    T(Core.pitch(b.key), x + 22 * s, iy + 2 * s, { size = 22 * s, color = C.blue, max_width = w - 44 * s })
    return y + h + 16 * s
end

-- What is under a page's fixed head comes in from the side when it changes (another tab, another level).
local function sub_begin(X: number, W: number): (number, number)
    local base = (Draw :: any).state.alpha or 1
    local k = ease((clock - app.sub_at) / 0.22)
    if k < 1 then
        Draw.set_alpha(base * (0.25 + 0.75 * k))
    end
    return X + (1 - k) * W * 0.18 * app.sub_dir, base
end

local function draw_content(X: number, Y: number, W: number, H: number)
    local s = W / 618
    local bottom = draw_note(X, W, Y + H - 30 * s, s)
    if app.view == "mine" or app.view == "near" then
        local m = shown_money()
        local y = draw_brand(X, Y, W, s, if m then Core.format_price(m) else nil)
        y = draw_tabs(X, y, W, s)
        local cx, base = sub_begin(X, W)
        if app.view == "mine" and #sv.bays > 0 then
            y = draw_empire(cx, y + 4 * s, W, s)
        end
        if #rows == 0 then
            card(cx + 24 * s, y + 10 * s, W - 48 * s, 120 * s, C.card)
            T(Core.tr(if app.view == "mine" then "none_mine" else "nothing"), cx + 48 * s, y + 34 * s,
                { size = 25 * s, face = "bold", color = C.muted, wrap = W - 96 * s })
        else
            draw_list(cx, y + 4 * s, W, bottom, s)
        end
        Draw.set_alpha(base)
    elseif app.view == "park" or app.view == "buy" then
        local park = Core.PARKS[app.park]
        local free, special = 0, false
        for _, kind in offers(app.park) do
            free += 1
            special = special or kind == "limited"
        end
        local m = shown_money()
        local y = draw_header(X, Y, W, s, park_name(app.park), Core.tr("free", free)
            .. (if m then "  ·  " .. Core.format_price(m) else ""), special)
        local chosen: string? = nil
        if app.view == "buy" then
            chosen = app.bay
        else
            local r = rows[app.sel]
            chosen = if r and r.kind == "offer" then r.key else nil
        end
        -- the floor in a pill, ‹ › go up and down
        local fl = Core.tr("floor_of", app.floor, park.floors)
        local fw = Draw.measure(plain(fl), 24 * s, "bold") + (if park.floors > 1 and app.view == "park" then 110 else 50) * s
        local fx = X + W / 2 - fw / 2
        if not art_draw("pill", fx, y - 8 * s, fw, 44 * s, C.line) then
            Draw.frame(fx, y - 8 * s, fw, 44 * s, 2, C.line)
        end
        if park.floors > 1 and app.view == "park" then
            Draw.shape("chevron_left", fx + 16 * s, y + 2 * s, 24 * s, 24 * s, C.blue)
            Draw.shape("chevron_right", fx + fw - 40 * s, y + 2 * s, 24 * s, 24 * s, C.blue)
        end
        T(fl, X + W / 2, y + 1 * s, { size = 24 * s, face = "bold", color = C.ink, align = "center" })
        y += 52 * s
        local base: number
        X, base = sub_begin(X, W)
        local ph = math.min(420 * s, bottom - y - (if app.view == "buy" then 300 else 240) * s)
        draw_plan(app.park, app.floor, chosen, X + 24 * s, y, W - 48 * s, ph)
        y += ph + 14 * s
        draw_legend(X, y, W, s)
        y += 38 * s
        if app.view == "buy" then
            local b = Core.bay(app.bay)
            if b then
                -- the coin app's look: what it is, its price in big, the agent's line
                T(Core.tr("buy_ask", b.no, Core.format_price(Core.price(b, buyable(b.park)))), X + 30 * s, y + 2 * s,
                    { size = 28 * s, face = "bold", color = C.ink, max_width = W - 60 * s })
                T(Core.pitch(b.key), X + 30 * s, y + 44 * s, { size = 22 * s, color = C.blue, max_width = W - 60 * s })
            end
            y += 84 * s
        end
        draw_list(X, y, W, bottom, s)
        Draw.set_alpha(base)
    elseif app.view == "bay" or app.view == "sell" then
        local o = owned[app.bay]
        local b = Core.bay(app.bay)
        if o == nil or b == nil then
            go("mine")
            return
        end
        local y = draw_header(X, Y, W, s, Core.tr("spot", b.no), nil, false)
        if app.view == "sell" then
            y = draw_listing(X, y, W, s, o, b, Core.tr("sell_ask", Core.format_price(Core.sell_price(o.paid))), C.red)
        else
            y = draw_listing(X, y, W, s, o, b, Core.tr("owned_band"), C.blue)
        end
        draw_list(X, y, W, bottom, s)
    end
end

-- The start screen: a car park's barrier opens, the word mark comes up from under it, one line of the agent.
local function draw_splash(X: number, Y: number, W: number, H: number, s: number)
    local t = clock - (app.splash_until - SPLASH_SECONDS)
    if test_text then
        test_text("splash")
    end
    -- floor paint at the foot: slanted bay lines
    for i = 0, 7 do
        Draw.rect(X - 60 * s + i * 100 * s, Y + H * 0.82, 12 * s, 260 * s, { 255, 201, 40, 0.10 }, 28)
    end
    -- the barrier, drawn in Blender (art/barrier_blend.py): 16 frames of the arm going up, a little past upright
    -- at the end and back (the bounce); the frame nearest the arm's angle now
    local up = math.clamp((t - 0.15) / 0.6, 0, 1)
    local back = 1.70158
    local e = 1 + (back + 1) * (up - 1) ^ 3 + back * (up - 1) ^ 2
    local fi = math.clamp(math.floor(84 * e / 96 * 15 + 0.5), 0, 15)
    local fs = 330 * s
    local px, py = X + W * 0.24, Y + H * 0.42
    local pic = art()
    if pic then
        local u0, v0 = 0.5 + (fi % 4) * 0.125, (fi // 4) * 0.25
        Draw.image(pic, px - 56 / 256 * fs, py - 196 / 256 * fs, fs, fs, nil, { u0, v0, u0 + 0.125, v0 + 0.25 })
    end
    -- the word mark drives up, then the line
    local k = ease((t - 0.45) / 0.4)
    local lw = 440 * s
    local lh = lw / ART_UV.logo[5]
    local ly = Y + H * 0.55 + (1 - k) * 50 * s
    Draw.set_alpha(k)
    if not art_draw("logo", X + W / 2 - lw / 2, ly, lw, lh) then
        T(Core.tr("app"), X + W / 2, ly + 20 * s, { size = 110 * s, face = "bold", color = C.ink, align = "center" })
    end
    Draw.set_alpha(ease((t - 0.75) / 0.4))
    T(app.splash_line, X + W / 2, Y + H * 0.55 + lh + 34 * s, { size = 28 * s, face = "bold", color = C.muted, align = "center",
        max_width = W - 80 * s })
    Draw.set_alpha(1)
end

local function draw_page(X: number, Y: number, W: number, H: number)
    local s = W / 618
    Draw.rect(X, Y, W, H, C.bg)
    if clock < app.splash_until then
        draw_splash(X, Y, W, H, s)
        return
    end
    -- a new page slides in from the side it comes from
    local k = ease((clock - app.trans_at) / 0.24)
    local off = (1 - k) * W * 0.3 * app.trans_dir
    -- the stamp knocks the page
    local st = clock - app.stamp_at
    if st > 0.16 and st < 0.45 then
        off += math.sin(st * 70) * 7 * s * (0.45 - st) / 0.29
    end
    if k < 1 then
        Draw.set_alpha(0.35 + 0.65 * k)
    end
    draw_content(X + off, Y, W, H)
    Draw.set_alpha(1)
    -- the stamp on a bay you just bought: lands big, sits, fades
    if st >= 0 and st < 1.8 then
        local a = if st < 0.16 then st / 0.16 elseif st > 1.4 then (1.8 - st) / 0.4 else 1
        local size = 330 * s * (if st < 0.16 then 1.9 - 0.9 * (st / 0.16) else 1)
        Draw.set_alpha(math.clamp(a, 0, 1) * 0.95)
        art_draw("stamp", X + W / 2 - size / 2, Y + H * 0.26 - size / 2, size, size)
        Draw.set_alpha(1)
        if test_text then
            test_text("stamp")
        end
    end
end

-- The bays for sale near you (same floor) carry a blip of the game's own: the game draws its marker in the world
-- (about 3-25 m, the parked-vehicle style) and on the radar, so it stands still where the bay is.
local marker_list: { Core.Bay } = {}
-- the parent style of ours: BLIP_STYLE_PERSONAL_VEHICLE (0xD5287ECC)
-- two pictures: grey = for sale, teal = yours
local blip_kinds = {
    sale = { image = "vise_parq/assets/vise_parq_blip_sale.png", style = nil :: number?, sprite = nil :: number?, tried = false },
    mine = { image = "vise_parq/assets/vise_parq_blip_mine.png", style = nil :: number?, sprite = nil :: number?, tried = false },
}
local bay_blips: { [string]: { at: Blip, kind: string } } = {} -- bay key -> its blip
local map_state = { row = nil :: number?, tried = false } -- the pause map's filter row "Parq" both kinds are listed under
local blips_dead: { { at: Blip, tries: number } } = {}

local function blip_style(kind: string): number
    local k = blip_kinds[kind]
    if not k.tried then
        k.tried = true
        local map = if type(vise.gameui) == "table" then (vise.gameui :: any).map else nil
        if not map_state.tried and type(map) == "table" and type(map.row_add) == "function" then
            map_state.tried = true
            local okr, row, whyr = pcall(map.row_add, "Parq", { label = "Parq", image = "vise_parq/assets/vise_parq_map.png", glyph = true })
            if okr and type(row) == "number" and row ~= 0 then
                map_state.row = row
            else
                log("map row not made (" .. tostring(if okr then whyr else row) .. ")")
            end
        end
        if type(map) == "table" and type(map.sprite_add) == "function" and type(map.style_add) == "function" then
            local ok, sp, why = pcall(map.sprite_add, "parq_" .. kind, { image = k.image, shape = k.image, rim = 0, fit = "contain", ground = 0x0C0C0E }) -- its own outline: no plate behind it
            if ok and type(sp) == "number" and sp ~= 0 then
                k.sprite = sp
                local ok2, st, why2 = pcall(map.style_add, "parq_bay_" .. kind, { parent = 0xD5287ECC, sprite = sp, category = map_state.row })
                if ok2 and type(st) == "number" and st ~= 0 then
                    k.style = st
                else
                    log("own blip style not made (" .. tostring(if ok2 then why2 else st) .. ")")
                end
            else
                log("own blip picture not made (" .. tostring(if ok then why else sp) .. ")")
            end
        end
    end
    return k.style or 0xD5287ECC
end
today.pin_style = function(): number
    return blip_style("sale")
end

local function blip_drop(at: Blip)
    if not blip_there(at) then
        return
    end
    local b = buffer.create(4)
    buffer.writei32(b, 0, at.id)
    local ok = call("MAP::REMOVE_BLIP", "buf->", b)
    if not (ok and buffer.readi32(b, 0) == 0) then
        table.insert(blips_dead, { at = at, tries = 0 }) -- the game lets only the script that made it remove it: again later
    end
end

local function blips_clear()
    for k, bl in bay_blips do
        blip_drop(bl.at)
        bay_blips[k] = nil
    end
end

local function markers_update(ped: string)
    marker_list = {}
    for i = #blips_dead, 1, -1 do
        local d = blips_dead[i]
        local gone = not blip_there(d.at)
        if not gone then
            local b = buffer.create(4)
            buffer.writei32(b, 0, d.at.id)
            local ok = call("MAP::REMOVE_BLIP", "buf->", b)
            gone = ok and buffer.readi32(b, 0) == 0
        end
        d.tries += 1
        if gone or d.tries > 40 then
            table.remove(blips_dead, i)
        end
    end
    local want: { [string]: { b: Core.Bay, kind: string } } = {}
    if SETTINGS.markers and in_park ~= nil then
        local x, y, z = coords(ped)
        if x then
            local list = {}
            local function consider(b: Core.Bay, kind: string)
                local d = math.sqrt((b.x - x) ^ 2 + (b.y - (y :: number)) ^ 2)
                if d < 40 and math.abs(b.z - (z :: number)) < 2.5 then
                    table.insert(list, { b = b, d = d, kind = kind })
                end
            end
            for k in offers(in_park) do
                consider(Core.bay(k) :: Core.Bay, "sale")
            end
            for k in owned do
                local b = Core.bay(k)
                if b and b.park == in_park then
                    consider(b, "mine")
                end
            end
            table.sort(list, function(a, c)
                return a.d < c.d
            end)
            for i = 1, math.min(#list, 16) do
                want[list[i].b.key] = { b = list[i].b, kind = list[i].kind }
                table.insert(marker_list, list[i].b)
            end
        end
    end
    for k, bl in bay_blips do
        if want[k] == nil or want[k].kind ~= bl.kind or not blip_there(bl.at) then
            blip_drop(bl.at)
            bay_blips[k] = nil
        end
    end
    for k, w in want do
        if bay_blips[k] == nil then
            local b = w.b
            local ok, id = call("MAP::BLIP_ADD_FOR_COORDS", "u32,v3->i32", blip_style(w.kind), b.x, b.y, b.z + 0.1)
            if ok and type(id) == "number" and id ~= 0 then
                bay_blips[k] = { at = { id = id, x = b.x, y = b.y, z = b.z + 0.1 }, kind = w.kind }
            else
                log_once("blipfail", "the bay blip was not made (" .. tostring(id) .. ")")
            end
        end
    end
end

local render_id_default: number? = nil
local function screen_size(): (number, number)
    local bw, bh = buffer.create(8), buffer.create(8)
    local ok = call("GRAPHICS::GET_ACTUAL_SCREEN_RESOLUTION", "buf,buf->", bw, bh)
    if ok then
        local w, h = buffer.readi32(bw, 0), buffer.readi32(bh, 0)
        if w >= 320 and h >= 200 and w <= 16384 and h <= 16384 then
            return w, h
        end
    end
    return 1920, 1080
end

local function draw_step(dt: number)
    if not app_open and (Draw :: any).state.backend ~= nil then
        return
    end
    app.frame_dt = dt
    Draw.begin_frame(dt)
    local sw, sh = screen_size()
    Draw.set_screen(sw, sh)
    if app_open and phone_attach() then
        if render_id_default == nil then
            local ok, id = call("HUD::GET_DEFAULT_SCRIPT_RENDERTARGET_RENDER_ID", "->i32")
            render_id_default = if ok and type(id) == "number" then id else 0
        end
        Draw.set_screen(RT_W, RT_H)
        call("HUD::SET_TEXT_RENDER_ID", "i32->", phone.rt)
        local ok, err = pcall(draw_page, 0, 0, Draw.width(), 1080)
        call("HUD::SET_TEXT_RENDER_ID", "i32->", render_id_default)
        if ok and phone.on == nil then
            phone.warm += 1
        end
        Draw.set_screen(sw, sh)
        if not ok then
            log_once("draw", "drawing the app failed: " .. tostring(err))
        end
    end
    Draw.end_frame()
end

-- ------------------------------------------------------------------ tick

local turns = { shown = 0, rebuild = 0.0 } -- which sign is worked on this tick; when the open page is built again
vise.on_tick(function(dt: number)
    if type(dt) ~= "number" or dt ~= dt or dt < 0 then
        return
    end
    clock += dt
    if not vise.native.available() then
        return
    end
    local ped = player_ped()
    if ped == nil then
        return
    end
    slot_step()
    -- the car parks' bays and what is for sale there are worked out a few a tick after a load, not all at once: VISE
    -- stops a script that does too much in one tick. Until then nothing below asks for all of them.
    local was_ready = foreign.ready
    foreign.ready = Core.prepare(sv.seed, 3)
    if foreign.ready and not was_ready then
        summary_at, turns.rebuild = -1e9, 0
    end
    language_step(dt)
    paying_step()
    route_step(ped)
    app_step()
    world_timer += dt
    if world_timer >= 0.5 and foreign.ready then
        world_timer = 0
        world_step(ped)
        markers_update(ped)
    end
    -- one sign a tick
    local keys = {}
    for k in shown do
        table.insert(keys, k)
    end
    if #keys > 0 then
        turns.shown = turns.shown % #keys + 1
        shown_step(shown[keys[turns.shown]])
    end
    -- the open page follows what changed (money, a car parked)
    if app_open then
        turns.rebuild -= dt
        if turns.rebuild <= 0 then
            turns.rebuild = 1
            build_rows()
            fix_sel()
        end
    end
    draw_step(dt)
    if dirty then
        save_timer += dt
        if save_timer > 2 then
            save_timer = 0
            write_save()
        end
    end
end)

vise.on_unload(function(reason: string)
    if dirty then
        write_save()
    end
    if reason ~= "shutdown" then
        phone_detach()
        blips_clear()
        local map = if type(vise.gameui) == "table" then (vise.gameui :: any).map else nil
        if type(map) == "table" then
            for _, k in blip_kinds do
                if k.style then
                    pcall(map.style_remove, k.style)
                end
                if k.sprite then
                    pcall(map.sprite_remove, k.sprite)
                end
            end
            if map_state.row then
                pcall(map.row_remove, map_state.row)
            end
        end
        world_reset()
        route_stop()
        if app_id then
            pcall(vise.gameui.phone.app_remove, app_id)
        end
    end
end)

log(string.format("%s loaded: %d car parks", VERSION, #Core.PARKS))
