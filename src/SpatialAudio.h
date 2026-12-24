#pragma once
// C API for the OP1Access spatial-audio module: Steam Audio (phonon) HRTF binaural
// rendering + miniaudio device output. Each "source" is a positioned beacon; the
// listener is the player. Orientation is screen-fixed (the overworld camera does
// not rotate), so world deltas map to a constant listener frame. Phase 4 / Pillar A.
#ifdef __cplusplus
extern "C" {
#endif

// Initialize the audio device + Steam Audio. Returns 1 on success, 0 on failure
// (call SA_Status for a message). Safe to call once; re-calling while running is a
// no-op that returns 1.
int  SA_Init(void);

// Stop + tear everything down. Safe to call repeatedly.
void SA_Shutdown(void);

// Set the listener (player) world position. Cheap; call every frame.
void SA_SetListener(float x, float y, float z);

// Audible ranges in world units: objects fade from loud to silent over objRange, walls
// (cueType 5, 10..12) over wallRange, and the ping rate spans the same distances. Defaults 1500
// and 450; values out of bounds are ignored. The slopes: how many dB quieter per doubling
// of the distance (3..20; 6 = a point source in air, the default; <= 0 keeps it).
void SA_SetRanges(float objRange, float wallRange, float objSlopeDb, float wallSlopeDb);

// Set/update beacon source `id` (0..SA_MaxSources-1). active=0 silences it (it fades out
// where it is, whatever the rest says) and resets its occlusion to open and its pings
// (SA_SetPings) to the radar's. (x,y,z) is a world
// position; direction + distance are derived vs the listener. cueType selects the category's
// cue: 0 chest, 1 exit, 2 npc, 3 building, 4 shop, 5 the wall ahead, 10 to the right, 11
// behind, 12 to the left.
void SA_SetSource(int id, int active, float x, float y, float z, int cueType);

// How fast source `id` pings: like every object of the radar the faster the nearer, but its
// slowest pace, one ping in `slowest` seconds, comes at farUnits already (the radar's: 1.5 s
// at the edge of its range). For the one sound the guide leads you by: you steer by its
// pings, so there must be enough of them. 0, 0: the radar's.
void SA_SetPings(int id, float farUnits, float slowest);

// Source `id`, switched on already, pings at once. By itself a source begins in the silent gap
// before a ping (each slot elsewhere, so the radar's never all sound together) -- up to 1.5 s
// that a key pressed to hear a sound (the list of the mod's sounds) cannot wait. A ping that is
// playing plays to its end, the next then comes in its own time.
void SA_PingNow(int id);

// THE ROOMS (2026-11-29). Room r (0: where you are / outdoors, 1: a house beyond a door)
// decays in rtLow / rtMid / rtHigh seconds (below ~250 Hz / ~1 kHz / above ~4 kHz; 0.1..9),
// starts preDelayMs after the sound (0..300), has the size (0.2..2.2: scales the delay
// lines), an output lowpass (Hz, 0 = none), the level wet (0..4; 1.0 = as loud as the fixed
// reverb before) and takes weight (0..1) of the input. Decay, pre-delay and lowpass change
// live; a new size sets a fresh network up and hands over in 80 ms while the old tail rings
// out. Out-of-range values are clamped. flat (>= 0.5): every source sends the same to the
// reverb, whatever its distance -- wet then is the room's own level (main.lua sets it by
// the critical distance); else the send rises with the distance (the first versions).
void SA_SetRoom(int r, float rtLow, float rtMid, float rtHigh, float preDelayMs, float size, float hiCut,
                float wet, float weight, float flat);
// The reverb's energy for a unit impulse at wet 1 (REV_CAL included) with this mid decay and
// size: main.lua's critical distance sets the level from it.
float SA_RoomEnergy(float rtMid, float size);
// With the flat send: a sound's share of the reverb falls slopeDb per doubling of its
// distance beyond refUnits (outdoors, where the reverberant field is local); 0 = none.
void SA_SetSendFalloff(float refUnits, float slopeDb);
// The first version's call: room 0 alone (rtMid between the two), room 1 off.
void SA_SetReverb(float rtLow, float rtHigh, float preDelayMs, float size, float hiCut, float wet);

// The walls around the listener (0 = open .. 1 = right beside you) in front, right, behind
// and left: the reverb's four virtual speakers come louder from where the walls are; base
// (0.05..1, <= 0: 0.35) is every speaker's share regardless -- less outdoors. echoRef: how
// far the walls around stand (units; <= 0 keeps it): a sound's share of the echoes is
// d / (d + 2 echoRef), near things' echoes weaker. lean: what the walls' closeness adds to
// a speaker's share (0..3, <= 0: 0.5).
void SA_SetRoomWalls(float front, float right, float back, float left, float base, float echoRef, float lean);
// The first version's call: more of the tail from one side (-1 left .. +1 right).
void SA_SetRoomTilt(float tilt);

// The walls around the listener (2026-11-29): early reflection `i` (0..SA_EchoCount()-1:
// 0-15 around, 16 the floor, 17 the ceiling, 18-25 flutter) comes from the world direction (dirX, dirY,
// dirZ) delayMs after each sound's direct sound (there and back), at gain (0..2; 0 =
// none), lowpassed at cutoffHz (its material). Every sound feeds the echoes; delays glide.
void SA_SetEcho(int i, float dirX, float dirY, float dirZ, float delayMs, float gain, float cutoffHz);
int  SA_EchoCount(void);

// A SPACE BESIDE YOU (2026-12-04): an alley, an arch, a side chamber you are not in rings
// too -- the sounds near its mouth go into it, its reverb comes back out of the mouth.
// Space i (0..SA_SpaceCount()-1): its mouth's middle at world (x, y, z), halfWidth (units)
// across, mouthArea (units^2: how much of a sound near it gets in, RadarLaw.h space_send);
// the reverb inside as SA_SetRoom (rtLow/Mid/High s, preDelayMs, size, hiCut) at wet -- its
// level as heard inside it, per unit of power going in; a flutter between its walls:
// flutterMs the way across and back (0 = none), flutterFb what one round trip keeps
// (0..0.95), flutterGain its level, flutterFc its lowpass (Hz). Heard from the mouth (its
// two edges, by the HRTF), quieter the farther you are from it. wet <= 0: off (it fades
// out). A new size sets its network up afresh after a short fade.
void SA_SetSpace(int i, float x, float y, float z, float halfWidth, float mouthArea,
                 float rtLow, float rtMid, float rtHigh, float preDelayMs, float size, float hiCut, float wet,
                 float flutterMs, float flutterFb, float flutterGain, float flutterFc);
int  SA_SpaceCount(void);

// Source `id` also reaches the listener around a corner (2026-11-29): through the opening
// at world (x, y, z), pathLen long in all (its loudness: the distance law over that), at
// gain (0..1; 0 = no such way) and lowpassed at cutoffHz (the bend). Rendered as a second
// HRTF voice of the same pings, eased in and out; off again when the source is.
void SA_SetSourcePath(int id, float x, float y, float z, float pathLen, float gain, float cutoffHz);

// An obstacle between source `id` and the listener (2026-11-29): its direct sound scaled
// by gain (0.05..1) and lowpassed at cutoffHz (200..21000; 21000 = open), both eased over
// ~100 ms. Its reverb send stays. Open again when the source is switched off.
void SA_SetOcclusion(int id, float gain, float cutoffHz);

// Load a custom cue sound for a category (cueType 0..14) from a file. Format is
// auto-detected: WAV, FLAC, or MP3 (FLAC/MP3 keep files small). Decoded to mono at
// the engine rate and played per ping in place of the generated tone. The silence after
// the sound is cut off; with targetLufs (a number) the cue is leveled to that loudness
// (its loudest 400 ms, K-weighted), with NaN to a peak of 0.9 (CueLevel.h). pitch: played
// that much faster (2 = an octave up; 0.25..4, <= 0: 1). loop: no pings -- it runs on without
// an end while its source is on, its own end blended into its beginning, dry (no reverb, no
// echoes), and only its loudness tells the distance. Returns 1 on success, 0 if the file is
// missing or cannot be decoded; info (may be null) says what was done.
typedef struct SA_CueInfo {
    float seconds;      // the cue's length now (the sound)
    float fileSeconds;  // the file's length
    float lufs;         // the sound's loudness as in the file (its loudest 400 ms)
    float gainDb;       // the gain it got
} SA_CueInfo;
int  SA_LoadCue(int cueType, const char* path, float targetLufs, float pitch, int loop, SA_CueInfo* info);

// Play a cue once (non-looping, 2D / centred), e.g. a wall-bump. If that cueType has
// no loaded buffer, a generated fallback is played instead (6 bump: thud, 7 door:
// rising chirp, 8 path action available: two-note chime).
void SA_PlayCue(int cueType);

// Quick isolation test independent of game data: play one continuous tone at a
// fixed listener-relative direction. dir: 0=right 1=left 2=front 3=back 4=off.
void SA_TestTone(int dir);

// Number of source slots.
int  SA_MaxSources(void);

// Last status / error message (never NULL).
const char* SA_Status(void);

#ifdef __cplusplus
}
#endif
