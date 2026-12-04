# The walker's router without the game

When the walker says "not reachable" somewhere you can't get to yourself (a player's
report, a save in another chapter), the router can run on that level's own collision,
outside the game: the same search code, cut from `main.lua`, with the traces answered from
the level's files. It found the Mountain Pass bug of 0.1.0 (2026-11-24): the search failed
there just as in the player's log (pops 976 against 843, ledges 226 against 202), and the
one step at fault showed up (an invisible bridge deck, see `nav_ground` in `main.lua`).

## 1. The level's collision

Extract the area level as for `scripts/level-dump.py` (both files, repak from `tools\`):

    tools\repak\repak.exe unpack -q -o <out> -i Octopath_Traveler/Content/Level/Area/Mount/F_Mount_1_1.umap
        -i Octopath_Traveler/Content/Level/Area/Mount/F_Mount_1_1.uexp "<game>\...\Paks\Octopath_Traveler-WindowsNoEditor.pak"

Then build its collision:

    python -I -X utf8 scripts\level-collision.py <out>\...\F_Mount_1_1.umap "<pak>" <dir>\F_Mount_1_1.lua

It extracts the meshes and Blueprints the level uses into `<dir>\assets` (the first run
also lists the pak, about a minute) and writes every solid as convex planes: the ground
and cliff meshes' convex collision, every other mesh's simple collision (boxes, convexes),
the KSMapEditor fence boxes along terrace edges, and the blocking volumes. The file is game
data: keep it out of the repository.

## 2. A search

    build\shim\lua.exe scripts\router-sim\route.lua scripts\Mods\OP1Access\Scripts\main.lua
        <dir>\F_Mount_1_1.lua <sx> <sy> <sfloor> <tx> <ty> <tfloor> [path] [norise] [noch0fences] [verbose]

- Positions come from the session log: `WALLTICK ... pos=(x,y)` every 2 s, `EXIT goal`
  lines, targets' `REACH ... dz=`. A floor is a number, `top` (the highest floor there)
  or `under<z>` (the first floor below z, for a spot under a cliff or a bridge).
- The output line has the numbers of the game's `ROUTE fail` / `ROUTE ok` lines; `path`
  prints the route's cells with their floors, `verbose` the router's own log lines.
- `norise` switches the ledge rule (`NV.rise_ok`) off, `noch0fences` lets channel 0 miss
  the fence boxes: to see which rule a failure hangs on.
- `exitbox=cx,cy,w,h[,fx,fy]` adds another exit's trigger box the route keeps out of, as
  in the game (`NV.route_exit_boxes`): the numbers of an `EXIT goal` line ("box (cx,cy) wxh"),
  the forward vector `fx,fy` 1,0 unless given. Repeat it for more exits. Example, the North
  S'warkii Trail (2026-11-25): from (-2745,2178) to the Western Trail's exit at (-1500,-5150)
  the route went through the town's box; with `exitbox=-4000,2700,100,500` it takes another
  way, 1343 from that box at its closest.

Example (the Mountain Pass, from the Cobbleston entrance to the Brigands' Den exit):

    (-2061,-3301) floor 101 -> (4600,2340) floor 2001: found pops=1653 ledges=126 ...
    (0.1.0's main.lua: NOT reachable pops=976 ledges=226 no-room=635 ...)

## What it models, and what not

- Channel 0 (the router's floor and wall traces) sees the meshes and the fence boxes, not
  the blocking volumes; the capsule's profile (`NV_TRACE`) sees everything. A trace that
  starts inside a solid hits at 0, as in the game.
- Only the search: no walking, no people, no doors, no walls learned from bumps, no
  battles. The area box comes from the level's own extent, not from the field objects.
- The router is cut from `main.lua` at the same markers as the mock router tests; when
  one moves, `route.lua` names it.

## The radar's room at a spot

The same collision answers the radar's echo ring and room model (`main.lua`, "The room and
the walls"): what the mod measures at a spot and the reverb it makes of it, for tuning by
numbers instead of by walking there.

    build\shim\lua.exe scripts\router-sim\ring.lua scripts\Mods\OP1Access\Scripts\main.lua
        <dir>\T_River_L_C.lua hall 0,0 -1000,0

- The context is `out` (a town, a field), `house`, `cave` (the game's reverb flag) or
  `hall` (a level of `M.ROOM_HALLS`; `RING_LEVEL` names it).
- The world files carry no mesh names: every wall is "unknown" unless `RING_MAT=stone`
  (or `wall`, `wood`, `light`) says what it is. `RING_FLOOR` sets the floor's footstep
  material (default stone), `RING_HIGHPER=0` leaves the high ring out. `RING_SPACE=1`
  adds the spaces beside the spot (`M.space_scan`: alleys, archways, yards behind a gap,
  each with its mouth and its sound) and the traces the scan took. `RING_SPACE=2` also
  prints the fronts the fan found, each front's points along it (`o` the front is there,
  `-` the ray goes into an opening, `x` something stands before the front), and every
  ray of each space's own ring (where it ends, how squarely it meets its wall, whether it
  goes out through the mouth).
- Per spot it prints the ring's free distances, its bounds (channel 1 in enclosed
  contexts), the room's shape with the high ring, and the room: area, width, the assumed
  height, the decay of lows, mids and highs, pre-delay, size and level.

Example, the cathedral's nave in Heiligenbrück (2026-11-29, `RING_MAT=stone`):

    at (0,0) floor 100: ... room hall: 788 m2, 16.1 m wide, 15.4 m high -> 7.03/4.88/2.30 s
    (as outdoors, before the hall: 796 m2 ... -> 1.69/1.52/1.12 s; without the high ring a
    3.5 m wide corridor between the pews)
