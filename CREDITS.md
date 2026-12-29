# Credits

GuideFusion is licensed under the GPL, version 3 only (`LICENSE.txt`). These are the parts that
come from elsewhere, and the addons it works with.

## Included

| Part | Comes from | Licence | Changes |
|---|---|---|---|
| `Maps/` (walking maps) | [Shortest Path Forever](https://github.com/cjber/shortest-path-forever), Copyright (C) 2026 Cillian Berragan and contributors | GPL-3.0-or-later | Converted to GuideFusion's own cells and layout by `tools/build_maps.py`, 2026-12-28 |
| `Data/Roads.lua` (roads) | Shortest Path Forever, as above. Its list of road textures was reviewed by [Polestar](https://github.com/Polestar-Guides/polestar) | GPL-3.0-or-later, as stated by Shortest Path Forever | Tiles renumbered and repacked by `tools/build_roads.py`, 2026-12-29 |
| `Data/FlightCourses.lua`, `Data/FlightPoints.lua`, `Data/Transports.lua`, `Data/MapOverlays.lua` | Tables of the game client, read through [wago.tools](https://wago.tools) by `tools/build_client_data.py` | Game data of Blizzard Entertainment, used as facts | Reduced to courses, positions and texture numbers |

Code, icons, textures and sounds are GuideFusion's own. The scripts in `tools/` belong to the source
code. The installed copy does not need them, so whoever passes GuideFusion on has to offer them too.

## Used while playing, not included

GuideFusion reads what these addons have loaded. It contains none of their code, guides or data.

- **[QuestieDB](https://github.com/Questie/QuestieDB)**: quests, people and places, also the towns
  that ways keep out of. Required.
- **RestedXP Guides**: guides and progress. Optional.
- **DungeonJournal**: its quest routes for dungeons. Optional.

## Thanks

The layout of the window was inspired by Polestar.

## Independence

GuideFusion is not affiliated with or endorsed by RestedXP, Polestar, Questie, DungeonJournal,
Shortest Path Forever or Blizzard Entertainment. World of Warcraft and Blizzard Entertainment are
trademarks or registered trademarks of Blizzard Entertainment, Inc.
