#pragma once
// Reverb.h -- the radar's room (2026-11-29): an 8-line feedback delay network (FDN)
// whose decay, size, pre-delay and brightness follow the surroundings (SA_SetReverb,
// chosen in main.lua from the game's own level data). Header-only, so
// tests/cpp/reverb_test.cpp can measure it without the game.
//
// Signal path per sample: mono in -> pre-delay -> 4 series allpasses (input diffusion:
// a ping becomes a short cloud, not a train of separate echoes) -> 8 delay lines mixed
// by a normalized Hadamard matrix. Each line decays by its gain g (rtLow at low
// frequencies) through a one-pole lowpass that makes the highs die faster (rtHigh at
// Nyquist, Jot's method: matched at DC and Nyquist). Two orthogonal sign patterns over
// the line outputs give a decorrelated stereo pair; a one-pole lowpass at hiCut darkens
// it (the game's cave reverb cuts above 8.1 kHz).

#include <cmath>
#include <cstring>

namespace op1rev {

constexpr int   N        = 8;
constexpr int   LINE_MAX = 8192;    // per delay line: 170 ms at 48 kHz
constexpr int   PRE_MAX  = 16384;   // pre-delay: 341 ms
constexpr int   AP_N     = 4;
constexpr int   AP_MAX   = 2048;    // diffusion allpasses: up to 42 ms
constexpr float AP_G     = 0.6f;

// line lengths (ms) at size 1.0: spread over about one octave, no common ratios
constexpr float LINE_MS[N] = { 31.7f, 37.3f, 41.1f, 47.9f, 53.3f, 59.9f, 67.1f, 73.7f };
constexpr float AP_MS[AP_N] = { 4.77f, 3.59f, 12.73f, 9.30f };
// which sign each line takes the input with, and the two output patterns (orthogonal)
constexpr float IN_SIGN[N] = { 1, -1, 1, -1, 1, -1, 1, -1 };
constexpr float OUT_L[N]   = { 1, -1, 1, -1, 1, -1, 1, -1 };
constexpr float OUT_R[N]   = { 1, 1, -1, -1, 1, 1, -1, -1 };

struct Params {
    float rtLow      = 0.85f;   // s: decay at low frequencies
    float rtHigh     = 0.60f;   // s: decay near Nyquist (clamped to <= rtLow)
    float preDelayMs = 8.0f;    // ms before the first reflections
    float size       = 0.6f;    // scales the delay lines: room size
    float hiCut      = 9000.0f; // Hz: lowpass on the output (0 = none)

    bool same(const Params& o) const {
        return std::fabs(rtLow - o.rtLow) < 1e-3f && std::fabs(rtHigh - o.rtHigh) < 1e-3f &&
               std::fabs(preDelayMs - o.preDelayMs) < 1e-2f && std::fabs(size - o.size) < 1e-3f &&
               std::fabs(hiCut - o.hiCut) < 0.5f;
    }
    // keep every value in a range the buffers and the math can take
    void clamp() {
        auto cl = [](float v, float lo, float hi, float def) {
            if (!(v == v)) return def;   // NaN
            return v < lo ? lo : (v > hi ? hi : v);
        };
        rtLow      = cl(rtLow, 0.1f, 8.0f, 0.85f);
        rtHigh     = cl(rtHigh, 0.05f, rtLow, rtLow);
        preDelayMs = cl(preDelayMs, 0.0f, 300.0f, 8.0f);
        size       = cl(size, 0.2f, 2.2f, 0.6f);
        hiCut      = (hiCut <= 0.0f) ? 0.0f : cl(hiCut, 500.0f, 20000.0f, 9000.0f);
    }
};

// (No member initializers: a global FDN then lives in zeroed memory (.bss). With them,
// the compiler wrote all ~350 KB of delay lines into the DLL. configure() sets it all up.)
class FDN {
public:
    void configure(const Params& in, float sr) {
        Params p = in;
        p.clamp();
        pr_[0] = p.rtLow; pr_[1] = p.rtHigh; pr_[2] = p.preDelayMs; pr_[3] = p.size; pr_[4] = p.hiCut;
        for (int i = 0; i < N; ++i) {
            int L = (int)std::lround(LINE_MS[i] * p.size * sr / 1000.0f);
            if (L < 64) L = 64;
            if (L > LINE_MAX - 1) L = LINE_MAX - 1;
            L |= 1;   // odd lengths: fewer shared factors between the lines
            for (int j = 0; j < i; ++j) if (len_[j] == L) L += 2;
            len_[i] = L;
            // gain per pass for -60 dB after rtLow; the highs reach it after rtHigh
            const float gDC = std::pow(10.0f, -3.0f * (float)L / (sr * p.rtLow));
            const float gHF = std::pow(10.0f, -3.0f * (float)L / (sr * p.rtHigh));
            float r = gHF / gDC;
            if (r > 1.0f) r = 1.0f;
            g_[i] = gDC;
            b_[i] = (1.0f - r) / (1.0f + r);
        }
        const float apScale = p.size < 0.5f ? 0.5f : (p.size > 1.5f ? 1.5f : p.size);
        for (int a = 0; a < AP_N; ++a) {
            int L = (int)std::lround(AP_MS[a] * apScale * sr / 1000.0f);
            if (L < 8) L = 8;
            if (L > AP_MAX - 1) L = AP_MAX - 1;
            apLen_[a] = L;
        }
        preLen_ = (int)std::lround(p.preDelayMs * sr / 1000.0f);
        if (preLen_ < 1) preLen_ = 1;
        if (preLen_ > PRE_MAX - 1) preLen_ = PRE_MAX - 1;
        hcA_ = (p.hiCut > 0.0f) ? std::exp(-6.2831853f * p.hiCut / sr) : 0.0f;
        clear();
    }
    void clear() {
        std::memset(buf_, 0, sizeof(buf_));
        std::memset(pre_, 0, sizeof(pre_));
        std::memset(ap_, 0, sizeof(ap_));
        std::memset(lp_, 0, sizeof(lp_));
        std::memset(pos_, 0, sizeof(pos_));
        std::memset(apPos_, 0, sizeof(apPos_));
        prePos_ = 0;
        hcL_ = hcR_ = 0.0f;
    }
    // the room set up last (clamped)
    Params params() const {
        Params p;
        p.rtLow = pr_[0]; p.rtHigh = pr_[1]; p.preDelayMs = pr_[2]; p.size = pr_[3]; p.hiCut = pr_[4];
        return p;
    }

    // one mono sample in, one stereo sample out (written, not added)
    inline void tick(float in, float& outL, float& outR) {
        // pre-delay
        float x = pre_[prePos_];
        pre_[prePos_] = in;
        if (++prePos_ >= preLen_) prePos_ = 0;
        // input diffusion (Schroeder allpasses)
        for (int a = 0; a < AP_N; ++a) {
            float& cell = ap_[a][apPos_[a]];
            const float d = cell;
            const float y = d - AP_G * x;
            cell = x + AP_G * y;
            if (++apPos_[a] >= apLen_[a]) apPos_[a] = 0;
            x = y;
        }
        // the lines' outputs
        float o[N];
        for (int i = 0; i < N; ++i) o[i] = buf_[i][pos_[i]];
        float l = 0.0f, r = 0.0f;
        for (int i = 0; i < N; ++i) { l += OUT_L[i] * o[i]; r += OUT_R[i] * o[i]; }
        // decay: damping lowpass, then the line's gain
        float f[N];
        for (int i = 0; i < N; ++i) {
            lp_[i] = (1.0f - b_[i]) * o[i] + b_[i] * lp_[i];
            f[i] = g_[i] * lp_[i];
        }
        // normalized 8x8 Hadamard (fast Walsh-Hadamard transform): lossless mixing
        for (int h = 1; h < N; h <<= 1)
            for (int i = 0; i < N; i += h << 1)
                for (int j = i; j < i + h; ++j) {
                    const float a = f[j], b = f[j + h];
                    f[j] = a + b; f[j + h] = a - b;
                }
        constexpr float HN = 0.35355339f;   // 1/sqrt(8)
        for (int i = 0; i < N; ++i) {
            buf_[i][pos_[i]] = f[i] * HN + x * IN_SIGN[i];
            if (++pos_[i] >= len_[i]) pos_[i] = 0;
        }
        // stereo out, darkened above hiCut
        l *= HN; r *= HN;
        if (hcA_ > 0.0f) {
            hcL_ = (1.0f - hcA_) * l + hcA_ * hcL_;
            hcR_ = (1.0f - hcA_) * r + hcA_ * hcR_;
            l = hcL_; r = hcR_;
        }
        outL = l; outR = r;
    }

private:
    float pr_[5];
    float buf_[N][LINE_MAX];
    int   len_[N], pos_[N];
    float g_[N], b_[N], lp_[N];
    float pre_[PRE_MAX];
    int   preLen_, prePos_;
    float ap_[AP_N][AP_MAX];
    int   apLen_[AP_N], apPos_[AP_N];
    float hcA_, hcL_, hcR_;
};

// One early reflection (2026-11-29: the walls around you): reads a shared delay line at a
// delay that glides as you walk (a slight Doppler, like a real echo), with its gain ramped
// over the block and a one-pole lowpass (the wall's material, the air). A big jump -- a ray
// that slid past a corner onto a far wall -- fades the echo out at the old delay first; the
// next block starts it at the new one from silence.
struct EchoTap {
    float delay;   // samples
    float gain;
    float lp;      // lowpass state
    bool  warm;    // (zeroed globals: cold)

    // line: the delay line, mask = its size - 1 (a power of two); start: the index the
    // block's first input sample was written to; out: n samples
    void process(const float* line, int mask, int start, int n, float wantDelay, float wantGain,
                 float lpA, float* out) {
        if (!warm) { delay = wantDelay; gain = 0.0f; lp = 0.0f; warm = true; }
        const float jumpTh = std::fmax(0.25f * delay, 240.0f);   // (240 samples = 5 ms)
        const bool jump = std::fabs(wantDelay - delay) > jumpTh;
        const float d0 = delay, d1 = jump ? delay : wantDelay;
        const float g0 = gain, g1 = jump ? 0.0f : wantGain;
        for (int i = 0; i < n; ++i) {
            const float a = (float)(i + 1) / (float)n;
            const float d = d0 + (d1 - d0) * a;
            const float g = g0 + (g1 - g0) * a;
            const float pos = (float)(start + i) - d;
            const float fl = std::floor(pos);
            const int i0 = (int)fl;
            const float fr = pos - fl;
            const float s0 = line[i0 & mask], s1 = line[(i0 + 1) & mask];
            const float x = (s0 + (s1 - s0) * fr) * g;
            lp = (1.0f - lpA) * x + lpA * lp;
            out[i] = lp;
        }
        delay = jump ? wantDelay : d1;
        gain = g1;
    }
};

} // namespace op1rev
