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

// the direct sound's gain over distance: (ref / d)^(slopeDb / 6.02), 0 dB at ref (objects
// 150, walls 80), on to +4 dB closer in (2026-11-29, user: "things right beside me sound a
// few metres off" -- objects stopped at 0 dB from 1.5 m in, so right beside you was 1.5 m)
inline float law(float dist, bool wall, float slopeDb) {
    const float ref = wall ? 80.0f : 150.0f;
    const float cap = 1.6f;
    const float d = dist > 1.0f ? dist : 1.0f;
    const float g = std::pow(ref / d, slopeDb / 6.0206f);
    return g > cap ? cap : g;
}

inline float attenuation(float dist, bool wall, float range, float slopeDb) {
    return law(dist, wall, slopeDb) * edge_fade(dist, wall, range);
}

// the ping cycle in samples: `fast` at pNear and closer, `slow` at pFar and beyond, between
// them fast x (d / pNear)^k with k = ln(slow / fast) / ln(pFar / pNear): each doubling of
// the distance the same factor slower.
//
// `least`: no ping before the sound of the last one has ended (a cue is never cut off).
//
// `within` (0: the plain law): THE LAST METRES (2026-12-23, user: "the zone around objects in
// which they ping fastest is quite large; can it be smaller, so that the last metres tell
// clearly when you really stand close?" -- "and what about people?"). The law asks for a
// sound's fastest pace only right beside a thing: a chest's sound (0.73 s) couldn't keep up
// with it from 8.4 m on, a building's from 6, a passage's from 5, a shop's from 3.3 -- all
// that way in it pinged as fast as it can, and nothing told 8 m from 1. So the fastest pace
// begins where the law gives it, but at `within` at the farthest (a person's short sound:
// 1.2 m), and from there on out the pings slow `steep` times per doubling at first (steeper
// than the law: the last metres are where it counts), then less and less, to `slow` at pFar.
inline int ping_cycle(float dist, float pNear, float pFar, int fast, int slow, int least = 0,
                      float within = 0.0f, float steep = 1.8f) {
    const int most = fast > least ? fast : least;               // (the fastest pace it can)
    if (!(pFar > pNear * 1.01f) || slow <= fast) return most;
    float d = dist;
    if (!(d == d) || d < pNear) d = pNear;
    if (d > pFar) d = pFar;
    const float k = std::log((float)slow / (float)fast) / std::log(pFar / pNear);
    const int law = (int)((float)fast * std::pow(d / pNear, k) + 0.5f);
    if (!(within > 0.0f) || most >= slow) return law > most ? law : most;
    float from = pNear * std::pow((float)most / (float)fast, 1.0f / k);
    if (from > within) from = within;
    if (from < pNear) from = pNear;
    if (d <= from || !(pFar > from * 1.01f)) return most;
    const float all = std::log(pFar / from), up = std::log((float)slow / (float)most);
    const float u = std::log(d / from) / all;                   // 0 at `from` .. 1 at pFar
    float n = std::log(steep) * (all / 0.69314718f) / up;       // (its slope at u = 0)
    if (n < 1.0f) n = 1.0f;
    return (int)((float)most * std::exp(up * (1.0f - std::pow(1.0f - u, n))) + 0.5f);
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

// THE SAME FLOOR IS LEVEL (2026-11-29, user: a chest right beside you sounded a few metres
// off and dull). A chest's origin is on the floor, your ears ~1 m above: from 1 m away it
// came 40 degrees from below, from 10 m 5 -- and a generic HRTF makes "below" dark and far.
// A height difference up to `flat` (a floor's worth) counts as none; beyond it, only the
// rest: another floor, a cliff below, still comes from below.
inline float flatten_z(float dz, float flat) {
    const float a = std::fabs(dz);
    return a <= flat ? 0.0f : (dz > 0.0f ? a - flat : flat - a);
}

// A SOUND'S SHARE OF THE ECHOES (2026-11-29): the echoes are rendered as if every sound
// started at your ears (their delay 2 x the wall's distance), the same share of each sound.
// But a wall's echo of a sound comes the longer way: a sound 1 m off and a wall 1 m away,
// the echo travels ~3 m to the sound's 1 -- it is much weaker than the sound itself; a sound
// 20 m off, its echo off a wall beside you comes nearly as strong. A sound's share:
// d / (d + 2 x the walls' distance around you) -- near things dry and close, far ones
// embedded in the place.
inline float echo_share(float dist, float wallRef) {
    if (!(wallRef > 0.0f)) return 1.0f;
    const float d = dist > 1.0f ? dist : 1.0f;
    return d / (d + 2.0f * wallRef);
}

// A SPACE BESIDE YOU (2026-12-04, user: walking past an alley, a person in front of it rings
// into it, and the alley's reverb comes back out of it). The share of a sound's power that
// goes into a space through its mouth (area in units^2), the sound `dist` from the mouth's
// middle: half of it right at the mouth (the space is half of what is around it there), the
// mouth's share of the sphere far away, A / (4 pi d^2).
inline float space_send(float dist, float mouthArea) {
    if (!(mouthArea > 0.0f)) return 0.0f;
    const float a2 = mouthArea / 3.14159265f;   // the mouth's radius, squared
    const float d = (dist == dist && dist > 0.0f) ? dist : 0.0f;
    return 0.5f * a2 / (a2 + 2.0f * d * d);
}

// the output's soft ceiling: unchanged up to 0.8, then smoothly toward 1.0 (it was a hard
// clip at 1.0; near sounds may now be 4 dB louder)
inline float soft_limit(float x) {
    const float a = std::fabs(x);
    if (a <= 0.8f) return x;
    const float y = 0.8f + 0.2f * std::tanh((a - 0.8f) / 0.2f);
    return x < 0.0f ? -y : y;
}

} // namespace radar
