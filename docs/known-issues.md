# Known issues

Problems noticed in existing features that are not fixed yet. Newest first. When one
gets fixed, delete its entry (the commit message keeps the history).

## Speech and languages

- **The end cards: in a unit test only.** After the last scene of a traveler's story the
  game shows a drawing with the name and "Fin" painted on it (user, 2026-12-23: "a pop-up
  that was not read", after Therion's). It comes in the tutorial's window (UITutorial_C,
  UITutorialTemplate12_C), and the page has no text at all, so M.poll_tutorial had nothing
  to say. Since then a page without text is told by UITutorial_C.TutorialType (@0x2C0):
  38 to 45 are the eight cards, in the order of M.TRAVELERS; the mod says the name, "Fin"
  and a description of its own (M.END_CARDS, written from the pictures ENDING_ENDCARD_00
  to 07). Checked against the game's tables, its enum and its bytecode, not heard in the
  game: each card comes once, at the end of its story. Any other page without text is said
  as "A picture without text." and logged with its number (TUTORIAL picture ...).
- **The credits are only named.** Their screen (StaffCreditWBP_C) is announced as "Staff
  credits"; the names that run over it aren't read. Not seen in a session so far.
- **English was heard only in a short session.** Since 7d483f2 the mod's own words follow
  the game's text language (Scripts/lang/<language>.po, docs/translations.md); de.po
  covers all texts (498 on 2026-11-18) and a whole German session logged no "I18N missing" line. Since
  59f846a the language comes from the game's own setting (KSGameStatics:GetLanguage); a
  switch in the options is followed within 2-5 s (title options to English, field menu
  options back to German, 2026-11-16). Heard in English: the title and load menus, the
  navigator, the main menu and its lists (also the tutorials), the world map, a shop
  ("Provisioner, 3,756 leaves", "Healing Grape, 50 leaves, On Hand 0"), Kit's side-story
  dialogue, the character select, one battle and the game over. Not heard in English:
  the tavern, path-action screens, event menus. Other languages say English until
  someone adds a .po.
- **The speech history keeps the dialogue lines from the pump's PollTalk**: two lines
  within one pump would keep only the last (the shim keeps one line; lines come a key
  press apart, so it wasn't seen). Navigator and menu lines were checked by ear (comma,
  period, Shift+comma, Shift+period); dialogue lines are in the list (a dump after
  Kit's dialogue, 2026-11-16) but weren't listened to through the keys. A line said
  twice in a row is kept once.
- **The game's notifications: in a unit test only.** The reputation (user, 2026-11-20)
  is shown nowhere for good: each town has 25 points (TownTable ConnectionInit/Max), a
  failed risky path action (Scrutinize, Steal, Allure, Provoke) takes 5 (game param
  SUB_RELATION_VALUE), at 0 the townsfolk don't react to path actions until the tavern's
  keeper restores it (ConnectionPrice: Klarach 2000, 1000-100000 elsewhere). The game says
  it only in a notification at the screen's edge (UICommonNotification_C, UI kind 26):
  "Scheitert noch {0} Mal ..." with {0} = points / 5, "Euer Ruf in X hat gelitten." at 0,
  "... hat sich verbessert." after paying. Since then the notification widget is taken
  from KSUIManager:GetList(26) (asked at most every 2 s while there is none, never in a
  fade) and each notice it shows is said, queued (NOTICE log lines). Not heard in the
  game yet: none of these, nor what else the game sends this way. Not built: asking for a
  town's reputation at any time (the save game holds it per town: TownData.ConnectionValue,
  read by the BP function KSSaveGameBP_C:GetConnectionValue, which has an out parameter).
- **The skip hint: said once in the game.** A scene the game lets you skip says "Hold
  Backspace to skip" ("Rücktaste halten zum Überspringen") once as it starts (user,
  2026-11-18: the game shows its own hint only after a key press). The source is the
  game's skip widget, UIEventSkip_C (bytecode): EventManagerBP_C:PlayAfterFadeOut opens it
  with UIManager:Open(101) only when the scene's PlayEventData.EventSkip > 0, FinishPre
  closes it, and a challenge dialog inside a scene closes and reopens it (TempEventSkip,
  RestoreEventSkip). Holding MenuCancel (Backspace or Escape) fills its bar and skips.
  Open = Visibility (+0xB7) neither hidden nor collapsed and Sequence (+0x248) not 2; once
  per scene. The scene's first line, when it comes within 3 s, waits for the hint (the
  shim's TalkQueue; before, a dialogue line always cut off what was being said). Log:
  `SKIPHINT`. In the game (2026-11-18, the scene before the fight with Gaston): the widget
  was closed (visibility 2) in the field, Open(101) made it visible (0, sequence 0) as the
  scene began, and the hint was said; the first line came 3.3 s later. Not seen yet: a
  first line within 3 s (TalkQueue), and that talking to townspeople stays quiet.

## Shops, inns and the tavern

Read since 2026-11-14 (9d527b9, d5c749f, 0b87f8e, 31b89bf, 2f44879, 990724e). Heard in
the game:
- the title and the money, the goods ("Heiltraube, 50 Blätter, Zur Hand 0"), the amount
  picker, the buy dialog, the shop names in the navigator (the tavern counter "Wirtshaus");
- selling ("Alte Münze, 1.500 Blätter, Zur Hand 1", then "Anzahl: 1, Gesamtwert: 1.500
  Blätter");
- the tavern keeper's menu ("Gruppe wechseln, Ausrüstung, Geschichte lauschen, Ruf
  wiederherstellen, Weiterreisen"), its equipment screen, and since bfd782e "Gruppe
  wechseln" and "Geschichte lauschen";
- in a weapon and armor shop, what the piece changes for each traveler (ebe05b3: "Cyrus:
  Phys. Angr. 78 to 85, ..."; "can't equip" for a glaive).

Open:

- **The walk to a tavern now ends at the barkeep — checked in Atlasdam only.** User
  report 2026-11-15: the walk to the "Wirtshaus" went in at the door and stopped there.
  A shop's ShopTriggerBP_C is a 40-unit box just inside the entrance; the barkeep stands
  ~520 farther in, behind the bar. A shop's target is now its keeper: the person whose
  talk event is a system one (PlacementData.EventLabel "SC_SYS_BA0_*" for a tavern's
  barkeep, "SC_SYS_SH0_*" for a shopkeeper), nearest to the trigger. Heard: door opened,
  "Arrived" beside the "Wirtshaus-Wirt", his talk hint up. The inn, the armorer and the
  merchants of Atlasdam have no such person: their trigger is the counter and says "<name>,
  E" there, so they keep the trigger (the walk to the Gasthaus ended at "Gasthaus, E").
  Other towns' shops weren't checked; a shop with a keeper "SC_SYS_SH0" wasn't seen.
- **Opening "Geschichte lauschen" stalls the game once for ~80 ms** ("FAST polls slow:
  [tavern=80]"), each time it opens. The reader's own part takes under 20 ms; a "TAVERN
  story read" line breaks it down when it is slow.
- **The story select when you enter a town** (where a traveler's chapter can begin) is
  the same screen, but wasn't seen there. Party change with more than one traveler (the
  waiting ones, "chosen") wasn't tried: Cyrus is alone.
- **Equipping what you just bought: built, not heard yet.** After buying a weapon or armor
  the game asks "Quarzrute sofort ausrüsten?" (read as a dialog, heard 2026-11-16). After
  "Ja" you choose who gets it on the party panels; that stayed silent (user report). Since
  then the shop's own state is read (GetCurrentState; ESHOPMENU_STATE 10 = the question,
  11 = the choice, names from the game's enum asset, their order checked against the shop
  commands' enum). In state 11 the shop says "Wer soll es ausrüsten?" and the traveler
  under the cursor with what the piece changes for them ("Cyrus: Phys. Angr. 83 auf 94,
  ...", or "kann nicht ausrüsten"), then each traveler you move to; the goods list keeps
  quiet meanwhile and says its row again after. The cursor: the party panel whose
  CursorIcon shows, else QcEqp_CursorPos. Check the log's `SHOP state ... state=11` and
  `SHOP quick equip` lines if it stays silent (the state number is the likely suspect).
  Not seen yet: what the game does after the choice when you bought two.
- **What the inn says after "Bleiben"** wasn't seen.
- The currency word for the ⑳ sign ("3.246 Blätter" heard). The game has no word for
  it, so the mod picks one by the game's text language. Where the words come from:
  - German "Blätter": the user's choice.
  - French: the game's own text.
  - Japanese and Korean: Tressa's skill name.
  - Spanish, Italian and Chinese: guesses.

## Game over

Read since 2026-11-14 (8e180e2) from the object dump and a screenshot of the screen.
Heard on 2026-11-15 (Cyrus alone lost a battle on the flats): "Cyrus down", "Game over",
"Weiter ab letztem Speicherpunkt", Down "Zum Titelbildschirm". Loading a save from the
title after that crashed the game every time until 2b0e87f (kept title widgets touched
after the load freed them); five runs since loaded fine (English and German, the last
with every kept object guarded), the radar idle on the title (0212d98). Since 9d9c1ab
and ec3456c a load says the area and "N Objekte hier" again even at the place you were
("Return to Title" and the same save: was silence), and "Weiter ab letztem
Speicherpunkt" says the object count (a jump to the save point, no banner, so no area).
Since bb11e65 the radar stays idle between "Ja" and the load's fade; since f1ce369 the
area banner waits 2.5 s after a battle and the game over screen marks its text said.

- **A dialog over the world map is untested since dc28732.** After "No" to the fast-travel
  question the menu no longer says "World Map" while the map is still open (review
  finding); the saves had no other town to travel to, so it wasn't heard.
- **The area banner can't tell whether it is on screen.** Its widget keeps Visibility 0
  and IsOpenKeep set after the banner faded (checked against a screenshot), so the mod
  goes by the text changing. A banner shown as a battle began is said up to 2.5 s after
  the battle (f1ce369); the case that put "Atlasdam, Flatlands" between the game over
  items didn't recur in the test after the fix.

## World map, route finder and danger levels

Since 2026-11-14 (ac9584a, a053db5, e6b92ef, 0442d86), tested from the user's save in the
Östliche Atlasdamm-Ebenen after Cyrus' chapter 1 (11 places): Page Up/Down moved the
cursor to Atlasdamm and Enter offered the fast travel; the route to Kammbruch (9 areas) and
"on the way to Kammbruch" at the right exit. Since 2026-11-15 (bfe7faa) Home and End go
through the eight regions with all 147 places. Tested from the academy autosave:
Flachland 16 places, Küstenland and Frostland 19 each, back to the shown places. A route
to a place not discovered yet also worked (Der Pfeifende Wald, 3 areas). Open:

- **Finding a place by typing (2026-12-23): works in the game**, seen in the log of the
  user's session the same day: "st" went to Steingrad and Enter asked about the journey
  there, "at" to Atlasdamm, "so" to Sonnschatt and on through its six hits. The lists on
  Home and End weren't used in it. User, with 114 places on the map: "if I type 'no', do I
  find Nordkamp?" The day before they had paged 20 places on to it three times, and 36 from
  Goldstade. The keyboard hook keeps the letters from the game while the map is up
  (`TypeCapture`, asked for anew at every poll, a second at a time; `src/TypeKeys.h`),
  `M.wm_type` searches. Tested without the game: which keys are kept
  (`tests/cpp/type_keys_test.cpp`), what is found and said, and when the letters are the
  game's again (`tests/lua/worldmap_test.lua`), and the search over the game's 147 names:
  of the 24 towns 22 come first after two letters and all after three in German, 21 and all
  in English; 69 of 70 dungeons are among the first three after three letters. **Synthetic
  keys can't test the rest**: the hook lets them through on purpose (`LLKHF_INJECTED`), so
  only a real key press shows whether the game's cursor stays put on W A S D and E doesn't
  confirm. A and S did stay put (the next jump started exactly from the place before); W, D
  and E weren't typed in that session. In the log: `WORLDMAP typing on` when the map opens,
  `WORLDMAP typed no: 11 places, first Nordkamp`, `WORLDMAP typing off` under the travel
  question and when the map closes. No `typing on` with the map open: an old shim, or names
  without Latin letters.
- **On the map a letter is never the game's.** Whoever has put confirm or cancel on a letter
  in the game's keyboard options needs Enter, Backspace or Escape there. A space goes to the
  game (nothing by default).
- **The map's cursor is at the place with the next frame (2026-12-23), works in the game:**
  the next letter, 0.15 s later, already found it there. It used to glide there in 0.3 s,
  and Enter (`CheckFastTravel`) takes the place nearest to the cursor.
  `WorldMap_C.UpdateMoveTargetPos` ends the move when MoveTargetPosMoveNowTime reaches
  MoveTargetPosMoveTime, so the mod sets it there. `WORLDMAP jump try 1: cursor now …, 0
  from the target` in the log says it arrived; otherwise the mod sets the position itself
  after 0.8 s, as before.
- **The map's name plate stays behind** when the mod moves the cursor: the game changes it
  only when the player does. It shows the last place the player went to until then; only
  someone looking at the screen notices. The mod says the right one.
- **A region's places are ordered by distance**, not by the roads between them.
- (Ctrl+Backspace closed the map only in tests: the key guard lets synthetic keys
  through on purpose, `LLKHF_INJECTED`, so the game saw the test's Backspace. A real key
  press is swallowed.)

- **The route ignores story locks.** It is the fewest exits by the level files
  (`Scripts/worldlinks.lua`); an exit the story still keeps shut (LevelTriggerTable flags)
  counts as open, and an exit whose destination the level file doesn't store wasn't
  found. Only one route was checked, and not walked.
- **The route goal is forgotten** when the game restarts (pick it again on the map).
- **Distances are map units** (Kammbruch "west, 947" from the flats by Atlasdam).
- **Which number is "the" level.** Exits, the banner and the map say DangerLevel of the
  encounter entry for the story progress (1/4/7/11 in the flats by Atlasdam over
  progress 0-4; progress 1 now). The banner itself shows DisplayLevel as icons (1-2
  there). The banner logs the encounter manager's own DangerLevel/EncounterLevel
  ("AREA encounters"), but no area was entered in the test, so they weren't compared.
- **Story destinations list all of a town's chapters**, also of travelers not in the
  party: Kammbruch said "Tressa, chapter 2; Cyrus, chapter 2" with Cyrus alone.
  `DestinationFlag` is set on every unvisited town, not only on the next goal.
- **Fast travel on the way: tried in the game (2026-11-17, from the Maiya caves).** The
  route to "Pfad zur Höhle des Ursprungs" (Frostland) said: "Route nach Pfad zur Höhle
  des Ursprungs: Schnellreise nach Flammhuld, dann 1 Gebiet: …" (9 areas from where
  the party stood). Ctrl+Backspace again put the cursor on Flammhuld ("Cursor auf
  Flammhuld. Enter für die Schnellreise."). WorldMap_C.FastTravelPossible read false
  there, yet Enter on Rippeltiden offered the fast travel ("Nach Rippeltiden
  (Küstenland) reisen?"), so that flag is not the gate; it stays only logged. (The
  synthetic Ctrl+Backspace also reached the game as Backspace and closed the map, a test
  artifact.) "1 Gebiete" is now "1 Gebiet".
- **Fast travel on the way: how it works.** Since this change Ctrl+Backspace
  checks the user's wish of 2026-11-17: fast travel to the town nearest the target, then
  walk. The candidates are visited towns: the map icon is not IsUnreached, and
  the place is an eMAP_T_ row with CanFastTravel. The cooked WorldMapTable has the
  flag on all 24 towns and on one path, eMAP_F_Mount_3_2, which is left out. Of
  those, the one with the fewest areas to the target is used if that is fewer than
  from where you stand: "Route nach X: Schnellreise nach T, dann 2 Gebiete: …".
  A visited town as the target: "X: per Schnellreise erreichbar". Ctrl+Backspace
  again within a minute puts the map's cursor on T ("Cursor auf T. Enter für die
  Schnellreise"). Checked on the real map (test_fasttravel.lua: the cooked tables
  and worldlinks.lua; the Maiya caves from Rippeltiden in 2 areas). Not tried in the
  game. Open: the map's own gate (WorldMap_C.FastTravelPossible @ +0x8EB,
  FastTravelRestriction @ +0x920; per the Blueprint, a follower or the scenario can
  forbid fast travel) is only logged (`ROUTE fast travel: …`), not yet said. Where a
  fast travel arrives in a town with several parts is not known: the count starts
  from the town's nearest part.

## Installer and updates

Since 2026-11-14 (92e6dc0 and the installer commits): the release ZIP, the installer and
the update check with F5 (see docs/build-and-release.md). Not yet checked:

- **No GitHub repository yet**, so no release exists: the CI and release workflows have
  never run, and the installer never downloaded a real package. `build-release.ps1`
  built the ZIP and the installer locally. The mod's side (check, announcement, F5
  twice, installer command line, fallback to the release page, 404 and network errors)
  passed outside the game with a stand-in repository and a stand-in installer. Against a
  fake game folder, the silent install, update (own sounds, `mods.txt` lines and other
  mods stay), another UE4SS build, a running game, detect and both uninstalls passed, as
  did the relaunch from `%TEMP%`. The window opened and closed; `--update --zip`
  installed and asked to start the game.
- **Not tried in the game:** the check at load, F5 and the close after 1.5 s
  (`shim.CloseGame` posts `WM_CLOSE` to the game window; quitting via
  `CloseMainWindow` in tests worked the same way).
- **The installer window** (focus, live region, message boxes) wasn't tried with a
  screen reader.

## Battles

Read since 2026-11-14 (84bfbf6, ece7854): command menus, skill and item lists with
cost or count and help line, boost level, targets, action names, the result screen.
Keys 1-5 read an enemy, 6-9 a party member, 0 the turn order. Tested with Cyrus alone
against one Eissentinel in the study dungeon. Weaknesses in the game's tile order
(1c473c0) heard on the flats: "weak to Bogen, 2 unknown", then "weak to Bogen, Eis,
1 unknown". Not yet seen or checked:

- **Swept off the battlefield: in a unit test only (2026-12-21).** The user, against
  H'aanit 3's dragon (Weißwald): a fighter was swept away ("Drache: Weggefegt") and comes
  back later, but keys 6-9 and Tab didn't show it. Key 6 read "Cyrus, HP 2.634 von 2.634,
  SP 196 von 200, BP 2" while key 0 had him in neither round. BattlePlayerBP_C:BlowAway
  sets IsExceptField (+0x5B0) and Dead (+0x3A9), takes the traveler out of both orders and
  leaves HP and the panel alone (the panel's IsDead goes by HP); DragIn ("Kameradenruf",
  "Geist verflogen", "Herabzerren") the same. Now `M.bt_away`: IsExceptField, the kind
  from CharacterDisease (+0x470, a TMap read raw: 51 BLOW_AWAY, 60 DRAG_IN, by the
  EDISEASE_TYPE value, decoded from the enum asset), else "off the battlefield". Keys 6-9
  say it after the name, Tab ranks it right after down, and the damage line says "Cyrus
  wurde weggefegt" / "Cyrus ist zurück" (log "BT away: ..."; Tab's log "away 51/2"). The
  TMap layout (flags inline at +0x10 up to 128 slots, elements 0x68 bytes, handler at +8)
  is UE 4.18's, not yet seen in memory: if the log says "away nil/nil" while someone is
  swept away, the map read is off.

- **Who does the game's extra actions: right in the game's logs (2026-12-22).** The user:
  "Geduld" (Patience, a hunter's support skill) came with Ophilia's or Cyrus' name, once
  "Angriff: Geduld"; it is always Therion's. The log had it 13 times, each right before
  Therion's own menu, and "Angriff: Doppelschlag" 52 times (Therion's and H'aanit's Second
  Serving after their attack). The banner names who acts by the manager's
  ActionCharacter (+0x8B0), and the game's extra actions don't change it
  (BattleManagerBP): an AdditiveTurn plays from the manager's ActionParam (+0x3E0) with
  its own Enforcer, and Patience's EndTurn puts the traveler first in the round's order
  (InterceptActionOrder type 1) and opens the banner with no action at all. Second Serving
  went to the rule for what a command calls (H'aanit's beast). Now `M.bt_doer`: for the
  six extra actions (AbilityID 1000-1005: Reflect, Eye for an Eye, Incidental Attack,
  Second Serving, Revive, the enemy's Reflect) the ActionParam's Enforcer, when the banner
  is that action's name; for Patience (BT_ABI_NAME_144) the travelers first in the round's
  order. The log's ACTION line says which ("extra action 1003", "first in the order").
  On 2026-12-22 the user believed Patience was still wrong; the logs of the three sessions
  since the change don't show it: 49 battles, "Therion: Geduld" 40 times, each time his own
  menu within a second, and nobody had a turn more than the banners explain. In the save
  only Therion has it equipped (EquipSupportSkill, AbilityID 336). Second Serving came 92
  times as Therion's or H'aanit's, Eye for an Eye 5 times as Primrose's. Not seen yet: two
  travelers with Patience in one round, H'aanit's beasts since the change (still by the
  beast, "Linde: Anspringen").

- **Status effects from the game's own lists: in a unit test only (2026-12-17).** Tab said
  "Therion: bewusstlos, 1 Runde" for ten minutes, Cyrus' and Olberic's effects came and
  went just as late (user, session log 2026-12-17). Keys 1-9 and Tab read the effects off
  the panels' icons (`BuffIcon_C`), and the game leaves those standing when a character's
  LAST effect ends: it only collapses their row (bytecode). Now the panels' own lists,
  rebuilt with every status update (party `BuffListForIcon` / `DebuffListForIcon`, enemy
  `DiseaseListForIcon`), read raw, all entries (a row shows only 4, an enemy's 2); the
  icons only where a list doesn't look like the struct ("BT status list ... unreadable",
  logged once a battle), and then only from a row that is shown. A fallen traveler gets
  no effects (its panel stops updating at 0 HP). Not heard yet: whether the effects now
  come and go on time, an effect with a "×" count ("Konter, 2 Mal"), the worse poison
  ("schwer vergiftet", BattleManagerBP_C.IsFatalPoison). The log line "BKEY overview: ...
  [Therion 6/1 0/3p 10/2x]" lists the raw entries: type/counter, p permanent, x no turns.
- **The attack's weapon: Left heard, Right in a unit test only.** Left/Right on Attack switch
  the weapon, and nothing was said (user, 2026-11-18). Since 42c9b2d Attack says it
  ("Angriff, Speer") and a switch says the new one ("Bogen"), from the item's
  AttributeIconPlate_C (AttributeList, AttributeIndex; the icon table's order sword, spear,
  dagger, axe, bow, staff, unknown, fire ... dark read from the cooked Blueprint). The user
  heard it with Left only: the icons are a carousel with the first one again at the end,
  and NextCommandAttribute counts the index 1 .. AttributeNum (= the list's length) before
  it goes back to 1, PrevCommandAttribute 0 .. AttributeNum-1 (bytecode). Index
  AttributeNum was refused, so Right with two weapons said nothing: since then it is read
  modulo the length. Log: `BATTLE weapon ... index n`. Not heard yet: Right; whether skills
  that carry an element show it there too (then said only with a choice).
- **Defeated enemies: in a unit test only.** Two robbers defeated around 08:44 still
  answered keys 2 and 3 at 08:49 ("Räuber, gebrochen"; user, 2026-11-18): the game takes a
  defeated enemy's panel (BattleEnemyStatus_C) off the screen (BattleEnemyBP_C:
  SetStatusDead -> CloseEnemyStatus, EndStatusUI -> RemoveFromParent, StatusUI = None) but
  the panel object stays, Enemy pointer and all, and the list only checked that pointer.
  Since then an enemy counts for keys 1-5 (and "Enemy n of m") only while its Dead flag
  (+0x3A9, BattleCharacterBaseBP_C; ForceDead sets it with HP 0) is off and its StatusUI
  (+0x658) is still this panel; "Räuber defeated" goes with the damage line when the flag
  comes on. The damage line's names still take every enemy. Not heard yet; not seen
  either: an enemy that flees (its panel ends, no Dead: it just leaves the keys).
- **More than five weaknesses.** The panel has five tiles; an enemy with more is logged
  ("WEAK"). Not seen.
- **Locked weaknesses: in a unit test only.** A boss that calls helpers has its
  weaknesses locked until they are gone (user, 2026-11-17). The tile's WeakLocked flag
  (WeakStatusIcon_C +0x28A) is the game's own. The cooked Blueprint's bytecode sets it in
  SetAttributeIcon(Icon, Lock, Opened, Index) when a tile is made and in
  SetWeakLock(Lock), which plays the Lock or UnLock animation. Keys 1-5 and the target
  cursor said "Schwert blockiert" per tile before; all tiles locked now come out as
  "Schwächen: Schwert, 2 unbekannt, alle blockiert". Since this change the battle poll
  also watches it (every 0.5 s). A change is said with the damage line ("Mikk:
  Schwächen blockiert", "Mikk: Schwächen wieder frei"), and a boss locked from the
  start gets it in the line that names the enemies ("Kampf: Mikk, Schwächen
  blockiert"). Checked against mock panels (test_weaklock.lua). Not seen in a real
  fight yet; log `WEAK lock <name>: <n> of <m> tiles`.
- **Several enemies or party members.** Enemies are numbered in the order of their
  panels (widget order), the turn order lists icons in widget order. Whether both match
  the screen's left-to-right order needs a fight with more than one enemy; four random
  encounters on the flats by Atlasdam (2026-11-16) were all single enemies. Party keys
  6-9 were only tried with one traveler.
- **"N targets" for an all-enemies skill** was not heard: Feuerball against one enemy
  showed a single target.
- **Damage numbers** are read since 2026-11-14 (8aad812), together with healing and
  shield changes: "Eissentinel 55 weak, Eissentinel broken", "Cyrus 26", "Cyrus +500
  HP", "Eissentinel recovers, shield 1". Checked against one enemy. Not yet heard: SP
  and BP recovery, misses ("miss"), criticals (their DamageType is unknown: only
  0/3/4/5 were seen, 3 and 5 say "weak").
- **Not read at all:** what a boosted command does. The boost help itself
  (BattleCommandBoostHelp_C) only holds the word "Boost" and the key hints O / Q, which
  the mod already knows (object dump, 2026-11-16); there is nothing more in it to read.
- **Turn order from the current turn: in a unit test only.** Key 0 said the whole round
  from its start, also everyone who had acted (user, 2026-11-20). Since then it reads the
  battle manager (BattleManagerBP_C, looked for once per battle: FindAllOf, ~80 ms on the
  first press): ActiveCharacter (+0x3D8) and BattleActionOrder (+0x3A0) with ActionOrder
  (+0x390, this round) and NextOrder (+0x3A0, the next round), TArrays of characters read
  raw, and says the round from the active one on ("Jetzt: Therion. Nächste Runde: ...";
  broken ones marked, defeated left out, a follower named). Not checked in the game:
  whether ActionOrder keeps the whole round or drops who acted (both work: the active one
  is looked for in it, else the list is said as it is); the "BT order" log line shows it.
  Without the manager, the icons as before.
- **Followers in battle: in a unit test only.** A follower called with "Rufen" (Meryls
  Mutter, guided by Ophilia, against Heathcote; user, 2026-11-20) was said as "Rufen:
  Physischer Boost" (the call's command), without a name ("Dolchsturm", "Angriff") or as
  the last enemy ("Heathcote: Physischer Boost": "the only enemy left is it"). It is a
  BattleSupporterBP_C with an icon in the turn order; since then the mod finds it there
  without an object search (the icon's Character, its class read raw), names it from
  SupportData.DisplayNameID (+0x708) and sees it leave (SupportFinish +0x77C). Its turn: its
  icon fades, as an enemy's; the only enemy is no longer taken while it fights; its first
  action after the call takes its name (it came with the call, or the menu row it was
  called from). Not heard in the game yet; whether its icon really fades on its turn is
  a guess from the enemies' icons. H'aanit's beasts (BattleTameMonsterBP_C) as before.
- **Who acts comes from the battle manager** (2026-11-30). A player's report: after a
  skill the next enemy's attack was said as "Level Slash: Attack" (also "Defend: Attack",
  "Thousand Spears: Attack"): the rule for what a command calls in found "Attack" in a
  help line ("Attack a single foe ..."). Now the battle manager's ActionCharacter (+0x8B0)
  names the actor; in the user's game (2026-11-29) it was right for all 80 actions
  (travelers, enemies, a follower; nobody for battle-start passives). The help line counts
  only for the row the command came from and only as names ("Feger (Schwertangriff).
  Anspringen (...)", a follower's "Physischer Boost"), and only when the manager can't be
  read; then the old guesses (your input, the only enemy, a fading turn-order icon).
  **Not seen in the game:** which character the manager names for Tressa's hireling and
  H'aanit's beast (Tressa / H'aanit, nobody, or the helper itself: all three are named by
  the menu row, "Veteran Soldier: Swordplay"). The ACTION log line shows it:
  "[party, action Tressa, active Tressa]".
- **Keys 0-9** in OT's own controls were not checked; no side effect showed in about
  10 fights. Q (lower the boost) no longer reads the objective in battle.
- **H'aanit's beasts and the capture** (new game, 2026-11-15). A called beast's attack
  is said with the beast's name ("Linde: Anspringen", before it came out as the enemy's),
  the capture message has no name in front, and the result line says the money in the
  game's language ("Victory. 20 Blätter"). The capture picks its target without a target
  cursor; the enemy whose success rate shows ("Erfolgschance 60 %") now counts as the
  target and its line includes the rate. Heard for stealing in battle (Therion,
  2026-11-15): "Flach-Froggen I, shield 1, weak to Licht, 2 unknown, Erfolgschance 5 %",
  then "Therion: Stehlen", "Ihr konntet nichts stehlen ...". Not heard for H'aanit's
  capture yet.
- **Item drops and knock-outs heard** (2026-11-15): "Victory. 24 Blätter, 4 EXP, 4 JP.
  Items: Anregende Pflaume 1". A party member going down is said with the damage line
  since 744e09a ("Olberic 4, Olberic down"); "back up" after a revival wasn't seen.
- **Two level-ups in one battle: the cause was speech being cut.** The user heard only the
  last one (2026-11-17). Their session log shows both were said: "Sieg. 70 Blätter, 11
  EXP, 14 JP. Tressa erreicht Stufe 5", and a second later "Ophilia erreicht Stufe 8" on
  its own (queued, not interrupting). Right after that the user went back in the history
  and found the first line there. Nothing in the mod cut it, and Prism's NVDA backend
  only cancels when told to. NVDA itself cuts speech at a key press. The key that skips
  the EXP count-up (E, Enter or Backspace, the game's ResultSkip) is also what makes the
  level-ups show. Seen in the game: BattleResultPlayerWidget_C.IsCountUp is on from about
  0.2 s to the end of the count-up, PlayerLevel rises and PlayLevelUp comes on at its end,
  and the flag stays on. So since this change the result line waits for the count-up's
  end (natural or skipped) plus 0.3 s, and says totals, every level-up and the items in
  one line. Fallbacks: 2.5 s without a count-up, 8 s at most. Checked against a mock
  result screen (test_results.lua) and in one battle before this change (`BT result`
  lines, Tressa level 6 at 1.8 s). The unused copies of the widget (level 0, a Japanese
  name) are skipped. Not yet heard: the new timing in the game.

## Walker (user report 2026-11-14)

- **Every chest and hidden item walked to, offline — 2026-12-23, not yet walked in the
  game.** "Unreachable chest" is the report the user makes most often, so all of the game's
  734 chests and 152 hidden items were walked to on the rebuilt collision, from where the game
  puts you as you come in, opened, and walked back from (`scripts/router-sim/chests.lua`,
  `docs/router-sim.md`). With ff9f5bb 727 of the chests and 148 of the hidden items were opened
  and left again, now it is 733 and all 152. One is out of reach from every way in: D_Mount_2_2
  chest 02 lies in the pit in Yvon's birthplace, which only the story gets you out of; from
  inside it the way is found. From 21 other ways in there is none to a chest that another one
  leads to, and rightly: the body let loose there doesn't get to it either (parts of a dungeon
  joined only through another level). What was wrong:
  - *The way ended at the chest's middle*, or up to a cell from it, with a clear line there. A
    chest's solid reaches 120 behind its spot and 50 to each side: from behind, that line ran
    into the chest itself. Zeph's house in Klarach (TrsrBx_River_TS_03 in a niche open only
    at its back), Goldstade's tavern (T_Sea_M_A chest 04, in the corner behind a table), a
    house in Stromfurt (T_River_M_B chest 02, between a bed and a table): the walk ended
    outside the house. Now it ends where the game itself offers to open it
    (`NV.CHEST_BOXES`, `NV.open_face`, `NV.chest_cell`): the box you carry, up to 100 ahead,
    touches the chest's or the one before its lid, from any side, with nothing between that
    can't be walked through. `ROUTE ends where it opens, at (x,y)` in the log. Hidden items
    too, by their own box (HdnPnt_River_TS_01 behind a hedge: "Arrived" 168 from it on the
    wrong side).
  - *From a terrace 200 above the chest* (Goldstade, T_Sea_M_B chest 04) the way ended at the
    railing over it, 150 from it: the trace for the chest's floor began inside its own solid
    and told nothing, so no floor was the wrong one. Its spot is its floor: all 886 stand within
    40 of it (`NV.target_floor`).
  - *The step after "Arrived"* went for its middle, diagonally as well, and then you face
    left or right, past it (the Verfallene Mine, D_Cliff_2_3 chest 03, from behind). Now it is
    the one arrow key it opens with, and with no "Open" after two steps you turn away and
    back: the game offers it only as a touch begins, and takes it away as either of its two
    boxes loses you.
  - *"Another side"* never found one at a chest: the line to it ended inside the chest. And
    often it wasn't even asked: where nothing stops you, the step after "Arrived" takes you up
    to 120 on, and more than 80 from where you had arrived counted as you walking off -- not a
    word more. Now that counts from the end of the mod's own step. A side of the chest you
    haven't stood at comes first, and only a place with room for your body.
  - *The straight way* (no search when it is free; also when a search found none) was three
    lines level with your middle, 112 over the floor you stand on: over every table, hedge and
    fence, and over a wall when you stood a bit higher. In the user's log (Leismühl, 14:04:
    "ROUTE fail", "Walking, direct, total 3798") it ended at a wall 4 s later. Now your body
    goes along it over the ground (`NV.corridor_clear`), and after a search that found nothing
    it must come out on the target's own floor too.
  - *Stuck near enough to the target, so "Arrived"*: this rule came after the step aside, which
    always came first, so it never ran. The logs have it 0 times in 871 walks; instead four
    new routes along the same last leg and "Walk interrupted". Now it is asked first
    (`NV.stuck_there`), for a chest by the game's rule, and once more at the end
    (`NV.walk_gaveup`). A wall is learned right before a chest too: until then what stood
    within 120 of its middle was taken for the chest (Goldstade's terrace has a railing 165
    before it, the same way five times).
  - *Half a step where no whole one is clear* (Stillschnee, House_A, a hidden item behind a
    table): over all four grids the way changed grids only along clear whole steps. Now half
    a step may be clear by itself (`NV.half_clear`).
  - *Stuck on the way*, which was most of what was left: 29 of the walks there and back, 37
    times (35 and 51 with ff9f5bb). The lines a step is checked by pass beside the posts of narrow stairs, through a
    railing and under a low roof over a ramp; the body doesn't. Now the body decides where the
    lines leave a doubt (`NV.route_slice`, "THE BODY DECIDES"): at a step that grazes a wall,
    goes through one only the body's profile sees, or climbs, it is pushed that way first
    (`NV.body_way`). Where it doesn't get through, a little aside (`NV.body_step`: first where
    it goes straight on, and through the middle of a gap); else no step, or, where only the
    pushes say no, a dear one (`S` in `ROUTE cells`): a way that may get stuck beats none. 14 of
    the 1,794 walks have such a step, and one got stuck at it.
  - *Low roofs over a slope* (D_Sea_2_1, D_Plain_3_Job): pushed level, the body gets up a ramp
    under a rock where, rising with the ground, it sticks. For the router the pushes now follow
    the slope 30 at a time, with the head as high as it is there -- you rest on your round
    foot's side (`M.wall_push`, `over`). The wall radar's pushes are as before.
  - *Beside the line.* A waypoint is pushed off a wall only as far as the body gets, there and
    on to the next one (`NV.nudge_wp`; Stillschnee, the landing before the pub's door). The
    spot of a side step is walked to within 12, before 22, and there the body stood at the post.
    An open doorway is gone through along its middle, no longer over the search's own points in
    its frame (`NV.through_open_doors`; the study in Atlasdam). And a way to a chest ends only
    where the body has room (`NV.body_at`; D_Cliff_3_2, a cell 5 from a wall).
  - *The same way five times* (D_Sea_2_1): neither the ray nor the pushes knew what stopped the
    walk, so no wall was learned. The second time at the same place one is, all the same
    (`NV.stood` in `NV.learn_wall`). And the step aside goes to the side with more room, no
    longer to the first free one.
  - *The largest fields.* A search over the whole area has at most 300,000 traces, and 18 levels,
    all of them fields, take more to get through (F_Snow_2_3 941,000). There it ended with
    "search limit reached". Now it goes on over all four grids, as one does that is through
    (`NV.route_shift`, `R.part`), with three times as many. In the logs of 866 walks no search
    has come near the limit yet (60,000 at most).

  Left: three walks that get stuck once, learn the wall there and arrive on the next way.
  F_Cliff_2_1 chest 02, a diagonal that is free for every line; D_Cliff_3_1_A chest 04, between
  two invisible walls; T_Plain_L_C HdnPnt 04, a dear step, the only way on its grid.

  Ordinary walks between house doors, exits and chests, ff9f5bb against now: 706 in the towns,
  899 in the dungeons, 721 in the fields. 11 more are found. Five no longer are; they begin in
  a nook beside a chest or up on a rock, where nobody gets to, and the old way from there got
  stuck. The 1,744 walks to chests and back that both manage take 12.3 s on average, the search
  included (12.2 before).

- **A way that needs one grid here and another there — fixed 2026-12-23, checked on the
  rebuilt collision, not yet walked in the game.** Found while every town's doors were
  checked for the next entry. In Flammhuld (T_Snow_L_A) no way led from in front of House_A,
  (-1390,2580) at -100, up to the tavern's door Pub_A at (-215,890), though the way down was
  found. The stairs up are 100 wide between invisible walls (the body: 80). A grid's columns
  lie 130 apart, shifted by half a cell 65 beside them: two of the four grids fit those
  stairs, and in front of House_A there is room to start only a third. The walk went to a
  spot behind the tavern, 196 from its door.
  - Each grid used to be searched by itself. Now one that searched the whole area and found
    nothing goes on over all four from the same start (`NV.route_halves`, log `ROUTE all four
    grids at once`): along every step that is clear as wide as the body, half a step leads
    onto the next grid. `ROUTE cells` then has cells like `6.5,-12`.
  - A shifted start is searched only if that search didn't come by it (`NV.covered`), and so
    is a start on your trail (`NV.trail_retry`; log `ROUTE your trail 250 back ...: searched
    already`). Until then a target out of reach was searched twice more from there.
  - A shifted start down a ledge, up to 100 below you, no longer counts (`NV.shift_leg_ok`).
  - With no clear last leg from any cell, the walk goes to the nearest one of all the
    searches (`NV.near_leg`), before to the last search's own.
  - After the search without people, one from your trail keeps off the people again.
  Offline, old against new, none lost anywhere: 907 walks between house doors and exits in 48
  town levels, one won (Flammhuld), 1.02 times the traces; 437 in 26 dungeon levels, two won
  (the Obsidian manor, D_Plain_2_2), 1.13 times; 401 between exits and chests on 16 field
  levels, one won (F_Mount_3_1, from a chest to the job shrine), 1.08 times; 1511 from random
  spots in the towns, all as before. The four ways won were walked to their end
  (`follow.lua`). Fifteen walks to a place out of reach, with a trail behind you: 1.7 instead
  of 3.0 million traces.

- **No way to a house's door from most of the town (Leismühl) — fixed 2026-12-23, checked on
  the rebuilt collision of every level with house doors, not yet walked in the game.** The
  user ("the route search is stuck again"): in Leismühl (T_Plain_S) four walks to the tavern's
  door, each "not reachable", also 2500 down the open street. The log: `ROUTE door
  (-1200,-1430) at z 340: its floor on your side -99`. The street before the door lies at 301,
  and a cell counts as the goal only within 300 of the goal's height, so none did.
  - The height came from a trace 60 before the door TOWARD THE PLAYER (`NV.door_walk_z`, made
    on 2026-12-02 for the inn in Victorskuhl). Standing along the house, that spot is inside
    the wall beside the door: the trace begins in a solid and tells nothing. The second look
    began 400 lower, under the street, and found the ground beneath the town.
  - Now nothing is measured toward the player. A door with a mesh of its own says how high it
    stands (`M.house_spot`); at all 117 such doors the floor beside it is within 11 of that.
    A doorway without one is traced once, in the doorway itself (`M.doorway_z`): 11 of 162
    float 260 to 440 over their floor (T_Plain_L_B Room2 to Room4, T_Sea_M_A Inn, T_Sea_S
    House_B, T_Desert_M_B, T_Mount_M_C ...; log: `HOUSE doorway (x,y): its trigger at .., its
    floor at ..`). The walk, the list, the radar and the router's doors all take this height
    (`M.door_pos`, `M.door_list`).
  - Offline, 492 walks from door to door in 70 levels, old against new: 8 found only now
    (T_Plain_S 2 of 6, T_Desert_S_A 3 of 14, T_Plain_L_B, D_Cliff_1_1, D_Cliff_2_1), none lost.
    Two that only the old version "found" (D_Mount_2_3 to StudyRoom21) ended 500 under the
    doorway, which an invisible wall closes.
  - Small and open: the actors `NightLighting` in T_Cliff_S and T_River_S and `OutSide` in
    T_Forest_L_C only switch the light, but lack the mark the mod knows such triggers by
    (`M.house_is_zone`), so the list has a building there, high up, that isn't one.

- **No way out of a tight corner, and from a house's door to no shop — fixed 2026-12-23,
  checked on the rebuilt collision, not yet walked in the game.** The user ("he finds no way
  from here, why not?"); the log had two spots.
  - Verlassene Kathedrale (T_Snow_M_B), (880,679): a corner between a torch, the chest just
    opened and the church's door. Out of it leads one gap, toward -y, 85 wide between torch
    and door; the body is 80. A step's lines lie 84 apart, so the grid and its slides (22,
    44) missed it. A shifted grid's start (815,744) was taken because one thin line passed
    the chest's corner, between chest and torch, 77 apart: the walk stood there, the ray
    after it got stuck saw nothing, no wall was learned, and the same route came five times.
    Now where the lines find no straight step, the player's own capsule is pushed through
    (`NV.body_step`, `NV.body_way`: the wall radar's `M.wall_push`; such a step costs 4 more,
    `ROUTE cells` shows it as a slid one); a shifted start must be reachable that way too,
    and its floor is held against the floor under you, not against the body's middle
    (`NV.shift_leg_ok`); and where a walk gets stuck with nothing before the ray, the body
    says what stops it (`NV.body_stop`; log: "nothing ahead for the ray, the body stops at").
  - How they got in there: the walk's step toward the chest after "Arrived" (0.18 s, 80 on),
    with "Öffnen, Eingabe" already said. No step any more once a chest's or hidden item's
    prompt is up (`NV.item_prompt_up`).
  - Nordkamp (T_Snow_M_A), (430,2560), at a house's door: every shop without a keeper "not
    reachable". Their search has its own ledge rule (`NV.stepin_rise_ok`: the floor halfway
    must lie about halfway); the ramp before the door begins level for 50, so it was 24 off
    (20 allowed). Now what the other routes' rule takes for a slope (`NV.rise_ok`) will do.
  Offline (scripts/router-sim, `chest=`, `leg=stepin`, `follow.lua`) the old version does in
  both spots what the log says, the new one finds the way and walks it (6.8 s to the target
  from the corner). To check in the game: Backspace from that corner; at a chest "Öffnen"
  and no step after it.

- **A person behind a house's wall (the old man in Goldstade) — fixed 2026-12-21, checked
  on the level's rebuilt collision, not yet walked in the game.** The user (Goldstade,
  T_Sea_M_B, "check the old man's position"): the old man (NPC_TSeaM_B_N003A, placed at
  (550,1200,356), HouseInFlag on) stands in the side wing of the house of
  HouseEnterTriggerBP_House_Yashiki_C. It is an L: the main room behind the door at
  (640,800) (inside is +x),
  and a wing on the STREET side of the doorway plane, open to the main room; its walls are
  blocking volumes, which only the capsule's profile sees. His position and "in einem
  Gebäude" were right. The walker went to the door and opened it, then from the doorway
  routed outside along the house to the wing's outer wall (`ROUTE cells from (607,821):
  -1,0 -1,1 0,2x`). A cell within one cell of a person was the goal with nothing traced to
  them, so "Angekommen" came 165 from him with the wall between and no pick ("Hier nicht in
  Reichweite, versuche eine andere Seite"). The next side, inside the wing, was reached by
  a step through that wall (`0,1S`): within 250 of the target such a step cost 8. Now:
  - a person's last leg is traced (`NV.leg_target` "person") at head height: 150 over the
    floors, by the capsule's profile, to 60 short of them. Walls and shelves block it, a
    counter doesn't;
  - a step through a wall costs `NV.SOFT_WALL` near the target too;
  - at the target's house door, not in yet, the walk (and the guide) first steps through
    the doorway to 170 past its plane (`NV.walk_in_first`), then routes on from inside.
  Offline (scripts/router-sim, new `leg=person`): the game's route came out cell for cell.
  With the door open (`open=650,800,400`), from (607,821) it is now `1,0 1,1 1,2s`
  (inside), and from the step's end (820,800) `1,1xt 1,2s 1,3 0,3 -1,3`. From the doorway
  itself (648,811) it still went round outside (`-1,1xts -1,2 -1,3S`): hence the step in.
  To all 38 people placed in this level the routes are the same but three, none lost;
  compare.lua's 900 random searches on three towns: no change. To check in the game:
  Backspace on him -- "... ist in einem Gebäude. Route zur Tür", the door opens, "Erst
  durch die Tür", then a route inside to him; the log says `NAVWALK into the house first`,
  and Enter talks to him.

- **Houses whose inside was taken for the street — fixed 2026-12-21, checked offline, not
  yet walked in the game.** The user (Stillschnee, T_Snow_S, "ich komme nicht ins Haus"):
  the walk to the story's goal "Zu Susannas Haus gehen" (the marker EventTriggerBP_C_1 at
  (1300,-700), its box SC_MS_MAR_020800 right behind her door) ended in front of her door's
  porch: `NAVWALK learned a wall from (1180,-709) to (1180,-509)`, four new routes,
  "Unterbrochen". The log's `HOUSE HouseEnterTriggerBP_Susanna ... mean(719,-350)
  plane=n(-1.00,-0.00) off=10 side=room ... target_in=false(room)`: the room box was the
  door's Actor_Room -- but that list is what the game shows from OUTSIDE (the facade, the
  door, snow and fog in the street; the blueprint's SetupHouseIn un-hides Actor_Def, the
  room), and its mean in the street turned the doorway's inner side round. The goal
  counted as outside and the router went for it through the house's wall (an `S` step:
  pawn-only BlockingVolumes frame the door). A survey of all 285 doors of the game
  (scripts/level-dump.py) found 29 turned so. Now `M.house_box` takes Actor_Def's parts
  near the door (no fog, light beams, effects, sounds; Actor_Room's as before for a door
  without such a box: most dungeon doors, and small houses listing 2-4 parts in a row),
  and `M.house_plane` the game's own rule, IsHouseIn: inside = the BorderBox's forward
  side. Over every level, of 478 room parts in front of 114 doors 468 now count as inside
  (335 before), and the street right in front of a door at no door (21 before). The
  walk's leg to the door also keeps the goal's own event box out of "an event on the way"
  (`NV.goal.fx/fy`). Offline: Susanna's door with the level's lists
  (tests/lua/house_side_test.lua) and the route to her door on the rebuilt collision ends
  in the porch (1100,-710) without an `S` step. In the game that first fix still failed
  (user, the same day): `room=7 def actors x-186..686 y-480..1144 z100..112` -- the room's
  parts hang on the room's shell (Co_R_Snow_Susanna, half scale), and `shim.ActorLoc` reads
  a root component's RelativeLocation, relative to that shell (645 of the game's 765
  Actor_Def parts hang on something). The plane was right by then (`side=game t105`), the
  box not, so the goal still counted as outside, and the walker pushed into the shut door
  from the porch. Now an attached part's place comes from the engine
  (`M.actor_world_pos`: AttachParent +0x100 set -> K2_GetActorLocation); the unit test
  feeds the relative places as the game does. To check in the game: Backspace on the goal
  -- "... ist in einem Gebäude. Route zur Tür", at the door "Öffnen, E", E, Backspace
  again walks in, and the scene begins; the log's `HOUSE` line says `9 def actors
  x1100..1590 y-1140..-260 z600..606` and `side=game`.

- **Events on the way — built 2026-12-21, checked on the Weißwald's rebuilt collision, not
  yet walked in the game.** The user (Der Weißwald, D_Snow_2_1): on the way to a chest
  behind the boss they had walked into the boss fight. The chest (TrsrBx_Snow_D21_07 at
  (5140,350)) lies on a plateau, and the story's box BOX_DSnw21_M_000A (at (3780,910), 500
  x 200, SC_MS_MAR_020600, spawn flags 5404/5405) sits at the top of the ramp up to it. The
  router now reads every EventTriggerBP_C whose event would start (`M.evt_box_fires`: the
  spawn flags, GetTriggerEnable, then events A-E the way IsEventCheck tries them -- their
  flags, the items of types 2/14/15; an examine box (type 1) and an empty slot don't count)
  and makes a step into its box (+80) cost 1000. A way through one found in a smaller box
  lets the whole area look for a way round first (`NV.evt_widen`; if that runs out of
  traces, the way through). The walk asks before it starts (`NV.evt_gate`: Backspace again
  within 30 s goes; after that the same target and event go without asking in this area).
  Offline (scripts/router-sim, `eventbox=`): from the save point and from chest 03 no way
  round in the whole area, so the walk would ask. Not followed: events that need a person
  you lead (types 3, 9, 16, 17) count as not starting; a box the game hasn't spawned yet
  isn't known. To check in the game: chest 07 from chest 03 -- "Der Weg führt durch ein
  Ereignis der Hauptgeschichte. Nochmal drücken, um trotzdem zu gehen", the list "nur
  durch ein Ereignis der Hauptgeschichte", the log `ROUTE goes around 1 events` and
  `NAVWALK asks first`.

- **The purple chest in the Höhle der Echsenmenschen — fixed 2026-12-19, checked on the
  level's rebuilt collision, not yet walked in the game.** The user (D_Desert_2_1, beside
  chest 07 at (-188,1489), floor 551): chest 10 (TrsrBx_Desert_D21_10 at (-2210,-480),
  floor 52) "Nicht erreichbar" after the whole area and the shifted grid (`ROUTE fail
  traces=99893 pops=2092 ... ledges=538`). The chest lies at the end of a low tunnel
  (ceiling ~275-300), and the tunnel begins with a bend at ~40 degrees, ~100 wide,
  between two blocking volumes. On the player's grid the only step through it was a
  diagonal whose two straight steps beside it ended inside the volumes, and the corner
  rule (a diagonal needs both open) shut it. Rebuilt offline: from the plateau above the
  bend NOT reachable; from the chest out NOT reachable either (pops 36): the start's floor
  was traced from 160 over the capsule, inside the tunnel's ceiling, every first step a
  "ledge", and no shifted grid started. Since then a diagonal whose two straight steps
  beside it are both shut is a step on level ground (its ends and the floor halfway within
  45) when the body fits (`xt` in `ROUTE cells`, `xts` where it grazes a wall); the
  start's floor is traced from the capsule's middle, a shifted start's again from 55 over
  the start where 160 over it lies inside something; a shifted grid that failed is
  followed by the other two (not for the search without people or the trail's searches;
  since 2026-12-23 one search over all four grids does that, `NV.route_halves`);
  and the floors those diagonal steps measure are cached apart (the cache is per cell and
  200 high band, and in a first version a climb on a steep slope, F_Snow_2_2, took the "no
  floor" such a step had measured from 160 lower: the route went round). Offline now, from
  every start on a grid of spots: plateau -> chest 75 of 75, tunnel -> plateau 92 of 92,
  the strip before the bend -> chest 47 of 47 (before: none). `compare.lua`: 1200 random
  searches on eight levels, none lost, 24 found that weren't (22 in Steingrad, through one
  narrow diagonal at (1594,-1851) and a steep drop after it, neither seen in the game), one
  longer (Steingrad, 483 -> 1057: the start's own grid now finds the way through that
  diagonal, before only a shifted grid found the short one). The bridge on the way from
  the user's spot (BPI_Com_Bridge_E2) collides by its triangles, in the rebuild since
  2026-12-22: the whole way is found there too, (-188,1489) to the chest (pops 2205) and
  back (1401). To check in the game: walk
  to the purple chest from chest 07; the route goes through the bend (an `xt` among the
  `ROUTE cells`), and back out of the tunnel from the chest.

- **Under the bridge in the Grab des Imperators — fixed 2026-12-15, checked on the
  level's rebuilt collision, not yet walked in the game.** The user (D_Snow_2_3, Therion
  in the party): the purple chest (TrsrBx_Snow_D23_01 at (-2150,-11770), floor -99) "Nicht
  erreichbar", from the entrance and again from the boss's side, each time after the
  whole area (`ROUTE fail traces=24400 pops=823 ... no-room=333`). The only way down to it
  is a ramp (y -13100..-12800, from 301 at x -800 to -99 at x -1700) that runs under the
  bridge of the corridor above; the bridge's beams hang from 205 to 295, the ramp's floor
  is at -30 under them. A cell's floor is traced from 160 over the floor before, which
  there lay inside a beam: a hit at once, the "floor" in the beam, no room -- the ramp
  ended at the bridge. Rebuilt offline (`route.lua`): NOT reachable from the entrance,
  pops 797; from the ramp's top the chest was found, and the entrance found the ramp's
  top. Since then a cell whose trace began inside something and has no room there is
  traced again from the knee (55 over the floor before), and taken with room for the body
  (`under-beams=` in `ROUTE ok` / `ROUTE fail`); the ledge rule's probes the same. A start
  floor with room stays as it was: steep steps whose next top lies over the trace's start
  (Victorskuhl, T_Forest_L_A) need it -- a first version that always looked again lost
  that route. Offline now: from the entrance found (pops 522, 4 cells under beams), from
  the boss's side found (829). `compare.lua`: 1200 random searches on five levels, none
  lost, the routes as long but one here, a little shorter. To check in the game: walk to
  the purple chest from the entrance; the route goes down the ramp (`ROUTE ok ...
  under-beams=` over 0).

- **Through the pub's wall in Stillschnee — fixed 2026-12-13, checked on the level's
  rebuilt collision, not yet walked in the game.** The user (Therion's party, T_Snow_S):
  "Grüblerisches Mädchen" not reachable. The walk left the pub through its door, then the
  route went back in and diagonally out through the pub's west wall beside the door
  (`ROUTE cells ... 1,0 0,-1x`). That wall only the capsule's profile sees, and diagonals
  were traced on channel 0 alone; both straight steps beside the diagonal were open, the
  door jamb stood in the corner between them. The walk bumped five times and learned a
  wall 200 long across its way each time; two of them, learned at the jamb at 30 degrees,
  ran through the doorway from outside and from inside, and every search failed
  ("Nicht erreichbar"). Rebuilt offline with the door open (`route.lua ... open=`), the
  search gives the game's cells exactly, and the five learned walls (`wallacross=`) the
  game's failure. Since then: a diagonal the profile calls blocked is no step; a straight
  step whose centre line goes through such a wall is "wall" (`S` in `ROUTE cells`), 25
  like a shut door, a side line's graze stays "soft" (8); a learned wall follows the
  surface (two more traces 40 to each side: along their hits, or from the hit toward the
  side that hit, ending at a jamb) -- `NAVWALK learned a wall from (x1,y1) to (x2,y2) ...
  sides a/b` in the log. The five bumps give walls along the wall, the doorway open, and
  the way along the porch is found. `compare.lua`: 900 random searches on three levels,
  none lost, every route as long. Left: from some spots inside the pub (rows 60 off the
  doorway's middle) the search finds no way out once both jambs are learned -- the porch
  is 90 wide, and the shifted grid that fits it is not tried after one that explored the
  pub (since 2026-12-23 the search goes on over all four grids, `NV.route_halves`; these
  spots not tried again). The walk leaves a house through its door before it searches, so
  only a walk that got stuck inside meets it. To check in the game: from the pub to the
  girl, the route along the porch (`0,-1s ...`) and no bump.
- **The rope bridge in the Mountain Pass — fixed 2026-11-24, checked on the level's
  rebuilt collision, not yet walked in the game.** A player's report on 0.1.0: in
  Olberic's chapter 1 every way from Cobbleston up to the Brigands' Den was "not
  reachable" (F_Mount_1_1; the user had walked it before). Rebuilt from the level's files
  and searched with the router itself (docs/router-sim.md): the rope bridge's deck is
  invisible slabs that channel 0 doesn't see, and at its south end the cliff top runs on
  under it, 200 lower, with just room to stand between them. The deck's first cells took
  that ground as their floor, and the way over the bridge broke off. Routes before
  1d2e021 went along the top of the bridge's invisible side rail, which the ledge rule
  now refuses. Since faefe56 a drop of more than a step on channel 0 asks the capsule's
  own profile for a floor within a step of yours (nav_ground). On the rebuilt level all 10
  spots the player tried from reach the exit over the deck's middle (0.1.0: none). Likely
  also behind the failed searches "before the cave" of 2026-11-18 (next entry).
- **"Searching the whole area", then no way, by a chest -- the search starts from your trail
  since this change, in a unit test only.** In Olberic's chapter 1 (2026-11-18), twice right
  after the walker had led to a chest and it was opened, every search from there failed:
  in a corner by the chest (walls 30 to both sides) the router got out into a pocket of 24
  cells (Räuberhöhle, after the "Schwarze Kappe"), and of 785 cells with the targets
  1300-1800 above (before the cave, after the "Lichtseelenstein"), through the box, the
  whole area, the shifted grid and the search without people. The background checks then
  called every target "not reachable". 300 further back the same targets had a route at
  once: the grid is anchored where you stand, and from a tight corner it doesn't get out.
  Now the pump keeps your trail (a point every 100 of your way, `NV.trail_add`; a new one
  in a new area, after a jump of 800 or after a scene that moved you). A walk search that
  failed starts again, the whole area at once, from a trail point 250 back ("Searching again
  from a bit further back", log `ROUTE again from your trail`), then 700 back; the walk goes
  back along the trail first ("..., back a bit first"). A background check that failed in a
  pocket (under 3000 cells) does the same before it says "not reachable". test_trail.lua
  (30 checks); not yet tried in the game. Since 2026-12-23 only from a trail point the
  search over all four grids didn't come by (`NV.covered`).
- **An arrow stuck after a battle — fixed 2026-11-16, not yet seen in the game.** A random
  encounter stopped a walk ("Walk stopped" as the battle began). The walker let go of "up"
  then, but the game missed that release: after the battle the character walked off alone
  (the pawn's input stayed 1.00) and pushed into a corner, and each new walk said "Walk
  interrupted" a second in, because its "down" against the stuck "up" made no input. Now
  each arrow let go as a battle, a scene, a menu or a fade takes over gets a second
  key-up 0.3 s after the field is back and once more a second later (`NAVWALK key-up
  again` in the log, with the input before it), and a walk without input first lets go
  of the arrows it doesn't hold before it gives up. Mock tests pass (19). Not seen yet:
  a walk into a battle with the new code — the log line should show input 1.00 at the
  first key-up and the character should stand still after the battle. Pressing the stuck
  arrow once also frees it.
- **A chest below an invisible ledge — fixed 2026-11-16, not yet seen in the game.** In the
  North Atlasdam Flats a chest stands a step below a grassy ledge, next to a big rock. From
  above every route took a short "soft" step through the ledge's invisible wall (channel 0
  doesn't see it, the pawn trace does, and such a step cost only 8); the walk got stuck
  about 300 short and planned the same way again, although a way round from below exists
  (found once, 21 cells, before a battle cut it short). Now a walk that gets stuck with the
  pawn trace hitting straight ahead learns a wall 200 long for the area (`NAVWALK
  learned a wall` in the log; across its way until 2026-12-13, along the surface since,
  see the pub in Stillschnee above). No route, straight walk, background check or
  escape step crosses it again, and soft steps cost 30 there after that (not within 250 of
  the target, where its own collision makes them soft). In the mock router a long invisible
  ledge is crossed by a soft step at first and gone round after one learned spot. Not seen
  yet: the walk to that chest should get stuck once, learn the wall and go round.
- **The first step of a route on the shifted grid can bump.** Since 2026-11-14
  (bc28ced) a failed search runs again on a grid shifted by half a cell, and the walk
  then goes from where you stand to that grid's start first. Twice that first waypoint
  was skipped after a short bump ("wp 2 skipped at 52 (no closer)"); the walk went on
  both times. The shifted start only needs a clear centre line, not the full body
  width. (Since 2026-12-23 the body has to get there, `NV.shift_leg_ok`, and a shifted
  start is searched only where the search over all four grids didn't come by.)
- **Freeing itself works, but no real wedge was found to try it on.** When a re-route
  fails, or a first route dies at the start (<= 3 cells), the walker takes up to 3
  steps into open directions, each with a new route ("Trying another way"), before
  "Step aside" (0fa43cb). Forced once with a test flag: three diagonal steps and a new
  route from each new spot. A real corner (walls at 30 up and left) did not box the
  router in at all, so it was not needed there.
- **Wall bumps: mostly fixed, a few checks left.** The cause was OT's invisible walls,
  which the router's channel 0 doesn't see (channel 1 and the capsule's "Pawn" profile
  do, CHPROBE on every bump). Since 2026-11-14:
  - 8-neighbour routes with a cost near walls; a step the Pawn trace calls blocked costs
    8 instead of being a wall (all 7 study chests reachable). Since 2026-12-13: 8 for a
    side line's graze, 25 when the centre line goes through the wall, and a diagonal the
    Pawn trace calls blocked is no step (the pub in Stillschnee, above).
  - Waypoints are pushed off walls before the walker heads for one; a waypoint it gets
    no closer to for 0.35 s is skipped.
  - Steering follows the leg's line, and routes stop 110 short of the target instead
    of running into a chest.

  The study's bump spot, the three chest walks and the Atlasdam walks (library,
  guards, a building upstairs) ran clean. Counting a waypoint as reached once the
  walker is past it (f5d23e7) works: in about 45 walks since, no waypoint was skipped
  for "no closer" (before: 2 in a handful). Not checked yet:
  - Long walks in the dungeon: random battles stopped every one of them after 10-15 s.
  - Other towns and dungeons.

  Planning is fast since 2026-11-14: the shim fires the traces natively (0.010 ms each
  instead of 0.087 through UE4SS). The study's long chest route took 0.8 s instead of
  5.6 s, and a town search that failed took 1.5 s instead of up to 16. A grid kept per
  area is no longer needed for speed.
- **A house counts by its door itself: in a unit test and offline only (2026-12-02).**
  Victorskuhl's inn (T_Forest_L_A): its HouseEnterTrigger stands 56 in front of its door
  and 440 over the street (the level file: trigger (-2137,-1397,1240), its DoorObj
  MrmMD_Anim_Door_A_Inn (-2081,-1394,800)); the inn is used at its door, its shop trigger
  Forest_L_A_SHOP_00 at (-2120,-1395,840). The doorway plane (the trigger's BorderBox) went
  through the street, the counter counted as inside, the walk went for the trigger's z 1240
  and no street cell matched it. Now the plane goes through the DoorObj (M.plane_at_door,
  `HOUSE ... at its door (moved 46, z 840)`), the walk, the list and the radar take the door
  mesh's spot (M.house_spot), and a door's goal height without a door mesh is the floor in
  front of it (NV.door_walk_z; since 2026-12-23 the doorway's own, M.doorway_z, see above).
  Offline (the level's collision rebuilt) the router reaches the counter from where the walk
  failed. **Not seen in the game:** whether the game's
  prompt for the inn ("Gasthaus" / its counter) shows there; the inn's BorderBox floats 4 m
  up, so the game's own "in the house" switch may never trigger for it.
- **Open doorways: in a unit test only (2026-11-30).** Haus Morlock's study rooms
  (HouseEnterTriggerBP_StudyRoom33..44) have no door of their own (no DoorObj), like the
  academy's inner rooms. The router crossed them by door edges and the walk stopped at
  each: 2 s of pushing for a prompt that never came, then a search from the threshold
  that found nothing and sent it back to the same door, and in the end "An der Tür.
  Öffnen, dann wieder Rücktaste". Now a door without a door object (M.door_list .open)
  costs 2 instead of 25, is no stop (NV.route_first_door) and gets the doorway's middle
  line as waypoints (NV.through_open_doors). Not walked in the game yet; log
  "ROUTE through open doorway".
- **Doors from inside: only the open case is checked.** Leaving the Atlasdam library
  works since 2026-11-14 (af2f147). Its door was open every time: the walker walks on
  when 2 s of pushing into the doorway bring no "Öffnen" prompt, and steps through
  first when the route from the threshold fails. A door shut from inside (the library
  on 2026-11-13) should show the prompt and open by itself as from outside, but that
  was not seen again.
- **"Leaving the building first" outside a house — FIXED 2026-11-15.** After Therion's
  intro, outside the pub in lower Felsfall, the walker said
  "Leaving the building first" and led to the door of another house 1100 away. That
  house's doorway box sits 10 units OUTSIDE its door, so the street in front counted as
  its inside. Now the inner side comes from the room's own parts (their mean, when it is
  150 or more off the doorway), and "you are in this house" from the game's own flag
  `HouseEnterTriggerBP_C.IsHouseEnter` (+0x4B2). Checked: false at every door outside
  (the walk went straight on), true inside a house in Felsfall ("Leaving the building
  first. Routing to its door, 406"), false again in the doorway, then on to the exit.
- **Narrow stairs — FIXED 2026-11-15, one town checked.** Lower Felsfall's long stairs up
  to Felsfall are about 118 wide between their walls (wall tick: right 30, left 88). The
  router needs a corridor 84 wide around a cell centre and cells are 130 apart, so only
  a 34-wide strip of centres fits; neither the grid nor the half-shifted one hit it, and
  the exit was "not reachable". Now a straight step whose centre line is clear may slide
  its corridor sideways by 22 or 44 (with a side step first when it enters from open
  ground); slid steps the player's own collision profile calls blocked are left out.
  In a mock test passages 118 wide are found at any offset (56-65 by the shifted grid),
  a 70-wide gap stays shut, an open street is unchanged. In the game: pub -> exit up
  (planned in 0.8 s, walked 5460 in one go), the stairs down and up again. Routes near
  walls now cost more traces (3500-7000 instead of 1500-3500 here; still under 1 s).
  Not checked in other towns or dungeons yet.
- **People in the way — FIXED 2026-11-15, a few walks checked.** The router's traces
  don't see people (only the player's own collision profile does), so routes went right
  through them and the walk bumped; in lower Felsfall the Armer stands in House_A's
  doorway, in Felsfall an old man in another house's door. Now walks and directions keep
  70 from everyone in the area except the person walked to. When that leaves no way, the
  same search runs without people, and if that finds one the walk names who is in the
  way. A way to a door also checks its last step. Heard: "Armer is in the way" (to the
  villager in House_A and to its door), "Alter Mann is in the way" (Felsfall). Walks with
  2 and 13 people around (pub -> Felsfall, across Felsfall to the Ravus gate, to the
  Alte Frau) ran clean. Open:
  - People who walk around are taken where they stood at the start; a walk that bumps
    into one routes again from the new positions.
  - The list's background check leaves people out (they move), so a target behind
    someone still says nothing until you walk.
  - Such doors are probably shut by design: nothing tells whether the person ever
    moves.
- **The side step in front of a person is untested.** When stepping straight toward
  a person behind a counter gets no closer, every other try steps sideways to stand
  square in front (Mercedes is picked at 161 with 26 to the side, not at 166 with 48).
  In 6 walks to people the route already ended in front of them, and the talk range was
  reached each time without it.

## Path actions

All eight were tried in the game on 2026-11-15 (e46c615). A test session put the other
travelers into the party in memory, without saving: the party lists in
`KSSaveGameBP_C.PlayerParty` were set while still in the flats, then fast travel to
Atlasdamm made the game set up the new party's path actions. Heard: the hint ("Path
action, Wache: Studieren; Kaufen; Stehlen; Herausfordern"), the J menu, Purchase and
Steal (list, item, price or chance, description, question, cancel), the questions of
Challenge, Provoke, Guide and Allure with the person's panel ("Wache. Stärke 4 of 10.
Fertigkeiten: Verteidigungshaltung. Rufbereit 9"), a successful Guide and Allure, a
failed Allure, the question to swap followers ("Now: … New: …") and Inquire's result.
Open:

- **Tried in new games (2026-11-15):** H'aanit (Provoke with its battle, the beasts list
  in battle "Waldfuchs, 5 left", the capture question and a capture), Tressa (a real
  purchase: "Flasche mit Wein, 50 Blätter, bought") and Therion (a real theft:
  "Händler. Feuerseelenstein. Erfolgschance: 100 %. Diebstahl versuchen?", then
  "Feuerseelenstein, Erfolgsrate 100 %, stolen"). Each new game needs its intro pressed
  through (5-8 minutes of Enter).
- **Tried with a test party in Atlasdam (2026-11-15):** a failed theft (Therion at level
  3: "Lebhafter Ohrring, Erfolgsrate 15 %", the question with "(Euer Ruf in dieser Stadt
  wird sich verschlechtern, wenn dies misslingt.)", then "Wache: Heda! Was glaubt Ihr, wo
  Ihr hier seid?!" and the tutorial about the town's reputation), and Olberic's duel
  against a guard ("Wache. Stärke 4 of 10. Diese Person zu einem Duell herausfordern?",
  the whole fight read). Olberic lost; the mod says no "lost" of its own, the game's line
  "Olberic: ... Ein bedauerliches Resultat." tells it.
- **Not tried:** the haggling message "Erfolgreich gefeilscht", releasing a beast,
  parting from a follower, and the follower's own entries in the J menu.
- **The balloon's cross ("not possible")** showed for the tavern keeper's Scrutinize and
  for a child's Provoke, Guide and Allure. A level lock shows nothing: Olberic's
  Challenge only said "Ihr müsst mindestens Stufe 7 erreicht haben …" when tried.
- **Opening a path-action list stalls ~80 ms once** (`[fcscreens=88]`), like the tavern's
  story select.
- **Inquire's header "Alfyn: Erkundigen" isn't said**; its result is read like
  Scrutinize's.
- **"Talk, ???" for a figure you cannot talk to** (user report 2026-11-13) — FIXED, not
  confirmed: at the academy entrance the game picked an invisible helper from the
  always-loaded ResidentGame level; Enter did nothing. Without a path action the talk
  hint now needs a character the npc category counts as talkable, and never a hidden one.
  On 2026-11-14 the walker went in and out of the academy door twice without any talk
  hint, but the filter never fired either, so the exact spot was probably not hit.
- **"Talk, <name>" hint and its sound were never heard by a person.** With Cyrus nearly
  every NPC offers Scrutinize, so in testing the path-action chime played every time; the
  talk-only branch only ran for the save point ("Save point" + the generated pop,
  cue 9). By the generator formulas the pop was ~6.5 dB below the chime; since
  2026-11-14 it is ~2.7 dB below (louder, a bit longer). Whether that is right needs ears.

## When the radar comes back

- **The prompt's target after a scene: crashed once, fixed, not tried again.** (User
  2026-12-20, Tressa's chapter scene with Kapitän Leon, level 164: a hard crash in UE4SS
  right as the radar came back.) The scene began at a door's "Öffnen" prompt, ran seven
  minutes through several fades, and built the town anew. ~10 ms after the radar went live
  the game died (UE4's minidump in `Documents\My Games\Octopath_Traveler\Crashes`, a copy
  in `build/user-logs/crash-20261220-000414`): an access violation reading 0x1e in UE4SS's
  GetFName (GetNamePrivate of an object at 6), five Lua calls deep under the tick hook =
  radar pump -> M.poll_action_popup -> its target -> class_name_of. The prompt widget
  outlives scenes; its TargetActor still pointed at the freed door, UE4SS's IsValid said
  yes (the old index's slot held another object), and GetClass() took the class from the
  freed memory. Now such pointers are checked by address with the shim's SEH-guarded
  reads before UE4SS touches them (M.obj_live: not being destroyed, and the class chain
  ends at the class "Class" within three steps): the prompt's target, the walker's door
  check of it, the talk pick (refTalkChara), and every class_name_of. Checked in a unit
  test (stale_object_test.lua). Other widget lists read after scenes (the minimap's icons)
  still go through UE4SS's IsValid.

- **After a battle: tried in the game (2026-11-17, Maiya caves).** In a battle the input
  is away from the character all along: 0/0 during actions, 1/0 (MODE_UI) in the
  command menus. It comes back (0/1) in the same moment the battle mode ends. The radar
  came back 0.4 s after the battle ended (before: about 2 s). One bug showed and is
  fixed: the radar went down again for a second right after, because the "the event
  took the input away" mark was cleared when it came back. It is now cleared when the
  next event starts. A load: the controller is new (nil) until the field is there, and
  the radar comes 0.5 s after the character appears, as before. Dialogues and story
  scenes are still to be seen in a log.
- **After a scene: built, not yet tried in the game.** The user (2026-11-17) could press J
  or E again well before the radar came back after a dialogue. In the logs the radar
  came back about 2 s after a battle ended or a menu inside an event closed. The radar
  waited 1.5 s after the game's event flag (IsEventPlaying, IsEventPlayTheater or the
  battle mode) went off, because between two chained events the flag can drop for a
  moment. Its object rescan came 0.3 s after that. The player controller knows whom
  the input goes to (KSPlayerController InputMode @ +0x6C0: 0 MODE_CHARA, 1 MODE_UI, the
  names from the exe; IsPlayerCharacterInput @ +0x6C1), read raw. Now, when an event
  took the input away from the character and it has been back for 0.25 s, the radar
  waits only 0.25 s (M.ev_hold, test_evhold.lua). A controller that never changes, or
  can't be read, keeps the old 1.5 s. Not known yet: whether the input really leaves
  the character in dialogues, scenes and battles; whether it comes back before the
  event flag goes off (then the event flag is the late one); whether it ever comes back
  between two chained events. The new log lines answer all three: `STATE <seconds>
  event …, theater …, battle …, fade …, settling …, input <mode>/<flag>` on every change,
  `RADAR resumed <s> (event off … s ago, wait … s, input with the character … s)`, and
  `STATE … moved … while the radar waited` when you walked before it came back. Other
  signals seen in the dump, not used yet: EventManager.TheaterStatus (EEventTheater:
  NONE, UPDATE, RESTORE, FINISH_PRE, FINISH), EventManagerBP_C's talk blur timers
  (TalkPostTimerNow/Finish), KSGameStatics GetMainMenuEnable / IsFadeEnd.
- **A scene that builds the level anew: crashed once, fixed, not tried again.** (User
  2026-12-14, Edelhof, Cyrus and Therion: Barham gets the crystal ore in his house, the
  scene fades out and in, and the game crashed 4 s after it, while the player pressed
  through the navigator's categories.) The scene made every actor of the level again under
  the same level ID (83). The room code kept its doors per level ID; the router, building
  the exit list, cleared the room boxes for the new doors, and the next room step read
  Actor_Room of the old, freed door: an access violation in UE4SS FindProperty (UE4's own
  minidump in `Documents\My Games\Octopath_Traveler\Crashes`, the FName index 0x3D987 on
  FindProperty's stack = Actor_Room in the object dump). Now the room code's doors go with
  the kept door list (M.find_all checks every kept door at each call), and the navigator's
  keys build the list again when one of its targets is gone (NV.list_stale "gone"):
  before, an exit read after such a scene (its m_nNextMapID) could crash the same way.
  Checked in a unit test (env_doors_test.lua, it fails on the old code).

## Threads

- **UE4SS 4.0.0 since 2026-11-18: the whole mod runs on the game thread.** Two things
  broke the mod's Lua state now and then:
  - The shim carries its own copy of Lua. UE4SS builds Lua with one lock for all its
    states (`lua_lock` = a critical section, `luauser.c`) and leaves it while a C function
    runs; the shim's copy has a lock of its own. A Lua error raised inside a shim function
    (`luaL_checkinteger` on a nil address, say) took the shim's lock and longjmp'd into
    UE4SS's VM, which then left its lock once without holding it. That is exactly the
    c0000264 signature (`RtlLeaveCriticalSection` on a lock the thread doesn't own) and the
    hang with RecursionCount -2 below. Since 3773d1a no shim function raises a Lua error:
    a bad argument reads as 0, "" or the default.
  - UE4SS runs `LoopAsync` and `ExecuteWithDelay` callbacks on its async thread and key
    binds on its own thread, beside the game thread's hooks and `ExecuteInGameThread`
    work, all in this one Lua state; while a shim function runs, UE4SS's lock is free for
    the other thread. The first 4.0.0 test (without the changes
    below) logged `[Lua::Registry::get_function_ref] Ref was not function` every one or two
    minutes and crashed after 12 minutes in a Lua table lookup (with UE4SS's PDB from the
    DEV release: `getgeneric` under `process_simple_actions`, our queued work).
  Since 22a7911, with UE4SS 4's game-thread timers: `main.lua` runs once on UE4SS's thread
  only to queue itself (`ExecuteInGameThreadWithDelay`) and then for real on the game
  thread; `LoopAsync` and `ExecuteWithDelay` become `LoopInGameThreadWithDelay` and
  `ExecuteInGameThreadWithDelay`; `RegisterKeyBind` only records the bind, and
  `M.key_poll` reads the keys every frame on the game thread (`shim.KeyScan`, the same
  GetAsyncKeyState test and exact-modifier rule as UE4SS). The mod hooks no native
  function: UE4SS 4 hooks `KSUIManager:Open` and `KSUserWidgetBase:UIOpen` with a
  native hook, whose thunk walks the calling Blueprint frame's out-parameter list until
  NULL. In UE 4.18 that list isn't always NULL-terminated: when a traveler's story began
  (2026-11-18, Olberic, "Die Geschichte dieses Reisenden beginnen? Ja"),
  `UIManagerBP_C:PlayAfterFadeOut` called `KSUIManager:Open`, the walk ran past the list
  into the UClass "Class" (whose class is itself) and spun forever on the game thread; the
  game froze for good (`build/user-logs/hang-20261118-063458*`, UE4SS PDB:
  `UnrealScriptFunctionHook`, UFunctionStructs.cpp line 232). Under UE4SS 3 these hooks only
  saw Blueprint calls and never fired in its logs (the screens are read by the polls), so
  nothing is lost; since 2026-11-20 they are gone from the code. (The same hook passed the
  HUD's own opens of "World map" and "Party chat available" at every talk.)
  Since 2026-11-20 the mod needs UE4SS 4: without the game-thread timers it logs "needs
  UE4SS 4.0.0 or newer" and doesn't start. Gone with UE4SS 3: the key binds on UE4SS's
  thread, the fallback driver for a dead async thread, the foreign-thread checks
  (`shim.IsGameThread`), the old `Win64\Mods\OP1Access` folder and the installer's move
  from there.
  Tried 2026-11-17/18 on UE4SS 4.0.0: start, load, navigator, walker (routes of 10,000
  units), talk, main menu, equipment, world map, battles with number keys and results,
  game over and "Weiter ab letztem Speicherpunkt", a shop, the path-action menu, an inn
  stay; a 35-minute play soak (29 walks, 6 battles, 425 Enter presses, the menu now and
  then) and the game running 7.5 hours: no `Ref was not function`, no error, no crash.
  Quitting took 2 s, without a crash dump. Not tried yet: several start/quit cycles in a
  row, and a long stay in the main menu (where the first 4.0.0 test crashed).
- **Slow work on the game thread stalls the game.** Everything the mod does runs there
  (above), so a run of the screen polls over 20 ms is logged ("FAST polls slow: 55 ms
  [active=55]"). From boot to a loaded save there were 3: the UI-manager search at boot,
  and one search when the load dialog opened.
  Opening the main menu stalled the game for 75-86 ms every time: the objective reader
  searched all objects. Since c4502cc the search runs once per session (the list it
  found is kept); later openings had no `[mainmenu]` slow run. Every Yes/No question in
  a menu stalled 80-130 ms (`[active]`, the learn dialog's parts searched each time)
  until 40a66e6. Still slow once per opening: the world map (~125 ms, building all 147
  places) and the tavern's story select (~80 ms).
- **UE4SS's c0000264 crash happened once in the middle of play** (2026-11-15, after
  leaving a shop, on the End key; dump `build/user-logs/crash-20261115-130952.dmp`).
  Same signature as the known exit crash: `RtlLeaveCriticalSection` on a lock the thread
  doesn't own, under `HookUStructLink` and nested Lua calls, no shim frames. Since
  05ce7cc the screen polls call GetActiveStack once per run instead of up to 15 times.
  The likely cause, found 2026-11-17: a Lua error raised inside a shim function leaves
  UE4SS's Lua lock once too often (see "UE4SS 4.0.0 since 2026-11-18" above); the damage
  shows later, in UE4SS's code, hence no shim frames. Fixed in 3773d1a.
- **On arrival the radar stalls the game ~390 ms, after a dialogue ~150 ms.** Each object
  search walks all objects (~78 ms): on arrival all five (chests, exits, doors, shops,
  people). Since 4d88542 a dialogue without a fade keeps the exits, doors and shops
  ("FINDALL 3 fixed lists kept through the scene"), so only chests and people are
  searched again (a scene can move people, a reward can be a new chest). Category
  presses take 0-2 ms (d1f4b25).
- **The game hung once after a won battle** (2026-11-15, H'aanit's new game; dump and
  stacks in `build/user-logs/hang-20261115-1459*`). The game thread waited in
  `RtlEnterCriticalSection` under UE4SS's `process_lua_function`; the lock's
  RecursionCount was -2 and its owner a thread that was asleep. That is the same UE4SS
  lock bookkeeping as the c0000264 crash (one Leave too many), here as a deadlock. No
  shim frames; nothing in the mod can repair the lock. Seen once; the game had to be
  killed. Two Lua errors raised in shim functions would leave exactly that -2; since
  3773d1a no shim function raises one.
- **The objective with several travelers was not heard.** Since f4c904f Q and the menu
  take the objective from the story flags (NextPurposeData, KSSaveGame:GetBitFlag), for
  each main party member, leader first, with the traveler's name when several have one
  ("Cyrus: ..."). Tried with Cyrus alone (academy autosave, Slot 1 between chapters,
  both through "Return to Title"). The names are a fixed list (Olberic ... Alfyn), the
  same in German and English.

## Menus

- **The list of sounds is a category of the settings: in unit tests only (2026-12-24).** User:
  "could you move the entry from the main menu into the options menu, too? Then one could get
  at it from the game's pause menu, without closing the game or going back to the main menu."
  The settings (OptionMenuSteamWBP_C) are one and the same screen in both places, made once
  per game start; their categories are tabs, and the cursor goes round them by the length of
  `CategoryWidgetList`. The mod adds a seventh, made as the game makes its own
  (`AddCategoryTabPart`), when they are first on top of the UI stack. It has no options; its
  name, icon and line of help are set by the poll while the cursor is on it, and Enter is
  seen by the poll as well (`CategorySelect` turns false there; no hook). The entry the title
  menu had before is gone. To check in the game: the log's `LEARN: the settings have their
  tab` and `LEARN opened (settings)`; one up from "Spieloptionen" says "Geräusche
  kennenlernen"; Backspace in the list says it again; after closing the settings and the main
  menu the character walks; and, by someone who sees, the tab itself (a book with a question
  mark under the mouse). If the tab can't be made, the log says `LEARN: the settings' tab:
  ...`, and F2 opens the list all the same.
- **The list of sounds puts the music out: in unit tests only (2026-12-24).** User: "can you
  fade out the background music when the user presses Enter to play, and fade it in again
  when the sound is over?" By the game's own fader: `SoundManager:SetFadeCategoryVolume(0,
  volume, seconds)`, 0 = the music (all 101 cues of the BGM cue sheets are of that kind; its
  shops use it too, 0.5 and back to 1). Out in 0.4 s, back in 1 s. Ambience (wind, water) is
  another kind and stays. To check in the game: that the music comes back when the list is
  closed over a sound, and after switching to another window and back meanwhile. If it
  can't be done, the log says `LEARN: the music stays as it is: ...`.
- **The mod's own menu, the list of its sounds: works (user, 2026-12-24, opened from the
  title menu); F2 in the field and a gamepad in unit tests only.** User: "a learn game sounds
  menu in which one can listen to the mod's sounds". It is a second window of the game's
  common dialog (UICommonDialogBP_C, DialogStatus 0) on the UI stack (M.learn, main.lua
  "LEARN GAME SOUNDS"; tests/lua/learn_sounds_test.lua plays the title menu, the settings,
  the stack, the input mode and the keys). To check in the game: that in the field the
  character walks again once it is closed; that a gamepad moves in it (`no event of the
  game's for ... by the keyboard` in the log would mean that the hooks on the dialog's events
  aren't called); and, by someone who sees, whether the window's text fits (its lines are
  broken by hand, about 46 letters each).
  If the game goes down within a second after the tab was added or the window was opened,
  `Scripts\learn_try.txt` names that step at the next start, and it is left out until the
  mod's next version (log: `LEARN: the game ended during ...`); delete the file to try again.
- **The character select's new speech: in unit tests only (2026-12-23).** Rewritten after
  the user's "das Sprach-Feedback gefällt mir hier immer noch nicht so richtig": the poll
  says a traveler with the introduction once the cursor rests on them, their name in
  passing, and elsewhere the nearest one with the way (M.cs_step, M.cs_where;
  tests/lua/char_select_test.lua plays the screen's Blueprint at 60 frames a second and
  follows what is said from 300 places). There never was a momentum: the cursor goes 500
  units a second while a key is held and stops with it. To check in the game: the log's `CS`
  lines (`CS full: 0 (-40,-320)`, `CS stands: (60,0)`, `CS Enter on no one`, `CS
  SelectDownMove: 1`), whether the screen's name, the game's own line and "Am nächsten:
  Cyrus, rechts und etwas höher" come one after the other when it opens, and whether "Hier
  ist kein Charakter" comes on Enter (the hook on OnMenuDecide; its first use logs `CS:
  Enter hooked: true`).
- **A long list's row when no row shows the cursor: in a unit test only (2026-12-17).**
  The lists scroll virtually (ListWidget_C bytecode: GetItemWidgetForVirtualScroll,
  RefreshActiveItemText): `ItemWidgetList_ActiveItems` holds MaxItemNum widgets (13 by
  default, the journal's 8), refilled from `CursorPos_ScrollTop` on. The reader's fallback
  (no `RefIcon_Cursor` shown) took row `CursorPosition` and now takes `CursorPosition -
  CursorPos_ScrollTop` (tests/lua/menu_list_test.lua). When the game shows no cursor icon
  at all wasn't seen; the journal session of 2026-12-17 read every row by its icon.
- **The journal's side stories: A/D page (the game's), heard 2026-12-17.** A user found
  the list "inconsistent": every row said matched the game. A side-story list has
  `EnablePageScroll` on: A/D (Left/Right) move to the top/bottom of the 8 rows on screen,
  then 8 on (PageScroll), so from "Nicht Gutes im Schilde" (31 of 56) A gave 23, D 30, D
  38, A 31. The entries follow the save's `SubMissionOrder` (ids, 200 slots, 0 = empty;
  "Alle" = GetAllAreaListItemData) and matched it entry for entry; a row's "neu" goes when
  the cursor leaves it (SubMissionEvent, SetSubMissionNewFlag).
- **Status screen and journal: tried with one party.** Both were silent (user,
  2026-11-18); read since 90bfd3a, fixed after a test in the game (1f74464) and heard
  again with Slot 1 (Cyrus, Ophilia, Tressa, Olberic). Status: name, which of four and
  level, then the job, the weapons carried ("Waffe: Speer, Bogen", from the pictures'
  texture names), "LBP erhalten: 398 LBP", the ten stats, the EXP to the next level, the
  path action and the talent; Up/Down. Journal: caption, footer help and keys
  ("Rücktaste: Zurück, O: Nebengeschichten"), Left/Right over the travelers (the four
  not open yet are skipped by the game and no longer said on the way), O/Q between the
  stories and the side stories, a list's title ("Tagebuch von Ophilia", "Aufzeichnungen
  in Küstenland: Rippeltiden"), rows with "Kapitel 1, Eintrag 17", "neu" (the game's
  "!", gone once seen) and "abgeschlossen", the text beside. Not tried: a second job
  (Job_20; nobody in the party has one), a side story's region that isn't open yet. The
  regions are counted in the game's list order ("Alle, 1 von 9", "Küstenland, 4 von 9"),
  which may not be the order they are drawn in. Ctrl+F5 dumps both (MDUMP status /
  journal).
- **Q reads the objective only in the field, the menu's list and a talk** (since
  1f74464): in the journal Q is the game's LB, and "Kein Ziel" was said over its switch to
  the main story. The world map isn't on the active stack (nil, like the field), so Q
  there still reads the objective; whether the map itself uses Q wasn't checked.
- **Key caps: the journal's footer heard.** Since 0fe4fd1 every glyph of the game's
  key-cap table (CommonKeyConfigDataTable) is said by name; heard in the journal: "W S A
  D: Auswählen, E: Bestätigen, Rücktaste: Zurück, O: Nebengeschichten", and earlier the
  radar tutorial's "O-Taste". Not heard: gamepad and mouse buttons, the Italian, Spanish
  and French caps. The table gives some glyphs to two keys; the mod names the likelier
  one: ⓛ the gamepad's A (the table's Add and End_DE too), ⓒ Left arrow (BackSpace_FR
  too), ┣ Backspace (Equals_DE too), ┢ Caps Lock (LeftBracket_DE, RightBracket_DE too),
  ┠ Shift (Pound_DE, Yen_DE too). Punctuation keys are left as they are, and so are ⑤
  and ⑥ in the battle's boost help.
- **The radar has no map to read.** Sighted players mentioned a town minimap with the
  walkable paths. Octopath Traveler II has one; this game's radar is a cloudy circle with
  icons only (checked on screenshots and in the game files). A minimap with a top-down
  camera and a "road" material exists in the files (/Game/UI/MiniMap), but no level uses
  it. Where you can walk is only in each level's collision (a combined collision mesh
  and BlockingVolume actors), which the walker's traces already see.
- **Inventory and abilities: only one traveler and no purchase checked.** Read since
  2026-11-14 (e0d8fd5), tested with Cyrus alone (Slot 1):
  - Inventory: tabs, rows with count and description, greyed items, and whom an item is
    for.
  - Abilities: the job, LBP and next price, the support-skill rows, each skill with
    cost and description, learned and locked skills.
  - The learn dialog with its LBP lines; it was always cancelled.

  Since 9d2ebb7 "learned" comes from the row's check mark (RefImg_Strikethrough): with
  too few LBP every skill is greyed, and greyed used to be said "learned" ("Analyse,
  erlernt" at 33 of 100 LBP). Learning tried with 500 LBP set in memory (2026-11-16):
  "Analyse. LBP-Kosten: 100, Aktuelle LBP: 500. Diese Fertigkeit erlernen?", "Ja", the
  game's "Ausweichmanöver. Ihr habt eine neue Hilfsfertigkeit erlernt!", its tutorial,
  then "Analyse, erlernt". In battle the new Analyse revealed a weakness, said in its
  place: "Schwächen: 1 unbekannt, Stab, Dunkelheit".

  Not seen yet:
  - An item for several travelers or for all of them.
  - A secondary job's list (the "sub" path).
- **Support skills: one learned skill, two travelers.** "Hilfsfertigkeiten ausrüsten" is
  read since 2026-11-16 (the user: "the menu is open now and not read"), tried in game
  with Cyrus (Ausweichmanöver) and Ophilia (none learned): the traveler with the four
  slots ("Ausgerüstete Hilfsfertigkeiten: Ausweichmanöver, 3 Plätze frei"), each slot
  with its description and "L: Entfernen", the learned list with descriptions,
  equipping ("Platz 2 von 4. Ausweichmanöver, ausgerüstet" -- the game moves on to the
  next free slot) and taking one off. Not seen yet: a skill that changes a stat (the
  table's "Max. GP 384 to 422" is read after the description), several jobs' skills in
  the list (a secondary job), all four slots full.
- **Equipment: only browsed, nothing equipped.** Read since 2026-11-14 (ef1a374) with
  Cyrus: slots with the worn piece and its bonuses, items with what they would change
  ("Phys. Vert. 82 to 103 …") and "equipped" for the worn one (a row dump confirmed: the
  worn piece is the greyed row, "Stab, 1, ausgerüstet"; Cyrus has no second staff, so
  equipping another piece couldn't be tried). Not tried:
  - Equipping (Enter on an item); the slot row should then name the new piece.
  - "Optimieren" and "Alles ablegen".
  - Accessories with a special effect.
  - Several travelers (the tab should say "Olberic, tab 2 of 4").
  - A greyed category's "can't equip": the cursor skips those rows.
- **Menus inside events: only the known ones are read.** The save point's screen
  ("Save", "Slot 1, empty", "An ausgewähltem Speicherplatz abspeichern? Nein") is read by
  `M.poll_event_menus` on the game thread while an event is up. The tavern keeper's menu
  also runs inside his talk event; it and its screens (equipment, party change, story
  select) are read by the normal screen polls, which run in events too. Other screens a
  game event might open are not known yet; if one stays silent, check its class in the
  "EVENT screen:" log line.

## Navigation

- **The markers on the radar: by the tests, not heard yet (2026-12-23).** User, on the
  `marker.flac` they had made for the guide: "you can use it for markers in general, on the
  radar too." Everything in the navigator's marker list rings with that bell now (cue 13,
  `M.beacon_marks`): save points, the story's spots, boss fights and objects to examine,
  which were silent on the radar, and, on top of their own sound, marked people, hidden items
  and the exit toward the objective. Two icons on one thing are one bell, a hidden item
  already taken has none. The bell follows the radar's rules for places: 25 m, your floor,
  walls muffle it (one takes 2 to 6 dB, more than from a chest's sound, less than from a
  person's). With more than 28 things in range the markers go first. The number said on arrival
  ("23 objects here") leaves them out. The list is made with every rescan, once more by the
  watch (`M.marker_watch`, every 2 s) after it -- a new area's icons often come 1.3 to 2 s
  late -- and whenever an icon or a story bubble comes or goes. In a log: `BEACON 3 markers:
  save point (x,y) | ...`.
  - To hear: whether a person and the bell at one place are clear, and whether a town with
    many side stories gets too busy. If so, only the bell could sound there: leave out in
    `beacon_step` what a marker is on.
  - Found on the way: after a hitch of more than 0.2 s right before a rescan, a slot that
    nothing took any more rang on where it had been. `beacon_rescan` quiets all of them first.

- **Where an exit sounds from: by the level files, the logs and the tests, not heard yet
  (2026-12-23).** Found while putting the map markers on the radar. An exit sounded from its
  actor's root, which the walker gave up for the trigger box on 2026-11-18. Of the game's
  416 exits 35 sounded more than 1.5 m from the place you go to (T_Mount_L_A's to
  T_Mount_L_B: 11 m). The radar's rule for floors (250 up or down) went by the root as well:
  22 exits were silent at the height of their own SpawnPoint, and D_Snow_3_1_A's fifth one
  right in front of it, its root 267 over you. Now (`M.exit_spot`) an exit sounds from its
  box's middle line, straight across from the SpawnPoint -- the walker's own goal at 54 of
  the 56 exits in the logs, 1 m beside it at the other two -- and from your height as far as
  the box reaches. It is heard wherever your body is as high as the box, and within 250 of
  where it lets you in.

- **How fast the radar pings: fastest only right beside a thing. By the tests, not heard yet
  (2026-12-23).** User: "the zone around objects in which they ping fastest is quite large.
  Can we make it smaller, so that the last metres tell clearly when you really stand
  close?", then "and what about people?" A ping waits until the last one's sound has ended,
  so a long sound was at its fastest from the distance on where the law asks for more: chest
  8.4 m, building 6, passage 5, shop 3.3-3.6 (person 1.2). Now (src/RadarLaw.h `ping_cycle`)
  such a sound reaches its fastest pace at `PING_WITHIN` = 1.8 m -- before a chest you stand
  1.6 from its middle -- a person's still at 1.2, and each slows from there on, 1.8 times
  per doubling at first (it was 1.5 all the way), then less and less, to 1.5 s at the
  radar's edge. Rendered (radar_render_test.cpp), seconds from ping to ping at 1.8 / 3 / 5 /
  8 / 20 m: chest 0.78 1.10 1.33 1.45 1.50, building 0.64 0.92 1.18 1.36 1.50, passage 0.58
  0.84 1.11 1.31 1.50, shop 0.48 0.71 0.96 1.20 1.49, person 0.34 0.51 0.72 0.96 1.44
  (before: 0.31 0.42 0.57 0.76 1.31). The guide has a pace of its own (`shim.AudioSetPings`,
  `NV.GUIDE_PINGS`): never fewer than one ping in 0.87 s, as you steer by it.
  - To hear: whether "right beside it" is clear now; whether places 3-8 m away, up to 1.8
    times rarer than before, come often enough to walk toward. The numbers to turn:
    `PING_WITHIN` and `steep`. The other way would be to let a sound begin again over its
    own end: as often as now 3-8 m away and faster beside you, but busier.

- **The guide sounded like a door wherever it led: by the user's logs and the tests, not
  heard yet (2026-12-23).** User: "when I look for a way with Shift + Backspace, it always
  plays the door sound, wherever I actually go." The guide took its sound from the goal of
  the leg (`NV.goal.cat`): the door's for a target in a house (cat "door"), the exit's for
  everything without a radar sound -- all map markers, a passage, a step through a doorway.
  The three guides in the logs of 2026-12-22 led to a building, a hidden item (a marker)
  and an inn in a house: door, exit, door. Now the target's own sound goes along with the
  request (`NV.guide_req`, `NV.guide_cue`) through every leg, a passage plan's too. A map
  marker has the markers' bell, `marker.flac` (cue 13), whatever it is on; for the first hours
  only what is silent by itself had it, a hidden item sounded like a chest and a marked person
  like a person. The bell is the user's own since the same day (451, 1253 and 2342 Hz, ringing
  for 0.55 s; the first was a struck bar at 880 Hz made of four sines and a click). People play
  at the places' level (cue 14, `npc.flac` again): on the radar they are 8 dB under them at
  your ear. In a log: `GUIDE start ... cat=door sound=shop`.
  - Found on the way: a plan through passages, stopped and resumed, went on as it had
    begun (`V.guide`), so Shift + Backspace walked and Backspace guided. The key decides now
    (`NV.via_resume`).
  - Also: the sound sat at the route's next point, however far. Radar sounds fade out from
    1875 on and are gone at 2500, and 9 of the 76 routes in the logs of 2026-12-22/23 had a
    straight leg over 1875 (the longest 3801). Now at most 1000 off, in the point's
    direction (`NV.GUIDE_FAR`).

- **A hidden sound goes by the way round what hides it: by the user's log and offline, not
  heard yet (2026-12-22).** User in Nordkamp: "beside the door on my right, of the house I
  just left, there is one more, but it is hard to place, or it seems to move away from me,
  though I only walk to and fro. Is that a phantom door?" It was a real one: the tavern's,
  (-601,750), 18 to 19 m off, behind and to the left. From the user's way (x 346 to 555, y
  2270) it is in sight on 40 units only, through the gap between two houses. Beside that
  spot it counted as behind two walls since 0f6f532, that very day, six times to and fro in
  20 s (22:59:19 to :40, `OCCL building at ...: open` / `2 walls, house (gain 0.36, 660
  Hz)`). For a door's sound that is 20 dB; by the radar's law of distance (9 dB a doubling)
  18 m sounded like 85. Now:
  - The walls' gain and cutoff count by how much LONGER the way round is than the straight
    one (`M.occ_deep`): not at all at the edge, in full from 1.5 m on (`M.OCC_ROUND`), by
    logarithms, as the loss at an edge grows. Round a house along its box or over its roof
    (`M.houses_round`; a corner another house stands at is no way), round what the rays met
    by the smallest free bow past it (`M.wall_round`, some 12 rays).
  - A house is one wall, not two (`M.OCC_MAT.house`). It hides its own door from behind, for
    31 of 35 doors (before 4, as a few units decided whether the door lay in the house's
    box); from before it never. At a door, under the eaves, what is behind the house is
    hidden as well (`M.house_front`).
  - A wall's thickness counts smoothly (`M.OCC_THICKER`), a hedge before a cliff is no second
    wall, and the level editor's invisible boxes, some 5 m deep, are no rock.
  - The second sound from the corner is as loud as the wall makes the first one quiet, and
    fades out between 9 and 12 m; a house's corner is such a way too and stays where it is
    while you walk.
  - The shop's sound is all above 6 kHz, so one wall's cutoff took 22 dB of it, 6 of a
    door's; its cutoff is five times as high now (`M.OCC_CUTS`).

  Straight walks offline, 9 towns, doors and people sounding: changes by more than 4 dB
  within 20 units, per sound and 10 m of way (12 to 14 walks of some 6 m a town; with walls
  only, with the houses as two walls, now):

      Nordkamp 0.04 0.39 0.00      T_River_S  0.18 0.63 0.00    T_Forest_S   0.18 0.29 0.00
      Snow_S   0.48 0.55 0.00      T_Cliff_L_A 0.34 0.44 0.05   T_Forest_L_A 0.48 0.46 0.00
      Mount_L_B 0.49 0.77 0.00     T_River_M_B 0.22 0.19 0.03   T_Desert_S_A 0.14 0.29 0.00

  On the user's way the tavern's door is now 0.6 to 1.8 dB down and sounds like 19 to 22 m
  all along. What is hidden is 1 to 6 dB quieter on average, it was 9 to 19. In a log:
  `OCCL building (-601,750) at 1803: houses, 6 round (gain 0.89, 11576 Hz)`, `OCCL chest
  (x,y) at d: 1.0 walls, stone, 40 round` or `no way round`, `PORTAL ... round by (x,y), n
  longer, bend d deg, gain g`, and what it costs: `OCCL 1000 pumps: ... x ms each pump, at
  most y` (1 to 2 ms expected). To hear: whether what is behind a house is still told from
  what is before it. If it is too clear, make `M.OCC_ROUND` smaller or `M.OCC_MAT.house`
  stronger.
- **Snow, woods and houses in the reverb: measured offline, not heard yet (2026-12-22).**
  User: "what about the reverb? Snow swallows it, and snow hills would surely change it a
  lot -- can we model that? And the trees in woods, the surroundings in general?" On 34
  rebuilt levels it came out what the ring of rays had been hearing outdoors: snow hills as
  hard rock, no big tree of any wood and no house of any town (both are drawn without a
  collision), but the level editor's invisible boxes along terrace edges, where 60 to 84 of
  100 rays ended in the towns. Outdoors it now goes by:
  - the ground's material: the footsteps' (`FootStep_Snow` ...) for meshes, and for a
    terrain, which has none, what it is drawn with (`MlsMI_Snow_Grd_Snow_01`; the shim's
    `TraceHit`). Snow swallows 60, 90 and 95 % of the lows, mids and highs (10 cm of fresh
    snow, measured: 45 at 125 Hz, 75 at 250, 90 at 500, 95 from 1000);
  - what stands behind a fence, a hedge or an invisible box (`M.trace_past`), and the tops
    of low hills;
  - the houses by the box they are drawn in (`M.houses_read`, `M.house_wall`), less 30 for
    the roofs' overhang, their walls up to three quarters of the height (347 models);
  - the trees by their places in the foliage (`M.trees_read`, `M.wood_at`): 1.5 s in the
    mids among bare trunks, 0.9 among snowy firs, as loud as the direct sound from 14 m on
    at the most. Real woods: T30 1.3 to 1.7 s, over 80 % of a sound within 50 ms.

  The middle of 60 places each, before and now: decay in the mids (s), the distance from
  which you hear more reverb than sound (m):

      southern wilds of Nordkamp (F_Snow_3_1)   0.40  13    ->  0.31  26   (snow 52 % of the rays)
      the snow field F_Snow_1_1                 0.52   8    ->  0.32  19
      a wood (F_Forest_1_1)                     0.23  39    ->  0.99  21
      S'warkii (T_Forest_S)                     0.26  34    ->  1.28  13   (81 % the wood's)
      Nordkamp (T_Snow_M_A)                     0.46   8    ->  0.42  13
      Steingrad's heights (T_Mount_L_B)         0.55   7    ->  0.40  24
      the desert town T_Desert_S_A              0.59   4    ->  0.22  39
      a back lane in Riverford (T_River_M_B)    0.62   7    ->  0.87   3
      the coast (F_Sea_1_2)                     0.27  40    ->  0.24  40

  It costs 20 to 50 traces a ring instead of 21, at most about 80 (under 1 ms every 0.1 s).
  To see in a log: `OCCL objects: ... terrain true`, `HOUSES n of m meshes`, `TREES n of m
  foliage components`, `FLOOR snow (MlsMI_...)`, and in the `ECHO` lines H for a house, N
  snow, D sand, G grass, E earth, T a tree, and `x% from the wood`; no `HOUSES failed` or
  `TREES failed`. To hear: whether a wood rings too long (`rt` in `M.TREE_KINDS`,
  `M.WOOD_NEAR`), a lane too much (`M.HOUSE_EAVES`). Not in it: hills and mountains drawn far
  behind, market stalls, ships, water, people; a house is a plain box, so a porch or an
  L-shape is filled (in 8 to 18 of 100 rays nothing drawn stood where the box is).
- **Houses muffle what is behind them: heard once, reworked (2026-12-22, the entry above).**
  Found with the reverb: the muffling goes by the same rays, so in the towns only
  free-standing walls and cliffs did it. The search for a way round goes by the houses too
  (`M.house_between`: the way runs through its box for 1 m or more, both ends outside);
  before a wide one all of its eight tries ran into it, so what a house blocks is no try any
  more. Against the houses' drawn triangles, 3200 pairs of places in 8 towns: with a house
  between, 23 of 100 were noticed before, 84 now.
- **What counts as a wall: by the user's log and offline, not tried in the game yet
  (2026-12-22).** User: "a wall sounded in front of me, but I could walk on; and when I
  walked back, the wall's sound was gone". The log (F_Snow_3_1, 17:30, (210,-3488)): a wall
  205 ahead, an invisible face some 40 degrees off square. Holding Up slid along it, 2.6 m
  on and 1.5 m to the left, and on the way back from there nothing stands. A ray can't tell
  that from a wall, nor a slope from one, and it misses what is low, narrow or beside its
  line: in T_Snow_S an invisible wall that began 1 unit beside the ray held the player for
  over a second without a sound. So the player's capsule is pushed that way instead
  (`M.wall_push`, through the shim's `Sweep`): raised by a step, sliding along walls, up and
  down slopes. A side is a wall where the next half second of walking gets you on less than
  a fifth of its way (`M.WALL_PACE`, `M.WALL_SPAN`), and its distance is where that begins.
  Against the engine's walking, redone offline (scripts/router-sim/walls.lua, walk.lua) on
  seven levels: of 1400 sides the ray had 176 wrong, the push 7. A wall comes or goes once
  two looks in a row agree, a few hundredths of a second, or its sound would click where you
  pass an edge. If a push fails, the ray answers and the push is tried again after 30 s. To
  see in a log: `BODY ready: radius 40, half height 80, step 45 ...` once after the start
  (`push failed` or no such line: it went by the ray), `PUMP ... body pushed N times, x ms
  each, at most y` (well under 1 ms expected), and at a bump `CHPROBE ... body=` beside the
  ray's `prof=`. To try: the southern wilds of Nordkamp (F_Snow_3_1) again, up from
  (210,-3488).
- **The thud in the open: by the log and in a unit test, not tried yet (2026-12-22).** Two
  ways to a thud with nothing in the way (Nordkamp, 17:41, `press up moved=0`): two quick
  taps within 0.45 s passed for one long press that got nowhere, and a very short tap was
  over before the pump had noted where it began. The place is noted at the key press itself
  now (`M.press_spot`), and a held key counts from where the body last moved.
- **The walls' sound: measured; how loud it should be is open (2026-12-22).** (User: a wall.flac,
  "much quieter than all the other sounds, so that it is pleasant to hear", "in a loop", the
  walls told apart "by the pitch alone", louder and quieter by the distance.) The shim loads
  the file once for each side at its own pitch (`M.WALLS`, in semitones: ahead +9, right +3,
  left -3, behind -9) and plays it without an end, its last 0.2 s blended into its first
  (`cue::make_loop`): looped bare, the user's file clicks. No reverb and no echoes: a steady
  sound would fill the room for good, equally loud near and far. Each side is leveled to
  `M.WALL_LUFS` (-32) plus a trim that makes the four equally loud at the ears (the HRTF
  hears ~1.3 dB more on the left). As the shim renders it (tests/cpp/radar_render_test.cpp,
  part of the build): -30, -34, -39, -45 and -59 LUFS at 0.4, 0.8, 1.5, 2.7 and 4 m, the four
  within 0.1 dB; at 1.5 m a person is 16 dB louder and a chest 24, and the wall is about half
  as loud as the beeps were. Between the pump's eight looks a second a timer on the game thread
  looks at the four walls ~30 times a second (`M.wall_frame`), or the loudness would climb in
  steps and late. The user has walked with it since (17:30 the same day) and said nothing
  about the loudness. To hear: whether -32 is quiet enough, or drowned by the game's music;
  whether ahead and behind are told apart easily; whether two to four loops at once are too
  much in a narrow lane. The numbers to turn: `M.WALL_LUFS` and `st` in `M.WALLS`.
- **The wall radar and who walks along with you: fixed by the logs, not tried yet
  (2026-12-22).** In three sessions' logs a quarter of the readings (284 of 1208) had a wall
  at exactly 120 on all four sides, the stand-in for a ray that starts inside something, and
  all the way across a town there was a wall 48 behind: Ophilia was guiding an old man. The
  radar's rays went by channel 1, the camera's, which stops at people who follow you. At 31
  bumps (`CHPROBE`) that channel nearly always had one more hit, 8 to 150 away, that stopped
  nobody, and once missed a wall that did; the capsule's own profile had every wall. The
  radar goes by that profile now (a ray, `M.wall_at`; the pushed body above since the same
  evening), for the spoken scan (Ctrl+F4) as well, and one that starts inside something says
  nothing. The room's rays for the walls you can't see had
  the same fault: indoors 144 of 264 echo rings had one lone wall close by, 93 of them 60 to
  80 away, against 4 of 225 outdoors, where nothing goes by that channel. They go by the
  profile as well (`M.trace_body`); 16 rooms on four rebuilt levels, without a companion,
  measure the same as before. To see in a log while guiding someone: `WALLTICK` without a
  wall behind you in the open, and `ECHO` in a house without a lone near `x`.
- **Doorways hardly wider than the body: offline only (2026-12-21).** Yvon's room upstairs
  (D_Mount_2_2) has one doorway, 100 wide in a wall 100 thick; the body is 84. The search
  goes on a grid of 130 from where the party stands, shifted by half a step where that
  fails, with slides by 22 and 44 to the side, and all those lines can lie 9 to 12 off the
  doorway's middle, where only 8 are to spare on each side. The step across the door's
  plane is a door step and passes, but the next one, out of a cell between the jambs, did
  not: from 9 of 60 spots in the room no search got out (rebuilt collision, the level's
  doors given). Now a step along a house door's way, within 200 of the door, also tries the
  slide onto the doorway's middle line (`NV.door_slide`), traced like the others: 60 of 60,
  with half the traces. Old against new on six levels with their doors: 480 random
  searches, none lost, 23 more found, all out of that room, the others the same.
- **"Not reachable" on another floor and after a scene: in a unit test only
  (2026-12-21).** In Yvon's birthplace the story pulls the party out of a pit (the body's
  middle at 2284) on a rope, into the hall over it (3182), 270 to the side. The marks from
  the pit (NV.noroute, NV.reach) held within 600 whatever the height, so in the hall the
  list went on with "nicht (direkt) erreichbar" for the exit right there. They now hold on
  their own floor only (`NV.mark_here`: under 250 up or down), and a story scene with a
  fade in it, or a loaded save, drops them all and has the list checked again
  (`M.nav_forget`, log `REACH after the scene: N "not reachable" marks dropped`). A talk
  (no fade) and an ordinary battle keep them.
- **Exits down stairs under a wall and behind front doors: offline only (2026-12-21).**
  Yvon's birthplace (D_Mount_2_2, user: "here he doesn't find a way"): the passage to the
  cellar, LevelTrigger_To_D_Mount_2_2_B_32, has its box (100 x 210 x 600 at
  (4850,1340,3025)) on a staircase that goes down from the hall (3101) to 2850 under the
  hall's wall (solid from 3094 up). Every trace from above began inside that wall, so
  NV.exit_pick found no floor (`EXIT goal ... none, the actor after 6 tries`) and the goal
  was the actor's own spot in the wall: "Nicht erreichbar, auch nicht durch die
  Durchgänge". From outside ("and from here he doesn't get back to the house"), T_Mount_L_B:
  the box of LevelTrigger_To_D_Mount_2_3 (x 93 to 157, z 0 to 400) lies behind the shut
  front door (x 62 to 112) in a BlockingVolume that fills the house from x 100 on, z 200 to
  400. That volume's top, 400, was the goal, and the way there (4099, 55335 traces) went
  through the neighbour's house and over the roofs. Now the walk from the spawn comes
  first, and the floor it arrives on in the box is the goal (2850); a floor at the box's
  very top doesn't count (`NV.EXIT_TOP`); and with no floor in the box the goal is where
  the walk stops, up to 100 short of the box (`NV.EXIT_SHORT`): the spot in front of the
  door, (55,-400,201). The walk pushes on through an exit anyway: at the door the game
  shows "Öffnen, E" (the door's trigger reaches 40 in front of it), the walker opens it,
  and the body touches the box 7 before the volume stops it. Rebuilt collision, old goals
  against new: 9 levels as before but for these two; and 8 more, picked because a house
  door or a filled volume stands at an exit (6 and 59 of the 416): 4 exits without a goal
  or with the volume's top (Haus Morlock from F_Cliff_2_1, the Studierzimmer from
  T_Plain_L_B, both of Riverford's mansion from T_River_M_B), all found from their spawns
  now, the rest the same. The other levels aren't rebuilt: an exit there may still have no
  goal or a wrong one (the log's `EXIT goal` line). One exit wasn't found from its own
  spawn, F_Snow_2_2's upper one to D_Snow_2_2 (LevelTrigger_To_D_Snow_2_2_2). With the snow
  hills in the rebuilt collision (2026-12-22) the walker finds it from the town and from the
  lower exit; its spawn point lies inside a rock, but no exit of the neighbouring levels
  leads there, so nobody arrives at it. To check in the game: the walk from
  Yvon's room to the cellar, and from outside back in (the door opens, then the next
  area).
- **Exits across stairs: offline only (2026-12-18).** In Felsfall (T_Cliff_L_A)
  "Felsfall-Unterland" was "Nicht erreichbar" (user: "in Felsfall I can't reach the lower
  town any more"). The exit's box, 64 x 600 x 400 at (-2500,-1900,-1100), stands across a
  wooden staircase whose steps are at -1228 there; the SpawnPoint is at the stairs' top, on
  -999. NV.exit_pick took a rock's top at the box's end (-1126, within 250 of the spawn's
  level) as the goal, and before 2026-12-17 a wall's top beside the stairs (-845); nothing
  reaches either. Now the first floor in the box that a straight walk from the spawn's floor
  reaches wins: every 40 a floor with room for the capsule, at most 45 up and 60 down, up to
  6 walks of up to 1000 each. The people around are left out of those floors
  (NV.people_scan), so someone on the stairs doesn't stop the walk. On the level's collision
  (router-sim, 7 rebuilt levels, 23 exits), the foot of the stairs is found from where the
  user stood (194 pops). The old goal fails there (576 pops; the game logged 636). One
  other goal moved: Steingrad's exit to T_Mount_L_C, from a floor at -119 at the box's end
  to the foot of the ramp in its middle (-297), straight down from its spawn. Not walked in
  the game yet.
- **Exits at another level than their arrival point: offline only (2026-12-17).** In
  Steingrad (T_Mount_L_A) "Steingrad-Höhen" was "Nicht erreichbar" (user). The exit's box
  stands across a bridge's deck (900) at the top of a long ramp; its SpawnPoint lies 1650
  down the ramp at 360, and "the spawn's level first" (NV.exit_pick) took a ledge under the
  bridge's edge at 489 as the goal. The town's other exit, to the pass, had a wall's top
  (-241) beside its street (-499). Since then a goal floor must put a body in the box (feet
  not over its top, NV.EXIT_BODY over its bottom), and the spawn's level counts only where
  the floor under the spawn would do that too. On the level's collision (router-sim, a
  scratch harness over the exits of 6 rebuilt levels): both Steingrad exits found from
  their spawns and from where the user stood; in T_Forest_L_A the exit to F_Forest_2_2
  moved from a post's top (500, at the box's top) into the street under it (315), and the
  other 17 stayed the same. Of the 416 exits, 28 have the spawn outside the box's height.
  After the failed search the walker had gone "through" the inn's door (shut, 100 away)
  as if it stood in an open doorway (NV.through_door); a door with a DoorObj now counts
  only when you stand in it. Not walked in the game yet.
- **The radar's sounds leveled by loudness, their silence cut: measured, not heard yet
  (2026-12-16).** (User: "can it be that the passages' sounds aren't heard as far as the
  chests'?") The shim scaled every cue file to the same peak; as the shim decodes them
  (miniaudio, 44.1 to 48 kHz), the passage's short hit then sounded 4.2 dB under the chest's
  longer sound, the shop 4.3, the building 6.5, people 10.8 (BS.1770 momentary loudness, the
  loudest 400 ms) -- at 9 dB per doubling a passage faded out at ~70 % of a chest's distance.
  And the files end in up to a second of silence (exit.flac 0.53 s of sound in 1.53 s, npc
  0.19 in 1.21); a cue never starts again before its end, so passages, buildings and shops
  pinged every ~1.6 s at any distance (the law's slowest is 1.5 s), chests and people sped
  up only from 13 and 19 m in. Now (src/CueLevel.h, tested in reverb_test.cpp) the silence
  goes at 60 dB under the peak and the objects' cues are leveled by loudness to main.lua's
  CUE_LUFS: chest, exit, building, shop at the chest's level from before (-16.4 LUFS),
  people at theirs (-27.2). The pings then followed the distance down to 8.4 m (chest,
  fastest 0.78 s), 5.9 (building, 0.64), 5.0 (passage, 0.58), 3.6 (shop, 0.48), 1.2
  (person, 0.24); since 2026-12-23 down to 1.8 m (see Navigation). To hear: whether passages now carry as far as chests; whether people's faster
  pings near you are too busy in a town; whether people should come up to the places'
  level too (the user's call: one number in CUE_LUFS). Each file's `CUE` log line says its
  lengths, loudness and gain.
- **People on the radar: those you can talk to or use a path action on. Not heard yet.**
  The rule "talkable iff the text label's dialogue ID is non-zero" left out the village
  chiefs (CN_NP_MOS_000000_0000), barkeeps and dungeon merchants and every side-story
  person whose label has letters in it (CN_SS_FO3_0101B1_0003) until you had talked to
  them; the text label is the NAME's handle, not a dialogue. In the morning of 2026-11-18
  every placed character (NPC_* / NNPC_*) was made a person (692ac8c): a man in a
  Pflastersten doorway had blocked the walker ("Jemand steht im Weg") and the hint said
  "Wege-Aktion: Studieren; Führen; Kaufen; Herausfordern" for him. In the evening the user
  heard "a heap of unnamed people without talk or path actions": the tavern's guests
  (NNPC_TMntS_A_001..005, the doorway man among them). Their placement rows have no
  path-action data (FCmd_Purchase/Lure/Battle/Search_ID = None, Permission_FCmd 2) and no
  event (EventType_A..E 0); facing one, the game still picks them to talk to and the
  field-command list still holds the party's four actions, but the balloon stays away,
  Enter does nothing and J offers only "Sich trennen". In the whole placement table (2080
  people) all 493 NNPC_* and 45 NPC_* have neither (crowds, an event's henchmen, a few
  named story figures in dungeons). Since then those are left out of the radar, the list
  and the hint, also after the game's Talk ran for one (M.npc_wiring, read once per
  actor; unreadable rows: kept as before); the walker still keeps away from them and names
  one in the way ("Jemand steht im Weg"). Not heard yet: Pflastersten with the filter;
  whether the radar gets too busy in big towns.
- **Exits walked to their trigger box: in a unit test only.** From the Östliche to the
  Südliche Sonnschatt-Sandwüste the walker wouldn't go on into the next area (user,
  2026-11-18): it went for the exit actor's root (F_Desert_1_2, LevelTrigger_To_F_Desert_1_1
  at (-983,-3291)), which stands inside an invisible wall (collision_68), while the
  Trigger box that fires is a strip 2400 long and 64 thin 195 further south; the walk
  ended in a pocket of walls 90 short of it and re-routed every 2 s. Over all 416 exits
  in the area maps (level files): 33 roots outside their box (one 1100 away, T_Mount_L_A),
  14 inside a blocking volume. Since then an exit's goal is a place on its box's middle
  line with a floor for the capsule and nothing solid (NV.pawn_floor), nearest to the
  exit's SpawnPoint (where the game puts you coming in), sampled every 60 once per exit
  (log `EXIT goal`); none free: the root. Offline, without floors: 245 of 410 exits keep
  the root's spot, 90% move less than 112, 6 have no free spot.
- **People's names: checked once in the game.** The walker went to "the wrong people" (user,
  2026-11-18): it went to the right one, under a wrong name. A villager (uniq 316,
  CN_NP_MOS_000030) was listed as "Wachmann": its Talk hook fired at 10:16:34, and 18 s
  later a defeated guard's "Urgh ..." came through the path-action menu with no Talk of
  its own; learn_talk_npc pinned every speaker name on the last hooked NPC for 30 s, and
  the learned name came before the static one (shim.NpcName, the game's own speaker name
  from the placement TextLabel; the action prompt and the path-action hint had it right:
  "Wege-Aktion, Dörfler"). Since then a talk names its NPC only from its first line
  within 3 s of the hook, the static name comes first everywhere (the learned one only
  without one, or for "???"), and a record keeps the NPC's NPCLabel and starts over when
  another NPC reuses the address (npc_learned is keyed by address and lives all session:
  a person of the next area could inherit a name and "talkable"). In Pflastersten
  (2026-11-18) the walk to "Melancholischer Jugendlicher" ended at him (the path-action
  hint named him), the talk hook took the same person, and the list kept every name after
  two talks. Not tried: a path action's lines from someone else after a talk, as in the
  report.
- **A chest beyond a fence: in a unit test only.** In the Süd-Pflastersten-Kluft
  (2026-11-17) a chest 183 below the path lay beyond a fence, the ground sloping away
  behind it. The walker ran into the fence about 20 times, the same one-cell route each
  time ("ROUTE cells from (-1360,3105): 0,1~44"). The bump probe saw the fence at 74 on
  channel 0 and on the capsule's profile. Two causes:
  - The goal test took the cell above the fence: within one cell, and the floors
    linked, since the slope made the floor halfway about halfway down. The leg from
    that cell to the chest was never traced, because a trace all the way hits the chest.
  - No wall was learned, because nothing was learned within 250 of the target.

  Now the leg to a chest (also a hidden item or a marker on one) is traced at knee height
  from the goal cell to 80 short of it, on channel 0 and the capsule's profile. A hit that
  is not a person means "not the goal, search on" (log `ROUTE last leg blocked …`). Level
  when the chest is lower, rising when it is higher. People are left out on purpose: a
  shopkeeper or barkeep is talked to across a counter. A wall is now learned near the
  target too, unless the hit is within 120 of the target itself; step-in shops keep the
  old 250. Checked in a mock with this very slope and fence (test_fence.lua): the old
  test takes the cell above the fence, the new one goes round the fence's end. A free
  slope, a person on the leg and rising ground are not refused. With the check on for
  every target, the other router tests keep their results. Not walked in the game yet.
- **A save point is no person: in a unit test only.** A save point's book is an NPC in
  the game (its talk is the save menu). Before, saving there made the mod take it as a
  talkable person: it joined the people list and the radar rang for it (user,
  2026-11-17, the Maiya path). Now a person kept only by a talk, with no lines of its own,
  is checked once. Every save point in the saved logs has NPCUniqID 830 (text label
  CN_NP_SYS_000000_0000), or else its talk event is SC_SYS_SA0, and either way it stays
  out of the people and the radar (log `NPC omit: ... (save point)`). It is still in the
  marker list as the save point. Two other kinds of mute "system" people show in the
  logs, unknown what they are: ID 831 (CN_NP_SYS_000000_0010, in towns) and 912
  (…_0020, in dungeons). They still count as people once talked to.
- **The Flammhuld inn: the way in goes round the side. Built, not walked by the walker
  yet.** (2026-11-16) The inn stands on a stone base, its door on a landing 96 over the
  street (you at z 286, on the landing 382; the trigger at (-1140,-1510,415)). In front
  of the base three people stand in a row at x=-1314 (y -1532 "???", -1412 a child,
  -1298 a woman), 115-120 apart: no way between them (tried: stuck with two at 80). The
  way in, found by hand after a sighted check: round the base's left end (y < -1690), then
  right along stairs behind the base onto the landing; "Gasthaus, E" came at
  (-1180,-1608).
  - The walker said "Arrived" 152 away beside the base and went straight at it. Channel 0
    sees neither the base nor the stairs nor the landing (CHPROBE "up ch0=- ch1=28
    prof=28"), so floors and routes took it all for street, and the search took the start
    for the goal (within one cell). The floor check (c38e2eb, below) didn't help for the
    same reason.
  - Since 43c6784 a shop without a keeper (its trigger is the target) is reached only at
    its prompt, also on the way; at the end of the route the walker pushes on to the
    trigger for 2 s. Stuck within 250 of it or no prompt: "Eingang nicht erreicht, dort
    stehen 2 Personen" (people within 220 of the trigger; the follower, a ResidentGame
    actor, doesn't count).
  - Since then the route to such a shop measures floors with the character's own collision
    profile, takes what that profile hits as a wall (but people stay people), allows a
    rise over 45 between cells only on stairs, and takes a cell as the goal only when that
    profile walks in from it to the trigger at knee height (`ROUTE step-in` log lines).
    In a model of the inn (test_inn.lua) the route goes round the left end, up the stairs
    and onto the landing, from beside the base and from down the street; a person on the
    stairs is named. Not tried in the game; the cell grid (130) is coarse for the ~100-deep
    landing, so watch for "not reachable" there.
- **Targets on a terrace: built, not walked yet.** Every "same level" test took heights
  within 200-300 as one level. Since c38e2eb a target's floor counts, not its height: a
  down-trace under it (people and triggers don't block it). Floors over 100 apart are one
  level only along stairs (the floor halfway is about halfway up); a ledge is not. The
  search then looks for the way up, the walk doesn't stop below, and the lists say "höher"
  / "tiefer" for such a target. Where the trace starts inside something solid (a chest, a
  shut door) the old height rule stays. Channel 0 must see the terrace (not so at the
  Flammhuld inn, above). Checked in a unit test only (a mock street, terrace and stairs).
  Not tried: a real terrace, NPCs on steep stairs, exits on stairs. Log lines `ROUTE goal
  floor` and `NAVWALK not at the goal's level`.
- **The radar in the background: built, not heard yet.** Since 7fb543a the radar fades
  out while another window is in front and back in when the game is, the same test the
  game mutes itself by (the front window belongs to the game's process). Not yet heard
  in the game: Alt+Tab, minimizing, and the screen reader's own windows (the NVDA menu
  counts as another window too, for the game as well).
- **Side spaces: unit-tested and checked offline, not heard yet (2026-12-04).** The
  radar looks for openings in the walls around you about three times a second, such as
  an alley, an archway or a yard behind a gap. A fan of rays finds the house fronts
  around you, and each front is followed along its length, a point every 90 cm out to
  15 m from you. The space behind each opening is measured from inside, and the shim lets
  a sound near the opening ring in there and come back out of it (two slots,
  `AudioSetSpace`). Checked with a mock street in `tests/lua/room_walls_test.lua`: an
  alley 1, 2 or 4 m wide is found from 3 to 6 m off and 10 m ahead or behind, at every
  metre. Before, with the fan's fixed angles only, a 2 m alley was found only within 5 m
  along the street, and not even right in front of it from 5 m away. Offline on
  Victorskuhl's collision (`RING_SPACE=1` in `scripts/router-sim/ring.lua`), walking 20 m
  along a street: openings 1 to 5 m wide found from up to 8 to 11 m away. A scan takes
  120 to 290 traces there, in parts of at most about 80 per echo ring (`M.SPACE_BUDGET`).
  The log says `SPACE scans: 100, each ... traces and ... ms ...` every 100 scans, which
  is the cost in the game, still unmeasured. Two levels are set by guess and await the
  ear: `M.SPACE_GAIN` (the space's reverb, 4) and `M.SPACE_FLUTTER` (its flutter, 0.5).
  The log says `SPACE k: mouth (...) ... wide, ... from you, ... deep` when a space is
  taken. (2026-12-22: until then no alley between two houses was one, as no ray meets a
  town's houses. Now they count: beside 25 places each in three towns -- Nordkamp,
  Riverford, Steingrad's heights -- a space at 16, 13 and 3, before at 5, 7 and 0; a scan
  takes 230 to 300 traces there, at most 560.) Not tried: caves (side passages; their rough walls make few clean fronts),
  halls, and how often the spaces change while you walk along a street.
- **New markers: tried with one hidden item.** Since ea8078c the minimap's icons are
  compared every 2 s while you explore, and a new hidden item, objective, side story,
  exit toward the objective or traveler to recruit is said ("New marker: hidden item,
  right, 3872"). Tried in Atlasdam (2026-11-15, twice): Studieren on the tavern guest
  ("Ein verborgenes Objekt") made the game add the "!" at once and create its chest; the
  mod said it 2 s later and the walker led there. In Atlasdam, Studieren reveals a "new
  treasure" with three people (two tavern guests, a girl); the others give discounts or
  cheaper rooms. Not tried: a new side story, objective or traveler marker (the game
  adds them the same way), and a marker that comes up in another part of a level. Not
  said on purpose: what an area shows when you arrive, anything within 6 s of a teleport
  or level change, several icons changing at once.
- **Gone markers: in a unit test only.** On the Maiya path (2026-11-17) the objective was
  a story event's spot. A walk to the exit beside it crossed the spot, the scene played
  (Tressa brings the pirates wine), and the game took the objective's icon off the
  minimap. The marker list still had it, so the walker led to the empty spot and nothing
  happened. Since this fix an icon that is gone in two checks in a row, or at once after
  a scene, menu or battle, makes the marker list stale. The next navigator key rebuilds
  it ("Targets changed" when the selected target was the one that went). An objective,
  side story or traveler marker that goes is said ("Marker gone: objective"). Another
  target selected stays selected, and a paused walk to it goes on. Checked against a
  mock minimap (test_markergone.lua: the scene, a one-check flicker, two checks,
  teleport, level change). Not yet heard in the game. Log lines `MARKER gone:` and `NAV
  list refreshed (markers)`.
- **A picked-up hidden item stays on the minimap.** Its "!" was still there a minute
  later, so the marker list keeps it, as "hidden item, collected" (the chest's open
  flag).
- **The walker's "another side" was needed at one item only.** Since 37a2b95 it waits
  for the prompt at an unopened chest or hidden item and else tries up to three other
  sides ("No prompt here, trying another side"). Tried from behind the ledge at
  Atlasdam's hidden item (dev teleport): it went around and got "Untersuchen, E". At a
  normal chest on the flats the prompt came on arrival ("Öffnen, E", 2026-11-16). Not
  seen: a place where no side works ("No prompt at this item").
- **Side stories are named, not explained.** Since ea8078c the marker list says "Kit,
  side story" (icon type 7, seen on the flats); "traveler to recruit" (17) wasn't seen yet.
  What a side story is about is only in its dialogue.
- **Story bubbles: built from the game's code, not heard yet.** (User 2026-12-13,
  Stillschnee, Primrose: "Jemand anlocken, der Oren umstimmen kann." The tavern keeper wore
  the story's bubble; the marker list had only Oren and the save point.) The game marks most
  people of a story step with a bubble over their heads and no minimap icon (LevelManagerBP:
  an active event's Kind 0 / 3 gives eMAIN_MISSION 15, Kind 2 eSUB_MISSION 16; the icon 6 / 7
  only while they lie knocked out). The mod reads the bubble from PlayEmotionType (+0x930)
  and lists those people as "main story" / "side story" markers, in the person list after
  the name, and says a new one like a new icon; checked in a unit test
  (story_bubble_test.lua). Not yet seen in the game: whether the value stays 15 while you
  stand next to the person, and how many side story bubbles a town has (each is a marker).
  The log says `MARKER bubbles of N people: 8x14 15x1 ...` (every person's bubble, when
  it changes), `MARKER story bubbles: ...` (the ones listed) and `e15x1` in `MARKER icons:`.
- **Side story monsters behind an item: built from the game's code, not seen in the game
  yet.** (User 2026-12-15, the Raureif-Grotte: "there should be a boss here, not marked by
  a zone at the cave's end like the other optional bosses".) The Jotunn of "Der schlafende
  Riese" starts at an event box whose EventType_A is 14 (eHAVE_ITEM): the game plays its
  event only while the item in EventParam_A_1 is in the backpack (EventFunctionBP
  IsItemDeliveryCheck), here the info "Wo der Frostriese schläft" (INFO_SNO_TLA_007, item
  507) from Studieren on the Murmelnder Kauz in Stillschnee. The whole placement table has
  three such boxes: also the sea monster in Hauptmanns Fluch ("Fluch der Meere",
  Leviathansei) and the Schreckenswolf in the Wald der Läuterung ("Angstschafe", "Wo der
  Schreckenswolf schleicht"). The mod lists such a box as "Bosskampf, Nebengeschichte:
  <title>" while it finds the item in the save game's backpack (KSSaveGameBP_C
  PlayerBackpack +0x158, ItemList of ItemID/Num), and no longer once the box's
  SpawnEndFlag is set; checked in a unit test (event_box_test.lua) and against the
  user's save, where item 507 is in the backpack. Not yet seen in the game: the backpack
  read, the marker, the walk into the box. The log says `MARKER item event SS_SN1_0002A1
  needs INFO_SNO_TLA_007 x1 (item 507): have 1, listed (Der schlafende Riese)`.
- **Purple chests: named, but none heard yet.** Since 73ca347 a chest whose mesh wears
  the thief material says "purple" ("violett"); ObjectType 1 is the wood chest, 2 the
  plain one, 3 was seen only where purple chests are (Felsfall, the path to the
  Whisperwood). No purple chest was reachable from the test saves, so only the negative
  case is checked (the flats' two chests). "opened" (252661f) is checked in the study;
  opened chests still sort by distance and still ring in the radar.
- **The whole area is searched before "not reachable": walked once in the game.**
  (2026-11-16, user: a blind player can't first walk a bit the right way on luck until
  the walker takes over.) The router searches the start/goal rectangle plus 9 cells,
  then plus 20 (~2600 units, 6000 more traces); the third try, until then +40 cells and
  20000 traces, is now the whole area: where the level's chests, exits, doors, shops and
  people are, 12 cells round them (at least +40 round start and goal), with ~24 traces per
  cell of that box (40000 to 300000). Last comes a grid shifted by half a cell, over the
  whole area too (a passage 150-210 wide is open on some grid alignments only; the shift
  made chest 1 in the study reachable from the save point; since 2026-12-23 one search over
  all four grids, `NV.route_halves`). "Not reachable" now means the whole area ran out of
  cells. Running out of traces says "Kein Weg gefunden, Suchgrenze erreicht" and leaves the
  list alone. The walk says "Suche im ganzen Gebiet"
  when the third try starts and "Suche noch den Weg" every 10 s.
  - Speed: the walk's search computes 40 ms of every 100 while you wait (8 until
    2026-11-16: the 105-cell route on the Maiya path waited 2.8 s and computed for 0.24 s
    of it), ~50000 traces a second. The picture stutters during a search; you stand
    still then anyway. In the game (2026-11-16, 22:26): the 132-cell route from the Maiya
    path's entrance to chest 3 (19023 long) came in 0.3 s, its cells traced already by the
    background check.
  - Why: on the path to the Maiya caves (Küstenland) chest 3 lay behind an invisible
    wall; the way round went through the north of the map (105 cells, 14840 long). After
    a battle 300 further along that way, every try ran out of traces (53040 in all) and
    the walk said "not reachable" twice.
  - Once a walk got stuck in an area (a learned wall), every search there takes the
    whole area at once: on the Maiya path three more bumps along the same invisible wall
    came from small boxes that held only routes through it.
  - In mock maps (test_whole.lua) a way round beyond the old +40 box is found (57000
    traces); a target with no way fails on cells after the shifted grid (190000 traces,
    ~4 s in the game at that speed). Not tried in the game: watch how long a failing
    search takes in a big town, and the `ROUTE area from` / `ROUTE whole area` log lines.
  - The +20 box fixed the Palasttor cases (the study and the palace exits, a guard
    up-left: all reachable only via the stairs outside the small box). Atlasdam's
    buildings at ~16000 units and one "2922, above" were "not reachable" with the +40
    box; not tried again.
- **Water and invisible floors: walked in the game.** (2026-11-16, user: "er will immer
  durch das Wasser, er müsste über die Brücke") On the path to the Maiya caves the water is
  filled with invisible blocking volumes (the level file F_Sea_1_1: convex "Box brushes",
  z -475 to 1525), and the bridge's deck is four invisible slabs (z 425 to 507, x 1295 to
  1695, y -1660 to -280) over a volume that ends at 355. Channel 0 sees neither: every
  route waded through the river with "soft" steps, the walk learned 15 walls in a row, and
  no route took the bridge.
  - Now a cell is a place only where the character fits: its knee and head points (55 and
    150 over the floor) not inside anything the character's own collision profile blocks
    (people excepted: the people rules keep away from them). Where channel 0 finds no
    floor, or no room, that profile measures the floor: the bridge's deck. A target
    hovering 150 or more over its channel-0 floor gets its floor by that profile too.
  - Mock river (test_water.lua): the old router waded (9 cells in the river, 10 soft
    steps), the new one crosses on the bridge, also with a person standing on it, and
    reaches a target on the deck. Without the bridge, "not reachable" (the whole area ran
    out of cells), no wading.
  - In the game (2026-11-16, 22:26-22:50, Slot 1 in Rippeltiden, then onto the path):
    from the entrance to chest 3 the route crossed the bridge on its deck (floors 496 to
    541 over the river), went down a slope south of it and back north on the beach to the
    chest under the bridge (floor ~0): "Öffnen, E", no bump, no learned wall, no new route,
    ~30 s of walking with a battle between. From there to chest 4 (920 higher) the same:
    no bump. Log: `no-room=` and `capsule-floors=` in `ROUTE ok` / `ROUTE fail` (they
    count the search's own traces: 0 when the background check traced the cells), and
    `@z` in `ROUTE cells` where the floor changes by more than 40.
  - Gaps between invisible volumes: a straight step now also traces the character's own
    profile 40 to each side (the capsule's radius is ~42). Both hit: narrower than the
    body, no step (one under the bridge's east side looks ~72 wide in the level file); one
    hits: it grazes a wall, a "soft" step, so routes keep off invisible walls as off
    visible ones. Not on step-in routes (the inn's narrow side stairs). Mock: a 70-wide gap
    in an invisible wall is no way, a 160-wide one is. Costs ~20% more traces. Log:
    `too-narrow=` in `ROUTE ok` / `ROUTE fail`.
  - The level files hold all blocking volumes: `scripts/level-dump.py` lists them.
- **After a battle the walk goes on with its route: tried twice.** (2026-11-16)
  A battle, a menu, a speech bubble or a scene stops the walk ("Angehalten"), and the
  route is kept. The next Backspace for the same target walks on with it from where you
  stand ("Gehe los, dieselbe Route wie vorhin, insgesamt ..."), without a new search: if
  you stand within 150 of the rest of the route, in the same area, within 15 minutes,
  and the target (a person) moved less than 100. Otherwise it searches anew, as before.
  Log line `NAVWALK on with the old route`. On the Maiya path after both battles (to chest
  3: "4 from its leg 26 of 43"; to chest 4: "2 from its leg 18 of 26"), each walk then
  reached its chest.
- **The list is checked in the background, but not everything** (user request
  2026-11-13: offer only targets you can reach, or say which you can't). While you
  explore, the walk router checks the open list quietly (40 traces per tick), nearest
  and focused targets first; Palasttor's 5 exits took ~13 s with the big box. Failures
  say "not reachable" and go last when the list is built again. Not checked: targets
  inside a house you're not in (they say "inside a building"; the walk goes to the door)
  and, from inside a house, targets outside it. A result only holds within 600 of where
  you stood, so after walking off the list is checked again on the next build.
  Since 2026-11-16 a check's time limit counts only its own work: it waits while you
  walk or fight, and that wait had used up its 76 s on the Maiya path, so the chest
  said "not reachable" though the walk found the way. It also takes the whole area, as
  the walk does, and running out of traces there gives no verdict (checked again on the
  next list build).
  Also since then the checks from one spot and the walk you start from that spot share
  their traces (the walk never did: a door opened since would still look shut -- so not
  within 150 of a door; E needs you within ~35 of one). The target you have selected is
  checked with 10 ms slices instead of 4, so its cells are often traced before you press
  Backspace. In a mock street (test_share.lua) the walk right after the check needed 508
  new traces instead of 6482, the same route, still clear of a person standing in the
  way. In the game: the walk to chest 4 took over the check's traces ("ROUTE takes over
  the traces of the checks from here", 491 traces, 0.2 s); the one to chest 3 came after
  a finished check (1451 traces, 0.3 s).
- **Ledges are no steps: in a unit test only.** In Ravus manor's library (user, 2026-11-20)
  the route to a chest (TrsrBx_Cliff_D11_02 at (210,-3150), floor -400) went over the
  tables: their tops at -300 (papers on them) were cells "@-299" between floor cells
  "@-399", the knee-high line rising with the step cleared each table's edge, and the
  walk bumped and re-routed for minutes. Since then a rise or drop over 45 between two
  cells is a step only where the floor between them climbs: NV.rise_ok probes the
  capsule's profile at both ends (level there = no rise: the river bed under the Maiya
  bridge's invisible deck) and at 1/2, 1/4 and 3/4 (a point clearly between the floors =
  stairs or a ramp); otherwise a ledge, refused (ledges=N in the ROUTE lines). Not tried
  in the game: whether the library's chest has a way round the tables at floor level,
  and stairs whose steps the capsule's profile doesn't see.
- **Inside a building, by the game's own flag: not walked yet.** In Klarach (user,
  2026-11-19) Alfyn, to recruit, could not be reached, nor a chest. Alfyn's figure
  (PC_TRivS_000A at (-30,-560), HouseInFlag off in its placement row) stands outside,
  200 south of Zeph's house: inside the room box's 250 padding and on the inner side of
  the doorway plane, so the walk went to Zeph's door, and Zeph (NPC_TRivS_M_002A_Lead) stands
  70 in front of that door: "Zeph steht im Weg", every time. The chest
  (TrsrBx_River_TS_03 at (-290,250), HouseInFlag on) stands in the house's side room
  (Nina's: bed, carpet), on the OUTER side of the doorway plane: "not in a building", and
  the whole-area search failed. Every placement row has HouseInFlag; a person carries its
  row (PlacementData), a chest only its spot, so the table's object rows are indexed once
  (PLACED log line) and a chest is matched to the unit (rows of all maps share the table:
  two on one spot = unknown). Since then false = in no house, true = the padded room box
  alone picks the house; unknown as before (NV.target_in_house, M.house_door_for's tin).
  The chest stays out of reach while Zeph stands at his door, which the game wants: the
  only door of that house is behind him (the walls: BlockingVolume16/20 leave a gap of 85
  at the door). In the game's data he is inside the house for a stretch of Alfyn's
  story (variants B/C, flags 5960-6324), so the chest is probably meant for then. Not
  heard in the game yet: Alfyn reached; the chest said to be "inside a building".
  The flag only speaks for TOWN houses (those with a room box): in Ravus manor (user,
  2026-11-20) a chest (TrsrBx_Cliff_D11_01 at (340,2250), HouseInFlag off) lies behind one
  of the manor's room doors ("Ivons", no room box), and the flag had stopped the fallback to
  that door after the failed route ("Nicht erreichbar"). Since then false counts only for a
  door with a room box; dungeon doors get the doorway-plane fallback as before.
- **Room detection only works for some buildings.** "Inside a building" comes from the
  box around a door's room parts (since 2026-12-21 its `Actor_Def`, the room the game
  shows once you are in; before, `Actor_Room`, which is the facade seen from outside --
  see the walker section), and since 2026-11-14 the target must also be on the inner side
  of the doorway plane, so people standing in front of the door (the Wachmann) no longer
  count. The academy rooms list only wall pieces on one line, so for them the
  doorway-plane fallback is used after a failed search -- which the background check now
  runs by itself: the headmaster says "inside a building" a few seconds after the npc
  list opens. The padding can still catch someone beside a house's side wall. Checked
  in-game: Russell, Mercedes (library) and the headmaster (office upstairs) all reached;
  the Wachmann is walked to directly. The inner side of a doorway is the game's own
  (IsHouseIn: the BorderBox's forward side) since 2026-12-21 -- from 2026-11-15
  (c62c659) to then the room's parts could turn it, and turned 29 doors to the street --
  and whether YOU are in a house comes from the game's own flag (IsHouseEnter), see the
  walker section. Since 2c6c435 triggers that
  only switch the light (the academy's SchoolLighting_Out, _IN, _In_Library:
  ForceHouseOut, no door object) are no buildings at all, and "Leaving the building
  first" needs a door that shuts; by the study's entrance SchoolLighting_Out had sent
  every walk to an unreachable spot a floor up. Other towns' triggers were not dumped.
  Room boxes overlap: in Flammhuld the tavern's box reaches 1600 past its door, over
  House_B, and the first door in the list that held a target won. The walk to the
  Söldner in House_B (its door 116 away) went to the tavern's door and then round House_B's
  walls (user, 2026-11-16). Now every door is weighed: the one nearest the target wins (a
  door on another floor counts farther), unless your own house holds the target and its
  door is about as near. And the walk now goes to the target's door from 60–120 away
  too (before, it routed straight in, failed after 10 s and said "press E" where the
  prompt doesn't show). Only checked with the logged positions in a unit test so far,
  not yet in the game.
- **Exit names are only checked in Atlasdam.** "exit 2 of 5: to Palast von Atlasdamm"
  comes from the exit's own labels; all five Palasttor exits had one. An exit without
  labels falls back to its level's town name (never seen yet), and a field or dungeon
  exit has not been tried. The exit to Atlasdamm is story-blocked right now ("Das ist
  wohl nicht der Weg …"), so no walk into another level was compared with its banner.
- **Routing through doors is new and only checked in the academy.** Since 2026-11-14
  the router may cross shut house/room doors (cost 25 cells each) and the walk stops at
  each one for E ("A shut door on the way"). Checked: the door 2353 away behind the
  office door is reached that way. Still "not reachable" from the hall: two doors two
  and three floors up (dz 918 / 1058) -- the search runs out of cells (750-1100 nodes),
  so more doors or another wing lie in between. Not yet needed in a test: the step
  through an open doorway when no route is found from its threshold ("Through the door
  first"), and "Still shut. Öffnen, E, then backspace again" at a door leg. A search
  that dies at the start (`pops <= 3`, seen once in the academy) now makes the walker
  step free and try again (0fa43cb); a plain corner did not cause it.
