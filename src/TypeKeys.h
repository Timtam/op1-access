// TypeKeys.h -- which key presses belong to a word the player types (2026-12-23, user: "the
// world map is hard to survey ... something like a forward search? If I type 'no', do I find
// Nordkamp?").
//
// On the world map the letters are the search's. The game would move the map's cursor with
// W A S D and confirm with E, so what is typed has to be kept from it: the keyboard hook
// (Shim.cpp, keyguard) asks here about every key while a search listens. The rules:
// - Letters as the keyboard layout gives them, and the four keys that are letters on a German
//   keyboard but not in every layout Windows may be set to (beside()). No Ctrl, Alt or Windows
//   key, and nothing while a screen reader's own key (Insert, Caps Lock) is held: Insert + T is
//   its command, not a letter.
// - Who gets a press gets its release. A key held since before the search -- the one that
//   opened the map -- stays the game's until it is let go, or the game would take it for held
//   for good; its repeats are no letters.
// - A held key counts once.
// No Windows calls in here: checked by tests/cpp/type_keys_test.cpp.
#pragma once
#include <cstdint>

struct TypeKeys {
    struct Key { uint16_t ch; uint16_t scan; };   // ch 0: one of the four keys, no letter here
    static constexpr int MAX = 32;

    bool down[256] = {};   // held, as the hook saw it
    bool mine[256] = {};   // its press was kept from the game
    bool reader[2] = {};   // Insert, Caps Lock held
    Key  queue[MAX] = {};
    int  n = 0;

    static bool letter(unsigned ch) {
        return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
            || (ch >= 0xC0 && ch < 0x2000 && ch != 0xD7 && ch != 0xF7);
    }
    // the keys right of P, right of L, right of that one, right of 0: Ü Ö Ä ß on a German one
    static bool beside(int scan) { return scan == 0x1A || scan == 0x27 || scan == 0x28 || scan == 0x0C; }

    // One key event. on: a search listens; plain: no Ctrl, Alt or Windows key held;
    // chr(vk, scan): the character the key gives without Shift, 0 none -> keep it from the game?
    template <class F>
    bool event(int vk, int scan, bool press, bool on, bool plain, F chr) {
        if (vk < 0 || vk > 255) return false;
        if (vk == 0x2D) reader[0] = press;   // VK_INSERT
        if (vk == 0x14) reader[1] = press;   // VK_CAPITAL
        if (!press) {
            const bool keep = mine[vk];
            down[vk] = mine[vk] = false;
            return keep;
        }
        const bool again = down[vk];
        down[vk] = true;
        if (again) return mine[vk];
        if (!on || !plain || reader[0] || reader[1]) return false;
        const unsigned ch = chr(vk, scan);
        const bool is = letter(ch);
        if (!is && !beside(scan)) return false;
        mine[vk] = true;
        if (n < MAX) queue[n++] = Key{ (uint16_t)(is ? ch : 0), (uint16_t)scan };
        return true;
    }
};
