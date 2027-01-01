# Changelog

## 0.37.9

If you already have 0.37.8, `/reload` is enough after the update. Coming from an older version, restart the game.

### Fixed

- The arrow could stay at an old goal until you went one step on and back again. This happened when the place of a step became
  known only after it had begun, or changed once a part of it was done. The arrow now notices this by itself within about a
  second.
- After the hearthstone or a portal the arrow could keep saying "You are there" although you were somewhere else. It now looks
  for a new way at once.
- Some steps have no place, so the arrow leads to the place of the next one. Once you were there it said "You are there" with
  the task of the current step. It now says that no place is given for this step.
- With RestedXP, routes did not use the new flight points of Forever, such as those on Mount Hyjal. The arrow then said "In
  another part of the world" instead of leading there.
- A journey was given up as a whole if its last part could not be walked on the map. It now leads to the closest flight point
  or harbour, and the last part is drawn as a straight line.
- While a way to a far place is still being looked for, the arrow now says so.
- After some searches without a way on foot, no new way was looked for when you walked on. It is now.

## 0.37.8

If you already have 0.37.7, `/reload` is enough after the update. Coming from an older version, restart the game.

### Changed

- Guides from Polestar now look the same as those from RestedXP: step window, tab, arrow and route are blue. Bronze is left
  to routes from DungeonJournal.
- Ticks and progress in the guide list are there at once after a reload. They are stored for each character: how many
  quests a guide has and how many are done, not which ones. The first time, a moving line and a percentage below the title
  show that your progress is being checked.

### Fixed

- A guide you had gone through to its last step got no tick if you had left out quests on the way. It now counts as
  completed in the list and is no longer recommended. This goes for guides from RestedXP and Polestar.
- A guide from RestedXP that you had left at its last step was over as soon as you started it again. It now begins at its
  first step. Guides that are open in a tab still go on where you left them.
- At the end of a guide from RestedXP the last step came back after it was ticked off, and the next guide did not open. This
  happened while a task alongside was still open. GuideFusion now opens the next guide. If you do not have it, a message
  names it and leads to the recommended guides.
- Quest items that a guide from RestedXP tells you to destroy were listed as "Unclear". They are now "No longer needed",
  unless a quest in your log or one you have not done yet asks for them.

## 0.37.7

If you already have 0.37.6, `/reload` is enough after the update. Coming from an older version, restart the game.

### Fixed

- In steps without a place of their own, such as one with the hearthstone, the arrow showed the text of the next step. The
  text at the arrow is now always about the current step, as in the step window.

## 0.37.6

If you already have 0.37.5, `/reload` is enough after the update. Coming from an older version, restart the game.

### Changed

- The walking maps are those of Shortest Path Forever 1.62.8. Ways in Stormwind stay on the streets and no longer run under
  the city, and places nobody can get to are gone.

### Fixed

- In steps with several places the arrow could jump back to the first one after it was reached and stay there with "You are
  there", until the step was changed. It now keeps leading to the next place.

## 0.37.5

If you already have 0.37.4, `/reload` is enough after the update. Coming from an older version, restart the game.

### Fixed

- Guides of RestedXP in other languages have names that are only half translated, such as "Jabbering Ghul". The target
  button had the right name, the step window and the arrow did not. All of them now use the name the game uses, if the step
  tells who or what is meant. So do items in brackets. Needs QuestieDB.

## 0.37.4

If you already have 0.37.3, `/reload` is enough after the update. Coming from an older version, restart the game.

### Fixed

- After a step with the hearthstone the arrow went on saying "Hearthstone" in the following step, even if the character
  had already arrived. It now leads to the place of the step once the hearthstone was used, its step is over, or the place
  is close. The same goes for flights.

## 0.37.3

If you already have 0.37.2, `/reload` is enough after the update. Coming from an older version, restart the game.

### Fixed

- Polestar showed its shopping list at the auction house. It is hidden now while GuideFusion shows the guide.
- In a step that flies somewhere, the arrow led to the flight master the guide expects you at, even if that took a flight
  of its own. It now leads to the closest flight master you can fly there from, and the flight map marks the destination
  of the step. Who is already there gets the step ticked off.
- The name of a flight destination below the arrow is no longer cut off.
- While the guide of another addon leads, Polestar no longer has a guide open in the background. It only provides its data.
  The guides that were open there, and the step in them, are kept for when they are needed again.

## 0.37.2

If you already have 0.37.1, `/reload` is enough after the update. Coming from an older version, restart the game.

### New

- If the current step needs a quest you have not accepted although you could, a strip above the step says so. A click
  leads to whoever gives the quest. Needs QuestieDB.
- The ring around the level in the group window shows in teal what a member gets for finished quests that are not turned
  in yet, and behind it in blue what is rested. The tooltip has the numbers. The others need this version as well.

### Changed

- Whoever synchronises their guide with the group goes on doing so after a `/reload`.
- Items to use and people or enemies to target are two bars now, each with its own place, size and switch. Items are bigger,
  have a cyan border and sit below the arrow until they are dragged away. They light up at the place where they are needed.
  Targets stay where the buttons were and have a border in the colour of their kind.

### Fixed

- In steps with several places the arrow said "You are there" at a place on the way and only went on after a few more yards.
  Now it leads on to the next place of the same task as soon as one is reached.
- If a step has a place on the way to its goal, such as the entrance of a camp, the arrow led back there even if the
  character had come from another side. Such a place is now left out where it would be a detour.
- Some steps have a whole round of places around a single enemy. The arrow went through them one by one. If QuestieDB knows
  the one spot where the enemy stands, the arrow now leads there.
- For enemies and things with several spots the arrow now leads to the closest place of the guide that lies among them,
  as QuestieDB knows them. Once all of these are reached, it leads from spot to spot as long as something is missing, and
  no longer away to a place of the guide where none of them are. Of several kinds the closest one is next.
- If a step has no place of its own, the arrow showed the text of a later step. Now it says what is to be done.
- The arrow, the goal card, the stations and the tooltips of the map name people and items in the language of the game, as
  the step window already did.
- Objectives of a quest you do not have were shown as open, such as "0/8", even if the guide does not ask for it. Now the
  step only mentions the quest as optional and says who gives it.
- With RestedXP and Polestar installed, the one whose guide was not followed went on unseen and accepted quests of its own
  guide. Now only the addon whose guide you follow accepts quests.
- The button of Polestar for quest items is hidden, as its other buttons for the step are.

## 0.37.1

If you already have 0.37.0, `/reload` is enough after the update. Coming from an older version, restart the game.

### New

- `/gf arrow` writes into the chat where the arrow leads and why. Please add that to a report if the arrow is wrong.

### Fixed

- In steps of RestedXP with several places the arrow stayed at the first one. Now it goes on to the next place once one is
  reached or its task is done. Places of side tasks no longer count.
- If the guide gives only secondary places for a step, such as for an enemy that walks around, the arrow led to the next
  step. Now it leads to the first of these places. If the guide gives none at all, the place from QuestieDB is used.

## 0.37.0

This version has new files: restart the game after the update, `/reload` is not enough.

### New

- Where the guide leads past merchants, a notice says what is worth doing there: sell grey items, repair, buy arrows or
  bullets, food or drink. It only names what you need and what somebody there offers, once for each place, and leads to the
  merchant on a click. Off in the settings under "Notices". Needs QuestieDB.
- The group window shows how much a member has of each thing the step wants, such as "6/8 Claws". That is only known from
  those who have this version as well.
- The main window has a page "What's new" in place of "Find a place". The latter is still behind the pin in the step window.

### Changed

- The settings have more room between their lines. Those of the step window are on one page with tabs, and the pages of the
  route line and the group have tabs as well. What has nothing to do with the main window left its page: there are pages for
  general things, notices and other addons now. "Take the flight by itself" is with the walking paths of the route line.
  Everything you have set stays as it is.
- A guide is still recommended at its last level, such as 55-56 at level 56, as long as its quests are not nearly all done.
  Guides that lead on come before it.
- All sounds are louder.
- The settings that kept the numbers and buttons of other addons are gone, they only did half of what they said. Both stay
  away as long as GuideFusion shows its own. In their place the settings show which addons are installed and loaded, and
  switch on those that are off.
- The group window grows upwards, its lower edge stays where it is. The settings of the group can turn that around.
- The current step begins with its tasks, with their counts at the right. A sentence that only says once more what to loot
  is left at the enemies it names; the tooltip has all of it. Whatever says more stays. The compact view has advice in the
  tooltip too, and three dots behind the task tell of it.
- The group window says what a member is after in a few names instead of the whole sentence. Long texts there no longer lie
  over the next line.

### Fixed

- A paused guide no longer shows its route on the world map or its goal on the flight map, and takes no flight by itself.
- Quest items: many that were left over stayed under "Unclear" because of a quest "0" that was said to come next. They can go
  now. What belongs to a quest that can be repeated is no longer listed, nor are materials for professions. Items that are of
  use without their quest are never offered for deletion.

## 0.36.0

This version has new files: restart the game after the update, `/reload` is not enough.

- What runs alongside the current step has a window of its own above the step window:
  a line for each open task, with the rest in its tooltip. A click on the heading leaves only the number of open tasks,
  which is how the compact view begins; each view remembers it. The smallest view counts them too and always shows the
  current step, also if that has nothing to tick off.
- The size of the text in the step window and in the group window can be set, from 80 to 150 %, in the settings of each.
- The tabs of the open guides show their zone in three letters, such as WPL, instead of the first level.
- The step window shows one time for a flight. RestedXP could name another place, the one the mouse was on last, and that
  stood below as a second flight.
- No flight is taken by itself any more. RestedXP did so as soon as the flight map opened; the switches of Polestar and
  DungeonJournal for it have no effect either while GuideFusion runs. Those who like it switch on "Take the flight by itself"
  in the settings under "World map": it flies to the marked flight point, unless Shift is held.
- The tooltip of a member in the group window shows their experience in numbers, what is rested, and their session: when it
  began, how long it lasts, what it brought, experience per hour and the time to the next level. The session is only known
  from those who have this version as well.
- RestedXP's hidden arrow no longer writes to the chat that there is no direct path to a goal on another continent.

## 0.35.3

- Your dynamic guides and those of DungeonJournal close once their last step is done, and a message says so. The guide in
  the next tab goes on. Your own guides stay in the lists, and DungeonJournal offers the dungeon again, with the quests
  that are open by then.
- Guides you have completed have a green tick in all lists and step back a little, also those of RestedXP, Polestar and
  DungeonJournal. What counts is that nearly all of their quests are done; the tooltip says how many.
- While GuideFusion reads guides in the background, RestedXP no longer writes "Error trying to include guide" to the chat.

## 0.35.2

- The setup says "After reload" for an addon it has just switched on, no longer "Does not load".
- "Reload" at the end of the setup works. The game had blocked it with an error message.

## 0.35.1

- The setup opens once for everyone, also for those who have used GuideFusion before. It shows your present choices and
  changes only what you click. Finish or close it, and it does not come back by itself.

## 0.35.0

- After the first installation a setup leads through five short pages: the addons that belong to GuideFusion, step window,
  group window, route and arrow, each with an example that follows your choice. An addon that is only switched off can be
  switched on there. It dims the rest of the screen and steps aside in a fight. Meanwhile
  your guides are checked in the background, so the lists are complete sooner. `/gf install` or the button in the settings (main window) opens it again. Whoever already used
  GuideFusion is not asked.
- Ways into caves that the walking maps know only in part end as close to the goal as they can. Before, there was no way at
  all, as to the Ancient Egg in Jintha'Alor.
- When you are dead, the arrow turns red, and arrow, minimap and world map lead you back to your corpse, also while the
  guide is paused. Spirits get a way of their own: across water and without flights or ships.
- The group window hides while the guide is paused. An option keeps it.
- Buttons that are only a sign light up with round corners, like all others.
- You can accompany somebody of your group whose guide leads elsewhere. Arrow, maps and step window then show where they
  go, while your own guide waits, and takes over again once you are on the same way. If their goal is much closer than
  yours, the step window proposes it; an option does it without asking. A click on their card in the group window works
  as well, also for those without GuideFusion: then the arrow leads to them.
- The group window has a new look with a card for each member, and says things only once.
- The group window has three views like the step window: everything with distance, way to the next level and all tasks,
  only the step of each member, or one line for each. Its new menu button or a right click changes them.
- The ring around the level fills with the experience of everyone below level 60, dimmer where they are rested. Point at it to see how much is left to the
  next level and how rested they are. The others need this version for it, with "Share my progress" on, or the addon
  Readycheck, whose messages to the group are read for the time being.

## 0.34.1

- First version that is not marked as an alpha, so that it can be found and installed like any other addon. The addon is
  still young and works the same as 0.34.1-alpha.

## 0.34.1-alpha

- The mark on the flight map is a filled badge with a bright rim now and stands out clearly.
- The menu that Esc opens has a button for GuideFusion. The one of Polestar is hidden there while GuideFusion leads.

## 0.34.0-alpha

- The step window says which flight, ship or tram comes next on the way to a step, like the arrow does, and where the
  flight starts.
- The flight map marks the flight point the way goes on to.
- Routes from DungeonJournal and guides of Polestar can be synchronised in a group and show who is at which step.
  Everyone in the group needs this version for it.
- While a guide is synchronised, the group window says if it differs between you, by class, race, chosen dungeons or
  quests that are done already. Point at the line to see which quests that are.
- Routes from DungeonJournal lead to every area a quest needs, not only to the first one, and leave out what is done.
- Polestar's button for full bags is hidden together with its other buttons.
- Polestar no longer writes the progress of your quests into the chat of the group, and tells nothing in the chat by
  itself any more. Its answers to commands and warnings about its installation or deleted items are still shown.

## 0.33.1-alpha

- Polestar no longer writes in the chat that a guide or a level is finished, which reward is best or what its guide
  skips. Replies to its commands, warnings and messages about money, bags and invitations stay.
- RestedXP is quiet too: no lines about its target macro, no sound for units it found and no messages to the party about
  finished steps and flights. Its warning about drowning stays, and your settings in RestedXP are not changed for good.

## 0.33.0-alpha

- Leveling guides of Polestar can be optimized like those of RestedXP, also without RestedXP installed: with everything
  that follows them, from the current step on.
- Quests that Polestar only suggests and group quests are left out at first. They are listed under "Left out" and come
  back with a click, together with the quests they need. A switch adds all group quests at once.
- Setting the hearthstone and visits to the class trainer are steps of their own in optimized guides.
- Polestar's flight timer and its mark on the flight map are hidden, GuideFusion shows its own flight time.
- Polestar's buttons for hearthstone, items, target and travel are hidden like its other step buttons. The buttons of
  GuideFusion now offer the hearthstone when a step of Polestar needs it.
- Polestar's banner before a ship, zeppelin or the tram arrives is hidden, together with its other notices in that
  place and the blinking of the task bar.
- Polestar's sounds are off as long as GuideFusion runs, warnings about breath, rares and quest timers included.
- Fixed: beside the way, arrow and line pointed straight across to it. They now lead on along it, and a new way is
  planned earlier.
- Fixed: steps of Polestar in dynamic guides could wait for a quest the character never got.
- Fixed: items to collect could be mistaken for quests.
- Fixed: a guide started again now always leads, even if another addon had taken over in between.

## 0.32.0-alpha

- Guides of Polestar: they stand in the list with those of RestedXP, open as tabs and are followed in the same
  window, with route, arrow, buttons and the steps ahead. Polestar still runs them.
- If both addons have a guide open, the one started last leads.
- The guide windows and arrows of RestedXP and Polestar are always hidden. The settings that kept RestedXP's window
  and arrow are gone: with several guide addons they only filled the screen. The settings that keep buttons and
  step numbers now apply to both addons. Polestar's search and group finder stay.
  Its offers of class quests and its bar with coordinates at the world map go along with its window.
- Tooltips of the route on the world map have the colours of the active guide and the size of all the others.
- Needs less computing time, above all while walking: the drawing on the minimap is pushed along instead of being drawn anew, and the windows no longer read everything in the same frame.
- The lists "All guides", "With dungeons" and "Without dungeons" are sorted by the addon the guides come from, as soon
  as there is more than one. Each addon can be folded. In the menu of the step window each opens a menu of its own.
- The plus beside "Start guide" opens the guide in a new tab, so the running one stays open.
- The preview in the settings shows a real way through Elwynn Forest instead of a made-up line, and another one
  for "Fastest way" than for "Prefer roads".
- The dungeon quests of DungeonJournal stand in the lists of guides, without opening that addon. A started one
  becomes a route of yours, its entry in the list leads to it.
- Recommended guides are sorted by addon as well, and include the dungeon quests of DungeonJournal.
- The filter for levels is a field beside the title, in the look of the search, and no longer looks like a part of
  the list.
- "Your routes" stands below "Favorites", and routes you have saved no longer appear in the lists of all guides.
- The buttons of a guide have the same places on every page, no matter how many there are.
- News and problems appear in one kind of box that can be moved, news in blue, problems in red. It lies above all
  windows; before, the main window was drawn through it.
- Dynamic guides build on Polestar's leveling guides just like on those of RestedXP, also without RestedXP installed.
  The best chain may come from both. Groups can share such guides too, if all have the same version of Polestar.
- The boxes and the map in the settings have slightly round corners. Long explanations there go on in the next line
  instead of running out of the window.
- Favorites: a star at the top right marks the shown guide, the new entry "Favorites" lists all marked ones.
- The buttons in the corner stand on a dark ground where a map lies below them. The list of guides is wider,
  labels and buttons have round corners, and their green, yellow and red are as strong as the blue.
- Polestar's walking maps are only loaded when its own lines are shown, which saves memory and time.
- Polestar's signs at quests, its notes there and its button in the quest details go along with its window.
- Not yet: optimizing a single guide of Polestar, and comparing steps in a group that follows one directly.
- After this update the game has to be restarted once, a /reload is not enough.

## 0.31.3-alpha

- The button at the minimap is round and has the game's border, like the others there.
- RestedXP's group window and its quest cleanup button at the world map are hidden along with its window.
  "Keep RestedXP's window" brings all of them back.
- After this update the game has to be restarted once, a /reload is not enough.

## 0.31.2-alpha

- "Minimize" is now called "Pause" and also hides the route on the minimap. The world map still shows it.

## 0.31.1-alpha

- Fixed: nobody in the group was recognised ("without GuideFusion"), because the characters of WoW Forever
  have surnames. Everyone in the group needs this version.
- Players who did not answer are asked again after a while.
- The step window can be minimized, which hides the arrow as well. In dungeons it does so by itself (setting
  "Minimize in dungeons").
- The ultra compact view has tabs too, on top of the window, if more than one guide is open. Its menu button
  stands there as well, at the right.
- The version is shown in the settings and in the tooltip of the minimap button.

## 0.31.0-alpha

First public version. This is an alpha: expect rough edges and please report them.

- Works without RestedXP Guides: GuideFusion then runs its own dynamic guides, made from QuestieDB.
  This part has only been tested outside the game so far.
- With RestedXP Guides installed: animated route map, step window, arrow, route on minimap and world map,
  optimizing guides, dynamic guides that build on them.
- Tabs for several guides, quest routes of DungeonJournal as guides.
- Group window and synchronised guides. Not yet tested by two players in the game.
- GuideFusion does not include any guides.
