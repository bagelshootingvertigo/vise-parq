// vise-plate 0.2.2 (TEST): reads a car's own number plate for our parking sign: its text and which plate type
// (pictures) it has. Title 1.0.2.1 (game_scarlett_master.exe) only.
//
// The game keeps a car's plate in the car's draw data: c16(entity) -> owner (tagged) -> shader instance;
// GetPlateData (0x37D880) finds the plate data, GetPlateText (0x12941F0) its text; at +0x10..+0x2F it names the
// four plate pictures (font, background, font normal, background normal) by the keys of the game's plate list.
//
// Scripts ask over VISE's event bus: "vise-plate:copy" { veh = handle hex } and get
// "vise-plate:copied" { ok, why, text, keys, veh } back (keys: the four picture keys, comma separated; veh: the
// car asked about, as asked, so a script can tell its answer from another script's; since 0.2.1).

#include <vise.hpp>

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

namespace {

constexpr const char* kPluginName = "vise-plate";
constexpr const char* kPluginVersion = "0.2.2";

constexpr DWORD kImageSize = 0x0B06D000u;
constexpr DWORD kTimestamp = 0x6AF783D4u;
constexpr uintptr_t kRvaResolveAny = 0x007BA630u; // entity address of any script handle (VISE scarlett_runtime)
constexpr uintptr_t kRvaResolve = 0x00D35050u;    // entity address of a script handle (16 bytes)
constexpr uintptr_t kRvaC16 = 0x04EC8C40u;        // a car's draw component of its entity id
constexpr uintptr_t kRvaPlateData = 0x0037D880u;  // CPlateData* of a draw data owner
constexpr uintptr_t kRvaPlateText = 0x012941F0u;  // its letters as text
constexpr uintptr_t kRvaApplyPlate = 0x03D3B2B0u; // (owner, CPlateData*): onto every plate shader of the owner

struct Accessor {
    int type;
    int column;
    uint32_t rva;
};
constexpr Accessor kAccessors[] = {
#include "accessors.inc"
};

bool read_bytes(uintptr_t addr, void* dst, std::size_t len) noexcept
{
    if (addr < 0x10000u)
        return false;
    __try {
        std::memcpy(dst, reinterpret_cast<const void*>(addr), len);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

template <class T> bool rd(uintptr_t addr, T& out) noexcept { return read_bytes(addr, &out, sizeof(T)); }

bool is_build(uintptr_t base) noexcept
{
    IMAGE_DOS_HEADER dos{};
    if (!read_bytes(base, &dos, sizeof(dos)) || dos.e_magic != IMAGE_DOS_SIGNATURE || dos.e_lfanew < 0 ||
        dos.e_lfanew > 0x1000)
        return false;
    IMAGE_NT_HEADERS64 nt{};
    if (!read_bytes(base + static_cast<uintptr_t>(dos.e_lfanew), &nt, sizeof(nt)))
        return false;
    return nt.Signature == IMAGE_NT_SIGNATURE && nt.OptionalHeader.SizeOfImage == kImageSize &&
           nt.FileHeader.TimeDateStamp == kTimestamp;
}

uintptr_t game_base() noexcept
{
    static uintptr_t cached = 0;
    if (cached != 0)
        return cached;
    uintptr_t cursor = 0x10000u;
    MEMORY_BASIC_INFORMATION mbi{};
    while (::VirtualQuery(reinterpret_cast<const void*>(cursor), &mbi, sizeof(mbi)) != 0) {
        const auto base = reinterpret_cast<uintptr_t>(mbi.BaseAddress);
        const auto next = base + mbi.RegionSize;
        if (mbi.State == MEM_COMMIT && mbi.AllocationBase == mbi.BaseAddress &&
            (mbi.Protect & (PAGE_GUARD | PAGE_NOACCESS)) == 0 && is_build(base)) {
            cached = base;
            return base;
        }
        if (next <= cursor)
            break;
        cursor = next;
    }
    return 0;
}

// --------------------------------------------------------------------- guarded calls into the game

uintptr_t resolve(uintptr_t base, const uint8_t* handle, uintptr_t rva = kRvaResolve) noexcept
{
    alignas(16) uint8_t h[16];
    std::memcpy(h, handle, 16);
    __try {
        return reinterpret_cast<uintptr_t (*)(const void*)>(base + rva)(h);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 0;
    }
}

uintptr_t component(uintptr_t base, uint32_t rva, uint32_t entity) noexcept
{
    __try {
        return reinterpret_cast<uintptr_t (*)(uint32_t)>(base + rva)(entity);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 0;
    }
}

uintptr_t plate_data(uintptr_t base, uintptr_t owner) noexcept
{
    __try {
        return reinterpret_cast<uintptr_t (*)(void*)>(base + kRvaPlateData)(reinterpret_cast<void*>(owner));
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 0;
    }
}

bool plate_text(uintptr_t base, uintptr_t data, char out[9]) noexcept
{
    __try {
        const char* t = reinterpret_cast<const char* (*)(void*)>(base + kRvaPlateText)(reinterpret_cast<void*>(data));
        if (t == nullptr)
            return false;
        std::memcpy(out, t, 8);
        out[8] = 0;
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

bool apply_plate(uintptr_t base, uintptr_t owner, uintptr_t data) noexcept
{
    __try {
        reinterpret_cast<void (*)(void*, void*)>(base + kRvaApplyPlate)(reinterpret_cast<void*>(owner),
                                                                        reinterpret_cast<void*>(data));
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

// --------------------------------------------------------------------- event bus (VISE ABI 1.3+)

using event_fn = void(VISE_CALL*)(void* user, vise_str_view_t name, vise_str_view_t payload_json);
struct HostEvents {
    vise_status_t(VISE_CALL* is_menu_open)(void*, int32_t*);
    vise_status_t(VISE_CALL* target_image)(void*, void*);
    vise_status_t(VISE_CALL* subscribe_event)(void*, vise_str_view_t, event_fn, void*, vise_handle_t*);
    vise_status_t(VISE_CALL* unsubscribe_event)(void*, vise_handle_t);
    vise_status_t(VISE_CALL* emit_event)(void*, vise_str_view_t, vise_str_view_t, uint32_t);
};
constexpr uint32_t kEmitDeferred = 1u;
const char* const kEvCopy = "vise-plate:copy";
const char* const kEvCopied = "vise-plate:copied";

struct State {
    vise::Host host{nullptr};
    const HostEvents* ev = nullptr;
    vise_handle_t sub{};
};
State g;

void log_info(const std::string& msg)
{
    if (g.host)
        g.host.log(VISE_LOG_INFO, std::string(kPluginName) + ": " + msg);
}

std::string hx(uintptr_t v)
{
    char b[24];
    std::snprintf(b, sizeof(b), "0x%llX", static_cast<unsigned long long>(v));
    return b;
}

const HostEvents* events_of(const vise_host_api_v1* host)
{
    // the host's is_menu_open .. emit_event, in this order inside vise_host_api_v1 (ABI 1.3 and newer)
    if (host == nullptr || host->abi_minor < 3 || host->size < offsetof(vise_host_api_v1, emit_event) + sizeof(void*))
        return nullptr;
    static_assert(offsetof(vise_host_api_v1, emit_event) - offsetof(vise_host_api_v1, is_menu_open) == 4 * sizeof(void*));
    const auto* ev = reinterpret_cast<const HostEvents*>(&host->is_menu_open);
    return (ev->subscribe_event && ev->unsubscribe_event && ev->emit_event) ? ev : nullptr;
}

void emit(const char* name, const std::string& json)
{
    if (g.ev == nullptr)
        return;
    const vise_str_view_t n{ name, std::strlen(name) };
    const vise_str_view_t p{ json.data(), json.size() };
    g.ev->emit_event(g.host.get()->ctx, n, p, kEmitDeferred);
}

bool field(const std::string& text, const char* name, std::string& out)
{
    const std::string key = std::string("\"") + name + "\"";
    auto at = text.find(key);
    if (at == std::string::npos)
        return false;
    at = text.find(':', at + key.size());
    if (at == std::string::npos)
        return false;
    ++at;
    while (at < text.size() && (text[at] == ' ' || text[at] == '"'))
        ++at;
    auto end = at;
    while (end < text.size() && text[end] != '"' && text[end] != ',' && text[end] != '}' && text[end] != ' ')
        ++end;
    out = text.substr(at, end - at);
    return !out.empty();
}

bool hex16(const std::string& s, uint8_t* out)
{
    if (s.size() != 32)
        return false;
    for (int i = 0; i < 16; ++i) {
        char two[3] = { s[2 * i], s[2 * i + 1], 0 };
        char* end = nullptr;
        const long v = std::strtol(two, &end, 16);
        if (end != two + 2)
            return false;
        out[i] = static_cast<uint8_t>(v);
    }
    return true;
}

// What a draw data owner looks like: its class (vtable) and its shader instance's plate shader groups.
std::string describe_owner(uintptr_t owner)
{
    const uintptr_t o = owner & ~uintptr_t{ 0xF };
    uintptr_t vt = 0, inst = 0, groups = 0;
    uint32_t n = 0;
    rd(o, vt);
    rd(o + 0x28, inst);
    std::string s = "owner " + hx(owner) + " class " + hx(vt) + " inst " + hx(inst);
    if (inst && rd(inst + 0x854, n) && rd(inst + 0x858, groups)) {
        s += " groups " + std::to_string(n);
        if (n <= 64) {
            for (uint32_t i = 0; i < n; ++i) {
                uintptr_t gp = 0;
                uint16_t flags = 0;
                uint32_t items = 0;
                if (rd(groups + 8 * i, gp) && gp && rd(gp + 0x9A, flags) && rd(gp + 0x14, items))
                    s += " [" + std::to_string(i) + ": flags " + hx(flags) + ", items " + std::to_string(items) + "]";
            }
        }
    }
    return s;
}

// Logs len bytes at addr as hex lines of 32 bytes (what can be read).
void dump(const std::string& what, uintptr_t addr, std::size_t len)
{
    for (std::size_t o = 0; o < len; o += 32) {
        uint8_t b[32];
        if (!read_bytes(addr + o, b, sizeof(b))) {
            log_info(what + " +" + hx(o) + ": unreadable");
            return;
        }
        char line[160];
        int n = std::snprintf(line, sizeof(line), "%s +%03zX:", what.c_str(), o);
        for (int i = 0; i < 32 && n < static_cast<int>(sizeof(line)) - 4; ++i)
            n += std::snprintf(line + n, sizeof(line) - n, "%s%02X", (i % 8) ? "" : " ", b[i]);
        if (g.host)
            g.host.log(VISE_LOG_INFO, std::string(kPluginName) + ": " + line);
    }
}

// The car's plate shader item (the group with flags 0x200) and its plate data, once per car: what the game
// hands the plate shaders, to compare with our object.
void dump_car_plate(uintptr_t owner, uintptr_t plate)
{
    static uintptr_t done = 0;
    if (done == owner)
        return;
    done = owner;
    const uintptr_t o = owner & ~uintptr_t{ 0xF };
    uintptr_t inst = 0, groups = 0;
    uint32_t n = 0;
    if (!rd(o + 0x28, inst) || !rd(inst + 0x854, n) || !rd(inst + 0x858, groups) || n > 64)
        return;
    for (uint32_t i = 0; i < n; ++i) {
        uintptr_t gp = 0, item = 0, vt = 0;
        uint16_t flags = 0;
        if (!rd(groups + 8 * i, gp) || !gp || !rd(gp + 0x9A, flags) || !(flags & 0x200))
            continue;
        dump("car plate group", gp, 0xC0);
        if (rd(gp + 0x18, item) && item) {
            rd(item, vt);
            log_info("car plate item " + hx(item) + " class " + hx(vt));
            dump("car plate item", item, 0x280);
        }
    }
    dump("car plate data", plate, 0x100);
}

constexpr uintptr_t kRvaPlateTexture = 0x002E7220u; // (u32 set, u64 hash) -> texture, as 0x52E5430 resolves the plate's

uintptr_t plate_texture(uintptr_t base, uint32_t set, uint64_t hash) noexcept
{
    __try {
        return reinterpret_cast<uintptr_t (*)(uint32_t, uint64_t)>(base + kRvaPlateTexture)(set, hash);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 0;
    }
}

// Logs the readable texts any of the first n pointers of an object point to (names of textures and the like).
void strings_of(const std::string& what, uintptr_t obj, int n)
{
    for (int i = 0; i < n; ++i) {
        uintptr_t p = 0;
        char t[64] = {};
        if (!rd(obj + 8 * i, p) || p < 0x10000 || !read_bytes(p, t, sizeof(t) - 1))
            continue;
        int len = 0;
        while (len < 63 && t[len] >= 0x20 && t[len] < 0x7F)
            ++len;
        if (len >= 4 && t[len] == 0)
            log_info(what + " +" + hx(8u * i) + " -> '" + std::string(t, len) + "'");
    }
}

// The plate's four pictures (as the game resolves them) and its font: what they are called and how big.
void dump_plate_pictures(uintptr_t base, uintptr_t plate)
{
    static uintptr_t done = 0;
    if (done == plate)
        return;
    done = plate;
    uint32_t set = 0;
    rd(plate + 8, set);
    for (int i = 0; i < 4; ++i) {
        uint64_t h = 0;
        rd(plate + 0x10 + 8 * i, h);
        const uintptr_t tex = plate_texture(base, set, h);
        log_info("plate picture " + std::to_string(i) + " hash " + hx(h) + " set " + hx(set) + " -> " + hx(tex));
        if (tex) {
            dump("plate picture " + std::to_string(i), tex, 0x80);
            strings_of("plate picture " + std::to_string(i), tex, 16);
            uintptr_t inner = 0;
            if (rd(tex + 0x28, inner) && inner) {
                dump("plate picture " + std::to_string(i) + " inner", inner, 0x60);
                strings_of("plate picture " + std::to_string(i) + " inner", inner, 12);
            }
        }
    }
    uintptr_t font = 0, meta = 0;
    if (rd(plate + 0x88, font) && font) {
        dump("plate font", font, 0x60);
        strings_of("plate font", font, 12);
        if (rd(font + 0x10, meta) && meta) {
            dump("plate font meta", meta, 0x80);
            strings_of("plate font meta", meta, 16);
        }
    }
    for (uintptr_t at : { uintptr_t{ 0x68 }, uintptr_t{ 0x70 } }) {
        uintptr_t t = 0;
        if (rd(plate + at, t) && t) {
            dump("plate +" + hx(at) + " object", t, 0x60);
            strings_of("plate +" + hx(at) + " object", t, 12);
        }
    }
}

struct Result {
    bool ok = false;
    std::string why;
    char text[9]{};
    std::string keys; // the plate's four picture keys as the game's plate list writes them (font, background, font normal, background normal)
};

// The u64 as the plate list (and the model's texture records) write it: the logged bytes the other way round.
std::string list_hex(uint64_t v)
{
    uint64_t s = 0;
    for (int i = 0; i < 8; ++i)
        s = (s << 8) | ((v >> (8 * i)) & 0xFF);
    char b[17];
    std::snprintf(b, sizeof(b), "%016llX", static_cast<unsigned long long>(s));
    return b;
}

// Reads the car's plate: its text and which pictures (plate type) it has.
Result read_plate(const uint8_t* veh_h)
{
    Result r;
    const uintptr_t base = game_base();
    if (base == 0) {
        r.why = "build";
        return r;
    }
    const uintptr_t veh = resolve(base, veh_h);
    uint32_t veh_ent = 0;
    if (!veh || !rd(veh + 0x9C, veh_ent)) {
        r.why = "entity";
        log_info("car " + hx(veh) + " not found");
        return r;
    }
    const uintptr_t vc = component(base, kRvaC16, veh_ent);
    uintptr_t veh_owner = 0;
    if (!vc || !rd(vc + 8, veh_owner) || !veh_owner) {
        r.why = "car_draw";
        log_info("the car's draw data not found");
        return r;
    }
    const uintptr_t car_plate = plate_data(base, veh_owner);
    if (!car_plate || !plate_text(base, car_plate, r.text)) {
        r.why = "car_plate";
        log_info("the car has no plate data (" + hx(car_plate) + ")");
        return r;
    }
    for (int i = 0; i < 4; ++i) {
        uint64_t h = 0;
        rd(car_plate + 0x10 + 8 * i, h);
        r.keys += (i ? "," : "") + list_hex(h);
    }
    log_info(std::string("car plate '") + r.text + "' pictures " + r.keys);
    r.ok = true;
    return r;
}

void VISE_CALL on_copy(void*, vise_str_view_t, vise_str_view_t payload)
{
    const std::string text(payload.data ? payload.data : "", payload.len);
    std::string sv, so;
    uint8_t veh[16], obj[16];
    Result r;
    (void)so;
    (void)obj;
    if (!field(text, "veh", sv) || !hex16(sv, veh))
        r.why = "bad";
    else
        r = read_plate(veh);
    std::string t;
    for (char c : r.text)
        if (c >= ' ' && c <= '~' && c != '"' && c != '\\')
            t += c;
    std::string v;
    for (char c : sv)
        if ((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'))
            v += static_cast<char>(c >= 'A' && c <= 'F' ? c - 'A' + 'a' : c);
    emit(kEvCopied, std::string("{\"ok\":") + (r.ok ? "true" : "false") + ",\"why\":\"" + r.why + "\",\"text\":\"" + t + "\",\"keys\":\"" + r.keys + "\",\"veh\":\"" + v + "\"}");
}

} // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info)
{
    const vise::Host api(host);
    if (const auto status = api.check(); status != VISE_OK)
        return status;
    if (g.host)
        return VISE_ERR_ALREADY_REGISTERED;
    if (const auto status = vise::fill_info(info, kPluginName, kPluginVersion, "vise-garages"); status != VISE_OK)
        return status;
    g = State{};
    g.host = api;
    g.ev = events_of(host);
    const vise_str_view_t name{ kEvCopy, std::strlen(kEvCopy) };
    if (g.ev == nullptr || g.ev->subscribe_event(host->ctx, name, &on_copy, nullptr, &g.sub) != VISE_OK) {
        log_info(std::string("loaded ") + kPluginVersion + ", but no event bus: nothing to do");
        return VISE_OK;
    }
    log_info(std::string("loaded ") + kPluginVersion +
             (game_base() != 0 ? ", title 1.0.2.1 found" : ", game build not recognised: nothing is copied"));
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* host)
{
    if (!g.host || g.host.get() != host)
        return;
    if (g.ev && vise_handle_valid(g.sub))
        (void)g.ev->unsubscribe_event(host->ctx, g.sub);
    g = State{};
}
