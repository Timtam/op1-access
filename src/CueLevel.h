// CueLevel.h -- how a radar cue file is made ready when it loads (2026-12-16, user: "can it
// be that the passages' sounds aren't heard as far as the chests'?").
//
// The radar's law is the same for every object; the files made the difference, twice:
// - THE SILENCE AFTER THE SOUND. The cue files carry up to a second of silence after their
//   sound (exit.flac: 0.53 s of sound in 1.53 s, npc.flac 0.19 in 1.21). The radar never
//   starts a cue again before it has played to its end, so that silence held passages,
//   buildings and shops at one ping in ~1.6 s whatever their distance (the slowest the law
//   asks for is 1.5 s): "faster when nearer" never reached them. It is cut off (sound_end).
// - THE LEVEL. Each cue was scaled to the same PEAK. A short hit (exit.flac) with the same
//   peak as a longer sound (chest.flac) is much quieter to the ear: the passage sounded
//   4.7 dB under the chest, which at 9 dB per doubling of the distance is heard ~30 % less
//   far. The objects' cues are scaled by their LOUDNESS now: the loudest 400 ms, K-weighted
//   (ITU-R BS.1770, EBU R128's momentary loudness), to the level main.lua gives each category.
// - A LOOP (2026-12-22, user: the walls' sound "is to run on in a loop, the walls told apart
//   by the pitch alone, louder and quieter by how far they are"): a file that plays without
//   end needs its end to run into its beginning (make_loop).
// Pure functions, checked by tests/cpp/reverb_test.cpp.
#pragma once
#include <cmath>
#include <cstddef>
#include <vector>

namespace cue {

constexpr int RATE = 48000;   // the K-weighting's coefficients are for this rate (the shim's)

// The sound's end: one past the last sample louder than floorDb under the cue's peak, at
// least minLen (and at most n). A silent cue keeps its length.
inline size_t sound_end(const float* x, size_t n, float floorDb, size_t minLen) {
    float peak = 0.0f;
    for (size_t k = 0; k < n; ++k) { const float a = std::fabs(x[k]); if (a > peak) peak = a; }
    if (!(peak > 0.0f)) return n;
    const float thr = peak * std::pow(10.0f, floorDb / 20.0f);
    size_t end = 0;
    for (size_t k = n; k > 0; --k) {
        if (std::fabs(x[k - 1]) > thr) { end = k; break; }
    }
    if (end < minLen) end = minLen;
    return end < n ? end : n;
}

// The last `len` samples of x[0..n) fade out linearly (the cut sits in the quiet tail, but a
// step there would still click).
inline void fade_out(float* x, size_t n, size_t len) {
    if (len > n) len = n;
    for (size_t k = 0; k < len; ++k) x[n - 1 - k] *= (float)k / (float)len;
}

// AN ENDLESS LOOP out of x[0..n): the last xf samples are blended over the first xf, so the
// end runs on into the beginning -- no step, no gap, and no dip or swell in the blend: the
// two gains (cos, sin) keep the power of two unlike stretches (noise), and where the end and
// the beginning are alike (a hum that happens to fit) their sum is held down by how alike
// they are. Returns the loop's length, n - xf (xf at most half of n); the rest of x is spare.
inline size_t make_loop(float* x, size_t n, size_t xf) {
    if (xf > n / 2) xf = n / 2;
    if (xf < 2) return n;
    const float* tail = x + (n - xf);
    double ab = 0.0, aa = 0.0, bb = 0.0;
    for (size_t k = 0; k < xf; ++k) {
        ab += (double)tail[k] * x[k]; aa += (double)tail[k] * tail[k]; bb += (double)x[k] * x[k];
    }
    double alike = (aa > 0.0 && bb > 0.0) ? ab / std::sqrt(aa * bb) : 0.0;
    if (alike < -0.5) alike = -0.5;   // (opposites cancel whatever the gains: no use blowing them up)
    for (size_t k = 0; k < xf; ++k) {
        const double w = ((double)k + 0.5) / (double)xf * 1.5707963267948966;
        const double gt = std::cos(w), gh = std::sin(w);
        x[k] = (float)((gt * tail[k] + gh * x[k]) / std::sqrt(1.0 + 2.0 * alike * gt * gh));
    }
    return n - xf;
}

// One biquad, direct form I, in double.
struct Biquad {
    double b0, b1, b2, a1, a2;
    double x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0;
    double tick(double x) {
        const double y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
        x2 = x1; x1 = x; y2 = y1; y1 = y;
        return y;
    }
};

// The loudest 400 ms of a mono cue at RATE, in LUFS: -0.691 + 10 log10 of the mean square of
// the K-weighted signal over 400 ms (BS.1770's momentary loudness; the K-weighting: a shelf
// +4 dB above ~1.5 kHz, the head's effect, and a high-pass under ~100 Hz, where the ear hears
// less -- the standard's coefficients at 48 kHz). The window slides sample by sample and on
// into the silence after the sound, so a cue shorter than 400 ms reads quieter, as the ear
// sums a short sound's energy over about that long. Silence: -200.
inline double max_momentary(const float* x, size_t n) {
    Biquad shelf{ 1.53512485958697, -2.69169618940638, 1.19839281085285, -1.69065929318241, 0.73248077421585 };
    Biquad highpass{ 1.0, -2.0, 1.0, -1.99004745483398, 0.99007225036621 };
    const size_t w = (size_t)(0.4 * RATE);
    std::vector<double> sq(n + w);   // the cue, then a window of silence
    for (size_t k = 0; k < sq.size(); ++k) {
        const double v = highpass.tick(shelf.tick(k < n ? (double)x[k] : 0.0));
        sq[k] = v * v;
    }
    double sum = 0.0, best = 0.0;
    for (size_t k = 0; k < sq.size(); ++k) {
        sum += sq[k];
        if (k >= w) sum -= sq[k - w];
        if (k + 1 >= w && sum > best) best = sum;
    }
    const double ms = best / (double)w;
    return ms > 1e-20 ? -0.691 + 10.0 * std::log10(ms) : -200.0;
}

// The gain that brings a cue measured at `lufs` to `target` -- but never so far that its
// peak passes maxPeak (a file of sharp clicks and little else must not overload the output;
// the mod's own cues stay under 2: the building's 1.9 the most). A silent cue: 1.
inline float level_gain(double lufs, float peak, double target, float maxPeak) {
    if (!(lufs > -150.0) || !(target == target)) return 1.0f;
    double g = std::pow(10.0, (target - lufs) / 20.0);
    if (peak > 0.0f && g * peak > maxPeak) g = maxPeak / peak;
    return (float)g;
}

} // namespace cue
