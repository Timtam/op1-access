# The walker's router without the game

When the walker says "not reachable" somewhere you can't get to yourself (a player's
report, a save in another chapter), the router can run on that level's own collision,
outside the game: the same search code, cut from `main.lua`, with the traces answered from
the level's files. It found the Mountain Pass bug of 0.1.0 (2026-11-24): the search failed
there just as in the player's log (pops 976 against 843, ledges 226 against 202), and the
one step at fault showed up (an invisible bridge deck, see `nav_ground` in `main.lua`).

## 1. The level's collision

By the area level's name, with the game's pak (`<game>\...\Paks\Octopath_Traveler-WindowsNoEditor.pak`):

    python -I -X utf8 scripts\level-collision.py F_Mount_1_1 "<pak>" <dir>\F_Mount_1_1.lua

It takes the level and the meshes and Blueprints it uses out of the pak (`scripts\pak.py`,
which lists and unpacks any other file, too) into `<dir>\assets` and writes every solid as
convex planes: the ground and cliff meshes' convex collision, every other mesh's simple
collision (boxes, convexes), the KSMapEditor fence boxes along terrace edges, and the
blocking volumes. That takes 5 to 40 seconds with numpy installed. The file is game data:
keep it out of the repository.

Since 2026-12-22 also what was missing before; a file written earlier lacks it:

- The terrain (a Landscape: 103 of the 244 area levels, all the snow hills among them), as
  heightfields beside the solids.
- Meshes whose collision is their triangles (`CollisionTraceFlag: CTF_UseComplexAsSimple`,
  heaps of snow, a bridge's end pieces): each triangle a plate 1 thick. Their simple hulls
  are filled blobs the game never traces; the bridge in the Höhle der Echsenmenschen
  (D_Desert_2_1, BPI_Com_Bridge_E2) stood as a ridge 344 high where you walk across it.
- Foliage (a mesh with many instances, each with a matrix), and what a placed Blueprint
  (torches, lanterns, stage props) takes from its class: a level saves only what differs.
- What each solid is (`names`, by the number at the end of its row), as the shim's
  `TraceHit` tells it in the game: its mesh, its actor, its physical material -- the
  footsteps' ground, or the material a terrain is drawn with --, the height of its drawn
  bounds and half their size.
- The place and size a convex element can have of its own (since 2026-12-23): 15 elements in
  682,000, in 13 meshes. Two of them are the rails of a wooden stair, without theirs as big as
  the stair itself: they filled it, and from the upper part of Orewell (T_Cliff_S) no way led
  down. 25 of 70 levels with house doors hold such a mesh.
- Parts of something tilted (since 2026-12-23 as well): a deck laid as a ramp is a dozen flat
  pieces, which stood as a step two metres high as long as they took over only the way it is
  turned. With it a few single things that were missing: the fences of F_Plain_1_1
  (`KSMapEditorBP2_...`), two bent pieces of the desert's terrain (F_Desert_3_1, a chest on
  each), roads bent along a line (19), and the plain walls and floors a level holds itself (its
  BSP, in 51 levels). 50 of the 162 levels with chests changed.
- What the radar's room model reads out of the game's memory, because no trace meets it:
  `trees` (every tree of the foliage: its foot, how wide and high it is drawn) and `houses`
  (the box each building is drawn in: its middle, bottom and top, the way it is turned,
  half its size). The buildings of nearly every town have no collision; what stops you
  are blocking volumes along their walls.

## 2. A search

    build\shim\lua.exe scripts\router-sim\route.lua scripts\Mods\OP1Access\Scripts\main.lua
        <dir>\F_Mount_1_1.lua <sx> <sy> <sfloor> <tx> <ty> <tfloor> [path] [norise] [noch0fences] [verbose]
        [exitbox=...] [eventbox=...] [wall=...] [wallacross=...] [open=...] [door=...] [leg=...]
        [chest=...] [nobody]

- Positions come from the session log: `WALLTICK ... pos=(x,y)` every 2 s, `EXIT goal`
  lines, targets' `REACH ... dz=`. A floor is a number, `top` (the highest floor there)
  or `under<z>` (the first floor below z, for a spot under a cliff or a bridge).
- The output line has the numbers of the game's `ROUTE fail` / `ROUTE ok` lines; `path`
  prints the route's cells as the game's `ROUTE cells` line does (`s` a soft step, `S` one
  through an invisible wall, `D` a door, `x` a diagonal, `xt` a diagonal through a narrow
  passage, `xts` one grazing a wall there, `~` a slid step; `6.5,-12` is a cell of another
  grid, `NV.route_halves`), then its points with their floors; `verbose` the router's own log
  lines.
- `norise` switches the ledge rule (`NV.rise_ok`) off, `noch0fences` lets channel 0 miss
  the fence boxes: to see which rule a failure hangs on.
- `exitbox=cx,cy,w,h[,fx,fy]` adds another exit's trigger box the route keeps out of, as
  in the game (`NV.route_exit_boxes`): the numbers of an `EXIT goal` line ("box (cx,cy) wxh"),
  the forward vector `fx,fy` 1,0 unless given. Repeat it for more exits. Example, the North
  S'warkii Trail (2026-11-25): from (-2745,2178) to the Western Trail's exit at (-1500,-5150)
  the route went through the town's box; with `exitbox=-4000,2700,100,500` it takes another
  way, 1343 from that box at its closest.
- `eventbox=cx,cy,w,h[,cz]` adds a box whose event would start as you step in
  (`NV.event_boxes`): the actor's spot, `w x h` twice the placement's TriggerScale X/Y, `cz`
  the box's middle (100 unless given; 100 above and below). The route goes around it where
  it can, else through it, and says which (`through event<n>` or `around every event`).
  Repeat it for more events. Example, the Weißwald (2026-12-21, a chest behind the boss):
  from chest 03 to chest 07 the whole area has no way round the story's box at the top of
  the ramp,
  `route.lua ... D_Snow_2_1.lua 18 -1539 under600 5140 350 under1000 eventbox=3780,910,500,200,1000`.
- `chest=x,y,z[,yaw]` puts a chest there: the game places them (PlacementInfoData), the
  level files have none. Shut or opened it is an invisible box, 100 wide, 300 high, from 40
  before its spot (toward the camera, -x: they all face that way) to 120 behind it; a hidden
  item has none. `leg=stepin` searches as for a shop without a keeper
  (`NV.is_stepin`: the floors by the capsule's profile, its own ledge rule); `nobody` without
  pushes of the player's body (`NV.body_step`), as with a shim that can't do them.
- `wall=x1,y1,x2,y2` adds a wall a walk learned where it got stuck (`NV.learn_wall`), from
  the log's `NAVWALK learned a wall from (x1,y1) to (x2,y2)`; `wallacross=wx,wy,vx,vy`
  reads the older line `learned a wall at (wx,wy) across (vx,vy)` (before 2026-12-13: 200
  long, across the walk). Repeat them for more walls.
- `open=x,y,z` leaves out every solid around that point: a door that stood open in the game
  (the level file has it shut). The game's route through a door you just walked out of
  needs it.
- `door=cx,cy,nx,ny,cz[,open]` adds a house door the route may go through, as the game's
  search does (`M.door_list`): the doorway's middle, its plane's normal, the height, `open`
  for one without a door of its own. Without it a shut door is a wall, and a doorway hardly
  wider than the body is missed more often. `scripts\level-dump.py <umap> doors` lists a
  level's doors in this form. Repeat it for more doors. Example, Yvon's room upstairs
  (D_Mount_2_2, 2026-12-21), to the stairs to the cellar:

      route.lua ... D_Mount_2_2.lua 7539 1514 3600 4850 1340 2850                              NOT reachable pops=44
      route.lua ... D_Mount_2_2.lua 7539 1514 3600 4850 1340 2850 door=6635,1350,1,0,3650,open found pops=842
      (9467178's main.lua, with the door: NOT reachable pops=45, see `NV.door_slide`)
- `leg=chest|item|person|door|spot` traces the last leg to the target as the walk does
  (`NV.leg_target`, `NV.goal_leg_ok`): a cell near the target only counts as the goal if
  that leg is clear -- a chest's, a hidden item's (`item`) or a door's at knee height, a
  person's at head height (a
  counter in between doesn't stop it, a wall does), a spot's (another side of a person or
  a chest) to 20 short of it with nothing in the way. Without it every cell near the
  target counts. The output then says how many cells' legs were refused (`last legs
  refused: N`), and, when none was clear, which refused cell the walk goes to instead (the
  nearest, as `nav_route_finish` does; never for a spot).

Example, Stillschnee's pub (2026-12-13, "Grüblerisches Mädchen" not reachable): out of the
pub's door the game's route went back in and diagonally out through its wall. With the door
open the search does the same on the main.lua of then, and goes along the porch since:

    route.lua ... T_Snow_S.lua -1652 270 top -1776 596 101 path open=-1597,270,300
    cells from (-1652,270): 1,0 0,-1x 0,-2~22 -1,-2s -2,-1x -2,0 -2,1 -1,2x   (a70cbf1)
    cells from (-1652,270): 0,-1s 0,-2~22 -1,-2s -2,-1x -2,0 -2,1 -1,2x       (since)

Example, Goldstade (T_Sea_M_B, 2026-12-21, "check the old man's position"): the old man
stands in the side wing of an L-shaped house, beside its doorway. From the doorway, with
the door open, the game's route went out again and around to the wing's outer wall; it
stopped 165 from him, on the other side of the wall. With `leg=person` the goal must see
him at head height, so the route goes in:

    route.lua ... T_Sea_M_B.lua 607 821 top 550 1200 under400 path open=650,800,400
    cells from (607,821): -1,0 -1,1 0,2x                     (5a80ccd, no leg check)
    cells from (607,821): 1,0 1,1 1,2s   leg=person          (since)

Example, Leismühl (T_Plain_S, 2026-12-23, no way to the tavern's door): a cell counts as
the goal only within 300 of the goal's height. The log had the door's floor at -99, the
ground beneath the town ("its floor on your side"); the door stands at 300 (`M.house_spot`):

    route.lua ... T_Plain_S.lua -803 2347 top -1200 -1430 -99 leg=door    NOT reachable pops=387
    route.lua ... T_Plain_S.lua -803 2347 top -1200 -1430 300 leg=door    found pops=115

Example, Flammhuld (T_Snow_L_A, 2026-12-23), from in front of a house up to the tavern: the
stairs lie right for two of the four grids, and beside the start there is room for a third
only. Over all four at once the way changes from one to the other before the stairs:

    route.lua ... T_Snow_L_A.lua -1390 2580 -100 -215 890 540 leg=door path
    NOT reachable pops=637 ... the walk goes to cell 10,-11, 196 from the target      (798f8a2)
    found pops=518 ... 5,-11 6,-12x 6.5,-12 6.5,-13 6.5,-14 6.5,-15 7.5,-16x ...      (since)

Example (the Mountain Pass, from the Cobbleston entrance to the Brigands' Den exit):

    (-2061,-3301) floor 101 -> (4600,2340) floor 2001: found pops=1653 ledges=126 ...
    (0.1.0's main.lua: NOT reachable pops=976 ledges=226 no-room=635 ...)

Example, the Grab des Imperators (D_Snow_2_3, 2026-12-15, the purple chest not reachable):
the search fails from the entrance, but finds the chest from the top of the ramp down to
it, and the entrance finds that top -- so the break lies on the ramp. Splitting a failed
search at a spot in between like this narrows it down; there it was the cells under a
bridge's beams (`main.lua`, "A FLOOR UNDER A BEAM"):

    route.lua ... D_Snow_2_3.lua -3150 -13801 top -2150 -11770 top      NOT reachable pops=797  (cadc019)
    route.lua ... D_Snow_2_3.lua -600 -12950 301 -2150 -11770 top       found pops=48
    route.lua ... D_Snow_2_3.lua -3150 -13801 top -600 -12950 301       found pops=113
    route.lua ... D_Snow_2_3.lua -3150 -13801 top -2150 -11770 top      found pops=522 under-beams=4  (since)

## A way through the level's passages

Some dungeons are one level cut into parts that only their own passages join: exits into
the same level. When a walk's search fails there, the game plans a way through them
(`NV.via_bfs` in `main.lua`; `docs/known-issues.md`, "A target in another part of a
dungeon"). The same plan without the game needs the level's exits too:

    python -I -X utf8 scripts\level-dump.py <out>\...\D_Plain_2_1.umap passages > <dir>\D_Plain_2_1.exits.lua

writes them as a Lua table: name, position, the map each leads to (`map`, the level's own
ID for a passage), its trigger IDs (`my`, `nx`: an exit puts you at the spawn point of the
one whose `my` is its `nx`), its trigger box, its spawn point, and the story's
redirections (`missions`, from `MainMissonData`; listed, not applied). Game data too: keep
it out of the repository. Then:

    build\shim\lua.exe scripts\router-sim\via.lua scripts\Mods\OP1Access\Scripts\main.lua
        <dir>\D_Plain_2_1.lua <dir>\D_Plain_2_1.exits.lua <sx> <sy> <sfloor> <tx> <ty> <tfloor>
        [chest] [notarget] [verbose]

- It pairs the passages as the game does (`NV.pass_pair`) and prints each: its goal (as
  the walker's, `NV.exit_point`) and where it puts you, on the floor under its spawn
  point. Then it runs the plan as the game does, a 40 ms slice a tick (`NV.via_tick`),
  and prints each search (from where, to where, found or not, cells, traces) and the
  plan with its ticks (the game's are about a tenth of a second each); exit code 0 when
  there is one.
- `chest`: the target is a chest (its last leg is traced, as in the game). `notarget`:
  the target isn't searched from the start, as in the game after the walk's own search
  failed there. `verbose`: the router's log lines.

Example, Orlicks Anwesen (2026-12-14): from the wing's north part to the chest on the
south part's lower floor, which the walk had called "not reachable":

    via.lua ... D_Plain_2_1.lua D_Plain_2_1.exits.lua 7865 -8 4201 6300 -4150 3701 chest notarget
    passage LevelTrigger_To_B0 -> LevelTrigger_To_B2: goal (-550,-3600,-499), puts you at (4500,-3550) floor 3701
    ...
      from (7865,-8) to (4850,-1750,4201): found, 238 cells, 1 traces
      from (-830,-795) to (-550,-3600,-499): found, 287 cells, 1 traces
      from (4500,-3550) to (6300,-4150,3701): found, 72 cells, 2080 traces
    (7865,-8) floor 4201 -> (6300,-4150) floor 3701: through LevelTrigger_To_C1, LevelTrigger_To_B0; 10 searches, 65067 traces, 28 ticks, 0.7s

## What it models, and what not

- Channel 0 (the router's floor and wall traces) sees the meshes and the fence boxes, not
  the blocking volumes; the capsule's profile (`NV_TRACE`) sees everything. A trace that
  starts inside a solid hits at 0, as in the game.
- Only the search (its walk: `follow.lua`, below): no people, no battles; doors only as given (`door=`; their
  collision is in the level: shut, unless `open=`), and so the walls learned from bumps
  (`wall=`). The area box comes from the level's own extent, not from the field objects.
- The terrain stops a trace that comes from above it, none from below, as a heightfield
  does in the game. Capsules and balls among a mesh's simple collision (barrels, posts) have
  twelve sides here, at most 2 of 100 off the round; until 2026-12-23 they were boxes.
- The router is cut from `main.lua` in `router.lua`, which `route.lua`, `compare.lua`,
  `via.lua` and the unit tests (`tests/lua/router_test.lua` and `via_test.lua`, made-up
  levels of boxes) share; when a marker moves, it names it. The cut ends at
  `nav_route_step`, so it holds the plan through the passages (`NV.pass_pair`,
  `NV.via_search`, `NV.via_bfs`) but not the walk of it.

## Did a router change lose a route?

    build\shim\lua.exe scripts\router-sim\compare.lua <old main.lua> <new main.lua>
        <dir>\T_Snow_S.lua [n] [seed] [maxd] [at=x,y[,floor]] [door=...]

runs both routers on the same `n` random searches (default 40, at most `maxd` apart,
default 2500) and prints every search where they differ -- found by one only, or one route
over 1.3 times as long -- with its `route.lua` line, then the totals. Once the old router
found a route, its points are known places to stand: the next searches start there (and
end there half the time); before that, random spots on the highest floor, roofs too.
`at=` gives a first known spot. The old main.lua: `git show <commit>:scripts/Mods/OP1Access/Scripts/main.lua`.
For 2026-12-13's changes: 900 searches on three levels, none lost, every route as long.
For 2026-12-15's (floors under beams): 1200 on five levels, none lost; the first version
lost one in Victorskuhl (T_Forest_L_A), steep steps whose top lies over the trace's start.
For 2026-12-19's (diagonals through narrow passages, the start's floor in low tunnels, all
three shifted grids): 1200 on eight levels, none lost, 24 won, one longer (Steingrad, 483 ->
1057); a first version that changed how the floor cache is reused lost one in Steingrad
and made climbs on steep snow slopes (F_Snow_2_2) go round.
For 2026-12-21's (the middle of a doorway, `NV.door_slide`): 480 on six levels with their
doors (`door=`), none lost, 23 won, all of them out of Yvon's room upstairs (D_Mount_2_2).

## Does the walk get through?

    build\shim\lua.exe scripts\router-sim\follow.lua scripts\Mods\OP1Access\Scripts\main.lua
        <dir>\T_Snow_M_B.lua 880 679 1201 -2268 -1445 901 chest=920,770,1200

searches a way and walks it: the points as the walk gets them, the walk's own steering (the 8
directions of the arrow keys, waypoints pushed off walls, stuck after 1.2 s on the spot) and
the body of `walk.lua`. A route the search finds can still be one the body gets stuck on.

    build\shim\lua.exe scripts\router-sim\follow.lua <old main.lua> <new main.lua>
        <dir>\T_Snow_S.lua <n> <seed> <maxd> at=x,y[,floor] ... [tight] [time=60]

does that for `n` random searches with two versions (both files' names must begin with
`main`) and prints the searches only one of them finishes, then how many each found and
walked. The starts are around the `at=` places and on the routes found; `tight`: each in a
narrow place, less than 110 between two walls. Failed searches of the whole area end after
6 s here. For 2026-12-23's changes (the body through narrow gaps, `NV.body_step`; the way to
a shifted grid's start, `NV.shift_leg_ok`): 284 searches from ordinary places in ten towns
and 119 in ten dungeons and routes, none lost; 482 from narrow places in the towns, 8 fewer
walks that got stuck, 2 more that got there, none lost but from two starts on or inside a wall.
Of the walks out of narrow places a third still gets stuck, before and after, many of them
from spots nobody gets to.

## Every chest of the game

    python -I -X utf8 scripts\placements.py "<pak>" type=2 > <dir>\places.tsv
    python -I -X utf8 scripts\level-dump.py <out>\...\T_River_S.umap passages > <dir>\T_River_S.exits.lua
    python -I -X utf8 scripts\level-dump.py <out>\...\T_River_S.umap doors > <dir>\T_River_S.doors.txt
    build\shim\lua.exe scripts\router-sim\chests.lua scripts\Mods\OP1Access\Scripts\main.lua
        <dir>\T_River_S.lua T_River_S <dir>\places.tsv exits=<dir>\T_River_S.exits.lua doors=<dir>\T_River_S.doors.txt
        [only=<label>] [from=all] [time=60] [verbose] [reach]

walks to every chest and every hidden item of a level, from where the game puts you as you come
in, opens it and walks back: "unreachable chest" is what players report most. `placements.py`
reads who and what the game places from its tables (734 chests, 152 hidden items; also people
and event boxes, which the level files don't hold either). A line for each way says how it
went: `there0` "Open" was up on arriving, `there1`, `there2` after the first or second step,
`side1` to `side3` from another side; `noprompt` it never came, `noway` no way found, `gaveup`
the walk broke off, `round and round` through more than four doors, `stands` at a shut door
with nothing behind it, `TIME` the limit for the level is up (`time=`, 60 s; the biggest take
minutes). Behind it what happened on the way: `direct`, `all4` (over all four grids), `wall`
(it got stuck and learned a wall), `escape`, `S` (a step the body may not get through),
`wide<n>` (a search that found nothing, and its traces); the file's head has the rest.

The walk is the mod's own from end to end: `drive.lua` cuts it out of `main.lua` as it is, from
Backspace on -- the search in slices of 40 ms ten times a second, its cells made a walk, the
arrow keys, stuck and the walls learned there, "Arrived", the step to the chest and its other
sides -- and runs it frame by frame against the body of `walk.lua`. The clock is its own: 21
millionths of a second for a trace and 6 for a push of the body, as in the users' logs, so
"thirty seconds of searching" means here what it means in the game. A name it doesn't know is an
error, not a silent nil. `tests/lua/walk_drive_test.lua` uses it for whole walks on made-up
places: to a chest from behind, round a hedge, to someone behind a counter, into a wall the
search didn't have, to a chest's other sides.

When the game says "Open" (from its Blueprints KSPlayerCharacter and TreasureBoxBP; the 16
chests opened in the user's logs agree): you carry a box, up to 100 ahead of your middle, 32 to
each side, from 18 over your feet to 146, turned to one of four sides. Where it begins to touch
the chest's solid or the box before its lid, "Open" comes up, and the end of either touch takes
it away again. Nothing asks what stands between: a chest opens across a bed, from a ledge over
it, from behind. `NV.CHEST_BOXES` in `main.lua` has the boxes.

All 166 levels with chests take ten minutes on nine cores. 2026-12-23, before (ff9f5bb) and
after the changes found this way (`docs/known-issues.md`, "Every chest and hidden item walked
to"): 727 and 733 of the 734 chests opened and left again, 148 and 152 of the 152 hidden
items; of 1,795 and 1,794 walks 35 and 3 got stuck on their way.

`reach` checks a "no way" without the router: the body let loose from every way in, 55 on at a
time in eight directions, off ledges too -- which chests does it come by near enough to open
them? The 24 ways to a chest for which the search had found none really were none: parts of a
dungeon joined only through another level, and the pit in Yvon's birthplace. (A dungeon takes
up to two minutes, a field more than a quarter of an hour: `time=`.)

## Walking, and what the wall radar says

    build\shim\lua.exe scripts\router-sim\walk.lua <dir>\F_Snow_3_1.lua 210,-3488 up 1 60

holds an arrow key: where the player's body gets to on that level, ten times a second. It is
the engine's walking in short (UE 4.18: along the floor, up steps, sliding along walls, into
corners) with the character's numbers: capsule 40 x 80, floors up to 50 degrees, steps up to
45, 670 units a second. Not in it: people, doors that open, jumps, scenes.

    build\shim\lua.exe scripts\router-sim\walls.lua scripts\Mods\OP1Access\Scripts\main.lua
        <dir>\F_Snow_3_1.lua 210,-3488
    build\shim\lua.exe scripts\router-sim\walls.lua ... <dir>\F_Snow_3_1.lua walk 60 31 210,-3488

runs the wall radar's own code (`main.lua`, `M.wall_look`) for the four sides of a spot, or
at 60 places walked to at random (31: the seed), and sets it beside the single ray the radar
went by before 2026-12-22 and beside walking there. A wall is where the next half second of
walking gets you on less than a fifth of its way; the distances are those of a wall straight
ahead. Example, the wall the user heard ahead and walked past (2026-12-22):

    (210,-3488) floor 1601
      up     ray 204   body -     walking -     (13 calls)
      left   ray 411   body 410   walking 408   (9 calls)

Seven areas (four in the snow, three in the mountains), 1400 sides: the ray was wrong on 12.6
of 100, the body on 0.5 (what it takes for a wall and isn't, 3; what it misses, 2; elsewhere,
2), with 6 traces a side, at most 36.

`world.lua` answers both: `line_blocked` the rays, `sweep` a pushed capsule, with the normals
and the depth the engine gives. `tests/lua/world_test.lua` checks it on shapes whose answers
are known, `wall_push_test.lua` the radar's code on made-up places and against `walk.lua`.

## The radar's room at a spot

The same collision answers the radar's echo ring and room model (`main.lua`, "The room and
the walls"): what the mod measures at a spot and the reverb it makes of it, for tuning by
numbers instead of by walking there.

    build\shim\lua.exe scripts\router-sim\ring.lua scripts\Mods\OP1Access\Scripts\main.lua
        <dir>\T_River_L_C.lua hall 0,0 -1000,0

- The context is `out` (a town, a field), `house`, `cave` (the game's reverb flag) or
  `hall` (a level of `M.ROOM_HALLS`; `RING_LEVEL` names it).
- The world file's names say what the walls and the floor are made of, and its trees and
  houses are there as in the game. `RING_MAT=stone` (or `wall`, `wood`, `light`) makes
  every wall that instead, `RING_FLOOR` the floor; a file from before 2026-12-22 needs
  both, its walls are "unknown" otherwise. `RING_HIGHPER=0` leaves the high ring out.
  `RING_SPACE=1` adds the spaces beside the spot (`M.space_scan`: alleys, archways, yards
  behind a gap, each with its mouth and its sound) and the traces the scan took.
  `RING_SPACE=2` also prints the fronts the fan found, each front's points along it (`o`
  the front is there, `-` the ray goes into an opening, `x` something stands before the
  front), and every ray of each space's own ring (where it ends, how squarely it meets its
  wall, whether it goes out through the mouth).
- Per spot it prints the ring's free distances, its bounds (in enclosed contexts by the
  player's own profile, with the invisible walls), the room's shape with the high ring, and the room: area, width, the assumed
  height, the decay of lows, mids and highs, pre-delay, size, level and critical distance,
  and the share of a wood round you.

Example, the cathedral's nave in Heiligenbrück (2026-11-29, `RING_MAT=stone`):

    at (0,0) floor 100: ... room hall: 788 m2, 16.1 m wide, 15.4 m high -> 7.03/4.88/2.30 s
    (as outdoors, before the hall: 796 m2 ... -> 1.69/1.52/1.12 s; without the high ring a
    3.5 m wide corridor between the pews)

How a whole area sounds, instead of one spot:

    build\shim\lua.exe scripts\router-sim\ring.lua scripts\Mods\OP1Access\Scripts\main.lua
        <dir>\F_Snow_1_1.lua out walk 60 1 <x,y,z> ...

walks to 60 places at random from the given ones (1: the seed; `walk.lua`'s body) and sums
up what the ring's rays end at there and the room's numbers, from low to high. Run it with
an old and a new `main.lua` to see what a change does. As a module, `dofile("ring.lua")`
gives a function of `main.lua`'s text and a world that returns `M` with `M.ring_at`.
