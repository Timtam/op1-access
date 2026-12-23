// reverb_test.cpp -- checks src/Reverb.h without the game (built and run by
// scripts/build-shim.cmd): the decay times the network reaches, per band too, that it
// stays stable (also while its decay and pre-delay change), its level against the fixed
// reverb the radar had before 2026-11-29 (REV_CAL in SpatialAudio.cpp comes from here),
// and the early echoes (EchoTap). And src/RadarLaw.h (the distance law) and src/CueLevel.h
// (how a cue file is made ready: its silence cut, its loudness).
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <vector>
#include "../../src/Reverb.h"
#include "../../src/RadarLaw.h"
#include "../../src/CueLevel.h"

static const float SR = 48000.0f;
static int g_fail = 0;
static void check(bool ok, const char* what, double got, double lo, double hi) {
    std::printf("%s %-50s %.3f (want %.3f..%.3f)\n", ok ? "ok  " : "FAIL", what, got, lo, hi);
    if (!ok) ++g_fail;
}

// The radar's reverb until 2026-11-29 (SpatialAudio.cpp, Freeverb-style), for the level.
namespace oldrv {
constexpr int RV_COMB = 4, RV_AP = 2;
constexpr int combL[RV_COMB] = { 1214, 1293, 1390, 1476 };
constexpr int combR[RV_COMB] = { 1237, 1316, 1413, 1499 };
constexpr int apL[RV_AP] = { 605, 480 };
constexpr int apR[RV_AP] = { 628, 503 };
constexpr float FB = 0.80f, DAMP = 0.25f, APFB = 0.5f, WET = 0.10f;
float cbL[RV_COMB][1600], cbR[RV_COMB][1600];
int cpL[RV_COMB], cpR[RV_COMB];
float csL[RV_COMB], csR[RV_COMB];
float abL[RV_AP][700], abR[RV_AP][700];
int apL_[RV_AP], apR_[RV_AP];
float comb(float in, float* buf, int len, int& pos, float& st) {
    float out = buf[pos];
    st = out * (1.0f - DAMP) + st * DAMP;
    buf[pos] = in + st * FB;
    if (++pos >= len) pos = 0;
    return out;
}
float ap(float in, float* buf, int len, int& pos) {
    float bo = buf[pos];
    float out = bo - in;
    buf[pos] = in + bo * APFB;
    if (++pos >= len) pos = 0;
    return out;
}
// -> the energy of the stereo output for one input sample
double tick(float in) {
    float wL = 0, wR = 0;
    for (int c = 0; c < RV_COMB; ++c) wL += comb(in, cbL[c], combL[c], cpL[c], csL[c]);
    for (int c = 0; c < RV_COMB; ++c) wR += comb(in, cbR[c], combR[c], cpR[c], csR[c]);
    for (int a = 0; a < RV_AP; ++a) wL = ap(wL, abL[a], apL[a], apL_[a]);
    for (int a = 0; a < RV_AP; ++a) wR = ap(wR, abR[a], apR[a], apR_[a]);
    return (double)(wL * WET) * (wL * WET) + (double)(wR * WET) * (wR * WET);
}
}

static op1rev::FDN g_fdn;   // (static: 600 KB of delay lines)

// second-order (two one-poles) lowpass / highpass, for measuring one band
struct Lp2 {
    float a = 0, s1 = 0, s2 = 0;
    explicit Lp2(float fc) : a(std::exp(-6.2831853f * fc / SR)) {}
    float lp(float x) { s1 += (1.0f - a) * (x - s1); s2 += (1.0f - a) * (s1 - s2); return s2; }
    float hp(float x) { s1 += (1.0f - a) * (x - s1); const float h1 = x - s1; s2 += (1.0f - a) * (h1 - s2); return h1 - s2; }
};
// the FDN's impulse response, one value per sample: the energy of all four outputs --
// broadband (band 0), below 100 Hz (1), 400 Hz - 2.5 kHz (2), above 7 kHz (3)
static std::vector<double> fdn_ir(int n, int band = 0) {
    std::vector<double> e(n);
    std::vector<Lp2> f1(op1rev::OUTS, Lp2(100.0f)), f2a(op1rev::OUTS, Lp2(400.0f)), f2b(op1rev::OUTS, Lp2(2500.0f)),
                     f3(op1rev::OUTS, Lp2(7000.0f));
    for (int i = 0; i < n; ++i) {
        if (i % 1024 == 0) g_fdn.beginBlock(1024);
        float o[op1rev::OUTS];
        g_fdn.tick(i == 0 ? 1.0f : 0.0f, o);
        double s = 0;
        for (int k = 0; k < op1rev::OUTS; ++k) {
            float v = o[k];
            if (band == 1) v = f1[k].lp(v);
            if (band == 2) v = f2b[k].lp(f2a[k].hp(v));
            if (band == 3) v = f3[k].hp(v);
            s += (double)v * v;
        }
        e[i] = s;
    }
    return e;
}
static double total(const std::vector<double>& e) { double s = 0; for (double v : e) s += v; return s; }
// RT60 from the Schroeder decay curve: the slope between -5 and -25 dB, extrapolated
static double rt60(const std::vector<double>& e) {
    std::vector<double> edc(e.size());
    double s = 0;
    for (size_t i = e.size(); i-- > 0;) { s += e[i]; edc[i] = s; }
    const double e0 = edc[0];
    long t5 = -1, t25 = -1;
    for (size_t i = 0; i < edc.size(); ++i) {
        const double db = 10.0 * std::log10(edc[i] / e0 + 1e-30);
        if (t5 < 0 && db <= -5.0) t5 = (long)i;
        if (t25 < 0 && db <= -25.0) { t25 = (long)i; break; }
    }
    if (t5 < 0 || t25 < 0) return -1.0;
    return 3.0 * (double)(t25 - t5) / SR;
}
static op1rev::Params room(float rl, float rm, float rh, float size, float pre = 0, float cut = 0) {
    op1rev::Params p;
    p.rtLow = rl; p.rtMid = rm; p.rtHigh = rh; p.size = size; p.preDelayMs = pre; p.hiCut = cut;
    return p;
}

int main() {
    const int NIR = (int)(SR * 14);
    // 1) the old reverb's level
    std::vector<double> eo(NIR);
    for (int i = 0; i < NIR; ++i) eo[i] = oldrv::tick(i == 0 ? 1.0f : 0.0f);
    const double eOld = total(eo);
    std::printf("old reverb: energy %.6f, RT60 %.2f s\n", eOld, rt60(eo));

    // 2) decay time in the mid band, all bands set alike, over sizes (the modulation must
    //    not spoil it; it does take some highs, like air)
    const float rts[] = { 0.5f, 1.0f, 3.3f, 6.0f };
    const float sizes[] = { 0.3f, 0.8f, 1.6f, 2.2f };
    for (float rt : rts) for (float sz : sizes) {
        g_fdn.configure(room(rt, rt, rt, sz), SR);
        const double m = rt60(fdn_ir(NIR, 2));
        char what[96]; std::snprintf(what, sizeof what, "RT60 mids rt=%.1f size=%.1f", rt, sz);
        check(m > rt * 0.88 && m < rt * 1.12, what, m, rt * 0.88, rt * 1.12);
    }

    // 3) three bands: a cathedral (lows 6 s, mids 4 s, highs 1.5 s)
    {
        g_fdn.configure(room(6.0f, 4.0f, 1.5f, 1.6f), SR);
        const double lo = rt60(fdn_ir(NIR, 1)), mid = rt60(fdn_ir(NIR, 2)), hi = rt60(fdn_ir(NIR, 3));
        std::printf("cathedral bands: low %.2f, mid %.2f, high %.2f s\n", lo, mid, hi);
        check(lo > 4.8 && lo < 7.0, "cathedral: lows (below 100 Hz) ring ~6 s", lo, 4.8, 7.0);
        check(mid > 3.2 && mid < 4.8, "  mids ~4 s", mid, 3.2, 4.8);
        check(hi > 0.8 && hi < 2.0, "  highs (above 7 kHz) ~1.5 s", hi, 0.8, 2.0);
        // and the other way round: a wooden room, lows shorter than mids
        g_fdn.configure(room(0.4f, 0.8f, 0.6f, 0.4f), SR);
        const double lo2 = rt60(fdn_ir(NIR, 1)), mid2 = rt60(fdn_ir(NIR, 2));
        std::printf("wood bands: low %.2f, mid %.2f s\n", lo2, mid2);
        check(lo2 < mid2 && lo2 > 0.3 && lo2 < 0.55, "wood: lows shorter (~0.4 s)", lo2, 0.3, 0.55);
    }

    // 4) pre-delay: nothing before it; and it glides when it changes
    {
        g_fdn.configure(room(1, 1, 1, 0.3f, 25), SR);
        const auto e = fdn_ir((int)(SR * 0.1));
        int first = -1;
        for (size_t i = 0; i < e.size(); ++i) if (e[i] > 1e-12) { first = (int)i; break; }
        const double ms = first * 1000.0 / SR;
        check(ms >= 25.0 && ms < 40.0, "first output after the 25 ms pre-delay (ms)", ms, 25.0, 40.0);
    }

    // 5) stability: 60 s of noise into the longest room, the decay and pre-delay changing
    //    every few seconds while it sounds
    {
        g_fdn.configure(room(9, 9, 9, 2.2f, 5), SR);
        unsigned s = 12345;
        double peak = 0; bool finite = true;
        for (int i = 0; i < (int)(SR * 60); ++i) {
            if (i % 1024 == 0) {
                if (i % (1024 * 150) == 0) {
                    const float r = 0.3f + (float)((i / (1024 * 150)) % 5) * 2.0f;
                    g_fdn.setDecay(room(r * 1.3f, r, r * 0.4f, 2.2f, 5.0f + (float)((i / 1024) % 7) * 20.0f, 9000));
                }
                g_fdn.beginBlock(1024);
            }
            s = s * 1664525u + 1013904223u;
            const float in = ((float)(s >> 8) / 16777216.0f - 0.5f) * 0.5f;
            float o[op1rev::OUTS];
            g_fdn.tick(in, o);
            for (int k = 0; k < op1rev::OUTS; ++k) {
                if (!std::isfinite(o[k])) { finite = false; break; }
                peak = std::fmax(peak, std::fabs(o[k]));
            }
            if (!finite) break;
        }
        check(finite && peak < 50.0, "60 s noise, decay and pre-delay changing: bounded", peak, 0.0, 50.0);
    }

    // 6) a live decay change takes hold: 1 s -> 4 s mid-tail rings longer
    {
        g_fdn.configure(room(1, 1, 1, 1.0f), SR);
        std::vector<double> a = fdn_ir((int)(SR * 0.2));
        g_fdn.setDecay(room(4, 4, 4, 1.0f));
        std::vector<double> b = fdn_ir(NIR);   // (no new impulse: the tail goes on, now slower)
        const double m = rt60(b);
        check(m > 3.0 && m < 5.0, "decay changed live: the rest of the tail ~4 s", m, 3.0, 5.0);
    }

    // 7) clamping: absurd values stay usable
    {
        op1rev::Params p = room(-1, 99, -5, 100, 1e6f, 5);
        p.clamp();
        const bool ok = p.rtLow >= 0.1f && p.rtMid <= 9.0f && p.rtHigh >= 0.05f && p.size <= 2.2f &&
                        p.preDelayMs <= 300.0f && p.hiCut >= 500.0f;
        check(ok, "clamped parameters", p.size, 0.2, 2.2);
    }

    // 8) the four outputs are decorrelated (the virtual speakers around you)
    {
        g_fdn.configure(room(2, 2, 2, 1.0f), SR);
        double c01 = 0, e0 = 0, e1 = 0;
        for (int i = 0; i < (int)(SR * 2); ++i) {
            if (i % 1024 == 0) g_fdn.beginBlock(1024);
            float o[op1rev::OUTS];
            g_fdn.tick(i == 0 ? 1.0f : 0.0f, o);
            c01 += (double)o[0] * o[1]; e0 += (double)o[0] * o[0]; e1 += (double)o[1] * o[1];
        }
        const double r = std::fabs(c01) / std::sqrt(e0 * e1);
        check(r < 0.2, "outputs 1 and 2 decorrelated (|correlation|)", r, 0.0, 0.2);
    }

    // 9) the level against the old reverb: REV_CAL for the default room
    {
        op1rev::Params p;   // the defaults = the radar's fallback room
        g_fdn.configure(p, SR);
        const auto e = fdn_ir(NIR);
        const double eNew = total(e);
        const double cal = std::sqrt(eOld / eNew);
        std::printf("default room: energy %.6f, RT60 %.2f s -> REV_CAL %.4f\n", eNew, rt60(e), cal);
        struct { const char* name; op1rev::Params p; } pre[] = {
            { "hut 0.5 s",       room(0.45f, 0.5f, 0.4f, 0.2f, 4, 12000) },
            { "hall 2 s",        room(2.4f, 2.0f, 1.2f, 0.8f, 25, 12000) },
            { "cathedral 6 s",   room(7.0f, 6.0f, 2.0f, 1.4f, 60, 12000) },
            { "cave 3.3 s",      room(3.6f, 3.3f, 2.4f, 1.0f, 10, 8100) },
            { "street 1 s",      room(1.1f, 1.0f, 0.7f, 0.6f, 15, 12000) },
            { "field 0.3 s",     room(0.35f, 0.3f, 0.2f, 1.0f, 30, 12000) },
        };
        for (auto& q : pre) {
            g_fdn.configure(q.p, SR);
            const auto eq = fdn_ir(NIR);
            std::printf("  %-14s RT60 %.2f s, level %+.1f dB against the old reverb (wet 1)\n", q.name, rt60(eq),
                10.0 * std::log10(total(eq) * cal * cal / eOld));
        }
    }

    // 10) an early echo (EchoTap): an impulse comes back after its delay, at its gain; the
    //     delay glides; a big jump fades the echo out first and starts it anew from silence
    {
        constexpr int LINE = 16384, BLK = 1024;
        static float line[LINE];
        static float out[BLK];
        op1rev::EchoTap tap = {};
        int pos = 0;
        auto block = [&](bool impulse, float delay, float gain) {
            const int start = pos;
            for (int i = 0; i < BLK; ++i) { line[pos] = (impulse && i == 0) ? 1.0f : 0.0f; pos = (pos + 1) & (LINE - 1); }
            tap.process(line, LINE - 1, start, BLK, delay, gain, 0.0f, out);
        };
        block(false, 100.0f, 0.5f);   // warms up: the gain ramps in from 0
        block(true, 100.0f, 0.5f);    // an impulse at the block's start
        int peak = 0;
        for (int i = 1; i < BLK; ++i) if (std::fabs(out[i]) > std::fabs(out[peak])) peak = i;
        check(peak == 100, "the echo after its delay (samples)", peak, 100, 100);
        check(std::fabs(out[100] - 0.5f) < 1e-4, "at its gain", out[100], 0.4999, 0.5001);
        block(true, 140.0f, 0.5f);
        peak = 0;
        for (int i = 1; i < BLK; ++i) if (std::fabs(out[i]) > std::fabs(out[peak])) peak = i;
        check(peak >= 100 && peak <= 104, "a glide moves it gently (peak sample)", peak, 100, 104);
        block(false, 3000.0f, 0.5f);
        check(std::fabs(tap.gain) < 1e-6, "a jump: faded out first", tap.gain, 0.0, 0.0);
        check(std::fabs(tap.delay - 3000.0f) < 1e-3, "  then at the new delay", tap.delay, 3000.0, 3000.0);
        op1rev::EchoTap t2 = {};
        pos = 0;
        std::fill(line, line + LINE, 0.0f);
        tap = t2;
        block(false, 50.5f, 1.0f);
        block(true, 50.5f, 1.0f);
        check(std::fabs(out[50] - 0.5f) < 1e-4 && std::fabs(out[51] - 0.5f) < 1e-4, "half a sample: split in two", out[50], 0.4999, 0.5001);
    }

    // 11) the network's energy table (op1rev::energy, for the critical distance main.lua
    //     works out) against the network itself: on its points and between them
    {
        struct { float rt, sz; } pts[] = { { 0.3f, 0.2f }, { 0.6f, 0.2f }, { 4.0f, 0.4f }, { 8.0f, 1.6f }, { 2.0f, 0.8f },
                                           { 0.65f, 0.2f }, { 4.9f, 0.6f }, { 1.5f, 1.2f }, { 0.5f, 1.24f } };
        for (auto& q : pts) {
            g_fdn.configure(room(q.rt * 1.1f, q.rt, q.rt * 0.7f, q.sz, 0, 12000), SR);
            const double e = total(fdn_ir((int)(SR * std::max(2.0f, q.rt * 2.0f))));
            const double t = op1rev::energy(q.rt, q.sz);
            char what[96]; std::snprintf(what, sizeof what, "energy table rt=%.2f size=%.2f (measured/table)", q.rt, q.sz);
            check(e / t > 0.88 && e / t < 1.12, what, e / t, 0.88, 1.12);
        }
    }

    // 12) the radar's distance law (RadarLaw.h): 9 dB per doubling for objects, the edge fade,
    //     the ping cycle the same factor slower per doubling
    {
        auto db = [](float g) { return 20.0 * std::log10(g > 1e-9f ? g : 1e-9f); };
        check(std::fabs(db(radar::law(150, false, 9.0f))) < 0.01, "objects: 0 dB at 1.5 m", db(radar::law(150, false, 9.0f)), -0.01, 0.01);
        check(std::fabs(db(radar::law(300, false, 9.0f)) + 9.0) < 0.05, "  -9 dB at 3 m", db(radar::law(300, false, 9.0f)), -9.05, -8.95);
        check(std::fabs(db(radar::law(1200, false, 9.0f)) + 27.0) < 0.1, "  -27 dB at 12 m", db(radar::law(1200, false, 9.0f)), -27.1, -26.9);
        check(radar::law(50, false, 9.0f) == 1.6f, "  closer in up to +4 dB", radar::law(50, false, 9.0f), 1.6, 1.6);
        check(std::fabs(db(radar::law(110, false, 9.0f)) - 4.0) < 0.1, "  +4 dB at 1.1 m (the law goes on)", db(radar::law(110, false, 9.0f)), 3.9, 4.1);
        check(radar::flatten_z(-82.0f, 150.0f) == 0.0f && radar::flatten_z(-400.0f, 150.0f) == -250.0f &&
              radar::flatten_z(300.0f, 150.0f) == 150.0f, "the same floor is level, another floor the rest",
              radar::flatten_z(-400.0f, 150.0f), -250.0, -250.0);
        check(std::fabs(radar::echo_share(100, 150) - 0.25f) < 1e-4 && radar::echo_share(2000, 150) > 0.86f,
              "echo share: 1 m off 25 %, 20 m off ~87 % (walls 1.5 m around)", radar::echo_share(100, 150), 0.2499, 0.2501);
        check(radar::soft_limit(0.5f) == 0.5f && radar::soft_limit(3.0f) <= 1.0f && radar::soft_limit(-3.0f) >= -1.0f &&
              radar::soft_limit(0.9f) > 0.85f, "soft limit: unchanged to 0.8, never past 1", radar::soft_limit(3.0f), 0.99, 1.0);
        check(std::fabs(radar::law(160, true, 6.0206f) - 0.5f) < 1e-3, "walls: 6 dB per doubling as before (160 = -6 dB)", radar::law(160, true, 6.0206f), 0.499, 0.501);
        check(radar::edge_fade(1800, false, 2500) == 1.0f && radar::edge_fade(2500, false, 2500) == 0.0f &&
              std::fabs(radar::edge_fade(2187.5f, false, 2500) - 0.5f) < 1e-3, "edge: full to 75 %, half at 87.5 %, silent at the range",
              radar::edge_fade(2187.5f, false, 2500), 0.499, 0.501);
        const int FAST = (int)(0.22 * 48000), SLOW = (int)(1.50 * 48000);
        check(radar::ping_cycle(50, 100, 2500, FAST, SLOW) == FAST && radar::ping_cycle(9000, 100, 2500, FAST, SLOW) == SLOW,
              "pings: fastest near, slowest at the range", radar::ping_cycle(9000, 100, 2500, FAST, SLOW), SLOW, SLOW);
        const double r1 = (double)radar::ping_cycle(400, 100, 2500, FAST, SLOW) / radar::ping_cycle(200, 100, 2500, FAST, SLOW);
        const double r2 = (double)radar::ping_cycle(1600, 100, 2500, FAST, SLOW) / radar::ping_cycle(800, 100, 2500, FAST, SLOW);
        check(std::fabs(r1 - r2) < 0.01 && r1 > 1.4 && r1 < 1.6, "  the same factor per doubling (~1.5)", r1, 1.4, 1.6);
        const double s2 = radar::ping_cycle(200, 100, 2500, FAST, SLOW) / 48000.0;
        check(s2 > 0.30 && s2 < 0.36, "  2 m: a ping every ~0.33 s", s2, 0.30, 0.36);
        // a sound that long can't ping that fast (2026-12-23, user: the zone in which things
        // ping fastest is too large): at its fastest within 1.8 m only, from there on slower
        const float W = 180.0f;
        auto every = [&](float d, double sound) {
            return radar::ping_cycle(d, 100, 2500, FAST, SLOW, (int)((sound + 0.05) * 48000), W) / 48000.0;
        };
        for (double sound : { 0.73, 0.59, 0.53, 0.40, 0.31 }) {   // chest, building, passage, shop, marker
            const double least = sound + 0.05;
            char what[96];
            std::snprintf(what, sizeof what, "a sound of %.2f s: one after the other right beside it", sound);
            check(std::fabs(every(60, sound) - least) < 1e-3 && std::fabs(every(W, sound) - least) < 1e-3, what, every(W, sound), least, least);
            check(every(W * 2, sound) > 1.35 * least && every(500, sound) > 1.6 * least, "  clearly slower at 3.6 m (times)",
                  every(W * 2, sound) / least, 1.35, 9.0);
            double last = 0.0;
            bool up = true, law = true;
            for (float d = 50.0f; d <= 3000.0f; d += 10.0f) {
                const double e = every(d, sound);
                if (e < last - 1e-9) up = false;
                if (e < radar::ping_cycle(d, 100, 2500, FAST, SLOW) / 48000.0 - 1e-3) law = false;
                last = e;
            }
            check(up && law && std::fabs(last - 1.5) < 1e-3, "  slower with every metre, 1.5 s at the range", last, 1.499, 1.501);
        }
        // a person's short sound: at its fastest where the law has it, 1.2 m, and no farther;
        // from there on out slower than the law, more so on the last metres
        auto law = [&](float d) { return radar::ping_cycle(d, 100, 2500, FAST, SLOW) / 48000.0; };
        check(std::fabs(every(115, 0.19) - 0.24) < 1e-3 && every(130, 0.19) > 0.25, "a person's (0.19 s): at its fastest within 1.2 m",
              every(130, 0.19), 0.25, 0.30);
        check(every(300, 0.19) > 1.15 * law(300) && every(300, 0.19) / every(120, 0.19) > 2.0, "  twice as slow at 3 m (times)",
              every(300, 0.19) / every(120, 0.19), 2.0, 3.0);
        double prev = 0.0;
        bool up = true;
        for (float d = 50.0f; d <= 3000.0f; d += 10.0f) { const double e = every(d, 0.19); if (e < prev - 1e-9) up = false; prev = e; }
        check(up && std::fabs(prev - 1.5) < 1e-3, "  slower with every metre, 1.5 s at the range", prev, 1.499, 1.501);
        check(std::fabs(radar::ping_cycle(500, 100, 2500, FAST, SLOW, (int)(0.24 * 48000)) / 48000.0 - law(500)) < 1e-6,
              "without a zone of its own (the walls' tone): the plain law", law(500), 0.5, 0.7);
        check(std::fabs(every(100, 2.0) - 2.05) < 1e-3 && std::fabs(every(2400, 2.0) - 2.05) < 1e-3,
              "one longer than the slowest pace: one after the other", every(2400, 2.0), 2.049, 2.051);
        check(radar::send_falloff(400, 550, 6.0206f) == 1.0f && std::fabs(radar::send_falloff(1100, 550, 6.0206f) - 0.5f) < 1e-4 &&
              radar::send_falloff(5000, 550, 0.0f) == 1.0f, "outdoor send: full within 5.5 m, half at 11 m, off at slope 0",
              radar::send_falloff(1100, 550, 6.0206f), 0.4999, 0.5001);
    }

    // 13) a space beside you (2026-12-04): how much of a sound gets in through the mouth --
    //     half right at it, the mouth's share of the sphere far off, less the farther
    {
        const float A = 200.0f * 400.0f;   // an alley's mouth: 2 m wide, walls 4 m high
        const double s0 = radar::space_send(0.0f, A);
        check(std::fabs(s0 - 0.5) < 1e-6, "space: half of a sound right at the mouth", s0, 0.5, 0.5);
        const double far = radar::space_send(3000.0f, A), want = A / (4.0 * 3.14159265 * 3000.0 * 3000.0);
        check(std::fabs(far / want - 1.0) < 0.02, "  30 m off: the mouth's share of the sphere", far / want, 0.98, 1.02);
        const double s1 = radar::space_send(100.0f, A), s3 = radar::space_send(300.0f, A), s6 = radar::space_send(600.0f, A);
        check(s1 > s3 && s3 > s6 && s1 > 0.2 && s1 < 0.35, "  1 m off ~28 %, then less", s1, 0.2, 0.35);
        check(radar::space_send(100.0f, 0.0f) == 0.0f && radar::space_send(-5.0f, A) == 0.5f,
              "  no mouth: nothing; a distance under 0 counts as 0", radar::space_send(100.0f, 0.0f), 0.0, 0.0);
    }

    // 14) the flutter between a space's walls (op1rev::Flutter): an impulse comes back each
    //     round trip, fb of it kept each time; the -60 dB time follows; it stays stable
    {
        static op1rev::Flutter fl;
        fl.clear();
        const int P = 480;   // 10 ms: walls ~1.7 m apart
        const float fb = 0.7f;
        std::vector<float> out(48000);
        for (int n = 0; n < 48000; ++n) out[n] = fl.tick(n == 0 ? 1.0f : 0.0f, (float)P, fb, 0.0f);
        double before = 0.0;
        for (int n = 0; n < P - 1; ++n) before += std::fabs(out[n]);
        check(before < 1e-6, "flutter: nothing before the first round trip", before, 0.0, 1e-6);
        check(std::fabs(out[P] - 1.0f) < 1e-3, "  the first echo after one round trip", out[P], 0.999, 1.001);
        check(std::fabs(out[2 * P] - fb) < 1e-3 && std::fabs(out[3 * P] - fb * fb) < 1e-3,
              "  each next one fb of the last", out[2 * P], fb - 0.001, fb + 0.001);
        // -60 dB after 3 x log(10) / -log(fb) round trips (~11.6 x 10 ms)
        const double t60 = 3.0 * std::log(10.0) / -std::log((double)fb) * P / 48000.0;
        int last = 0;
        for (int n = 0; n < 48000; ++n) if (std::fabs(out[n]) > 1e-3f) last = n;
        check(std::fabs(last / 48000.0 - t60) < 0.012, "  -60 dB when the round trips say", last / 48000.0, t60 - 0.012, t60 + 0.012);
        // stable at the most it keeps, with noise in and its lowpass, the period gliding
        fl.clear();
        double peak = 0.0;
        unsigned rnd = 12345u;
        for (int n = 0; n < 10 * 48000; ++n) {
            rnd = rnd * 1664525u + 1013904223u;
            const float in = n < 48000 ? ((float)(rnd >> 9) / 4194304.0f - 1.0f) * 0.5f : 0.0f;
            const float per = 400.0f + 200.0f * (float)std::sin(n * 0.00002);
            const double y = std::fabs(fl.tick(in, per, 0.95f, 0.3f));
            if (n > 48000 && y > peak) peak = y;
        }
        check(peak < 4.0, "  stable at fb 0.95 with its lowpass, the period gliding", peak, 0.0, 4.0);
        double tail = 0.0;
        for (int n = 0; n < 4800; ++n) tail += std::fabs(fl.tick(0.0f, 600.0f, 0.95f, 0.3f));
        check(tail < 1e-3, "  and it dies away", tail, 0.0, 1e-3);
    }

    // THE CUES (CueLevel.h, 2026-12-16): their loudness as BS.1770 reads it, the silence after
    // the sound cut off, the gain to a category's level
    {
        const int R = cue::RATE;
        const double PI2 = 2.0 * 3.14159265358979;
        auto sine = [&](double hz, double amp, int len) {
            std::vector<float> s(len);
            for (int n = 0; n < len; ++n) s[n] = (float)(amp * std::sin(PI2 * hz * n / R));
            return s;
        };
        const std::vector<float> s1k = sine(1000.0, 1.0, R);
        const double l1k = cue::max_momentary(s1k.data(), s1k.size());
        check(std::fabs(l1k + 3.01) < 0.05, "cue loudness: a full-scale 1 kHz sine reads -3.01 LUFS", l1k, -3.06, -2.96);
        const std::vector<float> h1k = sine(1000.0, 0.5, R);
        const double lh = cue::max_momentary(h1k.data(), h1k.size());
        check(std::fabs(lh - (l1k - 6.02)) < 0.05, "  half the amplitude: 6 dB less", lh, l1k - 6.07, l1k - 5.97);
        const std::vector<float> s10k = sine(10000.0, 1.0, R);
        const double l10k = cue::max_momentary(s10k.data(), s10k.size());
        check(l10k - l1k > 3.1 && l10k - l1k < 3.6, "  10 kHz: 3.3 dB louder (the shelf: +4 up high, +0.7 at 1 kHz)", l10k - l1k, 3.1, 3.6);
        const std::vector<float> s40 = sine(40.0, 1.0, R);
        const double l40 = cue::max_momentary(s40.data(), s40.size());
        check(l1k - l40 > 1.5, "  40 Hz: quieter (the ear's high-pass)", l1k - l40, 1.5, 99.0);
        // a 100 ms burst in silence: a quarter of the 400 ms window's energy, 6 dB under
        std::vector<float> burst = sine(1000.0, 1.0, R / 10);
        burst.resize(R, 0.0f);
        const double lb = cue::max_momentary(burst.data(), burst.size());
        check(std::fabs(lb - (l1k - 6.02)) < 0.15, "  a 100 ms burst: 6 dB under the steady tone", lb, l1k - 6.17, l1k - 5.87);
        // and as short at the very end: the window runs on into the silence after it
        const std::vector<float> shortcue = sine(1000.0, 1.0, R / 10);
        const double ls = cue::max_momentary(shortcue.data(), shortcue.size());
        check(std::fabs(ls - lb) < 0.05, "  a 100 ms cue with nothing after it reads the same", ls, lb - 0.05, lb + 0.05);
        const std::vector<float> quiet(R, 0.0f);
        check(cue::max_momentary(quiet.data(), quiet.size()) == -200.0, "  silence: -200", cue::max_momentary(quiet.data(), quiet.size()), -200.0, -200.0);

        // the silence after the sound: 0.5 s of tone, then a second of nothing
        std::vector<float> tail = sine(440.0, 0.8, R / 2);
        tail.resize(R / 2 + R, 0.0f);
        const size_t e = cue::sound_end(tail.data(), tail.size(), -60.0f, R / 50);
        check(e <= (size_t)(R / 2) && e > (size_t)(R / 2 - 120), "sound end: the tone's end, the silence after it gone", (double)e, R / 2 - 120, R / 2);
        // a fading tail stays down to 60 dB under the peak
        std::vector<float> fade(R);
        for (int n = 0; n < R; ++n) fade[n] = (float)(std::sin(PI2 * 440.0 * n / R) * std::pow(10.0, -80.0 * n / R / 20.0));
        const double te = (double)cue::sound_end(fade.data(), fade.size(), -60.0f, 0) / R;
        check(std::fabs(te - 0.75) < 0.01, "  a tail fading 80 dB a second: kept to -60 dB, 0.75 s", te, 0.74, 0.76);
        std::vector<float> click(R, 0.0f);
        click[10] = 0.9f;
        check(cue::sound_end(click.data(), click.size(), -60.0f, R / 50) == (size_t)(R / 50), "  a click: at least the shortest cue",
              (double)cue::sound_end(click.data(), click.size(), -60.0f, R / 50), R / 50, R / 50);
        check(cue::sound_end(quiet.data(), quiet.size(), -60.0f, R / 50) == quiet.size(), "  silence: left as it is",
              (double)cue::sound_end(quiet.data(), quiet.size(), -60.0f, R / 50), quiet.size(), quiet.size());
        std::vector<float> ones(100, 1.0f);
        cue::fade_out(ones.data(), ones.size(), 10);
        check(ones[99] == 0.0f && ones[89] == 1.0f && std::fabs(ones[94] - 0.5f) < 1e-6, "  the cut fades out", ones[94], 0.5, 0.5);

        // the gain to a level
        const float g = cue::level_gain(-20.6, 0.9f, -16.4, 2.0f);
        check(std::fabs(20.0 * std::log10(g) - 4.2) < 0.01, "level: -20.6 LUFS to -16.4 is +4.2 dB", 20.0 * std::log10(g), 4.19, 4.21);
        const float gc = cue::level_gain(-40.0, 0.9f, -16.4, 2.0f);
        check(std::fabs(gc * 0.9f - 2.0f) < 1e-5, "  a peak past 2 is held at 2", gc * 0.9f, 2.0, 2.0);
        check(cue::level_gain(-200.0, 0.0f, -16.4, 2.0f) == 1.0f, "  silence: unchanged", cue::level_gain(-200.0, 0.0f, -16.4, 2.0f), 1.0, 1.0);
        // and the leveled tone reads the target
        std::vector<float> lv = sine(1000.0, 0.05, R);
        float pk = 0.0f;
        for (float v : lv) pk = std::max(pk, std::fabs(v));
        const float gl = cue::level_gain(cue::max_momentary(lv.data(), lv.size()), pk, -16.4, 2.0f);
        for (float& v : lv) v *= gl;
        const double ll = cue::max_momentary(lv.data(), lv.size());
        check(std::fabs(ll + 16.4) < 0.01, "  a tone leveled to -16.4 reads -16.4", ll, -16.41, -16.39);
    }

    // A LOOP (CueLevel.h make_loop, 2026-12-22: the walls' sound runs on without an end)
    {
        const int R = cue::RATE;
        // noise with little above 800 Hz, as the walls' file: its end runs on into its beginning
        std::vector<float> x(5 * R);
        unsigned rnd = 1;
        float lp = 0.0f;
        for (float& v : x) {
            rnd = rnd * 1664525u + 1013904223u;
            lp += 0.1f * ((float)((int)(rnd >> 8) % 20001 - 10000) / 10000.0f - lp);
            v = lp;
        }
        std::vector<float> y(x);
        const size_t n = cue::make_loop(y.data(), y.size(), R);
        check(n == x.size() - R, "loop: the file less the blend", (double)n, x.size() - R, x.size() - R);
        check(std::fabs(y[0] - x[n]) < 1e-3, "  after its last sample comes what came there in the file", y[0] - x[n], -1e-3, 1e-3);
        auto level = [](const std::vector<float>& v, size_t from, size_t to) {
            double e = 0.0;
            for (size_t k = from; k < to; ++k) e += (double)v[k] * v[k];
            return 10.0 * std::log10(e / (double)(to - from));
        };
        const double dip = level(y, 0, R) - level(y, R, n);
        check(std::fabs(dip) < 0.5, "  noise: the blend as loud as the rest (dB)", dip, -0.5, 0.5);
        // a hum whose end happens to fit its beginning: no swell where the two add up
        std::vector<float> hum(3 * R);
        for (size_t k = 0; k < hum.size(); ++k) hum[k] = (float)std::sin(2.0 * 3.14159265358979 * 100.0 * (double)k / R);
        std::vector<float> h(hum);
        const size_t hn = cue::make_loop(h.data(), h.size(), R / 5);
        double off = 0.0;
        for (size_t k = 0; k < hn; ++k) off = std::max(off, (double)std::fabs(h[k] - hum[k]));
        check(off < 1e-3, "  a hum that fits: unchanged", off, 0.0, 1e-3);
        std::vector<float> sh(100, 0.5f);
        check(cue::make_loop(sh.data(), sh.size(), 80) == 50, "  a short file: half of it at most is blended",
              (double)cue::make_loop(sh.data(), sh.size(), 80), 50, 50);
    }

    std::printf(g_fail ? "%d FAILED\n" : "all passed\n", g_fail);
    return g_fail ? 1 : 0;
}
