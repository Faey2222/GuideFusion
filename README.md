# GuideFusion

Addon for WoW Forever that shows the journey of your leveling guides: an animated
route map with zones, travel and dungeons. It contains no guides: it uses those of RestedXP Guides and Polestar
if they are installed, and makes dynamic ones from QuestieDB.
It does not replace guide addons: it gives them one common interface and adds what goes beyond a
single guide, such as adapting routes, making own ones and sharing them in a group whose members
have the same addons and guides. GuideFusion is an independent project and not affiliated with
RestedXP or any other addon it works with.

**Status: 0.37.8, an early version. Expect rough edges and please report what goes wrong.**

## Install

Copy the folder `GuideFusion` into `World of Warcraft/<Forever client>/Interface/AddOns/`
(the folders `tests` and `tools` are not needed). New files need a full restart of the client, `/reload` is not enough.

| Addon | | What for |
|---|---|---|
| QuestieDB | Required | Quests, people and places: dynamic guides, own quests and dungeons, exact quest levels, towns of the other faction |
| RestedXP Guides | Optional, recommended | Finished guides with their steps and advice. It then runs the guides, also the dynamic ones |
| Polestar with `Polestar_Guides` | Optional | Its guides, followed in the same window. It then runs them |
| DungeonJournal (`ForeverDungeonJournal`) | Optional | Its quest routes for dungeons stand in the lists and open as guides |

Without RestedXP Guides, GuideFusion follows its own guides itself. This is new and has only been tested outside the game so far.

## Use

- The first time, a **setup** shows which addons are there and lets you choose the views of step and group window, route and arrow.
  Open it again with `/gf install` or in the settings (General). `/gf install check` also reads all guides anew.
- `/gf`, the button at the minimap, the one in the menu of Esc or a key binding (category AddOns) opens the window.
  A right click on the button at the minimap opens the guides, dragging moves it.
- Size: drag the lower right corner or turn the mouse wheel with Ctrl held, right-click the corner for the
  original size. The button beside the gear hides the left column.
- While you quest, the window follows your current step, and minimap and world map show the way to
  the next goals.
- **Step window**: what to do now, with ticks and progress, what runs alongside and what comes next.
  It takes the place of RestedXP's window, which works on unseen. Click a line to tick it off.
  Three views (list button or right click): full with all steps, compact with the next ones, ultra
  compact with the task only. Paused, only the title is left, arrow and maps show nothing; in dungeons that
  happens by itself unless you turn it off. Bars show the remaining flight time and waiting times.
- **Ways on foot** (settings, route line): prefer roads or take the fastest way. Both keep out of towns of the other faction if QuestieDB is installed.
- **Tabs**: tabs stand beside the step window (on top of it in the ultra compact view), the plus next to them opens another guide beside the running one, up to five. Only the active tab
  leads arrow, maps and buttons, every guide keeps its step.
- **Group**: a window shows the step of everyone in the group who has GuideFusion, and their experience. Its button synchronises your guide:
  everybody sees your step and what is still missing for it, waits for the slower ones and can share missing quests. A dynamic guide can be made for the whole group. No guide text
  is ever sent, only checksums, numbers of steps and quests, level, experience and how long the session lasts;
  the experience of those without GuideFusion is taken from the addon Readycheck if they have it; everyone builds it from guides that all of them own.
- **Accompany**: if guides differ and somebody's goal is much closer, the step window offers to go along. Arrow and maps
  follow their guide until both lead the same way again. Sent are the coordinates of the goal and quest numbers.
- **Guide menu**: a click on the guide's name in the step window switches guides or optimizes the running one.
- The running guide with its progress stands above the guide list and is marked in it. A click leads to the
  current step.
- **Recommended guides** below it suit your level. The colour of a level range shows how
  well it fits: green now, yellow and orange later, grey behind you.
- **Buttons** for quest items and targets sit on the step window until you drag them away.
- **Far places**: the route takes the fastest way, on foot, by known flight paths, ship, zeppelin or tram.
- **Direction arrow**: points along the walking path and shows distance and time. Drag to move.
- **Dead**: arrow and route turn red and lead to your corpse. Back to life, the guide goes on where it was.
- **Bronze**: step window, tab, arrow and route turn from blue to bronze while a route from DungeonJournal is active. A strip below its name says where it comes from. Guides from RestedXP and Polestar both stay blue.
- **Own destinations**: **Find a place** above the map (in the step window: menu) leads to the
  nearest flight master, inn, repair and so on (needs QuestieDB). Shift-click on the map or right-click a sign leads anywhere. The guide goes on after arrival.
- The gear opens the settings: style, colour and width of the route, minimap, world map, arrow, step
  window and main window.
- Left: your RestedXP guides, split into guides with and without dungeons. The star at the top right adds a guide to your favorites.
  Selecting one only previews it.
- **Start guide** makes it the active guide in RestedXP.
- **This chapter / To the end** follows RestedXP's chapter chain.
- **Zone / Continent / World**, the mouse wheel or a right click changes the map.
- Click a station or a point on the map to jump there. **To the current step** leads back.
- **Find the best guide** (below the recommended guides) suggests where to start at your level.
- **Optimize** turns a guide and the chapters after it into your own route:
  - leaves out quests that are grey (or green), done or out of reach; prerequisites of the rest stay
  - adds dungeons and own quests, including missing prerequisites, where they cost the least detour
  - **Save and start** starts the route. RestedXP lists it as "GuideFusion: ..." if it is installed.
  - every change can be undone; right-click a sign on the map to take its quests out
  - right-click one of your routes in the list to adapt or delete it
- A running route adapts itself after a level up. Steps behind you never change.

## Design

| Path | Purpose |
|---|---|
| `Core/Types.lua` | Shared data model |
| `Core/Journey.lua` | Pure logic: timeline, stations, playback |
| `Core/Sources.lua` | Registry of guide sources, chapter loading |
| `Core/DungeonIndex.lua` | Finds out which guides visit dungeons |
| `UI/Origins.lua` | Sorts guides by the addon they come from |
| `Core/Favorites.lua` | Guides marked with a star |
| `Core/Router.lua` | Own pathfinding on own walking maps |
| `Core/Walks.lua` | Replaces straight legs by walking paths, in the background |
| `Core/Trip.lua` | The way ahead in the running guide, from the character to the next goals |
| `Core/Settings.lua` | All settings, their limits and the sounds |
| `Core/Shape.lua` | Pure logic: round corners, bows of flights |
| `UI/RoutePainter.lua` | Draws route lines, dots and sparkles on any frame |
| `Core/Flights.lua`, `Data/FlightCourses.lua`, `Data/FlightPoints.lua` | Real courses of flights, the flight the character is on |
| `UI/GuideMenu.lua`, `UI/MinimapButton.lua` | Quick choice of guides, button at the minimap |
| `Core/Travel.lua`, `Data/Transports.lua` | Fastest way to far places, courses of ships and zeppelins |
| `UI/StepList.lua`, `UI/ActionBar.lua` | All steps of the guide, buttons for items and targets |
| `UI/Arrow.lua`, `UI/StepWindow.lua` | What stays on the screen while questing |
| `UI/FlightMark.lua` | Marks on the flight map where the way goes on |
| `UI/Floating.lua` | Position and size of these two |
| `UI/SettingsPage.lua` | Settings with live preview, built from `Core/Settings.lua` |
| `UI/TargetMenu.lua`, `Routes/Services.lua` | Own destinations, nearest services |
| `Routes/Supplies.lua` | Reminds of merchants where the guide leads past them |
| `UI/RouteOverlay.lua` | Draws the way ahead on minimap and world map |
| `UI/MainWindow.lua` | Window with map, card and playback |
| `UI/WindowLists.lua`, `UI/WindowRoute.lua` | Its left column, adapting routes |
| `UI/Placement.lua` | Position and size of the window |
| `UI/JourneyTree.lua` | The journey as a tree of chapters, zones, dungeons and steps |
| `Media/` | Own icons and textures, drawn by `tools/build_media.py` |
| `Maps/` | Walking maps, built by `tools/build_maps.py` |
| `Data/MapOverlays.lua` | Explored map parts, built by `tools/build_client_data.py` |
| `Sources/RestedXP.lua` | Reads guides from RestedXP |
| `Sources/Polestar.lua` | Reads guides from Polestar and controls it |
| `Sources/Closet.lua` | Puts windows of other addons away |
| `Sources/Engine.lua` | Runs own guides when RestedXP is not installed |
| `Core/World.lua` | Map and world coordinates, also without the library HereBeDragons |
| `Sources/RestedXPRoutes.lua` | Second half of the adapter: takes steps over, registers finished routes |
| `Routes/Planner.lua` | Pure logic: what is worth doing, where own steps fit in |
| `Routes/Routes.lua` | Creates, adapts, stores and restores routes |
| `Sources/DungeonJournal.lua` | Takes over the quest routes of DungeonJournal instead of its arrow |
| `Routes/QuestData.lua` | Quest facts from QuestieDB |
| `Routes/Towns.lua` | Towns of the other faction, worked out from the installed QuestieDB once per version |
| `Routes/Advisor.lua` | Best entry for a character's level |
| `Routes/Graph.lua`, `Cipher.lua`, `Vault.lua` | Storage format, encryption, account binding |
| `UI/RoutePanel.lua` | Left column while a route is adapted |
| `UI/` | Map, list, menu, message strip and other parts |

A new guide addon needs one file in `Sources/` that implements `GFSource`.

GuideFusion only reads guides RestedXP and Polestar have already loaded. It does not decrypt or export them. Steps a dynamic guide
takes over stay in your own route, encrypted on your computer.

Own routes contain the steps they were made from, so they survive reloads and guide updates.
They stay in the character's saved variables, encrypted (ChaCha8) with a key made from the
Battle.net account. The way the key is made is visible in this code: that stops casual reading
and copying to another account, not a determined attacker.

## Known limits

- Walking paths are accurate to about 8 yards. Where several floors lie above each other,
  the closest one is assumed. Without QuestieDB hostile towns are not avoided.
- Legs without a path, or longer than 5000 yards, are drawn as a thin straight line.
- On minimap and world map, flights and ships follow their real course. The map in the window and
  steps after the current goal show a bow instead. After a `/reload` in the air the course is unknown.
- The step window hides the guide windows of RestedXP and Polestar by moving them to an invisible place. Polestar's
  search and group finder stay, its flight timer, its mark on the flight map, its
  alerts before ships and trams arrive, all its sounds, what it says in the chat by itself and what it writes to the
  group about your quests go. Its answers to commands and what it deleted from your bags are still told. RestedXP's lines about its target macro, its sound for units it found and
  its messages to the party about steps are off as well; its own settings are put back when you log out.
- The buttons show what RestedXP offers, and like there they cannot change during combat.
- Without RestedXP, the buttons lead to the people and enemies of the step and offer items that a quest gave you.
  Flight paths count as known once a flight map was open, and flight times are worked out from the length of the course.
- With RestedXP, flight paths count as known once RestedXP has seen them, for example at an open flight map.
- Travel times are estimates. The hearthstone is not planned in, nor are ship lines whose use in the
  game is not confirmed (Southshore, Tanaris).
- The route shows what RestedXP selects for your character, class and settings.
  Steps that depend on your quest log are always shown.
- Dungeons are recognised by RestedXP's "enter dungeon" steps. Unusual guides may miss some.
- Routes are planned from quest levels and prerequisites. Leaving out quests can cost experience
  you need later, the route does not calculate that.
- A route of DungeonJournal is taken over as it is at the click. A second click renews it.
- If RestedXP and Polestar both have a guide open, the one started last leads. Both keep running, so both may
  accept and turn in quests automatically if their settings say so.
- Guides of Polestar can be followed and are a base for dynamic guides, and those for leveling can be optimized.
  Dynamic guides leave its optional quests out. An optimized one lists them under "Left out", where you can add them.
  Ways that depend on where you are at the moment are left out in both.
  In a group, a guide of Polestar is only recognised if everyone has the same version of Polestar. Routes from
  DungeonJournal are made for each character, so steps are matched by their quests.
- Polestar was connected by reading version 0.5.1. If a later version lacks something GuideFusion needs, its
  guides disappear from the list and a message says so.
- Without QuestieDB, quest levels are estimated from the levels in the guide's name.
- Own steps are as good as QuestieDB's data: quests started by items have no place to go to.
- A changed Battle.net tag makes stored routes unreadable.
- The way ahead is not searched inside dungeons.
- Playback speed is made for watching, not a travel time estimate.

## Tests

    pip install lupa
    python tests/run_tests.py
    python tests/run_tests.py <path to RXPGuides>

## Licence

GPL-3.0-only (`LICENSE.txt`). What comes from other projects is listed in `CREDITS.md`.
Source code: https://github.com/Faey2222/GuideFusion

## Look

Colours are in `UI/Theme.lua`. The files in `Media/` are drawn by `tools/build_media.py` (the logo
comes from `tools/logo.png`), those in `Sounds/` are synthesized by `tools/build_sounds.py`.
