// RadarLaw.h -- how the radar's sounds change with their distance (2026-11-29, user: "use
// the range of loudness better, far objects quieter, a wider radius -- and let near objects
// come closer faster, far ones slower, for a better sense of the real distance").
//
// Both cues go by the distance's RATIO, as the ear judges distance: every doubling of the
// distance is the same step. The loudness falls slopeDb per doubling (6 dB is a point
// source in air; the radar's objects take 9: 36 dB from 1.5 to 25 m instead of 20 dB from
// 1.5 to 15 m), the pings slow by the same factor per doubling (the interval a power of the
// distance; with 0.22..1.5 s over 1..25 m: x1.5 per doubling). So a step toward something
// near changes it much, a step toward something far away little -- before, the ping rate
// changed by the same amount for every metre, near or far.
// Pure functions, checked by tests/cpp/reverb_test.cpp.
#pragma once
#include <cmath>

namespace radar {

// the edge of the range: full until fadeFrom, then linear to silence at the range (objects
// the last 25 %, walls the last 40 %)
inline float edge_fade(float dist, bool wall, float range) {
    if (dist >= range) return 0.0f;
    const float fadeFrom = (wall ? 0.6f : 0.75f) * range;
    return dist > fadeFrom ? 1.0f - (dist - fadeFrom) / (range - fadeFrom) : 1.0f;
}

// the direct sound's gain over distance: (ref / d)^(slopeDb / 6.02) -- full volume closer
// than ref (objects 150, walls 80), a wall you are pressed against up to +4 dB
inline float law(float dist, bool wall, float slopeDb) {
    const float ref = wall ? 80.0f : 150.0f;
    const float cap = wall ? 1.6f : 1.0f;
    const float d = dist > 1.0f ? dist : 1.0f;
    const float g = std::pow(ref / d, slopeDb / 6.0206f);
    return g > cap ? cap : g;
}

inline float attenuation(float dist, bool wall, float range, float slopeDb) {
    return law(dist, wall, slopeDb) * edge_fade(dist, wall, range);
}

// the ping cycle in samples: `fast` at pNear and closer, `slow` at pFar and beyond, between
// them fast x (d / pNear)^k with k = ln(slow / fast) / ln(pFar / pNear): each doubling of
// the distance the same factor slower
inline int ping_cycle(float dist, float pNear, float pFar, int fast, int slow) {
    if (!(pFar > pNear * 1.01f) || slow <= fast) return fast;
    float d = dist;
    if (!(d == d) || d < pNear) d = pNear;
    if (d > pFar) d = pFar;
    const float k = std::log((float)slow / (float)fast) / std::log(pFar / pNear);
    return (int)((float)fast * std::pow(d / pNear, k) + 0.5f);
}

// a sound's share of the reverb beyond `ref` (units), slopeDb per doubling less (0: none).
// (2026-11-29, user: the town sounded heavy and closed. In a room the reverberant field is
// the same everywhere, wherever the sound is; under the sky it is local: something two
// streets away hardly sets your street ringing -- with 28 things on the radar their tails
// added up to a wash. Outdoors main.lua sets it from the critical distance.)
inline float send_falloff(float dist, float ref, float slopeDb) {
    if (!(ref > 0.0f) || !(slopeDb > 0.0f) || !(dist > ref)) return 1.0f;
    return std::pow(ref / dist, slopeDb / 6.0206f);
}

} // namespace radar
