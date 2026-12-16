# OP1Access — custom radar cue sounds

Drop your own sounds in this folder to replace the built-in beeps for each radar
category. They play at the radar's distance-driven ping rate and are spatialized in
3D (direction + distance) — only the *sound* changes, the behavior stays the same.

## Filenames (one per category, pick an extension below)

    chest      treasure chests
    exit       area exits / transitions
    npc        NPCs
    building   building entrances
    shop       shops
    wall       wall radar (the obstacle ahead or to the side)
    bump       plays once when you walk INTO a wall (a built-in thud is used if absent)
    door       plays once when you pass through a door / area transition (built-in
               rising chirp if absent)

## Formats (the extension)

    .flac   lossless, compressed, small   (recommended)
    .mp3    lossy, smallest
    .wav    uncompressed, large

If several exist for one category, the first found wins (flac, then mp3, then wav).
Example: `chest.flac`, `npc.mp3`, `wall.wav`.

## Tips

- Short blips (~50–300 ms) give the strongest distance-via-rate cue. Longer sounds work
  fine too — a cue never repeats faster than it can fully play, so it won't clip; up close
  its repeats just sit back-to-back and distance shows through volume + reverb.
- Make categories sound DISTINCT (different timbre/pitch) so they're easy to tell apart.
- Mono or stereo both work (downmixed to mono, then spatialized).
- The level is up to the mod: it brings every object sound to the same loudness (chests,
  exits, buildings and shops alike, people about 11 dB under them), measured over the
  loudest 400 ms the way loudness meters do (EBU R128 momentary loudness), so a short sound
  plays as loud as a long one. The other sounds (wall, bump, door, ...) get the same peak.
- Silence at the end of a file is cut off (everything 60 dB under its peak), so it doesn't
  slow the pings down: a sound never repeats before it has ended.
- Files are loaded once at startup. After adding or changing files, restart the game.
