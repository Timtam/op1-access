# OP1Access — Octopath Traveler screen-reader accessibility mod

A [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS)-based mod that makes
**Octopath Traveler** (PC / Steam, 2019, Unreal Engine 4.18) playable with a screen
reader. It speaks the menus, the dialogue, the battles and the path actions, and it
adds what you need to explore without sight: a 3D audio radar, a navigator that names
and points to everything around you, and a walker that takes you there.

Speech and braille go through [Prism](https://github.com/ethindp/prism) to NVDA,
JAWS, ZoomText and other screen readers, or to Windows' own voices (OneCore / SAPI)
when none is running.

> **Status:** early but playable. `CHANGELOG.md` lists what is there,
> [docs/known-issues.md](docs/known-issues.md) what is open or not tested yet.
> Expect rough edges, especially in places and fights nobody has tried yet.

## Install

You need Octopath Traveler from Steam on Windows 10 or 11, and a screen reader
(NVDA, JAWS and others) or Windows' own voices. The Microsoft Visual C++
Redistributable (x64) is needed too; Steam installs it with the game. For the radar,
use headphones: its sounds come from the direction of what they stand for.

### With the installer

1. Download `OP1AccessInstaller.exe` from the
   [latest release](../../releases/latest).
2. Start it. Windows may warn that the file is not signed: choose *More info*,
   then *Run anyway*.
3. The installer finds Octopath Traveler in your Steam libraries. If it cannot,
   choose *Choose folder* and select `Octopath_Traveler.exe` in the game folder. The
   window shows the installed and the latest version.
4. Choose *Install*. The installer downloads the latest release and installs
   UE4SS 4.0.0 (unless it is there already) and the mod. It also turns off
   UE4SS's console window, which would take the focus away from the game, and
   UE4SS's own mods (consoles, cheat manager, Blueprint mod loader, key binds),
   which OP1 Access doesn't need. On updates, sounds you put into `Assets`
   stay.
5. Start the game with your screen reader running. You hear
   **“OP1 Access loaded”**, in the game's text language, which the mod follows from
   then on.

The installer is a plain Windows dialog that works with screen readers:
progress is announced, and questions and results come as message boxes. It adds
OP1 Access to *Installed apps* in the Windows settings and puts a copy of itself
into the mod folder, which the mod uses for updates.

### Manual installation

1. Find the game folder: in Steam, open the context menu of Octopath Traveler
   and choose *Manage*, then *Browse local files*. The folder contains
   `Octopath_Traveler.exe`.
2. Download `OP1Access-<version>.zip` from the
   [latest release](../../releases/latest) and extract it into the game folder.
   Everything lands in `Octopath_Traveler\Binaries\Win64`: UE4SS 4.0.0
   (`dwmapi.dll` there, and the `ue4ss` folder with `UE4SS.dll`,
   `UE4SS-settings.ini` and `Mods`), `phonon.dll`, and the mod in
   `ue4ss\Mods\OP1Access`.
   If UE4SS 4 is installed already, `ue4ss\Mods\OP1Access` and `phonon.dll` are
   enough; then add the line `OP1Access : 1` to `ue4ss\Mods\mods.txt` and set
   `GuiConsoleEnabled = 0` in `ue4ss\UE4SS-settings.ini`.
3. Start the game with your screen reader running.

See `docs/install-state.md` for the exact deployed layout.

## Updates

When the game starts, the mod asks GitHub whether a newer version is out and
tells you if there is one. **F5** checks again at any time. To install an
update, press **F5 twice**: the mod closes the game (without saving), and the
installer downloads and installs the new version and starts the game again.
This needs `OP1AccessInstaller.exe` in `ue4ss\Mods\OP1Access`, where the installer and
the ZIP put it; without it, F5 opens the download page instead. You can also run
the installer again at any time; it updates the mod and itself. The check sends
one request to the GitHub API and nothing else.

## Reporting a problem

Press **F1 twice** in the game. A window opens beside the game, which keeps
running: describe what happened, add your e-mail address if you want an answer,
and choose what to attach. The same window opens from the installer (*Report a
problem*) and from the Start menu entry *OP1 Access - Report a problem* (named in the
language of Windows), for when the game does not start at all. It is a normal Windows
window that screen readers read on their own; Tab moves through it.

What can go along:

- the mod's logs of the last three game sessions. The mod keeps them in
  `ue4ss\Mods\OP1Access\logs` (`session-1.log` is the newest), because UE4SS empties
  its own log at every start, so after a crash the crashed session's log would be
  gone;
- `UE4SS.log` of the current or last session, and the installer's log;
- the game's crash dumps (from `Documents\My Games\Octopath_Traveler\Crashes`), the
  ones since the last report. They are not chosen at first: a dump holds part of the
  game's memory and can't be cleaned.

Before sending, your Windows user name, computer name and Steam ID are replaced in
the logs. Everything goes into one ZIP of at most 4 MB (long logs keep their start and
end), and the report goes by e-mail to the developer through the form service
[Static Forms](https://www.staticforms.dev), protected against spam by ALTCHA (the
window solves its puzzle on its own). Nothing is sent unless you press *Send*.

## Uninstalling

Open *Installed apps* in the Windows settings and uninstall *OP1 Access*, or
start the installer and choose *Uninstall*. You are asked whether to remove
UE4SS as well; keep it if you use other UE4SS mods for Octopath Traveler.

By hand: in `Octopath_Traveler\Binaries\Win64`, delete the folder
`ue4ss\Mods\OP1Access` and `phonon.dll`. To remove UE4SS as well, delete
`dwmapi.dll` and the folder `ue4ss`.

## Keys

The game's own keys stay as they are: arrow keys to move, **Enter** to confirm, to talk,
to open doors and chests and to examine (the game shows **E** for the last three, which
does the same; the mod names Enter), **J** for the path-action menu, **Escape** for the
main menu, **Backspace** to go back in menus. The mod adds these:

### Everywhere

| Key | Action |
|-----|--------|
| **Comma / Period** | Speech history: back / forward through the last 100 lines, dialogue included; the first Comma repeats the newest line |
| **Shift + Comma / Shift + Period** | Speech history: the first / the last line |
| **Q** | The current objective, in the field and in the main menu's category list (elsewhere Q stays the game's own key; in battle it lowers the boost) |
| **Ctrl + F10** | Say the screen you are on |
| **F2** | [Learn the mod's sounds](#learning-the-sounds): opens the list of them, in the game's settings, in the title menu and while exploring; F2 again closes it |
| **Ctrl + F7** | Sound test, press repeatedly: a tone on your right, left, in front and behind you, the same placed on the map around your character, the wall bump, then off — to check your headphones |
| **F5** | Check for an update; press twice to install it |
| **F1** | Report a problem: press twice to open the report window beside the game |

### Exploring

| Key | Action |
|-----|--------|
| **Home / End** or **Ctrl + Left / Right** | Navigator: previous / next category — chests, exits, buildings, shops, people, markers |
| **Page Up / Page Down** or **Ctrl + Up / Down** | Navigator: previous / next target in that category, nearest first |
| **Ctrl + Backspace** | The target's direction, distance and floor, and the way there step by step |
| **Backspace** | Walk to the target; press again to stop |
| **Ctrl + Enter** | Walk to the target or stop, like Backspace |
| **Shift + Backspace** | Guide to the target: you walk, following a sound at the route's next point; press again to stop |
| **Ctrl + F9** | What you can do in front of you right now: talk, and which path actions |
| **O** (the game's own radar key) | Radar off / on: the game's minimap and the mod's object and wall sounds together; kept in the save game, like the minimap |

### In battle

| Key | Action |
|-----|--------|
| **1 to 5** | Enemy 1 to 5: name, shield, weaknesses, status effects |
| **6 to 9** | Party member 1 to 4: HP, SP, BP, status effects; “swept away” or “dragged away” right after the name while an enemy has taken them off the battlefield |
| **0** | The turn order from the current turn on, this round and the next, each enemy with its position (the number key that reads it), so two of the same name can be told apart |
| **Tab** | Overview: what is wrong in the party, the worst first (down, swept or dragged off the battlefield, HP at a quarter or less “critical”, HP at half or less, weakening effects such as poison or blindness, SP at a quarter or less), then the enemies broken now; “No problems in the party” when all are fine |

### On the world map (main menu, *World Map*)

| Key | Action |
|-----|--------|
| **A letter, or several** | Finds a place by its name: “fl” finds Flamesgrace. The map's cursor goes there, so Enter fast travels to a visited town; Page Up / Down go through everything that fits |
| **Page Up / Page Down** | Every place of the current list, at first all the map shows, nearest first, with its direction; the map's cursor goes there too |
| **Home / End** | Another list: all places on the map, the towns, the dungeons, the paths, the places where the story goes on, then the eight regions, your own first. A region's list also names the places not discovered yet |
| **Ctrl + Backspace** | The route to the place picked with Page Up / Down, area by area; in the field the exit on that route then says “on the way to …” |

Type the beginning of any word of the name; from the second letter on, letters from inside
a word do as well. Towns come first, then dungeons, then paths. A traveler's name finds the
places recommended to them, and a region's name its places. After two seconds without a
letter a new word begins. Accents may be left out (“hohle”, “hoehle” or “höhle”), y and z
count as the same letter, and spaces, hyphens and apostrophes needn't be typed. While the
map is open, letters are for the search only: the game doesn't get W A S D, E or O there.
The arrow keys, Enter, Backspace and Escape work as always. In Japanese, Korean and Chinese
there is no search.

### Character select

**Page Up / Page Down**, the **arrow keys** and **N**, see
[Choosing your first traveler](#choosing-your-first-traveler) below.

### Controller

With a controller (an Xbox controller, or another one through Steam Input) the mod uses
only the buttons the game leaves free: the right stick, the stick clicks and the
triggers. Everything else stays the game's.

| Button | Exploring | In battle |
|--------|-----------|-----------|
| **Right stick left / right** | Navigator: previous / next category | Previous / next enemy (like 1 to 5) |
| **Right stick up / down** | Navigator: previous / next target | Previous / next party member (like 6 to 9) |
| **Right stick click (R3)** | Walk to the target; again to stop | The turn order (like 0) |
| **Right trigger (RT)** | Guide to the target on / off | — |
| **Left trigger (LT)** | The target's direction, distance and the way there | — |
| **Left stick click (L3)** | The current objective | The overview (like Tab) |

On the world map, the right stick left / right picks the places (like Page Up / Down;
up / down stays the game's zoom), L3 / R3 go to the previous / next list (like Home / End)
and LT says the route. At the character select the right stick goes to the previous / next
traveler, like the game's own LB / RB. A button you give to a game action in the game's gamepad options stays the
game's.

### Developer keys

| Key | Action |
|-----|--------|
| **Ctrl + F2** | Screenshot of the game window to `Win64\op1access_shot.bmp` |
| **Ctrl + F3** | Dump the battle widgets to `UE4SS.log` |
| **Ctrl + F4** | Wall scan around the player |
| **Ctrl + F5** | Dump the main menu's lists to `UE4SS.log` |
| **Ctrl + F6** | Probe the collision trace channels |
| **Ctrl + F8** | The nearest object of any kind, raw |
| **Ctrl + F11** | Dump UHT-compatible headers to `UHTHeaderDump/` |
| **Ctrl + F12** | Dump all live objects to `UE4SS_ObjectDump.txt` |

## What you hear

### Speech and languages

- Every screen is named as it opens, and the focused entry is read as you move.
  Confirm dialogs are read with their question and the selected answer.
- The mod's own words follow the game's text language, also when you change it in the
  game's settings; a language without a translation is spoken in English. Which
  languages there are: [Texts and translations](#texts-and-translations).
- Money is said as a word in the game's language (“50 leaves”); the game itself only
  shows a ⑳ sign, which screen readers can't read. Keys the tutorials and the menus'
  footers show as key caps (“Press Ⓞ”) are said by name (“Press O”).
- Dialogue is read with the speaker's name, story scenes and tutorials too, a tutorial
  with its page (“Page 1 of 3”). When a story page or a tutorial has waited 20 seconds
  for a key, the mod says which one goes on (“Continue with Enter”); a letter says at once
  that Backspace closes it. The drawing at the end of a traveler's story is described.
- Travel banter: when the game offers a talk between your travelers, the mod says its
  prompt with the key it shows (“Press L to hear travel banter”: L by default, P is
  the world map; on a gamepad the Menu button; in the game's keyboard options the row
  “Travel Banter”). Pressing it says the banter's title, then its lines are read like
  any scene.

### Learning the sounds

The game's settings have a category of the mod's own at their end, *Learn game sounds*:
under *Settings* in the title menu, and in the middle of a game in the main menu under
*Miscellaneous*, *Settings*. From the first category it is one press up. **Enter** opens a
list of what the mod plays: a chest, an exit, a building, a shop, a person, a marker, the
walls on your four sides, the thud, the door chirp and the signals for a person you can
talk to or use a path action on. The arrow keys go from one to the next and you hear what
it stands for. **Enter** plays it just as the radar would, **Backspace** closes the list.
The game's music goes out while a sound plays and comes back after it.

The last entries play what else you can hear on the radar: a chest as you walk up to it,
a sound from each direction, the same sound with a wall in between and without, and what
a field, a house and a cave do to it.

The list takes the game's own menu keys, also those of a gamepad. **F2** opens it as well,
in the settings, in the title menu and while you explore.

### Exploring

- **The radar** is on whenever you can walk around, and quiet in menus, scenes and
  battles; like the game, it also goes silent while another window is in front.
  Chests, exits, people, buildings and shops each have their own sound, which comes
  from where the thing is (Steam Audio, 3D), within 25 m. The markers (below) ring with a
  bell: save points, story spots, boss fights. On a marked person, a hidden item or the exit
  toward the objective you hear the bell on top of the thing's own sound. Every time the
  distance halves, a sound gets 9 dB louder, and it repeats faster the nearer it is. A step
  toward something near changes it much, a step toward something far away little, and far
  things are quiet.
  Only right beside a thing, within 1.8 m (people 1.2 m), does its sound come at its
  fastest, one right after the other: a chest every 0.8 seconds there, every 1.1 from 3 m,
  every 1.3 from 5 m and every 1.5 from far away; a person four times a second there, twice
  from 3 m.
  Chests, exits, buildings, shops and markers are equally loud at the same distance; people
  are quieter, as a town has many of them. Something right beside you sounds right beside you:
  on your own floor a thing's height doesn't count (another floor still comes from above or
  below), the last metre makes it louder still, and its echoes are weaker than a far thing's,
  as in a real room. An opened chest is silent.
- **The walls** within 4.5 m ahead, behind and to both sides each have a steady, very quiet
  sound without a break. It is the same sound at four pitches: ahead the highest, then
  right, then left, behind the lowest. The nearer the wall, the louder it gets. A side
  sounds where you would come to a stop if you held that key: a slanted wall you slide
  along and a slope you walk up are silent, a low fence and the edge of a wall that would
  catch you are not. A thud plays when you walk into a wall, and a chirp when you pass
  through a door.
- **Your own sounds** go in `Mods\OP1Access\Assets` (see the `README.md` there).
- **The radar sounds like the place you are in.** The mod measures the room around you
  -- how big it is, how far the walls are, what they and the floor are made of -- and
  works out the reverb as a real room of that size would ring: a small house about half
  a second, a big hall two, a cathedral several seconds with its lows ringing longest
  and the highs dying first, a cave chamber about as long as the game's own cave reverb,
  a narrow tunnel less; outdoors an alley or a street answers, an open field hardly.
  Pews, cupboards and stalls don't make a room small: a second ring of rays above your
  head measures it past them. The great halls the game builds as levels of their own,
  the cathedrals (such as Heiligenbrück's) and palaces, ring as halls, as high as their
  walls and pillars stand. The mansions you explore as dungeons (such as Haus Morlock)
  sound like furnished rooms, not like caves; the arena in Victorskuhl, the theaters and
  the auction room like stone halls. Outdoors the house fronts count by their height: a street
  between tall houses rings, one between garden walls hardly. Snow swallows nearly all of
  it: between snow hills it is quiet and dry, where rock would ring. Sand, earth and grass
  lie in between. In a wood every sound rings on softly from all around, for a good second
  as in a real one. The game's invisible barriers don't count under the open sky, and a
  fence or a hedge doesn't hide what stands behind it. The floor counts as far as
  it reaches, measured all round you: a carpet runner down a stone nave by its share.
  Curtains, banners, upholstery and full bookshelves swallow sound. How much of a sound
  is reverb depends on its distance, as in a real room: the reverb is equally loud all
  through the room, only the sound itself fades with distance, and beyond the room's
  critical distance you hear more reverb than sound -- in a cathedral from about 3 m, in
  a small room from 2 m, in a street from about 6 m, on an open field hardly ever. Under
  the open sky only the sound that stays between the walls rings on, and things beyond
  the critical distance hardly set your street ringing. The reverb is light, and its
  tail comes almost only from where the walls are, indoors and out: the walls stand out
  without the reverb's wash. By a house's door street and house blend: from the doorway
  you hear the room inside ring out, more with the door open. A space beside you rings
  on its own: walking past an alley, an archway or a yard behind a gap, a sound near its
  opening (a person standing in front of it) rings into it, and the space's reverb
  comes back out of the opening, from there; a narrow alley with a flutter between its
  walls. Openings 80 cm wide or more count as far as you can see them, up to 15 m away,
  ahead, behind or across the street; the two nearest ring.
- **You hear the walls around you by their echoes**, as blind people hear walls by
  their reflections. Every radar sound echoes off the walls near you at head height, each
  echo from its wall's direction: a wall right beside you answers a few thousandths of a
  second after the sound, a far one later and softer, stone clearly, wood less, hedges
  and snow hills hardly; low things like fences and tables don't. In a wood the nearest
  trees answer. The floor answers too, from below
  (stone clearly, grass, carpet and snow hardly), and in a house or a cave the ceiling
  from above, later the higher the room. Between two parallel walls -- a corridor, a
  narrow alley -- the echoes run to and fro, ever weaker: a flutter whose rhythm is the
  way across and back. The echoes are strong, so the walls are easy to hear.
- **Walls and houses muffle the radar's sounds.** A sound with a wall between you and it
  comes dull and quieter, more so behind stone than behind wood, and the more the longer
  the way round is: just past a corner hardly, deep behind a wall clearly. Low things like
  fences, tables and hedges don't count, and an open door lets the sound through. So a
  clearly muffled sound means you can't walk straight to it. It never goes silent.
- **Sounds come round corners.** If there is a way round the wall nearby, past its end
  or through an opening, a hidden sound also comes from there, as real sound does: from
  the opening's direction, quieter for the longer way and duller the sharper it bends,
  while its part through the wall gets quieter. So you hear which way leads to it. This
  works for sounds within about 12 m and for one bend.
- **O**, the game's key for its radar, turns the object and wall sounds off and on with
  the minimap (“Radar off”). The game keeps this in the save game, so it stays after a
  restart once the game has saved (an autosave on entering another area is enough).
  With the radar off, the navigator, the walker, the thud and the door chirp keep
  working, and the object count on arrival adds “radar off”.
- **On arrival** you hear the area, its region and how dangerous it is (“North
  Atlasdam Flats, Flatlands, danger level 1”) and how many objects the radar found.
  Door and action prompts are said as they come up, with Enter as the key (“Open,
  Enter”); a person's own prompt names them.
- **The navigator** lists what is around you by category, nearest first, with direction
  and distance (“exit 1 of 3: to North Atlasdam Flats, danger level 1, up, 1486”). It
  says which chests are opened or purple, which targets can't be reached, which are
  inside a building, where exits lead and how dangerous the area behind them is, what
  kind of shop a shop is, and which people lie knocked out after a fight.
- **Markers** are the minimap's icons: side stories with the person's name, hidden
  items, the objective, the exit toward it, save points, travelers to recruit. The
  people the story marks with the bubble over their heads are markers too (“Tavern
  keeper, main story”), though the minimap shows no icon for them. A new
  one is said when it comes up (“New marker: hidden item, right, 3872”). Where an
  optional boss waits, the spot that starts the fight is a marker too (“boss fight”),
  though the minimap shows none; so is the object in a job shrine and the like, which you
  examine with Enter (“object to examine”). A side story's monster that comes only when you
  carry what the story asks for (the Jotunn in the Raureif-Grotte) is a marker once you
  carry it (“boss fight, side story: The Slumbering Giant”).
- **The walker** takes you to the target over a computed route: around walls and
  people, up and down narrow stairs, and through doors, which it opens itself. When
  someone blocks the only way it says who (“Guard is in the way”), and at a chest or a
  hidden item it waits for the game's prompt and tries another side when none comes. In
  a dungeon cut into parts that only its own passages join (Orlicks Anwesen), it plans a
  way through them (“Through 2 passages”) and walks on by itself after each one; the list
  calls them “Passage”. It goes around the spots where a story scene or a boss fight would
  start. When the only way leads through one, it asks first (“The way leads through a
  boss fight. Press again to go anyway”), and the list says “only through a boss fight”.
- **The guide** (Shift + Backspace) plans the same route but lets you walk: one sound,
  the target's own, plays at the route's next point and moves on as you reach it, so you
  can walk straight at it; the other radar sounds pause meanwhile. A chest in a house
  sounds like a chest all the way, also on the way to the house's door, and a target from
  the marker list like the markers' bell. On a long straight way the sound comes from the
  right direction, but never from farther than 10 m, so it stays audible. Far off the route
  for a few seconds, it plans again from where you are; at the end you hear “Arrived”. At a
  shut door it stops at the door: open it, then press Shift + Backspace again.

### Path actions

Facing someone, you hear which path actions you can use on them, and whether one is
done already or not possible. The J menu says the same. The screens of all eight
travelers' path actions are read: what a person carries with its price or chance
(Purchase, Steal), a person's strength and skills (Challenge, Provoke, Guide, Allure,
also when you swap followers), H'aanit's monsters, and what Scrutinize and Inquire find
out.

### Menus

- Title screen, character select, save and load (also at save points), the settings and
  the game over screen.
- The main menu: its categories (the ones you can't open yet say so), the inventory with
  counts, descriptions and whom an item is for, the skills (learning them with their JP
  costs; equipping support skills: each traveler's four slots, the learned ones with
  their descriptions, and the key to take one off), the equipment with what a piece would
  change, the tutorials and
  the Miscellaneous submenu. Coming back from a list, the settings or a dialog, the menu
  says where you are again.
- The jobs screen: each traveler with their job and secondary job, and on the job wheel
  the job, who has it equipped already, and the stats it would give.
- The journal: the travelers' stories and the side stories by region with their progress,
  then a list's entries (“new”, “finished”, the chapter), the region when it changes, and
  the text beside it. W and S move one entry. A and D page, as the game does: first to the
  top or bottom of the 8 entries on screen, then 8 further, so a press may jump up to 8
  entries. An entry loses its “new” once you move on from it. Under “All” the side
  stories come in the game's own order, not by region.
- The objective is read when the menu opens, and with Q in the field and in the menu's
  category list.
- The world map: the place under the cursor (town, path or dungeon, region, danger
  level, whether you have been there) and the chapters recommended there. See the world
  map keys above.
- Shops and inns: the shop's name and your money, the goods with price and how many you
  have, the amount to buy or sell with the total, and for weapons and armor what they
  would change for each traveler. The tavern: the keeper's menu, the party change and the
  story select.

### Battles

The commands, skills and items with their costs, the targets, the boost level, who does
what (also a follower, H'aanit's beast and Tressa's hired help), damage and healing,
breaks, knock-outs, status effects and the results with drops.
Weaknesses come in the game's own tile order, with the unknown ones in place (“weak to
2 unknown, Dark”), so you can tell what an unknown one can still be.

## Choosing your first traveler

*New Game* opens a map with the eight travelers spread over it. You move a cursor between
them, and the traveler it is on shows their name, job and introduction. The one you choose
is the one whose story you begin with.

| Key | Action |
|-----|--------|
| **Page Down / Page Up** | Straight to the next / previous traveler |
| **O / Q** | The same with the game's own keys (RB / LB on a controller) |
| **Arrow keys** or **W A S D** | Move the cursor freely (left stick on a controller) |
| **N** | Where all eight are from here, the nearest first |
| **Enter** or **E** | Choose the traveler the cursor is on; the game asks once more |
| **Backspace** or **Escape** | Back to the title screen |

If you only want to hear about the travelers and pick one, Page Down is all you need: it
goes through all eight and always lands exactly on one.

To explore the map, hold an arrow key. The cursor moves at a steady speed and stops when
you let go, and close to a traveler it is drawn to them, so you needn't hit them exactly.

What you hear:

- **On a traveler**: name, job, path action, talent and the introduction shown beside them,
  as in “Ophilia. Cleric. Path Action: Guide. Talent: Summon”, followed by a few sentences
  about her. The next key press cuts it short.
- **Anywhere else**: the nearest traveler and the way there, as in “Nearest: Cyrus, right
  and a little up”. While the same traveler stays the nearest, the next steps give only the
  way: “a little up”. “A little” is a tap or two, “far” is most of a second or more with the
  key held.
- **While you hold a key**: just the names of the travelers you pass. Everything else comes
  when you let go.
- **At the edge of the map**: “left edge of the map” and the like, before the nearest
  traveler.
- **Enter where nobody is**: “No traveler here” and the nearest one. The game itself does
  nothing there.

## How it works

- **UE4SS** injects into the game (via a `dwmapi.dll` proxy) and hosts Lua mods.
- All policy — *what* to speak and *when* — lives in Lua at
  `scripts/Mods/OP1Access/Scripts/main.lua`. It finds the focused screen through the
  game's UI manager (its active stack), reads the widgets' fields, and hooks a few
  Blueprint functions (talking to a person, the battle's damage numbers and action
  banner, Enter at the character select, the keys of the mod's own menu). That menu is a
  window of a class the game has, its common dialog, on top of the game's UI stack: what is
  on top there gets every menu key, by the player's own key settings. In the game's settings
  it is one more tab in the list the game keeps of its categories.
  Its screen polls run every 50 ms; everything that calls into the game runs on the
  game's own thread.
- **`OP1AccessShim.dll`** is a small Lua C extension with **Prism** (MPL-2.0) linked
  in. It sends text (speech + braille) to whichever screen reader is running, uses
  OneCore/SAPI speech when there is none, and switches over if you start or restart
  your screen reader while the game runs. Speech runs on its own thread, so a busy
  screen reader never stalls the game. The shim also plays the radar through
  **Steam Audio** (`phonon.dll`), hooks the game's dialogue text natively (MinHook),
  fires the walker's collision traces and reads game memory where Lua can't reach,
  each read guarded so a stale address can't crash the game. It reads the keyboard and
  the controller (XInput, through the game's own XInput DLL) for the mod's keys.
- The mod's own texts are English in the code; `Scripts/lang/<language>.po` holds the
  translations (gettext), and `Scripts/worldlinks.lua` the links between the areas that
  the world map's route finder uses.

Without the shim the mod still runs and writes everything it *would* speak
to `UE4SS.log` (lines prefixed `[OP1Access]`) — useful for development.

## Building from source

Requirements: Visual Studio 2022 or newer with the C++ workload (it brings
CMake and Ninja; Prism needs a C++23 compiler), Git, PowerShell 7, the
.NET 8 SDK for the installer, and Python 3 for the translation tool.

1. Fetch the pinned dependencies into `tools\`:
   ```
   pwsh scripts\fetch-deps.ps1
   ```
2. Install UE4SS 4.0.0 into the game (the installer does it, or extract
   `tools\UE4SS_v4.0.0.zip` into `Octopath_Traveler\Binaries\Win64`) and add
   `OP1Access : 1` to `Win64\ue4ss\Mods\mods.txt`.
3. Build the shim and copy it into the game. The game must be closed:
   ```
   scripts\build-shim.cmd
   ```
   This builds Prism as a static library and `OP1AccessShim.dll`, checks that
   `main.lua` compiles, and copies the shim, `phonon.dll` and Prism's license
   notices into the game.
4. Copy the mod's folder into place; the build script does **not** deploy the Lua
   scripts, the translations or the sounds:
   ```
   xcopy /E /I /Y scripts\Mods\OP1Access "…\Win64\ue4ss\Mods\OP1Access"
   ```

A copy built like this has no `buildinfo.lua`, so it doesn't check for updates.
To build a release the way the CI does, run `pwsh scripts\build-release.ps1`.
It writes `dist\OP1Access-<version>.zip`, `dist\OP1AccessInstaller.exe` and
`dist\SHA256SUMS.txt`. More about the build, the installer and the packages is
in [docs/build-and-release.md](docs/build-and-release.md).

### Texts and translations

The mod's own words (everything that isn't the game's own text) are there in:

- English, built in, also for every game language without a translation
- German: `Scripts/lang/de.po`
- Simplified Chinese: `Scripts/lang/zh_cn.po`

Another language is one more `.po` file, see [docs/translations.md](docs/translations.md).

Every text the mod says itself goes through `tr()` / `trf()` / `trn()` in
`main.lua`. After adding or changing one, update the template and the translations:
```
python scripts\i18n.py update
python scripts\i18n.py check
```
then translate the new entries in each `Scripts\lang\<language>.po`.

## Releasing

1. While you work, add your changes under `## [Unreleased]` in `CHANGELOG.md`.
2. On GitHub, open *Actions*, choose *Release* and *Run workflow* on the default
   branch. Choose the part of the version to raise (patch, minor or major) or
   type an exact version. A version in `Directory.Build.props` that has not been
   released yet, like 0.1.0 for the first release, is used as it is.
3. The workflow moves the "Unreleased" entries into a section for the new
   version, sets the version in `Directory.Build.props`, builds everything,
   commits "Release vX.Y.Z", tags it and publishes a GitHub release. The
   changelog section becomes the release notes; the ZIP, the installer and
   `SHA256SUMS.txt` become its downloads.

The mod and the installer look for updates in the latest release of the
repository they were built from. The *CI* workflow builds every push to the
default branch and every pull request and keeps the ZIP and the installer as
artifacts of the run. If the default branch is protected, the release workflow
needs permission to push to it.

## Development notes

- `UE4SS.log` in `Win64\ue4ss` has everything the mod says (`speak: …`) and what it saw:
  `ACTIVE screen`, `RADAR`, `AREA`, `ROUTE`, `NAVWALK`, `BATTLE`, `DLG`, `FINDALL`
  and more. Setting `M.trace = true` in `main.lua` also logs every step of the polls,
  so after a crash the last line names the step that was running.
- [docs/known-issues.md](docs/known-issues.md) lists what is open or untested, by area;
  fixed entries are deleted (the commits keep the history).
- The flat object dump (`UE4SS_ObjectDump.txt`, Ctrl + F12) is the source of truth for
  Blueprint property names, offsets and types; `docs/sdk-dump-procedure.md` covers
  capturing hook targets.
- Two rules keep the game from crashing: game objects the mod keeps between polls are
  stored as handles and checked with the shim's guarded reads before UE4SS touches them
  again (`M.handle`, `M.kept`), and calls into the game run on the game thread
  (`M.in_gt`).
- `build-shim.cmd` links a `luac.exe` (`build\shim\luac.exe`) from UE4SS's
  Lua sources and checks `main.lua` with it; run it again by hand after editing
  (`build\shim\luac.exe -p scripts\Mods\OP1Access\Scripts\main.lua`). It also links a
  `lua.exe` and runs the unit tests in `tests\lua`; `build-release.ps1` runs the
  installer's tests (`installer\OP1AccessInstaller.Tests`).

## Repo layout

```
docs/         known issues, translations, build and release, install state, investigations
src/          C++ shim source (Lua 5.4 and Prism linked in; Speech.cpp, SpatialAudio.cpp)
scripts/      the mod (Mods/OP1Access/: Scripts/main.lua, worldlinks.lua, lang/, Assets/),
              build-shim.cmd, the release scripts, i18n.py and level-links.py
installer/    OP1AccessInstaller (.NET Framework 4.8, WinForms) and its tests
tests/        unit tests of main.lua's parts (tests/lua, run by build-shim.cmd)
packaging/    README and third-party notices of the release ZIP
.github/      CI and release workflows
tools/        build dependencies from fetch-deps.ps1 (gitignored)
dist/         release builds (gitignored)
```

## License

Mod code: **MIT** (see `LICENSE`). The release also contains UE4SS (MIT), and the shim
links Prism (**MPL-2.0**, built unmodified from upstream), Lua (MIT), MinHook
(BSD 2-Clause) and miniaudio (public domain / MIT-0); `phonon.dll` is Steam Audio
(Apache 2.0). Details: `THIRD_PARTY_LICENSES.md`.

Octopath Traveler is a game by Square Enix. OP1 Access is unofficial and not affiliated
with it.
