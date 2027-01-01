local _, ns = ...

-- What every version brought, for the page "What's new". Both languages stand side by side, so none is forgotten:
-- headline and text in English, then the same in German. The newest version comes first.

---@class GFNews
---@field title string
---@field text string
---@field icon string|nil

---@alias GFNewsKind "new"|"changed"|"fixed"|"note"

---@class GFRelease
---@field version string
---@field new GFNews[]|nil
---@field changed GFNews[]|nil
---@field fixed GFNews[]|nil
---@field note GFNews[]|nil

local isGerman = GetLocale() == "deDE"

---@param title string
---@param text string
---@param titleDe string
---@param textDe string
---@return GFNews
local function news(title, text, titleDe, textDe)
    return { title = isGerman and titleDe or title, text = isGerman and textDe or text }
end

--- Something new has a sign of its own.
---@param icon string
---@param ... string  as for news
---@return GFNews
local function fresh(icon, ...)
    local entry = news(...)
    entry.icon = icon
    return entry
end

---@type GFRelease[]
ns.ReleaseNotes = {
    {
        version = "0.37.9",
        fixed = {
            news("The arrow updates by itself",
                "Sometimes the arrow only pointed to the right place after you went one step on and back again. It now notices by itself when the goal of a step changes.",
                "Der Pfeil aktualisiert sich selbst",
                "Manchmal zeigte der Pfeil erst richtig, wenn du einen Schritt vor und wieder zurück gegangen bist. Jetzt merkt er selbst, wenn sich das Ziel eines Schritts ändert."),
            news("No more wrong \"You are there\"",
                "After the hearthstone or a portal the arrow now looks for a new way at once. If a step has no place, the arrow says so.",
                "Kein falsches „Du bist da“ mehr",
                "Nach dem Ruhestein oder einem Portal sucht der Pfeil jetzt sofort einen neuen Weg. Ist für einen Schritt kein Ort angegeben, sagt er das."),
            news("Routes to Mount Hyjal",
                "With RestedXP, routes did not use new flight points such as those on Mount Hyjal. The arrow now leads you there, even from another continent.",
                "Wege zum Hyjal",
                "Zusammen mit RestedXP fehlten bei der Wegsuche neue Flugpunkte wie die am Hyjal. Der Pfeil führt dich jetzt dorthin, auch von einem anderen Kontinent aus."),
        },
    },
    {
        version = "0.37.8",
        changed = {
            news("Same look for RestedXP and Polestar",
                "Guides from Polestar are now blue, like those from RestedXP. Only routes from DungeonJournal are bronze.",
                "RestedXP und Polestar sehen gleich aus",
                "Guides von Polestar sind jetzt blau, genau wie die von RestedXP. Bronze sind nur noch Routen aus DungeonJournal."),
            news("Your progress is there at once",
                "GuideFusion remembers which guides you have completed, so the ticks no longer have to load after every /reload. Only the first time your progress is checked. A moving line shows how far that has got.",
                "Dein Fortschritt ist sofort da",
                "GuideFusion merkt sich, welche Guides du abgeschlossen hast. Die Haken müssen also nicht mehr nach jedem /reload laden. Nur beim ersten Mal wird dein Fortschritt geprüft. Eine Laufleiste zeigt, wie weit das ist."),
        },
        fixed = {
            news("The next guide opens",
                "At the end of a guide from RestedXP the last step came back after you ticked it off. Now the next guide opens. If you do not have it, a message tells you its name.",
                "Der nächste Guide öffnet sich",
                "Am Ende eines Guides von RestedXP kam der letzte Schritt nach dem Abhaken wieder. Jetzt öffnet sich der nächste Guide. Fehlt er bei dir, nennt dir eine Meldung seinen Namen."),
            news("Completed guides get their tick",
                "A guide you had gone through to its last step looked unfinished if you had left out quests. Now it gets its tick and is no longer recommended. This goes for RestedXP and Polestar.",
                "Abgeschlossene Guides bekommen ihren Haken",
                "Ein Guide, den du bis zum letzten Schritt gespielt hast, sah unfertig aus, wenn du Quests ausgelassen hattest. Jetzt bekommt er den Haken und wird nicht mehr empfohlen. Das gilt für RestedXP und Polestar."),
            news("Starting a finished guide again",
                "A guide from RestedXP that you had left at its last step ended as soon as you started it again. Now it begins at its first step.",
                "Beendeten Guide neu starten",
                "Ein Guide von RestedXP, der zuletzt beim letzten Schritt stand, endete beim erneuten Starten sofort. Jetzt beginnt er wieder beim ersten Schritt."),
            news("Quest items your guide wants destroyed",
                "If a guide from RestedXP tells you to destroy a quest item, it is now listed under \"No longer needed\" instead of \"Unclear\". Items you still need for a quest stay protected.",
                "Questitems, die du laut Guide zerstören sollst",
                "Sollst du laut RestedXP-Guide ein Questitem zerstören, steht es jetzt unter „Nicht mehr nötig“ statt unter „Unklar“. Was du noch für eine Quest brauchst, bleibt geschützt."),
        },
    },
    {
        version = "0.37.7",
        fixed = {
            news("Arrow and step window agree",
                "In some steps, for example with the hearthstone, the arrow already showed the text of the next step. Now it always names the current step, like the step window.",
                "Pfeil und Schritt-Fenster sagen dasselbe",
                "In manchen Schritten, zum Beispiel beim Ruhestein, zeigte der Pfeil schon den Text des nächsten Schritts. Jetzt nennt er immer den aktuellen Schritt, genau wie das Schritt-Fenster."),
        },
    },
    {
        version = "0.37.6",
        changed = {
            news("Better ways in Stormwind",
                "Some ways ran straight under the city. Now they follow the streets, so the line on the map and the distance are right. For this, the walking maps were updated.",
                "Bessere Wege in Sturmwind",
                "Manche Wege liefen quer unter der Stadt hindurch. Jetzt folgen sie den Straßen, damit stimmen auch die Linie auf der Karte und die Entfernung. Dafür wurden die Laufkarten aktualisiert."),
        },
        fixed = {
            news("Arrow in steps with several places",
                "The arrow could jump back to a place you had already reached and stay there with \"You are there\". Now it keeps leading you to the next place.",
                "Pfeil bei Schritten mit mehreren Orten",
                "Der Pfeil konnte zu einem Ort zurückspringen, an dem du schon warst, und dort mit „Du bist da“ stehen bleiben. Jetzt führt er dich weiter zum nächsten Ort."),
        },
    },
    {
        version = "0.37.5",
        fixed = {
            news("Names of enemies and items",
                "Some guides contain names that are only half translated. The step window and the arrow now show the same name as the game and the target button.",
                "Namen von Gegnern und Gegenständen",
                "Manche Guides enthalten nur halb übersetzte Namen, zum Beispiel „Jabbering Ghul“. Schritt-Fenster und Pfeil zeigen jetzt denselben Namen wie das Spiel und der Ziel-Button."),
        },
    },
    {
        version = "0.37.4",
        fixed = {
            news("Arrow after the hearthstone",
                "The arrow kept saying \"Hearthstone\" although you had already arrived. Now it leads you on to the place of the current step.",
                "Pfeil nach dem Ruhestein",
                "Der Pfeil zeigte weiter „Ruhestein“ an, obwohl du schon angekommen warst. Jetzt führt er dich weiter zum Ort des aktuellen Schritts."),
        },
    },
    {
        version = "0.37.3",
        fixed = {
            news("Arrow in flight steps",
                "If a step tells you to fly somewhere, the arrow now leads to the closest flight master with a flight there. Before, it sent you to the one named in the guide, even if you had to fly there first.",
                "Pfeil bei Flugschritten",
                "Sollst du in einem Schritt irgendwohin fliegen, führt dich der Pfeil jetzt zum nächsten Flugmeister, der dich dorthin bringt. Bisher schickte er dich zu dem Flugmeister aus dem Guide, auch wenn du dafür erst dorthin fliegen musstest."),
            news("Shopping list at the auction house",
                "Polestar opened a window with things to buy at the auction house, for a guide you did not follow. That window no longer appears.",
                "Einkaufsliste im Auktionshaus",
                "Im Auktionshaus öffnete Polestar ein Fenster mit Einkäufen für einen Guide, dem du gar nicht folgst. Dieses Fenster erscheint nicht mehr."),
            news("No second guide in the background",
                "If you follow a guide of RestedXP, Polestar had its own guide running unseen. Now that one is closed for as long, and Polestar only provides data. Your place in it is kept.",
                "Kein zweiter Guide im Hintergrund",
                "Folgst du einem Guide von RestedXP, lief bei Polestar unbemerkt ein eigener Guide mit. Er ist jetzt so lange geschlossen, und Polestar liefert nur noch Daten. Deine Stelle darin bleibt erhalten."),
        },
    },
    {
        version = "0.37.2",
        new = {
            fresh("accept", "Notice if a quest is missing",
                "If the current step needs a quest you have not accepted yet, the step window now says so. Without the quest, enemies you kill do not count. A click leads you to whoever gives it.",
                "Hinweis auf fehlende Quests",
                "Braucht der aktuelle Schritt eine Quest, die du noch nicht angenommen hast, sagt dir das jetzt das Schritt-Fenster. Denn ohne die Quest zählen getötete Gegner nicht. Ein Klick führt dich dorthin, wo du sie bekommst."),
            fresh("people", "Experience from finished quests",
                "The ring around the level in the group window now shows in teal how much experience finished quests will give when they are turned in. Rested experience follows in blue. The exact numbers are in the tooltip. Your group needs this version as well.",
                "EP aus fertigen Quests",
                "Der Ring um die Stufe im Gruppenfenster zeigt jetzt in Türkis, wie viel Erfahrung fertige Quests beim Abgeben bringen. Dahinter folgt in Blau die Erholung. Die genauen Zahlen stehen im Tooltip. Deine Gruppe braucht dafür ebenfalls diese Version."),
        },
        changed = {
            news("Synchronising survives a reload",
                "If you synchronise your guide with the group, that goes on by itself after a /reload. You no longer have to start it again each time.",
                "Synchronisieren bleibt nach /reload an",
                "Synchronisierst du deinen Guide mit der Gruppe, läuft das nach einem /reload von selbst weiter. Du musst es nicht mehr jedes Mal neu starten."),
            news("Items to use are easier to see",
                "Items you have to use now have a bar of their own below the arrow. They are bigger and light up once you are at the right place. The buttons for targeting people and enemies stay where they were. You can move both bars separately.",
                "Gegenstände zum Benutzen fallen besser auf",
                "Gegenstände, die du benutzen musst, haben jetzt eine eigene Leiste unter dem Pfeil. Sie sind größer und leuchten, sobald du am richtigen Ort bist. Die Knöpfe zum Anvisieren von Personen und Gegnern bleiben, wo sie waren. Du kannst beide Leisten getrennt verschieben."),
        },
        fixed = {
            news("Arrow goes on at places you have reached",
                "At places on the way to a goal the arrow said “You are there” and only went on after you had walked a bit farther. Now it leads to the next place as soon as you arrive.",
                "Pfeil geht an erreichten Orten weiter",
                "An Zwischenstationen auf dem Weg zum Ziel zeigte der Pfeil „Du bist da“ und sprang erst weiter, wenn du noch ein Stück gelaufen warst. Jetzt führt er sofort zum nächsten Ort, sobald du ankommst."),
            news("Arrow no longer leads you back",
                "Some steps first lead to a place on the way, such as the entrance of a camp. If you came from another side, the arrow still sent you back there. Now it leads straight to the goal if the place would be a detour. If you are looking for certain enemies, it leads to where they are found according to QuestieDB.",
                "Pfeil schickt dich nicht mehr zurück",
                "Manche Schritte führen erst zu einer Zwischenstation, zum Beispiel zum Eingang eines Lagers. Kamst du aus einer anderen Richtung, schickte dich der Pfeil trotzdem dorthin zurück. Jetzt führt er direkt zum Ziel, wenn die Zwischenstation ein Umweg wäre. Suchst du bestimmte Gegner, führt er dorthin, wo sie laut QuestieDB zu finden sind."),
            news("Names in your language at the arrow",
                "If the game does not run in English, the arrow still showed the English names of enemies and items. Now it uses the same names as the step window.",
                "Deutsche Namen auch am Pfeil",
                "Im Schritt-Fenster standen Gegner und Gegenstände schon auf Deutsch, am Pfeil noch auf Englisch. Jetzt zeigt auch der Pfeil die deutschen Namen."),
            news("Quests of another guide accepted",
                "With RestedXP and Polestar installed, the addon in the background accepted quests that are not in your guide. Now only the addon whose guide you follow accepts quests.",
                "Quests aus einem fremden Guide angenommen",
                "Waren RestedXP und Polestar installiert, nahm das Addon im Hintergrund Quests an, die in deinem Guide gar nicht vorkommen. Jetzt nimmt nur noch das Addon Quests an, dessen Guide du folgst."),
            news("Optional quests look optional",
                "Some steps also mention enemies for a quest you do not need. They were shown with “0/8” as if something was missing. Now the step says that the quest is optional and who gives it.",
                "Freiwillige Quests sind als solche erkennbar",
                "Manche Schritte nennen nebenbei Gegner für eine Quest, die du gar nicht brauchst. Bisher stand dort zum Beispiel „0/8“, als würde noch etwas fehlen. Jetzt steht dort, dass die Quest optional ist und bei wem du sie bekommst."),
            news("Second button for quest items",
                "With Polestar installed, its button for quest items appeared besides the one of GuideFusion. Now only the one of GuideFusion is shown.",
                "Doppelter Knopf für Questitems",
                "War Polestar installiert, erschien dessen Knopf für Questitems zusätzlich zu dem von GuideFusion. Jetzt ist nur noch der von GuideFusion zu sehen."),
        },
    },
    {
        version = "0.37.1",
        new = {
            fresh("route", "Help with a wrong arrow",
                "If the arrow leads to the wrong place, type /gf arrow. The chat then shows where it leads and why. A picture of that helps to find the error.",
                "Hilfe bei falschem Pfeil",
                "Führt der Pfeil zum falschen Ort, gib /gf arrow ein. Der Chat zeigt dann, wohin er führt und warum. Ein Bild davon hilft, den Fehler zu finden."),
        },
        fixed = {
            news("Arrow to the current step",
                "In steps with several places the arrow stayed at the first one, and sometimes it already led to the next step. Now it leads to the place that is next in the current step. If the guide does not give one, GuideFusion uses the place from QuestieDB.",
                "Pfeil zum aktuellen Schritt",
                "Bei Schritten mit mehreren Orten blieb der Pfeil beim ersten stehen, und manchmal führte er schon zum nächsten Schritt. Jetzt führt er zum Ort, der im aktuellen Schritt als Nächstes dran ist. Nennt der Guide keinen, nimmt GuideFusion den aus QuestieDB."),
        },
    },
    {
        version = "0.37.0",
        new = {
            fresh("bag", "Reminder at merchants",
                "When your guide takes you past merchants, a notice reminds you to sell, repair, or buy ammunition, food and drink. It only names what you need right now. Click it to be led to the merchant. Needs QuestieDB.",
                "Erinnerung an Händler",
                "Kommst du mit deinem Guide an Händlern vorbei, erinnert dich ein Hinweis ans Verkaufen, Reparieren oder Kaufen von Munition, Essen und Trinken. Er nennt nur, was du gerade brauchst. Ein Klick darauf führt dich zum Händler. Benötigt QuestieDB."),
            fresh("people", "Progress of your group",
                "The group window shows how far each member is with their current quest goal, such as “6/8 Claws”. Your group members need version 0.37.0 as well.",
                "Fortschritt deiner Gruppe",
                "Das Gruppenfenster zeigt, wie weit jedes Mitglied mit seinem aktuellen Questziel ist, zum Beispiel „6/8 Klauen“. Dafür brauchen auch deine Mitspieler Version 0.37.0."),
            fresh("branch", "Overview of your addons",
                "Under “Other addons” the settings show which addons that work with GuideFusion are installed and loaded. You can switch on disabled ones right there.",
                "Übersicht deiner Addons",
                "In den Einstellungen siehst du unter „Andere Addons“, welche Addons, die GuideFusion unterstützt, installiert und geladen sind. Ausgeschaltete kannst du direkt dort einschalten."),
            fresh("rows", "What's new",
                "This page shows what has changed in each version. It replaces the button “Find a place”. You still reach that function with the pin button in the step window.",
                "Neuerungen",
                "Diese Seite zeigt, was sich mit jeder Version geändert hat. Sie ersetzt den Knopf „Ort finden“. Diese Funktion erreichst du weiterhin über den Knopf mit der Stecknadel im Schritt-Fenster."),
        },
        changed = {
            news("Current step",
                "Your tasks now come first, with your progress at the right. Explanations that only repeat the task are hidden. Move the mouse over the step to read the full text. In the compact view this also goes for advice, three dots show that there is more to read.",
                "Aktueller Schritt",
                "Deine Aufgaben stehen jetzt zuerst, rechts daneben dein Fortschritt. Erklärungen, die nur die Aufgabe wiederholen, sind ausgeblendet. Den vollen Text siehst du, wenn du mit der Maus über den Schritt fährst. In der Ansicht „Kompakt“ gilt das auch für Hinweise, drei Punkte zeigen, dass es mehr zu lesen gibt."),
            news("Clearer settings",
                "The settings are sorted anew and less crowded. Long pages are divided into tabs, and general options, notices and other addons have pages of their own. Everything you have set stays as it is.",
                "Übersichtlichere Einstellungen",
                "Die Einstellungen sind neu sortiert und weniger gedrängt. Lange Seiten sind in Tabs aufgeteilt, und Allgemeines, Hinweise und andere Addons haben eigene Seiten. Alles, was du eingestellt hast, bleibt erhalten."),
            news("Group window grows upwards",
                "When the window needs more room, it grows upwards and its lower edge stays in place. You can switch it to grow downwards in the settings of the group.",
                "Gruppenfenster wächst nach oben",
                "Braucht das Fenster mehr Platz, wächst es nach oben, und die untere Kante bleibt stehen. In den Einstellungen der Gruppe kannst du es wieder nach unten wachsen lassen."),
            news("Shorter texts in the group window",
                "The window now says in a few words what each member is doing, instead of a whole sentence.",
                "Kürzere Texte im Gruppenfenster",
                "Das Fenster sagt jetzt in wenigen Worten, woran jedes Mitglied gerade arbeitet, statt in einem ganzen Satz."),
            news("Recommended guides",
                "You now also get guides recommended whose last level you have reached, such as a guide for 55-56 at level 56. That goes as long as enough of its quests are open. Guides that take you to higher levels come first.",
                "Empfohlene Guides",
                "Dir werden jetzt auch Guides empfohlen, deren letzte Stufe du schon erreicht hast, zum Beispiel ein Guide für 55-56 mit Stufe 56. Das gilt, solange darin noch genug Quests offen sind. Guides, die dich auf höhere Stufen bringen, stehen weiter oben."),
            news("Quest items",
                "The list is shorter: materials for professions no longer show up, and items for repeatable quests only while you have the quest. Items that are useful without their quest are never offered for deletion.",
                "Questitems",
                "Die Liste ist kürzer: Material für Berufe erscheint nicht mehr, und Items für wiederholbare Quests nur, solange du die Quest hast. Items, die auch ohne ihre Quest nützlich sind, werden nie zum Löschen vorgeschlagen."),
            news("Louder sounds", "All sounds of GuideFusion are clearly louder now.",
                "Lautere Töne", "Alle Töne von GuideFusion sind jetzt deutlich lauter."),
            news("Two settings are gone",
                "The options for keeping the numbers and buttons of other addons are gone, because they did not work reliably. While GuideFusion shows its own numbers and buttons, those of the other addons are hidden.",
                "Zwei Einstellungen entfallen",
                "Die Optionen, mit denen Zahlen und Knöpfe anderer Addons sichtbar blieben, gibt es nicht mehr, weil sie nicht zuverlässig funktionierten. Solange GuideFusion eigene Zahlen und Knöpfe zeigt, sind die der anderen Addons ausgeblendet."),
        },
        fixed = {
            news("Pausing",
                "While a guide was paused, its route stayed on the world map and its goal on the flight map. Both are hidden now, and no flight is taken automatically during a pause.",
                "Pausieren",
                "Bei einem pausierten Guide blieben die Route auf der Weltkarte und das Ziel auf der Flugkarte sichtbar. Beides ist jetzt ausgeblendet, und während der Pause wird kein Flug automatisch genommen."),
            news("Left over quest items",
                "Many items of finished quests were listed under “Unclear”, because GuideFusion wrongly expected another quest to follow. They are now recognised as left over, and you can delete them.",
                "Übrige Questitems",
                "Viele Items aus abgeschlossenen Quests standen unter „Unklar“, weil GuideFusion fälschlich noch eine Folgequest erwartete. Sie werden jetzt als übrig erkannt, und du kannst sie löschen."),
            news("Overlapping texts", "Long texts in the group window no longer cover the line below.",
                "Überlappende Texte", "Lange Texte im Gruppenfenster verdecken nicht mehr die Zeile darunter."),
        },
    },
    {
        version = "0.36.0",
        new = {
            fresh("steps", "Window for side tasks",
                "What runs alongside the current step has a window of its own above the step window. A click on the heading folds it, and each view remembers that.",
                "Fenster für „Nebenbei“",
                "Was neben dem aktuellen Schritt läuft, hat ein eigenes Fenster über dem Schritt-Fenster. Ein Klick auf die Überschrift klappt es zu, und jede Ansicht merkt sich das."),
            fresh("sidebar", "Size of the text", "It can be set from 80 to 150 %, for the step window and the group window separately.",
                "Schriftgröße", "Sie lässt sich von 80 bis 150 % einstellen, getrennt für Schritt-Fenster und Gruppenfenster."),
            fresh("flight", "Take the flight by itself",
                "If you like, GuideFusion flies to the marked flight point as soon as the flight map opens. Hold Shift to prevent it. This is off at first.",
                "Flug automatisch nehmen",
                "Auf Wunsch fliegt GuideFusion zum markierten Flugpunkt, sobald sich die Flugkarte öffnet. Mit gedrückter Umschalttaste verhinderst du es. Zu Beginn ist das ausgeschaltet."),
            fresh("chart", "Details about group members",
                "The tooltip shows experience in numbers, how rested they are and their session with experience per hour. The others need this version for the session.",
                "Details zu Gruppenmitgliedern",
                "Der Tooltip zeigt Erfahrung in Zahlen, Erholung und die Sitzung mit Erfahrung pro Stunde. Für die Sitzung brauchen die anderen ebenfalls diese Version."),
        },
        changed = {
            news("Tabs show the zone", "Open guides show their zone in three letters, such as WPL, instead of the first level.",
                "Tabs zeigen das Gebiet", "Offene Guides zeigen ihr Gebiet als Kürzel mit drei Buchstaben statt der ersten Stufe."),
        },
        fixed = {
            news("Unwanted flights", "RestedXP, Polestar and DungeonJournal no longer take flights by themselves while GuideFusion runs.",
                "Ungewollte Flüge", "RestedXP, Polestar und DungeonJournal nehmen keine Flüge mehr von selbst, solange GuideFusion läuft."),
            news("Second flight time", "The step window showed another flight below the right one. Now there is only one time.",
                "Zweite Flugzeit", "Das Schritt-Fenster zeigte unter dem richtigen Flug noch einen anderen. Jetzt steht dort nur noch eine Zeit."),
            news("Message in the chat", "RestedXP no longer writes that there is no direct path to a goal on another continent.",
                "Meldung im Chat", "RestedXP schreibt nicht mehr, dass es keinen direkten Weg zu einem Ziel auf einem anderen Kontinent gibt."),
        },
    },
    {
        version = "0.35.3",
        new = {
            fresh("done", "Completed guides are marked", "They have a green tick in all lists. The tooltip says how many of their quests are done.",
                "Abgeschlossene Guides sind markiert", "Sie tragen in allen Listen einen grünen Haken. Der Tooltip sagt, wie viele ihrer Quests erledigt sind."),
            fresh("close", "Finished guides close",
                "Dynamic guides and those of DungeonJournal close after their last step, and a message says so. The guide in the next tab goes on.",
                "Fertige Guides schließen sich",
                "Dynamische Guides und die aus DungeonJournal schließen sich nach dem letzten Schritt, und eine Meldung sagt es dir. Der Guide im nächsten Tab läuft weiter."),
        },
        fixed = {
            news("Message in the chat", "RestedXP no longer writes “Error trying to include guide” while guides are read in the background.",
                "Meldung im Chat", "RestedXP schreibt nicht mehr „Error trying to include guide“, während Guides im Hintergrund gelesen werden."),
        },
    },
    {
        version = "0.35.2",
        fixed = {
            news("“Reload” in the setup", "The button works. Before, the game blocked it with an error message.",
                "„Neu laden“ in der Einrichtung", "Der Knopf funktioniert. Vorher blockierte ihn das Spiel mit einer Fehlermeldung."),
            news("Addons just switched on", "The setup says “After reload” for them, no longer “Does not load”.",
                "Gerade eingeschaltete Addons", "Die Einrichtung zeigt bei ihnen „Nach dem Neuladen“ statt „Lädt nicht“."),
        },
    },
    {
        version = "0.35.1",
        changed = {
            news("The setup opens once for everyone",
                "That includes those who have used GuideFusion before. It shows your present choices and changes only what you click.",
                "Die Einrichtung öffnet sich einmal für alle",
                "Das gilt auch, wenn du GuideFusion schon vorher genutzt hast. Sie zeigt deine jetzige Auswahl und ändert nur, was du anklickst."),
        },
    },
    {
        version = "0.35.0",
        new = {
            fresh("gear", "Setup",
                "Five short pages lead through addons, step window, group window, route and arrow, each with an example. Open it again in the settings or with /gf install.",
                "Einrichtung",
                "Fünf kurze Seiten führen durch Addons, Schritt-Fenster, Gruppenfenster, Route und Pfeil, jeweils mit Beispiel. Du öffnest sie wieder in den Einstellungen oder mit /gf install."),
            fresh("grave", "Way to your corpse",
                "When you are dead, the arrow turns red, and arrow, minimap and world map lead you back, also while the guide is paused. As a spirit you get a way of your own across water.",
                "Weg zu deiner Leiche",
                "Bist du tot, wird der Pfeil rot, und Pfeil, Minimap und Weltkarte führen dich zurück, auch bei pausiertem Guide. Als Geist bekommst du einen eigenen Weg über Wasser."),
            fresh("traveller", "Accompany somebody",
                "Arrow, maps and step window follow a member of your group while your own guide waits. If their goal is much closer, GuideFusion proposes it. It works for members without GuideFusion too: then the arrow leads to them.",
                "Jemanden begleiten",
                "Pfeil, Karten und Schritt-Fenster folgen einem Gruppenmitglied, während dein eigener Guide wartet. Ist dessen Ziel viel näher, schlägt GuideFusion es vor. Das geht auch bei Mitgliedern ohne GuideFusion: Dann führt der Pfeil zu ihnen."),
            fresh("people", "Three views of the group window", "Full, Compact and Ultra compact, like the step window. The menu button or a right-click changes them.",
                "Drei Ansichten des Gruppenfensters", "Voll, Kompakt und Ultrakompakt, wie beim Schritt-Fenster. Du wechselst über den Menü-Knopf oder per Rechtsklick."),
            fresh("ring", "Experience of your group", "The ring around the level fills with the experience of each member below level 60, dimmer where they are rested.",
                "Erfahrung deiner Gruppe", "Der Ring um die Stufe füllt sich mit der Erfahrung jedes Mitglieds unter Stufe 60, blasser im erholten Bereich."),
        },
        changed = {
            news("New look of the group window", "Each member has a card, and nothing is said twice.",
                "Neues Aussehen des Gruppenfensters", "Jedes Mitglied hat eine Karte, und nichts steht doppelt da."),
            news("Group window while paused", "It hides together with the guide. A setting keeps it.",
                "Gruppenfenster beim Pausieren", "Es verschwindet zusammen mit dem Guide. Mit einer Einstellung bleibt es stehen."),
        },
        fixed = {
            news("Ways into caves", "Where the map knows a cave only in part, the way ends as close to the goal as it can. Before, there was none at all.",
                "Wege in Höhlen", "Kennt die Karte eine Höhle nur teilweise, endet der Weg so nah am Ziel wie möglich. Vorher gab es gar keinen."),
            news("Light of small buttons", "Buttons that are only a sign light up with round corners, like all others.",
                "Leuchten kleiner Knöpfe", "Knöpfe, die nur aus einem Symbol bestehen, leuchten wie alle anderen mit runden Ecken auf."),
        },
    },
    {
        version = "0.34.1",
        new = {
            fresh("keys", "Button in the game menu", "The menu that Esc opens has a button for GuideFusion. The one of Polestar is hidden there.",
                "Knopf im Spielmenü", "Das Menü, das sich mit Esc öffnet, hat einen Knopf für GuideFusion. Der von Polestar ist dort ausgeblendet."),
        },
        changed = {
            news("Mark on the flight map", "It is a filled badge with a bright rim and stands out clearly.",
                "Markierung auf der Flugkarte", "Sie ist ein gefülltes Abzeichen mit hellem Rand und hebt sich deutlich ab."),
            news("No longer an alpha", "GuideFusion can be found and installed like any other addon.",
                "Keine Alpha mehr", "GuideFusion lässt sich wie jedes andere Addon finden und installieren."),
        },
    },
    {
        version = "0.34.0",
        new = {
            fresh("ship", "Next flight, ship or tram", "The step window says what comes next on the way and where the flight starts.",
                "Nächster Flug, Schiff oder Tiefenbahn", "Das Schritt-Fenster sagt, was auf dem Weg als Nächstes kommt und wo der Flug beginnt."),
            fresh("flight", "Goal on the flight map", "The flight point the way goes on to is marked.",
                "Ziel auf der Flugkarte", "Der Flugpunkt, zu dem dein Weg weiterführt, ist markiert."),
            fresh("people", "More guides for groups",
                "Routes of DungeonJournal and guides of Polestar can be synchronised too and show who is at which step. Everyone needs this version for it.",
                "Mehr Guides für Gruppen",
                "Auch Routen aus DungeonJournal und Guides von Polestar lassen sich synchronisieren und zeigen, wer bei welchem Schritt ist. Alle brauchen dafür diese Version."),
            fresh("alert", "Differences in the group", "The group window says if a synchronised guide differs between you, and by which quests.",
                "Unterschiede in der Gruppe", "Das Gruppenfenster sagt, wenn ein synchronisierter Guide bei euch voneinander abweicht und in welchen Quests."),
        },
        changed = {
            news("Polestar is quieter", "It no longer writes your quest progress into the group chat, and its button for full bags is hidden. Answers to commands and warnings stay.",
                "Polestar ist ruhiger", "Es schreibt deinen Questfortschritt nicht mehr in den Gruppenchat, und sein Knopf für volle Taschen ist ausgeblendet. Antworten auf Befehle und Warnungen bleiben."),
        },
        fixed = {
            news("Routes of DungeonJournal", "They lead to every area a quest needs, not only to the first one, and leave out what is done.",
                "Routen aus DungeonJournal", "Sie führen in jedes Gebiet, das eine Quest braucht, nicht nur in das erste, und lassen Erledigtes aus."),
        },
    },
    {
        version = "0.33.1",
        changed = {
            news("Polestar writes less in the chat", "Messages about finished guides and levels, rewards and skipped steps are gone. Warnings and answers stay.",
                "Polestar schreibt weniger im Chat", "Meldungen über fertige Guides und Stufen, Belohnungen und Übersprungenes entfallen. Warnungen und Antworten bleiben."),
            news("RestedXP is quiet too", "No lines about its macro, no sound for units it found, no messages to the group. The warning about drowning stays.",
                "Auch RestedXP ist ruhig", "Keine Zeilen über sein Makro, kein Ton bei gefundenen Gegnern, keine Nachrichten an die Gruppe. Die Warnung vor dem Ertrinken bleibt."),
        },
    },
    {
        version = "0.33.0",
        new = {
            fresh("route", "Optimize guides of Polestar", "It works as with those of RestedXP, from the current step on and also without RestedXP.",
                "Guides von Polestar optimieren", "Das geht wie bei denen von RestedXP, ab dem aktuellen Schritt und auch ohne RestedXP."),
            fresh("accept", "Optional quests",
                "Quests that Polestar only suggests and group quests are under “Left out” at first. A click brings them back, a switch adds all group quests.",
                "Freiwillige Quests",
                "Quests, die Polestar nur vorschlägt, und Gruppenquests stehen zunächst unter „Weggelassen“. Ein Klick holt sie zurück, ein Schalter fügt alle Gruppenquests hinzu."),
            fresh("hearth", "Hearthstone and class trainer", "They are steps of their own in optimized guides, and the buttons offer the hearthstone when it is needed.",
                "Ruhestein und Klassenlehrer", "Sie sind eigene Schritte in optimierten Guides, und die Knöpfe bieten den Ruhestein an, wenn er gebraucht wird."),
        },
        changed = {
            news("Less of Polestar on the screen", "Its flight timer, step buttons, banners and sounds are off while GuideFusion runs.",
                "Weniger von Polestar im Bild", "Seine Flugzeit, Schritt-Knöpfe, Banner und Töne sind aus, solange GuideFusion läuft."),
        },
        fixed = {
            news("Beside the way", "Arrow and line pointed straight across to it. Now they lead on along it, and a new way is planned earlier.",
                "Neben dem Weg", "Pfeil und Linie zeigten quer zu ihm zurück. Jetzt führen sie an ihm entlang weiter, und ein neuer Weg wird früher geplant."),
            news("Waiting steps", "Steps of Polestar in dynamic guides could wait for a quest you never got.",
                "Wartende Schritte", "Schritte von Polestar in dynamischen Guides konnten auf eine Quest warten, die du nie bekommen hast."),
            news("Items to collect", "They could be mistaken for quests.",
                "Items zum Sammeln", "Sie konnten mit Quests verwechselt werden."),
            news("Guide started again", "It always leads now, even if another addon had taken over in between.",
                "Erneut gestarteter Guide", "Er führt jetzt immer, auch wenn zwischendurch ein anderes Addon übernommen hatte."),
        },
    },
    {
        version = "0.32.0",
        new = {
            fresh("book", "Guides of Polestar", "They stand in the lists with those of RestedXP and are followed in the same window, with route, arrow and buttons.",
                "Guides von Polestar", "Sie stehen mit denen von RestedXP in den Listen und laufen im selben Fenster, mit Route, Pfeil und Knöpfen."),
            fresh("gem", "Dynamic guides from both addons", "They build on RestedXP and Polestar, each also without the other. Groups can share them if all have the same version of Polestar.",
                "Dynamische Guides aus beiden Addons", "Sie bauen auf RestedXP und Polestar auf, jeweils auch ohne das andere. Gruppen können sie teilen, wenn alle dieselbe Version von Polestar haben."),
            fresh("dungeon", "Dungeon quests of DungeonJournal", "They stand in the lists of guides without opening that addon.",
                "Dungeon-Quests aus DungeonJournal", "Sie stehen in den Guide-Listen, ohne dass du das Addon öffnen musst."),
            fresh("star", "Favorites", "A star at the top right marks the shown guide. “Favorites” lists all marked ones.",
                "Favoriten", "Ein Stern oben rechts merkt den gezeigten Guide vor. „Favoriten“ listet alle vorgemerkten."),
            fresh("plus", "Open in a new tab", "The plus beside “Start guide” keeps the running guide open.",
                "In neuem Tab öffnen", "Das Plus neben „Guide starten“ lässt den laufenden Guide offen."),
        },
        changed = {
            news("Lists sorted by addon", "Each addon can be folded, and recommendations are sorted that way too. In the menu of the step window each has a menu of its own.",
                "Listen nach Addon sortiert", "Jedes Addon lässt sich zuklappen, und auch Empfehlungen sind so sortiert. Im Menü des Schritt-Fensters hat jedes ein eigenes Untermenü."),
            news("Your routes", "They stand below “Favorites” and no longer among all guides.",
                "Deine Routen", "Sie stehen unter „Favoriten“ und nicht mehr zwischen allen Guides."),
            news("Only one guide window", "Windows and arrows of RestedXP and Polestar are always hidden, and the settings that kept them are gone. If both have a guide open, the one started last leads.",
                "Nur noch ein Guide-Fenster", "Fenster und Pfeile von RestedXP und Polestar sind immer ausgeblendet, die Einstellungen dazu entfallen. Haben beide einen Guide offen, führt der zuletzt gestartete."),
            news("Messages", "News and problems appear in one kind of box that can be moved, news in blue, problems in red.",
                "Meldungen", "Neuigkeiten und Probleme erscheinen in einem verschiebbaren Kasten, Neuigkeiten blau, Probleme rot."),
            news("Preview in the settings", "It shows a real way through Elwynn Forest, and a different one for “Fastest way” than for “Prefer roads”.",
                "Vorschau in den Einstellungen", "Sie zeigt einen echten Weg durch den Wald von Elwynn und für „Schnellster Weg“ einen anderen als für „Wege bevorzugen“."),
            news("Tidier main window", "Buttons keep their places, the filter for levels stands beside the title, corners are round, and the list is wider.",
                "Aufgeräumtes Hauptfenster", "Knöpfe behalten ihren Platz, der Stufenfilter steht neben dem Titel, Ecken sind rund, und die Liste ist breiter."),
            news("Tooltips on the world map", "They have the colours of the active guide and the size of all the others.",
                "Tooltips auf der Weltkarte", "Sie haben die Farben des aktiven Guides und die Größe aller anderen."),
            news("Needs less computing time", "Above all while walking. Polestar's maps are only loaded when they are needed.",
                "Weniger Rechenzeit", "Vor allem beim Laufen. Die Karten von Polestar werden nur geladen, wenn sie gebraucht werden."),
        },
        fixed = {
            news("Long texts in the settings", "They go on in the next line instead of running out of the window.",
                "Lange Texte in den Einstellungen", "Sie gehen in der nächsten Zeile weiter, statt aus dem Fenster zu laufen."),
            news("Covered messages", "They lie above all windows. Before, the main window was drawn through them.",
                "Verdeckte Meldungen", "Sie liegen über allen Fenstern. Vorher schien das Hauptfenster durch."),
        },
    },
    {
        version = "0.31.3",
        changed = {
            news("Button at the minimap", "It is round and has the game's border, like the others there.",
                "Knopf an der Minimap", "Er ist rund und hat den Rahmen des Spiels, wie die anderen dort."),
            news("Less of RestedXP on the screen", "Its group window and its cleanup button at the world map are hidden along with its window.",
                "Weniger von RestedXP im Bild", "Sein Gruppenfenster und sein Aufräum-Knopf an der Weltkarte sind zusammen mit seinem Fenster ausgeblendet."),
        },
    },
    {
        version = "0.31.2",
        changed = {
            news("“Minimize” is now “Pause”", "It also hides the route on the minimap.",
                "„Minimieren“ heißt jetzt „Pausieren“", "Es blendet auch die Route auf der Minimap aus."),
        },
    },
    {
        version = "0.31.1",
        new = {
            fresh("pause", "Minimize the step window", "That hides the arrow as well. In dungeons it does so by itself, which can be switched off.",
                "Schritt-Fenster minimieren", "Dabei verschwindet auch der Pfeil. In Dungeons geschieht es von selbst, was sich abschalten lässt."),
            fresh("rows", "Tabs in the smallest view", "With more than one guide open they stand on top of the window, with the menu button at the right.",
                "Tabs in der kleinsten Ansicht", "Bei mehreren offenen Guides stehen sie oben am Fenster, mit dem Menü-Knopf rechts."),
            fresh("emblem-round", "Version", "It is shown in the settings and in the tooltip of the minimap button.",
                "Version", "Sie steht in den Einstellungen und im Tooltip des Knopfs an der Minimap."),
        },
        changed = {
            news("Questions to the group", "Players who did not answer are asked again after a while.",
                "Anfragen an die Gruppe", "Wer nicht geantwortet hat, wird nach einer Weile noch einmal gefragt."),
        },
        fixed = {
            news("Group members were not recognised", "Everyone was shown as “without GuideFusion”, because characters have surnames in WoW Forever.",
                "Gruppenmitglieder wurden nicht erkannt", "Alle galten als „ohne GuideFusion“, weil Charaktere in WoW Forever Nachnamen haben."),
        },
    },
    {
        version = "0.31.0",
        new = {
            fresh("globe", "First public version", "Animated route map, step window, arrow, and the route on minimap and world map.",
                "Erste öffentliche Version", "Animierte Routenkarte, Schritt-Fenster, Pfeil und die Route auf Minimap und Weltkarte."),
            fresh("gem", "Dynamic guides", "Made for your character from QuestieDB, also without RestedXP. With it, guides can be optimized as well.",
                "Dynamische Guides", "Passend zu deinem Charakter aus QuestieDB erstellt, auch ohne RestedXP. Mit RestedXP lassen sich zusätzlich Guides optimieren."),
            fresh("book", "Several guides at once", "Open guides have tabs. Quest routes of DungeonJournal become guides.",
                "Mehrere Guides gleichzeitig", "Offene Guides haben Tabs. Quest-Routen aus DungeonJournal werden zu Guides."),
            fresh("people", "Group", "A window shows what the others are doing, and guides can be synchronised.",
                "Gruppe", "Ein Fenster zeigt, was die anderen gerade tun, und Guides lassen sich synchronisieren."),
        },
        note = {
            news("No guides included", "GuideFusion brings no guides of its own. They come from the addons you have installed.",
                "Keine Guides enthalten", "GuideFusion bringt keine eigenen Guides mit. Sie kommen aus den Addons, die du installiert hast."),
        },
    },
}
