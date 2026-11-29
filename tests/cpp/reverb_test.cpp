// reverb_test.cpp -- checks src/Reverb.h without the game (built and run by
// scripts/build-shim.cmd): the decay time it reaches for a few rooms, that it stays
// stable, and its level against the fixed reverb the radar had before 2026-11-29 (the
// calibration constant REV_CAL in SpatialAudio.cpp comes from here).
#include <cmath>
#include <cstdio>
#include <vector>
#include "../../src/Reverb.h"

static const float SR = 48000.0f;
static int g_fail = 0;
static void check(bool ok, const char* what, double got, double lo, double hi) {
    std::printf("%s %-46s %.3f (want %.3f..%.3f)\n", ok ? "ok  " : "FAIL", what, got, lo, hi);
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
void tick(float in, float& L, float& R) {
    float wL = 0, wR = 0;
    for (int c = 0; c < RV_COMB; ++c) wL += comb(in, cbL[c], combL[c], cpL[c], csL[c]);
    for (int c = 0; c < RV_COMB; ++c) wR += comb(in, cbR[c], combR[c], cpR[c], csR[c]);
    for (int a = 0; a < RV_AP; ++a) wL = ap(wL, abL[a], apL[a], apL_[a]);
    for (int a = 0; a < RV_AP; ++a) wR = ap(wR, abR[a], apR[a], apR_[a]);
    L = wL * WET; R = wR * WET;
}
}

// impulse response (L+R energy per sample) of n samples
template <class F> static std::vector<double> ir_energy(F tick, int n) {
    std::vector<double> e(n);
    for (int i = 0; i < n; ++i) {
        float l, r;
        tick(i == 0 ? 1.0f : 0.0f, l, r);
        e[i] = (double)l * l + (double)r * r;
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
    return 3.0 * (double)(t25 - t5) / SR;   // 20 dB of decay * 3 = 60 dB
}

static op1rev::FDN g_fdn;   // (static: 300 KB of delay lines)

int main() {
    // 1) the old reverb's level
    const int NIR = (int)(SR * 12);
    const double eOld = total(ir_energy([](float in, float& l, float& r) { oldrv::tick(in, l, r); }, NIR));
    std::printf("old reverb: energy %.6f, RT60 %.2f s\n", eOld,
        rt60(ir_energy([](float in, float& l, float& r) { oldrv::tick(in, l, r); }, NIR)));

    // 2) decay time without damping: rtHigh = rtLow, no output lowpass
    const float rts[] = { 0.5f, 1.0f, 3.3f };
    const float sizes[] = { 0.3f, 0.6f, 1.6f };
    for (float rt : rts) for (float sz : sizes) {
        op1rev::Params p; p.rtLow = rt; p.rtHigh = rt; p.size = sz; p.preDelayMs = 0; p.hiCut = 0;
        g_fdn.configure(p, SR);
        const double m = rt60(ir_energy([](float in, float& l, float& r) { g_fdn.tick(in, l, r); }, NIR));
        char what[96]; std::snprintf(what, sizeof what, "RT60 rt=%.1f size=%.1f", rt, sz);
        check(m > rt * 0.85 && m < rt * 1.15, what, m, rt * 0.85, rt * 1.15);
    }

    // 3) damping: the broadband decay lies between rtHigh and rtLow
    {
        op1rev::Params p; p.rtLow = 3.3f; p.rtHigh = 1.2f; p.size = 1.6f; p.preDelayMs = 10; p.hiCut = 8100;
        g_fdn.configure(p, SR);
        const double m = rt60(ir_energy([](float in, float& l, float& r) { g_fdn.tick(in, l, r); }, NIR));
        check(m > 1.2 && m < 3.3, "RT60 damped (3.3 low, 1.2 high)", m, 1.2, 3.3);
    }

    // 4) pre-delay: nothing comes out before it
    {
        op1rev::Params p; p.preDelayMs = 25; p.size = 0.3f;
        g_fdn.configure(p, SR);
        const auto e = ir_energy([](float in, float& l, float& r) { g_fdn.tick(in, l, r); }, (int)(SR * 0.1));
        int first = -1;
        for (size_t i = 0; i < e.size(); ++i) if (e[i] > 1e-12) { first = (int)i; break; }
        const double ms = first * 1000.0 / SR;
        check(ms >= 25.0 && ms < 40.0, "first output after the 25 ms pre-delay (ms)", ms, 25.0, 40.0);
    }

    // 5) stability: 60 s of noise into the longest, brightest room
    {
        op1rev::Params p; p.rtLow = 8.0f; p.rtHigh = 8.0f; p.size = 2.2f; p.hiCut = 0;
        g_fdn.configure(p, SR);
        unsigned s = 12345;
        double peak = 0; bool finite = true;
        for (int i = 0; i < (int)(SR * 60); ++i) {
            s = s * 1664525u + 1013904223u;
            const float in = ((float)(s >> 8) / 16777216.0f - 0.5f) * 0.5f;
            float l, r;
            g_fdn.tick(in, l, r);
            if (!std::isfinite(l) || !std::isfinite(r)) { finite = false; break; }
            peak = std::fmax(peak, std::fabs(l));
        }
        check(finite && peak < 50.0, "60 s noise, RT 8 s: bounded peak", peak, 0.0, 50.0);
    }

    // 6) clamping: absurd values stay usable
    {
        op1rev::Params p; p.rtLow = -1; p.rtHigh = 99; p.size = 100; p.preDelayMs = 1e6f; p.hiCut = 5;
        p.clamp();
        const bool ok = p.rtLow >= 0.1f && p.rtHigh <= p.rtLow && p.size <= 2.2f && p.preDelayMs <= 300.0f && p.hiCut >= 500.0f;
        check(ok, "clamped parameters", p.size, 0.2, 2.2);
    }

    // 7) the level against the old reverb: REV_CAL for the default room
    {
        op1rev::Params p;   // the defaults = the radar's "default" preset
        g_fdn.configure(p, SR);
        const auto e = ir_energy([](float in, float& l, float& r) { g_fdn.tick(in, l, r); }, NIR);
        const double eNew = total(e);
        const double cal = std::sqrt(eOld / eNew);
        std::printf("default room: energy %.6f, RT60 %.2f s -> REV_CAL %.4f\n", eNew, rt60(e), cal);
        // the presets main.lua uses, at wet 1: energy against the old reverb, in dB
        struct { const char* name; op1rev::Params p; } pre[] = {
            { "cave",  { 3.3f, 2.4f, 10, 1.6f, 8100 } },
            { "house", { 0.55f, 0.35f, 3, 0.3f, 8000 } },
            { "town",  { 1.1f, 0.65f, 18, 1.0f, 9000 } },
            { "field", { 0.5f, 0.3f, 25, 1.3f, 8000 } },
            { "ruins", { 1.0f, 0.55f, 12, 0.9f, 8000 } },
        };
        for (auto& q : pre) {
            g_fdn.configure(q.p, SR);
            const auto eq = ir_energy([](float in, float& l, float& r) { g_fdn.tick(in, l, r); }, NIR);
            std::printf("  %-6s RT60 %.2f s, level %+.1f dB against the old reverb (wet 1)\n", q.name, rt60(eq),
                10.0 * std::log10(total(eq) * cal * cal / eOld));
        }
    }

    // 8) an early echo (EchoTap): an impulse comes back after its delay, at its gain; the
    // delay glides; a big jump fades the echo out first and starts it anew from silence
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
        // a small change glides: the impulse lands between the old and the new delay
        block(true, 140.0f, 0.5f);
        peak = 0;
        for (int i = 1; i < BLK; ++i) if (std::fabs(out[i]) > std::fabs(out[peak])) peak = i;
        check(peak >= 100 && peak <= 104, "a glide moves it gently (peak sample)", peak, 100, 104);
        // a jump to 3000: this block fades out at the old delay, the next starts from silence
        block(false, 3000.0f, 0.5f);
        check(std::fabs(tap.gain) < 1e-6, "a jump: faded out first", tap.gain, 0.0, 0.0);
        check(std::fabs(tap.delay - 3000.0f) < 1e-3, "  then at the new delay", tap.delay, 3000.0, 3000.0);
        // fractional delays interpolate
        op1rev::EchoTap t2 = {};
        pos = 0;
        std::fill(line, line + LINE, 0.0f);
        tap = t2;
        block(false, 50.5f, 1.0f);
        block(true, 50.5f, 1.0f);
        check(std::fabs(out[50] - 0.5f) < 1e-4 && std::fabs(out[51] - 0.5f) < 1e-4, "half a sample: split in two", out[50], 0.4999, 0.5001);
    }

    std::printf(g_fail ? "%d FAILED\n" : "all passed\n", g_fail);
    return g_fail ? 1 : 0;
}
