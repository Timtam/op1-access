// radar_render_test.cpp -- the radar's sounds as you hear them: src/SpatialAudio.cpp itself
// with its HRTF, rendered into memory instead of a sound device (built and run by
// scripts/build-shim.cmd). It checks the walls' sound (2026-12-22, user: "much quieter than
// all the other sounds", "it is to run on in a loop, differ between the walls by the pitch
// alone, and get louder and quieter by how far they are") with the levels and pitches
// main.lua gives them and the sounds the mod ships -- and how loud the map markers' bell is
// (2026-12-23, on the radar and for the guide, Shift+Backspace) and the guide's people (as loud
// as the places) and how fast everything pings by its distance (2026-12-23, user: "the zone
// around objects in which they ping fastest is quite large"):
//   radar_render_test.exe <main.lua> <Assets folder>
#define MA_NO_WASAPI   // (miniaudio's silent device only)
#define MA_NO_DSOUND
#define MA_NO_WINMM
#define NOMINMAX
#include <windows.h>
// the shim is silent while another program is in front: here it never is
static HWND WINAPI test_foreground() { return (HWND)1; }
static DWORD WINAPI test_window_process(HWND, LPDWORD pid) { *pid = GetCurrentProcessId(); return 1; }
#define GetForegroundWindow test_foreground
#define GetWindowThreadProcessId test_window_process
#include "../../src/SpatialAudio.cpp"
#include <algorithm>
#include <fstream>
#include <sstream>
#include <string>

static int g_fail = 0;
static void check(bool ok, const char* what, double got, double lo, double hi) {
    std::printf("%s %-66s %.3f (want %.3f..%.3f)\n", ok ? "ok  " : "FAIL", what, got, lo, hi);
    if (!ok) ++g_fail;
}

struct Stereo { std::vector<float> l, r; };
static Stereo render(double seconds) {
    Stereo o;
    for (int b = (int)std::ceil(seconds * SR / FS); b > 0; --b) {
        render_block();
        for (int n = 0; n < FS; ++n) { o.l.push_back(g_block[2 * n]); o.r.push_back(g_block[2 * n + 1]); }
    }
    return o;
}
static void all_off() {
    for (int i = 0; i < MAX_SOURCES; ++i) SA_SetSource(i, 0, 0, 0, 0, 0);   // (as main.lua mutes the radar)
    render(0.3);
}
// how loud it is (K-weighted, both ears together, CueLevel.h's weighting) in steps of `win`
// seconds from `from` on
static std::vector<double> loudness(const Stereo& o, double from, double win) {
    auto weigh = [](const std::vector<float>& x) {
        cue::Biquad shelf{ 1.53512485958697, -2.69169618940638, 1.19839281085285, -1.69065929318241, 0.73248077421585 };
        cue::Biquad highpass{ 1.0, -2.0, 1.0, -1.99004745483398, 0.99007225036621 };
        std::vector<double> y(x.size());
        for (size_t k = 0; k < x.size(); ++k) y[k] = highpass.tick(shelf.tick(x[k]));
        return y;
    };
    const std::vector<double> l = weigh(o.l), r = weigh(o.r);
    const size_t w = (size_t)(win * SR);
    std::vector<double> out;
    for (size_t k = (size_t)(from * SR); k + w <= l.size(); k += w) {
        double e = 0.0;
        for (size_t j = k; j < k + w; ++j) e += l[j] * l[j] + r[j] * r[j];
        out.push_back(-0.691 + 10.0 * std::log10(e / (double)w + 1e-15));
    }
    return out;
}
static double mean_power(const std::vector<double>& db) {
    double e = 0.0;
    for (double d : db) e += std::pow(10.0, d / 10.0);
    return 10.0 * std::log10(e / (double)db.size());
}

// main.lua's own numbers: the value after the first line that begins with `key`
static std::string g_lua;
static const char* after(const std::string& key) {
    const size_t at = g_lua.find("\n" + key);
    if (at == std::string::npos) { std::printf("FAIL main.lua has no '%s'\n", key.c_str()); std::exit(1); }
    return g_lua.c_str() + at + 1 + key.size();
}
static double number(const std::string& key) { return std::atof(after(key)); }

struct Wall { const char* name; const char* side; float dx, dy; int cue; float semitones, trim; };

int main(int argc, char** argv) {
    if (argc < 3) { std::printf("radar_render_test.exe <main.lua> <Assets folder>\n"); return 2; }
    {
        std::ifstream f(argv[1], std::ios::binary);
        std::stringstream all;
        all << f.rdbuf();
        g_lua = "\n" + all.str();
    }
    const std::string assets = std::string(argv[2]) + "/";
    const float wallLen = (float)number("local WALL_LEN  = "), objLen = (float)number("local BEACON_RANGE   = ");
    const float wallLufs = (float)number("M.WALL_LUFS = ");
    float objSlope = 0.0f, wallSlope = 0.0f, objLufs[5] = {}, markerLufs = 0.0f, guideNpcLufs = 0.0f;
    if (std::sscanf(after("M.RADAR_SLOPE, M.WALL_SLOPE = "), "%f, %f", &objSlope, &wallSlope) != 2 ||
        std::sscanf(after("local CUE_LUFS  = {"), " [0] = %f, [1] = %f, [2] = %f, [3] = %f, [4] = %f, [13] = %f, [14] = %f",
                    &objLufs[0], &objLufs[1], &objLufs[2], &objLufs[3], &objLufs[4], &markerLufs, &guideNpcLufs) != 7) {
        std::printf("FAIL main.lua's slopes or CUE_LUFS read differently\n");
        return 1;
    }
    Wall walls[4] = { { "ahead", "up", 1, 0 }, { "right", "right", 0, 1 }, { "left", "left", 0, -1 }, { "behind", "down", -1, 0 } };
    const char* table = after("M.WALLS = {");
    for (Wall& w : walls) {
        const char* at = std::strstr(table, (std::string("    ") + w.side + " ").c_str());
        if (!at || std::sscanf(at + 4 + std::strlen(w.side), " = { cue = %d, st = %f, trim = %f", &w.cue, &w.semitones, &w.trim) != 3) {
            std::printf("FAIL main.lua's M.WALLS has no side '%s'\n", w.side);
            return 1;
        }
    }

    if (!SA_Init()) { std::printf("FAIL SA_Init: %s\n", SA_Status()); return 1; }
    ma_device_stop(&g_device);   // (its thread must not render beside this one)
    SA_SetRanges(objLen, wallLen, objSlope, wallSlope);
    SA_SetListener(0, 0, 0);
    auto room = [](bool on) {   // a reverb and echoes all around, or none
        SA_SetRoom(0, 1.4f, 0.9f, 0.6f, 15, 0.35f, 0, on ? 1.0f : 0.0f, 1.0f, 1.0f);
        for (int t = 0; t < 16; ++t) {
            const double a = TWO_PI * t / 16.0;
            SA_SetEcho(t, (float)std::cos(a), (float)std::sin(a), 0, 12, on ? 0.5f : 0.0f, 9000);
        }
    };
    auto at = [&](const Wall& w, float d) { SA_SetSource(28, 1, w.dx * d, w.dy * d, 0, w.cue); };

    // without a file the walls ping, each at a pitch of its own
    room(false);
    {
        at(walls[0], 80);
        const std::vector<double> l = loudness(render(1.5), 0.0, 0.02);
        const double hi = *std::max_element(l.begin(), l.end()), lo = *std::min_element(l.begin() + 25, l.end());
        check(hi > -45.0 && lo < hi - 30.0, "no wall file: the built-in tone, in pings (loudest - quietest)", hi - lo, 30.0, 200.0);
        all_off();
    }

    // the sounds the mod ships
    const char* objects[5] = { "chest", "exit", "npc", "building", "shop" };
    for (int k = 0; k < 5; ++k) {
        if (!SA_LoadCue(k, (assets + objects[k] + ".flac").c_str(), objLufs[k], 1.0f, 0, nullptr)) { std::printf("FAIL no %s.flac\n", objects[k]); ++g_fail; }
    }
    for (Wall& w : walls) {
        SA_CueInfo i{};
        const int ok = SA_LoadCue(w.cue, (assets + "wall.flac").c_str(), wallLufs + w.trim, (float)std::pow(2.0, w.semitones / 12.0), 1, &i);
        std::printf("%s wall %-6s %+3.0f semitones: a loop of %.2f s, %+.1f dB\n", ok ? "ok  " : "FAIL", w.name, w.semitones, i.seconds, i.gainDb);
        if (!ok) ++g_fail;
    }

    // the walls differ by their pitch: the same sound, each played faster or slower -- its
    // length says how much (the blend of 0.2 s taken from each)
    {
        double st[4];
        for (int k = 0; k < 4; ++k) st[k] = walls[k].semitones;
        std::sort(st, st + 4);
        const double apart = std::min(st[1] - st[0], std::min(st[2] - st[1], st[3] - st[2]));
        check(apart >= 4.0, "every wall's pitch at least 4 semitones from the next", apart, 4.0, 48.0);
        const double len0 = g_cueLen[walls[0].cue] + LOOP_XF * SR, len3 = g_cueLen[walls[3].cue] + LOOP_XF * SR;
        const double heard = 12.0 * std::log2(len3 / len0), want = walls[0].semitones - walls[3].semitones;
        check(std::fabs(heard - want) < 0.05, "  and played so: ahead above behind by (semitones)", heard, want - 0.05, want + 0.05);
    }

    // by nothing else: as loud as each other at the same distance, dry in any room, without a
    // gap, a swell or a dip; and quieter with every metre
    std::vector<std::vector<double>> by(4);
    const float dist[5] = { 40, 80, 150, 270, 400 };
    for (int k = 0; k < 4; ++k) {
        for (float d : dist) {
            room(d == 150 || d == 400);
            at(walls[k], d);
            const std::vector<double> l = loudness(render(3.0), 0.4, 0.1);
            by[k].push_back(mean_power(l));
            if (d == 80) {
                const double lo = *std::min_element(l.begin(), l.end()) - by[k].back(), hi = *std::max_element(l.begin(), l.end()) - by[k].back();
                check(lo > -3.0 && hi < 3.0, (std::string("wall ") + walls[k].name + ": runs on without a gap (dB round its mean)").c_str(), std::max(-lo, hi), 0.0, 3.0);
            }
            all_off();
        }
    }
    for (int j = 0; j < 5; ++j) {
        double lo = 1e9, hi = -1e9;
        for (int k = 0; k < 4; ++k) { lo = std::min(lo, by[k][j]); hi = std::max(hi, by[k][j]); }
        char what[96];
        std::snprintf(what, sizeof(what), "%.1f m: the four as loud as each other (dB apart; %.1f)", dist[j] / 100, hi);
        check(hi - lo < 0.5, what, hi - lo, 0.0, 0.5);
        if (j) check(hi < by[0][j - 1] - 2.0, "  and quieter than nearer (dB)", by[0][j - 1] - hi, 2.0, 60.0);
    }

    // much quieter than everything else at the same distance (the objects' loudest 0.4 s)
    room(false);
    {
        auto loudest = [&](int c) {   // a cue's loudest 0.4 s, 1.5 m ahead on the right
            SA_SetSource(0, 1, 106.0f, 106.0f, 0, c);
            const std::vector<double> l = loudness(render(1.7), 0.0, 0.1);
            double best = -1e9;
            for (size_t k = 0; k + 4 <= l.size(); ++k) best = std::max(best, mean_power(std::vector<double>(l.begin() + k, l.begin() + k + 4)));
            all_off();
            return best;
        };
        double object[5], quietest = 1e9;
        for (int c = 0; c < 5; ++c) quietest = std::min(quietest, object[c] = loudest(c));
        check(quietest - by[0][2] > 10.0, "1.5 m: under the quietest object's sound by (dB)", quietest - by[0][2], 10.0, 60.0);

        // A MARKER'S BELL is as loud as the places, on the radar and for the guide. THE GUIDE
        // (Shift+Backspace) plays a person louder than the radar (there people are 11 dB under
        // the places)
        if (!SA_LoadCue(13, (assets + "marker.flac").c_str(), markerLufs, 1.0f, 0, nullptr)) { std::printf("FAIL no marker.flac\n"); ++g_fail; }
        if (!SA_LoadCue(14, (assets + "npc.flac").c_str(), guideNpcLufs, 1.0f, 0, nullptr)) { std::printf("FAIL no npc.flac for the guide\n"); ++g_fail; }
        const double marker = loudest(13), person = loudest(14);
        std::printf("     1.5 m off: chest %.1f, exit %.1f, building %.1f, shop %.1f, marker %.1f, person %.1f, the radar's person %.1f LUFS\n",
                    object[0], object[1], object[3], object[4], marker, person, object[2]);
        check(std::fabs(marker - object[0]) < 1.0, "a marker's bell: as loud as a chest (dB over it)", marker - object[0], -1.0, 1.0);
        check(person > object[2] + 5.0, "the guide to a person: louder than the radar's people by (dB)", person - object[2], 5.0, 11.0);
        check(std::fabs(person - object[0]) < 3.0, "  and not far from the places (dB over the chest)", person - object[0], -3.0, 3.0);
    }

    // HOW FAST THEY PING: the time from one ping's start to the next, as rendered. Every
    // sound at its fastest right beside the thing only, clearly slower 3 m and more away
    {
        auto every = [&](int c, float d, float farAt, float slowest) {   // seconds
            SA_SetPings(0, farAt, slowest);
            SA_SetSource(0, 1, d, 0, 0, c);
            long long last = -1, first = -1, end = -1;
            int n = 0;
            for (long long b = 0; b < (long long)(7.0 * SR / FS); ++b) {
                render_block();
                const long long pos = g_src[0].cyclePos;
                if (last >= 0 && pos < last) {   // (a ping began pos samples before the block's end)
                    end = (b + 1) * FS - pos;
                    if (first < 0) first = end; else ++n;
                }
                last = pos;
            }
            all_off();
            return n > 0 ? (double)(end - first) / SR / n : 0.0;
        };
        float guideFar = 0.0f, guideSlow = 0.0f;
        if (std::sscanf(after("NV.GUIDE_PINGS = { NV.GUIDE_FAR, "), "%f", &guideSlow) != 1 ||
            std::sscanf(after("NV.GUIDE_REACH, NV.GUIDE_OFF, NV.GUIDE_OFF_T, NV.GUIDE_FAR = "), "%*f, %*f, %*f, %f", &guideFar) != 1) {
            std::printf("FAIL main.lua's NV.GUIDE_PINGS read differently\n");
            ++g_fail;
        }
        const char* names[6] = { "chest", "exit", "npc", "building", "shop", "marker" };
        const int cues[6] = { 0, 1, 2, 3, 4, 13 };
        for (int k = 0; k < 6; ++k) {
            const int c = cues[k];
            const double beside = every(c, 100, 0, 0), at18 = every(c, 178, 0, 0), at3 = every(c, 300, 0, 0),
                         at5 = every(c, 500, 0, 0), at8 = every(c, 800, 0, 0), at20 = every(c, 2000, 0, 0);
            const double guide = every(c, 178, guideFar, guideSlow), guide5 = every(c, 500, guideFar, guideSlow),
                         guide10 = every(c, 1000, guideFar, guideSlow);
            std::printf("     %-8s a ping every: 1 m %.2f, 1.8 m %.2f, 3 m %.2f, 5 m %.2f, 8 m %.2f, 20 m %.2f s; the guide 1.8 m %.2f, 5 m %.2f, 10 m %.2f s\n",
                        names[k], beside, at18, at3, at5, at8, at20, guide, guide5, guide10);
            const double least = (double)(g_cueLen[c] + PING_MINGAP) / SR;
            char what[96];
            std::snprintf(what, sizeof(what), "%s: one ping right after the other beside it (s)", names[k]);
            check(std::fabs(beside - least) < 0.005, what, beside, least, least);
            if (c != 2) check(std::fabs(at18 - least) < 0.005, "  and up to 1.8 m", at18, least, least);
            else check(at18 > beside * 1.3 && at3 > beside * 2.0, "  a person: 1.2 m, twice as slow at 3 m (times)", at3 / beside, 2.0, 3.0);
            check(at3 > beside * 1.35 && at5 > beside * 1.6, "  clearly slower from 3 m on (times)", at3 / beside, 1.35, 9.0);
            check(at8 > at5 && at20 > at8 && at20 < 1.51, "  still slower farther off, at most 1.5 s", at20, 1.0, 1.51);
            check(guide <= at18 + 0.005 && guide10 < 0.88 && guide5 < 0.88, "  the guide: never fewer than one in 0.87 s", std::max(guide5, guide10), 0.2, 0.88);
        }
    }

    // THE LIST OF THE MOD'S SOUNDS (main.lua's M.learn): a sound is to come with the key that
    // asks for it, not when its slot's turn in the radar comes (SA_PingNow)
    {
        // seconds from switching on to the first ping's start and to the second's; asked again
        // in the middle of the first one: again
        auto pings = [&](int slot, bool now, bool again, double& second) {
            SA_SetSource(slot, 1, 250, 0, 0, 0);
            if (now) SA_PingNow(slot);
            long long start = -1;
            second = -1.0;
            for (long long b = 0; second < 0.0 && b < (long long)(5.0 * SR / FS); ++b) {
                render_block();
                if (g_src[slot].pingLen <= 0) continue;   // (none yet)
                const long long at = (b + 1) * FS - g_src[slot].cyclePos;
                if (start < 0) start = at;
                else if (at > start) second = (double)at / SR;
                if (again && b == 12) SA_PingNow(slot);
            }
            all_off();
            return (double)start / SR;
        };
        double second = 0.0;
        for (int slot = 0; slot < 4; ++slot) {
            const double own = pings(slot, false, false, second), cycle = second - own;
            char what[96];
            std::snprintf(what, sizeof(what), "slot %d: by itself its first ping after a while (s)", slot);
            check(own > 0.3, what, own, 0.3, 1.5);
            const double asked = pings(slot, true, false, second);
            check(asked == 0.0, "  asked for: at once", asked, 0.0, 0.0);
            check(std::fabs(second - cycle) < 0.001, "  the next one in its own time (s)", second, cycle, cycle);
            pings(slot, true, true, second);
            check(std::fabs(second - cycle) < 0.001, "  asked for while one is playing: it plays on (s)", second, cycle, cycle);
        }
    }

    // switched off (main.lua mutes with zeros, cue type 0 = the chest's): it fades out as it
    // is, no other sound for a moment, and in a room nothing rings on
    room(true);
    {
        at(walls[3], 80);
        const double before = mean_power(loudness(render(1.0), 0.4, 0.1));
        for (int i = 0; i < MAX_SOURCES; ++i) SA_SetSource(i, 0, 0, 0, 0, 0);
        const std::vector<double> l = loudness(render(0.4), 0.0, 0.02);
        const double most = *std::max_element(l.begin(), l.end());
        check(most < before + 3.0, "switched off: nothing louder than it was (dB over it)", most - before, -60.0, 3.0);
        check(l[1] > before - 12.0, "  a fade, no break: still there after 20 ms (dB over it)", l[1] - before, -12.0, 3.0);
        const double left = *std::max_element(l.begin() + 8, l.end());
        check(left < -90.0, "  silent after 0.16 s, reverb and echoes too", left, -200.0, -90.0);
    }

    SA_Shutdown();
    std::printf(g_fail ? "%d FAILED\n" : "all passed\n", g_fail);
    return g_fail ? 1 : 0;
}
