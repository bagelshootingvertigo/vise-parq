// vise-parq-sms: Parq's text messages in the phone's Messages app.
//
// What: a conversation "Parq" in the app's list (its picture, its last message, a dot while unread), placed by
// how new its last message is, and Parq's messages in the chat when you open it, each with the game's map pin of
// its car park (a blip Parq's script made; you select it as any pin in the game's messages), or the game's
// "Map Pin Expired" once the offer is over. When you open it, Parq's script hears so (it marks the messages read).
//
// How: only the app's screen objects, never the game's own message tables, so nothing goes into the save. The app
// rebuilds its lists each time it opens; while it is up the plugin adds a row the way the game makes its own (a
// wrapper and a row object from the game's allocator, the fields told to the UI) and moves rows with the list's own
// "removed" and "appended" notices. An empty chat on the chat screen is Parq's (the game's chats are never empty):
// the plugin fills it with message objects of the game's own classes (message, its list of parts, a text part, a
// map pin part).
//
// The script (vise_parq.luau) sends what to show: event "vise-parq:sms" with VISE text keys. The plugin answers with
// event "vise-parq:sms-state" (which game conversation Parq sits above; that the chat was opened).
//
// The card: a new unread Parq message also shows the game's own notification card (bottom right), through the
// game's card queue. Its manager is found from the message service the cards subscribe to, anew after each story load,
// and looked at again before each card.
// When the queue is idle the plugin writes one SMS record (Parq's name, text and picture) and asks the queue's tick
// function to run, as the game does when it queues a card. A record needs its "actions": a box holding a list of
// (hash, delegate) pairs the card may call (no box crashed the game). Parq's card gets its own, with an empty list,
// made of the game's classes, which the plugin takes from such boxes in memory once the card manager is found.

#define NOMINMAX
#include <windows.h>

#include <algorithm>
#include <atomic>
#include <map>
#include <unordered_map>
#include <vector>
#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>

#include "vise.h"

namespace {

constexpr const char* kName = "vise-parq-sms";
constexpr const char* kVersion = "0.2.9";
constexpr uint32_t kBuild = 1794606036;  // COFF timestamp of game_scarlett_master.exe 1.0.2.1

// ---- the game (1.0.2.1), each function checked by its first bytes
constexpr uint32_t kRegistryRva = 0x9E24948u;  // the UI's bound objects by name
constexpr uint32_t kResolveRva = 0x1540FD0u;   // handle -> object (script threads only)
constexpr uint32_t kNewObjectRva = 0x7CD470u;
constexpr uint32_t kNewArrayRva = 0xAEB590u;
constexpr uint32_t kArrayStoreRva = 0x3DFDBB0u;
constexpr uint32_t kNotifyFieldRva = 0x1517F10u;
constexpr uint32_t kNotifyAppendedRva = 0x44D1310u;
constexpr uint32_t kNotifyRemovedRva = 0x5E526E0u;
constexpr uint32_t kUiLockRva = 0x4B40u, kUiUnlockRva = 0x4D9DAB0u, kUiLockObjectRva = 0xAAD44E0u;
constexpr uint32_t kEnterHeapRva = 0x644B10u, kLeaveHeapRva = 0x644920u, kLockHeapRva = 0x644EF0u,
                   kUnlockHeapRva = 0x645130u;
constexpr uint32_t kHeapsRva = 0xABC3C20u;
constexpr uint32_t kProgramVtRva = 0x654FD08u;  // a script program's vtable
constexpr uint32_t kMethodsRva = 0x98C4848u;    // the runtime's method table
constexpr uint32_t kScheduleRva = 0x29D0860u;   // the method that schedules a manager's tick
constexpr uint32_t kOldBaseRva = 0xABCE1E8u, kYoungBaseRva = 0xABCE178u, kCardsRva = 0xABCE1F8u;

struct Check {
    uint32_t rva;
    const char* bytes;
};
constexpr Check kChecks[] = {
    {kResolveRva, "56 48 83 EC 30 85 C9 0F 84"},
    {kNewObjectRva, "56 57 53 48 83 EC 30 48 8D 5C 24 28 48 89 CE 48 89 D7"},
    {kNewArrayRva, "56 48 83 EC 20 85 D2 89 CE 0F 44 D1 4C 89 C1 E8"},
    {kArrayStoreRva, "4C 8B 49 20 48 89 C8 45 8B 51 6C 41 F6 C2 1C 74 50"},
    {kNotifyFieldRva, "56 57 53 48 83 EC 30 48 89 CE E8"},
    {kNotifyAppendedRva, "56 57 53 48 83 EC 60 48 8D 54 24 20 48 C7 02 00 00 00 00 E8"},
    {kNotifyRemovedRva, "41 56 56 57 53 48 83 EC 68 89 D6 48 8D 54 24 28 48 C7 02 00 00 00 00"},
    {kUiLockRva, "41 57 41 56 56 57 55 53 48 83 EC 28 8B 69 1C"},
    {kUiUnlockRva, "48 8B 01 FF 49 10 75 2A 49 B8 00 00 00 00 FF FF"},
    {kEnterHeapRva, "41 57 41 56 41 55 41 54 56 57 55 53 48 83 EC 38 89 D7"},
    {kLeaveHeapRva, "41 57 41 56 41 54 56 57 53 48 83 EC 28"},
    {kLockHeapRva, "41 57 41 56 41 54 56 57 53 48 83 EC 28"},
    {kUnlockHeapRva, "41 57 41 56 56 57 55 53 48 83 EC 28"},
    {kScheduleRva, "48 83 EC 38 48 8B 11 48 89 C8 4C 8B 0D"},
};

// ---- the Messages app (all field offsets from an object's field base, object + 8)
constexpr uint32_t kAppClass = 0xCBA665B2u;
constexpr uint32_t kAppScreen = 0x08;  // which screen is up
constexpr uint32_t kChatScreen = 0xE6D50FCCu;
constexpr uint32_t kRowsField = 0x30;  // the conversations
constexpr uint32_t kViewField = 0x40;  // the open chat's messages, newest first
constexpr uint32_t kAppHeader = 0x48, kAppIcon = 0x50;  // the open chat's name and picture

// a list: class, its array, u32 size, u32 version; an array: class, u32 length, u32 capacity, element class at
// +0x20, items from +0x28; a wrapper (an item of a list): class, the object, a u64 word
constexpr uint32_t kListItems = 0x08, kListSize = 0x10, kListVersion = 0x14;
constexpr uint32_t kArrayLength = 0x08, kArrayCapacity = 0x0C, kArrayClass = 0x20, kArrayItems = 0x28;
constexpr uint32_t kWrapperItem = 0x08, kWrapperWord = 0x10;
constexpr uint32_t kWrapperClass = 0x3300F2B0u, kListClass = 0x847B8FC4u;

// a conversation row
constexpr uint32_t kRowClass = 0xE6AAEE78u;
constexpr uint32_t kRowBytes = 0x48;
constexpr uint32_t kRowId = 0x00, kRowHeader = 0x04, kRowBody = 0x10, kRowIcon = 0x20, kRowAppIcon = 0x28,
                   kRowAttachIcon = 0x30, kRowShowAttach = 0x3C, kRowShowAppIcon = 0x3D, kRowUnread = 0x3E;
constexpr uint32_t kRowFields[] = {0x00, 0x04, 0x08, 0x10, 0x18, 0x20, 0x28, 0x30, 0x38, 0x3C, 0x3D, 0x3E, 0x40};

// a message: +0 its parts, +8 its text, +0xC its kind, +0x10 the sender's name, +0x14 colour, +0x18 picture,
// +0x20 show the sender, +0x21 a flag; its wrapper's word is the kind
constexpr uint32_t kMessageClass = 0x01085BC9u, kMessageKind = 0xA51F28D6u;
constexpr uint32_t kMsgBytes = 0x28;
constexpr uint32_t kMsgFields[] = {0x00, 0x08, 0x0C, 0x10, 0x14, 0x18, 0x20, 0x21};
// a text part: +0 its kind, +8 its text; its wrapper's word is the kind
constexpr uint32_t kTextPartClass = 0xF5EAFF0Au, kTextPartKind = 0xEE5CC3BDu;
// a map pin part: +0 its kind, +4 1, +8 its name (text key), +0x54 the map blip it points to, +0x58 1 while it is
// on; an expired pin: the game's "Map Pin Expired" as its name and the pin picture at +0x28
constexpr uint32_t kPinPartClass = 0x05E39AD4u, kPinPartKind = 0xCDF0EA96u;
constexpr uint32_t kPinExpired = 0xB5AB542Au;
constexpr uint64_t kPinExpiredIcon = 0xE68877380D74C6A6ull;

constexpr uint32_t kParqId = 0x50415251u;                 // "PARQ": our row's conversation id
constexpr uint64_t kParqPicture = 0xC1AC3ED48C305030ull;  // vise_parq_icon (Parq's script loads it)
constexpr int kMaxMessages = 8;

// ---- what the script sends
struct Want {
    uint32_t name = 0, preview = 0, stamp = 0, anchor = 0;
    bool unread = false;
    int n = 0;
    uint32_t text[kMaxMessages] = {};  // newest first
    uint32_t pin[kMaxMessages] = {};   // the map blip its pin points to (0: none)
    uint32_t place[kMaxMessages] = {}; // the pin's name
    uint8_t expired[kMaxMessages] = {};  // an expired pin
};
Want g_want;
bool g_wantNew = false;

const vise_host_api_v1* g_host = nullptr;
uint8_t* g_base = nullptr;
bool g_off = false;

void* (*g_resolve)(uint32_t) = nullptr;
void (*g_newObject)(void**, void*) = nullptr;
void* (*g_newArray)(uint32_t, uint32_t, void*) = nullptr;
void (*g_arrayStore)(void*, uint32_t, void*) = nullptr;
void (*g_notifyField)(void*) = nullptr;
void (*g_notifyAppended)(void*) = nullptr;
void (*g_notifyRemoved)(void*, uint32_t) = nullptr;
void (*g_uiLock)(void*) = nullptr;
void (*g_uiUnlock)(void*) = nullptr;
void (*g_enterHeap)(void*, int32_t) = nullptr;
void (*g_leaveHeap)(void*) = nullptr;
void (*g_lockHeap)() = nullptr;
void (*g_unlockHeap)() = nullptr;

void say(const char* fmt, ...)
{
    char b[600];
    int n = std::snprintf(b, sizeof(b), "%s: ", kName);
    va_list a;
    va_start(a, fmt);
    std::vsnprintf(b + n, sizeof(b) - n, fmt, a);
    va_end(a);
    g_host->log(g_host->ctx, VISE_LOG_INFO, vise_str_view_t{b, std::strlen(b)});
}

bool copy(void* d, uint64_t s, size_t n)
{
    __try {
        std::memcpy(d, reinterpret_cast<const void*>(s), n);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}
template <class T> T rd(uint64_t a)
{
    T v{};
    copy(&v, a, sizeof(T));
    return v;
}
template <class T> bool wr(uint64_t a, T v)
{
    __try {
        std::memcpy(reinterpret_cast<void*>(a), &v, sizeof(T));
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}
uint64_t glob(uint32_t rva) { return rd<uint64_t>(reinterpret_cast<uint64_t>(g_base) + rva); }
uint32_t classOf(uint64_t obj)
{
    const uint64_t k = obj ? rd<uint64_t>(obj) : 0;
    return k ? rd<uint32_t>(k + 0x18) : 0;
}
bool bytesAt(uint32_t rva, const char* pat)
{
    const uint8_t* p = g_base + rva;
    for (const char* c = pat; *c;) {
        if (*c == ' ') {
            c++;
            continue;
        }
        const char h[3] = {c[0], c[1], 0};
        if (*p++ != static_cast<uint8_t>(std::strtoul(h, nullptr, 16)))
            return false;
        c += 2;
    }
    return true;
}

// ---- guarded calls into the game: a fault turns the plugin off until the game restarts
bool guarded(const char* what, void (*fn)(void*), void* user)
{
    __try {
        fn(user);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        say("%s faulted: off until the game restarts", what);
        g_off = true;
        return false;
    }
}
bool uiNotify(const char* what, void (*fn)(void*), void* user)
{
    void* lock = g_base + kUiLockObjectRva;
    if (!guarded("ui lock", [](void* l) { g_uiLock(l); }, lock))
        return false;
    const bool ok = guarded(what, fn, user);
    guarded("ui unlock", [](void* l) { g_uiUnlock(l); }, lock);
    return ok && !g_off;
}
bool notifyField(uint64_t field)
{
    return uiNotify("field notice", [](void* f) { g_notifyField(f); }, reinterpret_cast<void*>(field));
}
bool notifyAppended(uint64_t field)
{
    return uiNotify("appended notice", [](void* f) { g_notifyAppended(f); }, reinterpret_cast<void*>(field));
}
bool notifyRemoved(uint64_t field, uint32_t index)
{
    struct C {
        uint64_t field;
        uint32_t index;
    } c{field, index};
    return uiNotify("removed notice", [](void* u) {
        auto* p = static_cast<C*>(u);
        g_notifyRemoved(reinterpret_cast<void*>(p->field), p->index);
    }, &c);
}
bool arrayStore(uint64_t array, uint32_t index, uint64_t value)
{
    struct C {
        uint64_t a;
        uint32_t i;
        uint64_t v;
    } c{array, index, value};
    return guarded("array store", [](void* u) {
        auto* p = static_cast<C*>(u);
        g_arrayStore(reinterpret_cast<void*>(p->a), p->i, reinterpret_cast<void*>(p->v));
    }, &c);
}
uint64_t newObject(uint64_t klass, uint32_t hash)
{
    if (!klass || rd<uint32_t>(klass + 0x18) != hash)  // never from a class that is gone
        return 0;
    struct C {
        uint64_t k;
        void* o;
    } c{klass, nullptr};
    if (!guarded("new object", [](void* u) {
            auto* p = static_cast<C*>(u);
            g_newObject(&p->o, reinterpret_cast<void*>(p->k));
        }, &c))
        return 0;
    return reinterpret_cast<uint64_t>(c.o);
}
uint64_t newArray(uint32_t length, uint32_t capacity, uint64_t elemClass)
{
    struct C {
        uint32_t l, c;
        uint64_t k;
        void* r;
    } c{length, capacity, elemClass, nullptr};
    if (!guarded("new array", [](void* u) {
            auto* p = static_cast<C*>(u);
            p->r = g_newArray(p->l, p->c, reinterpret_cast<void*>(p->k));
        }, &c))
        return 0;
    return reinterpret_cast<uint64_t>(c.r);
}

// An ordinary reference store, with the card mark the collector needs when an old object points at a young one.
void storeRef(uint64_t field, uint64_t value)
{
    const uint64_t young = glob(kYoungBaseRva), old = glob(kOldBaseRva), cards = glob(kCardsRva);
    wr<uint64_t>(field, value);
    if (young && old && cards && value >= young && value - young < 0x200000u && field >= old &&
        field - old < 0x1000000u)
        wr<uint8_t>(cards + ((field - old) >> 9), 1);
}

// Which of the game's script heaps holds `obj`, -1 for none.
int heapOf(uint64_t obj)
{
    const uint64_t heaps = reinterpret_cast<uint64_t>(g_base) + kHeapsRva;
    for (int i = 0; i < 3; i++) {
        const uint64_t h = rd<uint64_t>(heaps + i * 8);
        if (h && obj >= rd<uint64_t>(h + 0x48) && obj < rd<uint64_t>(h + 0x50))
            return i;
    }
    const uint64_t owner = rd<uint64_t>((obj & ~uint64_t(0x3FFF)) + 0x18) - 0x100;
    for (int i = 0; i < 3; i++)
        if (rd<uint64_t>(heaps + i * 8) == owner)
            return i;
    return -1;
}

// Allocations happen with the list's heap current and locked; `fn` returns what failed, or nullptr.
const char* inHeap(uint64_t obj, const char* (*fn)(void*), void* user)
{
    const int heap = heapOf(obj);
    if (heap < 0)
        return "no heap";
    alignas(8) int32_t scope[4] = {};
    struct E {
        int32_t* s;
        int h;
    } e{scope, heap};
    if (!guarded("enter heap", [](void* u) {
            auto* p = static_cast<E*>(u);
            g_enterHeap(p->s, p->h);
        }, &e))
        return "enter heap";
    if (!guarded("lock heap", [](void*) { g_lockHeap(); }, nullptr))
        return "lock heap";
    const char* failed = nullptr;
    __try {
        failed = fn(user);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        failed = "fault";
        g_off = true;
    }
    guarded("unlock heap", [](void*) { g_unlockHeap(); }, nullptr);
    guarded("leave heap", [](void* s) { g_leaveHeap(s); }, scope);
    return failed;
}

// ---- the classes
// The app's own classes (rows, messages, their parts) come with the app and lie close together; loading a story save
// again takes the app away and brings a new one, at another place. So they are looked at each time and found anew when
// the row's class has changed: an object made from a class that is gone crashes the game.
struct Classes {
    uint64_t wrapper = 0, row = 0, list = 0, message = 0, textPart = 0, pinPart = 0;
    uint64_t module = 0;  // what the app's own classes belong to
};
Classes g_cls;
uint64_t g_badRow = 0;  // the row class of an app that is not as expected: no Parq there
constexpr uint32_t kClassHash = 0x18, kClassModule = 0x28, kClassOnes = 0x34;

bool classIs(uint64_t klass, uint32_t hash, uint64_t module)
{
    return klass && !(klass & 7) && rd<uint32_t>(klass + kClassHash) == hash && !rd<uint64_t>(klass) &&
           rd<uint32_t>(klass + kClassOnes) == 0xFFFFFFFFu && module && rd<uint64_t>(klass + kClassModule) == module;
}

// The message classes have no object to read them from until a chat is open: they are found next to the row's class,
// as class objects (+0x18 the class hash, +0x34 all ones, a parent and the module) of the same module.
uint64_t findClass(uint64_t around, uint64_t reach, uint32_t hash, uint64_t module)
{
    const uint64_t from = around > reach ? around - reach : 0, to = around + reach;
    for (uint64_t a = from; a < to;) {
        MEMORY_BASIC_INFORMATION m{};
        if (!VirtualQuery(reinterpret_cast<void*>(a), &m, sizeof(m)))
            break;
        const uint64_t start = reinterpret_cast<uint64_t>(m.BaseAddress), end = start + m.RegionSize;
        const DWORD prot = m.Protect & 0xFF;
        if (m.State == MEM_COMMIT && !(m.Protect & PAGE_GUARD) &&
            (prot == PAGE_READWRITE || prot == PAGE_READONLY || prot == PAGE_EXECUTE_READWRITE)) {
            __try {
                for (uint64_t p = std::max(start, from); p + 0x40 <= std::min(end, to); p += 8) {
                    const auto* q = reinterpret_cast<const uint32_t*>(p);
                    if (q[6] != hash || q[13] != 0xFFFFFFFFu || q[0] || q[1])
                        continue;
                    const auto* w = reinterpret_cast<const uint64_t*>(p);
                    if (w[4] && w[5] == module)
                        return p;
                }
            } __except (EXCEPTION_EXECUTE_HANDLER) {
            }
        }
        a = end;
    }
    return 0;
}
uint64_t findClass(uint64_t around, uint32_t hash, uint64_t module)
{
    const uint64_t near4 = findClass(around, 0x400000u, hash, module);  // within 1 MB in every game seen
    return near4 ? near4 : findClass(around, 0x4000000u, hash, module);
}

// ---- the app
uint64_t findApp()
{
    const uint64_t reg = reinterpret_cast<uint64_t>(g_base) + kRegistryRva;
    const uint32_t groups = rd<uint32_t>(reg);
    const uint64_t storage = rd<uint64_t>(reg + 8);
    if (!groups || groups > 64 || !storage)
        return 0;
    for (uint32_t g = 0; g < groups; g++)
        for (uint32_t s = 0; s < 16; s++) {
            const uint64_t grp = storage + uint64_t(g) * 0x190;
            if (rd<uint8_t>(grp + s) & 0x80)
                continue;
            const uint64_t bind = rd<uint64_t>(grp + 0x10 + s * 0x18 + 8);
            if (rd<uint32_t>(bind + 0x4C8) != kAppClass)
                continue;
            struct C {
                uint32_t h;
                void* r;
            } c{rd<uint32_t>(bind + 0x4C0), nullptr};
            __try {
                c.r = g_resolve(c.h);
            } __except (EXCEPTION_EXECUTE_HANDLER) {
                return 0;
            }
            const uint64_t app = reinterpret_cast<uint64_t>(c.r);
            return classOf(app) == kAppClass ? app : 0;
        }
    return 0;
}

struct List {
    uint64_t field = 0, list = 0, items = 0;
    uint32_t size = 0, capacity = 0, length = 0, version = 0;
};
bool readList(uint64_t app, uint32_t field, List& l)
{
    l = {};
    l.field = app + 8 + field;
    l.list = rd<uint64_t>(l.field);
    l.items = l.list ? rd<uint64_t>(l.list + kListItems) : 0;
    if (!l.items || classOf(l.list) != kListClass)
        return false;
    l.size = rd<uint32_t>(l.list + kListSize);
    l.version = rd<uint32_t>(l.list + kListVersion);
    l.length = rd<uint32_t>(l.items + kArrayLength);
    l.capacity = rd<uint32_t>(l.items + kArrayCapacity);
    return l.size <= l.capacity && l.capacity <= 4096;
}
uint64_t itemAt(const List& l, uint32_t i) { return rd<uint64_t>(rd<uint64_t>(l.items + kArrayItems + uint64_t(i) * 8) + kWrapperItem); }
uint64_t wrapperAt(const List& l, uint32_t i) { return rd<uint64_t>(l.items + kArrayItems + uint64_t(i) * 8); }

// Room for one more: a new array, twice as long, holding the old items.
bool grow(uint64_t app, uint32_t field, List& l)
{
    if (l.size < l.capacity)
        return true;
    const uint32_t cap = std::max(8u, l.capacity * 2);
    const uint64_t elemClass = rd<uint64_t>(l.items + kArrayClass);
    const uint64_t arr = newArray(l.size, cap, elemClass);
    if (!arr || rd<uint32_t>(arr + kArrayCapacity) != cap || !readList(app, field, l))
        return false;
    for (uint32_t i = 0; i < l.size; i++)
        if (!arrayStore(arr, i, wrapperAt(l, i)))
            return false;
    storeRef(l.list + kListItems, arr);
    return readList(app, field, l);
}

// The classes as the app on screen has them now; false: not as expected, nothing is made.
bool takeClasses(const List& l)
{
    uint64_t row = 0, wrapper = 0;
    for (uint32_t i = 0; i < l.size && !row; i++) {
        const uint64_t w = wrapperAt(l, i), item = itemAt(l, i);
        if (classOf(w) == kWrapperClass && classOf(item) == kRowClass && rd<uint32_t>(item + 8 + kRowId) != kParqId) {
            row = rd<uint64_t>(item);
            wrapper = rd<uint64_t>(w);
        }
    }
    if (!row || row == g_badRow)
        return false;
    const uint64_t module = rd<uint64_t>(row + kClassModule);
    if (row == g_cls.row && module == g_cls.module && classIs(g_cls.message, kMessageClass, module) &&
        classIs(g_cls.textPart, kTextPartClass, module) &&
        (!g_cls.pinPart || classIs(g_cls.pinPart, kPinPartClass, module))) {
        g_cls.wrapper = wrapper;
        g_cls.list = rd<uint64_t>(l.list);
        return true;
    }
    const bool again = g_cls.row != 0;
    g_cls = {};
    if (!classIs(row, kRowClass, module)) {
        g_badRow = row;
        say("the app is not as expected: no Parq messages in it");
        return false;
    }
    Classes c;
    c.wrapper = wrapper;
    c.row = row;
    c.list = rd<uint64_t>(l.list);
    c.module = module;
    c.message = findClass(row, kMessageClass, module);
    c.textPart = findClass(row, kTextPartClass, module);
    c.pinPart = findClass(row, kPinPartClass, module);
    say("classes%s: message %s, text part %s, map pin %s", again ? " (a new app after a load)" : "",
        c.message ? "found" : "NOT found", c.textPart ? "found" : "NOT found", c.pinPart ? "found" : "NOT found");
    if (!c.message || !c.textPart) {
        g_badRow = row;
        return false;
    }
    g_cls = c;
    return true;
}

// ---- moving rows: an item out at `index`, an item in at the end, each told to the UI as the game's lists do
bool removeAt(uint64_t app, uint32_t field, uint32_t index, uint64_t& wrapper)
{
    List l;
    if (!readList(app, field, l) || index >= l.size)
        return false;
    wrapper = wrapperAt(l, index);
    for (uint32_t i = index; i + 1 < l.size; i++)
        if (!arrayStore(l.items, i, wrapperAt(l, i + 1)))
            return false;
    if (!arrayStore(l.items, l.size - 1, 0))
        return false;
    wr<uint32_t>(l.items + kArrayLength, l.size - 1);
    wr<uint32_t>(l.list + kListSize, l.size - 1);
    wr<uint32_t>(l.list + kListVersion, l.version + 1);
    return notifyRemoved(l.field, index);
}
bool append(uint64_t app, uint32_t field, uint64_t wrapper)
{
    List l;
    if (!readList(app, field, l) || l.size >= l.capacity)
        return false;
    if (!arrayStore(l.items, l.size, wrapper))
        return false;
    wr<uint32_t>(l.items + kArrayLength, std::max(l.length, l.size + 1));
    wr<uint32_t>(l.list + kListSize, l.size + 1);
    wr<uint32_t>(l.list + kListVersion, l.version + 1);
    return notifyAppended(l.field);
}

// ---- our row
int findOurs(const List& l)
{
    for (uint32_t i = 0; i < l.size; i++) {
        const uint64_t row = itemAt(l, i);
        if (classOf(row) == kRowClass && rd<uint32_t>(row + 8 + kRowId) == kParqId)
            return static_cast<int>(i);
    }
    return -1;
}

// the row's fields from what the script sent, the rest from one of the game's rows
void rowFields(uint8_t* f, uint64_t gameRow)
{
    copy(f, gameRow + 8, kRowBytes);
    std::memcpy(f + kRowId, &kParqId, 4);
    std::memcpy(f + kRowHeader, &g_want.name, 4);
    std::memcpy(f + kRowBody, &g_want.preview, 4);
    std::memcpy(f + kRowIcon, &kParqPicture, 8);
    std::memset(f + kRowAppIcon, 0, 8);
    std::memset(f + kRowAttachIcon, 0, 8);
    f[kRowShowAttach] = 0;
    f[kRowShowAppIcon] = 0;
    f[kRowUnread] = g_want.unread ? 1 : 0;
}

struct AddRow {
    uint64_t app;
    uint64_t row;
};
const char* makeRow(void* u)
{
    auto* a = static_cast<AddRow*>(u);
    List l;
    if (!readList(a->app, kRowsField, l) || !l.size || !grow(a->app, kRowsField, l))
        return "rows";
    const uint64_t game = itemAt(l, 0);
    const uint64_t word = rd<uint64_t>(wrapperAt(l, 0) + kWrapperWord);
    const uint64_t w = newObject(g_cls.wrapper, kWrapperClass);
    if (!w || !readList(a->app, kRowsField, l) || findOurs(l) >= 0)
        return "wrapper";
    if (!arrayStore(l.items, l.size, w))  // parked past the end: the array keeps it while the row is made
        return "park";
    const uint64_t row = newObject(g_cls.row, kRowClass);
    if (!row || !readList(a->app, kRowsField, l))
        return "row";
    const uint64_t parked = wrapperAt(l, l.size);
    if (classOf(parked) != kWrapperClass)
        return "parked wrapper";
    uint8_t f[kRowBytes];
    rowFields(f, itemAt(l, 0) ? itemAt(l, 0) : game);
    std::memcpy(reinterpret_cast<void*>(row + 8), f, sizeof(f));
    wr<uint64_t>(parked + kWrapperWord, word);
    storeRef(parked + kWrapperItem, row);
    a->row = row;
    return nullptr;
}

bool addRow(uint64_t app)
{
    AddRow a{app, 0};
    List l;
    if (!readList(app, kRowsField, l))
        return false;
    const char* failed = inHeap(l.items, &makeRow, &a);
    if (failed) {
        say("no Parq row: %s", failed);
        return false;
    }
    for (uint32_t f : kRowFields)
        if (!notifyField(a.row + 8 + f))
            return false;
    if (!readList(app, kRowsField, l) || itemAt(l, l.size) != a.row)
        return false;
    wr<uint32_t>(l.items + kArrayLength, std::max(l.length, l.size + 1));
    wr<uint32_t>(l.list + kListSize, l.size + 1);
    wr<uint32_t>(l.list + kListVersion, l.version + 1);
    return notifyAppended(l.field);
}

// our row's words and dot as the script wants them
void refreshRow(uint64_t row)
{
    const uint64_t f = row + 8;
    const uint8_t unread = g_want.unread ? 1 : 0;
    if (rd<uint32_t>(f + kRowHeader) != g_want.name && wr<uint32_t>(f + kRowHeader, g_want.name))
        notifyField(f + kRowHeader);
    if (rd<uint32_t>(f + kRowBody) != g_want.preview && wr<uint32_t>(f + kRowBody, g_want.preview))
        notifyField(f + kRowBody);
    if (rd<uint8_t>(f + kRowUnread) != unread && wr<uint8_t>(f + kRowUnread, unread))
        notifyField(f + kRowUnread);
}

// ---- where the row goes: above the game conversation that was on top when Parq's last message came
uint32_t g_anchor = 0, g_anchorStamp = 0;  // that conversation, and for which message
uint32_t g_told = 0, g_toldStamp = 0;
bool g_opened = false;

void emitState()
{
    if (g_told == g_anchor && g_toldStamp == g_anchorStamp && !g_opened)
        return;
    char b[160];
    std::snprintf(b, sizeof(b), "{\"stamp\":%u,\"anchor\":%u,\"opened\":%s}", g_anchorStamp, g_anchor,
                  g_opened ? "true" : "false");
    const char* name = "vise-parq:sms-state";
    if (g_host->emit_event(g_host->ctx, vise_str_view_t{name, std::strlen(name)}, vise_str_view_t{b, std::strlen(b)}, VISE_EVENT_EMIT_DEFERRED) == VISE_OK) {
        g_told = g_anchor;
        g_toldStamp = g_anchorStamp;
        g_opened = false;
    }
}

// the index our row should have in a list of `l.size` rows (ours included)
uint32_t wantedIndex(const List& l, int ours)
{
    if (g_anchorStamp != g_want.stamp) {  // a new message: on top, above the conversation on top now
        uint32_t top = 0;
        for (uint32_t i = 0; i < l.size && !top; i++)
            if (static_cast<int>(i) != ours && classOf(itemAt(l, i)) == kRowClass)
                top = rd<uint32_t>(itemAt(l, i) + 8 + kRowId);
        g_anchor = top;
        g_anchorStamp = g_want.stamp;
        say("a new message: Parq on top (above conversation %08X)", top);
        return 0;
    }
    uint32_t at = 0;
    for (uint32_t i = 0; i < l.size; i++) {
        if (static_cast<int>(i) == ours)
            continue;
        if (rd<uint32_t>(itemAt(l, i) + 8 + kRowId) == g_anchor)
            return at;
        at++;
    }
    return 0;  // that conversation is gone: on top
}

bool place(uint64_t app)
{
    List l;
    if (!readList(app, kRowsField, l))
        return false;
    int ours = findOurs(l);
    if (ours < 0)
        return false;
    const uint32_t want = wantedIndex(l, ours);
    if (static_cast<uint32_t>(ours) == want)
        return true;
    uint64_t w = 0;
    if (static_cast<uint32_t>(ours) + 1 != l.size) {  // ours to the end first
        if (!removeAt(app, kRowsField, static_cast<uint32_t>(ours), w) || !append(app, kRowsField, w))
            return false;
    }
    // then every row from `want` on, out and in again behind ours
    if (!readList(app, kRowsField, l))
        return false;
    const uint32_t behind = l.size - 1 - want;
    for (uint32_t k = 0; k < behind; k++)
        if (!removeAt(app, kRowsField, want, w) || !append(app, kRowsField, w))
            return false;
    if (!readList(app, kRowsField, l) || findOurs(l) != static_cast<int>(want))
        return false;
    say("Parq is conversation %u of %u", want + 1, l.size);
    return true;
}

// ---- the open chat
struct AddMsg {
    uint64_t app;
    uint32_t text, pin, place;
    bool expired;
};
const char* makeMessage(void* u)
{
    auto* a = static_cast<AddMsg*>(u);
    List l;
    if (!readList(a->app, kViewField, l) || !grow(a->app, kViewField, l))
        return "chat list";
    const uint32_t index = l.size;
    auto view = [&]() {
        List v;
        readList(a->app, kViewField, v);
        return v;
    };
    // each object goes into its (re-read) parent right after it is made: making one may move all the others
    const uint64_t w = newObject(g_cls.wrapper, kWrapperClass);
    if (!w)
        return "wrapper";
    if (!arrayStore(view().items, index, w))
        return "park";
    auto parked = [&]() { return wrapperAt(view(), index); };
    const uint64_t m = newObject(g_cls.message, kMessageClass);
    if (!m || classOf(parked()) != kWrapperClass)
        return "message";
    wr<uint64_t>(parked() + kWrapperWord, kMessageKind);
    storeRef(parked() + kWrapperItem, m);
    {
        uint8_t f[kMsgBytes] = {};
        std::memcpy(f + 0x08, &a->text, 4);
        std::memcpy(f + 0x0C, &kMessageKind, 4);
        std::memcpy(f + 0x10, &g_want.name, 4);
        std::memcpy(f + 0x18, &kParqPicture, 8);
        std::memcpy(reinterpret_cast<void*>(m + 8 + 8), f + 8, sizeof(f) - 8);
    }
    auto msg = [&]() { return rd<uint64_t>(parked() + kWrapperItem); };
    const uint64_t parts = newObject(g_cls.list, kListClass);
    if (!parts)
        return "parts";
    storeRef(msg() + 8, parts);
    auto partsAt = [&]() { return rd<uint64_t>(msg() + 8); };
    const bool pinned = g_cls.pinPart && (a->pin || a->expired);
    const uint32_t count = pinned ? 2 : 1;
    const uint64_t arr = newArray(count, count, g_cls.wrapper);
    if (!arr || rd<uint32_t>(arr + kArrayCapacity) != count)
        return "parts array";
    storeRef(partsAt() + kListItems, arr);
    const uint64_t pw = newObject(g_cls.wrapper, kWrapperClass);
    if (!pw || !arrayStore(rd<uint64_t>(partsAt() + kListItems), 0, pw))
        return "part wrapper";
    auto partWrapper = [&]() { return rd<uint64_t>(rd<uint64_t>(partsAt() + kListItems) + kArrayItems); };
    wr<uint64_t>(partWrapper() + kWrapperWord, kTextPartKind);
    const uint64_t p = newObject(g_cls.textPart, kTextPartClass);
    if (!p)
        return "text part";
    wr<uint32_t>(p + 8, kTextPartKind);
    wr<uint32_t>(p + 8 + 8, a->text);
    storeRef(partWrapper() + kWrapperItem, p);
    wr<uint32_t>(partsAt() + kListSize, 1);
    if (!pinned)
        return nullptr;
    // the map pin, after the text as in the game's messages
    const uint64_t pw2 = newObject(g_cls.wrapper, kWrapperClass);
    if (!pw2 || !arrayStore(rd<uint64_t>(partsAt() + kListItems), 1, pw2))
        return "pin wrapper";
    auto pinWrapper = [&]() { return rd<uint64_t>(rd<uint64_t>(partsAt() + kListItems) + kArrayItems + 8); };
    wr<uint64_t>(pinWrapper() + kWrapperWord, kPinPartKind);
    const uint64_t q = newObject(g_cls.pinPart, kPinPartClass);
    if (!q)
        return "pin part";
    wr<uint32_t>(q + 8, kPinPartKind);
    wr<uint32_t>(q + 8 + 4, 1);
    if (a->expired) {
        wr<uint32_t>(q + 8 + 8, kPinExpired);
        wr<uint64_t>(q + 8 + 0x28, kPinExpiredIcon);
    } else {
        wr<uint32_t>(q + 8 + 8, a->place);
        wr<uint32_t>(q + 8 + 0x54, a->pin);
        wr<uint8_t>(q + 8 + 0x58, 1);
    }
    storeRef(pinWrapper() + kWrapperItem, q);
    wr<uint32_t>(partsAt() + kListSize, 2);
    return nullptr;
}

bool addMessage(uint64_t app, int i)
{
    List l;
    if (!readList(app, kViewField, l))
        return false;
    const uint32_t index = l.size;
    AddMsg a{app, g_want.text[i], g_want.pin[i], g_want.place[i], g_want.expired[i] != 0};
    const char* failed = inHeap(l.list, &makeMessage, &a);
    if (failed) {
        say("message not added: %s", failed);
        return false;
    }
    if (!readList(app, kViewField, l) || l.size != index)
        return false;
    const uint64_t msg = itemAt(l, index);
    if (classOf(msg) != kMessageClass)
        return false;
    for (uint32_t f : kMsgFields)
        if (!notifyField(msg + 8 + f))
            return false;
    wr<uint32_t>(l.items + kArrayLength, std::max(l.length, index + 1));
    wr<uint32_t>(l.list + kListSize, index + 1);
    wr<uint32_t>(l.list + kListVersion, l.version + 1);
    return notifyAppended(l.field);
}

uint64_t g_filled = 0;  // the chat list we filled last
uint64_t g_empty = 0;   // an empty chat list seen the step before
uint32_t g_filledVersion = 0;

void chat(uint64_t app)
{
    if (rd<uint32_t>(app + 8 + kAppScreen) != kChatScreen) {
        g_filled = 0;
        return;
    }
    List l;
    if (!readList(app, kViewField, l) || l.size || (l.list == g_filled && l.version == g_filledVersion)) {
        g_empty = 0;
        return;
    }
    // still empty a step later: not one of the game's chats on its way in
    if (g_empty != l.list) {
        g_empty = l.list;
        return;
    }
    g_empty = 0;
    g_filled = l.list;
    g_filledVersion = l.version;
    const uint64_t f = app + 8;
    wr<uint32_t>(f + kAppHeader, g_want.name);
    wr<uint64_t>(f + kAppIcon, kParqPicture);
    notifyField(f + kAppHeader);
    notifyField(f + kAppIcon);
    int n = 0;
    for (int i = 0; i < g_want.n && !g_off; i++, n++)
        if (!addMessage(app, i))
            break;
    if (readList(app, kViewField, l)) {
        g_filled = l.list;
        g_filledVersion = l.version;
    }
    say("Parq's chat opened: %d message(s)", n);
    g_opened = true;
}

// ---- the notification card
// The message service (its type hash) keeps a multicast delegate of subscribers (+0x40, array at +0x10); the one of
// the cards' program has a target whose +0x10 object holds the card manager at +8. The manager (field offsets from the
// object): +0x58 the card on screen, +0x60 the queue (array at +8, count at +0x24), +0x68 "a card is queued",
// +0x78 the delegate that schedules its tick (a runtime method; +0x28 its target, the scheduler).
constexpr uint64_t kServiceType = 0x8AA3A8529A0B53B0ull;
constexpr uint32_t kCardProgram = 0x17CA1D94u;
constexpr uint64_t kScheduleId = 0x80000000C0000599ull;
constexpr uint32_t kSmsCategory = 0xDE4C1007u;
constexpr uint64_t kSmsStyle = 0x3656CF6A2E116706ull;  // as in the game's SMS records
constexpr uint32_t kCardMs = 8000;
constexpr uint32_t kParqMessage = 0x50415251u;  // "PARQ": no game message has it

std::atomic<uint64_t> g_mgr{0};
uint64_t g_svc = 0;  // the message service it came from; written by the finder before g_mgr
constexpr uint64_t kActionsType = 0xF5C5846EAC0FC1A0ull;  // the box's class (type hash)
constexpr uint32_t kActionsBox = 0x35D3C5CBu, kActionsList = 0x21FCF7E0u;
struct ActionClasses {
    uint64_t box = 0, list = 0, elem = 0;
};
ActionClasses g_act;  // written once by the finder before g_mgr
bool ptr(uint64_t v) { return v > 0x10000 && v < 0x7FFFFFFFFFFFull; }

uint64_t managerOf(uint64_t svc)
{
    const uint64_t d = rd<uint64_t>(svc + 0x40);
    const uint64_t list = ptr(d) ? rd<uint64_t>(d + 0x10) : 0;
    if (!ptr(list))
        return 0;
    const uint32_t n = rd<uint32_t>(list + 8);
    for (uint32_t k = 0; k < n && k < 8; k++) {
        const uint64_t e = rd<uint64_t>(list + 0x28 + 8 * k);
        const uint64_t prog = ptr(e) ? rd<uint64_t>(e + 0x20) : 0;
        if (!ptr(prog) || rd<uint64_t>(prog) != reinterpret_cast<uint64_t>(g_base) + kProgramVtRva ||
            rd<uint32_t>(prog + 0x10) != kCardProgram)
            continue;
        const uint64_t t = rd<uint64_t>(e + 0x28);
        const uint64_t x = ptr(t) ? rd<uint64_t>(t + 0x10) : 0;
        const uint64_t m = ptr(x) ? rd<uint64_t>(x + 8) : 0;
        if (ptr(m) && rd<uint64_t>(rd<uint64_t>(m + 0x78) + 0x18) == kScheduleId)
            return m;
    }
    return 0;
}

bool takeActionClasses(uint64_t box, ActionClasses& act)
{
    const uint64_t list = rd<uint64_t>(box + 8);
    const uint64_t items = ptr(list) ? rd<uint64_t>(list + kListItems) : 0;
    if (classOf(box) != kActionsBox || classOf(list) != kActionsList || !ptr(items) || !ptr(rd<uint64_t>(items + kArrayClass)))
        return false;
    act = ActionClasses{rd<uint64_t>(box), rd<uint64_t>(list), rd<uint64_t>(items + kArrayClass)};
    return true;
}

// Which memory can be read, asked from Windows once per area. The search below meets many numbers that only look like
// addresses. Reading them to see costs a caught fault each: thousands of them, slow above all under Wine and Proton,
// and the runner logs every one.
struct Readable {
    struct Area {
        uint64_t start;
        bool ok;
    };
    std::map<uint64_t, Area> areas;  // by where they end
    bool operator()(uint64_t a, size_t n)
    {
        auto it = areas.upper_bound(a);
        if (it == areas.end() || a < it->second.start) {
            MEMORY_BASIC_INFORMATION m{};
            if (!VirtualQuery(reinterpret_cast<void*>(a), &m, sizeof(m)) || !m.RegionSize)
                return false;
            const uint64_t start = reinterpret_cast<uint64_t>(m.BaseAddress);
            const DWORD prot = m.Protect & 0xFF;
            const bool ok = m.State == MEM_COMMIT && prot != 0 && prot != PAGE_NOACCESS && prot != PAGE_EXECUTE &&
                            !(m.Protect & (PAGE_GUARD | PAGE_NOCACHE | PAGE_WRITECOMBINE));
            it = areas.insert_or_assign(start + m.RegionSize, Area{start, ok}).first;
        }
        return it->second.ok && a + n <= it->first;
    }
};

// The service lives in the script runtime's memory (the 4 GB the script heaps are cut from): its objects start with
// their class, which lies outside it and whose +0x10 is the type hash.
uint64_t findManager(uint64_t& service)
{
    const uint64_t old = glob(kOldBaseRva);
    if (!old)
        return 0;
    const uint64_t arena = old & ~uint64_t(0xFFFFFFF), end = arena + 0x100000000ull;
    MEMORY_BASIC_INFORMATION mbi{};
    std::unordered_map<uint64_t, bool> klass;
    Readable readable;
    std::vector<uint8_t> buf;
    uint64_t found = 0;
    ActionClasses act;
    for (uint64_t a = arena; a < end; a = reinterpret_cast<uint64_t>(mbi.BaseAddress) + mbi.RegionSize) {
        if (!VirtualQuery(reinterpret_cast<void*>(a), &mbi, sizeof(mbi)))
            break;
        if (mbi.State != MEM_COMMIT || mbi.Type != MEM_PRIVATE || (mbi.Protect & 0xFF) != PAGE_READWRITE ||
            (mbi.Protect & PAGE_GUARD) || mbi.RegionSize > 0x40000000)
            continue;
        const uint64_t base = reinterpret_cast<uint64_t>(mbi.BaseAddress);
        buf.resize(mbi.RegionSize);
        if (!copy(buf.data(), base, mbi.RegionSize))
            continue;
        for (size_t i = 0; i + 8 <= buf.size(); i += 8) {
            uint64_t v;
            std::memcpy(&v, buf.data() + i, 8);
            if (!ptr(v) || (v & 7) || (v >= arena && v < end))
                continue;
            auto it = klass.find(v);
            if (it == klass.end()) {
                const uint64_t type = readable(v + 0x10, 8) ? rd<uint64_t>(v + 0x10) : 0;
                it = klass.emplace(v, type == kServiceType || type == kActionsType).first;
            }
            if (!it->second)
                continue;
            if (rd<uint64_t>(v + 0x10) == kActionsType) {
                if (!act.box)
                    takeActionClasses(base + i, act);
                continue;
            }
            const uint64_t m = managerOf(base + i);
            if (m && found && m != found)
                return 0;  // two of them, one left over from before a load: not to be told apart, look again later
            if (m) {
                found = m;
                service = base + i;
            }
        }
    }
    if (!found || !act.box)
        return 0;
    g_act = act;
    return found;
}

// Is what was found still there? (Nothing is written into a manager that is gone.)
bool cardsStillThere(uint64_t m)
{
    return rd<uint64_t>(rd<uint64_t>(g_svc) + 0x10) == kServiceType && managerOf(g_svc) == m &&
           rd<uint64_t>(g_act.box + 0x10) == kActionsType && rd<uint32_t>(g_act.box + 0x18) == kActionsBox &&
           rd<uint32_t>(g_act.list + 0x18) == kActionsList;
}

HANDLE g_stop = nullptr, g_again = nullptr, g_finder = nullptr;
std::atomic<uint32_t> g_round{0};  // counts the searches asked for

// The manager is not to be used any more: look for it anew.
void findCardsAgain()
{
    g_mgr.store(0);
    g_round.fetch_add(1);
    if (g_again)
        SetEvent(g_again);
}

DWORD WINAPI finder(void*)
{
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_LOWEST);
    const HANDLE both[2] = {g_stop, g_again};
    for (;;) {
        // the cards' program loads with the game world: look every 5 s until it is there
        const uint32_t round = g_round.load();
        for (int tries = 0; tries < 240 && !g_mgr.load(); tries++) {
            if (WaitForSingleObject(g_stop, 5000) == WAIT_OBJECT_0)
                return 0;
            const ULONGLONG t = GetTickCount64();
            uint64_t service = 0;
            const uint64_t m = findManager(service);
            if (round != g_round.load())
                break;  // a story load meanwhile: what was found may be gone
            if (m) {
                g_svc = service;
                g_mgr.store(m);
                say("notification cards: ready (%llu ms)", GetTickCount64() - t);
            }
        }
        if (round != g_round.load())
            continue;
        if (!g_mgr.load())
            say("notification cards: the game's card manager was not found: no cards");
        if (WaitForMultipleObjects(2, both, FALSE, INFINITE) == WAIT_OBJECT_0)
            return 0;
    }
}

bool scheduleTick(uint64_t m, uint32_t ms)
{
    const uint64_t d = rd<uint64_t>(m + 0x78);
    const uint64_t table = glob(kMethodsRva);
    const uint64_t method = table ? rd<uint64_t>(table + 0x599 * 8) : 0;
    if (rd<uint64_t>(d + 0x18) != kScheduleId || !method ||
        rd<uint64_t>(method + 0x20) != reinterpret_cast<uint64_t>(g_base) + kScheduleRva)
        return false;
    uint64_t args[4] = {rd<uint64_t>(d + 0x28), m, ms, 0};
    uint64_t result[16] = {};
    uint64_t ctx[4] = {reinterpret_cast<uint64_t>(args), reinterpret_cast<uint64_t>(result), 3, 0};
    return guarded("card tick", [](void* c) {
        reinterpret_cast<void (*)(void*)>(g_base + kScheduleRva)(c);
    }, ctx);
}

struct Card {
    uint32_t name = 0, text = 0;
    ULONGLONG since = 0;  // 0: none waiting
};
Card g_card;
Card g_cardUp;  // the one just put in: it goes in again if it does not come up (the game may still be loading)
ULONGLONG g_cardPushed = 0, g_cardNotBefore = 0;
uint32_t g_cardStamp = 0;  // the message the last card was for

// Called from the fiber: a waiting card goes in when the queue is idle (no card up, none queued).
void cardStep()
{
    const uint64_t m = g_mgr.load();
    if (!m || (!g_cardPushed && !g_card.since))
        return;
    if (!cardsStillThere(m)) {
        g_cardPushed = 0;
        say("notification cards: the card manager is gone: looking for it again");
        findCardsAgain();
        return;
    }
    const uint64_t q = rd<uint64_t>(m + 0x60);
    const uint64_t arr = ptr(q) ? rd<uint64_t>(q + 8) : 0;
    if (g_cardPushed) {
        // the card is up, or its tick never ran: then the queue is put back as it was, so the game's cards go on
        if (rd<uint64_t>(m + 0x58) || !rd<uint32_t>(q + 0x24))
            g_cardPushed = 0;
        else if (GetTickCount64() - g_cardPushed > 5000) {
            wr<uint32_t>(q + 0x24, 0);
            wr<uint8_t>(m + 0x68, 0);
            g_cardPushed = 0;
            g_card = g_cardUp;  // the 2 minutes go on from its first time
            g_cardNotBefore = GetTickCount64() + 5000;
            say("the card did not come up: queue put back, again in 5 s");
        }
        return;
    }
    if (!g_card.since || GetTickCount64() < g_cardNotBefore)
        return;
    if (GetTickCount64() - g_card.since > 120000) {
        g_card.since = 0;
        say("the game's cards were busy for 2 minutes: Parq's card dropped");
        return;
    }
    if (!ptr(arr) || rd<uint32_t>(arr + kArrayLength) < 1 || rd<uint32_t>(q + 0x24) || rd<uint8_t>(m + 0x68) ||
        rd<uint64_t>(m + 0x58))
        return;  // busy: wait
    const uint64_t at = arr + kArrayItems;
    uint8_t r[0x68] = {};
    auto put = [&](uint32_t o, auto v) { std::memcpy(r + o, &v, sizeof(v)); };
    put(0x00, kParqMessage);
    put(0x10, kSmsCategory);
    put(0x14, 2u);
    put(0x1C, g_card.name);
    put(0x20, g_card.text);
    put(0x40, kParqPicture);
    put(0x48, kSmsStyle);
    put(0x54, kCardMs);
    __try {
        std::memcpy(reinterpret_cast<void*>(at), r, sizeof(r));
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        g_card.since = 0;
        return;
    }
    // the actions: each new object goes into the record (the queue's array keeps it) before the next is made, as an
    // allocation may collect or move what nothing holds yet
    const char* failed = inHeap(arr, [](void* u) -> const char* {
        const uint64_t rec = *static_cast<uint64_t*>(u);
        const uint64_t box = newObject(g_act.box, kActionsBox);
        if (!box)
            return "box";
        storeRef(rec + 0x08, box);
        const uint64_t list = newObject(g_act.list, kActionsList);
        if (!list)
            return "list";
        storeRef(rd<uint64_t>(rec + 0x08) + 8, list);
        const uint64_t items = newArray(0, 0, g_act.elem);
        if (!items)
            return "items";
        storeRef(rd<uint64_t>(rd<uint64_t>(rec + 0x08) + 8) + kListItems, items);
        return nullptr;
    }, const_cast<uint64_t*>(&at));
    if (failed || g_off) {
        wr<uint64_t>(at + 0x08, 0);
        g_card.since = 0;
        say("Parq's card could not be made (%s): no card", failed ? failed : "off");
        return;
    }
    wr<uint32_t>(q + 0x24, 1);
    wr<uint8_t>(m + 0x68, 1);
    g_cardUp = g_card;
    g_card.since = 0;
    g_cardPushed = GetTickCount64();
    if (!scheduleTick(m, 400)) {
        wr<uint32_t>(q + 0x24, 0);
        wr<uint8_t>(m + 0x68, 0);
        g_cardPushed = 0;
        say("the card's tick could not be asked for: no card");
        return;
    }
    say("card: Parq's new message (actions box %llX)", rd<uint64_t>(at + 0x08));
}

// ---- the fiber
uint64_t g_lastList = 0;
uint32_t g_load = 0;  // the story load the script last spoke of
uint32_t g_lastVersion = 0;
int g_fails = 0;

void step()
{
    if (!g_want.name || !g_want.n)
        return;
    const uint64_t app = findApp();
    if (!app)
        return;
    List l;
    if (!readList(app, kRowsField, l) || !l.size)
        return;
    if (!takeClasses(l))
        return;
    chat(app);
    if (g_off)
        return;
    const bool changed = l.list != g_lastList || l.version != g_lastVersion || g_wantNew;
    if (changed && g_fails < 6) {
        g_wantNew = false;
        if (findOurs(l) < 0 && !addRow(app))
            g_fails++;
        else if (readList(app, kRowsField, l) && findOurs(l) >= 0) {
            refreshRow(itemAt(l, static_cast<uint32_t>(findOurs(l))));
            if (!place(app))
                g_fails++;
        }
        if (readList(app, kRowsField, l)) {
            g_lastList = l.list;
            g_lastVersion = l.version;
        }
    }
    emitState();
}

void VISE_CALL fiber(void*)
{
    for (;;) {
        g_host->script_wait(g_host->ctx, 250);
        if (!g_off)
            step();
        if (!g_off)
            cardStep();
    }
}

// ---- the script's event
uint32_t number(const std::string& s, const char* key)
{
    const std::string k = std::string("\"") + key + "\"";
    size_t at = s.find(k);
    if (at == std::string::npos || (at = s.find(':', at)) == std::string::npos)
        return 0;
    at++;
    while (at < s.size() && s[at] == ' ')
        at++;
    if (at < s.size() && s.compare(at, 4, "true") == 0)
        return 1;
    return static_cast<uint32_t>(std::strtoull(s.c_str() + at, nullptr, 10));
}

void VISE_CALL onWant(void*, vise_str_view_t, vise_str_view_t payload)
{
    const std::string s(payload.data ? payload.data : "", payload.len);
    Want w;
    w.name = number(s, "name");
    w.preview = number(s, "preview");
    w.stamp = number(s, "stamp");
    w.anchor = number(s, "anchor");
    w.unread = number(s, "unread") != 0;
    w.n = static_cast<int>(std::min<uint32_t>(number(s, "n"), kMaxMessages));
    for (int i = 0; i < w.n; i++) {
        char k[8];
        std::snprintf(k, sizeof(k), "m%d", i + 1);
        w.text[i] = number(s, k);
        std::snprintf(k, sizeof(k), "p%d", i + 1);
        w.pin[i] = number(s, k);
        std::snprintf(k, sizeof(k), "l%d", i + 1);
        w.place[i] = number(s, k);
        std::snprintf(k, sizeof(k), "x%d", i + 1);
        w.expired[i] = number(s, k) ? 1 : 0;
    }
    const uint32_t load = number(s, "load");
    if (load != g_load) {  // another story save, or the same one again: the cards' manager may be a new one
        if (g_load || g_mgr.load())
            findCardsAgain();
        g_load = load;
        g_cardPushed = 0;
        g_lastList = g_filled = 0;  // a new app's lists can stand where the old one's stood
        g_badRow = 0;
        g_fails = 0;
    }
    if (std::memcmp(&w, &g_want, sizeof(w)) == 0)
        return;
    if (w.anchor && w.stamp == number(s, "anchor_stamp") && g_anchorStamp != w.stamp) {
        g_anchor = w.anchor;  // the place from the save
        g_anchorStamp = w.stamp;
        g_told = g_anchor;
        g_toldStamp = g_anchorStamp;
    }
    // a card for a new unread message: not for the one the save already knew (it was told before), once each
    if (w.unread && w.preview && w.stamp && w.stamp != g_cardStamp && w.stamp != number(s, "anchor_stamp")) {
        g_cardStamp = w.stamp;
        g_card = Card{w.name, w.preview, GetTickCount64()};
        if (g_mgr.load())
            findCardsAgain();  // looked up afresh for each card: right after a load the old one can still be about
    }
    g_want = w;
    g_wantNew = true;
    g_fails = 0;
}

vise_handle_t g_fiber{};
vise_handle_t g_sub{};

}  // namespace

extern "C" __declspec(dllexport) vise_status_t VISE_CALL vise_plugin_init(const vise_host_api_v1* host, vise_plugin_info_v1* info)
{
    if (!host || host->abi_major != 1 || !info)
        return VISE_ERR_ABI_MISMATCH;
    info->size = sizeof(*info);
    info->abi_major = 1;
    info->abi_minor = 6;
    info->name = {kName, std::strlen(kName)};
    info->version = {kVersion, std::strlen(kVersion)};
    info->author = {"Parq", 4};
    g_host = host;
    vise_target_image_info_v1 img{};
    img.size = sizeof(img);
    if (host->target_image(host->ctx, &img) != VISE_OK || img.coff_timestamp != kBuild) {
        say("not game build 1.0.2.1: off");
        return VISE_OK;
    }
    g_base = reinterpret_cast<uint8_t*>(img.base_address);
    for (const Check& c : kChecks)
        if (!bytesAt(c.rva, c.bytes)) {
            say("the game function at +0x%X is not as expected: off", c.rva);
            return VISE_OK;
        }
    auto at = [](uint32_t rva) { return static_cast<void*>(g_base + rva); };
    g_resolve = reinterpret_cast<void* (*)(uint32_t)>(at(kResolveRva));
    g_newObject = reinterpret_cast<void (*)(void**, void*)>(at(kNewObjectRva));
    g_newArray = reinterpret_cast<void* (*)(uint32_t, uint32_t, void*)>(at(kNewArrayRva));
    g_arrayStore = reinterpret_cast<void (*)(void*, uint32_t, void*)>(at(kArrayStoreRva));
    g_notifyField = reinterpret_cast<void (*)(void*)>(at(kNotifyFieldRva));
    g_notifyAppended = reinterpret_cast<void (*)(void*)>(at(kNotifyAppendedRva));
    g_notifyRemoved = reinterpret_cast<void (*)(void*, uint32_t)>(at(kNotifyRemovedRva));
    g_uiLock = reinterpret_cast<void (*)(void*)>(at(kUiLockRva));
    g_uiUnlock = reinterpret_cast<void (*)(void*)>(at(kUiUnlockRva));
    g_enterHeap = reinterpret_cast<void (*)(void*, int32_t)>(at(kEnterHeapRva));
    g_leaveHeap = reinterpret_cast<void (*)(void*)>(at(kLeaveHeapRva));
    g_lockHeap = reinterpret_cast<void (*)()>(at(kLockHeapRva));
    g_unlockHeap = reinterpret_cast<void (*)()>(at(kUnlockHeapRva));
    const char* ev = "vise-parq:sms";
    host->subscribe_event(host->ctx, {ev, std::strlen(ev)}, &onWant, nullptr, &g_sub);
    host->register_script(host->ctx, &fiber, nullptr, &g_fiber);
    g_stop = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    g_again = CreateEventW(nullptr, FALSE, FALSE, nullptr);
    if (g_stop && g_again)
        g_finder = CreateThread(nullptr, 0, &finder, nullptr, 0, nullptr);
    say("loaded %s", kVersion);
    return VISE_OK;
}

extern "C" __declspec(dllexport) void VISE_CALL vise_plugin_shutdown(const vise_host_api_v1* host)
{
    if (host == g_host && vise_handle_valid(g_fiber))
        host->unregister_script(host->ctx, g_fiber);
    if (host == g_host && vise_handle_valid(g_sub))
        host->unsubscribe_event(host->ctx, g_sub);
    if (g_finder) {
        SetEvent(g_stop);
        WaitForSingleObject(g_finder, INFINITE);
        CloseHandle(g_finder);
        g_finder = nullptr;
    }
    if (g_stop) {
        CloseHandle(g_stop);
        g_stop = nullptr;
    }
    if (g_again) {
        CloseHandle(g_again);
        g_again = nullptr;
    }
}
