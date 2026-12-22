// Parq comes as a VISE package since 0.4.0: packages\vise_parq\ with its script, assets, vise-plate and vise-parq-sms.
// vise-parq-garage stays in plugins\: VISE loads package plugins after the loose ones, and ViceGarage (a loose plugin)
// must find ours there to let it hook first.
// An update over an older Parq can leave its loose files behind (plugins\*.asi, scripts\vise_parq.luau, ...).
// VISE (0.9.5) then loads the package's copies and skips the old ones, but they stay in the way: the garage plugin
// tells the script which old files are there, and the app says which to delete.
#pragma once

#include <windows.h>

#include <cwctype>
#include <string>

namespace parq {

inline HMODULE selfModule()
{
    HMODULE m = nullptr;
    GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                       reinterpret_cast<LPCWSTR>(&selfModule), &m);
    return m;
}

inline std::wstring modulePath(HMODULE m)
{
    wchar_t buf[1024];
    const DWORD n = GetModuleFileNameW(m, buf, 1024);
    return std::wstring(buf, n < 1024 ? n : 0);
}

inline std::wstring lower(std::wstring s)
{
    for (auto& c : s)
        c = static_cast<wchar_t>(std::towlower(c));
    return s;
}

inline std::wstring fileName(const std::wstring& p)
{
    const auto i = p.find_last_of(L"\\/");
    return lower(i == std::wstring::npos ? p : p.substr(i + 1));
}

// The runner folder (the one with plugins\, scripts\ and packages\): the garage plugin runs from plugins\ (or
// VISE's hot copy in plugins\.vise-hot\).
inline std::wstring runnerDir()
{
    const std::wstring p = modulePath(selfModule());
    const auto k = lower(p).rfind(L"\\plugins\\");
    return k == std::wstring::npos ? std::wstring() : p.substr(0, k);
}

// The files of an older Parq beside the package, as "plugins\vise-plate.asi, scripts\vise_parq.luau".
inline std::string oldFiles()
{
    const std::wstring root = runnerDir();
    if (root.empty() || GetFileAttributesW((root + L"\\packages\\vise_parq\\vise.mod.json").c_str()) == INVALID_FILE_ATTRIBUTES)
        return {};  // no package yet: then these files are Parq itself
    static const char* const kOld[] = {
        "plugins\\vise-plate.asi", "plugins\\vise-parq-sms.asi",
        "scripts\\vise_parq.luau", "scripts\\lib\\vise_parq_core.luau", "scripts\\lib\\vise_parq_parks.luau",
        "scripts\\lib\\vise_parq_plates.luau", "scripts\\lib\\vise_parq_words.luau",
    };
    std::string out;
    for (const char* rel : kOld) {
        std::wstring w = root + L"\\";
        for (const char* c = rel; *c; c++)
            w += static_cast<wchar_t>(*c);
        const DWORD a = GetFileAttributesW(w.c_str());
        if (a != INVALID_FILE_ATTRIBUTES && !(a & FILE_ATTRIBUTE_DIRECTORY)) {
            if (!out.empty())
                out += ", ";
            out += rel;
        }
    }
    return out;
}

}  // namespace parq
