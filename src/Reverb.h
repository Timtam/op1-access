#pragma once
// Reverb.h -- the radar's room: a feedback delay network (FDN) and the early echoes.
// Header-only, so tests/cpp/reverb_test.cpp can measure it without the game.
//
// FDN v2 (2026-11-29, the user: a cathedral didn't sound like one; long tails need a
// smoother network). Per sample: mono in -> a pre-delay that glides when it changes -> 4
// series allpasses (input diffusion: a ping becomes a short cloud) -> 16 delay lines mixed
// by a normalized 16x16 Hadamard matrix. Each line's read point wanders a few samples on a
// slow sine of its own (modulation: long tails don't ring metallic). Decay in THREE BANDS:
// the line's mid gain, a low shelf below ~250 Hz and a high damping above ~4 kHz (first
// order each), so lows, mids and highs reach -60 dB after rtLow, rtMid and rtHigh -- a
// stone hall's lows ring longest, the air takes the highs. The decay can change while it
// sounds (setDecay, eased over a block); only a new size needs a fresh network. Four
// orthogonal sign patterns over the lines give four decorrelated outputs: the virtual
// speakers around the listener (front left, front right, back left, back right).

#include <cmath>
#include <cstring>

namespace op1rev {

constexpr int   N        = 16;
constexpr int   OUTS     = 4;
constexpr int   LINE_MAX = 8192;    // per delay line (a power of two): 170 ms at 48 kHz
constexpr int   PRE_MAX  = 16384;   // pre-delay (a power of two): 341 ms
constexpr int   AP_N     = 4;
constexpr int   AP_MAX   = 2048;    // diffusion allpasses: up to 42 ms
constexpr float AP_G     = 0.6f;
constexpr float F_LOW    = 250.0f;  // the low band's edge
constexpr float F_HIGH   = 4000.0f; // the high band's edge
constexpr float MOD_DEPTH = 6.0f;   // samples the read points wander (x size, at most 14)

// line lengths (ms) at size 1.0: 16 values over about 1.7 octaves, no common ratios
constexpr float LINE_MS[N] = { 23.3f, 26.9f, 29.1f, 31.7f, 34.3f, 37.3f, 41.1f, 44.3f,
                               47.9f, 51.1f, 53.3f, 57.7f, 61.9f, 67.1f, 70.3f, 74.9f };
constexpr float AP_MS[AP_N] = { 4.77f, 3.59f, 12.73f, 9.30f };
// the modulation rates (Hz): slow, all different
constexpr float MOD_HZ[N] = { 0.13f, 0.17f, 0.23f, 0.29f, 0.31f, 0.37f, 0.41f, 0.43f,
                              0.47f, 0.53f, 0.59f, 0.61f, 0.67f, 0.71f, 0.73f, 0.79f };

// a Walsh sign: row r of the 16x16 Hadamard matrix, column i
inline float walsh(int r, int i) {
    int v = r & i, c = 0;
    while (v) { c ^= 1; v &= v - 1; }
    return c ? -1.0f : 1.0f;
}
// the input takes row 3, the four outputs rows 1, 2, 4, 8 (orthogonal to each other)
constexpr int IN_ROW = 3;
constexpr int OUT_ROW[OUTS] = { 1, 2, 4, 8 };
struct Signs {
    float in[N], out[OUTS][N];
    Signs() {
        for (int i = 0; i < N; ++i) {
            in[i] = walsh(IN_ROW, i);
            for (int k = 0; k < OUTS; ++k) out[k][i] = walsh(OUT_ROW[k], i);
        }
    }
};
inline const Signs kSigns{};

struct Params {
    float rtLow      = 0.85f;   // s: decay below ~250 Hz
    float rtMid      = 0.75f;   // s: decay around 1 kHz
    float rtHigh     = 0.60f;   // s: decay above ~4 kHz
    float preDelayMs = 8.0f;    // ms before the network starts
    float size       = 0.6f;    // scales the delay lines: room size
    float hiCut      = 9000.0f; // Hz: lowpass on the outputs (0 = none)

    // the same network? (only the size needs a new one; the rest changes live)
    bool sameShape(const Params& o) const { return std::fabs(size - o.size) <= 0.03f * o.size; }
    bool same(const Params& o) const {
        return sameShape(o) && std::fabs(rtLow - o.rtLow) < 1e-3f && std::fabs(rtMid - o.rtMid) < 1e-3f &&
               std::fabs(rtHigh - o.rtHigh) < 1e-3f && std::fabs(preDelayMs - o.preDelayMs) < 1e-2f &&
               std::fabs(hiCut - o.hiCut) < 0.5f;
    }
    void clamp() {
        auto cl = [](float v, float lo, float hi, float def) {
            if (!(v == v)) return def;   // NaN
            return v < lo ? lo : (v > hi ? hi : v);
        };
        rtLow      = cl(rtLow, 0.1f, 9.0f, 0.85f);
        rtMid      = cl(rtMid, 0.1f, 9.0f, 0.75f);
        rtHigh     = cl(rtHigh, 0.05f, 9.0f, 0.6f);
        preDelayMs = cl(preDelayMs, 0.0f, 300.0f, 8.0f);
        size       = cl(size, 0.2f, 2.2f, 0.6f);
        hiCut      = (hiCut <= 0.0f) ? 0.0f : cl(hiCut, 500.0f, 20000.0f, 9000.0f);
    }
};

// (No member initializers: a global FDN then lives in zeroed memory (.bss) -- with them
// the compiler wrote all the delay lines into the DLL. configure() sets it all up.)
class FDN {
public:
    void configure(const Params& in, float sr) {
        Params p = in;
        p.clamp();
        sr_ = sr;
        for (int i = 0; i < N; ++i) {
            int L = (int)std::lround(LINE_MS[i] * p.size * sr / 1000.0f);
            if (L < 64) L = 64;
            if (L > LINE_MAX - 32) L = LINE_MAX - 32;
            L |= 1;   // odd lengths: fewer shared factors
            for (int j = 0; j < i; ++j) if (len_[j] == L) L += 2;
            len_[i] = L;
            const float w = 6.2831853f * MOD_HZ[i] / sr;   // the line's sine, as a rotation
            rc_[i] = std::cos(w); rs_[i] = std::sin(w);
            mc_[i] = std::cos(1.7f * (float)i); ms_[i] = std::sin(1.7f * (float)i);
        }
        depth_ = MOD_DEPTH * (p.size < 0.5f ? 0.5f : (p.size > 2.2f ? 2.2f : p.size));
        const float apScale = p.size < 0.5f ? 0.5f : (p.size > 1.5f ? 1.5f : p.size);
        for (int a = 0; a < AP_N; ++a) {
            int L = (int)std::lround(AP_MS[a] * apScale * sr / 1000.0f);
            if (L < 8) L = 8;
            if (L > AP_MAX - 1) L = AP_MAX - 1;
            apLen_[a] = L;
        }
        aL_ = std::exp(-6.2831853f * F_LOW / sr);
        aH_ = std::exp(-6.2831853f * F_HIGH / sr);
        size_ = p.size;
        clear();
        setDecay(p, true);
        preD_ = preT_;
    }
    void clear() {
        std::memset(buf_, 0, sizeof(buf_));
        std::memset(pre_, 0, sizeof(pre_));
        std::memset(ap_, 0, sizeof(ap_));
        std::memset(lpL_, 0, sizeof(lpL_));
        std::memset(lpH_, 0, sizeof(lpH_));
        std::memset(apPos_, 0, sizeof(apPos_));
        std::memset(hc_, 0, sizeof(hc_));
        pos_ = 0; prePos_ = 0;
    }
    // the decay, pre-delay and brightness, while it sounds (now: at once, for configure)
    void setDecay(const Params& in, bool now = false) {
        Params p = in;
        p.clamp();
        for (int i = 0; i < N; ++i) {
            const float L = (float)len_[i];
            const float gL = std::pow(10.0f, -3.0f * L / (sr_ * p.rtLow));
            const float gM = std::pow(10.0f, -3.0f * L / (sr_ * p.rtMid));
            const float gH = std::pow(10.0f, -3.0f * L / (sr_ * p.rtHigh));
            float kL = gL / gM, kH = gH / gM;
            // (never above unity overall: lows and highs both longer than the mids can't add up)
            const float peak = gM * (kL > 1.0f ? kL : 1.0f) * (kH > 1.0f ? kH : 1.0f);
            if (peak > 0.9995f) { const float s = 0.9995f / peak; kL *= s; kH *= s; }
            gMT_[i] = gM; kLT_[i] = kL; kHT_[i] = kH;
            if (now) { gM_[i] = gM; kL_[i] = kL; kH_[i] = kH; }
        }
        preT_ = p.preDelayMs * sr_ / 1000.0f;
        if (preT_ < 1.0f) preT_ = 1.0f;
        if (preT_ > (float)(PRE_MAX - 2)) preT_ = (float)(PRE_MAX - 2);
        hcA_ = (p.hiCut > 0.0f) ? std::exp(-6.2831853f * p.hiCut / sr_) : 0.0f;
        pr_[0] = p.rtLow; pr_[1] = p.rtMid; pr_[2] = p.rtHigh; pr_[3] = p.preDelayMs; pr_[4] = p.hiCut;
    }
    // the room as set up (clamped)
    Params params() const {
        Params p;
        p.rtLow = pr_[0]; p.rtMid = pr_[1]; p.rtHigh = pr_[2]; p.preDelayMs = pr_[3]; p.hiCut = pr_[4];
        p.size = size_;
        return p;
    }
    // before a block of n samples: the decay eases to its target over it; the modulation's
    // sines are kept on the unit circle
    void beginBlock(int n) {
        const float inv = 1.0f / (float)n;
        for (int i = 0; i < N; ++i) {
            dgM_[i] = (gMT_[i] - gM_[i]) * inv;
            dkL_[i] = (kLT_[i] - kL_[i]) * inv;
            dkH_[i] = (kHT_[i] - kH_[i]) * inv;
            const float m = 1.0f / std::sqrt(mc_[i] * mc_[i] + ms_[i] * ms_[i]);
            mc_[i] *= m; ms_[i] *= m;
        }
        blockLeft_ = n;
    }

    // one mono sample in, four out (written, not added)
    inline void tick(float in, float out[OUTS]) {
        if (blockLeft_ > 0) {
            --blockLeft_;
            for (int i = 0; i < N; ++i) { gM_[i] += dgM_[i]; kL_[i] += dkL_[i]; kH_[i] += dkH_[i]; }
        }
        // pre-delay, its read point gliding toward a new length (2 % pitch at most)
        pre_[prePos_] = in;
        if (preD_ != preT_) {
            const float st = 0.02f, dlt = preT_ - preD_;
            preD_ += (dlt > st) ? st : ((dlt < -st) ? -st : dlt);
        }
        float x;
        {
            const float rp = (float)prePos_ - preD_;
            const float fl = std::floor(rp);
            const int i0 = (int)fl;
            const float fr = rp - fl;
            const float s0 = pre_[i0 & (PRE_MAX - 1)], s1 = pre_[(i0 + 1) & (PRE_MAX - 1)];
            x = s0 + (s1 - s0) * fr;
        }
        prePos_ = (prePos_ + 1) & (PRE_MAX - 1);
        // input diffusion (Schroeder allpasses)
        for (int a = 0; a < AP_N; ++a) {
            float& cell = ap_[a][apPos_[a]];
            const float d = cell;
            const float y = d - AP_G * x;
            cell = x + AP_G * y;
            if (++apPos_[a] >= apLen_[a]) apPos_[a] = 0;
            x = y;
        }
        // the lines, read at their wandering points
        float o[N];
        for (int i = 0; i < N; ++i) {
            const float c = mc_[i], s = ms_[i];
            mc_[i] = c * rc_[i] - s * rs_[i];
            ms_[i] = s * rc_[i] + c * rs_[i];
            const float rp = (float)pos_ - ((float)len_[i] + depth_ * ms_[i]);
            const float fl = std::floor(rp);
            const int i0 = (int)fl;
            const float fr = rp - fl;
            const float* b = buf_[i];
            const float s0 = b[i0 & (LINE_MAX - 1)], s1 = b[(i0 + 1) & (LINE_MAX - 1)];
            o[i] = s0 + (s1 - s0) * fr;
        }
        for (int k = 0; k < OUTS; ++k) {
            float v = 0.0f;
            for (int i = 0; i < N; ++i) v += kSigns.out[k][i] * o[i];
            out[k] = v * 0.25f;   // 1/sqrt(16)
        }
        // decay in three bands: low shelf, high damping, the mid gain
        float f[N];
        for (int i = 0; i < N; ++i) {
            lpL_[i] += (1.0f - aL_) * (o[i] - lpL_[i]);
            const float s = o[i] + (kL_[i] - 1.0f) * lpL_[i];
            lpH_[i] += (1.0f - aH_) * (s - lpH_[i]);
            const float t = kH_[i] * s + (1.0f - kH_[i]) * lpH_[i];
            f[i] = gM_[i] * t;
        }
        // normalized 16x16 Hadamard (fast Walsh-Hadamard transform): lossless mixing
        for (int h = 1; h < N; h <<= 1)
            for (int i = 0; i < N; i += h << 1)
                for (int j = i; j < i + h; ++j) {
                    const float a = f[j], b = f[j + h];
                    f[j] = a + b; f[j + h] = a - b;
                }
        for (int i = 0; i < N; ++i) buf_[i][pos_] = f[i] * 0.25f + x * kSigns.in[i];
        pos_ = (pos_ + 1) & (LINE_MAX - 1);
        if (hcA_ > 0.0f) {
            for (int k = 0; k < OUTS; ++k) { hc_[k] = (1.0f - hcA_) * out[k] + hcA_ * hc_[k]; out[k] = hc_[k]; }
        }
    }

private:
    float sr_;
    float pr_[5];
    float size_;
    float buf_[N][LINE_MAX];
    int   len_[N];
    int   pos_;
    float rc_[N], rs_[N], mc_[N], ms_[N], depth_;
    float gM_[N], kL_[N], kH_[N], gMT_[N], kLT_[N], kHT_[N], dgM_[N], dkL_[N], dkH_[N];
    int   blockLeft_;
    float lpL_[N], lpH_[N], aL_, aH_;
    float pre_[PRE_MAX];
    int   prePos_;
    float preD_, preT_;
    float ap_[AP_N][AP_MAX];
    int   apLen_[AP_N], apPos_[AP_N];
    float hcA_, hc_[OUTS];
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

// A FLUTTER (2026-12-04, the spaces beside you): a sound running to and fro between two
// parallel walls -- a narrow alley's ring. A feedback comb: each round trip `period`
// samples later, `fb` of it kept (the walls' reflection, their scatter, what escapes over
// them), lowpassed in the loop (the walls' material, the air). Out: the echoes only (the
// first one round trip after the input). The period glides when it changes (a sound
// walking past an alley); a big jump starts it afresh. (No member initializers: a global
// one lives in zeroed memory, as the FDN.)
constexpr int FL_MAX = 8192;   // 170 ms: walls up to ~29 m apart
struct Flutter {
    float buf[FL_MAX];
    int   pos;
    float per;   // the period now (samples), gliding
    float lp;
    bool  warm;

    void clear() { std::memset(buf, 0, sizeof(buf)); pos = 0; lp = 0.0f; warm = false; }
    inline float tick(float in, float wantPer, float fb, float lpA) {
        if (!(wantPer == wantPer) || wantPer < 2.0f) wantPer = 2.0f;
        if (wantPer > (float)(FL_MAX - 4)) wantPer = (float)(FL_MAX - 4);
        if (!warm || std::fabs(wantPer - per) > 0.5f * per) { per = wantPer; warm = true; }
        else per += (wantPer - per) * 0.0005f;   // (~40 ms)
        const float rp = (float)pos - per;
        const float fl = std::floor(rp);
        const int i0 = (int)fl;
        const float fr = rp - fl;
        const float s0 = buf[i0 & (FL_MAX - 1)], s1 = buf[(i0 + 1) & (FL_MAX - 1)];
        const float y = s0 + (s1 - s0) * fr;
        lp = (1.0f - lpA) * y + lpA * lp;
        float g = fb;
        if (!(g == g) || g < 0.0f) g = 0.0f; else if (g > 0.95f) g = 0.95f;
        buf[pos] = in + g * lp;
        pos = (pos + 1) & (FL_MAX - 1);
        return lp;
    }
};

// THE NETWORK'S ENERGY (2026-11-29, for the critical distance main.lua works out): the
// energy of the four outputs for a unit impulse into tick() -- no REV_CAL, no wet --
// measured by tests/cpp/reverb_test.cpp (which checks this table against the network)
// over the mid decay (lows 1.1x, highs 0.7x, a 12 kHz lowpass, no pre-delay) and the size.
// It grows slower than the decay (the highs and the lowpass take their share). Between the
// points log-log interpolated, outside them held at the edge.
constexpr float E_RT[6]     = { 0.3f, 0.6f, 1.0f, 2.0f, 4.0f, 8.0f };
constexpr float E_SIZE[4]   = { 0.2f, 0.4f, 0.8f, 1.6f };
constexpr float E_TAB[4][6] = {
    { 4.155f, 6.318f, 8.736f, 13.586f, 20.988f, 32.080f },   // size 0.2
    { 2.965f, 4.207f, 5.691f,  8.809f, 13.744f, 21.331f },   // size 0.4
    { 2.156f, 2.744f, 3.534f,  5.309f,  8.266f, 12.966f },   // size 0.8
    { 1.924f, 2.151f, 2.537f,  3.534f,  5.338f,  8.335f },   // size 1.6
};
inline float energy(float rtMid, float size) {
    auto locate = [](const float* xs, int n, float x, int& i, float& t) {
        if (!(x == x) || x <= xs[0]) { i = 0; t = 0.0f; return; }
        if (x >= xs[n - 1]) { i = n - 2; t = 1.0f; return; }
        i = 0;
        while (i < n - 2 && x > xs[i + 1]) ++i;
        t = (std::log(x) - std::log(xs[i])) / (std::log(xs[i + 1]) - std::log(xs[i]));
    };
    int ir, is; float tr, ts;
    locate(E_RT, 6, rtMid, ir, tr);
    locate(E_SIZE, 4, size, is, ts);
    auto at = [&](int s, int r) { return std::log(E_TAB[s][r]); };
    const float a = at(is, ir) + (at(is, ir + 1) - at(is, ir)) * tr;
    const float b = at(is + 1, ir) + (at(is + 1, ir + 1) - at(is + 1, ir)) * tr;
    return std::exp(a + (b - a) * ts);
}

} // namespace op1rev
