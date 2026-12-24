# Changelog

All notable changes to OP1 Access. Write new entries under "Unreleased"; the release workflow
turns that section into the next version and uses it as the release notes.

## [Unreleased]

### Exploring

- The walker no longer walks you into a story scene or a boss fight on the way to
  something else. In the Weißwald a chest lies behind the spot where the story's boss
  fight begins, and the way to it ran straight into the fight. Now the walker goes around
  the spots where an event would start whenever there is another way, also a long one. If
  the only way leads through one, it says so before it starts (“The way leads through a
  main story event. Press again to go anyway”), and Backspace again walks there. The list
  says “only through a boss fight” and the like for such a target, and Ctrl + Backspace
  says it with the way. Only events that would really start count: the mod checks them as
  the game does, by the story's progress and the items an event asks for.
- The walker finds the way into houses whose inside it had taken for the street. In
  Stillschnee the walk to Susanna's house, the story's next goal, ended at an invisible
  wall by her door: the mod looked for the inside on the wrong side of the door and
  routed straight through the wall. It now goes by the rule the game itself uses for
  “inside a house”, so it says the goal is in a building, leads you to the door, and
  after E Backspace again walks in. 29 doors in the game were affected, among them
  houses in Stillschnee, Felsfall, Heiligenbrück and Steingrad. The sound of a house
  you stand in front of now fits its room as well.
- The walker gets you to people in a house's side room. In Goldstade an old man stands
  in the side wing of a house. After opening the door the walker led you outside along
  the house to the wing's outer wall and said “Arrived”, with the wall between you and
  him. Now it first walks in through the open door (“Through the door first”) and goes
  on from inside. A person also counts as reached only where no wall stands between you;
  a counter doesn't count, since the game lets you talk across one. The same goes for
  the guide (Shift + Backspace).
- The walker finds exits that go down stairs under a wall or lie behind a front door. In
  Yvon's birthplace the passage to the cellar was “not reachable”, and from outside, the
  way back into the house went through the neighbour's house and over the roofs. The
  stairs run under a wall, so the mod saw no ground there, and the house is filled with an
  invisible block whose top it took for the place to go. Now it goes where a straight walk
  from the exit's arrival point leads: down the stairs, or up to the front door, which it
  opens. The entrances of Haus Morlock, of the Subterranean Study in Atlasdam and of the
  mansion in Riverford had the same problem.
- The walker finds narrow doorways from everywhere in a room. The one of Yvon's room
  upstairs is hardly wider than your character, and from some spots in the room the walker
  missed it and found no way out.
- The walker finds the way to a house's door from everywhere in town. In Leismühl it found
  none to the tavern, though an open street leads there. A door counts as reached only on
  its own floor, and the mod measured that floor a step before the door, on your side. When
  you stood along the house, that spot lay inside the wall, and it took the ground deep
  under the village for the door's floor. Now the door itself says how high it stands. The
  same happened, seen from some directions, at doors in Atlasdam's academy, in Nordkamp and
  in Stillschnee. A few rooms whose entrance the game has hung metres above the floor, three
  of them in the academy, are found as well.
- The walker finds the way where several narrow places follow one another. It plans on a
  grid of steps, and a passage hardly wider than your character has to lie right for that
  grid. Until now it tried four grids one after the other, but each had to fit every
  passage on the way. Now it changes between them as it goes. In Flammhuld it found no way
  up to the tavern from in front of one of the houses, and in the Obsidian-Anwesen it
  missed two.
- When a target can't be reached, the walker says so in about half the time. It no longer
  searches again from further back on your way where it has looked already.
- The walker brings you to chests from the side they can be opened from. The game offers
  “Open” from every side of a chest, up to a good step away, and also across a table or a
  bed. The walker wanted to get close to the chest's middle in a straight line, and took
  the chest's own back for a wall. In Zeph's house in Klarach a chest stands in a niche that
  is open only behind it: the walker went around half the town and said “Arrived” outside,
  at the house's wall. In the tavern in Goldstade and in a house in Stromfurt it ended
  behind a table or on the street. Now the way ends where the game really offers to open the
  chest, and only there. The same goes for hidden items, as for one behind a hedge in
  Klarach, and for the guide (Shift + Backspace). From the terrace above a chest in Goldstade
  the walker takes the stairs down instead of walking against the railing again and again.
- After “Arrived” at a chest the walker turns you squarely towards it. Diagonally the game
  let you look past it, and “Open” didn't come. When it still doesn't, the walker turns away
  and back once, and then tries the chest's other sides, one after the other. It meant to do
  that before, but never found another side, or took its own last step for you walking off.
- The walker no longer walks straight into things. When nothing stood in the way at chest
  height, it went straight for the target: over tables, hedges and low walls, where you got
  stuck. In Leismühl it did so even after it had found no way: “Walking, direct”, and a
  moment later you stood at a wall. Now it goes straight only where your character really
  gets through, and otherwise looks for a way.
- A walk that gets stuck on its last steps ends properly. With a person or a save point
  right in front of you it took the same way again four times and then said “Interrupted”.
  Now you hear “Arrived”. In front of a chest it remembers what stands in the way and goes
  around it.
- The walker finds the way where the only free lane between a table and a wall lies beside
  its grid, as in a house in Stillschnee.
- The walker takes only ways your character really fits through. It planned with thin lines,
  and those pass beside the posts of narrow stairs, through railings and under a cave's low
  roof over a ramp. There it stood and pushed. Now it tries such steps with your character's
  real size first, and goes through the middle of narrow gaps, open doorways and stairs. On
  the ways to the game's chests and back it got stuck more than 50 times before, now three
  times, and then it gets on after a moment.
- When the walker gets stuck and can't tell on what, it no longer plans the same way again and
  again. The second time at the same spot it remembers that there is no way on, and goes
  around. The step aside it takes first goes to the side with more room.
- In the game's 18 largest areas the search for a way no longer ends with “search limit
  reached” before it has looked everywhere it can.
- Every chest and every hidden item of the game has been checked: all 886 of them, outside
  the game, on the shapes of its areas, from the nearest way in to the chest and back. All
  but one can be reached and opened. That one lies in the pit in Yvon's birthplace, which only
  the story gets you out of.
- The walker gets you out of tight corners. In the Verlassene Kathedrale you could stand
  between an opened chest, a torch and the church's door, where the only gap is hardly
  wider than your character. The walker missed it, tried a narrower one behind the chest
  instead, and planned the same way again each time it got stuck. Now it tries narrow gaps
  with your character's real size, and what stops you there it remembers.
- The walker no longer pushes you into such a corner: when a chest or a hidden item already
  says “Open”, it stays where it is and doesn't take the last step toward it.
- The walker finds shops without a keeper from the top of a short ramp, as in front of a
  house's door in Nordkamp. It took the ramp for a ledge, and from there every inn and
  shop of that kind was “not reachable”.
- “Not reachable” is checked again on another floor and after a story scene. When the
  story gets you out of a pit in Yvon's birthplace, the list still called everything in
  the hall above “not reachable”, as it had been from the pit.
- The walls have a new sound. Instead of beeps you hear a soft, steady sound from each side
  that has a wall within 4.5 m, and it gets louder as you get nearer. It is the same sound
  at four pitches, so that you can tell the walls apart: ahead the highest, then right, then
  left, behind the lowest. It is much quieter than everything else on the radar. A
  `wall.flac` of your own in the `Assets` folder is played the same way.
- You can tell by the radar when you really stand close to something. A chest repeated its
  sound at its fastest from 8.4 m on, a building from 6, a passage from 5 and a shop from
  3.3, because a sound never starts again before it has ended, so on the last metres
  nothing changed any more. Now every sound comes at its fastest only within 1.8 m, one
  right after the other, and the pauses grow quickly from there on: a chest comes every
  0.8 seconds beside you, every 1.1 from 3 m and every 1.3 from 5 m. People already came at
  their fastest only within 1.2 m; their pauses now grow quicker from there on as well, so
  from 3 m they come half as often as beside you. The guide (Shift + Backspace) follows the
  same rule but never pauses that long, since you steer by it.
- The markers of the map are on the radar, with a sound of their own: a bell. Save points,
  the spots the story sends you to, boss fights and objects to examine were silent there, and
  you only found them in the navigator's list. A person the story marks, a hidden item and
  the exit toward the objective keep their own sound, and the bell on top tells you that they
  are marked. A marker that comes up while you walk around rings within two seconds, and a
  hidden item you have taken is silent. The sound is `marker.flac` in the `Assets` folder.
- Exits sound from the place where you walk into them. The radar went by the game's exit
  object, which can stand elsewhere: the way from Steingrad up to the Steingrad-Höhen
  sounded 11 m off, and 35 of the game's 416 exits more than 1.5 m. Another 22 were silent
  where you come in through them, because the radar took them for an exit on another floor.
- The radar no longer hears walls where there are none. Someone who walks along with you,
  because you guide or allure them, counted as a wall close behind you wherever you went,
  and after a battle or a new area as a wall on every side. In houses and caves they also
  gave the radar's sounds an echo from close by. Now only what really stops you counts.
- A wall sounds only where you really can't get on. The mod felt for walls with a single
  thin ray, so a slanted wall sounded as if it stood in your way although you slide along
  it and past it, and it was gone when you came back a little further to the side. Slopes
  you simply walk up sounded like walls as well, and low fences, narrow posts and edges
  that do stop you were missed. Now the mod tries out how far your character would get in
  each direction, the way the game itself moves them. Checked against that in seven
  areas, the ray was wrong on one side in eight, the new way on one in two hundred.
- The thud for walking into a wall no longer sounds when you tap an arrow key quickly in
  the open, and it comes up to a tenth of a second sooner when you do hit a wall.
- The radar's reverb knows snow, woods and houses. Snow swallows sound, so between snow
  hills it is now quiet and dry; before, the mod took them for walls of rock. In a wood
  every sound rings on softly from all around, for a good second as in a real one, and the
  nearest trees answer. The game's big trees can't be felt by the mod's rays, so a wood
  used to sound like an empty meadow; now it knows where each tree stands. Sand, earth and
  grass count as well.
- Towns sound like what stands there. The houses can't be felt by the rays either: what
  the mod took for walls were the game's invisible barriers along ledges and terraces, up
  to 84 of 100 rays in some towns, so an open square sounded closed in. Now the houses
  themselves count, as high as their walls go. Squares sound open, lanes between houses
  narrow, and an alley between two houses is found and rings by itself. A fence, a rope or
  a hedge no longer hides what stands behind it.
- Houses muffle what is behind them. The radar already did that for walls, but it didn't
  notice the houses in the towns, so a chest behind a house sounded as clear as one in
  front of it. Now it comes duller and quieter, and near a corner of the house you hear it
  from that corner as well. A house's door sounds clear from the street and muffled from
  behind the house.
- A sound no longer seems to run away from you when something comes between. Muffling was
  all or nothing: one step past the edge of a wall, and a door sounded as if it were several
  times as far off, one step back and it was there again. Now it goes by how much longer
  the way round is, as with real sound. Just past an edge you hardly notice it, deep behind
  a wall clearly, and what is far off, where a house is soon passed, stays clear. So a sound
  stays where it is while you walk by.
- Invisible barriers no longer muffle like thick rock, and a shop behind a wall no longer
  goes nearly silent.
- The guide (Shift + Backspace) sounds like the target you chose. It took its sound from the
  next stop on the way: for everything inside a house that was the house's door, and every
  map marker sounded like an exit, so you heard a door wherever you went. Now a chest sounds
  like a chest and an inn like a shop from the first step, through doors and passages too,
  and everything from the marker list like the markers' new bell. People are louder than on
  the radar, where many of them sound at once.
- The guide is heard on long straight ways as well. Its sound was at the next turn, and more
  than 19 m away every radar sound fades out, 25 m away it is gone. Now it comes from there,
  but never sounds farther off than 10 m.
- A way through several passages that you stopped goes on as the key you press says:
  Backspace walks, Shift + Backspace guides. It used to go on the way it had begun.

### Story

- The picture at the end of a traveler's story is read. After the last scene the game shows
  a drawing with only the traveler's name and “Fin” on it. It has no text a screen reader
  could get at, so the mod said nothing until you closed it. Now it says the name, “Fin”
  and what the drawing shows, for all eight travelers.

### Battles

- The battle names the right character for the game's extra actions. Patience
  (“Geduld”), the hunter's support skill that gives someone another action at the end of a
  round, came out with the name of whoever had acted last, often Ophilia after her
  healing. Now it names the traveler who gets the action. Second Serving
  (“Doppelschlag”) after an attack came out as “Attack: Second Serving” and now names the
  attacker. Eye for an Eye, Incidental Attack, Reflect and a support skill's Revive are
  named by whoever does them as well.
- A traveler an enemy sweeps off the battlefield is now said to be gone. The dragon's
  “Swept Away” (“Weggefegt”) takes a traveler out of the fight for a few turns, but the
  mod still read them with full HP as if nothing had happened. Now you hear who was swept
  away (“Cyrus was swept away”) and when they are back (“Cyrus is back”). Keys 6 to 9 say
  “swept away” right after the name, and Tab names them right after the fallen ones. The
  same goes for travelers dragged away (“Drag Below” and the like), who come back once
  the enemy that took them is broken or defeated.
- In German the values have the names the game gives them: GP, FP, LBP and ERF. The mod
  said HP, SP, JP and EXP, so a skill came out as “FP stehlen, 30 SP”. This concerns the
  party in battle and in the main menu, what someone gets back, what a skill costs and the
  result after a victory. In English and Chinese the skills screen called the job points by
  their German name, LBP; now it says JP.
- More German words follow the game. Skills are “Fertigkeiten” and items “Objekte” (the
  mod said “Fähigkeiten” and “Gegenstände”), jobs are “Laufbahnen”, and the effects in
  battle are named after the stats of the status screen: “physische Verteidigung”,
  “elementarer Angriff”, “elementare Verteidigung” and “Genauigkeit”. In Chinese the effects
  on critical hits use the game's word as well.

### Menus

- The game's settings have a new category at their end, “Learn game sounds”: a list of the
  mod's sounds with what each one means. You find it in the title menu under Settings and in
  the middle of a game in the main menu under Miscellaneous, Settings, one press up from the
  first category. Enter opens the list, the arrow keys go from one sound to the next, Enter
  plays the one you are on just as the radar would, and Backspace closes the list. The
  game's music goes out while a sound plays and comes back after it. The last entries play a
  chest as you walk up to it, a sound from each direction, a sound behind a wall, and what a
  field, a house and a cave do to it. F2 opens the list as well, in the settings, in the
  title menu and while you explore. It works with a gamepad, too.
- The character select after New Game speaks anew. It read out map coordinates at every step,
  said “reversing” and “blocked” for reasons that don't exist, and kept a traveler's
  introduction back until the question whether to begin with them, which it then held up for
  half a minute. Now you hear name, job, path action, talent and the introduction as soon as
  the cursor rests on a traveler, and anywhere else who is nearest and which way: “Nearest:
  Cyrus, right and a little up”. While you hold a key it only names the travelers you pass,
  so nothing is cut off by the key's repeats. It says when you are at the edge of the map,
  and when you press Enter where nobody is. N lists all eight with the way to each, the
  nearest first. The game's own keys for the next and the previous traveler, O and Q (RB and
  LB), are read as well; they were silent.
- Page Up and Page Down no longer work behind the question “Begin your adventure as …?”.
  They went on to another traveler there without a word, and “Yes” began that one's story.
- In Chinese, texts of several lines are read without extra full stops. The mod set one at
  nearly every line break, behind the text's own commas and in the middle of sentences, in
  almost every description of a skill. In German two of the travelers' introductions had one
  too many.
- Ctrl + F10 says the name of the screen in your language. It was always English.
- The mod calls the menus' pages what the game calls them. The settings were “Options” as
  they opened, the journal “Mission record”.

## [0.3.0] - 2026-12-20

### Exploring

- The arena in Victorskuhl, the theaters and the auction room sound like stone halls, not
  like caves. The game gives them its cave reverb, and the radar rang them like a bare cave
  11 m high: about 2.5 seconds in the arena's hall, now about 1.8.
- Side spaces ring as well. When you walk past an alley, an archway or a yard behind a
  gap, you hear the space's own reverb: a sound near its opening, such as a person standing
  in front of the alley, rings into it, and the reverb comes back out of the opening, from
  its direction. It lasts as long as the space's size and walls make it ring. In a narrow
  alley the sound also flutters between the walls. The mod follows each house front
  around you along its length, so an opening 80 cm wide or more counts as soon as you can
  see it, up to 15 m away: ahead, behind or across the street, not only right in front of
  you. The two nearest ring.
- The walker finds the inn in Victorskuhl. You use this inn at its door, where its counter
  is, and the game's own marker for the house floats 4 m above the door. The mod took the
  counter for being inside the house and sent the walker to that marker, which no street
  reaches: “Not reachable, no route found”. Now a house counts by its door itself: the inn
  is no longer “in a building”, the walk goes to its counter, the list no longer calls its
  door “higher”, and the radar plays it (it was too far above you to be heard).
- The walker no longer goes through house walls you can't see. In Stillschnee, the way
  from the pub to a girl with a side story went out of the door, back into the pub and
  diagonally through its wall right next to the door. The walker ran into the wall again and again,
  until it took the doorway itself for a wall and called the girl “not reachable”. Now the
  walker never cuts a corner through such a wall, and a way straight through one counts as
  dear as a closed door, so the route goes along the outside. Where the walker gets stuck,
  the wall it remembers now runs along the wall it hit, so it no longer blocks a doorway
  beside it.
- People the story marks with the bubble over their heads are markers now. In Stillschnee
  Primrose has to lure someone to change Oren's mind, and the game marks the tavern keeper
  for it with its story bubble, but puts no icon on the minimap. The marker list only had
  the minimap's icons, Oren and the save point. Now it also lists everyone who wears the
  story's bubble (“Tavern keeper, main story”) or a side story's (“side story”). The
  person list says it after the name, and when such a bubble comes up while you explore,
  you hear it like a new icon (“New marker: Tavern keeper, main story, up left, 1200”).
- The game no longer crashes after a story scene that rebuilds the town. In Edelhof,
  after Barham gets the crystal ore, the scene sets up the whole town again. The mod's
  room sound still held the doors from before the scene, read one of them a few seconds
  later, and took the game down. Now it notices when the doors are new. The navigator
  also makes its list again when a target in it has gone, instead of reading the old one.
- The walker goes through a dungeon's passages. Some dungeons are one level cut into parts
  that only their own passages join: stairs and doorways into another part of the same
  place. In Orlicks Anwesen two chests of the wing lie in its southern part, which only the
  entrance hall's ground floor leads to. The walker searched only the part you stood in and
  called them “Not reachable, no route found”. Now, when it finds no direct way, it
  searches one through the passages (“Not directly reachable. Searching a way through the
  passages”, a few seconds), says how many it takes (“Through 2 passages”), walks to the
  first one and through it, and after the change of scene walks on by itself: to the next
  passage, at last to the target. Where a passage is a door, it opens it as other doors.
  Backspace stops the walk as always; pressed again, it goes on with the same plan, also
  after a battle. The guide (Shift + Backspace) leads the same way, one passage after the
  other. In the list such a target is “reachable through 2 passages” once the way is known,
  “not directly reachable” before. The passages are called “Passage” there and among the
  markers (“Passage to …” where the place behind has another name), no longer “to Orlicks
  Anwesen, danger level 22” like the way out. Nor does the walker take such a chest for
  one inside a building any more and walk to a guest room's door first.
- A side story's monster in a dungeon is a marker now, once you carry what the story asks
  for. In the Raureif-Grotte the Jotunn of “The Slumbering Giant” comes only when you step
  on its spot with the information “Where the Ice Giant Sleeps”, which Scrutinize on the
  Muttering Codger in Stillschnee gives. Unlike an optional boss's zone, that spot was no
  marker. Now the marker list has it (“boss fight, side story: The Slumbering Giant”)
  while the information is in your bag, so the walker and the guide can take you there,
  and it goes once the fight is won. The same holds for the two other monsters the game
  starts this way: the one in Hauptmanns Fluch (“Scourge of the Seas”, with the Leviathan
  Egg) and the Direwolf in the Wald der Läuterung (“Scaredy Sheep”).
- The walker goes down ramps that pass under a bridge. In the Grab des Imperators the way
  to the purple chest leads down a ramp under the bridge you cross higher up. Under the
  bridge's beams the walker looked for the ground from inside a beam, found no room to
  stand and called the chest “Not reachable, no route found”, from the entrance and from
  the far side alike. Now, where that happens, it looks again from knee height and walks
  under the bridge.
- Passages, exits, buildings and shops are heard as far away as chests. The mod brought
  every radar sound to the same peak level, and the passages' short sound then came out
  about 4 dB quieter than the chests' longer one (shops 4 dB, buildings 6.5 dB): it faded
  out at about two thirds of a chest's distance. Now the mod levels the sounds by how loud
  they sound. People stay as loud as before.
- The radar's sounds ping faster as you come closer, as they were meant to. The sound
  files end in up to a second of silence, and the radar never repeats a sound before it
  has ended: passages, buildings and shops pinged once every 1.6 seconds however near they
  were, and chests and people got no faster from 13 and 19 m in. The silence is cut off
  now, so the pings keep getting faster until a chest is 8 m away, a building 6 m, a
  passage 5 m, a shop 3.5 m and a person 1 m.
- The walker finds the way to an exit whose arrival point lies at another height: in
  Steingrad both exits were “not reachable”. The walk aimed at a ledge under the bridge
  to the Steingrad-Höhen and at the top of a wall beside the street to the pass, because
  you arrive through those exits down the ramp or up the steps. It now aims at the
  bridge and the street, where you actually pass through.
- After a failed search the walker no longer heads for a closed door you are only standing
  near, such as the inn's door in Steingrad. It steps through a doorway only when it is open or you
  stand in it.
- The walker finds the way from Felsfall down to the lower town (Felsfall-Unterland) again.
  That exit lies across a wooden staircase, and the walk aimed at the top of a rock beside
  the stairs, which no way reaches. It now aims at the spot in the exit that you reach by
  walking straight from where you arrive through it, here the foot of the stairs.
- The walker reaches the purple chest in the Höhle der Echsenmenschen. The low tunnel to
  it begins with a narrow bend at an angle, and the search took a diagonal step only where
  both straight steps beside it were open. Now a diagonal through a narrow passage on
  level ground counts when your character fits through it.
- When you stand in a low tunnel, the walker's search no longer measures the floor under
  you from inside the ceiling. Every first step looked like a ledge then, and the way out
  of such a tunnel was “not reachable”.
- When a search finds no way, it now tries the two other shifted grids as well, not just
  one. Whether a narrow passage at an angle fits the grid depends on where you stand.
- The game no longer crashes when a scene that began at a prompt such as “Öffnen” ends
  somewhere the scene has rebuilt. The mod read the prompt's old target, which the scene
  had already removed. Such references are now checked before they are read.

### Menus

- Find a place on the world map by typing. The map can hold up to 147 places, and paging
  through them took dozens of key presses. Now you type the beginning of a name, or of any
  word in it: “fl” finds Flamesgrace, and the map's cursor is there at once, so Enter
  travels. Page Up and Page Down go through everything that fits, towns first, then
  dungeons, then paths. A traveler's name finds the places recommended to them, a region's
  name its places. Accents may be left out. While the map is open, the letters belong to the
  search: move the map's cursor with the arrow keys and confirm with Enter, since the game
  doesn't get W A S D and E there.
- More lists on the world map: Home and End now also go to the towns, the dungeons, the
  paths and the places where the story goes on, each with its number of places, before the
  eight regions, which begin with the one you are in. On a controller the stick clicks (L3
  and R3) do the same; until now the regions were only on the keyboard.
- The world map's cursor is at a place picked with Page Up or Page Down at once. It used to
  glide there for a third of a second, and Enter pressed meanwhile took a place on the way.

### Menus

- “Abilities” in the main menu is read again after a job change. After changing a
  traveler's job on the jobs screen, the abilities screen opened without a word (its first
  choice, “Learn skills” or “Equip support skills”) until the menu was opened again. A
  support skill entry not unlocked yet is now said as “Locked skill” in your language; it
  was said in English.
- In a long list the mod names the entry under the cursor also in the moment the game
  shows no cursor on any entry. A list longer than the screen keeps entries only for the
  lines you see (8 in the journal), and the mod counted from the top of the whole list:
  once scrolled down, it named another entry or none.

### Battles

- **Tab** (on a controller the left stick click) gives an overview of what is wrong in the
  party, the worst first: who is down, whose HP is at a quarter or less (“critical”) or at
  half or less, who suffers from poison, blindness, sleep or another weakening effect, and
  whose SP are at a quarter or less. Then the enemies that are broken now. When all are
  fine: “No problems in the party”.
- Status effects are up to date: one that has ended is no longer named (the overview kept
  saying “unconscious, 1 turn” long after it was over), and all of a character's effects
  are said, not only the four (an enemy's two) on screen. An effect the game counts with a
  “×” instead of turns says it that way: “counter, 2 times”.

## [0.2.1] - 2026-11-30

### Exploring

- The radar sounds like the place you are in. Before, it had the same reverb
  everywhere, even on an open field. Now the mod measures the room around you -- its
  size, how far the walls are, what they and the floor are made of -- and the reverb
  rings as a real room of that size would: a small house about half a second, a
  cathedral several seconds with its lows ringing longest, a cave chamber about as long
  as the game's own cave reverb, a tunnel less; outdoors streets and alleys answer, open
  fields hardly. Pews and furniture don't make a room small: a second ring of rays above
  your head measures it past them. The cathedrals (such as Heiligenbrück's) and palaces,
  which the game builds as levels of their own, ring as halls, as high as their walls and
  pillars stand. The mansions you explore as dungeons (Haus Morlock and eight others)
  sound like furnished rooms: the game gives some of them its cave reverb, and they rang
  three seconds and more, like a bare cave 15 m high. Outdoors the house fronts count by their height: a street between tall
  houses rings, one between garden walls hardly. The floor counts as far as it reaches,
  measured all round you, so a carpet runner down a stone nave counts by its share.
  Curtains, banners, upholstery and full bookshelves swallow sound. How much of a sound
  is reverb depends on its distance as in a real room: beyond the room's critical
  distance you hear more reverb than sound -- in a cathedral from about 3 m, in a small
  room from 2 m, in a street from about 6 m, on an open field hardly ever. Before, the
  reverb grew with every sound's distance everywhere: far sounds were too wet, near ones
  and small rooms too dry. Under the open sky only the sound that stays between the walls
  rings on, and things beyond the critical distance hardly set your street ringing: a
  town no longer sounds like a closed hall. The reverb is light, and its tail comes almost
  only from where the walls are, indoors and out: the walls stand out without the
  reverb's wash. By a house's door the street and the house blend, and through an open
  door the room inside rings out.
- In a house, a wall the game builds from an invisible collision box echoes like a wall.
  It echoed like a hedge, faint and dull: in a room in Klippenland the right wall was hardly
  heard while the left one was clear.
- Walls muffle the radar's sounds. A sound with a wall between you and it is dull and
  quieter: stone muffles more than wood, and two walls more than one; a curtain hardly.
  Fences, tables and hedges don't count, and an open door lets the sound through. Only a
  wall across the way counts: a bench on the way and a shelf or a beam somewhere else
  don't make one (in a house, chests right beside you sounded muffled and far off). A
  sound never goes silent.
- Sounds come round corners. When a wall hides a sound and there is a way round it
  nearby, past the wall's end or through an opening, the sound also comes from there:
  quieter for the longer way, duller the sharper it bends. Its part through the wall
  gets quieter. So you hear which way leads to it.
- You hear the walls around you by their echoes. Every radar sound echoes off the walls
  near you at head height, each echo from its wall's direction: a wall right beside you
  answers within a few thousandths of a second, a far one later and softer. Stone
  echoes clearly, wood less, hedges hardly. The floor answers from below, by what it is
  made of, and in a house or a cave the ceiling from above. Between two parallel walls,
  in a corridor or a narrow alley, the echoes run to and fro, ever weaker: a flutter.
  The echoes are strong, so the walls are easy to hear.
- The radar reaches 25 m instead of 15, and its sounds change by the distance's ratio,
  as the ear judges distance: every time the distance halves, a sound gets 9 dB louder
  (before 6) and repeats 1.5 times faster. A step toward something near changes it much,
  a step toward something far away little; far things are much quieter than before.
  Before, the repeat rate changed by the same amount for every metre, near or far.
- Things right beside you sound right beside you, not a few metres off and dull. On your
  own floor a thing's height no longer counts: a chest stands on the floor, and from a
  metre away it came steeply from below, which the ear hears as dull and far. Another
  floor still comes from above or below. The last metre makes a thing up to 4 dB louder
  (it stopped growing at 1.5 m), and a near thing's echoes are weaker than a far one's,
  as in a real room.
- The radar comes back at once after the first chest you open after loading a save. It
  stayed silent up to 10 seconds: closing the chest's “Obtained” message within a minute
  of loading was taken for confirming a load, and the radar waited for the load.
- Text the game styles (italics in a tale's description, for example) is no longer read
  out with its tags (“span style italic”).
- The walker finds the way into the Secret Path on the Road to the Obsidian Parlor
  (Primrose's chapter 2). It said “Not reachable, no route found”: the exit's trigger zone
  is tall and set into the rock, and the walker looked for the cave's mouth only around
  the zone's middle, high up in the rock. It now looks over the zone's whole height, at
  the level where the game puts you when you come out, first.
- The marker “exit toward objective” finds its exit where the exit's trigger zone lies
  away from the exit itself: in Steingrad the walker said “No route found” to the way up
  to the Steingrad-Höhen. The marker also says where the exit leads again.
- The walker walks straight through open doorways: rooms without a door of their own, such
  as the study rooms in Haus Morlock. It stopped at each one as at a shut door, waited for
  “Open”, walked back and forth, and at times said “At the door. Open it, then backspace
  again” where there was nothing to open.
- A save point is no person in the way. In Haus Morlock the walker said “Someone is in
  the way” for every chest behind the door beside the save point, and nobody was there.

### Battles

- An enemy's action is said with the enemy's name. After one of your travelers used a
  skill, the next enemy's attack was often said with the skill's name in front (“Level
  Slash: Attack”, “Defend: Attack”): the mod took the enemy's “Attack” for something your
  command had called in, because the skill's help line holds the word. Who acts now comes
  from the battle itself; the mod guesses only when it can't read that.
- Tressa's hired help and H'aanit's beasts are named by their row in the menu when they
  attack (“Veteran Soldier: Swordplay”). Before, the attack had no name or an enemy's
  (“Hoary Bear: Swordplay”).

## [0.2.0] - 2026-11-27

### Controller

- The mod's main keys are on the controller, on the buttons the game leaves free (the
  right stick, the stick clicks, the triggers): in the field the navigator and the
  walker (right stick sideways for the category, up and down for the target, R3 walks,
  RT guides, LT says where the target is, L3 the objective), in battle the enemies and
  the party one by one and the turn order, on the world map and at character select the
  places and the travelers. The README lists them under *Controller*.
- Opening the world map with its own key (View on a controller, P on the keyboard) no longer
  says the main menu's category (“Inventory”) and the objective first.

### Menus

- The jobs screen is read: the traveler with their job and secondary job, and on the job
  wheel the job, who has it equipped, and the stats it would give.
- When you choose a tale (entering a town, or at the tavern), an entry the game shows only
  as “???” is no longer skipped: it says “Unknown tale, unavailable”.

### Story

- Travel banter is announced: when the game offers a talk between your travelers, the
  mod says the game's prompt with its key (“Press L to hear travel banter”; L by
  default, P is the world map), and when it starts, its title. Its lines are read like
  any scene.

### Exploring

- The object in a job shrine (and a few others you examine with Enter) is listed under the
  markers as “object to examine”, so the walker and the guide can take you there.
- The walker and the guide keep out of other exits' trigger zones: on the North S'warkii
  Trail the way to the Western Trail no longer leads into the town.

## [0.1.2] - 2026-11-24

### Exploring

- A guide: Shift + Backspace plans the route to the selected target like the walker,
  but you walk, following a sound at the route's next point (the target's own sound).
  The other radar sounds pause meanwhile; press again to stop.
- Chests have a sound of their own on the radar (`chest.flac`) instead of a plain beep.
- An opened chest is silent on the radar, so a chest you hear is one still to open. The
  navigator still lists opened chests.

### Story

- A story or flashback page or a tutorial that has waited 20 seconds for a key says which
  one goes on (“Continue with Enter”); a letter says at once that Backspace closes it.

### Menus

- While the game saves, the mod no longer says a “Yes” that isn't there (“Now saving...
  Please wait...”); “Save successful” has only its OK.
- Browsing the journal fast, the mod says the entry the cursor lands on, and then its
  text, also when you come back to an entry.
- Tutorials say their page (“Page 1 of 3”); Backspace shows the next page or closes the
  tutorial (Enter does nothing there).

## [0.1.1] - 2026-11-24

### Speech

- The mod speaks Simplified Chinese too, when the game's text language is Simplified
  Chinese.

### Exploring

- The game's radar key (O) turns the mod's object and wall sounds off and on too. The
  game keeps the setting in the save game, so it stays after a restart.
- The walker crosses the rope bridge in the Mountain Pass again, on the way to the
  Brigands' Den in Olberic's chapter 1. In 0.1.0 it said the way up couldn't be reached.

## [0.1.0] - 2026-11-23

The first release. OP1 Access makes Octopath Traveler (Steam) playable with a screen reader.

### Speech

- Speech and braille through Prism to NVDA, JAWS and other screen readers, or Windows' own
  voices (OneCore, SAPI) when none is running.
- The mod speaks German or English, following the game's text language. More languages are
  one gettext file each (docs/translations.md).
- Money is said as a word, and the key caps the game draws in tutorials and menu footers are
  said by name.
- A speech history: Comma and Period go back and forward through the last 100 lines,
  dialogue included.

### Menus

- Title screen, character select, save and load, options, confirm dialogs and the game over
  screen.
- The main menu: inventory, abilities and support skills, equipment with what a piece would
  change, status, journal, tutorials and Miscellaneous; the current objective, also with Q.
- The world map: places, regions, danger levels and recommended chapters, a place finder
  (Page Up / Down, Home / End) and a route finder with fast travel (Ctrl + Backspace).
- Shops, inns and taverns: goods with price and stock, amount and total, what a weapon or
  armor would change, equipping right after buying, changing the party and the story select.

### Story and exploration

- Dialogue with speaker names, scenes and tutorials; area names with region and danger level;
  door and action prompts, with Enter as the key; notifications such as your reputation in a
  town; a hint when a scene can be skipped.
- Path actions: what you can do with the person in front of you, and the path-action screens
  of all eight travelers.
- A 3D audio radar (Steam Audio) for chests, exits, people, buildings and shops, with a wall
  radar and bump sounds.
- A navigator: what is around you by category, nearest first, with direction and distance,
  opened chests, unreachable targets, where exits lead, the minimap's markers and where
  optional bosses wait.
- A walker: Backspace walks to the selected target over a computed route, through doors and
  around people, and says when a target can't be reached.

### Battles

- Commands, skills and items with costs, targets, boost, actions, damage and healing, breaks,
  status effects, results and level-ups.
- Keys 1 to 5 read an enemy (shield, weaknesses in the game's order), 6 to 9 a party member,
  0 the turn order with the enemies' positions.
- Capture and steal chances, followers called into battle, blocked weaknesses.

### Installation, updates and problem reports

- An installer that finds the game and installs or removes UE4SS 4.0.0 and the mod.
- Update notices in the game; F5 twice installs an update.
- F1 twice in the game, the installer or the Start menu open a window to report a problem.
  It sends the mod's logs of the last three sessions, UE4SS.log and, if you choose, the
  game's crash dumps, with your user name, computer name and Steam ID removed from the logs.
