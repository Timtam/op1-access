// type_keys_test.cpp -- checks src/TypeKeys.h without the game (built and run by
// scripts/build-shim.cmd): which key presses a typed search keeps from the game. A mistake here
// would take the player's keys away or leave the game with a key it takes for held.
#include <cstdio>
#include <string>
#include "../../src/TypeKeys.h"

static int g_fail = 0, g_n = 0;
static void check(bool ok, const char* what) {
    ++g_n;
    if (!ok) { ++g_fail; std::printf("FAIL %s\n", what); }
}

// A German keyboard, Windows set to German or to English (US)
struct K { int vk, scan; };
static const K N{ 'N', 0x31 }, O{ 'O', 0x18 }, W{ 'W', 0x11 }, E{ 'E', 0x12 }, P{ 'P', 0x19 }, T{ 'T', 0x14 },
    ONE{ '1', 0x02 }, COMMA{ 0xBC, 0x33 }, ENTER{ 0x0D, 0x1C }, BACK{ 0x08, 0x0E }, UP{ 0x26, 0x48 }, SPACE{ 0x20, 0x39 },
    PGDN{ 0x22, 0x51 }, INSERT{ 0x2D, 0x52 }, CAPS{ 0x14, 0x3A }, OE_DE{ 0xC0, 0x27 }, OE_US{ 0xBA, 0x27 }, SS_DE{ 0xDB, 0x0C },
    HASH{ 0xBF, 0x2B }, OE_NEXT{ 0xDE, 0x28 };
static unsigned de(int vk, int scan) {
    if (vk >= 'A' && vk <= 'Z') return (unsigned)(vk + 32);
    if (vk >= '0' && vk <= '9') return (unsigned)vk;
    switch (scan) {
        case 0x27: return 0xF6; case 0x28: return 0xE4; case 0x1A: return 0xFC; case 0x0C: return 0xDF;
        case 0x33: return ','; case 0x2B: return '#'; case 0x39: return ' '; default: return 0;
    }
}
static unsigned us(int vk, int scan) {
    if (vk >= 'A' && vk <= 'Z') return (unsigned)(vk + 32);
    switch (scan) { case 0x27: return ';'; case 0x28: return '\''; case 0x1A: return '['; case 0x0C: return '-'; default: return 0; }
}
static bool press(TypeKeys& k, K key, bool on = true, bool plain = true) { return k.event(key.vk, key.scan, true, on, plain, de); }
static bool release(TypeKeys& k, K key, bool on = true) { return k.event(key.vk, key.scan, false, on, true, de); }
static std::string typed(TypeKeys& k) {
    std::string s;
    for (int i = 0; i < k.n; ++i) s += k.queue[i].ch < 128 ? (char)k.queue[i].ch : '?';
    k.n = 0;
    return s;
}

int main() {
    {   // no search: the game's, all of it
        TypeKeys k;
        check(!press(k, W, false) && !release(k, W, false) && !press(k, E, false) && !release(k, E, false), "no search: W and E are the game's");
        check(typed(k).empty(), "no search: nothing queued");
    }
    {   // a word: press and release kept, each letter once
        TypeKeys k;
        check(press(k, N) && release(k, N) && press(k, O) && release(k, O), "a word is kept from the game");
        check(typed(k) == "no", "and queued");
        check(press(k, N) && press(k, N) && press(k, N) && release(k, N), "a held letter is kept too");
        check(typed(k) == "n", "but counts once");
        check(press(k, N) && press(k, O) && release(k, N) && release(k, O), "typed fast, one over the other");
        check(typed(k) == "no", "both letters, in order");
    }
    {   // everything else is the game's or the mod's
        TypeKeys k;
        for (K key : { ONE, COMMA, ENTER, BACK, UP, SPACE, PGDN, HASH })
            check(!press(k, key) && !release(k, key), "no letter: digits, comma, Enter, Backspace, arrows, Space, Page Down");
        check(!press(k, E, true, false) && !release(k, E), "Ctrl, Alt, Windows key + a letter");
        check(typed(k).empty(), "none of them queued");
    }
    {   // the key that opened the map is still down
        TypeKeys k;
        check(!press(k, P, false), "P opens the map: the game's");
        check(!press(k, P) && !press(k, P), "held on: still the game's, no letters");
        check(!release(k, P), "and the game gets its release");
        check(typed(k).empty(), "nothing typed");
        check(press(k, P) && release(k, P) && typed(k) == "p", "pressed again it is a letter");
    }
    {   // the map closes while a letter is down
        TypeKeys k;
        check(press(k, W), "W typed");
        check(press(k, W, false), "the search is over, W still held: not suddenly the game's");
        check(release(k, W, false), "nor its release");
        check(!press(k, W, false) && !release(k, W, false), "the next press is the game's");
    }
    {   // the screen reader's commands: Insert + T, Caps Lock + T
        for (K mod : { INSERT, CAPS }) {
            TypeKeys k;
            check(!press(k, mod) && !press(k, T) && !release(k, T) && !release(k, mod), "the reader's key and what goes with it");
            check(typed(k).empty(), "is no letter");
            check(press(k, T) && release(k, T) && typed(k) == "t", "afterwards T is one again");
        }
    }
    {   // umlauts: as letters, or as the key when Windows is set to English
        TypeKeys k;
        check(press(k, OE_DE) && press(k, SS_DE), "o umlaut and sharp s, German layout");
        check(k.n == 2 && k.queue[0].ch == 0xF6 && k.queue[1].ch == 0xDF, "as letters");
        TypeKeys u;
        check(u.event(OE_US.vk, OE_US.scan, true, true, true, us) && u.event(OE_NEXT.vk, OE_NEXT.scan, true, true, true, us), "the same keys, English layout");
        check(u.n == 2 && u.queue[0].ch == 0 && u.queue[0].scan == 0x27 && u.queue[1].scan == 0x28, "told by their place");
    }
    {   // no overflow, no odd codes
        TypeKeys k;
        for (int i = 0; i < 100; ++i) { press(k, N); release(k, N); }
        check(k.n == TypeKeys::MAX, "a full queue stays full");
        check(!k.event(-1, 0, true, true, true, de) && !k.event(256, 0, true, true, true, de) && !k.event(1000, 0x31, false, true, true, de), "codes out of range");
        check(!TypeKeys::letter(0xD7) && !TypeKeys::letter(0xF7) && TypeKeys::letter(0xE9) && TypeKeys::letter(0x436) && !TypeKeys::letter('1'), "what a letter is");
    }
    std::printf("%d checks, %d failed\n", g_n, g_fail);
    return g_fail ? 1 : 0;
}
