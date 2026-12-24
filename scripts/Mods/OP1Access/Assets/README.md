# OP1Access — custom radar cue sounds

Drop your own sounds in this folder to replace the built-in beeps for each radar
category. They play at the radar's distance-driven ping rate and are spatialized in
3D (direction + distance) — only the *sound* changes, the behavior stays the same. The
walls are the exception: their sound runs on without a break (see "The wall sound").

## Filenames (one per category, pick an extension below)

    chest      treasure chests
    exit       area exits / transitions
    npc        NPCs
    building   building entrances
    shop       shops
    marker     the markers of the map: save points, story spots, boss fights, marked people,
               hidden items, the exit toward the objective (the last three on top of their
               own sound), and the guide (Shift + Backspace) to any of them
    wall       wall radar (the walls ahead, behind and to both sides)
    bump       plays once when you walk INTO a wall (a built-in thud is used if absent)
    door       plays once when you pass through a door / area transition (built-in
               rising chirp if absent)

## Formats (the extension)

    .flac   lossless, compressed, small   (recommended)
    .mp3    lossy, smallest
    .wav    uncompressed, large

If several exist for one category, the first found wins (flac, then mp3, then wav).
Example: `chest.flac`, `npc.mp3`, `wall.wav`.

## The wall sound

One file for all four sides, played as an endless loop while there is a wall within 4.5 m:

- The mod plays it at another pitch on each side: ahead the highest (+9 semitones), right
  (+3), left (-3), behind the lowest (-9). A sound of middling pitch leaves room both ways.
- It gets louder the nearer the wall is. Nothing else changes with the distance.
- Its level is set far below all the other sounds, whatever the file's own level.
- It plays without reverb.
- Best is an even sound of a few seconds with no clear beginning or end: hum, wind, noise.
  You don't have to cut it to loop: the mod blends its last 0.2 seconds into its first.

## Tips

- Short blips (~50–300 ms) give the strongest distance-via-rate cue. Longer sounds work
  fine too — a cue never repeats faster than it can fully play, so it won't clip; within
  1.8 m its repeats sit back-to-back, and the farther you are the longer the pause between
  them, up to one ping in 1.5 s.
- Make categories sound DISTINCT (different timbre/pitch) so they're easy to tell apart.
- Mono or stereo both work (downmixed to mono, then spatialized).
- The level is up to the mod: it brings every object sound to the same loudness (chests,
  exits, buildings, shops and markers alike, people about 11 dB under them, but with the
  guide as loud as the others as far as their file allows), measured over the loudest
  400 ms the way loudness meters do (EBU R128 momentary loudness), so a short sound plays as
  loud as a long one. The walls get their own, much quieter level; the other sounds (bump,
  door, ...) get the same peak.
- Silence at the end of a file is cut off (everything 60 dB under its peak), so it doesn't
  slow the pings down: a sound never repeats before it has ended.
- Files are loaded once at startup. After adding or changing files, restart the game. To hear
  them, open *Learn game sounds*, the last category of the game's settings (or press F2 in the
  title menu or while exploring): it plays every sound as the radar does.
