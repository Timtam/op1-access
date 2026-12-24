// SpatialAudio.cpp -- HRTF-positioned audio cues for OP1Access.
//
// Steam Audio (phonon) does the binaural DSP; miniaudio owns the output device.
// Each beacon is a mono cue source; in the audio thread we generate its samples,
// run Steam Audio's binaural effect for its current listener-relative direction,
// and mix all sources to stereo. A fixed-block renderer bridges miniaudio's
// variable callback size to Steam Audio's fixed 1024-sample frame.
//
// Cues are PERIODIC PINGS (a short enveloped tone repeating every CYCLE_LEN), with
// a per-category frequency, so many simultaneous beacons stay legible instead of
// blurring into a drone. Pings are staggered by source slot (a phase offset on a
// global sample clock) so they don't all fire at once. The test tone is a
// continuous tone (ping=false) for clean HRTF debugging.
// THE WALLS ARE NO PINGS but ENDLESS LOOPS (2026-12-22, user: the wall's sound "is to run on
// in a loop, the walls told apart by the pitch alone, louder and quieter by how far they
// are"): a cue loaded as a loop (SA_LoadCue) plays on without a gap for as long as its source
// is on. Only its loudness tells the distance -- so it is dry: no reverb, no echoes, nothing
// for the spaces beside you. A steady sound would fill them for good, the walls' four pitches
// blurred into one wash all around at the same level near or far.
//
// Threading: the game thread calls SA_SetListener / SA_SetSource (writes a few
// fields + an active flag under a short mutex). The audio thread reads a snapshot
// each block. Each source's oscillator phase + binaural effect are audio-thread
// only. Effects/HRTF/context are created on the game thread in SA_Init and unused
// after SA_Shutdown stops the device.
//
// Coordinate mapping (screen-fixed, since the overworld camera doesn't rotate):
//   game world X = the UP/DOWN screen axis (UP = +X)    -> Steam Audio front (-Z)
//   game world Y = the LEFT/RIGHT screen axis (RIGHT=+Y) -> Steam Audio right (+X)
//   game world Z = vertical                              -> Steam Audio up   (+Y)

#define MINIAUDIO_IMPLEMENTATION
#include "miniaudio.h"
#include <windows.h>   // GetForegroundWindow (miniaudio already pulls it in on Windows)
#include <xmmintrin.h> // _mm_getcsr / _mm_setcsr: denormals flushed on the audio thread

extern "C" {
#include "phonon.h"
}

#include <mutex>
#include <cmath>
#include <cstring>
#include <cstdio>
#include <vector>

#include "SpatialAudio.h"
#include "Reverb.h"
#include "RadarLaw.h"
#include "CueLevel.h"

namespace {

constexpr int    SR  = 48000;   // sample rate
constexpr int    FS  = 1024;    // Steam Audio frame size (samples/channel)
constexpr int    MAX_SOURCES = 32;
constexpr double TWO_PI = 6.283185307179586;

constexpr int    ATTACK    = (int)(0.012 * SR);  // ping attack ramp
constexpr int    PING_FAST = (int)(0.22 * SR);   // cycle length when near (fast pings)
constexpr int    PING_SLOW = (int)(1.50 * SR);   // cycle length when far (slow pings)
constexpr int    CUE_MAX   = (int)(0.13 * SR);   // max ping (cue) duration
constexpr float  PING_NEAR = 100.0f;             // distance (units) at/below which an object pings fastest
                                                 // (slowest at the edge of its range, g_objRange)
constexpr float  PING_WITHIN = 180.0f;           // the same, at the most, for a sound too long for that pace
                                                 // (RadarLaw.h): before a chest you stand 160 from its middle
constexpr int    PING_STAGGER = 4000;            // per-slot phase offset so pings don't all align
constexpr int    LOOP_STAGGER = (int)(0.37 * SR); // the same for the loops: where each slot's begins
constexpr int    PING_MINGAP  = (int)(0.05 * SR); // min silence after a loaded cue before it repeats

IPLContext       g_ctx   = nullptr;
IPLHRTF          g_hrtf  = nullptr;
IPLAudioSettings g_audio = { SR, FS };

IPLAudioBuffer   g_inBuf  = {};   // 1 channel x FS (mono source input)
IPLAudioBuffer   g_outBuf = {};   // 2 channels x FS (binaural output)

ma_device        g_device = {};
bool             g_deviceOk = false;
bool             g_running  = false;

char             g_status[256] = "uninitialized";

struct Source {
    bool   active       = false;
    bool   listenerSpace = false;  // true: (x,y,z) is already a listener-space dir (test tone)
    bool   ping         = true;    // true: periodic ping; false: continuous tone (test)
    int    cueType      = 0;       // category -> ping frequency (see cue_freq)
    float  x = 0, y = 0, z = 0;    // world position (or listener-space dir if listenerSpace)
    float  gain = 0.7f;
    double phase = 0.0;            // oscillator phase (audio-thread only)
    float  env = 0.0f;            // smoothed on/off gain (declick fade; audio-thread only)
    float  lpL = 0.0f, lpR = 0.0f; // rear-darkening LPF state (audio-thread only)
    // smoothing and the ping clock (audio-thread only; see render_block)
    long long cyclePos = -1;       // position in its ping cycle (-1: not started)
    int    pingLen = 0;            // the ping playing now: its length and cue, latched at its start
    int    pingCue = -1;
    int    loopPos = -1;           // position in its loop (a cue without an end; -1: not started)
    bool   pingNow = false;        // SA_PingNow: its next ping at once (g_mtx; the audio thread takes it)
    float  pingFar = 0.0f, pingSlow = 0.0f;         // SA_SetPings: slowest (s) from there on; 0: the radar's
    float  rateDist = 0.0f;        // the distance the ping rate follows, smoothed
    float  dryS = 0.0f, sendS = 0.0f;               // smoothed gains
    float  dryPrev = 0.0f, sendPrev = 0.0f, dkPrev = 0.0f;   // the last block's, ramped from
    float  dirX = 0.0f, dirY = 0.0f, dirZ = -1.0f;  // smoothed direction
    bool   warm = false;           // the smoothers hold values (cleared once fully silent)
    // A WALL BETWEEN (SA_SetOcclusion, 2026-11-29): the direct sound's gain and a lowpass
    // cutoff, wanted (g_mtx) and smoothed (audio thread), and the lowpass's state.
    float  occG = 1.0f, occFc = 21000.0f;
    float  occGS = 1.0f, occLf = 14.36f;   // (log2 of the cutoff: smoothed in octaves)
    float  bqZ1 = 0.0f, bqZ2 = 0.0f;
    IPLBinauralEffect effect = nullptr;
    // AROUND THE CORNER (SA_SetSourcePath, 2026-11-29): a second way to the listener, through
    // an opening at (altX, altY, altZ), altLen long in all, at altG, lowpassed at altFc (the
    // bend). Wanted (g_mtx), then smoothed, its own lowpass, HRTF and rear darkening (audio
    // thread). altG 0 = none.
    float  altX = 0.0f, altY = 0.0f, altZ = 0.0f, altLen = 0.0f, altG = 0.0f, altFc = 21000.0f;
    bool   altWarm = false;
    float  altGS = 0.0f, altLf = 14.36f, altLenS = 0.0f;
    float  altDirX = 0.0f, altDirY = 0.0f, altDirZ = -1.0f;
    float  altZ1 = 0.0f, altZ2 = 0.0f, altLpL = 0.0f, altLpR = 0.0f;
    float  altDryPrev = 0.0f, altDkPrev = 0.0f;
    IPLBinauralEffect altEffect = nullptr;
    // A SPACE BESIDE YOU (SA_SetSpace, 2026-12-04): what it sends into each space, smoothed
    // and the last block's (audio thread)
    float  spS[2] = { 0.0f, 0.0f }, spPrev[2] = { 0.0f, 0.0f };
};

Source     g_src[MAX_SOURCES];
float      g_lx = 0, g_ly = 0, g_lz = 0;   // listener world position
std::mutex g_mtx;

constexpr int NUM_CUES = 15;                // cue types 0..9 (chest/exit/npc/building/shop/wall/bump/door/pathaction/talk),
                                            // 10..12 the walls to the right, behind and to the left (5: ahead),
                                            // 13 the map markers' bell, 14 the guide's people, at its level
float* g_cueBuf[NUM_CUES] = { nullptr };    // decoded mono @ SR samples per category (null = generated tone)
int    g_cueLen[NUM_CUES] = { 0 };
bool   g_cueLoop[NUM_CUES] = { false };     // plays without an end instead of in pings
constexpr float LOOP_XF    = 0.2f;          // seconds: a loop's end blended over its beginning (CueLevel.h make_loop)
constexpr float LOOP_FADE  = 0.08f;         // seconds: a loop's source switched on or off (a ping's: 0.015,
                                            // with which a steady sound comes and goes chopped)
inline bool is_wall(int cueType) { return cueType == 5 || (cueType >= 10 && cueType <= 12); }
constexpr float CUE_MAX_PEAK = 2.0f;           // a cue leveled by its loudness peaks at most here (SA_LoadCue)

// one-shot (non-looping, 2D) cue, e.g. the wall-bump. -1 = nothing playing.
constexpr int THUD_LEN  = (int)(0.15 * SR);  // generated fallback thud length (bump)
constexpr int SWEEP_LEN = (int)(0.28 * SR);  // generated fallback chirp length (door)
constexpr int CHIME_LEN = (int)(0.26 * SR);  // generated fallback chime length (path action available)
constexpr int TALK_LEN  = (int)(0.15 * SR);  // generated fallback pop length (someone to talk to)
int g_osCue = -1;
int g_osPos = 0;

float g_block[FS * 2];              // one rendered stereo block, interleaved L,R,...
int   g_blockPos = FS;             // frames consumed; start "empty" so first callback renders
unsigned long long g_clock = 0;    // global sample clock for ping staggering (audio thread)

// Silent while another app is in front, as the game is: UE4 mutes it then
// (UnfocusedVolumeMultiplier 0), "focused" meaning the foreground window belongs to this
// process (FWindowsPlatformProcess::IsThisApplicationForeground, the same test as the
// shim's IsForeground). The game went quiet when minimized and the radar kept pinging
// (user, 2026-11-16). Checked once per block (~21 ms) on the audio thread; the whole mix
// fades out and in over MASTER_FADE.
float g_master = 1.0f;                  // focus gain (audio thread only)
constexpr float MASTER_FADE = 0.04f;    // seconds for a full fade

bool app_in_front() {
    HWND h = GetForegroundWindow();
    if (!h) return false;
    DWORD pid = 0;
    GetWindowThreadProcessId(h, &pid);
    return pid == GetCurrentProcessId();
}

void set_status(const char* s) { std::snprintf(g_status, sizeof(g_status), "%s", s); }

float cue_freq(int cueType) {
    switch (cueType) {
        case 0:  return 523.0f;  // chest
        case 1:  return 392.0f;  // exit / area transition
        case 2:  return 698.0f;  // npc
        case 3:  return 294.0f;  // building entrance (low "doorway")
        case 4:  return 880.0f;  // shop (high)
        case 13: return 1047.0f; // a map marker, on the radar and for the guide
        case 14: return 698.0f;  // the guide to a person: as the radar's
        case 5:  return 336.0f;  // the walls, only without a wall file: ahead the highest...
        case 10: return 238.0f;  // ...to the right...
        case 12: return 168.0f;  // ...to the left...
        case 11: return 119.0f;  // ...and behind the lowest (as main.lua pitches the file)
        default: return 523.0f;
    }
}

IPLVector3 normalize_or_front(float x, float y, float z) {
    IPLVector3 v{ x, y, z };
    float len = std::sqrt(v.x * v.x + v.y * v.y + v.z * v.z);
    if (len < 1e-5f) { v.x = 0.0f; v.y = 0.0f; v.z = -1.0f; return v; }
    v.x /= len; v.y /= len; v.z /= len;
    return v;
}

IPLVector3 world_delta_to_sa(float ddx, float ddy, float ddz) {
    // Geometric mapping, anchored to TWO confirmed-by-ear ground truths: the
    // listener-space test tones verified the renderer (SA +X = right ear, -Z =
    // front), and the Ctrl+F8 walk calibration verified the world axes (+Y =
    // right-arrow side, +X = up-arrow side). Therefore: right-arrow side -> right
    // ear (x=+ddy), up-arrow side -> front (z=-ddx), world up -> SA up (y=+ddz).
    // (An earlier -ddy flip was chasing a wall report that was almost certainly a
    // perception artifact -- pure 200 Hz tones barely lateralize. The Ctrl+F7
    // world-relative test phases are the ground-truth arbiter for this mapping.)
    // WIDEN exaggerates azimuth to separate close-together sources, but it WARPS the
    // angle field: walking straight toward an off-axis source makes it swing sideways
    // faster than geometry, which reads as "diagonal drift". Keep 1.0 (pure geometry)
    // unless separation proves more important than consistency.
    constexpr float WIDEN = 1.0f;
    return normalize_or_front(ddy * WIDEN, ddz, -ddx);
}

// Audible ranges (world units; SA_SetRanges): objects fade out over g_objRange, walls
// over g_wallRange, and the ping rate spans the same distances (fast near, slow at the
// edge). Written on the game thread under g_mtx, read once per block.
float g_objRange  = 1500.0f;
float g_wallRange = 450.0f;
// how much quieter per doubling of the distance (dB; SA_SetRanges): 6 = a point source in
// air, the radar's objects 9 since 2026-11-29 (RadarLaw.h)
float g_objSlope  = 6.0206f;
float g_wallSlope = 6.0206f;

// VOLUME OVER DISTANCE (2026-11-23, user: walls were only loud or very loud, never quiet,
// and objects could be heard only 4-5 steps away). It was (1 - d/550)^1.5 for objects
// (silent past ~450) and 120/d capped to 0.25..1.6 for walls traced only to 175, so a wall
// was always 0.69..1.6. Now inverse distance -- each doubling of the distance 6 dB
// quieter, which the ear reads as distance -- from a reference distance on (full volume
// closer in; a wall you are pressed against up to +4 dB), and a linear fade to silence
// over the last 30 % (objects) / 40 % (walls) of the range:
//   objects (ref 150, range 1500): 150 0 dB, 300 -6, 600 -12, 1000 -16, 1200 -22, 1400 -32
//   walls   (ref 80,  range 450):  50 +4 dB, 80 0, 160 -6, 270 -11, 320 -15, 400 -25
// Since 2026-11-29 objects 9 dB per doubling over 25 m, fading over the last 25 %:
//   150 0 dB, 300 -9, 600 -18, 1200 -27, 1875 -33, 2200 -41, 2400 -52
// (2026-11-29: the slope per doubling is set from main.lua, objects 9 dB over 25 m, and the
// objects fade over the last 25 %: RadarLaw.h)

// --- THE ROOMS (v2, 2026-11-29): reverb that sounds like where you are, also to
// externalize the cues (sounds outside the head are easier to localize and tell apart).
// Until 2026-11-29 one fixed Freeverb-style reverb (RT60 0.68 s) everywhere; then presets
// by the game's level data; now main.lua MEASURES the room (its ring of rays: floor area,
// open sides, walls' and floor's materials, an estimated height) and computes the decay of
// lows, mids and highs, the pre-delay and the size by room acoustics (Sabine/Eyring with
// air absorption), sent as SA_SetRoom. The FDN (Reverb.h) takes decay, pre-delay and
// brightness while it sounds; only a new size needs a fresh network.
// TWO ROOMS AT ONCE (SA_SetRoom r = 0, 1, each with a weight): by a house's door main.lua
// blends the street (0) and the house (1) -- from the doorway the hall inside rings out.
// Three FDN instances serve them: one per room and a spare that is set up when a room's
// size changes; the room then hands its input over (XF_LEN) and the old network rings
// out on its own -- leaving a cave, its echo fades behind you. A spare still ringing is
// faded out (CLR_FADE) before it is set up anew.
// ALL AROUND YOU (SA_SetRoomWalls): the four outputs of each network are four virtual
// speakers -- front left, front right, back left, back right -- placed by the HRTF, each
// louder the closer the walls on its side (the ring of rays): the tail comes from where
// the walls are. Applied to the whole mix; the dry sound stays at full level.
// REV_CAL: the FDN's level in the fallback room = the old reverb's (tests/cpp/reverb_test.cpp
// measures both); so wet 1.0 = as loud as before.
constexpr float REV_CAL  = 0.4891f;
constexpr int   ROOM_N   = 2;
constexpr int   INST_N   = 3;
constexpr int   XF_LEN   = (int)(0.08 * SR);
constexpr int   CLR_FADE = (int)(0.03 * SR);
op1rev::FDN g_rev[INST_N];
struct RoomWant { op1rev::Params p; float wet; float weight; };
RoomWant g_roomWant[ROOM_N] = { { op1rev::Params(), 1.0f, 1.0f }, { op1rev::Params(), 1.0f, 0.0f } };   // (g_mtx)
float g_wallsWant[4] = { 0.0f, 0.0f, 0.0f, 0.0f };   // closeness front, right, back, left (g_mtx)
float g_wallsBase = 0.35f;                           // every speaker's share regardless (g_mtx)
float g_wallsLean = 0.5f;                            // what the walls' closeness adds (g_mtx)
float g_echoRef = 300.0f;                            // the walls' distance around you (g_mtx; RadarLaw.h echo_share)
constexpr float Z_FLAT = 150.0f;                     // a floor's worth of height counts as level (RadarLaw.h)
// audio thread only:
struct Inst {
    int   owner;       // the room it serves, -1 = none (ringing out or idle)
    float in, inT;     // input gain and its target
    float out;         // output gain (down while it is cleared)
    float wet;         // its level (smoothed toward its room's)
    int   stage;       // 0 running, 1 fading out to be set up for `forRoom`
    int   forRoom;
    op1rev::Params next;
    op1rev::Params applied;   // the decay last given to it
    double energy;     // its output energy over the last block
    bool  ready;
};
Inst  g_inst[INST_N];
int   g_roomInst[ROOM_N] = { -1, -1 };
bool  g_roomsReady = false;
float g_spk[op1rev::OUTS][FS];          // the four virtual speakers, this block
float g_spkG[op1rev::OUTS] = { 1.0f, 1.0f, 1.0f, 1.0f };   // their gains (smoothed)
IPLBinauralEffect g_spkFx[op1rev::OUTS];
// the speakers' world directions: front left, front right, back left, back right (+X up
// the screen = front, +Y = right)
constexpr float SPK_DIR[op1rev::OUTS][2] = { { 1.0f, -1.0f }, { 1.0f, 1.0f }, { -1.0f, -1.0f }, { -1.0f, 1.0f } };

// --- THE WALLS AROUND YOU (2026-11-29): early reflections. main.lua casts a ring of rays
// at head height around you and sets one echo per direction (SA_SetEcho), plus one from
// the floor below and one from an (estimated) ceiling above: the wall's direction, the delay
// there and back at the speed of sound, a gain by distance, angle and material, a lowpass
// for the material. Every sound feeds the echoes with its direct sound (pre-HRTF mono x its
// fade x its dry gain): a wall close by answers each ping a few ms later from its side --
// what blind people hear walls by. The echoes are placed by the HRTF like the sounds.
// FLUTTER (2026-11-29): between two parallel walls a sound runs to and fro -- echoes 18-25
// are main.lua's flutter, the orders 2-5 from both walls of the narrowest such pair.
constexpr int ER_N    = 26;             // 16 around, the floor (16), the ceiling (17), flutter (18-25)
constexpr int ER_LINE = 16384;          // the shared delay line: 341 ms, a power of two
float g_erLine[ER_LINE];                // (zeroed)
int   g_erPos = 0;
float g_erIn[FS];                       // this block's input (audio thread)
float g_mono[FS];                       // a source's cue as made (the way around the corner)
float g_env[FS];                        // a source's fade per sample in this block
struct EchoWant { float x, y, z, delayMs, gain, fc; };
EchoWant g_erWant[ER_N];                // (g_mtx; zeroed = all off)
op1rev::EchoTap g_erTap[ER_N];          // (audio thread)
IPLBinauralEffect g_erFx[ER_N];
// --- A SPACE BESIDE YOU (2026-12-04, user: walking past an alley, a person in front of it
// rings into it, and the alley's reverb comes back out of it -- "the echo from the alley is
// audible"). main.lua finds openings in the walls around you (an alley, an arch, a side
// chamber), measures the space behind each from a point inside it (its own ring of rays, the
// same room model as yours) and sets it here, SP_N at once (SA_SetSpace). Each sound feeds a
// space by its distance to the mouth (RadarLaw.h space_send: half of it right at the mouth,
// the mouth's share of the sphere far off); the space rings in a network of its own (a
// reverb as the rooms', and a flutter between its walls when it is narrow) and comes out of
// its mouth: two virtual speakers at the mouth's edges (the network's decorrelated outputs:
// as wide as the mouth), placed by the HRTF, at the radar's loudness for the mouth's distance
// and half the field inside (you hear one side of it). Into the dry mix, not the rooms' send:
// a second order of reverb would only blur it. A new size fades the space out (CLR_FADE) and
// sets its network up afresh; switched off, it fades out and rings out.
constexpr int SP_N = 2;
struct SpaceWant {
    float x, y, z, half, area;
    op1rev::Params p;
    float wet, flMs, flFb, flGain, flFc;
};
SpaceWant g_spWant[SP_N];            // (g_mtx; zeroed: wet 0 = off)
op1rev::FDN g_spRev[SP_N];           // (zeroed; set up when first wanted)
op1rev::Flutter g_spFl[SP_N];
struct SpaceRun {                    // (audio thread; zeroed)
    bool  ready;                     // its network set up
    bool  refit;                     // fading out to be set up anew (a new size)
    float out;                       // the output's fade, 0..1
    float wet, flGain, flFb, flLpA, mouthG;   // smoothed
    float ex, ey, ez, half;          // the mouth, smoothed
    op1rev::Params next, applied;
    double energy;                   // its output's energy, the last block
};
SpaceRun g_sp[SP_N];
float g_spIn[SP_N][FS];              // this block's input (audio thread)
IPLBinauralEffect g_spFx[SP_N][2];   // the mouth's two edges

// reverb SEND rises with distance: the direct sound drops (attenuation) while the
// room's reverberant field stays ~constant, so the wet/dry ratio grows with
// distance -- the natural "farther = more reverberant" cue.
constexpr float REV_NEAR = 150.0f, REV_FAR = 2500.0f;
constexpr float REV_SEND_MIN = 0.10f, REV_SEND_MAX = 0.80f;
// THE CRITICAL DISTANCE (2026-11-29, user: "Hallradius"): in a real room the reverberant
// field is equally loud everywhere -- it doesn't grow with the source's distance; only the
// direct sound falls, and where both are equal is the room's critical distance (a
// cathedral ~3 m, a street ~15 m). main.lua works it out from the measured room and sets
// each room's level so (SA_SetRoom with flat): then every source sends REV_SEND_FLAT, and
// the reverb against the direct sound grows with the distance squared, as in a room. The
// rising curve above stays for a main.lua that doesn't (it overdid far sounds and kept a
// small room's reverb ~15 dB under the physical one).
constexpr float REV_SEND_FLAT = 0.35f;
bool g_sendFlat = false;                // (g_mtx)
float g_sendRef = 0.0f, g_sendSlope = 0.0f;   // outdoors: the send falls beyond ref (g_mtx; RadarLaw.h)
inline float send_factor(float dist) {
    float t = (dist - REV_NEAR) / (REV_FAR - REV_NEAR);
    if (t < 0.0f) t = 0.0f; else if (t > 1.0f) t = 1.0f;
    return REV_SEND_MIN + t * (REV_SEND_MAX - REV_SEND_MIN);
}

// a spare instance for room r: not serving, the quietest
int room_spare(int notThis) {
    int best = -1;
    for (int k = 0; k < INST_N; ++k) {
        if (k == notThis || g_inst[k].owner >= 0 || g_inst[k].stage == 1) continue;
        if (best < 0 || g_inst[k].energy < g_inst[best].energy) best = k;
    }
    return best;
}
// set instance k up for room r now (it was silent or faded out)
void room_setup(int k, int r, const op1rev::Params& p, float wet) {
    g_rev[k].configure(p, (float)SR);
    Inst& I = g_inst[k];
    I.owner = r; I.in = 0.0f; I.inT = 0.0f; I.out = 1.0f; I.wet = wet; I.stage = 0;
    I.applied = p; I.energy = 0.0; I.ready = true;
    const int old = g_roomInst[r];
    g_roomInst[r] = k;
    if (old >= 0 && old != k) { g_inst[old].owner = -1; g_inst[old].inT = 0.0f; }
}

// L/R hold the reverb send; on return the reverb (the caller adds it to the dry mix).
void room_process(float* L, float* R) {
    RoomWant want[ROOM_N];
    float walls[4], base, lean;
    {
        std::lock_guard<std::mutex> lk(g_mtx);
        base = g_wallsBase; lean = g_wallsLean;
        for (int r = 0; r < ROOM_N; ++r) want[r] = g_roomWant[r];
        for (int w = 0; w < 4; ++w) walls[w] = g_wallsWant[w];
    }
    for (int r = 0; r < ROOM_N; ++r) want[r].p.clamp();
    if (!g_roomsReady) {
        for (int k = 0; k < INST_N; ++k) { g_inst[k] = Inst(); g_inst[k].owner = -1; g_inst[k].out = 1.0f; }
        g_roomInst[0] = g_roomInst[1] = -1;
        room_setup(0, 0, want[0].p, want[0].wet);
        g_inst[0].in = g_inst[0].inT = want[0].weight;
        g_roomsReady = true;
    }
    // each room: its network, a new one for a new size, the decay live
    for (int r = 0; r < ROOM_N; ++r) {
        const int cur = g_roomInst[r];
        if (want[r].weight <= 0.0f && cur < 0) continue;
        const bool fresh = cur < 0 || !want[r].p.sameShape(g_rev[cur].params());
        if (fresh) {
            bool pending = false;   // (already fading one out for this room: retarget it)
            for (int k = 0; k < INST_N; ++k) {
                if (g_inst[k].stage == 1 && g_inst[k].forRoom == r) { g_inst[k].next = want[r].p; pending = true; }
            }
            if (!pending) {
                const int s = room_spare(cur);
                if (s >= 0) {
                    if (g_inst[s].energy < 1e-9 || !g_inst[s].ready) room_setup(s, r, want[r].p, want[r].wet);
                    else { g_inst[s].stage = 1; g_inst[s].forRoom = r; g_inst[s].next = want[r].p; }
                }
            }
        } else if (!want[r].p.same(g_inst[cur].applied)) {
            g_rev[cur].setDecay(want[r].p);
            g_inst[cur].applied = want[r].p;
        }
        if (g_roomInst[r] >= 0) g_inst[g_roomInst[r]].inT = want[r].weight;
    }
    for (int k = 0; k < INST_N; ++k) if (g_inst[k].owner < 0) g_inst[k].inT = 0.0f;
    // the speakers' gains from the walls around you: `base` always (0.35 indoors: a hall's
    // tail is all around; outdoors less -- under the sky the tail lives between the walls,
    // not along the open street), plus the closeness of the two walls each faces; the sum
    // of squares kept at 4
    {
        float raw[op1rev::OUTS];
        const float f = walls[0], rt = walls[1], b = walls[2], lf = walls[3];
        raw[0] = base + lean * (f + lf); raw[1] = base + lean * (f + rt);
        raw[2] = base + lean * (b + lf); raw[3] = base + lean * (b + rt);
        float ss = 0.0f;
        for (int k = 0; k < op1rev::OUTS; ++k) ss += raw[k] * raw[k];
        const float norm = std::sqrt(4.0f / (ss > 1e-6f ? ss : 1e-6f));
        for (int k = 0; k < op1rev::OUTS; ++k) g_spkG[k] += (raw[k] * norm - g_spkG[k]) * 0.15f;
    }
    std::memset(g_spk, 0, sizeof(g_spk));
    const float inStep = 1.0f / (float)XF_LEN, outStep = 1.0f / (float)CLR_FADE;
    for (int k = 0; k < INST_N; ++k) {
        Inst& I = g_inst[k];
        if (!I.ready) continue;
        const bool silent = I.in <= 0.0f && I.inT <= 0.0f && I.energy < 1e-12 && I.stage == 0;
        if (silent) continue;
        g_rev[k].beginBlock(FS);
        const float wetT = (I.owner >= 0) ? want[I.owner].wet : I.wet;
        double e = 0.0;
        for (int n = 0; n < FS; ++n) {
            if (I.in < I.inT) { I.in += inStep; if (I.in > I.inT) I.in = I.inT; }
            else if (I.in > I.inT) { I.in -= inStep; if (I.in < I.inT) I.in = I.inT; }
            if (I.stage == 1) I.out -= outStep;
            I.wet += (wetT - I.wet) * 0.0005f;   // ~40 ms
            float o[op1rev::OUTS];
            g_rev[k].tick((L[n] + R[n]) * 0.5f * I.in, o);
            const float g = REV_CAL * I.wet * (I.out > 0.0f ? I.out : 0.0f);
            for (int c = 0; c < op1rev::OUTS; ++c) {
                const float v = o[c] * g;
                g_spk[c][n] += v;
                e += (double)o[c] * o[c];
            }
        }
        I.energy = e;
        if (I.stage == 1 && I.out <= 0.0f) {   // faded out: set up for its room now
            const int r = I.forRoom;
            I.stage = 0;
            room_setup(k, r, I.next, want[r].wet);
            g_inst[k].inT = want[r].weight;
        }
    }
    // the four speakers through the HRTF into L/R
    std::memset(L, 0, sizeof(float) * FS);
    std::memset(R, 0, sizeof(float) * FS);
    for (int c = 0; c < op1rev::OUTS; ++c) {
        if (!g_spkFx[c]) continue;
        float* x = g_inBuf.data[0];   // (g_inBuf: scratch)
        for (int n = 0; n < FS; ++n) x[n] = g_spk[c][n] * g_spkG[c];
        IPLBinauralEffectParams p = {};
        p.direction     = world_delta_to_sa(SPK_DIR[c][0], SPK_DIR[c][1], 0.0f);
        p.interpolation = IPL_HRTFINTERPOLATION_BILINEAR;
        p.spatialBlend  = 1.0f;
        p.hrtf          = g_hrtf;
        iplBinauralEffectApply(g_spkFx[c], &p, &g_inBuf, &g_outBuf);
        for (int n = 0; n < FS; ++n) { L[n] += g_outBuf.data[0][n]; R[n] += g_outBuf.data[1][n]; }
    }
}

// The echoes of this block (g_erIn) into the mix, each from its wall's direction.
void echo_process(float* mixL, float* mixR) {
    EchoWant want[ER_N];
    {
        std::lock_guard<std::mutex> lk(g_mtx);
        for (int t = 0; t < ER_N; ++t) want[t] = g_erWant[t];
    }
    const int start = g_erPos;
    for (int n = 0; n < FS; ++n) {
        g_erLine[g_erPos] = g_erIn[n];
        g_erPos = (g_erPos + 1) & (ER_LINE - 1);
    }
    for (int t = 0; t < ER_N; ++t) {
        op1rev::EchoTap& T = g_erTap[t];
        const float wg = want[t].gain > 0.0f ? want[t].gain : 0.0f;
        if (wg <= 0.0f && (!T.warm || T.gain <= 1e-5f)) { T.warm = false; continue; }
        if (!g_erFx[t]) continue;
        float wd = want[t].delayMs * (float)SR / 1000.0f;
        if (!(wd == wd) || wd < 1.0f) wd = 1.0f;
        if (wd > (float)(ER_LINE - FS - 2)) wd = (float)(ER_LINE - FS - 2);
        float fc = want[t].fc;
        if (!(fc == fc) || fc < 500.0f) fc = 500.0f; else if (fc > 20000.0f) fc = 20000.0f;
        const float lpA = std::exp(-6.2831853f * fc / (float)SR);
        T.process(g_erLine, ER_LINE - 1, start, FS, wd, wg, lpA, g_inBuf.data[0]);   // (g_inBuf: scratch)
        IPLBinauralEffectParams p = {};
        p.direction     = world_delta_to_sa(want[t].x, want[t].y, want[t].z);
        p.interpolation = IPL_HRTFINTERPOLATION_BILINEAR;
        p.spatialBlend  = 1.0f;
        p.hrtf          = g_hrtf;
        iplBinauralEffectApply(g_erFx[t], &p, &g_inBuf, &g_outBuf);
        for (int n = 0; n < FS; ++n) {
            mixL[n] += g_outBuf.data[0][n];
            mixR[n] += g_outBuf.data[1][n];
        }
    }
}

// The spaces beside you (g_spIn, this block's input) into the mix, each from its mouth.
void space_process(float* mixL, float* mixR, float lx, float ly, float lz, float objRange, float objSlope) {
    SpaceWant want[SP_N];
    {
        std::lock_guard<std::mutex> lk(g_mtx);
        for (int k = 0; k < SP_N; ++k) want[k] = g_spWant[k];
    }
    static float outA[FS], outB[FS];
    const float outStep = 1.0f / (float)CLR_FADE;
    for (int k = 0; k < SP_N; ++k) {
        SpaceRun& R = g_sp[k];
        SpaceWant& W = want[k];
        const bool on = W.wet > 0.0f;
        if (!R.ready && !on) continue;
        if (!g_spFx[k][0] || !g_spFx[k][1]) continue;
        W.p.clamp();
        float fc = W.flFc;
        if (!(fc == fc) || fc < 500.0f) fc = 500.0f; else if (fc > 20000.0f) fc = 20000.0f;
        const float lpAT = std::exp(-6.2831853f * fc / (float)SR);
        float perT = W.flMs * (float)SR / 1000.0f;
        if (!(perT == perT) || perT < 0.0f) perT = 0.0f;
        const float flGT = (on && perT >= 2.0f) ? W.flGain : 0.0f;
        if (!R.ready) {   // the first time: set up at its place, fading in
            g_spRev[k].configure(W.p, (float)SR);
            g_spFl[k].clear();
            R.ready = true; R.refit = false; R.out = 0.0f; R.applied = W.p;
            R.wet = W.wet; R.flGain = flGT; R.flFb = W.flFb; R.flLpA = lpAT; R.mouthG = 0.0f;
            R.ex = W.x; R.ey = W.y; R.ez = W.z; R.half = W.half; R.energy = 0.0;
        } else if (on && !R.refit && !W.p.sameShape(g_spRev[k].params())) {
            R.refit = true; R.next = W.p;
        } else if (R.refit) {
            if (on) R.next = W.p;
        } else if (on && !W.p.same(R.applied)) {
            g_spRev[k].setDecay(W.p);
            R.applied = W.p;
        }
        if (!on && R.out <= 0.0f && R.energy < 1e-12) continue;   // off and rung out
        // the mouth: eased toward its place; at once while faded out (a new space -- its old
        // tail cleared when it moved far)
        if (on) {
            if (R.out <= 0.0f) {
                const float jx = W.x - R.ex, jy = W.y - R.ey;
                if (jx * jx + jy * jy > 300.0f * 300.0f) { g_spRev[k].clear(); g_spFl[k].clear(); R.energy = 0.0; }
                R.ex = W.x; R.ey = W.y; R.ez = W.z; R.half = W.half;
            } else {
                R.ex += (W.x - R.ex) * 0.2f; R.ey += (W.y - R.ey) * 0.2f;
                R.ez += (W.z - R.ez) * 0.2f; R.half += (W.half - R.half) * 0.2f;
            }
        }
        // heard from the mouth: half the field inside, at the radar's loudness for its distance
        const float dx = R.ex - lx, dy = R.ey - ly, dz = radar::flatten_z(R.ez - lz, Z_FLAT);
        const float r = std::sqrt(dx * dx + dy * dy + dz * dz);
        const float mgT = 0.5f * radar::attenuation(r, false, objRange, objSlope);
        const float mg0 = R.mouthG;
        R.mouthG += (mgT - R.mouthG) * 0.3f;
        const float mg1 = R.mouthG;
        const float wetT = on ? W.wet : R.wet;   // (off: the level stays, the output fades)
        const float outT = (on && !R.refit) ? 1.0f : 0.0f;
        const float fbT = W.flFb;
        g_spRev[k].beginBlock(FS);
        double e = 0.0;
        const float* in = g_spIn[k];
        for (int n = 0; n < FS; ++n) {
            if (R.out < outT) { R.out += outStep; if (R.out > outT) R.out = outT; }
            else if (R.out > outT) { R.out -= outStep; if (R.out < outT) R.out = outT; }
            R.wet    += (wetT - R.wet) * 0.0005f;   // (~40 ms)
            R.flGain += (flGT - R.flGain) * 0.0005f;
            R.flFb   += (fbT - R.flFb) * 0.0005f;
            R.flLpA  += (lpAT - R.flLpA) * 0.0005f;
            float o[op1rev::OUTS];
            g_spRev[k].tick(in[n], o);
            const float fl = (perT >= 2.0f) ? g_spFl[k].tick(in[n], perT, R.flFb, R.flLpA) * R.flGain : 0.0f;
            const float mg = (mg0 + (mg1 - mg0) * (float)(n + 1) / (float)FS) * R.out;
            const float rv = REV_CAL * R.wet * 0.70710678f;
            const float a = ((o[0] + o[2]) * rv + fl * 0.70710678f) * mg;
            const float b = ((o[1] + o[3]) * rv + fl * 0.70710678f) * mg;
            outA[n] = a; outB[n] = b;
            e += (double)a * a + (double)b * b;
        }
        R.energy = e;
        if (R.refit && R.out <= 0.0f) {   // faded out: the new size now, at its place
            g_spRev[k].configure(R.next, (float)SR);
            g_spFl[k].clear();
            R.applied = R.next; R.refit = false;
            if (on) { R.ex = W.x; R.ey = W.y; R.ez = W.z; R.half = W.half; }
        }
        if (e <= 1e-14) continue;
        // its two edges, across the way to the mouth as you see it
        float ax = -dy, ay = dx;
        const float al = std::sqrt(ax * ax + ay * ay);
        if (al < 1.0f) { ax = 0.0f; ay = 1.0f; } else { ax /= al; ay /= al; }
        for (int s = 0; s < 2; ++s) {
            const float sg = (s == 0) ? 1.0f : -1.0f;
            const float* src = (s == 0) ? outA : outB;
            std::memcpy(g_inBuf.data[0], src, sizeof(float) * FS);   // (g_inBuf: scratch)
            IPLBinauralEffectParams p = {};
            p.direction     = world_delta_to_sa(dx + ax * R.half * sg, dy + ay * R.half * sg, dz);
            p.interpolation = IPL_HRTFINTERPOLATION_BILINEAR;
            p.spatialBlend  = 1.0f;
            p.hrtf          = g_hrtf;
            iplBinauralEffectApply(g_spFx[k][s], &p, &g_inBuf, &g_outBuf);
            for (int n = 0; n < FS; ++n) { mixL[n] += g_outBuf.data[0][n]; mixR[n] += g_outBuf.data[1][n]; }
        }
    }
}

// The wall lowpass: a Butterworth biquad (RBJ), coefficients per block from the smoothed
// cutoff; transposed direct form II.
struct LpCoef { float b0, b1, b2, a1, a2; };
LpCoef lp_coef(float fc) {
    if (fc > 21000.0f) fc = 21000.0f;
    if (fc < 100.0f) fc = 100.0f;
    const float w0 = (float)(TWO_PI * fc / SR);
    const float c = std::cos(w0), s = std::sin(w0);
    const float al = s / (2.0f * 0.70710678f);
    const float a0 = 1.0f + al;
    LpCoef k;
    k.b0 = (1.0f - c) * 0.5f / a0;
    k.b1 = (1.0f - c) / a0;
    k.b2 = k.b0;
    k.a1 = -2.0f * c / a0;
    k.a2 = (1.0f - al) / a0;
    return k;
}

void render_block() {
    static float mixL[FS];
    static float mixR[FS];
    static float revSendL[FS];
    static float revSendR[FS];
    // flush denormals on this (miniaudio's) thread: a decaying reverb tail and the wall
    // lowpasses would otherwise crawl through the slow subnormal range
    _mm_setcsr(_mm_getcsr() | 0x8040);
    const bool front = app_in_front();
    if (!front && g_master <= 0.0f) {
        // in the background and faded out: nothing to render. A one-shot cue fired
        // meanwhile is dropped, not kept for later.
        {
            std::lock_guard<std::mutex> lk(g_mtx);
            g_osCue = -1;
        }
        std::memset(g_block, 0, sizeof(g_block));
        g_clock += (unsigned long long)FS;
        g_blockPos = 0;
        return;
    }
    std::memset(mixL, 0, sizeof(mixL));
    std::memset(mixR, 0, sizeof(mixR));
    std::memset(revSendL, 0, sizeof(revSendL));
    std::memset(revSendR, 0, sizeof(revSendR));
    std::memset(g_erIn, 0, sizeof(g_erIn));
    std::memset(g_spIn, 0, sizeof(g_spIn));

    if (g_running && g_ctx && g_hrtf) {
        float objRange, wallRange, objSlope, wallSlope, sendRef, sendSlope, echoRef;
        bool sendFlat;
        // the spaces beside you, for the sounds' sends: their mouths and whether they are on
        float spX[SP_N], spY[SP_N], spZ[SP_N], spArea[SP_N], spWet[SP_N];
        bool spOn = false;
        float blx, bly, blz;
        {
            std::lock_guard<std::mutex> lk(g_mtx);
            objRange = g_objRange; wallRange = g_wallRange; sendFlat = g_sendFlat;
            objSlope = g_objSlope; wallSlope = g_wallSlope;
            sendRef = g_sendRef; sendSlope = g_sendSlope; echoRef = g_echoRef;
            for (int k = 0; k < SP_N; ++k) {
                spX[k] = g_spWant[k].x; spY[k] = g_spWant[k].y; spZ[k] = g_spWant[k].z;
                spArea[k] = g_spWant[k].area; spWet[k] = g_spWant[k].wet;
                if (spWet[k] > 0.0f && spArea[k] > 0.0f) spOn = true;
            }
            blx = g_lx; bly = g_ly; blz = g_lz;
        }
        for (int i = 0; i < MAX_SOURCES; ++i) {
            Source& S = g_src[i];   // (its audio-thread-only fields are read and written freely)
            bool active, lspace, ping; int cueType; float sx, sy, sz, gain, lx, ly, lz, occG, occFc;
            float altX, altY, altZ, altLen, altG, altFc, pingFar, pingSlow;
            bool pingNow;
            const float* cueBuf = nullptr; int cueBufLen = 0;     // the source's cue now
            bool loop = false;                                    // ...one without an end
            const float* pBuf = nullptr; int pBufLen = 0;         // the cue of the ping playing
            {
                std::lock_guard<std::mutex> lk(g_mtx);
                active  = S.active;
                lspace  = S.listenerSpace;
                ping    = S.ping;
                cueType = S.cueType;
                sx = S.x; sy = S.y; sz = S.z;
                gain = S.gain;
                occG = S.occG; occFc = S.occFc;
                pingFar = S.pingFar; pingSlow = S.pingSlow;
                pingNow = S.pingNow; S.pingNow = false;
                altX = S.altX; altY = S.altY; altZ = S.altZ; altLen = S.altLen; altG = S.altG; altFc = S.altFc;
                lx = g_lx; ly = g_ly; lz = g_lz;
                if (cueType >= 0 && cueType < NUM_CUES) {
                    cueBuf = g_cueBuf[cueType]; cueBufLen = g_cueLen[cueType];
                    loop = ping && g_cueLoop[cueType] && cueBuf && cueBufLen > 0;
                }
                if (S.pingCue >= 0 && S.pingCue < NUM_CUES) { pBuf = g_cueBuf[S.pingCue]; pBufLen = g_cueLen[S.pingCue]; }
            }
            if (!S.effect) continue;
            if (!active && S.env <= 0.0005f) {
                // fully faded out: silent, and the next activation starts afresh
                S.warm = false; S.cyclePos = -1; S.pingLen = 0; S.pingCue = -1; S.loopPos = -1;
                S.dryPrev = 0.0f; S.sendPrev = 0.0f;
                S.bqZ1 = 0.0f; S.bqZ2 = 0.0f;
                S.altWarm = false;
                for (int k = 0; k < SP_N; ++k) { S.spS[k] = 0.0f; S.spPrev[k] = 0.0f; }
                continue;
            }

            // direction + distance FIRST: distance drives both attenuation and the
            // ping rate (closer = faster pings).
            float ddx = 0.0f, ddy = 0.0f, ddz = 0.0f, dist = 0.0f, atten = 1.0f, fade = 1.0f;
            const bool wall = is_wall(cueType);
            IPLVector3 dir;
            if (lspace) {
                dir = normalize_or_front(sx, sy, sz);
            } else {
                ddx = sx - lx; ddy = sy - ly; ddz = sz - lz;
                if (!wall) ddz = radar::flatten_z(ddz, Z_FLAT);   // (the same floor is level)
                dist = std::sqrt(ddx * ddx + ddy * ddy + ddz * ddz);
                dir = world_delta_to_sa(ddx, ddy, ddz);
                atten = radar::attenuation(dist, wall, wall ? wallRange : objRange, wall ? wallSlope : objSlope);
                fade  = radar::edge_fade(dist, wall, wall ? wallRange : objRange);
            }

            // SMOOTHED (2026-11-23, user: the walls crackled while walking, fine standing).
            // Gain, direction and the distance the ping rate follows used to change in
            // steps, once per block (21 ms) -- and a wall's point jumps where its trace
            // meets another surface. Now each follows its target smoothly (one-pole, per
            // block), and the gains are ramped sample by sample within the block.
            // A WALL BETWEEN (2026-11-29): the direct sound quieter by occG (the reverb send
            // stays, so a hidden sound seems farther away, as in a real room) and the whole
            // cue lowpassed at occFc -- both eased over ~100 ms as you walk past a corner.
            const float occLfT = std::log2(occFc > 100.0f ? occFc : 100.0f);
            if (!S.warm) {
                S.occGS = occG; S.occLf = occLfT;
            } else {
                constexpr float K_OCC = 0.19f;    // ~100 ms
                S.occGS += (occG - S.occGS) * K_OCC;
                S.occLf += (occLfT - S.occLf) * K_OCC;
            }
            const float dryT  = gain * atten * S.occGS;     // direct sound: drops with distance (and walls)
            // reverb send: the same at every distance (the room's own level), or rising with it
            // (flat: faded at the range's edge like the sound itself, so a thing leaving the
            // radar leaves its reverb too). A loop: none (see the top)
            const float sendT = loop ? 0.0f
                              : gain * (sendFlat ? REV_SEND_FLAT * fade * radar::send_falloff(dist, sendRef, sendSlope)
                                                 : send_factor(dist));
            if (!S.warm) {
                S.rateDist = dist; S.dryS = dryT; S.sendS = sendT;
                S.dirX = dir.x; S.dirY = dir.y; S.dirZ = dir.z;
                S.warm = true;
            } else {
                constexpr float K_RATE = 0.13f;   // ~150 ms: the rhythm eases into a new distance
                constexpr float K_GAIN = 0.35f;   // ~50 ms
                constexpr float K_DIR  = 0.41f;   // ~40 ms
                S.rateDist += (dist - S.rateDist) * K_RATE;
                S.dryS     += (dryT - S.dryS) * K_GAIN;
                S.sendS    += (sendT - S.sendS) * K_GAIN;
                S.dirX += (dir.x - S.dirX) * K_DIR;
                S.dirY += (dir.y - S.dirY) * K_DIR;
                S.dirZ += (dir.z - S.dirZ) * K_DIR;
                dir = normalize_or_front(S.dirX, S.dirY, S.dirZ);
            }

            // mono cue: a ping whose RATE encodes distance (near=fast, far=slow);
            // pitch encodes category (cue_freq). Or a continuous tone (test). The
            // envelope keeps pings click-free though the oscillator runs continuously.
            double ph  = S.phase;
            double inc = TWO_PI * (double)cue_freq(cueType) / (double)SR;
            if (loop) {
                // WITHOUT AN END: on from where it was, round and round. It starts somewhere in
                // its middle, each slot elsewhere: two walls' loops never begin together.
                int pos = S.loopPos;
                if (pos < 0) pos = (int)((g_clock + (unsigned long long)i * LOOP_STAGGER) % (unsigned long long)cueBufLen);
                if (pos >= cueBufLen) pos %= cueBufLen;
                for (int n = 0; n < FS; ++n) {
                    g_inBuf.data[0][n] = cueBuf[pos];
                    if (++pos >= cueBufLen) pos = 0;
                }
                S.loopPos = pos;
            } else if (ping) {
                // (the rate spans the cue's own range: walls 40..wallRange, objects
                // PING_NEAR..objRange -- within the old 500 the objects always pinged fast)
                // (or the source's own, SA_SetPings: the guide's)
                const float pNear = wall ? 40.0f : PING_NEAR;
                const float pFar  = pingFar > 0.0f ? pingFar : wall ? wallRange : objRange;
                const int   slow  = pingSlow > 0.0f ? (int)(pingSlow * SR) : PING_SLOW;
                // (2026-11-29: by the distance's ratio, the same factor per doubling --
                // it was linear, the same change for every metre near or far; RadarLaw.h)
                // Never repeat a loaded cue faster than it can fully play -> no clipping
                // even for long sounds. An object is at that fastest pace only within
                // PING_WITHIN (2026-12-23; a chest was from 8.4 m in).
                const int least = cueBuf ? cueBufLen + PING_MINGAP : 0;
                int cycleLen = radar::ping_cycle(S.rateDist, pNear, pFar, PING_FAST, slow, least, wall ? 0.0f : PING_WITHIN);
                if (cycleLen < 2) cycleLen = 2;
                // THE PING CLOCK runs on per source. It was (clock + slot offset) MODULO the
                // cycle, and walking changes the cycle every block: the remainder jumped,
                // a ping was cut off mid-way or began in its middle -- the crackle. Now a
                // ping always plays to its end (its length and cue latched at its start);
                // the distance only moves when the next one starts. A source starts in the
                // silent gap at its slot's stagger, so its first ping begins at the start.
                long long pos = S.cyclePos;
                if (pos < 0) { pos = ((long long)i * PING_STAGGER) % cycleLen; S.pingLen = 0; }
                if (pingNow && pos >= S.pingLen && pos < cycleLen) pos = cycleLen;   // (SA_PingNow: no gap)
                for (int n = 0; n < FS; ++n) {
                    if (pos >= cycleLen && pos >= S.pingLen) {   // the next ping, from its start
                        pos = 0;
                        S.pingCue = cueType;
                        pBuf = cueBuf; pBufLen = cueBufLen;
                        if (pBuf && pBufLen > 0) {
                            S.pingLen = pBufLen;
                        } else {
                            int cl = cycleLen / 2; if (cl > CUE_MAX) cl = CUE_MAX;
                            S.pingLen = cl;
                        }
                    }
                    float s = 0.0f;
                    if (pos < S.pingLen) {
                        if (pBuf && pBufLen > 0) {
                            if (pos < pBufLen) s = pBuf[(size_t)pos];   // play the LOADED cue
                        } else {
                            // generated tone: sine + short envelope (fallback when no asset file)
                            const int cl = S.pingLen;
                            float penv;
                            if (pos < ATTACK) penv = (float)pos / (float)ATTACK;
                            else              penv = (cl > ATTACK) ? 1.0f - (float)(pos - ATTACK) / (float)(cl - ATTACK) : 0.0f;
                            if (penv < 0.0f) penv = 0.0f;
                            // harmonics (2f, 3f) so even low cues lateralize -- pure low
                            // sines carry almost no left/right information to the ear
                            s = (float)(std::sin(ph) + 0.4 * std::sin(2.0 * ph) + 0.2 * std::sin(3.0 * ph)) * 0.35f * penv;
                        }
                    }
                    if (!(pBuf && pBufLen > 0)) ph += inc;
                    g_inBuf.data[0][n] = s;
                    ++pos;
                }
                S.cyclePos = pos;
            } else {
                for (int n = 0; n < FS; ++n) {
                    g_inBuf.data[0][n] = (float)(std::sin(ph) + 0.4 * std::sin(2.0 * ph) + 0.2 * std::sin(3.0 * ph)) * 0.35f;
                    ph += inc;
                }
            }
            S.phase = std::fmod(ph, TWO_PI);
            // (the cue as made, for the way around the corner and the spaces beside you below)
            const bool altOn = S.altEffect && !lspace && (altG > 0.0f || (S.altWarm && S.altGS > 1e-4f));
            bool spHere = false;   // (sends into a space now or still easing out)
            if (!lspace && !loop) for (int k = 0; k < SP_N; ++k) if (spWet[k] > 0.0f || S.spPrev[k] > 1e-6f) spHere = true;
            if (altOn || spHere) std::memcpy(g_mono, g_inBuf.data[0], sizeof(g_mono));

            // the wall lowpass, on the mono cue before the HRTF (open = 21 kHz: flat to
            // within a fraction of a dB where the cues have their sound)
            {
                const LpCoef k = lp_coef(std::exp2(S.occLf));
                float z1 = S.bqZ1, z2 = S.bqZ2;
                float* x = g_inBuf.data[0];
                for (int n = 0; n < FS; ++n) {
                    const float in = x[n];
                    const float y = k.b0 * in + z1;
                    z1 = k.b1 * in - k.a1 * y + z2;
                    z2 = k.b2 * in - k.a2 * y;
                    x[n] = y;
                }
                S.bqZ1 = z1; S.bqZ2 = z2;
            }

            // per-source fade env declicks activate/deactivate
            float env = S.env;
            const float target = active ? 1.0f : 0.0f;
            const float step = 1.0f / ((loop ? LOOP_FADE : 0.015f) * (float)SR);

            // HRTF binaural for ALL cues (walls + objects); reverb (below) adds the
            // room ambience, sent more strongly the farther the source is.
            IPLBinauralEffectParams p = {};
            p.direction     = dir;
            p.interpolation = IPL_HRTFINTERPOLATION_BILINEAR;
            p.spatialBlend  = 1.0f;
            p.hrtf          = g_hrtf;
            iplBinauralEffectApply(S.effect, &p, &g_inBuf, &g_outBuf);
            // rear darkening: sources BEHIND get low-passed (duller); front stays
            // bright. An exaggerated version of the natural cue, to fight HRTF
            // front/back reversal (ambiguous sources tend to read as "behind").
            // (not the loops: the wall behind has its own pitch, and must sound as loud as
            // the one ahead at the same distance)
            float rear = (dir.z > 0.0f && !loop) ? dir.z : 0.0f;   // 0 = front .. 1 = fully behind
            const float dk = rear * 0.75f;
            // ramped over the block from the last block's values (no steps at its edge)
            const float d0 = S.dryPrev, d1 = S.dryS, s0 = S.sendPrev, s1 = S.sendS;
            const float echoF = loop ? 0.0f : lspace ? 1.0f : radar::echo_share(S.rateDist, echoRef);   // (near: its echoes weaker)
            const float k0 = (env > 0.0005f) ? S.dkPrev : dk, k1 = dk;
            float lpL = S.lpL, lpR = S.lpR;
            for (int n = 0; n < FS; ++n) {
                const float a = (float)(n + 1) / (float)FS;
                const float dryG = d0 + (d1 - d0) * a, sendG = s0 + (s1 - s0) * a, dkn = k0 + (k1 - k0) * a;
                if (env < target)      { env += step; if (env > target) env = target; }
                else if (env > target) { env -= step; if (env < target) env = target; }
                g_env[n] = env;
                float l = g_outBuf.data[0][n] * env;
                float r = g_outBuf.data[1][n] * env;
                g_erIn[n] += g_inBuf.data[0][n] * env * dryG * echoF;   // (the echoes: the direct sound, before the HRTF)
                lpL += 0.12f * (l - lpL);
                lpR += 0.12f * (r - lpR);
                l = l * (1.0f - dkn) + lpL * dkn;
                r = r * (1.0f - dkn) + lpR * dkn;
                mixL[n]     += l * dryG;
                mixR[n]     += r * dryG;
                revSendL[n] += l * sendG;
                revSendR[n] += r * sendG;
            }
            S.env = env;
            S.lpL = lpL; S.lpR = lpR;
            S.dryPrev = d1; S.sendPrev = s1; S.dkPrev = k1;

            // THE SPACES BESIDE YOU: the cue as made (the way from the sound to the mouth is
            // not yours: no wall lowpass) goes into each by its distance to the mouth, with its
            // fade; eased like the other gains
            if (spHere) {
                for (int k = 0; k < SP_N; ++k) {
                    float spT = 0.0f;
                    if (spWet[k] > 0.0f) {
                        const float mdx = sx - spX[k], mdy = sy - spY[k];
                        const float mdz = radar::flatten_z(sz - spZ[k], Z_FLAT);
                        spT = gain * radar::space_send(std::sqrt(mdx * mdx + mdy * mdy + mdz * mdz), spArea[k]);
                    }
                    const float q0 = S.spPrev[k];
                    S.spS[k] += (spT - S.spS[k]) * 0.35f;   // (~50 ms)
                    const float q1 = S.spS[k];
                    S.spPrev[k] = q1;
                    if (q0 <= 1e-6f && q1 <= 1e-6f) continue;
                    float* spi = g_spIn[k];
                    for (int n = 0; n < FS; ++n) {
                        const float a = (float)(n + 1) / (float)FS;
                        spi[n] += g_mono[n] * g_env[n] * (q0 + (q1 - q0) * a);
                    }
                }
            }

            // AROUND THE CORNER: the same cue a second time, from the opening's direction,
            // as loud as its longer way (altLen) allows, duller by the bend. Its echoes count;
            // the reverb already has the sound from the direct part.
            if (altOn) {
                const float aLfT = std::log2(altFc > 100.0f ? altFc : 100.0f);
                const float adx = altX - lx, ady = altY - ly, adz = altZ - lz;
                IPLVector3 adir = world_delta_to_sa(adx, ady, adz);
                if (!S.altWarm) {   // a new way: from silence, at once in its place
                    S.altGS = 0.0f; S.altLf = aLfT; S.altLenS = altLen;
                    S.altDirX = adir.x; S.altDirY = adir.y; S.altDirZ = adir.z;
                    S.altZ1 = S.altZ2 = S.altLpL = S.altLpR = 0.0f;
                    S.altDryPrev = 0.0f; S.altDkPrev = 0.0f;
                    S.altWarm = true;
                } else {
                    S.altLf   += (aLfT - S.altLf) * 0.19f;
                    S.altLenS += (altLen - S.altLenS) * 0.35f;
                    S.altDirX += (adir.x - S.altDirX) * 0.41f;
                    S.altDirY += (adir.y - S.altDirY) * 0.41f;
                    S.altDirZ += (adir.z - S.altDirZ) * 0.41f;
                    adir = normalize_or_front(S.altDirX, S.altDirY, S.altDirZ);
                }
                S.altGS += (altG - S.altGS) * 0.19f;   // (~100 ms in and out)
                float* x = g_inBuf.data[0];
                std::memcpy(x, g_mono, sizeof(g_mono));
                const LpCoef k = lp_coef(std::exp2(S.altLf));
                float z1 = S.altZ1, z2 = S.altZ2;
                for (int n = 0; n < FS; ++n) {
                    const float in = x[n];
                    const float y = k.b0 * in + z1;
                    z1 = k.b1 * in - k.a1 * y + z2;
                    z2 = k.b2 * in - k.a2 * y;
                    x[n] = y;
                }
                S.altZ1 = z1; S.altZ2 = z2;
                IPLBinauralEffectParams ap = {};
                ap.direction     = adir;
                ap.interpolation = IPL_HRTFINTERPOLATION_BILINEAR;
                ap.spatialBlend  = 1.0f;
                ap.hrtf          = g_hrtf;
                iplBinauralEffectApply(S.altEffect, &ap, &g_inBuf, &g_outBuf);
                const float aDryT = gain * radar::attenuation(S.altLenS, false, objRange, objSlope) * S.altGS;
                const float ad0 = S.altDryPrev, ad1 = aDryT;
                const float ark = (adir.z > 0.0f ? adir.z : 0.0f) * 0.75f;
                const float ak0 = S.altDkPrev, ak1 = ark;
                float aL = S.altLpL, aR = S.altLpR;
                for (int n = 0; n < FS; ++n) {
                    const float a = (float)(n + 1) / (float)FS;
                    const float g = ad0 + (ad1 - ad0) * a, dkn = ak0 + (ak1 - ak0) * a;
                    float l = g_outBuf.data[0][n] * g_env[n];
                    float r = g_outBuf.data[1][n] * g_env[n];
                    g_erIn[n] += x[n] * g_env[n] * g * radar::echo_share(S.altLenS, echoRef);
                    aL += 0.12f * (l - aL);
                    aR += 0.12f * (r - aR);
                    l = l * (1.0f - dkn) + aL * dkn;
                    r = r * (1.0f - dkn) + aR * dkn;
                    mixL[n] += l * g;
                    mixR[n] += r * g;
                }
                S.altLpL = aL; S.altLpR = aR;
                S.altDryPrev = ad1; S.altDkPrev = ak1;
                if (altG <= 0.0f && S.altGS <= 1e-4f) S.altWarm = false;   // faded out: gone
            }
        }
        // one-shot bump (2D, dry): a brief non-looping cue, or a generated thud fallback
        {
            std::lock_guard<std::mutex> lk(g_mtx);
            if (g_osCue >= 0 && g_osCue < NUM_CUES) {
                const float* buf = g_cueBuf[g_osCue];
                int len = buf ? g_cueLen[g_osCue]
                              : (g_osCue == 7 ? SWEEP_LEN : (g_osCue == 8 ? CHIME_LEN
                                 : (g_osCue == 9 ? TALK_LEN : THUD_LEN)));
                for (int n = 0; n < FS && g_osPos < len; ++n, ++g_osPos) {
                    float s;
                    if (buf) s = buf[g_osPos] * 0.85f;
                    else if (g_osCue == 9) {
                        // talk fallback: a soft "pop" -- one short note gliding 700 -> 500 Hz
                        // with a touch of 2nd harmonic, quick decay. Lower than the two-note
                        // path-action chime, so the two never sound alike. Level: it had
                        // ~6.5 dB less energy than the chime (0.30, decay 30/s, 0.12 s) and
                        // risked going unheard; now ~2.7 dB below it (0.42, 24/s, 0.15 s).
                        const double t = (double)g_osPos / (double)SR;
                        const double T = (double)TALK_LEN / (double)SR;
                        const double phs = TWO_PI * (700.0 * t - 0.5 * (200.0 / T) * t * t);
                        float e = (float)std::exp(-t * 24.0);
                        if (g_osPos < (int)(0.003 * SR)) e *= (float)g_osPos / (float)(0.003 * SR);
                        s = (float)(std::sin(phs) + 0.25 * std::sin(2.0 * phs)) * 0.42f * e;
                    }
                    else if (g_osCue == 8) {
                        // path-action fallback: two-note chime G5 -> D6, each note with
                        // a fast attack and exponential decay (a "something to do here" ding)
                        const int half = CHIME_LEN * 2 / 5;
                        const bool second = g_osPos >= half;
                        const int  pos = second ? g_osPos - half : g_osPos;
                        const double f = second ? 1174.7 : 784.0;
                        const double t = (double)pos / (double)SR;
                        float e = (float)std::exp(-t * (second ? 14.0 : 22.0));
                        if (pos < (int)(0.004 * SR)) e *= (float)pos / (float)(0.004 * SR);   // de-click attack
                        s = (float)std::sin(TWO_PI * f * t) * 0.35f * e;
                    }
                    else if (g_osCue == 7) {
                        // door/transition fallback: rising chirp 280->720 Hz, half-sine envelope
                        double t = (double)g_osPos / (double)SR;
                        double T = (double)SWEEP_LEN / (double)SR;
                        double phs = TWO_PI * (280.0 * t + 0.5 * (440.0 / T) * t * t);
                        float  e = (float)std::sin(3.14159265 * (double)g_osPos / (double)SWEEP_LEN);
                        s = (float)std::sin(phs) * 0.5f * e;
                    }
                    else { float e = 1.0f - (float)g_osPos / (float)THUD_LEN;
                           s = (float)std::sin(TWO_PI * 140.0 * (double)g_osPos / (double)SR) * e * e * 0.6f; }
                    mixL[n] += s; mixR[n] += s;
                }
                if (g_osPos >= len) g_osCue = -1;
            }
        }
        echo_process(mixL, mixR);   // the walls around you answer
        space_process(mixL, mixR, blx, bly, blz, objRange, objSlope);   // the spaces beside you ring
    }

    room_process(revSendL, revSendR);   // revSend buffers now hold the wet signal
    const float mtarget = front ? 1.0f : 0.0f;
    const float mstep = 1.0f / (MASTER_FADE * (float)SR);
    for (int n = 0; n < FS; ++n) {
        if (g_master < mtarget)      { g_master += mstep; if (g_master > mtarget) g_master = mtarget; }
        else if (g_master > mtarget) { g_master -= mstep; if (g_master < mtarget) g_master = mtarget; }
        float l = (mixL[n] + revSendL[n]) * g_master, r = (mixR[n] + revSendR[n]) * g_master;
        l = radar::soft_limit(l);
        r = radar::soft_limit(r);
        g_block[2 * n]     = l;
        g_block[2 * n + 1] = r;
    }
    g_clock += (unsigned long long)FS;
    g_blockPos = 0;
}

void data_callback(ma_device* /*dev*/, void* out, const void* /*in*/, ma_uint32 frameCount) {
    float* o = (float*)out;
    ma_uint32 done = 0;
    while (done < frameCount) {
        if (g_blockPos >= FS) render_block();
        ma_uint32 take = (ma_uint32)(FS - g_blockPos);
        if (take > frameCount - done) take = frameCount - done;
        std::memcpy(o + done * 2, g_block + g_blockPos * 2, (size_t)take * 2 * sizeof(float));
        g_blockPos += (int)take;
        done += take;
    }
}

} // namespace

extern "C" {

int SA_MaxSources(void) { return MAX_SOURCES; }
const char* SA_Status(void) { return g_status; }

int SA_Init(void) {
    if (g_running) return 1;

    IPLContextSettings cs = {};
    cs.version = STEAMAUDIO_VERSION;
    if (iplContextCreate(&cs, &g_ctx) != IPL_STATUS_SUCCESS) { set_status("iplContextCreate failed"); return 0; }

    IPLHRTFSettings hs = {};
    hs.type   = IPL_HRTFTYPE_DEFAULT;
    hs.volume = 1.0f;
    if (iplHRTFCreate(g_ctx, &g_audio, &hs, &g_hrtf) != IPL_STATUS_SUCCESS) {
        set_status("iplHRTFCreate failed"); SA_Shutdown(); return 0;
    }

    if (iplAudioBufferAllocate(g_ctx, 1, FS, &g_inBuf)  != IPL_STATUS_SUCCESS ||
        iplAudioBufferAllocate(g_ctx, 2, FS, &g_outBuf) != IPL_STATUS_SUCCESS) {
        set_status("iplAudioBufferAllocate failed"); SA_Shutdown(); return 0;
    }

    for (int i = 0; i < MAX_SOURCES; ++i) {
        IPLBinauralEffectSettings es = {};
        es.hrtf = g_hrtf;
        if (iplBinauralEffectCreate(g_ctx, &g_audio, &es, &g_src[i].effect) != IPL_STATUS_SUCCESS) {
            set_status("iplBinauralEffectCreate failed"); SA_Shutdown(); return 0;
        }
    }
    for (int i = 0; i < MAX_SOURCES; ++i) {   // the ways around corners (a failure: none for it)
        IPLBinauralEffectSettings es = {};
        es.hrtf = g_hrtf;
        if (iplBinauralEffectCreate(g_ctx, &g_audio, &es, &g_src[i].altEffect) != IPL_STATUS_SUCCESS) g_src[i].altEffect = nullptr;
        g_src[i].altWarm = false;
    }
    for (int t = 0; t < ER_N; ++t) {   // the echoes' (a failure only costs that echo)
        IPLBinauralEffectSettings es = {};
        es.hrtf = g_hrtf;
        if (iplBinauralEffectCreate(g_ctx, &g_audio, &es, &g_erFx[t]) != IPL_STATUS_SUCCESS) g_erFx[t] = nullptr;
        g_erTap[t].warm = false;
    }
    for (int c = 0; c < op1rev::OUTS; ++c) {   // the reverb's virtual speakers
        IPLBinauralEffectSettings es = {};
        es.hrtf = g_hrtf;
        if (iplBinauralEffectCreate(g_ctx, &g_audio, &es, &g_spkFx[c]) != IPL_STATUS_SUCCESS) g_spkFx[c] = nullptr;
    }
    for (int k = 0; k < SP_N; ++k) {   // the spaces' mouths (a failure: no such space)
        for (int s = 0; s < 2; ++s) {
            IPLBinauralEffectSettings es = {};
            es.hrtf = g_hrtf;
            if (iplBinauralEffectCreate(g_ctx, &g_audio, &es, &g_spFx[k][s]) != IPL_STATUS_SUCCESS) g_spFx[k][s] = nullptr;
        }
        g_sp[k].ready = false; g_sp[k].out = 0.0f; g_sp[k].energy = 0.0;
    }

    ma_device_config cfg = ma_device_config_init(ma_device_type_playback);
    cfg.playback.format   = ma_format_f32;
    cfg.playback.channels = 2;
    cfg.sampleRate        = SR;
    cfg.dataCallback      = data_callback;
    if (ma_device_init(NULL, &cfg, &g_device) != MA_SUCCESS) {
        set_status("ma_device_init failed"); SA_Shutdown(); return 0;
    }
    g_deviceOk = true;

    g_running = true;
    if (ma_device_start(&g_device) != MA_SUCCESS) {
        g_running = false; set_status("ma_device_start failed"); SA_Shutdown(); return 0;
    }

    set_status("ok");
    return 1;
}

void SA_Shutdown(void) {
    g_running = false;
    if (g_deviceOk) { ma_device_uninit(&g_device); g_deviceOk = false; }
    for (int i = 0; i < MAX_SOURCES; ++i) {
        if (g_src[i].effect) { iplBinauralEffectRelease(&g_src[i].effect); g_src[i].effect = nullptr; }
        g_src[i].active = false;
        g_src[i].env = 0.0f;
        g_src[i].warm = false; g_src[i].cyclePos = -1; g_src[i].pingLen = 0; g_src[i].pingCue = -1; g_src[i].loopPos = -1;
        g_src[i].dryPrev = 0.0f; g_src[i].sendPrev = 0.0f;
        g_src[i].occG = 1.0f; g_src[i].occFc = 21000.0f; g_src[i].bqZ1 = 0.0f; g_src[i].bqZ2 = 0.0f;
        if (g_src[i].altEffect) { iplBinauralEffectRelease(&g_src[i].altEffect); g_src[i].altEffect = nullptr; }
        g_src[i].altG = 0.0f; g_src[i].altWarm = false;
    }
    g_roomsReady = false;   // a new start sets the rooms up afresh
    for (int c = 0; c < op1rev::OUTS; ++c) {
        if (g_spkFx[c]) { iplBinauralEffectRelease(&g_spkFx[c]); g_spkFx[c] = nullptr; }
    }
    for (int k = 0; k < SP_N; ++k) {   // the spaces: off, set up afresh on a new start
        for (int s = 0; s < 2; ++s) {
            if (g_spFx[k][s]) { iplBinauralEffectRelease(&g_spFx[k][s]); g_spFx[k][s] = nullptr; }
        }
        g_sp[k].ready = false; g_sp[k].out = 0.0f; g_sp[k].energy = 0.0;
        g_spWant[k].wet = 0.0f;
    }
    for (int i = 0; i < MAX_SOURCES; ++i) { for (int k = 0; k < SP_N; ++k) { g_src[i].spS[k] = 0.0f; g_src[i].spPrev[k] = 0.0f; } }
    for (int t = 0; t < ER_N; ++t) {
        if (g_erFx[t]) { iplBinauralEffectRelease(&g_erFx[t]); g_erFx[t] = nullptr; }
        g_erTap[t].warm = false;
        g_erWant[t].gain = 0.0f;
    }
    for (int i = 0; i < NUM_CUES; ++i) { delete[] g_cueBuf[i]; g_cueBuf[i] = nullptr; g_cueLen[i] = 0; g_cueLoop[i] = false; }
    g_osCue = -1; g_osPos = 0;
    if (g_inBuf.data)  { iplAudioBufferFree(g_ctx, &g_inBuf);  g_inBuf  = {}; }
    if (g_outBuf.data) { iplAudioBufferFree(g_ctx, &g_outBuf); g_outBuf = {}; }
    if (g_hrtf) { iplHRTFRelease(&g_hrtf); g_hrtf = nullptr; }
    if (g_ctx)  { iplContextRelease(&g_ctx); g_ctx = nullptr; }
    set_status("shut down");
}

void SA_SetListener(float x, float y, float z) {
    std::lock_guard<std::mutex> lk(g_mtx);
    g_lx = x; g_ly = y; g_lz = z;
}

void SA_SetRanges(float objRange, float wallRange, float objSlopeDb, float wallSlopeDb) {
    std::lock_guard<std::mutex> lk(g_mtx);
    if (objRange >= 100.0f && objRange <= 20000.0f) g_objRange = objRange;
    if (wallRange >= 50.0f && wallRange <= 5000.0f) g_wallRange = wallRange;
    if (objSlopeDb >= 3.0f && objSlopeDb <= 20.0f) g_objSlope = objSlopeDb;
    if (wallSlopeDb >= 3.0f && wallSlopeDb <= 20.0f) g_wallSlope = wallSlopeDb;
}

void SA_SetRoom(int r, float rtLow, float rtMid, float rtHigh, float preDelayMs, float size, float hiCut,
                float wet, float weight, float flat) {
    if (r < 0 || r >= ROOM_N) return;
    op1rev::Params p;
    p.rtLow = rtLow; p.rtMid = rtMid; p.rtHigh = rtHigh; p.preDelayMs = preDelayMs; p.size = size; p.hiCut = hiCut;
    p.clamp();
    if (!(wet == wet) || wet < 0.0f) wet = 0.0f;
    if (wet > 4.0f) wet = 4.0f;
    if (!(weight == weight) || weight < 0.0f) weight = 0.0f;
    if (weight > 1.0f) weight = 1.0f;
    std::lock_guard<std::mutex> lk(g_mtx);
    g_roomWant[r] = { p, wet, weight };
    g_sendFlat = flat >= 0.5f;
}

void SA_SetReverb(float rtLow, float rtHigh, float preDelayMs, float size, float hiCut, float wet) {
    SA_SetRoom(0, rtLow, 0.5f * (rtLow + rtHigh), rtHigh, preDelayMs, size, hiCut, wet, 1.0f, 0.0f);
    SA_SetRoom(1, rtLow, 0.5f * (rtLow + rtHigh), rtHigh, preDelayMs, size, hiCut, wet, 0.0f, 0.0f);
}

void SA_SetSendFalloff(float refUnits, float slopeDb) {
    if (!(refUnits == refUnits) || refUnits < 0.0f) refUnits = 0.0f;
    if (!(slopeDb == slopeDb) || slopeDb < 0.0f) slopeDb = 0.0f;
    if (slopeDb > 20.0f) slopeDb = 20.0f;
    std::lock_guard<std::mutex> lk(g_mtx);
    g_sendRef = refUnits; g_sendSlope = slopeDb;
}

float SA_RoomEnergy(float rtMid, float size) {
    return REV_CAL * REV_CAL * op1rev::energy(rtMid, size);
}

void SA_SetRoomWalls(float front, float right, float back, float left, float base, float echoRef, float lean) {
    float v[4] = { front, right, back, left };
    for (float& x : v) { if (!(x == x) || x < 0.0f) x = 0.0f; if (x > 1.0f) x = 1.0f; }
    if (!(base == base) || base <= 0.0f) base = 0.35f;
    if (base < 0.05f) base = 0.05f; else if (base > 1.0f) base = 1.0f;
    std::lock_guard<std::mutex> lk(g_mtx);
    for (int w = 0; w < 4; ++w) g_wallsWant[w] = v[w];
    g_wallsBase = base;
    if (echoRef == echoRef && echoRef > 0.0f) g_echoRef = echoRef < 50.0f ? 50.0f : (echoRef > 4000.0f ? 4000.0f : echoRef);
    g_wallsLean = (lean == lean && lean > 0.0f) ? (lean > 3.0f ? 3.0f : lean) : 0.5f;
}

void SA_SetRoomTilt(float tilt) {
    if (!(tilt == tilt)) tilt = 0.0f;
    if (tilt < -1.0f) tilt = -1.0f; else if (tilt > 1.0f) tilt = 1.0f;
    SA_SetRoomWalls(0.3f, 0.3f + 0.3f * tilt, 0.3f, 0.3f - 0.3f * tilt, 0.35f, 0.0f, 0.5f);
}

int SA_EchoCount(void) { return ER_N; }

void SA_SetEcho(int i, float dirX, float dirY, float dirZ, float delayMs, float gain, float cutoffHz) {
    if (i < 0 || i >= ER_N) return;
    if (!(gain == gain) || gain < 0.0f) gain = 0.0f;
    if (gain > 2.0f) gain = 2.0f;
    if (!(delayMs == delayMs) || delayMs < 0.0f) delayMs = 0.0f;
    if (delayMs > 300.0f) delayMs = 300.0f;
    if (!(dirX == dirX)) dirX = 0.0f;
    if (!(dirY == dirY)) dirY = 0.0f;
    if (!(dirZ == dirZ)) dirZ = 0.0f;
    std::lock_guard<std::mutex> lk(g_mtx);
    g_erWant[i] = { dirX, dirY, dirZ, delayMs, gain, cutoffHz };
}

int SA_SpaceCount(void) { return SP_N; }

void SA_SetSpace(int i, float x, float y, float z, float halfWidth, float mouthArea,
                 float rtLow, float rtMid, float rtHigh, float preDelayMs, float size, float hiCut, float wet,
                 float flutterMs, float flutterFb, float flutterGain, float flutterFc) {
    if (i < 0 || i >= SP_N) return;
    auto fin = [](float v, float def) { return (v == v) ? v : def; };
    SpaceWant w;
    w.x = fin(x, 0.0f); w.y = fin(y, 0.0f); w.z = fin(z, 0.0f);
    w.half = fin(halfWidth, 100.0f);
    if (w.half < 10.0f) w.half = 10.0f; else if (w.half > 2000.0f) w.half = 2000.0f;
    w.area = fin(mouthArea, 0.0f);
    if (w.area < 0.0f) w.area = 0.0f; else if (w.area > 4.0e6f) w.area = 4.0e6f;
    w.p.rtLow = rtLow; w.p.rtMid = rtMid; w.p.rtHigh = rtHigh; w.p.preDelayMs = preDelayMs;
    w.p.size = size; w.p.hiCut = hiCut;
    w.p.clamp();
    w.wet = fin(wet, 0.0f);
    if (w.wet < 0.0f) w.wet = 0.0f; else if (w.wet > 8.0f) w.wet = 8.0f;
    if (!(x == x) || !(y == y) || !(z == z)) w.wet = 0.0f;   // (no place: off)
    w.flMs = fin(flutterMs, 0.0f);
    if (w.flMs < 0.0f) w.flMs = 0.0f; else if (w.flMs > 160.0f) w.flMs = 160.0f;
    w.flFb = fin(flutterFb, 0.0f);
    if (w.flFb < 0.0f) w.flFb = 0.0f; else if (w.flFb > 0.95f) w.flFb = 0.95f;
    w.flGain = fin(flutterGain, 0.0f);
    if (w.flGain < 0.0f) w.flGain = 0.0f; else if (w.flGain > 4.0f) w.flGain = 4.0f;
    w.flFc = fin(flutterFc, 6000.0f);
    std::lock_guard<std::mutex> lk(g_mtx);
    if (w.wet <= 0.0f) {   // off: keep its place (it fades out where it is)
        g_spWant[i].wet = 0.0f;
        return;
    }
    g_spWant[i] = w;
}

void SA_SetSourcePath(int id, float x, float y, float z, float pathLen, float gain, float cutoffHz) {
    if (id < 0 || id >= MAX_SOURCES) return;
    if (!(gain == gain) || gain < 0.0f) gain = 0.0f;
    if (gain > 1.0f) gain = 1.0f;
    if (!(pathLen == pathLen) || pathLen < 0.0f) pathLen = 0.0f;
    if (!(cutoffHz == cutoffHz)) cutoffHz = 21000.0f;
    if (cutoffHz < 200.0f) cutoffHz = 200.0f; else if (cutoffHz > 21000.0f) cutoffHz = 21000.0f;
    if (!(x == x) || !(y == y) || !(z == z)) gain = 0.0f;
    std::lock_guard<std::mutex> lk(g_mtx);
    Source& S = g_src[id];
    S.altX = x; S.altY = y; S.altZ = z; S.altLen = pathLen; S.altG = gain; S.altFc = cutoffHz;
}

void SA_SetOcclusion(int id, float gain, float cutoffHz) {
    if (id < 0 || id >= MAX_SOURCES) return;
    if (!(gain == gain)) gain = 1.0f;
    if (!(cutoffHz == cutoffHz)) cutoffHz = 21000.0f;
    if (gain < 0.05f) gain = 0.05f; else if (gain > 1.0f) gain = 1.0f;
    if (cutoffHz < 200.0f) cutoffHz = 200.0f; else if (cutoffHz > 21000.0f) cutoffHz = 21000.0f;
    std::lock_guard<std::mutex> lk(g_mtx);
    g_src[id].occG = gain;
    g_src[id].occFc = cutoffHz;
}

void SA_SetPings(int id, float farUnits, float slowest) {
    if (id < 0 || id >= MAX_SOURCES) return;
    const bool on = farUnits > 0.0f && slowest > 0.0f;   // (NaN: off)
    std::lock_guard<std::mutex> lk(g_mtx);
    g_src[id].pingFar  = on ? (farUnits < 200.0f ? 200.0f : farUnits) : 0.0f;
    g_src[id].pingSlow = on ? (slowest < 0.3f ? 0.3f : slowest > 10.0f ? 10.0f : slowest) : 0.0f;
}

void SA_PingNow(int id) {
    if (id < 0 || id >= MAX_SOURCES) return;
    std::lock_guard<std::mutex> lk(g_mtx);
    if (g_src[id].active) g_src[id].pingNow = true;
}

void SA_SetSource(int id, int active, float x, float y, float z, int cueType) {
    if (id < 0 || id >= MAX_SOURCES) return;
    std::lock_guard<std::mutex> lk(g_mtx);
    if (!active) {
        // off: it fades out where it is and as what it is (the callers pass zeros: a wall's
        // loop would break off, turned into the chest's cue at the world's origin)
        g_src[id].active = false;
        // a freed slot starts open: the next object in it is no wall's
        g_src[id].occG = 1.0f;
        g_src[id].occFc = 21000.0f;
        g_src[id].altG = 0.0f;   // (nor goes round a corner)
        g_src[id].pingFar = 0.0f; g_src[id].pingSlow = 0.0f;   // (and pings as the radar's do)
        g_src[id].pingNow = false;
        return;
    }
    g_src[id].active = true;
    g_src[id].listenerSpace = false;
    g_src[id].ping = true;                            // all cues ping, the rate encodes distance (a loop runs on)
    g_src[id].gain = is_wall(cueType) ? 0.55f : 0.7f;
    g_src[id].cueType = cueType;
    g_src[id].x = x; g_src[id].y = y; g_src[id].z = z;
}

int SA_LoadCue(int cueType, const char* path, float targetLufs, float pitch, int loop, SA_CueInfo* info) {
    static_assert(SR == cue::RATE, "CueLevel.h's K-weighting is for the shim's rate");
    if (info) *info = SA_CueInfo{ 0.0f, 0.0f, -200.0f, 0.0f };
    if (cueType < 0 || cueType >= NUM_CUES || !path) return 0;
    // miniaudio decodes WAV / FLAC / MP3 (built-in) -> mono f32 at our sample rate. PITCHED: at
    // the rate / pitch instead, played as if it were ours -- 2 = twice as fast, an octave up
    // (its resampler filters what would fold back). So each wall's loop is leveled at its own
    // pitch: the ear is not equally sensitive to all four.
    if (!(pitch == pitch) || pitch <= 0.0f) pitch = 1.0f;
    if (pitch < 0.25f) pitch = 0.25f; else if (pitch > 4.0f) pitch = 4.0f;
    ma_decoder_config cfg = ma_decoder_config_init(ma_format_f32, 1, (ma_uint32)((double)SR / pitch + 0.5));
    ma_decoder dec;
    if (ma_decoder_init_file(path, &cfg, &dec) != MA_SUCCESS) return 0;
    std::vector<float> samples;
    samples.reserve(SR);
    float tmp[4096];
    for (;;) {
        ma_uint64 got = 0;
        if (ma_decoder_read_pcm_frames(&dec, tmp, 4096, &got) != MA_SUCCESS) break;
        if (got == 0) break;
        samples.insert(samples.end(), tmp, tmp + (size_t)got);
        if (samples.size() > (size_t)SR * 10) break;   // cap a cue at 10 seconds
    }
    ma_decoder_uninit(&dec);
    if (samples.empty()) return 0;
    const size_t fileLen = samples.size();
    // THE SILENCE AFTER THE SOUND goes (2026-12-16, CueLevel.h): a cue never starts again
    // before its end, and the files' second of silence held passages, buildings and shops
    // at their slowest ping whatever the distance. 60 dB under the peak is no sound any more.
    size_t len = cue::sound_end(samples.data(), fileLen, -60.0f, (size_t)(0.02 * SR));
    if (loop) len = cue::make_loop(samples.data(), len, (size_t)(LOOP_XF * SR));
    samples.resize(len);
    if (!loop) cue::fade_out(samples.data(), len, (size_t)(0.002 * SR));
    float peak = 0.0f;
    for (size_t k = 0; k < samples.size(); ++k) { float a = std::fabs(samples[k]); if (a > peak) peak = a; }
    const double lufs = cue::max_momentary(samples.data(), len);
    float sc = 1.0f;
    if (targetLufs == targetLufs) {
        // THE OBJECTS BY THEIR LOUDNESS (2026-12-16, CueLevel.h): with the same peak the
        // passage's short hit sounded 4.2 dB under the chest's longer sound and was heard
        // ~30 % less far; main.lua gives each category its level. Peaks up to CUE_MAX_PEAK
        // (the output's soft limit takes a near one's few overs: 1.3 ms the building's at 1.1 m).
        sc = cue::level_gain(lufs, peak, targetLufs, CUE_MAX_PEAK);
    } else if (peak > 1e-4f) {
        sc = 0.9f / peak;   // the one-shots (bump, door, ...): a peak of 0.9, as always
    }
    for (size_t k = 0; k < samples.size(); ++k) samples[k] *= sc;
    if (info) {
        info->seconds = (float)len / (float)SR;
        info->fileSeconds = (float)fileLen / (float)SR * pitch;   // (as the file plays unpitched)
        info->lufs = (float)lufs;
        info->gainDb = sc > 0.0f ? 20.0f * std::log10(sc) : 0.0f;
    }
    float* buf = new float[samples.size()];
    std::memcpy(buf, samples.data(), samples.size() * sizeof(float));
    {
        std::lock_guard<std::mutex> lk(g_mtx);
        delete[] g_cueBuf[cueType];
        g_cueBuf[cueType] = buf;
        g_cueLen[cueType] = (int)samples.size();
        g_cueLoop[cueType] = (loop != 0);
    }
    return 1;
}

void SA_PlayCue(int cueType) {
    std::lock_guard<std::mutex> lk(g_mtx);
    g_osCue = cueType; g_osPos = 0;
}

void SA_TestTone(int dir) {
    std::lock_guard<std::mutex> lk(g_mtx);
    Source& s = g_src[0];
    if (dir == 4) { s.active = false; return; }
    s.active = true;
    s.listenerSpace = true;
    s.ping = false;   // continuous tone for HRTF debugging
    switch (dir) {
        case 0: s.x =  1; s.y = 0; s.z =  0; break;  // right
        case 1: s.x = -1; s.y = 0; s.z =  0; break;  // left
        case 2: s.x =  0; s.y = 0; s.z = -1; break;  // front
        case 3: s.x =  0; s.y = 0; s.z =  1; break;  // back
        default: s.x = 0; s.y = 0; s.z = -1; break;
    }
}

} // extern "C"
