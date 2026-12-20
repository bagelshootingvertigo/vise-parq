// vise-parq-garage: the bays you buy in Parq become parking spots of real garages of the game. The game then
// counts them when you register a car, keeps the cars there in its own save, offers them in its car delivery app and
// puts them out when you come to the car park. Nothing here spawns a car, saves one or draws anything.
//
// How: the game knows its properties from sorted tables (items, price bundles, awards) and a table of places that it
// reads again with every save. We add 16 garages of our own to them, each made from one of the game's two-car
// garages, give them to the player with the game's own award, and move their parking spots to the bays Parq says
// the player owns. Game build 1.0.2.1 only; on any other build it stays off.
//
// The Parq script talks to this plugin over VISE events:
//   in  "vise-parq:garages" {s = "g|slot,x,y,z,heading|...;g|..."}  the garages in use and their bays
//   in  "vise-parq:enter" {g = n}, "vise-parq:leave" {g = n}     the player came into or left a car park
//   out "vise-parq:garage" {ready, owned, taken}                      what the game has
//
// Other garage mods (ViceGarage and the like) put their garages into the same tables. The car slots of their places
// are sent as "taken" ("x,y,z;..."), so that Parq does not sell a bay another mod already uses.

#define NOMINMAX
#include <windows.h>

#include <algorithm>
#include <cmath>
#include <atomic>
#include <cstdarg>
#include <cstdint>
#include <initializer_list>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

#include "vise.h"

namespace {

constexpr const char* kName = "vise-parq-garage";
constexpr const char* kVersion = "0.3.3";

// ------------------------------------------------------------------ the game build and where things are

constexpr uint32_t kBuild = 1794606036;  // COFF timestamp of game_scarlett_master.exe 1.0.2.1
// One of the game's two-car garages: its item, award and place. Ours are copies of it.
constexpr uint32_t kLikeItem = 0x72254FB4, kLikeAward = 0xB6A273E0, kLikePlace = 0x05ED16A9;
constexpr uint32_t kSlotItem = 0x87D55CDE;  // the item that holds the garage's car slots
// Ours: + garage number. They are in people's saves: never change them.
constexpr uint32_t kItem = 0x5D0F1000, kAward = 0x5D0F1100, kPlace = 0x5D0F1200;
constexpr int kGarages = 16;  // car parks the player can have bays in
constexpr int kSpots = 20;    // bays per car park: the game's cars already fit 20 car slots
// The map area our places use (one the game's own places of this kind have), and that area's id.
constexpr uint32_t kLikeZone = 0x06242333, kZone = 0x44379F32, kZoneArea = 0x7664F198;
constexpr int32_t kOwners[] = {-1073741822, -1073741821};  // the two characters

struct Table {
    const char* name;
    uint32_t global, rows, count, stride, like, ours;
    int expect;
    bool inPlace;  // the global is {rows, count} itself; otherwise it points at an object that holds them
};
constexpr Table kTables[] = {
    {"items", 0xABB75A0, 0x58, 0x60, 0x68, kLikeItem, kItem, 27114, false},
    {"price bundles", 0xABB9AA8, 0x18, 0x20, 0x40, kLikeItem, kItem, 26696, false},
    {"awards", 0xABB81F8, 0x18, 0x20, 0x70, kLikeAward, kAward, 2388, false},
    {"places", 0x7BD5BE8, 0, 8, 0x90, kLikePlace, kPlace, 27, true},
};
constexpr int kItems = 0, kPrices = 1, kPlaces = 3;
constexpr uint32_t kList = 0x7BD5A40, kListStride = 0x40;  // the property list the game builds: {rows, u16 count}

// Functions of the game we hook, with the bytes they start with in 1.0.2.1 (from the exe on disk).
struct HookAt {
    const char* name;
    uint32_t rva;
    uint8_t start[12];
};
constexpr HookAt kBuildList{"build list", 0x1EC5750, {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53}};
constexpr HookAt kFreePlaces{"free places", 0x2B214B0, {0x41, 0x56, 0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x28, 0x0F, 0xB7, 0x81}};
constexpr HookAt kExitPlaces{"exit places", 0x2ABFE80, {0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x20, 0x0F, 0xB7, 0x05, 0x64, 0x5D}};
constexpr HookAt kFindPlace{"find place", 0x2B219D0, {0x56, 0x0F, 0xB7, 0x15, 0x70, 0x40, 0x0B, 0x05, 0x48, 0x85, 0xD2, 0x74}};
constexpr HookAt kFreeSpots{"free spots", 0x2B21DA0, {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53}};
constexpr HookAt kPickSpot{"pick spot", 0x2B22FA0, {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53}};
constexpr HookAt kNoteTaken{"note taken", 0x2B231F0, {0x41, 0x8B, 0x40, 0x28, 0x3B, 0x01, 0x75, 0x17, 0x48, 0x8B, 0x41, 0x08}};
constexpr HookAt kEnter{"enter", 0x2B04760, {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53}};
constexpr HookAt kLeave{"leave", 0x2B05CB0, {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53}};
// Where the game works out which places of one of its car parks get a parked car (when it loads the car park and
// later): +0x70 the car park's middle, +0x10C how full it should be instead of what its kind says.
constexpr HookAt kFill{"fill car park", 0x4EA2E10, {0x56, 0x48, 0x83, 0xEC, 0x20, 0x48, 0x89, 0xCE, 0xE8, 0x33, 0x00, 0x00}};

// A place, as the game's lookup returns it (the table row without its 8-byte key): its points at +0x50, their count
// at +0x58. A point is 0x40 bytes: +0 name, +0x10 x y z x, +0x20 heading (radians).
constexpr int kPlaceSize = 0x88, kPoints = 0x50, kPointCount = 0x58, kPoint = 0x40;
constexpr int kRoom = 15;  // the game lists a garage's spots in lists with room for 15 and never checks

// ------------------------------------------------------------------ small things

const vise_host_api_v1* g_host = nullptr;
uint8_t* g_base = nullptr;

void say(const char* fmt, ...)
{
    char b[600];
    int n = std::snprintf(b, sizeof(b), "%s: ", kName);
    va_list a;
    va_start(a, fmt);
    std::vsnprintf(b + n, sizeof(b) - n, fmt, a);
    va_end(a);
    if (g_host)
        g_host->log(g_host->ctx, VISE_LOG_INFO, vise_str_view_t{b, std::strlen(b)});
}

bool copy(void* d, const void* s, size_t n)
{
    __try {
        std::memcpy(d, s, n);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}
uint8_t* memory(size_t n)  // never freed: the game may still read what it points to
{
    return static_cast<uint8_t*>(VirtualAlloc(nullptr, n, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE));
}
template <class T> T& at(uint8_t* p) { return *reinterpret_cast<T*>(p); }
template <class T> T get(const uint8_t* p) { T v; std::memcpy(&v, p, sizeof(T)); return v; }

uint32_t joaat(const char* s)
{
    uint32_t h = 0;
    for (; *s; s++) {
        h += static_cast<uint8_t>(*s);
        h += h << 10;
        h ^= h >> 6;
    }
    h += h << 3;
    h ^= h >> 11;
    return h + (h << 15);
}
uint32_t slotName(int i)  // the game's car slots are "slotid_vehicle_0" .. "_19"
{
    char b[32];
    std::snprintf(b, sizeof(b), "slotid_vehicle_%d", i);
    return joaat(b);
}
bool isSlot(uint32_t name)
{
    for (int i = 0; i < kSpots; i++)
        if (slotName(i) == name)
            return true;
    return false;
}

// {pointer, u16 count, u16 room}: a reader in between sees the new list with the old count, so it grows first and
// shrinks last.
void setList(uint8_t* where, void* list, int n)
{
    const uint16_t was = get<uint16_t>(where + 8);
    const LONG both = static_cast<LONG>(static_cast<uint32_t>(n) | static_cast<uint32_t>(n) << 16);
    if (n < was)
        InterlockedExchange(&at<LONG>(where + 8), both);
    InterlockedExchange64(&at<LONG64>(where), reinterpret_cast<LONG64>(list));
    if (n >= was)
        InterlockedExchange(&at<LONG>(where + 8), both);
}

// ------------------------------------------------------------------ rows in the game's sorted tables

uint8_t* g_rows[4];          // our longer tables, as they are in the game
uint8_t* g_placesWere;       // the game's own places while ours are in
LONG g_placesWereN;
int g_placeRows;  // rows in our places table
std::atomic<bool> g_ready{false};
std::atomic<int> g_loads{0};
std::mutex g_placeLock;

uint8_t* holder(const Table& t)
{
    uint8_t* h = g_base + t.global;
    return t.inPlace || copy(&h, h, 8) ? h : nullptr;
}
bool ours(int i)
{
    uint8_t *h = holder(kTables[i]), *rows = nullptr;
    return g_rows[i] && h && copy(&rows, h + kTables[i].rows, 8) && rows == g_rows[i];
}

struct Where {
    int like = -1, at = 0, present = 0;
    bool sorted = true;
};
Where where(const uint8_t* rows, int n, uint32_t stride, uint32_t like, uint32_t key)
{
    Where w;
    w.at = n;
    uint32_t before = 0;
    for (int i = 0; i < n; i++) {
        const uint32_t k = get<uint32_t>(rows + size_t(i) * stride);
        if (i && k <= before)
            w.sorted = false;
        before = k;
        if (k - key < static_cast<uint32_t>(kGarages))
            w.present++;
        if (k == like)
            w.like = i;
        if (k > key && w.at == n)
            w.at = i;
    }
    return w;
}

int swapKeys(uint8_t* p, size_t bytes, uint32_t g)
{
    const uint32_t from[] = {kLikeItem, kLikeAward, kLikePlace}, to[] = {kItem + g, kAward + g, kPlace + g};
    int n = 0;
    for (size_t o = 0; o + 4 <= bytes; o += 4)
        for (int i = 0; i < 3; i++)
            if (get<uint32_t>(p + o) == from[i]) {
                at<uint32_t>(p + o) = to[i];
                n++;
                break;
            }
    return n;
}
// Our keys instead of the copied garage's, also in the one-entry lists {pointer, 1, 1} the row points to (copied, so
// the game's own stay as they are).
void rekey(uint8_t* row, uint32_t stride, uint32_t g)
{
    swapKeys(row, stride, g);
    for (uint32_t o = 8; o + 16 <= stride; o += 8) {
        const uint64_t p = get<uint64_t>(row + o);
        if (p < 0x10000 || (p & 7) || get<uint32_t>(row + o + 8) != 0x00010001)
            continue;
        uint8_t* c = memory(0x1000);
        if (c && copy(c, reinterpret_cast<void*>(p), 0x80) && swapKeys(c, 0x10, g))
            at<uint64_t>(row + o) = reinterpret_cast<uint64_t>(c);
    }
}

// The copied garage's points: its first parking spot (the pattern for ours) and its other points (the way in, the
// sign...), kept with where they were from that spot.
uint8_t g_spotLike[kPoint];
std::vector<std::vector<uint8_t>> g_others;
float g_likeAt[3];

// What each of our garages has now: its points, in memory the game may keep reading.
struct Garage {
    uint8_t* points = nullptr;
    int count = 0;
};
Garage g_garages[kGarages];

uint8_t* pointsFor(int g, const std::vector<float>& bays, int* n)  // bays: slot, x, y, z, heading per bay
{
    const int nb = static_cast<int>(bays.size() / 5);
    const int total = nb + static_cast<int>(g_others.size());
    uint8_t* p = memory(size_t(std::max(total, 1)) * kPoint);
    if (!p)
        return nullptr;
    auto put = [](uint8_t* q, float x, float y, float z) {
        at<float>(q + 0x10) = at<float>(q + 0x1C) = x;
        at<float>(q + 0x14) = y;
        at<float>(q + 0x18) = z;
    };
    for (int i = 0; i < nb; i++) {
        uint8_t* q = p + size_t(i) * kPoint;
        std::memcpy(q, g_spotLike, kPoint);
        at<uint32_t>(q) = slotName(static_cast<int>(bays[i * 5]));
        put(q, bays[i * 5 + 1], bays[i * 5 + 2], bays[i * 5 + 3]);
        at<float>(q + 0x20) = bays[i * 5 + 4];
    }
    // The other points move along with the first bay (or stay where the copied garage has them, without bays).
    for (size_t i = 0; i < g_others.size(); i++) {
        uint8_t* q = p + size_t(nb + i) * kPoint;
        std::memcpy(q, g_others[i].data(), kPoint);
        const float x = get<float>(q + 0x10), y = get<float>(q + 0x14), z = get<float>(q + 0x18);
        if (nb && (x != 0 || y != 0))
            put(q, x - g_likeAt[0] + bays[1], y - g_likeAt[1] + bays[2], z - g_likeAt[2] + bays[3]);
    }
    (void)g;
    *n = total;
    return p;
}

// Our place rows: the zone swapped to the area our places share, and only the copied garage's other points until
// Parq says where the bays are.
bool placeRow(uint8_t* row, int g)
{
    const uint16_t c = get<uint16_t>(row + 0x60);
    static uint8_t old[32 * kPoint];
    if (!c || c > 32 || !copy(old, reinterpret_cast<void*>(get<uint64_t>(row + 0x58)), size_t(c) * kPoint))
        return false;
    if (g == 0) {
        g_others.clear();
        bool have = false;
        for (int i = 0; i < c; i++) {
            const uint8_t* o = old + i * kPoint;
            if (get<uint32_t>(o) == slotName(0)) {
                std::memcpy(g_spotLike, o, kPoint);
                std::memcpy(g_likeAt, o + 0x10, sizeof(g_likeAt));
                have = true;
            } else if (!isSlot(get<uint32_t>(o))) {
                g_others.emplace_back(o, o + kPoint);
            }
            say("copied garage point %d: name 0x%08X kind 0x%08X at %.2f %.2f %.2f", i, get<uint32_t>(o),
                get<uint32_t>(o + 0x24), get<float>(o + 0x10), get<float>(o + 0x14), get<float>(o + 0x18));
        }
        if (!have)
            return false;
    }
    uint8_t zone[0x10];
    if (get<uint16_t>(row + 0x50) != 1 || !copy(zone, reinterpret_cast<void*>(get<uint64_t>(row + 0x48)), sizeof(zone)))
        return false;
    int swapped = 0;
    for (int o = 0; o < 0x10; o += 4)
        if (get<uint32_t>(zone + o) == kLikeZone)
            at<uint32_t>(zone + o) = kZone, swapped++;
    uint8_t* z = memory(sizeof(zone));
    if (swapped != 1 || !z)
        return false;
    std::memcpy(z, zone, sizeof(zone));
    at<uint64_t>(row + 0x48) = reinterpret_cast<uint64_t>(z);
    Garage& gr = g_garages[g];
    if (!gr.points)
        gr.points = pointsFor(g, {}, &gr.count);
    if (!gr.points)
        return false;
    at<uint64_t>(row + 0x58) = reinterpret_cast<uint64_t>(gr.points);
    at<uint32_t>(row + 0x60) = static_cast<uint32_t>(gr.count | gr.count << 16);
    return true;
}

// The car slots: the garage item's layout (+0x18 {name, 1, -1} per slot) gets all 20, and so does its price entry.
struct Slot { uint32_t name, one, any; };
struct PriceSlot { uint32_t hash, name, zero, one, rest[4]; };

bool layoutSlots(uint8_t* layout)
{
    uint16_t n = 0;
    if (!copy(&n, layout + 0x20, 2) || !n)
        return false;
    if (n >= kSpots)
        return true;
    auto* s = reinterpret_cast<Slot*>(memory(kSpots * sizeof(Slot)));
    if (!s)
        return false;
    for (int i = 0; i < kSpots; i++)
        s[i] = {slotName(i), 1, 0xFFFFFFFF};
    std::sort(s, s + kSpots, [](const Slot& a, const Slot& b) { return a.name < b.name; });
    setList(layout + 0x18, s, kSpots);
    return true;
}
bool priceSlots(uint8_t* row)
{
    uint8_t* e = memory(0x30 + kSpots * sizeof(PriceSlot));
    if (!e)
        return false;
    auto* s = reinterpret_cast<PriceSlot*>(e + 0x30);
    void* list = nullptr;
    if (!copy(e, reinterpret_cast<void*>(get<uint64_t>(row + 0x20)), 0x30) || get<uint32_t>(e) != kSlotItem)
        return false;
    const uint32_t had = get<uint32_t>(e + 0x10);
    if (had >= static_cast<uint32_t>(kSpots))
        return true;  // done before
    if (had > 4 || !copy(&list, e + 0x18, 8) || !copy(s, list, had * sizeof(PriceSlot)))
        return false;
    int n = static_cast<int>(had);
    for (int i = 0; i < kSpots; i++) {
        bool there = false;
        for (uint32_t k = 0; k < had; k++)
            there |= s[k].name == slotName(i);
        if (!there)
            s[n++] = {slotName(i) ^ kSlotItem, slotName(i), 0, 1, {}};
    }
    std::sort(s, s + n, [](const PriceSlot& a, const PriceSlot& b) { return a.hash < b.hash; });
    at<uint32_t>(e + 0x10) = at<uint32_t>(e + 0x14) = static_cast<uint32_t>(n);
    at<void*>(e + 0x18) = s;
    at<void*>(row + 0x20) = e;
    return n == kSpots;
}
bool moreSlots(int i, uint8_t* rows, int n, uint32_t stride)
{
    int r = -1;
    for (int k = 0; k < n; k++)
        if (get<uint32_t>(rows + size_t(k) * stride) == kSlotItem)
            r = k;
    if (r < 0)
        return false;
    uint8_t* row = rows + size_t(r) * stride;
    return i == kPrices ? priceSlots(row) : layoutSlots(reinterpret_cast<uint8_t*>(get<uint64_t>(row + 8)));
}

// True when our rows are in the table, now or already.
bool add(int i)
{
    const Table& t = kTables[i];
    uint8_t *h = holder(t), *rows = nullptr;
    uint16_t n[2] = {};
    if (!h || !copy(&rows, h + t.rows, 8) || !copy(n, h + t.count, 4) || !rows || !n[0] || n[0] == 0xFFFF)
        return false;
    const size_t bytes = size_t(n[0]) * t.stride;
    std::vector<uint8_t> was(bytes);
    if (!copy(was.data(), rows, bytes))
        return false;
    Where w = where(was.data(), n[0], t.stride, t.like, t.ours);
    if (w.present == kGarages) {
        g_rows[i] = rows;  // put in before (a reload of this plugin)
        return true;
    }
    static bool told[4];
    // How many rows the game has differs between players (the add-ons it is given, the runner): what must hold is the
    // table itself, sorted by key with the garage we copy in it, and room for ours in the 16-bit count.
    const bool sane = n[0] >= t.expect / 2 && n[0] + kGarages < 0xFFFF;
    if (w.present || !w.sorted || w.like < 0 || !sane) {
        if (n[0] > (t.inPlace ? 0 : 100) && !told[i]) {  // loaded, but not the table we know
            told[i] = true;
            say("the %s table is not as expected (%d rows, %d of ours, sorted %d, garage %d)", t.name, n[0], w.present,
                w.sorted, w.like);
        }
        return false;
    }
    if (n[0] != t.expect && !told[i]) {
        told[i] = true;
        say("the %s table has %d rows (%d in the game this was made on): garages go in all the same", t.name, n[0], t.expect);
    }
    uint8_t* a = memory(bytes + kGarages * size_t(t.stride));
    if (!a)
        return false;
    std::memcpy(a, was.data(), bytes);
    if ((i == kItems || i == kPrices) && !moreSlots(i, a, n[0], t.stride)) {
        say("the %s table: the car slots could not be added", t.name);
        return false;
    }
    uint8_t like[0x90], row[0x90];
    std::memcpy(like, a + size_t(w.like) * t.stride, t.stride);
    int m = n[0];
    for (int g = 0; g < kGarages; g++) {
        std::memcpy(row, like, t.stride);
        rekey(row, t.stride, g);
        if (t.inPlace && !placeRow(row, g)) {
            say("the %s table: garage %d not made", t.name, g);
            return false;
        }
        const int pos = where(a, m, t.stride, t.like, t.ours + g).at;
        std::memmove(a + size_t(pos + 1) * t.stride, a + size_t(pos) * t.stride, size_t(m - pos) * t.stride);
        std::memcpy(a + size_t(pos) * t.stride, row, t.stride);
        m++;
    }
    if (t.inPlace) {
        g_placesWere = rows;
        std::memcpy(&g_placesWereN, n, 4);
        g_placeRows = m;
    }
    g_rows[i] = a;
    // The longer table first, then the count: a reader in between sees a good table, a few rows short.
    InterlockedExchange64(&at<LONG64>(h + t.rows), reinterpret_cast<LONG64>(a));
    InterlockedExchange(&at<LONG>(h + t.count), static_cast<LONG>(static_cast<uint32_t>(m) | static_cast<uint32_t>(m) << 16));
    return true;
}

// The game's own places back, so that it only ever frees its own memory.
void takePlacesOut()
{
    if (!g_placesWere || !ours(kPlaces))
        return;
    uint8_t* h = g_base + kTables[kPlaces].global;
    InterlockedExchange(&at<LONG>(h + 8), g_placesWereN);  // the shorter count first
    InterlockedExchange64(&at<LONG64>(h), reinterpret_cast<LONG64>(g_placesWere));
    g_placesWere = nullptr;
}

// ------------------------------------------------------------------ hooks

using Fn4 = void* (*)(void*, void*, void*, void*);
Fn4 o_build, o_free, o_exit;
void* hkBuild(void* a, void* b, void* c, void* d)
{
    uint16_t before = 0, after = 0;
    copy(&before, g_base + kList + 8, 2);
    {
        std::lock_guard<std::mutex> l(g_placeLock);
        if (!ours(kPlaces))
            add(kPlaces);
    }
    void* r = o_build(a, b, c, d);
    copy(&after, g_base + kList + 8, 2);
    if (before != after)
        g_loads++;
    return r;
}
void* hkFree(void* a, void* b, void* c, void* d)
{
    {
        std::lock_guard<std::mutex> l(g_placeLock);
        takePlacesOut();
    }
    return o_free(a, b, c, d);
}
void* hkExit(void* a, void* b, void* c, void* d)
{
    {
        std::lock_guard<std::mutex> l(g_placeLock);
        takePlacesOut();
    }
    return o_exit(a, b, c, d);
}

// A garage with more points than the game's lists have room for goes through them 15 at a time: meanwhile, on this
// thread only, the place the game looks up has just those points.
struct Part {
    alignas(16) uint8_t place[kPlaceSize];
    uint32_t id;
    const uint8_t* points;
    int count;
};
thread_local Part* t_part;

using FindPlace = uint8_t* (*)(uint32_t item);
using FreeSpots = void (*)(uint32_t item, uint32_t a, uint32_t b, void* each);
using PickSpot = uint32_t (*)(uint32_t item, uint32_t forCar, void* out);
using NoteTaken = uint32_t (*)(void* list, void* a, uint8_t* car);
FindPlace o_find;
FreeSpots o_spots;
PickSpot o_pick;
NoteTaken o_taken;

uint8_t* hkFind(uint32_t id) { return t_part && t_part->id == id ? t_part->place : o_find(id); }

template <class F> bool eachPart(uint32_t id, F f)
{
    uint8_t* place = !t_part && id - kItem < static_cast<uint32_t>(kGarages) ? o_find(id) : nullptr;
    if (!place || get<uint16_t>(place + kPointCount) <= kRoom)
        return f();
    Part part;
    std::memcpy(part.place, place, sizeof(part.place));
    part.id = id;
    const uint8_t* points = reinterpret_cast<const uint8_t*>(get<uint64_t>(place + kPoints));
    const int total = get<uint16_t>(place + kPointCount);
    for (int first = 0; first < total; first += kRoom) {
        const int n = std::min(kRoom, total - first);
        part.points = points + size_t(first) * kPoint;
        part.count = n;
        at<uint64_t>(part.place + kPoints) = reinterpret_cast<uint64_t>(part.points);
        at<uint16_t>(part.place + kPointCount) = static_cast<uint16_t>(n);
        t_part = &part;
        const bool more = f();
        t_part = nullptr;
        if (!more)
            return false;
    }
    return true;
}

// The game's callback for each spot: {what it belongs to (or none), code}. It returns false to stop.
struct Each { void* self; void* code; void* rest[2]; };
struct Relay { Each* to; bool stopped; };
uint32_t relay(Relay* r, void* spot)
{
    const uint32_t more = r->to->self ? reinterpret_cast<uint32_t (*)(void*, void*)>(r->to->code)(r->to->self, spot)
                                      : reinterpret_cast<uint32_t (*)(void*)>(r->to->code)(spot);
    if (!(more & 0xFF))
        r->stopped = true;
    return more;
}
void hkSpots(uint32_t id, uint32_t a, uint32_t b, void* each)
{
    if (t_part || id - kItem >= static_cast<uint32_t>(kGarages))
        return o_spots(id, a, b, each);
    Relay r{static_cast<Each*>(each), false};
    eachPart(id, [&] {
        Each mine = *r.to;
        mine.self = &r;
        mine.code = reinterpret_cast<void*>(&relay);
        o_spots(id, a, b, &mine);
        return !r.stopped;
    });
}
uint32_t hkPick(uint32_t id, uint32_t forCar, void* out)
{
    if (!(forCar & 0xFF) || t_part || id - kItem >= static_cast<uint32_t>(kGarages))
        return o_pick(id, forCar, out);
    uint32_t found = 0;
    eachPart(id, [&] { return !((found = o_pick(id, forCar, out)) & 0xFF); });
    return found;
}
uint32_t hkTaken(void* list, void* a, uint8_t* car)  // the car's spot at +0x0C; only this part's go in the list
{
    if (t_part) {
        bool here = false;
        for (int i = 0; i < t_part->count; i++)
            here |= get<uint32_t>(t_part->points + i * kPoint) == get<uint32_t>(car + 0x0C);
        if (!here)
            return 1;
    }
    return o_taken(list, a, car);
}

// The game's scripts put the stored cars out when they hear that the player came into a garage's place. Our garages
// are all over the map, so Parq says when, and we say it to the game the way it says it itself.
using Moved = void (*)(uint32_t place, uint32_t kind, uint32_t who, uint32_t area);
Moved o_enter, o_leave;
std::atomic<uint32_t> g_seenKind{0}, g_seenWho{0};
std::atomic<int> g_seenCount{0};
DWORD g_gameThread;
void seen(const char* what, uint32_t place, uint32_t kind, uint32_t who, uint32_t area)
{
    if (place - kPlace < static_cast<uint32_t>(kGarages))
        return;  // ours, from us
    g_seenKind = kind;
    g_seenWho = who;
    g_gameThread = GetCurrentThreadId();
    if (g_seenCount++ < 40)
        say("the game: %s place 0x%08X kind 0x%X who 0x%X area 0x%08X (thread %lu)", what, place, kind, who, area,
            GetCurrentThreadId());
}
void hkEnter(uint32_t place, uint32_t kind, uint32_t who, uint32_t area)
{
    seen("enter", place, kind, who, area);
    o_enter(place, kind, who, area);
}
void hkLeave(uint32_t place, uint32_t kind, uint32_t who, uint32_t area)
{
    seen("leave", place, kind, who, area);
    o_leave(place, kind, who, area);
}

// The bays the game must leave free of its own parked cars (yours and those for sale), from Parq: x y z each.
std::mutex g_heldLock;
std::vector<float> g_held;
constexpr float kEmptyWithin = 15.0f;  // a car park whose middle is this near one of those bays stays empty
void (*o_fill)(uint8_t* carPark);
std::atomic<int> g_fillSaid{0};
void hkFill(uint8_t* carPark)
{
    float mid[3];
    if (copy(mid, carPark + 0x70, sizeof(mid))) {
        float best = 1e9f;
        {
            std::lock_guard<std::mutex> l(g_heldLock);
            for (size_t i = 0; i + 2 < g_held.size(); i += 3) {
                const float dx = g_held[i] - mid[0], dy = g_held[i + 1] - mid[1], dz = g_held[i + 2] - mid[2];
                if (dz > -6 && dz < 6)
                    best = std::min(best, dx * dx + dy * dy);
            }
        }
        best = best < 1e8f ? std::sqrt(best) : -1;
        const bool empty = best >= 0 && best < kEmptyWithin;
        float was = 0;
        copy(&was, carPark + 0x10C, 4);
        if (empty)
            at<float>(carPark + 0x10C) = 0;
        if (best >= 0 && best < 60 && g_fillSaid++ < 60)
            say("car park at %.1f %.1f %.1f: nearest held bay %.1f m, full %.2f -> %s", mid[0], mid[1], mid[2], best,
                was, empty ? "empty" : "as it is");
    }
    o_fill(carPark);
}

std::vector<vise_handle_t> g_hooks;
bool hookOne(const HookAt& h, void* detour, void* original)
{
    vise_hook_desc_v1 d{};
    d.size = sizeof(d);
    d.target_rva = h.rva;
    d.detour = detour;
    d.original = static_cast<void**>(original);
    d.expected = h.start;
    d.expected_len = sizeof(h.start);
    vise_handle_t out{};
    vise_status_t s = VISE_ERR_UNAVAILABLE;
    for (int i = 0; i < 50 && s == VISE_ERR_UNAVAILABLE; i++) {
        s = g_host->register_hook(g_host->ctx, &d, &out);
        if (s == VISE_ERR_UNAVAILABLE)
            Sleep(20);
    }
    if (s != VISE_OK) {
        say("no hook on %s (0x%X): %s", h.name, h.rva, vise_status_name(s));
        return false;
    }
    g_hooks.push_back(out);
    return true;
}
bool hookAll()
{
    if (!hookOne(kFill, reinterpret_cast<void*>(&hkFill), &o_fill))
        say("the game's own parked cars will still come into the bays (Parq clears them)");
    auto p = [](auto* f) { return reinterpret_cast<void*>(f); };
    // the one that puts our places in comes last: never without the others
    return hookOne(kFreePlaces, p(&hkFree), &o_free) && hookOne(kExitPlaces, p(&hkExit), &o_exit) &&
           hookOne(kFindPlace, p(&hkFind), &o_find) && hookOne(kNoteTaken, p(&hkTaken), &o_taken) &&
           hookOne(kFreeSpots, p(&hkSpots), &o_spots) && hookOne(kPickSpot, p(&hkPick), &o_pick) &&
           hookOne(kEnter, p(&hkEnter), &o_enter) && hookOne(kLeave, p(&hkLeave), &o_leave) &&
           hookOne(kBuildList, p(&hkBuild), &o_build);
}
void unhookAll()
{
    for (auto it = g_hooks.rbegin(); it != g_hooks.rend(); ++it)
        g_host->unregister_hook(g_host->ctx, *it);
    g_hooks.clear();
}

// ------------------------------------------------------------------ the tables thread

std::atomic<bool> g_stop{false}, g_hooked{false};
HANDLE g_thread;

// From game start: the rows must be there before a save that holds our garages is read. Puts them back if the game
// reads its tables again.
DWORD WINAPI keepRows(void*)
{
    g_hooked = hookAll();
    if (!g_hooked) {
        unhookAll();
        say("the garages are off: the game's code is not as expected, or another mod hooks it");
        return 0;
    }
    bool said = false;
    while (!g_stop) {
        bool all = true;
        for (int i = 0; i < kPlaces; i++)
            if (!ours(i) && !add(i))
                all = false;
        g_ready = all;
        if (all && !said) {
            said = true;
            say("%d garages of %d bays are in the game's tables", kGarages, kSpots);
        }
        Sleep(all ? 50 : 5);
    }
    return 0;
}

// ------------------------------------------------------------------ natives (script thread only)

uint64_t native(uint64_t hash, std::initializer_list<uint64_t> args)
{
    vise_native_ctx_v1 c{};
    c.size = sizeof(c);
    for (uint64_t v : args)
        c.args[c.arg_count++] = v;
    if (g_host->invoke_native(g_host->ctx, hash, &c) != VISE_OK)
        return 0;
    return c.return_count ? c.returns[0] : 0;
}
uint64_t s32(int32_t v) { return static_cast<uint64_t>(static_cast<int64_t>(v)); }

bool owned(int g)
{
    for (int32_t who : kOwners)
        if (static_cast<int>(native(0x0368842118780FA2ull, {s32(who), kItem + static_cast<uint32_t>(g), 1})) > 0)
            return true;
    return false;
}

// How many of ours are in the game's property list.
int listed()
{
    uint8_t* p = nullptr;
    uint16_t n = 0;
    int known = 0;
    if (!copy(&p, g_base + kList, 8) || !copy(&n, g_base + kList + 8, 2) || !p)
        return 0;
    uint32_t r[kListStride / 4];
    for (int i = 0; i < n; i++)
        if (copy(r, p + size_t(i) * kListStride, kListStride) && r[0] - kItem < static_cast<uint32_t>(kGarages))
            known++;
    return known;
}

// The award's request has to point to two type records of the game's, found in its memory by their ids.
struct Type { uint64_t head, id, next, found; int n; };
Type g_types[] = {{0xC023ull, 0xC2C570759322BA5Bull, 0x00000C0710865695ull, 0, 0},
                  {0x101ull, 0xB28E5FA5CA551F78ull, 0x00000B122CCB9152ull, 0, 0}};
std::atomic<int> g_search{0};  // 0 not yet, 1 searching, 2 done
void searchRange(const uint64_t* p, const uint64_t* e)
{
    __try {
        for (; p + 4 <= e; p++)
            for (Type& t : g_types)
                if (p[2] == t.id && p[3] == t.next && p[1] == t.head && !p[0])
                    t.found = reinterpret_cast<uint64_t>(p), t.n++;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
    }
}
DWORD WINAPI search(void*)  // a few seconds, so not on the game's thread
{
    for (Type& t : g_types)
        t.found = 0, t.n = 0;
    MEMORY_BASIC_INFORMATION m;
    for (uint8_t* a = nullptr; VirtualQuery(a, &m, sizeof(m)) == sizeof(m);) {
        uint8_t* next = static_cast<uint8_t*>(m.BaseAddress) + m.RegionSize;
        if (m.State == MEM_COMMIT && m.Type != MEM_IMAGE && m.Protect == PAGE_READWRITE)
            searchRange(static_cast<uint64_t*>(m.BaseAddress), reinterpret_cast<uint64_t*>(next));
        if (next <= a)
            break;
        a = next;
    }
    g_search = 2;
    return 0;
}

// ------------------------------------------------------------------ what Parq says, on the script thread

std::mutex g_wantLock;
struct Want {
    bool known = false;
    bool use[kGarages] = {};
    std::vector<float> bays[kGarages];
};
Want g_want;
std::vector<int> g_moves;  // +1 + g: entered, -(1 + g): left

std::vector<std::string> split(const std::string& s, char c)
{
    std::vector<std::string> out;
    size_t a = 0;
    for (;;) {
        const size_t b = s.find(c, a);
        out.push_back(s.substr(a, b == std::string::npos ? std::string::npos : b - a));
        if (b == std::string::npos)
            return out;
        a = b + 1;
    }
}
std::string field(const std::string& json, const char* key)  // a string or number field of a flat object
{
    const std::string k = std::string("\"") + key + "\"";
    size_t p = json.find(k);
    if (p == std::string::npos || (p = json.find(':', p + k.size())) == std::string::npos)
        return "";
    p++;
    while (p < json.size() && json[p] == ' ')
        p++;
    if (p < json.size() && json[p] == '"') {
        const size_t e = json.find('"', p + 1);
        return e == std::string::npos ? "" : json.substr(p + 1, e - p - 1);
    }
    size_t e = p;
    while (e < json.size() && json[e] != ',' && json[e] != '}')
        e++;
    return json.substr(p, e - p);
}

void VISE_CALL onGarages(void*, vise_str_view_t, vise_str_view_t payload)
{
    const std::string s = field(std::string(payload.data ? payload.data : "", payload.len), "s");
    Want w;
    w.known = true;
    if (!s.empty())
        for (const std::string& g : split(s, ';')) {
            const std::vector<std::string> parts = split(g, '|');
            const int n = std::atoi(parts[0].c_str());
            if (n < 0 || n >= kGarages)
                continue;
            w.use[n] = true;
            for (size_t i = 1; i < parts.size() && w.bays[n].size() < kSpots * 5; i++) {
                const std::vector<std::string> f = split(parts[i], ',');
                const int slot = f.size() == 5 ? std::atoi(f[0].c_str()) : -1;
                if (slot < 0 || slot >= kSpots)
                    continue;
                for (int k = 0; k < 5; k++)
                    w.bays[n].push_back(static_cast<float>(std::atof(f[k].c_str())));
            }
        }
    std::lock_guard<std::mutex> l(g_wantLock);
    g_want = w;
}
void VISE_CALL onHeld(void*, vise_str_view_t, vise_str_view_t payload)
{
    const std::string s = field(std::string(payload.data ? payload.data : "", payload.len), "s");
    std::vector<float> v;
    for (const std::string& pt : split(s, ';')) {
        const std::vector<std::string> f = split(pt, ',');
        if (f.size() == 3)
            for (const std::string& x : f)
                v.push_back(static_cast<float>(std::atof(x.c_str())));
    }
    std::lock_guard<std::mutex> l(g_heldLock);
    if (v.size() != g_held.size())
        say("%d bays to keep free of the game's parked cars", static_cast<int>(v.size() / 3));
    g_held.swap(v);
}
void VISE_CALL onEnter(void*, vise_str_view_t, vise_str_view_t payload)
{
    const int g = std::atoi(field(std::string(payload.data ? payload.data : "", payload.len), "g").c_str());
    std::lock_guard<std::mutex> l(g_wantLock);
    if (g >= 0 && g < kGarages)
        g_moves.push_back(1 + g);
}
void VISE_CALL onLeave(void*, vise_str_view_t, vise_str_view_t payload)
{
    const int g = std::atoi(field(std::string(payload.data ? payload.data : "", payload.len), "g").c_str());
    std::lock_guard<std::mutex> l(g_wantLock);
    if (g >= 0 && g < kGarages)
        g_moves.push_back(-(1 + g));
}

void emit(const std::string& json)
{
    static const char name[] = "vise-parq:garage";
    g_host->emit_event(g_host->ctx, vise_str_view_t{name, sizeof(name) - 1}, vise_str_view_t{json.data(), json.size()},
                       VISE_EVENT_EMIT_DEFERRED);
}

// Our points into the game: our own row (read with every save) and the place the game has now.
void movePoints(int g, const std::vector<float>& bays)
{
    int n = 0;
    uint8_t* p = pointsFor(g, bays, &n);
    if (!p)
        return;
    std::lock_guard<std::mutex> l(g_placeLock);
    g_garages[g].points = p;
    g_garages[g].count = n;
    if (g_rows[kPlaces]) {
        for (int i = 0; i < g_placeRows; i++) {
            uint8_t* row = g_rows[kPlaces] + size_t(i) * 0x90;
            if (get<uint32_t>(row) == kPlace + static_cast<uint32_t>(g))
                setList(row + 0x58, p, n);
        }
    }
    uint8_t* live = o_find ? o_find(kItem + static_cast<uint32_t>(g)) : nullptr;
    if (live)
        setList(live + kPoints, p, n);
    say("garage %d: %d bays (%d points), the game's place %s", g, static_cast<int>(bays.size() / 5), n,
        live ? "moved too" : "not there yet");
}

struct Tick {
    double wait = 0;
    int loads = -1;
    double since = 0;      // how long our garages have been known to the game, playing
    int giving = -1;       // the garage being given, or -1
    double givingFor = 0;
    bool gaveUp[kGarages] = {};
    std::string said;
    std::vector<float> placed[kGarages];
    bool placedOnce[kGarages] = {};
};
Tick g_tick;

bool give(int g)
{
    alignas(16) static uint8_t request[0x80], info[0x80];
    std::memset(request, 0, sizeof(request));
    std::memset(info, 0, sizeof(info));
    constexpr uint32_t kReason = 0xC53CD33B;
    at<uint64_t>(request) = g_types[0].found;
    at<uint32_t>(request + 0x08) = kReason;
    at<uint32_t>(request + 0x10) = 0x0537AEB1;
    at<uint32_t>(request + 0x14) = kAward + static_cast<uint32_t>(g);
    at<uint64_t>(info) = g_types[1].found;
    const uint64_t batch = native(0x63DA4F4BDF9233AAull, {s32(kOwners[0]), s32(static_cast<int32_t>(kReason)), s32(-1)});
    native(0x3478D513180FEE2Full, {batch, reinterpret_cast<uint64_t>(request)});
    native(0xDBEAF62AAB3C57DDull, {batch, reinterpret_cast<uint64_t>(info)});
    const uint64_t token = native(0x0F6ED769F4BE5742ull, {batch});
    say("garage %d: asked the game for it (batch %llX, token %llX)", g, batch, token);
    return token != 0;
}

// The car slots of the places in the game's table that are not ours: another mod's garages ("x,y,z;" each).
std::string takenSpots()
{
    static std::vector<uint32_t> slots;
    if (slots.empty())
        for (int i = 0; i < 256; i++)
            slots.push_back(slotName(i));
    std::string out;
    const uint8_t* h = g_base + kTables[kPlaces].global;
    uint8_t* rows = nullptr;
    uint16_t n = 0;
    if (!copy(&rows, h, 8) || !copy(&n, h + 8, 2) || !rows || n > 512)
        return out;
    for (int i = 0; i < n; i++) {
        uint8_t row[0x90];
        if (!copy(row, rows + size_t(i) * 0x90, sizeof(row)))
            return out;
        const uint32_t key = get<uint32_t>(row);
        if (key - kPlace < static_cast<uint32_t>(kGarages))
            continue;
        const uint8_t* pts = reinterpret_cast<const uint8_t*>(get<uint64_t>(row + 0x58));
        const uint16_t c = get<uint16_t>(row + 0x60);
        for (int k = 0; k < c && k < 256 && pts; k++) {
            uint8_t pt[kPoint];
            if (!copy(pt, pts + size_t(k) * kPoint, sizeof(pt)))
                break;
            if (std::find(slots.begin(), slots.end(), get<uint32_t>(pt)) == slots.end())
                continue;
            char b[64];
            std::snprintf(b, sizeof(b), "%.1f,%.1f,%.1f;", get<float>(pt + 0x10), get<float>(pt + 0x14), get<float>(pt + 0x18));
            out += b;
        }
    }
    return out;
}

void VISE_CALL onTick(void*, double dt)
{
    Tick& t = g_tick;
    if (!g_ready || !g_hooked)
        return;
    Want w;
    std::vector<int> moves;
    {
        std::lock_guard<std::mutex> l(g_wantLock);
        w = g_want;
        moves.swap(g_moves);
    }
    // where the bays are
    for (int g = 0; g < kGarages; g++)
        if (w.use[g] && (!t.placedOnce[g] || t.placed[g] != w.bays[g])) {
            movePoints(g, w.bays[g]);
            t.placed[g] = w.bays[g];
            t.placedOnce[g] = true;
        }
    // the player came or went
    for (int m : moves) {
        const int g = std::abs(m) - 1;
        if (!g_seenCount) {
            say("garage %d: not said to the game (it said nothing of its own places yet)", g);
            continue;
        }
        (m > 0 ? o_enter : o_leave)(kPlace + static_cast<uint32_t>(g), g_seenKind, g_seenWho, kZoneArea);
        say("garage %d: told the game the player %s (thread %lu, the game's %lu)", g, m > 0 ? "came" : "left",
            GetCurrentThreadId(), g_gameThread);
    }
    // giving the garages in use
    if (t.loads != g_loads) {
        t.loads = g_loads;
        t.since = 0;
        for (bool& b : t.gaveUp)
            b = false;
    }
    t.wait -= dt;
    if (t.wait > 0)
        return;
    t.wait = 0.5;
    if (!w.known)
        return;
    const int known = listed();
    std::string have;
    bool all = true;
    for (int g = 0; g < kGarages; g++) {
        const bool o = owned(g);
        if (o)
            have += std::to_string(g) + ",";
        else if (w.use[g])
            all = false;
    }
    const std::string taken = takenSpots();
    const std::string state = std::string("{\"ready\":") + (known == kGarages ? "true" : "false") + ",\"owned\":\"" + have +
                              "\",\"taken\":\"" + taken + "\"}";
    if (state != t.said) {
        t.said = state;
        say("the game lists %d of our garages; owned: %s; car slots of other places: %d", known,
            have.empty() ? "none" : have.c_str(), static_cast<int>(std::count(taken.begin(), taken.end(), ';')));
        emit(state);
    }
    if (t.giving >= 0) {
        t.givingFor += 0.5;
        if (owned(t.giving) || t.givingFor > 5) {
            say("garage %d given: %s", t.giving, owned(t.giving) ? "yes" : "NO");
            if (!owned(t.giving))
                t.gaveUp[t.giving] = true;
            t.giving = -1;
        }
        return;
    }
    if (all || known != kGarages) {
        t.since = 0;
        return;
    }
    t.since += 0.5;
    if (t.since < 10)  // right after a load the game may not have read what the player owns yet
        return;
    if (g_search == 0) {
        g_search = 1;
        if (HANDLE h = CreateThread(nullptr, 0, search, nullptr, 0, nullptr))
            CloseHandle(h);
        return;
    }
    if (g_search != 2)
        return;
    if (g_types[0].n != 1 || g_types[1].n != 1) {
        static bool told;
        if (!told)
            say("no garage given: the award's type records found %d and %d times", g_types[0].n, g_types[1].n);
        told = true;
        return;
    }
    for (int g = 0; g < kGarages; g++)
        if (w.use[g] && !t.gaveUp[g] && !owned(g)) {
            if (give(g)) {
                t.giving = g;
                t.givingFor = 0;
            } else {
                t.gaveUp[g] = true;
            }
            return;
        }
}

vise_handle_t g_tickHandle{}, g_subs[4]{};

}  // namespace

extern "C" __declspec(dllexport) vise_status_t VISE_CALL vise_plugin_init(const vise_host_api_v1* host, vise_plugin_info_v1* info)
{
    if (!host || host->abi_major != 1 || host->abi_minor < 6 ||
        host->size < offsetof(vise_host_api_v1, unregister_hook) + sizeof(void*) || !info)
        return VISE_ERR_ABI_MISMATCH;
    info->size = sizeof(*info);
    info->abi_major = 1;
    info->abi_minor = 6;
    info->name = {kName, std::strlen(kName)};
    info->version = {kVersion, std::strlen(kVersion)};
    info->author = {"Parq", 4};
    g_host = host;
    int32_t hooks = 0;
    static const char cap[] = "hooks";
    host->query_capability(host->ctx, {cap, sizeof(cap) - 1}, &hooks);
    vise_target_image_info_v1 img{};
    img.size = sizeof(img);
    if (!hooks || host->target_image(host->ctx, &img) != VISE_OK || img.coff_timestamp != kBuild) {
        say("loaded %s, but this is not game build 1.0.2.1 (or no hooks): the garages are off", kVersion);
        return VISE_OK;
    }
    g_base = reinterpret_cast<uint8_t*>(img.base_address);
    const char* names[] = {"vise-parq:garages", "vise-parq:enter", "vise-parq:leave", "vise-parq:held"};
    vise_event_fn fns[] = {&onGarages, &onEnter, &onLeave, &onHeld};
    for (int i = 0; i < 4; i++)
        host->subscribe_event(host->ctx, {names[i], std::strlen(names[i])}, fns[i], nullptr, &g_subs[i]);
    host->register_tick(host->ctx, &onTick, nullptr, &g_tickHandle);
    g_thread = CreateThread(nullptr, 0, keepRows, nullptr, 0, nullptr);
    say("loaded %s on game build 1.0.2.1", kVersion);
    return VISE_OK;
}

extern "C" __declspec(dllexport) void VISE_CALL vise_plugin_shutdown(const vise_host_api_v1* host)
{
    if (host != g_host || !g_base)
        return;
    g_stop = true;
    if (g_thread) {
        WaitForSingleObject(g_thread, 2000);
        CloseHandle(g_thread);
    }
    {
        std::lock_guard<std::mutex> l(g_placeLock);
        takePlacesOut();
    }
    for (vise_handle_t& s : g_subs)
        if (vise_handle_valid(s))
            host->unsubscribe_event(host->ctx, s);
    if (vise_handle_valid(g_tickHandle))
        host->unregister_tick(host->ctx, g_tickHandle);
    unhookAll();
    Sleep(200);  // a game thread may still be in our code
}
