// OP1AccessShim — Lua C extension that bridges screen-reader speech output
// into the OP1Access Lua mod.
//
// Build: this DLL statically links Lua 5.4 (matched to UE4SS's bundled
// version) and Prism (tools/prism-src, MPL-2.0), the screen-reader / TTS
// abstraction. Speech runs on a worker thread, see Speech.cpp. No speech DLLs
// have to sit next to this one.
//
// Functions exposed to Lua:
//   Speak(text [, interrupt])  -> bool   (queued; speech + braille)
//   Silence()                  -> bool
//   IsSpeakingSupported()      -> bool   (a backend that can speak is active)
//   DetectScreenReader()       -> string|nil  (active backend: "NVDA", "SAPI", ...)
//   PreferSAPI(bool)           -> bool   (force SAPI as primary)
//   InstallTalkHook(ufuncAddr) -> bool   (native-hook GetTalkText; speaks dialogue)
//   PollTalk()                 -> string|nil  (last captured line, for logging)
//   TalkQueue(ms)              -> bool  (the next dialogue line within ms queues, not cuts in)
//   DtCount / DtRowAt / DtFind -> DataTable rows (RowMap), read only
//   Peek / PeekFName           -> SEH-guarded raw reads of fields Lua can't reach
//   GameTextFName(cmp, num)    -> string|nil  (GameText label FName -> localized text)
//   PadState()                 -> connected, buttons, lt, rt, rx, ry, lx, ly, slot (XInput)
//   TypeCapture(on) / TypePoll -> letters typed for a search, kept from the game (TypeKeys.h)
//   (and more: see op1access_funcs at the end)

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <winhttp.h>
#include <Xinput.h>   // types only: XInputGetState comes from the game's own XINPUT1_3.dll

#include <atomic>
#include <mutex>
#include <string>
#include <cstdint>
#include <cstring>
#include <limits>
#include <thread>
#include <vector>

#include "SpatialAudio.h"
#include "Speech.h"
#include "TypeKeys.h"
#include <cstdio>

#include "MinHook.h"
extern "C" {
#include "hde64.h"   // HDE disassembler (bundled with MinHook) -- to locate a UFunction's native impl
}

extern "C" {
#include "lua.h"
#include "lauxlib.h"
}

namespace {

// --- Arguments without Lua errors -----------------------------------------
// This DLL carries its own copy of Lua (statically linked). UE4SS builds Lua with a global
// lock (lua_lock = one critical section for every state, luauser.c) and leaves it while a C
// function runs; our copy's lua_lock is a critical section of its own. A Lua error raised
// in here (luaL_check* on a bad argument, luaL_error) takes OUR lock and longjmps into
// UE4SS's VM, which then leaves ITS lock without holding it -- c0000264, RtlLeaveCritical-
// Section on a lock it doesn't own, the crash UE4SS 3.0.1 kept showing -- and our lock
// stays taken for good. So nothing in here raises a Lua error: a bad argument reads as
// the default (0, "").
lua_Integer arg_int(lua_State* L, int i, lua_Integer def = 0) {
    int ok = 0;
    lua_Integer v = lua_tointegerx(L, i, &ok);
    if (ok) return v;
    lua_Number n = lua_tonumberx(L, i, &ok);
    return ok ? static_cast<lua_Integer>(n) : def;
}
lua_Number arg_num(lua_State* L, int i, lua_Number def = 0) {
    int ok = 0;
    lua_Number v = lua_tonumberx(L, i, &ok);
    return ok ? v : def;
}
const char* arg_str(lua_State* L, int i, const char* def = "") {
    const int t = lua_type(L, i);
    if (t != LUA_TSTRING && t != LUA_TNUMBER) return def;
    const char* s = lua_tolstring(L, i, nullptr);
    return s ? s : def;
}

// --- Native hooking (MinHook) -------------------------------------------
// In-process native hooking lets us read struct-returning UFunctions (e.g.
// GetTalkText) that UE4SS's Lua RegisterHook crashes on -- in C++ we read the
// struct bytes directly, no Lua marshalling.
bool           g_mh_ready  = false;
std::once_flag g_hooks_once;

// Speaker names: TalkText.Names[0] is an FName HANDLE that is itself a GameText
// label ("ePLAYABLE_FULL_NAME_02" for a traveler, "CN_*" for chapter NPCs). To
// get the localized display name we must CALL
//   void KSTextStatics::GetGameTextString(FName Label, FString& OutText)
// Lua can't (its FString-return marshalling fails), so we call the native impl
// from C++: Lua hands us the UFunction address, we find the impl by disassembling
// the exec (the last in-image CALL), and invoke it (Label in RCX, &OutText in
// RDX). g_name_out is a reused output FString -- UE owns/reallocates its buffer.
struct FStringRaw { wchar_t* data; int num; int cap; };
using FnGetGameTextStr = void (*)(uint64_t /*FName by value*/, void* /*FString**/);
FnGetGameTextStr g_ggts_impl      = nullptr;   // resolved GetGameTextString impl
FStringRaw       g_name_out       = { nullptr, 0, 0 };
uintptr_t        g_ggts_cands[16] = { 0 };     // impl candidates (singly-called in-image targets)
int              g_ggts_cand_n    = 0;
bool             g_ggts_searched  = false;     // have we tried the candidates yet?

// --- NPC probe ------------------------------------------------------------
// Answers "can this NPC be talked to, and what is it called?" from data, not
// guessing: GetPlacementData (a BLUEPRINT function -- unreachable from Lua,
// struct out-params hard-crash there) is invoked natively via ProcessEvent,
// and the placement's TextLabel is then looked up in the talk database by
// calling the GetTalkText IMPL directly (bypasses our own hook -> silent, no
// speech, no PollTalk pollution). ProcessEvent itself is found by scanning the
// object's vtable for the virtual that dispatches `call [reg+0xB0]` -- 0xB0 is
// UFunction::Func, the offset this build already confirmed for the talk hook.
using FnProcessEvent = void (*)(void*, void*, void*);
using FnTalkImpl     = void (*)(uint64_t /*FName Label*/, void* /*TalkText* out*/);
FnProcessEvent g_pe           = nullptr;
int            g_pe_idx       = -1;
bool           g_pe_searched  = false;
void*          g_pe_cands[24] = { nullptr };   // candidate ProcessEvent slots
int            g_pe_cand_idx[24] = { 0 };
int            g_pe_cand_n   = 0;
bool           g_pe_validated = false;
uintptr_t      g_gtt_cands[16] = { 0 };   // GetTalkText impl candidates (pre-hook)
int            g_gtt_cand_n   = 0;
FnTalkImpl     g_gtt_impl     = nullptr;
bool           g_gtt_id_done  = false;
uint64_t       g_known_label  = 0;        // an FName label seen in REAL dialogue
alignas(16) unsigned char g_place_buf[0x1000];   // PlacementInfoData out-buffer
alignas(16) unsigned char g_talk_buf[0x400];     // TalkText out-buffer (reused)

void init_hooks() {
    g_mh_ready = (MH_Initialize() == MH_OK);
}

// --- GetTalkText capture (the payoff) -----------------------------------
// GetTalkText(Label) -> OutText (TalkText struct). The localized dialogue is
// OutText.Text: a TArray<FString> at struct offset 0x50 (one entry per line).
// We hook the UFunction's native exec (Func, at UFunction+0xB0 -- confirmed by
// its prologue), call the original so OutText is filled, then read the strings by
// offset in C++ (no Lua marshalling -> no crash). The read is SEH-guarded so a
// wrong offset degrades to "nothing" instead of crashing.
std::mutex   g_talk_mtx;
std::string  g_last_talk;          // UTF-8, last captured line(s)
std::string  g_last_name;          // UTF-8, last resolved speaker display name
bool         g_talk_new = false;
// TalkQueue: until this GetTickCount64 time the next dialogue line is queued after
// what is being said instead of cutting it off (0 = off; one line only).
std::atomic<unsigned long long> g_talk_queue_until{0};
using FnExec = void (*)(void*, void*, void*);
FnExec       g_gtt_orig = nullptr;

// SEH-guarded raw read into a caller-provided buffer. POD-only (no C++ objects)
// so __try is allowed (MSVC C2712 forbids __try alongside object unwinding).
static int read_talktext_raw(void* tt, wchar_t* wbuf, int cap) {
    int wlen = 0;
    __try {
        uintptr_t b   = reinterpret_cast<uintptr_t>(tt);
        void* arrData = *reinterpret_cast<void**>(b + 0x50);   // TalkText.Text -> TArray data
        int   arrNum  = *reinterpret_cast<int*>(b + 0x58);     // TArray element count
        if (arrData && arrNum > 0 && arrNum <= 64) {
            for (int i = 0; i < arrNum; i++) {
                uintptr_t el = reinterpret_cast<uintptr_t>(arrData) + static_cast<uintptr_t>(i) * 16;
                wchar_t* s = *reinterpret_cast<wchar_t**>(el);
                int      n = *reinterpret_cast<int*>(el + 8);  // FString length (incl. null)
                if (s && n > 1 && n < 2000) {
                    for (int j = 0; j < n - 1 && wlen < cap - 1; j++) wbuf[wlen++] = s[j];
                    if (wlen < cap - 1) wbuf[wlen++] = (i + 1 < arrNum) ? L'\n' : L' ';
                }
            }
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        wlen = 0;
    }
    return wlen;
}

// OutText is likely an out-param (filled by reference), not the return at
// `result`. Pull candidate addresses from the call FFrame: +0x38 is
// MostRecentPropertyAddress (= &OutText after the exec reads it), +0x28 is
// Locals (OutText param sits at +8). SEH-guarded, POD-only.
static void read_frame_cands(void* frame, void** c_mrpa, void** c_locals) {
    *c_mrpa = nullptr; *c_locals = nullptr;
    __try {
        if (frame) {
            uintptr_t f = reinterpret_cast<uintptr_t>(frame);
            *c_mrpa = *reinterpret_cast<void**>(f + 0x38);
            void* locals = *reinterpret_cast<void**>(f + 0x28);
            if (locals) *c_locals = reinterpret_cast<void*>(reinterpret_cast<uintptr_t>(locals) + 8);
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {}
}

// Disassemble a native exec to find its implementation: the last CALL (E8) whose
// target lies inside the main module. HDE (bundled with MinHook) decodes the
// instructions. SEH-guarded; optionally records candidate RVAs for logging.
static void* find_impl_call(void* exec, uintptr_t* rvas, int* count, int maxr) {
    void* impl = nullptr;
    if (count) *count = 0;
    __try {
        HMODULE h = GetModuleHandleW(nullptr);
        uintptr_t base = reinterpret_cast<uintptr_t>(h), size = 0;
        if (h) {
            auto dos = reinterpret_cast<IMAGE_DOS_HEADER*>(h);
            auto nt  = reinterpret_cast<IMAGE_NT_HEADERS*>(reinterpret_cast<BYTE*>(h) + dos->e_lfanew);
            size = nt->OptionalHeader.SizeOfImage;
        }
        uintptr_t p = reinterpret_cast<uintptr_t>(exec);
        for (int i = 0; i < 100; i++) {
            hde64s hs;
            unsigned int len = hde64_disasm(reinterpret_cast<void*>(p), &hs);
            if ((hs.flags & F_ERROR) || len == 0) break;
            if (hs.opcode == 0xE8) {                                   // CALL rel32
                uintptr_t target = p + len + static_cast<int>(hs.imm.imm32);
                if (size && target >= base && target < base + size) {
                    impl = reinterpret_cast<void*>(target);            // keep the last in-image call
                    if (rvas && count && *count < maxr) rvas[(*count)++] = target - base;
                }
            }
            if (hs.opcode == 0xC3 || hs.opcode == 0xC2) break;         // RET
            p += len;
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { impl = nullptr; }
    return impl;
}

// SEH-guarded read of the speaker FName (Names[0], 8 bytes) from a TalkText.
static uint64_t read_fname0(void* tt) {
    uint64_t fname = 0;
    __try {
        uintptr_t b   = reinterpret_cast<uintptr_t>(tt);
        void* arrData = *reinterpret_cast<void**>(b + 0x40);   // Names: TArray<FName> data
        int   arrNum  = *reinterpret_cast<int*>(b + 0x48);     // Names: element count
        if (arrData && arrNum > 0) fname = *reinterpret_cast<uint64_t*>(arrData);
    } __except (EXCEPTION_EXECUTE_HANDLER) { fname = 0; }
    return fname;
}

// Try calling a candidate as GetGameTextString(FName, FString&). Returns true +
// the resulting text iff it produced a readable string. SEH-guarded; the local
// out FString is leaked if allocated (only happens during the one-time search).
static bool try_candidate(uintptr_t cand, uint64_t fname, wchar_t* buf, int cap, int* outlen) {
    bool valid = false; *outlen = 0; if (cap > 0) buf[0] = L'\0';
    __try {
        FStringRaw lo = { nullptr, 0, 0 };
        reinterpret_cast<FnGetGameTextStr>(cand)(fname, &lo);
        if (lo.data && lo.num > 1 && lo.num < 200) {
            int m = lo.num - 1; if (m > cap - 1) m = cap - 1;
            bool printable = (m > 0);
            for (int j = 0; j < m; j++) { wchar_t c = lo.data[j]; buf[j] = c; if (c < 0x20) printable = false; }
            buf[m] = L'\0';
            valid = printable;
            *outlen = valid ? m : 0;
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { valid = false; *outlen = 0; if (cap > 0) buf[0] = L'\0'; }
    return valid;
}

// Call the resolved impl into the persistent g_name_out (no per-call leak).
static int resolve_via(FnGetGameTextStr impl, uint64_t fname, wchar_t* nameBuf, int cap) {
    int wlen = 0; nameBuf[0] = L'\0';
    __try {
        impl(fname, &g_name_out);
        wchar_t* s = g_name_out.data;
        int      n = g_name_out.num;
        if (s && n > 1 && n < 256) {
            for (int j = 0; j < n - 1 && wlen < cap - 1; j++) nameBuf[wlen++] = s[j];
        }
        nameBuf[wlen] = L'\0';
    } __except (EXCEPTION_EXECUTE_HANDLER) { wlen = 0; nameBuf[0] = L'\0'; }
    return wlen;
}

// Resolve any GameText-label FName to its localized string via GetGameTextString.
// On first use, identify which disassembled candidate is the impl by trying each
// (the one returning readable text wins) and cache it. Any valid label is a fine
// probe -- an NPC's placement label works as well as a dialogue speaker handle,
// so this self-arms WITHOUT requiring prior dialogue. Empty -> no text.
static int resolve_name_for_fname(uint64_t fname, wchar_t* nameBuf, int cap) {
    if (fname == 0) { nameBuf[0] = L'\0'; return 0; }
    // Retry arming on EVERY call until it sticks (don't one-shot): the first FName we
    // see may not be a valid GameText key (e.g. a map's identifier key), which would
    // otherwise permanently fail arming and blank all later, valid lookups.
    if (!g_ggts_impl) {
        g_ggts_searched = true;
        wchar_t tmp[128]; int got = 0;
        for (int i = 0; i < g_ggts_cand_n; i++) {
            if (try_candidate(g_ggts_cands[i], fname, tmp, 128, &got)) {
                g_ggts_impl = reinterpret_cast<FnGetGameTextStr>(g_ggts_cands[i]);
                break;
            }
        }
    }
    if (g_ggts_impl) return resolve_via(g_ggts_impl, fname, nameBuf, cap);
    nameBuf[0] = L'\0';
    return 0;
}

// Resolve Names[0] (the dialogue speaker handle) to the localized display name.
static int read_speaker(void* tt, wchar_t* nameBuf, int cap) {
    return resolve_name_for_fname(read_fname0(tt), nameBuf, cap);
}

void capture_talk(void* result, void* frame) {
    void* mrpa = nullptr; void* locals8 = nullptr;
    read_frame_cands(frame, &mrpa, &locals8);
    void* cands[3] = { result, mrpa, locals8 };   // OutText is usually at mrpa
    wchar_t wbuf[2048];
    int wlen = 0;
    void* talk_base = nullptr;
    for (int i = 0; i < 3; i++) {
        if (cands[i]) {
            wlen = read_talktext_raw(cands[i], wbuf, 2048);
            if (wlen > 0) { talk_base = cands[i]; break; }
        }
    }
    if (wlen <= 0) return;
    wbuf[wlen] = L'\0';

    // Dedup consecutive identical lines (the game re-fetches the same line).
    // Only the hook calls this, so a static buffer is single-threaded.
    static wchar_t s_last[2048]; static int s_last_len = -1;
    if (wlen == s_last_len &&
        memcmp(wbuf, s_last, static_cast<size_t>(wlen) * sizeof(wchar_t)) == 0) return;
    memcpy(s_last, wbuf, (static_cast<size_t>(wlen) + 1) * sizeof(wchar_t));
    s_last_len = wlen;

    // Prepend the speaker (TalkText.Names[0]) as "Name: " when present.
    wchar_t namebuf[128];
    int nlen = read_speaker(talk_base, namebuf, 128);
    wchar_t out[2304];
    int olen = 0;
    if (nlen > 0) {
        for (int j = 0; j < nlen && olen < 2300; j++) out[olen++] = namebuf[j];
        out[olen++] = L':';
        out[olen++] = L' ';
    }
    for (int j = 0; j < wlen && olen < 2303; j++) out[olen++] = wbuf[j];
    out[olen] = L'\0';

    // Strip HTML-like emphasis markup the game embeds in dialogue, e.g.
    // <span style="italic">word</> -- a screen reader would otherwise read the tags
    // ("span style italic ... ") literally. Drop everything between '<' and '>'.
    {
        int w = 0; bool in_tag = false;
        for (int r = 0; r < olen; r++) {
            wchar_t c = out[r];
            if (c == L'<')      in_tag = true;
            else if (c == L'>') in_tag = false;
            else if (!in_tag)   out[w++] = c;
        }
        out[w] = L'\0';
        olen = w;
    }

    // UTF-8 for speech and for the log (worst case 3 bytes per UTF-16 unit).
    char u8[3 * 2304 + 16];
    int u = WideCharToMultiByte(CP_UTF8, 0, out, olen, u8, sizeof(u8) - 1, nullptr, nullptr);
    if (u <= 0) return;

    // Speak DIRECTLY from the native hook (game thread) -- independent of the Lua
    // poll loop, which intermittently dies after a chapter load (PollTalk would
    // then never run). The hook always fires. This only queues: the speech
    // worker talks to the screen reader, never the game thread.
    // (Except right after the Lua side said something that must not be cut off --
    // the skip hint at a scene's start, TalkQueue: then this one line queues.)
    const unsigned long long qu = g_talk_queue_until.exchange(0);
    speech::output(u8, static_cast<size_t>(u), !(qu != 0 && GetTickCount64() < qu));

    // Also publish for the loop to LOG it (it no longer speaks -> no double-speak).
    char nu8[384]; int nu = 0;
    if (nlen > 0) nu = WideCharToMultiByte(CP_UTF8, 0, namebuf, nlen, nu8, sizeof(nu8) - 1, nullptr, nullptr);
    std::lock_guard<std::mutex> lk(g_talk_mtx);
    g_last_talk.assign(u8, static_cast<size_t>(u));
    if (nu > 0) g_last_name.assign(nu8, static_cast<size_t>(nu));
    g_talk_new = true;
}

// SEH-guarded read of the Label param (FName, 8 bytes at Locals+0) from the
// GetTalkText call frame -- a label KNOWN to have text, used once to identify
// the GetTalkText impl among the disassembly candidates.
static uint64_t read_frame_label(void* frame) {
    uint64_t v = 0;
    __try {
        if (frame) {
            uintptr_t f = reinterpret_cast<uintptr_t>(frame);
            void* locals = *reinterpret_cast<void**>(f + 0x28);
            if (locals) v = *reinterpret_cast<uint64_t*>(locals);
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { v = 0; }
    return v;
}

// Hunt the UFunction dispatch `call qword ptr [reg+0xB0]` in a code path:
// linear HDE walk, following up to 3 unconditional rel32 JMPs. POD-only so the
// caller's SEH guard covers it.
static bool scan_for_b0(uintptr_t p, uintptr_t base, uintptr_t size, int maxInstr) {
    int jumps = 0;
    int call_watch = 0;   // >0: saw `mov r64,[r+0xB0]`; expect a `call r64` shortly
    for (int i = 0; i < maxInstr; i++) {
        hde64s hs;
        unsigned int len = hde64_disasm(reinterpret_cast<void*>(p), &hs);
        if ((hs.flags & F_ERROR) || len == 0) return false;
        const bool disp_b0 = (hs.flags & F_DISP32) && hs.disp.disp32 == 0xB0;
        const unsigned mod = (hs.modrm >> 6) & 3;
        const unsigned reg = (hs.modrm >> 3) & 7;
        if (disp_b0 && hs.opcode == 0xFF && reg == 2) return true;        // call [r+0xB0]
        if (disp_b0 && hs.opcode == 0x8B) call_watch = 8;                 // mov r64,[r+0xB0]
        if (call_watch > 0) {
            if (hs.opcode == 0xFF && reg == 2 && mod == 3) return true;   // ... call r64
            call_watch--;
        }
        // do NOT stop at RET: ProcessEvent is branchy with many early returns
        // and the dispatch sits deep. INT3 padding marks the true function end.
        if (hs.opcode == 0xCC) return false;
        if (hs.opcode == 0xE9 && jumps < 3) {
            uintptr_t t = p + len + static_cast<int>(hs.imm.imm32);
            if (t < base || t >= base + size) return false;
            p = t; jumps++; continue;
        }
        p += len;
    }
    return false;
}

// A UE4SS-hooked function begins with an unconditional jump OUT of the game
// module (UE4SS hooks ProcessEvent to power Blueprint RegisterHooks -- which
// our pump tick hooks guarantee exist). That fingerprint identifies the
// ProcessEvent vtable entry without any body pattern-matching.
static bool entry_hook_jump(void* fn, uintptr_t base, uintptr_t size) {
    bool out = false;
    __try {
        uintptr_t p = reinterpret_cast<uintptr_t>(fn);
        if (p >= base && p < base + size) {
            hde64s hs;
            unsigned int len = hde64_disasm(reinterpret_cast<void*>(p), &hs);
            if (!(hs.flags & F_ERROR) && len > 0) {
                uintptr_t t = 0;
                if (hs.opcode == 0xE9) {
                    t = p + len + static_cast<int>(hs.imm.imm32);
                } else if (hs.opcode == 0xFF && ((hs.modrm >> 3) & 7) == 4 && hs.modrm == 0x25) {
                    uintptr_t slot = p + len + static_cast<int>(hs.disp.disp32);
                    t = *reinterpret_cast<uintptr_t*>(slot);
                }
                if (t && (t < base || t >= base + size)) out = true;
            }
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { out = false; }
    return out;
}

// vtable scan for ProcessEvent: the virtual that performs (or whose direct
// callee performs) the `call [reg+0xB0]` UFunction dispatch -- shipping builds
// may keep it in a non-inlined UFunction::Invoke, so direct CALL targets are
// searched one level deep too. SEH-guarded, runs once.
static bool pe_scan_entry(void* fn, uintptr_t base, uintptr_t size) {
    bool found = false;
    __try {
        uintptr_t p = reinterpret_cast<uintptr_t>(fn);
        if (p >= base && p < base + size) {
            if (scan_for_b0(p, base, size, 1200)) {
                found = true;
            } else {
                uintptr_t q = p;
                for (int i = 0; i < 1200 && !found; i++) {
                    hde64s hs;
                    unsigned int len = hde64_disasm(reinterpret_cast<void*>(q), &hs);
                    if ((hs.flags & F_ERROR) || len == 0) break;
                    if (hs.opcode == 0xE8) {
                        uintptr_t t = q + len + static_cast<int>(hs.imm.imm32);
                        if (t >= base && t < base + size && scan_for_b0(t, base, size, 600)) found = true;
                    }
                    if (hs.opcode == 0xCC) break;
                    q += len;
                }
            }
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { found = false; }
    return found;
}

static void pe_find(void* sampleObj) {
    g_pe_searched = true;
    __try {
        HMODULE h = GetModuleHandleW(nullptr);
        auto dos = reinterpret_cast<IMAGE_DOS_HEADER*>(h);
        auto nt  = reinterpret_cast<IMAGE_NT_HEADERS*>(reinterpret_cast<BYTE*>(h) + dos->e_lfanew);
        uintptr_t base = reinterpret_cast<uintptr_t>(h);
        uintptr_t size = nt->OptionalHeader.SizeOfImage;
        void** vt = *reinterpret_cast<void***>(sampleObj);
        g_pe_cand_n = 0;
        // gather ALL candidates -- the right ProcessEvent is picked later by
        // RESULT (whichever makes GetNpcLabel return a real value). UE4SS hooks
        // several virtuals, so the entry-jump fingerprint alone is ambiguous;
        // identify-by-result is what cracked the name resolver too.
        for (int i = 0; i < 150 && g_pe_cand_n < 24; i++) {            // pass 1: hook fingerprint
            if (entry_hook_jump(vt[i], base, size)) {
                g_pe_cand_idx[g_pe_cand_n] = i;
                g_pe_cands[g_pe_cand_n++] = vt[i];
            }
        }
        for (int i = 0; i < 150 && g_pe_cand_n < 24; i++) {            // pass 2: Func-dispatch body
            if (pe_scan_entry(vt[i], base, size)) {
                bool dup = false;
                for (int j = 0; j < g_pe_cand_n; j++) if (g_pe_cand_idx[j] == i) dup = true;
                if (!dup) { g_pe_cand_idx[g_pe_cand_n] = i; g_pe_cands[g_pe_cand_n++] = vt[i]; }
            }
        }
        // pass 3: known ProcessEvent vtable index for this build (location-validated
        // 2026-06-12). Vtable layout is fixed per binary, so seeding the exact index
        // means we NEVER call arbitrary slots (the slot-40..62 brute force corrupted
        // state and crashed on exit). Only this index + fingerprint hits get the
        // safe location validation; nothing else is ever invoked.
        const int knownPE[] = { 63 };
        for (int ki = 0; ki < (int)(sizeof(knownPE) / sizeof(knownPE[0])) && g_pe_cand_n < 24; ki++) {
            int idx = knownPE[ki];
            bool dup = false;
            for (int j = 0; j < g_pe_cand_n; j++) if (g_pe_cand_idx[j] == idx) dup = true;
            if (!dup) { g_pe_cand_idx[g_pe_cand_n] = idx; g_pe_cands[g_pe_cand_n++] = vt[idx]; }
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { g_pe = nullptr; }
}

static bool pe_call(void* obj, void* fn, void* parms) {
    bool ok = false;
    __try { g_pe(obj, fn, parms); ok = true; }
    __except (EXCEPTION_EXECUTE_HANDLER) { ok = false; }
    return ok;
}

static bool pe_try(void* pe, void* obj, void* fn, void* parms) {
    bool ok = false;
    __try { reinterpret_cast<FnProcessEvent>(pe)(obj, fn, parms); ok = true; }
    __except (EXCEPTION_EXECUTE_HANDLER) { ok = false; }
    return ok;
}

// Validate a ProcessEvent candidate UNAMBIGUOUSLY: call K2_GetActorLocation
// through it and check the returned FVector is the actor's real (non-origin)
// world position. Unlike an FName (whose valid "empty" is 0, indistinguishable
// from a dead call), a placed actor's location is never origin -- so this tells
// "call works" from "call broken" with certainty.
static bool pe_loc_ok(void* pe, void* actor, void* locFn) {
    bool ok = false;
    __try {
        unsigned char buf[0x20];
        memset(buf, 0, sizeof(buf));
        reinterpret_cast<FnProcessEvent>(pe)(actor, locFn, buf);
        float x = *reinterpret_cast<float*>(buf + 0);
        float y = *reinterpret_cast<float*>(buf + 4);
        float z = *reinterpret_cast<float*>(buf + 8);
        float m = (x < 0 ? -x : x) + (y < 0 ? -y : y) + (z < 0 ? -z : z);
        if (m > 1.0f && m < 1.0e9f) ok = true;
    } __except (EXCEPTION_EXECUTE_HANDLER) { ok = false; }
    return ok;
}

// Pick the real ProcessEvent from candidates by location result. SEH per try.
static bool pe_validate(void* actor, void* locFn) {
    if (g_pe) return true;
    if (!locFn) return false;
    for (int i = 0; i < g_pe_cand_n; i++) {
        if (pe_loc_ok(g_pe_cands[i], actor, locFn)) {
            g_pe = reinterpret_cast<FnProcessEvent>(g_pe_cands[i]);
            g_pe_idx = g_pe_cand_idx[i];
            g_pe_validated = true;
            return true;
        }
    }
    return false;
}

// Identify the GetTalkText impl among the pre-hook candidates by calling each
// with a label that REAL dialogue used; the one producing readable text wins.
static void gtt_identify(uint64_t lbl) {
    if (g_gtt_impl) return;
    if (lbl == 0) lbl = g_known_label;     // fall back to a label seen in real dialogue
    if (lbl == 0) return;
    for (int i = 0; i < g_gtt_cand_n; i++) {
        __try {
            memset(g_talk_buf, 0, sizeof(g_talk_buf));
            reinterpret_cast<FnTalkImpl>(g_gtt_cands[i])(lbl, g_talk_buf);
            wchar_t tmp[256];
            if (read_talktext_raw(g_talk_buf, tmp, 256) > 0) {
                g_gtt_impl = reinterpret_cast<FnTalkImpl>(g_gtt_cands[i]);
                break;
            }
        } __except (EXCEPTION_EXECUTE_HANDLER) {}
    }
}

void hk_gtt(void* ctx, void* frame, void* result) {
    if (g_gtt_orig) g_gtt_orig(ctx, frame, result);
    if (g_known_label == 0) {
        uint64_t lb = read_frame_label(frame);
        if (lb) g_known_label = lb;
    }
    capture_talk(result, frame);
}


int l_speak(lua_State* L) {
    if (lua_type(L, 1) != LUA_TSTRING) { lua_pushboolean(L, 0); return 1; }

    // Don't trust the length lua_tolstring/luaL_checklstring report — they
    // were observed to return 0 for long Lua strings even when #text on
    // the Lua side reports the right value. Likely an ABI mismatch
    // between our statically-linked Lua and UE4SS's runtime Lua. Lua
    // strings are null-terminated internally, so strlen gives the
    // correct byte count for any string without embedded NULs (game text
    // never has them).
    const char* s = lua_tolstring(L, 1, nullptr);
    size_t len = s ? strlen(s) : 0;

    bool interrupt = lua_isboolean(L, 2) ? (lua_toboolean(L, 2) != 0) : true;

    // Only queues the text (UTF-8, as Lua has it); the speech worker hands it
    // to the screen reader. Never blocks the calling thread on speech.
    speech::output(s, len, interrupt);
    lua_pushboolean(L, len > 0 ? 1 : 0);
    return 1;
}

int l_silence(lua_State* L) {
    speech::silence();
    lua_pushboolean(L, 1);
    return 1;
}

int l_is_supported(lua_State* L) {
    lua_pushboolean(L, speech::is_supported() ? 1 : 0);
    return 1;
}

int l_detect(lua_State* L) {
    const std::string name = speech::backend_name();
    if (name.empty()) { lua_pushnil(L); return 1; }
    lua_pushlstring(L, name.data(), name.size());
    return 1;
}

int l_prefer_sapi(lua_State* L) {
    bool prefer = lua_isboolean(L, 1) ? (lua_toboolean(L, 1) != 0) : true;
    speech::prefer_sapi(prefer);
    lua_pushboolean(L, 1);
    return 1;
}

// Install the GetTalkText hook. Lua passes the UFunction's address; its native
// exec (Func) is at UFunction+0xB0 (verified by the function prologue there).
static bool install_func_hook(uintptr_t ufunc, void* cb, void** orig) {
    if (ufunc < 0x10000) return false;
    void* func = *reinterpret_cast<void**>(ufunc + 0xB0);   // UFunction::Func (confirmed)
    return func && MH_CreateHook(func, cb, orig) == MH_OK && MH_EnableHook(func) == MH_OK;
}
int l_install_talk_hook(lua_State* L) {
    uintptr_t ufunc = static_cast<uintptr_t>(arg_int(L, 1));
    // collect GetTalkText impl candidates BEFORE MinHook patches the exec: the
    // NPC probe calls the impl directly (silent -- our hook never fires for it)
    if (ufunc >= 0x10000 && g_gtt_cand_n == 0) {
        void* exec = nullptr;
        __try { exec = *reinterpret_cast<void**>(ufunc + 0xB0); }
        __except (EXCEPTION_EXECUTE_HANDLER) { exec = nullptr; }
        uintptr_t rvas[16]; int cnt = 0;
        if (exec) find_impl_call(exec, rvas, &cnt, 16);
        uintptr_t base = reinterpret_cast<uintptr_t>(GetModuleHandleW(nullptr));
        for (int i = 0; i < cnt; i++) {
            int c = 0;
            for (int j = 0; j < cnt; j++) if (rvas[j] == rvas[i]) c++;
            if (c == 1 && g_gtt_cand_n < 16) g_gtt_cands[g_gtt_cand_n++] = base + rvas[i];
        }
    }
    bool ok = install_func_hook(ufunc,
                                reinterpret_cast<void*>(&hk_gtt), reinterpret_cast<void**>(&g_gtt_orig));
    lua_pushboolean(L, ok ? 1 : 0); return 1;
}

// NpcProbe(actorAddr, getPlacementDataUFuncAddr)
//   -> ok(bool), talkable(bool), name(string|nil), debug(string)
// Reads the NPC's placement row natively (TextLabel/EventLabels/path actions)
// and, when a TextLabel exists, asks the talk database for its entry to fetch
// the localized speaker name via the existing resolver. Fully SEH-guarded.
// NpcName(actorAddr) -> localized NPC name | nil, debug. The NPC's name handle IS
// its placement TextLabel: confirmed by RE -- the dialogue speaker FName (Names[0])
// equals the actor's PlacementData.TextLabel exactly, e.g. CN_NP_PLL_020100_0000,
// and GetGameTextString(thatLabel) returns the localized name ("Wache"). So we read
// the FName at actor+0xA10 and resolve it straight through GetGameTextString -- no
// GetTalkText, no ProcessEvent, no contact required. The resolver self-arms by
// result on first use (the placement label is a valid probe). All SEH-guarded.
int l_npc_name(lua_State* L) {
    void* actor = reinterpret_cast<void*>(static_cast<uintptr_t>(arg_int(L, 1)));
    uint64_t lbl = 0; int nlen = 0;
    wchar_t namew[128]; namew[0] = L'\0';
    if (actor) {
        __try { lbl = *reinterpret_cast<uint64_t*>(reinterpret_cast<uintptr_t>(actor) + 0xA10); }
        __except (EXCEPTION_EXECUTE_HANDLER) { lbl = 0; }
    }
    if ((uint32_t)(lbl & 0xFFFFFFFFu) != 0)
        nlen = resolve_name_for_fname(lbl, namew, 128);
    if (nlen > 0) {
        char u8[256];
        int u = WideCharToMultiByte(CP_UTF8, 0, namew, nlen, u8, sizeof(u8) - 1, nullptr, nullptr);
        if (u > 0) lua_pushlstring(L, u8, static_cast<size_t>(u)); else lua_pushnil(L);
    } else {
        lua_pushnil(L);
    }
    char dbg[96];
    std::snprintf(dbg, sizeof(dbg), "lblidx=%u impl=%d nlen=%d",
                  (unsigned)(lbl & 0xFFFFFFFFu), g_ggts_impl ? 1 : 0, nlen);
    lua_pushstring(L, dbg);
    return 2;
}

int l_npc_probe(lua_State* L) {
    void* actor = reinterpret_cast<void*>(static_cast<uintptr_t>(arg_int(L, 1)));
    void* pfn   = reinterpret_cast<void*>(static_cast<uintptr_t>(arg_int(L, 2)));
    void* lfn   = reinterpret_cast<void*>(static_cast<uintptr_t>(arg_int(L, 3, 0)));
    void* locfn = reinterpret_cast<void*>(static_cast<uintptr_t>(arg_int(L, 4, 0)));
    if (!actor || !pfn) {
        lua_pushboolean(L, 0); lua_pushboolean(L, 0); lua_pushnil(L); lua_pushstring(L, "bad args");
        return 4;
    }
    if (!g_pe_searched) pe_find(actor);
    if (!g_pe) pe_validate(actor, locfn);   // identify the real ProcessEvent by KNOWN location
    if (!g_pe) {
        char dbg[96];
        std::snprintf(dbg, sizeof(dbg), "ProcessEvent unvalidated (cands=%d)", g_pe_cand_n);
        lua_pushboolean(L, 0); lua_pushboolean(L, 0); lua_pushnil(L); lua_pushstring(L, dbg);
        return 4;
    }
    memset(g_place_buf, 0, 0x400);
    if (!pe_call(actor, pfn, g_place_buf)) {
        lua_pushboolean(L, 0); lua_pushboolean(L, 0); lua_pushnil(L); lua_pushstring(L, "PE call faulted");
        return 4;
    }
    // PlacementInfoData offsets from the object dump (stable for this build):
    // TextLabel FName @0x10, InvalidRadarIcon @0x28, FCmd ids @0xA8..0xC0,
    // EventLabel_A..E FNames @0x128/0x190/0x1F8/0x260/0x2C8.
    int      textIdx   = *reinterpret_cast<int*>(g_place_buf + 0x10);
    uint64_t textFname = *reinterpret_cast<uint64_t*>(g_place_buf + 0x10);
    static const int evoff[5] = { 0x128, 0x190, 0x1F8, 0x260, 0x2C8 };
    static const int fcoff[4] = { 0xA8, 0xB0, 0xB8, 0xC0 };
    int ev = 0, fc = 0;
    for (int i = 0; i < 5; i++) if (*reinterpret_cast<int*>(g_place_buf + evoff[i]) != 0) ev++;
    for (int i = 0; i < 4; i++) if (*reinterpret_cast<int*>(g_place_buf + fcoff[i]) > 0) fc++;
    int noicon = g_place_buf[0x28] ? 1 : 0;
    // the NPC's own label (GetNpcLabel: a single FName out -- placement proved
    // all-zero on real maps, but the label keys the talk database directly)
    uint64_t nlabel = 0;
    if (lfn) {
        memset(g_place_buf, 0, 0x40);
        if (pe_call(actor, lfn, g_place_buf)) nlabel = *reinterpret_cast<uint64_t*>(g_place_buf);
    }
    // talk-database probe: prefer the placement TextLabel, else the npc label
    uint64_t probeLabel = (textIdx != 0) ? textFname : nlabel;
    int tlen = 0, nlen = 0;
    wchar_t namew[128]; namew[0] = L'\0';
    if ((int)(probeLabel & 0xFFFFFFFFu) != 0) {
        gtt_identify(probeLabel);
        if (g_gtt_impl) {
            __try {
                g_gtt_impl(probeLabel, g_talk_buf);
                wchar_t tmp[512];
                tlen = read_talktext_raw(g_talk_buf, tmp, 512);
                if (tlen > 0) nlen = read_speaker(g_talk_buf, namew, 128);
            } __except (EXCEPTION_EXECUTE_HANDLER) { tlen = 0; nlen = 0; }
        }
    }
    bool talkable = (textIdx != 0) || ev > 0 || fc > 0 || tlen > 0;
    lua_pushboolean(L, 1);
    lua_pushboolean(L, talkable ? 1 : 0);
    if (nlen > 0) {
        char u8[512];
        int u = WideCharToMultiByte(CP_UTF8, 0, namew, nlen, u8, sizeof(u8) - 1, nullptr, nullptr);
        if (u > 0) lua_pushlstring(L, u8, static_cast<size_t>(u)); else lua_pushnil(L);
    } else {
        lua_pushnil(L);
    }
    char dbg[224];
    std::snprintf(dbg, sizeof(dbg), "pe=%d cands=%d text=%d ev=%d fc=%d icon=%d lbl=%d tlen=%d nlen=%d gtt=%d",
                  g_pe_idx, g_pe_cand_n, textIdx, ev, fc, noicon, (int)(nlabel & 0xFFFFFFFFu), tlen, nlen, g_gtt_cand_n);
    lua_pushstring(L, dbg);
    return 4;
}

// Resolve GetGameTextString's native impl (for speaker-name lookup) from its
// UFunction address: read the exec (Func at +0xB0) and find its impl call.
// Returns a short diagnostic string (impl RVA + candidate count) for logging.
int l_install_gametext_resolver(lua_State* L) {
    uintptr_t ufunc = static_cast<uintptr_t>(arg_int(L, 1));
    void* exec = nullptr;
    if (ufunc >= 0x10000) {
        __try { exec = *reinterpret_cast<void**>(ufunc + 0xB0); }
        __except (EXCEPTION_EXECUTE_HANDLER) { exec = nullptr; }
    }
    uintptr_t rvas[16]; int cnt = 0;
    if (exec) find_impl_call(exec, rvas, &cnt, 16);
    uintptr_t base = reinterpret_cast<uintptr_t>(GetModuleHandleW(nullptr));
    // Keep only singly-called in-image targets as impl candidates: the param-read
    // machinery is called once per parameter (appears >=2x); the impl is called
    // exactly once. read_speaker tries these and keeps whichever returns a name.
    g_ggts_impl = nullptr; g_ggts_searched = false; g_ggts_cand_n = 0;
    for (int i = 0; i < cnt; i++) {
        int c = 0; for (int j = 0; j < cnt; j++) if (rvas[j] == rvas[i]) c++;
        if (c == 1 && g_ggts_cand_n < 16) g_ggts_cands[g_ggts_cand_n++] = base + rvas[i];
    }
    char buf[256]; int n = 0;
    n += std::snprintf(buf + n, sizeof(buf) - n, "calls=%d singles=%d [", cnt, g_ggts_cand_n);
    for (int i = 0; i < cnt && n < static_cast<int>(sizeof(buf)) - 16; i++)
        n += std::snprintf(buf + n, sizeof(buf) - n, "%llX ", static_cast<unsigned long long>(rvas[i]));
    std::snprintf(buf + n, sizeof(buf) - n, "]");
    lua_pushstring(L, buf);
    return 1;
}
// Last resolved speaker display name (persists; nil until any dialogue spoke).
int l_last_speaker(lua_State* L) {
    std::lock_guard<std::mutex> lk(g_talk_mtx);
    if (!g_last_name.empty()) lua_pushlstring(L, g_last_name.data(), g_last_name.size());
    else lua_pushnil(L);
    return 1;
}

// Returns the last captured dialogue line(s) once, then clears (nil if nothing new).
int l_poll_talk(lua_State* L) {
    std::lock_guard<std::mutex> lk(g_talk_mtx);
    if (g_talk_new && !g_last_talk.empty()) {
        g_talk_new = false;
        lua_pushlstring(L, g_last_talk.data(), g_last_talk.size());
        return 1;
    }
    lua_pushnil(L);
    return 1;
}

// TalkQueue(ms): the next dialogue line that comes within ms milliseconds is queued
// after what is being said instead of cutting it off (the skip hint at the start of a
// scene, 2026-11-18: the scene's first line came right after it). 0 turns it off.
int l_talk_queue(lua_State* L) {
    const lua_Integer ms = arg_int(L, 1, 0);
    g_talk_queue_until.store(ms > 0 ? GetTickCount64() + static_cast<unsigned long long>(ms) : 0);
    lua_pushboolean(L, 1);
    return 1;
}

// ---- Spatial audio (phase 4 / Pillar A): Steam Audio HRTF beacons ----
int l_audio_init(lua_State* L)     { lua_pushboolean(L, SA_Init()); return 1; }
int l_audio_shutdown(lua_State* L) { SA_Shutdown(); return 0; }
int l_audio_status(lua_State* L)   { lua_pushstring(L, SA_Status()); return 1; }
int l_audio_test(lua_State* L)     { SA_TestTone((int)arg_int(L, 1)); return 0; }
int l_audio_set_listener(lua_State* L) {
    SA_SetListener((float)arg_num(L, 1), (float)arg_num(L, 2), (float)arg_num(L, 3));
    return 0;
}
// AudioSetRanges(objRange, wallRange [, objSlopeDb, wallSlopeDb]): the audible ranges (world
// units) and how much quieter per doubling of the distance, see SA_SetRanges
int l_audio_set_ranges(lua_State* L) {
    SA_SetRanges((float)arg_num(L, 1), (float)arg_num(L, 2),
                 lua_isnumber(L, 3) ? (float)lua_tonumber(L, 3) : 0.0f,
                 lua_isnumber(L, 4) ? (float)lua_tonumber(L, 4) : 0.0f);
    return 0;
}
int l_audio_set_source(lua_State* L) {
    SA_SetSource((int)arg_int(L, 1), lua_toboolean(L, 2),
                 (float)arg_num(L, 3), (float)arg_num(L, 4), (float)arg_num(L, 5),
                 (int)arg_int(L, 6, 0));
    return 0;
}
// AudioSetPings(id, farUnits, slowest): a source's own ping rate (SA_SetPings)
int l_audio_set_pings(lua_State* L) {
    SA_SetPings((int)arg_int(L, 1), (float)arg_num(L, 2), (float)arg_num(L, 3));
    return 0;
}
// AudioPingNow(id): a source just switched on pings at once (SA_PingNow)
int l_audio_ping_now(lua_State* L) {
    SA_PingNow((int)arg_int(L, 1));
    return 0;
}
// AudioSetReverb(rtLow, rtHigh, preDelayMs, size, hiCut, wet): the room (SA_SetReverb)
int l_audio_set_reverb(lua_State* L) {
    SA_SetReverb((float)arg_num(L, 1), (float)arg_num(L, 2), (float)arg_num(L, 3),
                 (float)arg_num(L, 4), (float)arg_num(L, 5), (float)arg_num(L, 6));
    return 0;
}
// AudioSetOcclusion(id, gain, cutoffHz): a wall between a source and you (SA_SetOcclusion)
int l_audio_set_occlusion(lua_State* L) {
    SA_SetOcclusion((int)arg_int(L, 1), (float)arg_num(L, 2), (float)arg_num(L, 3));
    return 0;
}
// AudioSetEcho(i, dirX, dirY, dirZ, delayMs, gain, cutoffHz): a wall's echo (SA_SetEcho)
int l_audio_set_echo(lua_State* L) {
    SA_SetEcho((int)arg_int(L, 1), (float)arg_num(L, 2), (float)arg_num(L, 3), (float)arg_num(L, 4),
               (float)arg_num(L, 5), (float)arg_num(L, 6), (float)arg_num(L, 7));
    return 0;
}
// AudioSetRoom(r, rtLow, rtMid, rtHigh, preDelayMs, size, hiCut, wet, weight [, flat]): a
// room (SA_SetRoom)
int l_audio_set_room(lua_State* L) {
    SA_SetRoom((int)arg_int(L, 1), (float)arg_num(L, 2), (float)arg_num(L, 3), (float)arg_num(L, 4),
               (float)arg_num(L, 5), (float)arg_num(L, 6), (float)arg_num(L, 7), (float)arg_num(L, 8),
               (float)arg_num(L, 9), lua_isnumber(L, 10) ? (float)lua_tonumber(L, 10) : 0.0f);
    return 0;
}
// AudioSetSendFalloff(refUnits, slopeDb): outdoors far sounds feed the reverb less
int l_audio_set_send_falloff(lua_State* L) {
    SA_SetSendFalloff((float)arg_num(L, 1), (float)arg_num(L, 2));
    return 0;
}
// AudioRoomEnergy(rtMid, size) -> the reverb's energy for a unit impulse at wet 1
int l_audio_room_energy(lua_State* L) {
    lua_pushnumber(L, SA_RoomEnergy((float)arg_num(L, 1), (float)arg_num(L, 2)));
    return 1;
}
// AudioSetRoomWalls(front, right, back, left [, base, echoRef, lean]): where the walls are
// (SA_SetRoomWalls)
int l_audio_set_room_walls(lua_State* L) {
    SA_SetRoomWalls((float)arg_num(L, 1), (float)arg_num(L, 2), (float)arg_num(L, 3), (float)arg_num(L, 4),
                    lua_isnumber(L, 5) ? (float)lua_tonumber(L, 5) : 0.0f,
                    lua_isnumber(L, 6) ? (float)lua_tonumber(L, 6) : 0.0f,
                    lua_isnumber(L, 7) ? (float)lua_tonumber(L, 7) : 0.0f);
    return 0;
}
// AudioEchoCount() -> how many echo directions the shim renders
int l_audio_echo_count(lua_State* L) {
    lua_pushinteger(L, SA_EchoCount());
    return 1;
}
// AudioSetRoomTilt(tilt): more of the tail from the walls' side (SA_SetRoomTilt)
int l_audio_set_room_tilt(lua_State* L) {
    SA_SetRoomTilt((float)arg_num(L, 1));
    return 0;
}
// AudioSetSpace(i, x, y, z, halfWidth, mouthArea, rtLow, rtMid, rtHigh, preDelayMs, size,
// hiCut, wet, flutterMs, flutterFb, flutterGain, flutterFc): a space beside you, heard from its
// mouth (SA_SetSpace); wet <= 0 switches it off
int l_audio_set_space(lua_State* L) {
    float v[16];
    for (int k = 0; k < 16; ++k) v[k] = (float)arg_num(L, k + 2);
    SA_SetSpace((int)arg_int(L, 1), v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8], v[9], v[10], v[11],
                v[12], v[13], v[14], v[15]);
    return 0;
}
// AudioSpaceCount() -> how many spaces beside you the shim renders at once
int l_audio_space_count(lua_State* L) {
    lua_pushinteger(L, SA_SpaceCount());
    return 1;
}
// AudioSetSourcePath(id, x, y, z, pathLen, gain, cutoffHz): a sound's way around a corner
int l_audio_set_source_path(lua_State* L) {
    SA_SetSourcePath((int)arg_int(L, 1), (float)arg_num(L, 2), (float)arg_num(L, 3), (float)arg_num(L, 4),
                     (float)arg_num(L, 5), (float)arg_num(L, 6), (float)arg_num(L, 7));
    return 0;
}
// AudioLoadCue(cueType, path[, lufs[, pitch[, loop]]]) -> ok, seconds, fileSeconds, lufs, gainDb:
// a category's cue file, the silence after its sound cut off; with lufs (the objects' cues, the
// walls') leveled to that loudness, without (the one-shots) to a peak of 0.9; pitch 2 = an
// octave up; loop = true: it runs on without an end (the walls). The rest says what was done:
// the cue's length and the file's, the sound's loudness in the file, the gain (CueLevel.h).
int l_audio_load_cue(lua_State* L) {
    const float target = lua_type(L, 3) == LUA_TNUMBER ? (float)lua_tonumber(L, 3)
                                                       : std::numeric_limits<float>::quiet_NaN();
    SA_CueInfo info{};
    const float pitch = lua_type(L, 4) == LUA_TNUMBER ? (float)lua_tonumber(L, 4) : 1.0f;
    const int ok = SA_LoadCue((int)arg_int(L, 1), arg_str(L, 2), target, pitch, lua_toboolean(L, 5), &info);
    lua_pushboolean(L, ok);
    if (!ok) return 1;
    lua_pushnumber(L, info.seconds);
    lua_pushnumber(L, info.fileSeconds);
    lua_pushnumber(L, info.lufs);
    lua_pushnumber(L, info.gainDb);
    return 5;
}
int l_audio_play_cue(lua_State* L) {
    SA_PlayCue((int)arg_int(L, 1));
    return 0;
}

// ===== Keyboard guard: a low-level hook that OWNS our hotkey combos =====
// SetWindowsHookEx(WH_KEYBOARD_LL) sees every keystroke before the game's input
// layer. Registered combos (e.g. Ctrl+Enter, Ctrl+arrows) are swallowed -- the
// game never receives them (no more characters stepping on Ctrl+arrow, no NPC
// dialogue on Ctrl+Enter) -- and queued for Lua, which polls and dispatches.
// Scope-limited: only while the game window is foreground; our own SendInput
// arrows carry LLKHF_INJECTED and always pass; everything else passes to the
// next hook in the chain (screen readers keep their own hotkeys).
namespace keyguard {

// POD-only state guarded by a critical section: the hook proc runs on every
// keystroke system-wide, so it must be exception-armored (SEH) and free of C++
// unwinding -- no std containers in the hot path.
struct Combo { int vk; int ctrl, shift, alt; int id; };

CRITICAL_SECTION g_kcs;
LONG             g_kcs_init = 0;
Combo            g_combos[32];
int              g_combo_n = 0;
int              g_queue[64];
int              g_queue_n = 0;
TypeKeys         g_type;             // what is typed for a search (the world map's)
ULONGLONG        g_type_until = 0;   // a search listens until then (GetTickCount64)

void ensure_cs() {
    if (InterlockedCompareExchange(&g_kcs_init, 1, 0) == 0) {
        InitializeCriticalSection(&g_kcs);
        InterlockedExchange(&g_kcs_init, 2);
    }
    while (g_kcs_init != 2) Sleep(0);
}

bool game_foreground() {
    HWND fg = GetForegroundWindow();
    if (!fg) return false;
    DWORD pid = 0;
    GetWindowThreadProcessId(fg, &pid);
    return pid == GetCurrentProcessId();
}

// The character a key gives in the game window's keyboard layout, without Shift or Caps Lock
// (0: none, or a dead key). Flag 4: the layout's dead-key state stays as it is.
static unsigned key_char(int vk, int scan) {
    BYTE keys[256] = {};
    WCHAR buf[8] = {};
    HWND fg = GetForegroundWindow();
    const HKL layout = GetKeyboardLayout(fg ? GetWindowThreadProcessId(fg, nullptr) : 0);
    return ToUnicodeEx((UINT)vk, (UINT)scan, keys, buf, 8, 4, layout) == 1 ? (unsigned)buf[0] : 0u;
}

// POD body so the SEH wrapper below is legal; returns 1 to swallow, 0 to pass.
static int ll_match(WPARAM wp, LPARAM lp) {
    const KBDLLHOOKSTRUCT* k = reinterpret_cast<const KBDLLHOOKSTRUCT*>(lp);
    if (k->flags & LLKHF_INJECTED) return 0;
    const int down = (wp == WM_KEYDOWN || wp == WM_SYSKEYDOWN) ? 1 : 0;
    const int up   = (wp == WM_KEYUP   || wp == WM_SYSKEYUP) ? 1 : 0;
    if (!down && !up) return 0;
    if (!game_foreground()) {
        // (a letter let go in another window: no longer held here)
        if (up) {
            EnterCriticalSection(&g_kcs);
            g_type.event((int)k->vkCode, (int)k->scanCode, false, false, false, [](int, int) { return 0u; });
            LeaveCriticalSection(&g_kcs);
        }
        return 0;
    }
    const int ctrl  = (GetAsyncKeyState(VK_CONTROL) & 0x8000) ? 1 : 0;
    const int shift = (GetAsyncKeyState(VK_SHIFT)   & 0x8000) ? 1 : 0;
    const int alt   = ((GetAsyncKeyState(VK_MENU)   & 0x8000) != 0 || (k->flags & LLKHF_ALTDOWN) != 0) ? 1 : 0;
    const bool win  = ((GetAsyncKeyState(VK_LWIN) | GetAsyncKeyState(VK_RWIN)) & 0x8000) != 0;
    const bool plain = !ctrl && !alt && !win;
    const bool on = GetTickCount64() < g_type_until;
    const unsigned ch = (on && plain && down) ? key_char((int)k->vkCode, (int)k->scanCode) : 0u;   // (not under the lock)
    int swallow = 0;
    EnterCriticalSection(&g_kcs);
    if (g_type.event((int)k->vkCode, (int)k->scanCode, down != 0, on, plain, [ch](int, int) { return ch; })) swallow = 1;
    for (int i = 0; i < g_combo_n && !swallow; i++) {
        const Combo& c = g_combos[i];
        if (c.vk == (int)k->vkCode && c.ctrl == ctrl && c.shift == shift && c.alt == alt) {
            if (down && g_queue_n < 64) g_queue[g_queue_n++] = c.id;
            swallow = 1;
            break;
        }
    }
    LeaveCriticalSection(&g_kcs);
    return swallow;
}

LRESULT CALLBACK ll_proc(int code, WPARAM wp, LPARAM lp) {
    int swallow = 0;
    if (code == HC_ACTION && g_kcs_init == 2) {
        __try { swallow = ll_match(wp, lp); }
        __except (EXCEPTION_EXECUTE_HANDLER) { swallow = 0; }
    }
    if (swallow) return 1;
    return CallNextHookEx(nullptr, code, wp, lp);
}

DWORD WINAPI thread_main(LPVOID) {
    SetWindowsHookExW(WH_KEYBOARD_LL, ll_proc, GetModuleHandleW(nullptr), 0);
    MSG msg;
    while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    return 0;
}

void ensure_started() {
    static std::once_flag once;
    std::call_once(once, [] {
        ensure_cs();
        HANDLE h = CreateThread(nullptr, 0, thread_main, nullptr, 0, nullptr);
        if (h) CloseHandle(h);
    });
}

} // namespace keyguard

// Hold/release the arrow keys via synthesized hardware input (SendInput), so the
// auto-walk drives the game through its OWN input path: native walk speed,
// footstep sounds, animations, encounters. Args: up, down, left, right (booleans).
// Diff-based: events are only sent on state transitions; all keys must be
// released by calling with four falses (the Lua walker does this on every stop).
void send_arrow_key(WORD vk, bool down) {
    INPUT in{};
    in.type = INPUT_KEYBOARD;
    in.ki.wVk = vk;
    in.ki.wScan = (WORD)MapVirtualKeyW(vk, MAPVK_VK_TO_VSC);
    in.ki.dwFlags = KEYEVENTF_EXTENDEDKEY | (down ? 0 : KEYEVENTF_KEYUP);
    SendInput(1, &in, sizeof(INPUT));
}
int l_hold_keys(lua_State* L) {
    static bool held[4] = { false, false, false, false };
    static const WORD vks[4] = { VK_UP, VK_DOWN, VK_LEFT, VK_RIGHT };
    for (int i = 0; i < 4; ++i) {
        bool want = lua_toboolean(L, i + 1) != 0;
        if (want != held[i]) {
            send_arrow_key(vks[i], want);
            held[i] = want;
        }
    }
    return 0;
}

// KeyEvent(vk, down): one synthesized key transition (SendInput), for keys other than
// the arrows -- the walker presses E itself to open a door on its route. Not an
// extended key (letters); the Lua side releases what it pressed.
int l_key_event(lua_State* L) {
    WORD vk = (WORD)arg_int(L, 1);
    bool down = lua_toboolean(L, 2) != 0;
    INPUT in{};
    in.type = INPUT_KEYBOARD;
    in.ki.wVk = vk;
    in.ki.wScan = (WORD)MapVirtualKeyW(vk, MAPVK_VK_TO_VSC);
    in.ki.dwFlags = down ? 0 : KEYEVENTF_KEYUP;
    lua_pushboolean(L, SendInput(1, &in, sizeof(INPUT)) == 1);
    return 1;
}

// GuardCombo(id, vk, ctrl, shift, alt): register a combo to swallow + queue.
int l_guard_combo(lua_State* L) {
    keyguard::ensure_started();
    keyguard::Combo c;
    c.id    = (int)arg_int(L, 1);
    c.vk    = (int)arg_int(L, 2);
    c.ctrl  = lua_toboolean(L, 3) ? 1 : 0;
    c.shift = lua_toboolean(L, 4) ? 1 : 0;
    c.alt   = lua_toboolean(L, 5) ? 1 : 0;
    EnterCriticalSection(&keyguard::g_kcs);
    if (keyguard::g_combo_n < 32) keyguard::g_combos[keyguard::g_combo_n++] = c;
    LeaveCriticalSection(&keyguard::g_kcs);
    return 0;
}

// TypeCapture(on): true: the letters typed in the game's window belong to a search for the next
// second (kept from the game, TypePoll has them); false: they are the game's again. The Lua side
// asks anew all the time while its screen is up, so if it ever stops, the game gets its keys
// back by itself.
int l_type_capture(lua_State* L) {
    const bool on = lua_toboolean(L, 1) != 0;
    if (on) keyguard::ensure_started();
    if (keyguard::g_kcs_init != 2) return 0;
    const ULONGLONG now = GetTickCount64();
    EnterCriticalSection(&keyguard::g_kcs);
    if (now >= keyguard::g_type_until) keyguard::g_type.n = 0;   // (nothing left over from the last one)
    keyguard::g_type_until = on ? now + 1000 : 0;
    LeaveCriticalSection(&keyguard::g_kcs);
    return 0;
}

// TypePoll() -> what was typed since the last poll, { letter, scan code, letter, scan code, ... }
// (letters in UTF-8, "" for one of TypeKeys::beside's keys that is no letter in this layout),
// or nothing.
int l_type_poll(lua_State* L) {
    TypeKeys::Key keys[TypeKeys::MAX];
    int n = 0;
    if (keyguard::g_kcs_init == 2) {
        EnterCriticalSection(&keyguard::g_kcs);
        n = keyguard::g_type.n;
        for (int i = 0; i < n; ++i) keys[i] = keyguard::g_type.queue[i];
        keyguard::g_type.n = 0;
        LeaveCriticalSection(&keyguard::g_kcs);
    }
    if (n == 0) return 0;
    lua_createtable(L, 2 * n, 0);
    for (int i = 0; i < n; ++i) {
        char u8[8];
        const wchar_t w = (wchar_t)keys[i].ch;
        const int len = w ? WideCharToMultiByte(CP_UTF8, 0, &w, 1, u8, sizeof u8, nullptr, nullptr) : 0;
        lua_pushlstring(L, u8, (size_t)(len > 0 ? len : 0));
        lua_rawseti(L, -2, 2 * i + 1);
        lua_pushinteger(L, keys[i].scan);
        lua_rawseti(L, -2, 2 * i + 2);
    }
    return 1;
}

// GuardPoll() -> array of combo ids pressed since the last poll.
int l_guard_poll(lua_State* L) {
    int ids[64]; int n = 0;
    if (keyguard::g_kcs_init == 2) {
        EnterCriticalSection(&keyguard::g_kcs);
        n = keyguard::g_queue_n;
        for (int i = 0; i < n; ++i) ids[i] = keyguard::g_queue[i];
        keyguard::g_queue_n = 0;
        LeaveCriticalSection(&keyguard::g_kcs);
    }
    lua_createtable(L, n, 0);
    for (int i = 0; i < n; ++i) {
        lua_pushinteger(L, ids[i]);
        lua_rawseti(L, -2, i + 1);
    }
    return 1;
}

// Screenshot(path) -> ok(bool). Captures the game's own top-level window to a
// 32bpp BMP at `path`, using PrintWindow with PW_RENDERFULLCONTENT (0x2) so it
// grabs the real DirectX frame in windowed/borderless mode. This is our OWN GDI
// capture -- it never touches the engine's high-res screenshot path (which crashes
// this build), so it cannot crash the game. (Fullscreen-EXCLUSIVE may come back
// black; if so the user should switch the game to borderless/windowed.) The shim
// runs INSIDE the game process, so we find the window by our own PID -- no
// dependency on which window is foreground.
static BOOL CALLBACK ss_enum_proc(HWND h, LPARAM lp) {
    DWORD wpid = 0; GetWindowThreadProcessId(h, &wpid);
    if (wpid == GetCurrentProcessId() && IsWindowVisible(h) && GetWindow(h, GW_OWNER) == nullptr) {
        RECT r; GetClientRect(h, &r);
        if ((r.right - r.left) > 200 && (r.bottom - r.top) > 200) {
            *reinterpret_cast<HWND*>(lp) = h;
            return FALSE;   // first big visible top-level window of our process = the game
        }
    }
    return TRUE;
}
int l_screenshot(lua_State* L) {
    const char* path = arg_str(L, 1);
    HWND hwnd = nullptr;
    EnumWindows(ss_enum_proc, reinterpret_cast<LPARAM>(&hwnd));
    bool ok = false;
    if (hwnd) {
        RECT rc; GetClientRect(hwnd, &rc);
        int w = rc.right - rc.left, h = rc.bottom - rc.top;
        if (w > 0 && h > 0) {
            HDC hdcWin = GetDC(hwnd);
            HDC hdcMem = CreateCompatibleDC(hdcWin);
            BITMAPINFO bi; memset(&bi, 0, sizeof(bi));
            bi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
            bi.bmiHeader.biWidth = w;
            bi.bmiHeader.biHeight = -h;            // negative -> top-down rows
            bi.bmiHeader.biPlanes = 1;
            bi.bmiHeader.biBitCount = 32;
            bi.bmiHeader.biCompression = BI_RGB;
            void* bits = nullptr;
            HBITMAP hbm = CreateDIBSection(hdcWin, &bi, DIB_RGB_COLORS, &bits, nullptr, 0);
            if (hbm && bits) {
                HGDIOBJ oldsel = SelectObject(hdcMem, hbm);
                BOOL pw = PrintWindow(hwnd, hdcMem, 2 /*PW_RENDERFULLCONTENT*/);
                if (!pw) PrintWindow(hwnd, hdcMem, 0);
                // force the alpha byte opaque (PrintWindow may leave it 0, which turns
                // the converted PNG fully transparent / black)
                unsigned char* px = reinterpret_cast<unsigned char*>(bits);
                int npix = w * h;
                for (int i = 0; i < npix; ++i) px[i * 4 + 3] = 0xFF;
                FILE* f = nullptr; fopen_s(&f, path, "wb");
                if (f) {
                    int imgsize = w * h * 4;
                    BITMAPFILEHEADER fh; memset(&fh, 0, sizeof(fh));
                    fh.bfType = 0x4D42;            // "BM"
                    fh.bfOffBits = sizeof(BITMAPFILEHEADER) + sizeof(BITMAPINFOHEADER);
                    fh.bfSize = fh.bfOffBits + imgsize;
                    fwrite(&fh, sizeof(fh), 1, f);
                    fwrite(&bi.bmiHeader, sizeof(BITMAPINFOHEADER), 1, f);  // biHeight = -h (top-down)
                    fwrite(bits, imgsize, 1, f);
                    fclose(f);
                    ok = true;
                }
                SelectObject(hdcMem, oldsel);
            }
            if (hbm) DeleteObject(hbm);
            DeleteDC(hdcMem);
            ReleaseDC(hwnd, hdcWin);
        }
    }
    lua_pushboolean(L, ok);
    return 1;
}

// SEH-guarded 8-byte read (0 on fault).
static uintptr_t shim_read(uintptr_t a) {
    uintptr_t r = 0;
    if (a) { __try { r = *reinterpret_cast<uintptr_t*>(a); } __except (EXCEPTION_EXECUTE_HANDLER) { r = 0; } }
    return r;
}

// OptionLabelForKind(dtAddr, kind) -> (localizedLabel | nil, dbg). Finds the OptionItemData
// row with OptionKind == kind in the DataTable and resolves its ItemText1. The complete,
// kind-keyed master store -> works for every option (incl. gauges not in the runtime maps).
int l_option_label_for_kind(lua_State* L) {
    uintptr_t dt   = static_cast<uintptr_t>(arg_int(L, 1));
    int wantKind   = static_cast<int>(arg_int(L, 2));
    wchar_t w[128]; w[0] = L'\0'; int found = 0;
    __try {
        uintptr_t rm = dt + 0x30;
        uintptr_t data = shim_read(rm + 0);
        int num = static_cast<int>(shim_read(rm + 8) & 0xFFFFFFFFu);
        if (data && num > 0 && num < 64) {
            for (int i = 0; i < num && !found; i++) {
                uintptr_t row = shim_read(data + static_cast<uintptr_t>(i) * 24u + 8);
                if (!row) continue;
                uintptr_t idata = shim_read(row + 8);
                int inum = static_cast<int>(shim_read(row + 0x10) & 0xFFFFFFFFu);
                if (idata && inum > 0 && inum < 64) {
                    for (int j = 0; j < inum; j++) {
                        uintptr_t it = idata + static_cast<uintptr_t>(j) * 0x38u;
                        if (static_cast<int>(shim_read(it + 0) & 0xFFu) == wantKind) {
                            uint64_t t1 = static_cast<uint64_t>(shim_read(it + 8));
                            if (resolve_name_for_fname(t1, w, 128) > 0) found = 1;
                            break;
                        }
                    }
                }
            }
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { w[0] = L'\0'; found = 0; }
    if (found && w[0]) {
        char u8[256];
        int u = WideCharToMultiByte(CP_UTF8, 0, w, -1, u8, sizeof(u8) - 1, nullptr, nullptr);
        if (u > 1) lua_pushlstring(L, u8, static_cast<size_t>(u - 1)); else lua_pushnil(L);
    } else {
        lua_pushnil(L);
    }
    char dbg[48]; std::snprintf(dbg, sizeof(dbg), "kind=%d found=%d", wantKind, found);
    lua_pushstring(L, dbg);
    return 2;
}

// ---- DataTable rows + raw reads (exit destinations) -----------------------------
// Lua does the table logic (which row, which field); these only read memory, under
// SEH, and never call into the game -- except GameTextFName (GetGameTextString, the
// same call the NPC names use).
// UDataTable (4.18): RowMap TMap<FName, uint8*> at +0x30, i.e. a TSparseArray:
//   +0x00 element data (24 bytes each: FName Key, uint8* Row, HashNextId, HashIndex)
//   +0x08 Num, +0x10 AllocationFlags inline bits (4 x uint32), +0x20 their heap copy
//   (used instead when set), +0x34 NumFreeIndices. Tables loaded from disk have no
//   holes, but a hole's slot holds free-list links, so check its bit when there are any.
static int dt_num(uintptr_t dt) {
    int num = 0;
    __try { num = *reinterpret_cast<int*>(dt + 0x38); } __except (EXCEPTION_EXECUTE_HANDLER) { num = 0; }
    return (num < 0 || num > 200000) ? 0 : num;
}

static bool dt_slot(uintptr_t dt, int i, uint64_t* key, uintptr_t* row) {
    bool ok = false;
    __try {
        uintptr_t rm   = dt + 0x30;
        uintptr_t data = *reinterpret_cast<uintptr_t*>(rm);
        int num        = *reinterpret_cast<int*>(rm + 0x08);
        if (data && i >= 0 && i < num) {
            bool alloc = true;
            if (*reinterpret_cast<int*>(rm + 0x34) > 0) {
                const uint32_t* heap = *reinterpret_cast<const uint32_t* const*>(rm + 0x20);
                const uint32_t* bits = heap ? heap : reinterpret_cast<const uint32_t*>(rm + 0x10);
                alloc = ((bits[i >> 5] >> (i & 31)) & 1u) != 0;
            }
            if (alloc) {
                uintptr_t el = data + static_cast<uintptr_t>(i) * 24u;
                *key = *reinterpret_cast<uint64_t*>(el);
                *row = *reinterpret_cast<uintptr_t*>(el + 8);
                ok = (*row > 0x10000);
            }
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { ok = false; }
    return ok;
}

// DtCount(dtAddr) -> number of RowMap slots (iterate 0..n-1 with DtRowAt).
int l_dt_count(lua_State* L) {
    lua_pushinteger(L, dt_num(static_cast<uintptr_t>(arg_int(L, 1))));
    return 1;
}

// DtRowAt(dtAddr, i) -> keyCmp, keyNum, rowAddr | nil (a hole or a bad read).
int l_dt_row_at(lua_State* L) {
    uintptr_t dt = static_cast<uintptr_t>(arg_int(L, 1));
    int i        = static_cast<int>(arg_int(L, 2));
    uint64_t key = 0; uintptr_t row = 0;
    if (!dt_slot(dt, i, &key, &row)) { lua_pushnil(L); return 1; }
    lua_pushinteger(L, static_cast<lua_Integer>(key & 0xFFFFFFFFu));
    lua_pushinteger(L, static_cast<lua_Integer>(key >> 32));
    lua_pushinteger(L, static_cast<lua_Integer>(row));
    return 3;
}

// DtFind(dtAddr, keyCmp [, keyNum]) -> rowAddr | nil: the row whose name is that FName
// (Lua builds it: FName("1234"):GetComparisonIndex()).
int l_dt_find(lua_State* L) {
    uintptr_t dt = static_cast<uintptr_t>(arg_int(L, 1));
    uint64_t want = static_cast<uint64_t>(static_cast<uint32_t>(arg_int(L, 2))) |
                    (static_cast<uint64_t>(static_cast<uint32_t>(arg_int(L, 3, 0))) << 32);
    int n = dt_num(dt);
    for (int i = 0; i < n; i++) {
        uint64_t key = 0; uintptr_t row = 0;
        if (dt_slot(dt, i, &key, &row) && key == want) {
            lua_pushinteger(L, static_cast<lua_Integer>(row));
            return 1;
        }
    }
    lua_pushnil(L);
    return 1;
}

// Peek(addr, kind) -> number | nil. SEH-guarded read; kind "i32" (default), "u8",
// "u32", "ptr", "f32". For struct fields Lua can't reach (DataTable rows).
int l_peek(lua_State* L) {
    uintptr_t a      = static_cast<uintptr_t>(arg_int(L, 1));
    const char* kind = arg_str(L, 2, "i32");
    if (a < 0x10000) { lua_pushnil(L); return 1; }
    bool ok = true; lua_Integer iv = 0; double fv = 0; bool isf = false;
    __try {
        if (std::strcmp(kind, "u8") == 0)       iv = *reinterpret_cast<uint8_t*>(a);
        else if (std::strcmp(kind, "u32") == 0) iv = *reinterpret_cast<uint32_t*>(a);
        else if (std::strcmp(kind, "ptr") == 0) iv = static_cast<lua_Integer>(*reinterpret_cast<uintptr_t*>(a));
        else if (std::strcmp(kind, "f32") == 0) { fv = *reinterpret_cast<float*>(a); isf = true; }
        else                                    iv = *reinterpret_cast<int32_t*>(a);
    } __except (EXCEPTION_EXECUTE_HANDLER) { ok = false; }
    if (!ok) lua_pushnil(L);
    else if (isf) lua_pushnumber(L, fv);
    else lua_pushinteger(L, iv);
    return 1;
}

// PeekFName(addr) -> cmp, num | nil: an FName field (ComparisonIndex, Number).
int l_peek_fname(lua_State* L) {
    uintptr_t a = static_cast<uintptr_t>(arg_int(L, 1));
    uint64_t v = 0; bool ok = (a >= 0x10000);
    if (ok) { __try { v = *reinterpret_cast<uint64_t*>(a); } __except (EXCEPTION_EXECUTE_HANDLER) { ok = false; } }
    if (!ok) { lua_pushnil(L); return 1; }
    lua_pushinteger(L, static_cast<lua_Integer>(v & 0xFFFFFFFFu));
    lua_pushinteger(L, static_cast<lua_Integer>(v >> 32));
    return 2;
}

// GameTextFName(cmp [, num]) -> localized text | nil, for a GameText label FName read
// from game data (DataTable rows, label properties). Only pass real FNames: an index
// past the name table hangs GetGameTextString, so absurd ones are refused here.
int l_gametext_fname(lua_State* L) {
    lua_Integer cmp = arg_int(L, 1);
    lua_Integer num = arg_int(L, 2, 0);
    if (cmp <= 0 || cmp >= 0x400000 || num < 0 || num > 0x7FFFFFFF) { lua_pushnil(L); return 1; }
    uint64_t fn = static_cast<uint64_t>(static_cast<uint32_t>(cmp)) |
                  (static_cast<uint64_t>(static_cast<uint32_t>(num)) << 32);
    wchar_t w[256]; w[0] = L'\0';
    if (resolve_name_for_fname(fn, w, 256) <= 0 || !w[0]) { lua_pushnil(L); return 1; }
    char u8[768];
    int u = WideCharToMultiByte(CP_UTF8, 0, w, -1, u8, sizeof(u8) - 1, nullptr, nullptr);
    if (u > 1) lua_pushlstring(L, u8, static_cast<size_t>(u - 1)); else lua_pushnil(L);
    return 1;
}

// ActorLoc(actorAddr) -> (x, y, z) | nil. SEH-guarded read of the actor's world-ish
// position: AActor.RootComponent @0x160 -> USceneComponent.RelativeLocation (FVector
// @0x15C). Returns nil for a freed/streamed-out actor instead of faulting. This is the
// safe replacement for a Lua obj:K2_GetActorLocation() / obj.RootComponent read, which
// AVs natively on a dead object during streaming -- and pcall CANNOT catch that, so it
// crashes the whole game (the recurring radar crash). Garbage coords from reused memory
// (NaN / absurd range) are rejected too.
int l_actor_loc(lua_State* L) {
    uintptr_t actor = static_cast<uintptr_t>(arg_int(L, 1));
    float x = 0, y = 0, z = 0; bool ok = false;
    __try {
        uintptr_t rc = *reinterpret_cast<uintptr_t*>(actor + 0x160);
        if (rc > 0x10000 && rc < 0x7FF000000000ULL) {
            x = *reinterpret_cast<float*>(rc + 0x15C);
            y = *reinterpret_cast<float*>(rc + 0x160);
            z = *reinterpret_cast<float*>(rc + 0x164);
            ok = true;
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { ok = false; }
    if (ok && (x != x || y != y || z != z ||
               x < -1.0e7f || x > 1.0e7f || y < -1.0e7f || y > 1.0e7f ||
               z < -1.0e7f || z > 1.0e7f)) ok = false;
    if (ok) { lua_pushnumber(L, x); lua_pushnumber(L, y); lua_pushnumber(L, z); return 3; }
    lua_pushnil(L);
    return 1;
}

// --- Native line traces (the walker's router) --------------------------------
// A long route fires ~6000 traces. Through UE4SS's reflection call each one built
// Lua tables for the vectors and converted the whole FHitResult back to Lua; here
// the same UFunctions (KismetSystemLibrary LineTraceSingle / ...ByProfile) are
// called straight through ProcessEvent with one reused parameter buffer.
// Offsets from the object dump (UE 4.18):
//   LineTraceSingle: Start 0x08, End 0x14, TraceChannel 0x20, bTraceComplex 0x21,
//     ActorsToIgnore 0x28, DrawDebugType 0x38, OutHit 0x40, bIgnoreSelf 0xC8,
//     ReturnValue 0xF0
//   LineTraceSingleByProfile: ProfileName 0x20, bTraceComplex 0x28, ActorsToIgnore
//     0x30, DrawDebugType 0x40, OutHit 0x48, bIgnoreSelf 0xD0, ReturnValue 0xF8
//   CapsuleTraceSingleByProfile (Sweep): Radius 0x20, HalfHeight 0x24, ProfileName 0x28,
//     bTraceComplex 0x30, ActorsToIgnore 0x38, DrawDebugType 0x48, OutHit 0x50,
//     bIgnoreSelf 0xD8, ReturnValue 0x100
//   FHitResult: bStartPenetrating +0x00 (bit 1), Distance +0x08, Normal +0x24,
//     ImpactNormal +0x30, PenetrationDepth +0x54
// The buffer is shared: Lua calls into the shim one at a time (the Lua lock).
static void*          g_tr_ksl   = nullptr;                // KismetSystemLibrary CDO
static void*          g_tr_fn[3] = { nullptr, nullptr, nullptr };   // by channel, by profile, a capsule by profile
static FnProcessEvent g_tr_pe    = nullptr;                // the CDO's ProcessEvent
alignas(16) static unsigned char g_tr_buf[0x180];

static bool tr_call(void* fn) {
    bool ok = false;
    __try { g_tr_pe(g_tr_ksl, fn, g_tr_buf); ok = true; }
    __except (EXCEPTION_EXECUTE_HANDLER) { ok = false; }
    return ok;
}

// TraceSetup(kslCDO, fnLineTraceSingle, fnLineTraceSingleByProfile, actor,
//            fnK2_GetActorLocation [, fnCapsuleTraceSingleByProfile]) -> bool
// ProcessEvent is vtable slot 63 in this build (location-validated 2026-06-12). It is
// checked once more here: slot 63 of a live actor must return the actor's real
// location through K2_GetActorLocation. Then the CDO's own slot 63 is used. Nothing
// else is ever called.
int l_trace_setup(lua_State* L) {
    void* ksl   = reinterpret_cast<void*>(static_cast<uintptr_t>(arg_int(L, 1)));
    void* f1    = reinterpret_cast<void*>(static_cast<uintptr_t>(arg_int(L, 2)));
    void* f2    = reinterpret_cast<void*>(static_cast<uintptr_t>(arg_int(L, 3)));
    void* actor = reinterpret_cast<void*>(static_cast<uintptr_t>(arg_int(L, 4)));
    void* locfn = reinterpret_cast<void*>(static_cast<uintptr_t>(arg_int(L, 5)));
    void* f3    = reinterpret_cast<void*>(static_cast<uintptr_t>(arg_int(L, 6, 0)));
    g_tr_pe = nullptr;
    bool ok = false;
    if (ksl && f1 && f2 && actor && locfn) {
        __try {
            void** avt = *reinterpret_cast<void***>(actor);
            if (pe_loc_ok(avt[63], actor, locfn)) {
                void** kvt = *reinterpret_cast<void***>(ksl);
                g_tr_ksl   = ksl;
                g_tr_fn[0] = f1;
                g_tr_fn[1] = f2;
                g_tr_fn[2] = f3;
                g_tr_pe    = reinterpret_cast<FnProcessEvent>(kvt[63]);
                ok = true;
            }
        } __except (EXCEPTION_EXECUTE_HANDLER) { ok = false; g_tr_pe = nullptr; }
    }
    lua_pushboolean(L, ok ? 1 : 0);
    return 1;
}

// Trace(ctx, sx, sy, sz, ex, ey, ez, chan [, profile]) -> ok, hit, distance
// chan >= 0: LineTraceSingle on that trace channel. chan < 0: LineTraceSingleByProfile,
// profile = the profile FName's ComparisonIndex (Number 0). ctx = the player: it gives
// the world and is ignored by the trace (bIgnoreSelf). ok = false if not set up or
// the call faulted (SEH) -- then Lua falls back to its own call.
int l_trace(lua_State* L) {
    uintptr_t ctx = static_cast<uintptr_t>(arg_int(L, 1));
    float v[6];
    for (int i = 0; i < 6; i++) v[i] = static_cast<float>(arg_num(L, 2 + i));
    int  chan   = static_cast<int>(arg_int(L, 8));
    int  prof   = static_cast<int>(arg_int(L, 9, 0));
    bool byProf = chan < 0;
    void* fn = g_tr_fn[byProf ? 1 : 0];
    if (!g_tr_pe || !fn || ctx < 0x10000 || (byProf && prof <= 0)) {
        lua_pushboolean(L, 0);
        return 1;
    }
    unsigned char* b = g_tr_buf;
    memset(b, 0, 0x100);
    *reinterpret_cast<uintptr_t*>(b) = ctx;              // WorldContextObject
    memcpy(b + 0x08, v, sizeof(v));                       // Start, End
    int hitOff, retOff;
    if (byProf) {
        *reinterpret_cast<int32_t*>(b + 0x20) = prof;     // ProfileName (Number 0)
        b[0xD0] = 1;                                      // bIgnoreSelf
        hitOff = 0x48; retOff = 0xF8;
    } else {
        b[0x20] = static_cast<unsigned char>(chan);       // TraceChannel
        b[0xC8] = 1;                                      // bIgnoreSelf
        hitOff = 0x40; retOff = 0xF0;
    }
    if (!tr_call(fn)) {
        lua_pushboolean(L, 0);
        return 1;
    }
    lua_pushboolean(L, 1);
    lua_pushboolean(L, b[retOff] ? 1 : 0);
    lua_pushnumber(L, *reinterpret_cast<float*>(b + hitOff + 0x08));
    return 3;
}

// Sweep(ctx, sx, sy, sz, ex, ey, ez, radius, halfHeight, profile)
//   -> ok, hit [, distance, nx, ny, nz, up [, depth]]
// The player's body pushed from s to e (their middles) by its own collision profile: an
// upright capsule, through CapsuleTraceSingleByProfile (2026-12-22, the wall radar: what
// stops you, not what stops a ray in your middle). n points from what it touched to the
// capsule (Normal: at an edge, across it), up is how level the touched face is (the
// ImpactNormal's Z: 1 a floor, 0 a wall). depth only if it was in something at the start:
// how deep; the distance is 0 then and n the way out. SweepStats() -> calls, milliseconds in
// all, the longest; it counts anew after.
static unsigned g_sw_calls = 0;
static double   g_sw_ms = 0.0, g_sw_max = 0.0;

int l_sweep(lua_State* L) {
    uintptr_t ctx = static_cast<uintptr_t>(arg_int(L, 1));
    float v[8];
    for (int i = 0; i < 8; i++) v[i] = static_cast<float>(arg_num(L, 2 + i));
    const int prof = static_cast<int>(arg_int(L, 10, 0));
    if (!g_tr_pe || !g_tr_fn[2] || ctx < 0x10000 || prof <= 0 || !(v[6] > 0.0f) || !(v[7] >= v[6])) {
        lua_pushboolean(L, 0);
        return 1;
    }
    unsigned char* b = g_tr_buf;
    memset(b, 0, 0x110);
    *reinterpret_cast<uintptr_t*>(b) = ctx;              // WorldContextObject
    memcpy(b + 0x08, v, sizeof(v));                       // Start, End, Radius, HalfHeight
    *reinterpret_cast<int32_t*>(b + 0x28) = prof;         // ProfileName (Number 0)
    b[0xD8] = 1;                                          // bIgnoreSelf
    LARGE_INTEGER f, t0, t1;
    QueryPerformanceFrequency(&f);
    QueryPerformanceCounter(&t0);
    const bool ok = tr_call(g_tr_fn[2]);
    QueryPerformanceCounter(&t1);
    const double ms = 1000.0 * static_cast<double>(t1.QuadPart - t0.QuadPart) / static_cast<double>(f.QuadPart);
    g_sw_calls++;
    g_sw_ms += ms;
    if (ms > g_sw_max) g_sw_max = ms;
    lua_pushboolean(L, ok ? 1 : 0);
    if (!ok) return 1;
    const unsigned char* h = b + 0x50;                    // OutHit
    const bool hit = b[0x100] != 0;
    lua_pushboolean(L, hit ? 1 : 0);
    if (!hit) return 2;
    lua_pushnumber(L, *reinterpret_cast<const float*>(h + 0x08));
    for (int i = 0; i < 3; i++) lua_pushnumber(L, *reinterpret_cast<const float*>(h + 0x24 + 4 * i));
    lua_pushnumber(L, *reinterpret_cast<const float*>(h + 0x38));
    if (!(h[0] & 2)) return 7;
    lua_pushnumber(L, *reinterpret_cast<const float*>(h + 0x54));
    return 8;
}

int l_sweep_stats(lua_State* L) {
    lua_pushinteger(L, static_cast<lua_Integer>(g_sw_calls));
    lua_pushnumber(L, g_sw_ms);
    lua_pushnumber(L, g_sw_max);
    g_sw_calls = 0;
    g_sw_ms = g_sw_max = 0.0;
    return 3;
}

// --- What a trace hit (2026-11-29: the radar's walls, by material) ------------------
// The hit's FHitResult (object dump, 4.18) holds the Actor @0x64 and the Component @0x6C
// as TWeakObjectPtr (ObjectIndex i32, SerialNumber i32), resolved through GUObjectArray:
// FUObjectArray.ObjObjects @0x10 is 4.18's FFixedUObjectArray { FUObjectItem* Objects;
// int32 MaxElements; int32 NumElements }, an FUObjectItem 0x18 bytes with Object @0 and
// SerialNumber @0x10 (UE4SS's log lists the same offsets). The array is found once by
// scanning the game's .data section for that shape, confirmed by two live objects whose
// InternalIndex (@0x0C) leads back to them: the KismetSystemLibrary CDO TraceSetup keeps
// and the StaticMeshComponent class Lua passes. A hit component whose class is, or derives
// from (UStruct SuperStruct @0x30), StaticMeshComponent names its mesh: StaticMesh @0x6C8
// -> the mesh's NamePrivate @0x18. Only reads, all SEH-guarded; nothing is called.
static uintptr_t g_oa = 0;          // the FUObjectArray
static uintptr_t g_smc_class = 0;   // UClass StaticMeshComponent
static uintptr_t g_land_class = 0;  // UClass LandscapeHeightfieldCollisionComponent

static bool oa_item_is(uintptr_t objs, int32_t num, uintptr_t obj) {
    bool ok = false;
    __try {
        const int32_t idx = *reinterpret_cast<int32_t*>(obj + 0x0C);
        if (idx >= 0 && idx < num)
            ok = *reinterpret_cast<uintptr_t*>(objs + static_cast<uintptr_t>(idx) * 0x18) == obj;
    } __except (EXCEPTION_EXECUTE_HANDLER) { ok = false; }
    return ok;
}

static uintptr_t oa_scan(uintptr_t a, uintptr_t b) {
    const uintptr_t base = reinterpret_cast<uintptr_t>(GetModuleHandleW(nullptr));
    uintptr_t found = 0;
    __try {
        auto dos = reinterpret_cast<IMAGE_DOS_HEADER*>(base);
        auto nt  = reinterpret_cast<IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
        IMAGE_SECTION_HEADER* sec = IMAGE_FIRST_SECTION(nt);
        for (int i = 0; i < nt->FileHeader.NumberOfSections && !found; ++i, ++sec) {
            if (std::memcmp(sec->Name, ".data", 6) != 0) continue;
            const uintptr_t lo = base + sec->VirtualAddress;
            const uintptr_t hi = lo + sec->Misc.VirtualSize;
            for (uintptr_t p = lo; p + 0x20 <= hi; p += 8) {
                const uintptr_t objs = *reinterpret_cast<uintptr_t*>(p + 0x10);
                const int32_t mx  = *reinterpret_cast<int32_t*>(p + 0x18);
                const int32_t num = *reinterpret_cast<int32_t*>(p + 0x1C);
                if (num < 1000 || num > mx || mx > 0x4000000) continue;
                if (objs < 0x10000 || objs > 0x7FFFFFFFFFFFull || (objs & 7)) continue;
                if (oa_item_is(objs, num, a) && oa_item_is(objs, num, b)) { found = p; break; }
            }
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { found = 0; }
    return found;
}

// a TWeakObjectPtr -> the object, or 0 (gone, or the array not found)
static uintptr_t oa_weak(const unsigned char* w) {
    if (!g_oa) return 0;
    uintptr_t obj = 0;
    __try {
        const int32_t idx = *reinterpret_cast<const int32_t*>(w);
        const int32_t ser = *reinterpret_cast<const int32_t*>(w + 4);
        const uintptr_t objs = *reinterpret_cast<uintptr_t*>(g_oa + 0x10);
        const int32_t num = *reinterpret_cast<int32_t*>(g_oa + 0x1C);
        if (idx >= 0 && idx < num && ser != 0) {
            const uintptr_t item = objs + static_cast<uintptr_t>(idx) * 0x18;
            if (*reinterpret_cast<int32_t*>(item + 0x10) == ser) obj = *reinterpret_cast<uintptr_t*>(item);
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { obj = 0; }
    return obj;
}

static bool obj_fname(uintptr_t obj, uint64_t* out) {
    bool ok = false;
    __try {
        if (obj > 0x10000) { *out = *reinterpret_cast<uint64_t*>(obj + 0x18); ok = true; }
    } __except (EXCEPTION_EXECUTE_HANDLER) { ok = false; }
    return ok;
}

static bool comp_mesh_fname(uintptr_t comp, uint64_t* out) {
    bool ok = false;
    __try {
        uintptr_t cls = *reinterpret_cast<uintptr_t*>(comp + 0x10);
        for (int d = 0; cls > 0x10000 && d < 32; ++d) {
            if (cls == g_smc_class) {
                const uintptr_t mesh = *reinterpret_cast<uintptr_t*>(comp + 0x6C8);
                if (mesh > 0x10000) { *out = *reinterpret_cast<uint64_t*>(mesh + 0x18); ok = true; }
                break;
            }
            cls = *reinterpret_cast<uintptr_t*>(cls + 0x30);
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { ok = false; }
    return ok;
}

// THE TERRAIN (2026-12-22, user: snow swallows the reverb, and the snow hills with it). A
// hit Landscape has no mesh and says DefaultPhysicalMaterial, whatever lies on it, in all
// 103 levels that have one; what it is drawn with tells: LandscapeProxy.LandscapeMaterial
// @0x3A8 (MlsMI_Snow_Grd_Snow_01, MlsMI_Desert_Grd_Sand_06, MmeMI_Forest_Grd_Grass_01 ...).
// TraceHit gives that name in the physical material's place.
static bool land_mat_fname(uintptr_t comp, uintptr_t actor, uint64_t* out) {
    bool ok = false;
    __try {
        uintptr_t cls = (g_land_class && actor > 0x10000 && comp > 0x10000) ? *reinterpret_cast<uintptr_t*>(comp + 0x10) : 0;
        for (int d = 0; cls > 0x10000 && d < 32; ++d) {
            if (cls == g_land_class) {
                const uintptr_t mat = *reinterpret_cast<uintptr_t*>(actor + 0x3A8);
                if (mat > 0x10000) { *out = *reinterpret_cast<uint64_t*>(mat + 0x18); ok = true; }
                break;
            }
            cls = *reinterpret_cast<uintptr_t*>(cls + 0x30);
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { ok = false; }
    return ok;
}

static void push_fname(lua_State* L, bool ok, uint64_t f) {
    const uint32_t cmp = static_cast<uint32_t>(f & 0xFFFFFFFFu), num = static_cast<uint32_t>(f >> 32);
    if (ok && cmp > 0 && cmp < 0x400000) {
        lua_pushinteger(L, cmp);
        lua_pushinteger(L, num);
    } else {
        lua_pushnil(L);
        lua_pushnil(L);
    }
}

// ObjArraySetup(staticMeshComponentClass [, gameplayStaticsCDO, fnBreakHitResult]) ->
// the FUObjectArray's address | nil. Needs TraceSetup first (its KismetSystemLibrary CDO
// is one of the two check objects).
// THE FIX (2026-11-29, heard in game: every wall was "unknown"): the weak pointers read by
// hand from OutHit never resolved, though the array was the right one (UE4SS found the same
// address). Now the engine itself breaks the hit up: GameplayStatics.BreakHitResult through
// ProcessEvent hands back the PhysMat, HitActor and HitComponent pointers (params, object
// dump: Hit @0, PhysMat @0xC8, HitActor @0xD0, HitComponent @0xD8, 0x108 in all). The hand
// resolution stays as the fallback and for the one-time diagnosis (TraceHitDebug).
static void* g_gs_cdo = nullptr;    // Default__GameplayStatics
static void* g_fn_bhr = nullptr;    // GameplayStatics:BreakHitResult
alignas(16) static unsigned char g_bhr_buf[0x120];
// THE WALL'S HEIGHT (2026-11-29): the levels' collision ends low (the cathedral's pillars
// collide up to 5 m, their meshes stand 12-14 m: made for a camera above), so a ray can't
// measure a room's height -- but the mesh it hit can: KismetSystemLibrary.
// GetComponentBounds(Component) -> Origin, BoxExtent, SphereRadius, the component's world
// bounds as drawn (object dump: Component @0, Origin @0x08, BoxExtent @0x14, SphereRadius
// @0x20), through the same CDO and ProcessEvent as the traces.
static void* g_fn_gcb = nullptr;    // KismetSystemLibrary:GetComponentBounds
alignas(16) static unsigned char g_gcb_buf[0x40];
// ObjArraySetup(smcClass [, gameplayStaticsCDO, fnBreakHitResult, fnGetComponentBounds,
// landscapeHeightfieldCollisionComponentClass]) -> array | nil, BreakHitResult?,
// GetComponentBounds?, the terrain's class?
int l_objarray_setup(lua_State* L) {
    const uintptr_t smc = static_cast<uintptr_t>(arg_int(L, 1));
    const uintptr_t gs  = static_cast<uintptr_t>(arg_int(L, 2, 0));
    const uintptr_t bhr = static_cast<uintptr_t>(arg_int(L, 3, 0));
    const uintptr_t gcb = static_cast<uintptr_t>(arg_int(L, 4, 0));
    const uintptr_t land = static_cast<uintptr_t>(arg_int(L, 5, 0));
    if (!g_oa && g_tr_ksl && smc > 0x10000) g_oa = oa_scan(reinterpret_cast<uintptr_t>(g_tr_ksl), smc);
    if (smc > 0x10000) g_smc_class = smc;
    if (gs > 0x10000 && bhr > 0x10000) { g_gs_cdo = reinterpret_cast<void*>(gs); g_fn_bhr = reinterpret_cast<void*>(bhr); }
    if (gcb > 0x10000) g_fn_gcb = reinterpret_cast<void*>(gcb);
    if (land > 0x10000) g_land_class = land;
    if (g_oa) lua_pushinteger(L, static_cast<lua_Integer>(g_oa)); else lua_pushnil(L);
    lua_pushboolean(L, (g_gs_cdo && g_fn_bhr) ? 1 : 0);
    lua_pushboolean(L, g_fn_gcb ? 1 : 0);
    lua_pushboolean(L, g_land_class ? 1 : 0);
    return 4;
}

// a component's drawn bounds: z from-to, the half extents in x and y (false: unknown)
static bool gcb_call(uintptr_t comp, float out[4]) {
    if (!g_tr_pe || !g_tr_ksl || !g_fn_gcb || comp < 0x10000) return false;
    bool ok = false;
    __try {
        memset(g_gcb_buf, 0, sizeof(g_gcb_buf));
        *reinterpret_cast<uintptr_t*>(g_gcb_buf) = comp;                 // Component
        g_tr_pe(g_tr_ksl, g_fn_gcb, g_gcb_buf);
        const float* o = reinterpret_cast<const float*>(g_gcb_buf + 0x08);   // Origin
        const float* e = reinterpret_cast<const float*>(g_gcb_buf + 0x14);   // BoxExtent
        out[0] = o[2] - e[2]; out[1] = o[2] + e[2]; out[2] = e[0]; out[3] = e[1];
        ok = e[2] >= 0.0f && e[2] < 1.0e6f && out[1] == out[1];
    } __except (EXCEPTION_EXECUTE_HANDLER) { ok = false; }
    return ok;
}

// The hit's actor, component and physical material by BreakHitResult (0 each when unknown).
static bool bhr_call(const unsigned char* hit, uintptr_t* actor, uintptr_t* comp, uintptr_t* phys) {
    *actor = *comp = *phys = 0;
    if (!g_tr_pe || !g_gs_cdo || !g_fn_bhr) return false;
    bool ok = false;
    __try {
        memset(g_bhr_buf, 0, sizeof(g_bhr_buf));
        memcpy(g_bhr_buf, hit, 0x88);                     // Hit (FHitResult)
        g_tr_pe(g_gs_cdo, g_fn_bhr, g_bhr_buf);
        *phys  = *reinterpret_cast<uintptr_t*>(g_bhr_buf + 0xC8);
        *actor = *reinterpret_cast<uintptr_t*>(g_bhr_buf + 0xD0);
        *comp  = *reinterpret_cast<uintptr_t*>(g_bhr_buf + 0xD8);
        ok = true;
    } __except (EXCEPTION_EXECUTE_HANDLER) { ok = false; *actor = *comp = *phys = 0; }
    return ok;
}

// the last hit's raw data, for the log (TraceHitDebug)
static char g_hit_dbg[256] = "";

// TraceHit(ctx, sx, sy, sz, ex, ey, ez, chan [, bounds]) -> ok, hit, distance, meshCmp,
// meshNum, actorCmp, actorNum, nx, ny, nz, physCmp, physNum [, bottomZ, topZ, halfX,
// halfY]: Trace on a channel, plus what it hit -- the static mesh's FName, the actor's and
// the physical material's ("FootStep_Stone" on the ground; nil when unknown; on a terrain
// the material it is drawn with: land_mat_fname) -- and the surface's normal there (OutHit.ImpactNormal @0x30). With bounds: the hit component's
// drawn bounds as well (z from-to, half extents; nil when unknown).
int l_trace_hit(lua_State* L) {
    const uintptr_t ctx = static_cast<uintptr_t>(arg_int(L, 1));
    float v[6];
    for (int i = 0; i < 6; i++) v[i] = static_cast<float>(arg_num(L, 2 + i));
    const int chan = static_cast<int>(arg_int(L, 8));
    const bool wantBounds = lua_toboolean(L, 9) != 0;
    void* fn = g_tr_fn[0];
    if (!g_tr_pe || !fn || ctx < 0x10000 || chan < 0) {
        lua_pushboolean(L, 0);
        return 1;
    }
    unsigned char* b = g_tr_buf;
    memset(b, 0, 0x100);
    *reinterpret_cast<uintptr_t*>(b) = ctx;              // WorldContextObject
    memcpy(b + 0x08, v, sizeof(v));                       // Start, End
    b[0x20] = static_cast<unsigned char>(chan);           // TraceChannel
    b[0xC8] = 1;                                          // bIgnoreSelf
    if (!tr_call(fn)) {
        lua_pushboolean(L, 0);
        return 1;
    }
    const bool hit = b[0xF0] != 0;
    lua_pushboolean(L, 1);
    lua_pushboolean(L, hit ? 1 : 0);
    lua_pushnumber(L, *reinterpret_cast<float*>(b + 0x40 + 0x08));
    if (!hit) return 3;
    unsigned char hitc[0x88];                             // OutHit, before anything reuses the buffer
    memcpy(hitc, b + 0x40, sizeof(hitc));
    float nrm[3];                                         // OutHit.ImpactNormal
    memcpy(nrm, hitc + 0x30, sizeof(nrm));
    // the engine's own answer first (BreakHitResult), the hand-resolved weak pointers else
    uintptr_t actor = 0, comp = 0, phys = 0;
    const bool viaBhr = bhr_call(hitc, &actor, &comp, &phys);
    const uintptr_t wActor = oa_weak(hitc + 0x64), wComp = oa_weak(hitc + 0x6C), wPhys = oa_weak(hitc + 0x5C);
    {
        const int32_t* ia = reinterpret_cast<const int32_t*>(hitc + 0x64);
        const int32_t* ic = reinterpret_cast<const int32_t*>(hitc + 0x6C);
        std::snprintf(g_hit_dbg, sizeof(g_hit_dbg),
            "weak actor %d/%d comp %d/%d -> %llx %llx; bhr %d -> actor %llx comp %llx phys %llx",
            ia[0], ia[1], ic[0], ic[1], (unsigned long long)wActor, (unsigned long long)wComp,
            viaBhr ? 1 : 0, (unsigned long long)actor, (unsigned long long)comp, (unsigned long long)phys);
    }
    if (!actor) actor = wActor;
    if (!comp) comp = wComp;
    if (!phys) phys = wPhys;
    // THE BUG behind "every wall unknown" (found in game 2026-11-29): this was
    // push_fname(L, comp && comp_mesh_fname(comp, &mf), mf) -- C++ leaves the order of
    // argument evaluation open, and MSVC read mf (0) before the call that fills it. Both
    // ways resolved the objects all along (HITDBG: same pointers). Read first, then push.
    uint64_t mf = 0, af = 0, pf = 0;
    const bool okM = comp && comp_mesh_fname(comp, &mf);
    const bool okA = actor && obj_fname(actor, &af);
    const bool okP = land_mat_fname(comp, actor, &pf) || (phys && obj_fname(phys, &pf));
    push_fname(L, okM, mf);
    push_fname(L, okA, af);
    for (int i = 0; i < 3; i++) lua_pushnumber(L, nrm[i]);
    push_fname(L, okP, pf);
    if (!wantBounds) return 12;
    float bb[4];
    if (comp && gcb_call(comp, bb)) {
        for (int i = 0; i < 4; i++) lua_pushnumber(L, bb[i]);
    } else {
        for (int i = 0; i < 4; i++) lua_pushnil(L);
    }
    return 16;
}

// TraceHitDebug() -> the last TraceHit hit's raw data (weak pointers, what each way gave)
int l_trace_hit_debug(lua_State* L) {
    lua_pushstring(L, g_hit_dbg);
    return 1;
}

// IsForeground() -> bool. True iff the foreground window belongs to our (the game's)
// process. When the game loses focus its main thread stops ticking, and calling game
// UFunctions (line traces, position reads, IsVisible...) then faulted the process (the
// alt-tab-on-the-map crash). The pump + poll loop gate on this to suspend ALL game calls
// while unfocused.
int l_is_foreground(lua_State* L) {
    bool fg = false;
    HWND h = GetForegroundWindow();
    if (h) {
        DWORD pid = 0;
        GetWindowThreadProcessId(h, &pid);
        fg = (pid == GetCurrentProcessId());
    }
    lua_pushboolean(L, fg ? 1 : 0);
    return 1;
}

// ===== Updates (2026-11-14): the GitHub release check and the installer start =====
// UE4SS's Lua has no HTTP. HttpGetStart(url, userAgent) -> bool runs one GET at a time on its
// own thread (WinHTTP, TLS, 20 s timeouts) and never touches the game; HttpGetPoll() -> nil while
// it runs, then status (int) and body (string), or false and an error text. StartProcess(exe,
// args) -> true, or false and the Windows error code, starts a program without waiting for it.
// CloseGame([delayMs]) -> bool asks the game window to close (WM_CLOSE, as its close button).
// GameExePath() -> the running game EXE's full path.
static std::wstring u8_to_wide(const char* s) {
    int n = MultiByteToWideChar(CP_UTF8, 0, s, -1, nullptr, 0);
    std::wstring w(n > 1 ? n - 1 : 0, L'\0');
    if (n > 1) MultiByteToWideChar(CP_UTF8, 0, s, -1, w.data(), n);
    return w;
}
static std::string wide_to_u8(const std::wstring& w) {
    int n = WideCharToMultiByte(CP_UTF8, 0, w.c_str(), -1, nullptr, 0, nullptr, nullptr);
    std::string s(n > 1 ? n - 1 : 0, '\0');
    if (n > 1) WideCharToMultiByte(CP_UTF8, 0, w.c_str(), -1, s.data(), n, nullptr, nullptr);
    return s;
}

static std::mutex g_http_mu;
static int g_http_state = 0;   // 0 idle, 1 running, 2 finished
static long g_http_status = 0;
static std::string g_http_body, g_http_error;

static void http_worker(std::wstring url, std::wstring agent) {
    long status = 0;
    std::string body, error;
    HINTERNET session = nullptr, connect = nullptr, request = nullptr;
    do {
        URL_COMPONENTS uc{};
        uc.dwStructSize = sizeof(uc);
        wchar_t host[256] = {0}, path[2048] = {0}, extra[1024] = {0};
        uc.lpszHostName = host;  uc.dwHostNameLength = 256;
        uc.lpszUrlPath = path;   uc.dwUrlPathLength = 2048;
        uc.lpszExtraInfo = extra; uc.dwExtraInfoLength = 1024;
        if (!WinHttpCrackUrl(url.c_str(), 0, 0, &uc)) { error = "bad URL"; break; }
        session = WinHttpOpen(agent.c_str(), WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
        if (!session)
            session = WinHttpOpen(agent.c_str(), WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
        if (!session) { error = "WinHttpOpen failed"; break; }
        WinHttpSetTimeouts(session, 20000, 20000, 20000, 20000);
        connect = WinHttpConnect(session, host, uc.nPort, 0);
        if (!connect) { error = "connect failed"; break; }
        std::wstring target = std::wstring(path) + extra;
        request = WinHttpOpenRequest(connect, L"GET", target.c_str(), nullptr, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES,
                                     uc.nScheme == INTERNET_SCHEME_HTTPS ? WINHTTP_FLAG_SECURE : 0);
        if (!request) { error = "request failed"; break; }
        WinHttpAddRequestHeaders(request, L"Accept: application/vnd.github+json", static_cast<DWORD>(-1), WINHTTP_ADDREQ_FLAG_ADD);
        if (!WinHttpSendRequest(request, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) ||
            !WinHttpReceiveResponse(request, nullptr)) {
            error = "no answer (error " + std::to_string(GetLastError()) + ")";
            break;
        }
        DWORD code = 0, size = sizeof(code);
        WinHttpQueryHeaders(request, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_HEADER_NAME_BY_INDEX,
                            &code, &size, WINHTTP_NO_HEADER_INDEX);
        status = static_cast<long>(code);
        for (;;) {
            DWORD avail = 0;
            if (!WinHttpQueryDataAvailable(request, &avail) || avail == 0) break;
            if (body.size() + avail > 4u * 1024u * 1024u) { error = "answer too large"; break; }
            std::string chunk(avail, '\0');
            DWORD got = 0;
            if (!WinHttpReadData(request, chunk.data(), avail, &got) || got == 0) break;
            body.append(chunk.data(), got);
        }
    } while (false);
    if (request) WinHttpCloseHandle(request);
    if (connect) WinHttpCloseHandle(connect);
    if (session) WinHttpCloseHandle(session);
    std::lock_guard<std::mutex> lock(g_http_mu);
    g_http_status = status;
    g_http_body = std::move(body);
    g_http_error = std::move(error);
    g_http_state = 2;
}

int l_http_get_start(lua_State* L) {
    const char* url = arg_str(L, 1);
    const char* agent = arg_str(L, 2, "OP1Access");
    {
        std::lock_guard<std::mutex> lock(g_http_mu);
        if (g_http_state == 1) { lua_pushboolean(L, 0); return 1; }
        g_http_state = 1;
        g_http_status = 0;
        g_http_body.clear();
        g_http_error.clear();
    }
    try {
        std::thread(http_worker, u8_to_wide(url), u8_to_wide(agent)).detach();
    } catch (...) {
        std::lock_guard<std::mutex> lock(g_http_mu);
        g_http_state = 0;
        lua_pushboolean(L, 0);
        return 1;
    }
    lua_pushboolean(L, 1);
    return 1;
}

int l_http_get_poll(lua_State* L) {
    std::lock_guard<std::mutex> lock(g_http_mu);
    if (g_http_state != 2) { lua_pushnil(L); return 1; }
    g_http_state = 0;
    if (g_http_status == 0) {
        lua_pushboolean(L, 0);
        lua_pushstring(L, g_http_error.empty() ? "failed" : g_http_error.c_str());
        return 2;
    }
    lua_pushinteger(L, g_http_status);
    lua_pushlstring(L, g_http_body.data(), g_http_body.size());
    return 2;
}

int l_start_process(lua_State* L) {
    std::wstring exe = u8_to_wide(arg_str(L, 1));
    std::wstring args = u8_to_wide(arg_str(L, 2, ""));
    std::wstring cmd = L"\"" + exe + L"\"" + (args.empty() ? std::wstring() : L" " + args);
    STARTUPINFOW si{};
    si.cb = sizeof(si);
    PROCESS_INFORMATION pi{};
    BOOL ok = CreateProcessW(exe.c_str(), cmd.data(), nullptr, nullptr, FALSE, 0, nullptr, nullptr, &si, &pi);
    if (!ok) {
        lua_pushboolean(L, 0);
        lua_pushinteger(L, static_cast<lua_Integer>(GetLastError()));
        return 2;
    }
    // Its window may take the foreground (screen readers follow it).
    AllowSetForegroundWindow(pi.dwProcessId);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    lua_pushboolean(L, 1);
    return 1;
}

static BOOL CALLBACK close_enum_proc(HWND h, LPARAM lp) {
    DWORD pid = 0;
    GetWindowThreadProcessId(h, &pid);
    if (pid != GetCurrentProcessId()) return TRUE;
    wchar_t cls[32] = {0};
    if (GetClassNameW(h, cls, 32) && wcscmp(cls, L"UnrealWindow") == 0) {
        *reinterpret_cast<HWND*>(lp) = h;
        return FALSE;
    }
    return TRUE;
}

static bool close_game_window() {
    HWND h = nullptr;
    EnumWindows(close_enum_proc, reinterpret_cast<LPARAM>(&h));
    return h != nullptr && PostMessageW(h, WM_CLOSE, 0, 0);
}

// CloseGame([delayMs]): with a delay, a thread of its own closes the game later (no Lua loop
// needed, so a stalled LoopAsync can't keep the game open while the installer waits for it).
int l_close_game(lua_State* L) {
    lua_Integer delay = arg_int(L, 1, 0);
    if (delay <= 0) {
        lua_pushboolean(L, close_game_window() ? 1 : 0);
        return 1;
    }
    if (delay > 60000) delay = 60000;
    try {
        std::thread([delay] {
            Sleep(static_cast<DWORD>(delay));
            close_game_window();
        }).detach();
    } catch (...) {
        lua_pushboolean(L, 0);
        return 1;
    }
    lua_pushboolean(L, 1);
    return 1;
}

// KeyModifiers() -> ctrl, shift, alt (held right now). Plain-key binds use it to stay quiet
// when the same key comes with a modifier (another bind's job).
int l_key_modifiers(lua_State* L) {
    lua_pushboolean(L, (GetAsyncKeyState(VK_CONTROL) & 0x8000) ? 1 : 0);
    lua_pushboolean(L, (GetAsyncKeyState(VK_SHIFT) & 0x8000) ? 1 : 0);
    lua_pushboolean(L, (GetAsyncKeyState(VK_MENU) & 0x8000) ? 1 : 0);
    return 3;
}

// KeyScan({vk, ...}) -> integer: bit i-1 set when the i-th key is down or was pressed
// since the last look (GetAsyncKeyState non-zero: the very test UE4SS's own key binds
// use). Up to 63 keys. Under UE4SS 4 the mod reads its keys with this on the game thread
// (UE4SS runs RegisterKeyBind callbacks on its own thread, beside the game's Lua).
int l_key_scan(lua_State* L) {
    lua_Integer mask = 0;
    if (lua_type(L, 1) == LUA_TTABLE) {
        lua_Integer n = static_cast<lua_Integer>(lua_rawlen(L, 1));
        if (n > 63) n = 63;
        for (lua_Integer i = 1; i <= n; ++i) {
            lua_rawgeti(L, 1, i);
            const lua_Integer vk = arg_int(L, -1);
            lua_pop(L, 1);
            if (vk > 0 && vk < 256 && GetAsyncKeyState(static_cast<int>(vk)) != 0)
                mask |= (static_cast<lua_Integer>(1) << (i - 1));
        }
    }
    lua_pushinteger(L, mask);
    return 1;
}

// PadState() -> connected [, buttons, lt, rt, rx, ry, lx, ly, slot]
// The first connected XInput pad (user 2026-11-27: the mod's walker and battle readers on
// the controller). Read with XInputGetState from the XInput DLL the game itself loaded
// (XINPUT1_3.dll, UE 4.18): Steam Input feeds PlayStation and Switch pads in there too.
// No hook -- the game reads the very same state; the mod only uses inputs the game leaves
// alone. buttons = XINPUT_GAMEPAD_* bits, triggers 0..255, sticks -32768..32767 (up = +).
// An empty slot is slow to ask (XInput enumerates devices), so after a pad is gone the four
// slots are looked at again at most every 2 s.
typedef DWORD(WINAPI* XInputGetStateFn)(DWORD, XINPUT_STATE*);
XInputGetStateFn g_xinput_get = nullptr;
bool g_xinput_tried = false;
int g_pad_slot = -1;
ULONGLONG g_pad_scan_t = 0;

XInputGetStateFn xinput_get_fn() {
    if (g_xinput_tried) return g_xinput_get;
    g_xinput_tried = true;
    const wchar_t* dlls[] = {L"XINPUT1_3.dll", L"xinput1_4.dll", L"XINPUT9_1_0.dll"};
    HMODULE m = nullptr;
    for (const wchar_t* d : dlls) {
        m = GetModuleHandleW(d);
        if (m) break;
    }
    if (!m) {
        for (const wchar_t* d : dlls) {
            m = LoadLibraryW(d);
            if (m) break;
        }
    }
    if (m) g_xinput_get = reinterpret_cast<XInputGetStateFn>(GetProcAddress(m, "XInputGetState"));
    return g_xinput_get;
}

int l_pad_state(lua_State* L) {
    XInputGetStateFn get = xinput_get_fn();
    if (!get) {
        lua_pushboolean(L, 0);
        return 1;
    }
    XINPUT_STATE st;
    ZeroMemory(&st, sizeof st);
    if (g_pad_slot >= 0 && get(static_cast<DWORD>(g_pad_slot), &st) != ERROR_SUCCESS) {
        g_pad_slot = -1;
        g_pad_scan_t = GetTickCount64();   // (just looked: the next search in 2 s)
    }
    if (g_pad_slot < 0) {
        const ULONGLONG now = GetTickCount64();
        if (g_pad_scan_t != 0 && now - g_pad_scan_t < 2000) {
            lua_pushboolean(L, 0);
            return 1;
        }
        g_pad_scan_t = now;
        for (DWORD i = 0; i < 4; ++i) {
            ZeroMemory(&st, sizeof st);
            if (get(i, &st) == ERROR_SUCCESS) {
                g_pad_slot = static_cast<int>(i);
                break;
            }
        }
        if (g_pad_slot < 0) {
            lua_pushboolean(L, 0);
            return 1;
        }
    }
    lua_pushboolean(L, 1);
    lua_pushinteger(L, st.Gamepad.wButtons);
    lua_pushinteger(L, st.Gamepad.bLeftTrigger);
    lua_pushinteger(L, st.Gamepad.bRightTrigger);
    lua_pushinteger(L, st.Gamepad.sThumbRX);
    lua_pushinteger(L, st.Gamepad.sThumbRY);
    lua_pushinteger(L, st.Gamepad.sThumbLX);
    lua_pushinteger(L, st.Gamepad.sThumbLY);
    lua_pushinteger(L, g_pad_slot);
    return 9;
}

int l_game_exe_path(lua_State* L) {
    wchar_t buf[1024] = {0};
    DWORD n = GetModuleFileNameW(nullptr, buf, 1024);
    if (n == 0 || n >= 1024) { lua_pushnil(L); return 1; }
    std::string s = wide_to_u8(std::wstring(buf, n));
    lua_pushstring(L, s.c_str());
    return 1;
}

const luaL_Reg op1access_funcs[] = {
    {"Speak",                l_speak},
    {"Silence",              l_silence},
    {"IsSpeakingSupported",  l_is_supported},
    {"DetectScreenReader",   l_detect},
    {"PreferSAPI",           l_prefer_sapi},
    {"InstallTalkHook",      l_install_talk_hook},
    {"InstallGameTextResolver", l_install_gametext_resolver},
    {"PollTalk",             l_poll_talk},
    {"TalkQueue",            l_talk_queue},
    {"AudioInit",            l_audio_init},
    {"AudioShutdown",        l_audio_shutdown},
    {"AudioStatus",          l_audio_status},
    {"AudioTest",            l_audio_test},
    {"AudioSetListener",     l_audio_set_listener},
    {"AudioSetRanges",       l_audio_set_ranges},
    {"AudioSetSource",       l_audio_set_source},
    {"AudioSetPings",        l_audio_set_pings},
    {"AudioPingNow",         l_audio_ping_now},
    {"AudioSetReverb",       l_audio_set_reverb},
    {"AudioSetOcclusion",    l_audio_set_occlusion},
    {"AudioSetEcho",         l_audio_set_echo},
    {"AudioSetRoom",         l_audio_set_room},
    {"AudioRoomEnergy",      l_audio_room_energy},
    {"AudioSetSendFalloff",  l_audio_set_send_falloff},
    {"AudioSetRoomWalls",    l_audio_set_room_walls},
    {"AudioEchoCount",       l_audio_echo_count},
    {"AudioSetRoomTilt",     l_audio_set_room_tilt},
    {"AudioSetSourcePath",   l_audio_set_source_path},
    {"AudioSetSpace",        l_audio_set_space},
    {"AudioSpaceCount",      l_audio_space_count},
    {"AudioLoadCue",         l_audio_load_cue},
    {"AudioPlayCue",         l_audio_play_cue},
    {"HoldKeys",             l_hold_keys},
    {"KeyEvent",             l_key_event},
    {"GuardCombo",           l_guard_combo},
    {"GuardPoll",            l_guard_poll},
    {"Screenshot",           l_screenshot},
    {"NpcProbe",             l_npc_probe},
    {"NpcName",              l_npc_name},
    {"LastSpeakerName",      l_last_speaker},
    {"OptionLabelForKind",   l_option_label_for_kind},
    {"DtCount",              l_dt_count},
    {"DtRowAt",              l_dt_row_at},
    {"DtFind",               l_dt_find},
    {"Peek",                 l_peek},
    {"PeekFName",            l_peek_fname},
    {"GameTextFName",        l_gametext_fname},
    {"ActorLoc",             l_actor_loc},
    {"TraceSetup",           l_trace_setup},
    {"Trace",                l_trace},
    {"Sweep",                l_sweep},
    {"SweepStats",           l_sweep_stats},
    {"ObjArraySetup",        l_objarray_setup},
    {"TraceHit",             l_trace_hit},
    {"TraceHitDebug",        l_trace_hit_debug},
    {"IsForeground",         l_is_foreground},
    {"HttpGetStart",         l_http_get_start},
    {"HttpGetPoll",          l_http_get_poll},
    {"StartProcess",         l_start_process},
    {"CloseGame",            l_close_game},
    {"GameExePath",          l_game_exe_path},
    {"KeyModifiers",         l_key_modifiers},
    {"KeyScan",              l_key_scan},
    {"TypeCapture",          l_type_capture},
    {"TypePoll",             l_type_poll},
    {"PadState",             l_pad_state},
    {nullptr, nullptr},
};

} // namespace

extern "C" __declspec(dllexport) int luaopen_OP1AccessShim(lua_State* L) {
    std::call_once(g_hooks_once, init_hooks);
    luaL_newlib(L, op1access_funcs);
    return 1;
}
