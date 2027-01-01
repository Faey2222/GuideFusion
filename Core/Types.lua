---@meta
-- Shared data model. Every guide source (RestedXP today, others later) is
-- translated into these types; UI and logic never touch a source addon directly.

---@alias GFTravelMode "walk"|"fly"|"hearth"|"ship"|"death"
---@alias GFNodeKind "path"|"accept"|"complete"|"turnin"|"travel"|"dungeon"|"target"|"corpse"

---@class GFNode
---@field map number            uiMapID of the zone
---@field x number              0..1 inside the zone map
---@field y number              0..1 inside the zone map
---@field wx number|nil         world coordinate
---@field wy number|nil         world coordinate
---@field instance number|nil   continent (instance) of the world coordinate
---@field mode GFTravelMode     how this node is reached from the previous one
---@field kind GFNodeKind
---@field isReleased boolean|nil  corpse: the spirit is on its way already
---@field step number           step index inside its chapter
---@field chapter number        index into GFJourney.chapters
---@field uid number|nil        step id of the guide addon, in own routes GFStep.uid
---@field dungeon string|nil    localized name, only on kind "dungeon"
---@field text string|nil      everything the step says
---@field title string|nil     only the line that gave the node its kind
---@field isOnRoute boolean|nil  an aim that is most likely one of the nodes itself
---@field reach number|nil       an aim the character has reached within these yards
---@field path GFPath|nil       walking path from the previous node
---@field isPathless boolean|nil  a path was searched but none exists
---@field flight number|nil     where a flight goes: id of the flight point
---@field from string|nil       where a flight starts

---@class GFPathPoint
---@field wx number
---@field wy number
---@field instance number
---@field at number|nil         0..1, share of the path walked at this point

---@class GFPath
---@field points GFPathPoint[]  first is the previous node, last the node itself
---@field yards number

---@class GFGuideRef
---@field id string             unique inside its source
---@field sourceId string
---@field name string
---@field group string
---@field revision string       changes whenever the guide or its settings change
---@field handle any            private to the source
---@field isSide boolean|nil     no guide for levels: professions, collections and the like

---@class GFLevelGoal
---@field after number  so many of the quests are turned in by then
---@field level number

---@class GFChapter
---@field ref GFGuideRef
---@field name string
---@field nodes GFNode[]
---@field dungeons string[]         dungeons the route enters
---@field skippedDungeons string[]  dungeons the guide offers but the player deselected
---@field steps number|nil          for this character
---@field quests number|nil         that are turned in
---@field questIds number[]|nil     the same as numbers
---@field goals GFLevelGoal[]|nil   levels to reach by fighting

---@class GFJourney
---@field chapters GFChapter[]
---@field nodes GFNode[]
---@field timeline number[]     playback time at which node i is reached
---@field duration number
---@field stations GFStation[]

---@class GFStation
---@field kind "zone"|"dungeon"
---@field title string
---@field chapter number
---@field map number
---@field first number          first node index
---@field last number           last node index

---@class GFStepLine
---@field quest string|nil  name of the quest whose objective it is
---@field questId number|nil    the same quest
---@field text string
---@field sign string|nil       kind of the line, a GFNodeKind
---@field icon string|nil       Media name, for lines without a sign
---@field isHint boolean|nil    advice, nothing to do
---@field isInfo boolean|nil    an objective the step does not wait for
---@field foes string|nil       says no more than the tasks of its step do, apart from these enemies, "" without any
---@field isDone boolean
---@field Toggle fun(isDone: boolean)|nil  without: only information

---@class GFActiveStep
---@field index number|nil     nil for tips
---@field isMain boolean       the step the guide is at; others run alongside
---@field lines GFStepLine[]

--- One line of any step of the running guide.
---@class GFListedLine
---@field text string
---@field icon string|nil  Media name
---@field color GFColor    of the icon

--- What the step window shows of the running guide.
---@class GFGuideState
---@field name string
---@field step number
---@field total number
---@field steps GFActiveStep[]
---@field following string[]   what comes next, one text per step
---@field map number|nil       zone of the current step
---@field problem string|nil   why the guide does not go on by itself
---@field Repair fun()|nil
---@field isCompany boolean|nil  somebody else's step, see GFCompanion

--- A flight master.
---@class GFFlightPoint: GFPathPoint
---@field flight number   id
---@field name string
---@field isKnown boolean  the character can use it
---@field isMissing boolean  certainly not; with neither it may be known, only nobody has seen it

--- Something that runs for a known time, like a flight.
---@class GFTimer
---@field text string
---@field from number   GetTime()
---@field till number
---@field icon string|nil  Media name
---@field isFlight boolean|nil  a flight as the guide addon knows it

---@alias GFActionKind "use"|"friend"|"enemy"

--- A button the guide addon offers for the current step.
---@class GFActionButton
---@field kind GFActionKind
---@field id string        what the button means, to notice changes
---@field name string
---@field icon number|string|nil
---@field attributes table<string, string>  of the secure button
---@field AddTip fun(tooltip: table)|nil
---@field GetCooldown (fun(): number|nil, number|nil)|nil  start, duration
---@field AfterClick fun(mouseButton: string, isDown: boolean)|nil

---@class GFSource
---@field id string
---@field title string
---@field isForeign boolean|nil  shown in bronze, with the name of its addon
---@field Rest fun()|nil  closes its guides while another addon leads
---@field isFixed boolean|nil    its guides can be followed but not adapted
---@field isCatalog boolean|nil  only offers guides: a started one becomes a route of the player
---@field group string|nil        under which a catalog lists its guides
---@field GetOffers (fun(): GFGuideRef[])|nil  all guides of a catalog, a started one as the route made from it
---@field CountDone (fun(ref: GFGuideRef): number, number)|nil  quests done and all there are, for a catalog whose guides only hold what is left
---@field Adopt (fun(ref: GFGuideRef): GFGuideRef|nil, string|nil)|nil  makes that route, only for a catalog
---@field IsAvailable fun(): boolean
---@field GetGuides fun(): GFGuideRef[]
---@field GetActive fun(): GFGuideRef|nil, number|nil
---@field ReadChapter fun(ref: GFGuideRef): GFChapter|nil, string|nil
---@field GetNext fun(ref: GFGuideRef): GFGuideRef|nil
---@field Activate fun(ref: GFGuideRef): boolean, string|nil
---@field OnGuideChanged fun(callback: fun())
---@field OnStepChanged fun(callback: fun())
---@field GetState fun(ahead: number): GFGuideState|nil
---@field GoToStep fun(direction: 1|-1)
---@field SetStep fun(index: number)
---@field GetStepList fun(): number[]          steps worth showing, do not change it
---@field GetStepLines fun(index: number): GFListedLine[], boolean  and whether it is active
---@field GetStepText fun(index: number): string, boolean  text and whether it is active
---@field GetFlights fun(): GFFlightPoint[]
---@field FlightSeconds fun(from: number, to: number): number|nil
---@field GetTimers fun(): GFTimer[]            the first to end first
---@field GetButtons fun(): GFActionButton[]
---@field SetVisible fun(isWindowVisible: boolean, isArrowVisible: boolean, areButtonsVisible: boolean, areWorldPinsVisible: boolean, areMinimapPinsVisible: boolean)  the addon's own windows
---@field GetDetour (fun(): GFFlightPoint|nil, fun()|nil)|nil  on foot to a flight the character lacks
---@field GetAim (fun(): GFNode|nil)|nil  where to go for the current step, if the source knows better than its route
---@field IsSameAim (fun(a: GFNode|nil, b: GFNode|nil): boolean)|nil
---@field PassPlace (fun(): boolean)|nil  the aim is reached: goes on to the next place of the step, if there is one
---@field ExplainAim (fun(): string[])|nil  the places of the current step, for reports of errors
