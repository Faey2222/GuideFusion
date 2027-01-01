local _, ns = ...

local L, Theme, Sources, Geo = ns.L, ns.Theme, ns.Sources, ns.Geo

-- Right column of the library: what the picked guide is about. Its map with the whole way
-- fades into the ground, below stand levels, progress and facts.
---@class GFGuideDetail
---@field frame Frame|table
---@field drawn GFJourney|nil  the journey on the map
---@field ref GFGuideRef|nil
local Detail = {}
Detail.__index = Detail
ns.GuideDetail = Detail

local PADDING, CHIP_GAP, CHIP_ROOM = 24, 6, 28
local LABEL_WIDTH, ROW_GAP, LINE = 92, 10, 1.25
local FADE_SHARE, TITLE_ROOM = 0.62, 12
local MAX_ZONES = 7
local FACTS = { "series", "steps", "quests", "zones", "dungeons", "next" }

---@param parent Frame|table
---@param width number
---@param height number
---@return GFGuideDetail
function Detail.New(parent, width, height)
    local self = setmetatable({ width = width, chips = {}, facts = {} }, Detail)
    local frame = CreateFrame("Frame", nil, parent)
    self.frame = frame
    frame:SetSize(width, height)
    self.map = ns.MapCanvas.NewPreview(frame, width)
    self.map.frame:SetPoint("TOPLEFT")
    local cover = CreateFrame("Frame", nil, frame)
    self.cover = cover
    cover:SetAllPoints(self.map.frame)
    cover:SetFrameLevel(frame:GetFrameLevel() + 25)
    local r, g, b = unpack(Theme.colors.background)
    local fade = Theme.Texture(cover, "BACKGROUND", Theme.Media("rise"), { r, g, b, 1 })
    fade:SetPoint("BOTTOMLEFT")
    fade:SetPoint("BOTTOMRIGHT")
    fade:SetHeight(self.map.height * FADE_SHARE)
    self.title = Theme.Text(cover, "display", Theme.colors.bright)
    self.title:SetPoint("BOTTOMLEFT", PADDING, TITLE_ROOM)
    self.title:SetWidth(width - PADDING * 2)
    self.title:SetWordWrap(true)
    self.title:SetMaxLines(2)
    self.title:SetSpacing(2)
    self.title:SetShadowColor(0, 0, 0, 1)
    self.title:SetShadowOffset(1, -1)

    for i = 1, 5 do
        local chip = Theme.Chip(frame)
        self.chips[i] = chip
        chip:EnableMouse(true)
        chip:SetScript("OnEnter", function()
            if chip.tip then
                ns.Tip:SetOwner(chip, "ANCHOR_TOP")
                ns.Tip:SetText(chip.tip)
                ns.Tip:Show()
            end
        end)
        chip:SetScript("OnLeave", function() ns.Tip:Hide() end)
    end
    self.step = Theme.Text(frame, "small", Theme.colors.text)
    self.share = Theme.Text(frame, "small", Theme.colors.text)
    self.bar = Theme.Bar(frame, width - PADDING * 2, 3)
    for _, key in ipairs(FACTS) do
        local label = Theme.Text(frame, "body", Theme.colors.muted)
        label:SetText(key == "dungeons" and L.DUNGEONS or L["FACT_" .. key])
        local value = Theme.Text(frame, "body", Theme.colors.text)
        value:SetWidth(width - PADDING * 2 - LABEL_WIDTH)
        value:SetWordWrap(true)
        value:SetSpacing(3)
        self.facts[key] = { label = label, value = value }
    end
    self.empty = Theme.Text(frame, "body", Theme.colors.muted)
    self.empty:SetPoint("CENTER", 0, 40)
    self.empty:SetWidth(width - PADDING * 4)
    self.empty:SetWordWrap(true)
    self.empty:SetSpacing(4)
    self.empty:SetJustifyH("CENTER")
    self.empty:SetText(L.PICK_GUIDE)
    frame:Hide()
    return self
end

--- The names of all zones on the way, in order and without repetition.
---@param journey GFJourney
---@return string
local function zonesOf(journey)
    ---@type string[], table<number, boolean>
    local names, seen = {}, {}
    for _, station in ipairs(journey.stations) do
        if station.kind == "zone" and not seen[station.map] then
            seen[station.map] = true
            if #names < MAX_ZONES then
                names[#names + 1] = Geo.MapName(station.map)
            elseif #names == MAX_ZONES then
                names[#names + 1] = "..."
            end
        end
    end
    return table.concat(names, Theme.InColor("  ›  ", Theme.colors.muted))
end

---@param ref GFGuideRef
---@param journey GFJourney|nil
---@return table<string, string>
local function factsOf(ref, journey)
    local source = Sources.Get(ref.sourceId)
    local following = source and source.GetNext(ref)
    ---@type table<string, string>
    local facts = {
        series = Theme.SeriesName(ref.group), next = following and Theme.GuideTitle(following.name) or nil,
    }
    if journey then
        local steps, quests, finished = 0, 0, 0
        ---@type string[], table<string, boolean>
        local dungeons, seen = {}, {}
        for _, chapter in ipairs(journey.chapters) do
            steps, quests = steps + (chapter.steps or 0), quests + (chapter.quests or 0)
            finished = finished + ns.Progress.Count(chapter.questIds or {})
            for _, name in ipairs(chapter.dungeons) do
                if not seen[name] then
                    seen[name] = true
                    dungeons[#dungeons + 1] = name
                end
            end
        end
        facts.steps = steps > 0 and tostring(steps) or nil
        local isCompleted = ns.Progress.IsCompleted(ref) and finished < quests
        facts.quests = quests > 0 and (finished > 0 and (isCompleted and L.QUESTS_LEFT_OUT or L.QUESTS_DONE):format(finished, quests)
            or tostring(quests)) or nil
        facts.zones = zonesOf(journey)
        facts.dungeons = #dungeons > 0 and table.concat(dungeons, ", ") or nil
    end
    return facts
end

--- Levels, what it brings, whether the guide is running and whether it visits dungeons.
---@param ref GFGuideRef
---@param journey GFJourney|nil
---@param isActive boolean
---@param hasDungeons boolean
---@param top number
---@return number top  below them
function Detail:PlaceChips(ref, journey, isActive, hasDungeons, top)
    local _, range, fit = Theme.GuideName(ref.name, ref)
    local chapter = journey and journey.chapters[1]
    ---@type number|nil, number
    local levels, from = nil, 0
    local isCompleted = ns.Progress.IsCompleted(ref)
    if chapter and not isCompleted then
        levels, from = ns.Progress.Estimate(ref, chapter.questIds or {}, chapter.goals or {})
    end
    local gain = levels and Theme.LevelGain(levels)
    local left = PADDING
    ---@type { text: string|nil, color: GFColor, tip: string|nil }[]
    local texts = {
        { text = range and L.LEVEL_RANGE:format(range), color = fit or Theme.colors.text },
        { text = gain, color = Theme.colors.text, tip = gain and L.GAIN_HINT:format(gain, math.floor(from)) },
        { text = isActive and L.CURRENT_GUIDE or nil, color = Theme.colors.accent },
        { text = isCompleted and L.COMPLETED or nil, color = Theme.colors.done },
        { text = hasDungeons and L.WITH_DUNGEONS or nil, color = Theme.kinds.dungeon },
    }
    for i, chip in ipairs(self.chips) do
        local width = chip:SetChip(texts[i].text, texts[i].color)
        chip.tip = texts[i].tip
        if width > 0 and left > PADDING and left + width > self.width - PADDING then
            left, top = PADDING, top + CHIP_ROOM
        end
        chip:SetPoint("TOPLEFT", left, -top)
        left = left + (width > 0 and width + CHIP_GAP or 0)
    end
    return top + CHIP_ROOM + 6
end

--- Shows a guide. The map is only drawn anew for another journey.
---@param ref GFGuideRef|nil
---@param journey GFJourney|nil  nil if it has no way
---@param about string|nil  text while there is no guide
function Detail:Show(ref, journey, about)
    self.frame:Show()
    self.empty:SetShown(ref == nil)
    self.empty:SetText(about or L.PICK_GUIDE)
    self.cover:SetShown(ref ~= nil)
    self.map.frame:SetShown(journey ~= nil)
    if journey and journey ~= self.drawn then
        -- Straight from one map to the next: any fade in between would look like a flicker.
        self.map:Preview(journey)
    end
    self.drawn, self.ref = journey, ref

    local active, step = Sources.GetActive()
    local isActive = ref ~= nil and active ~= nil and active.id == ref.id
    local source = isActive and Sources.Get(active.sourceId)
    local state = source and source.GetState(0)
    self.title:SetText(ref and (Theme.GuideName(ref.name, ref)) or "")
    local top = self.map.height + 6
    if ref then
        local info = ns.DungeonIndex.Get(ref)
        top = self:PlaceChips(ref, journey, isActive, info ~= nil and #info.visited > 0, top)
    else
        for _, chip in ipairs(self.chips) do
            chip:Hide()
        end
    end

    ---@type number|nil
    local share = state and step and math.min(1, state.step / math.max(1, state.total)) or nil
    for _, part in ipairs({ self.step, self.share, self.bar }) do
        part:SetShown(share ~= nil)
    end
    if state and share then
        self.step:SetPoint("TOPLEFT", PADDING, -top)
        self.step:SetText(L.STEP_OF:format(state.step, state.total))
        self.share:SetPoint("TOPRIGHT", -PADDING, -top)
        self.share:SetText(("%d %%"):format(share * 100))
        self.bar:SetPoint("TOPLEFT", PADDING, -top - 18)
        self.bar:SetShare(share)
        top = top + 36
    end

    local facts = ref and factsOf(ref, journey) or {}
    for _, key in ipairs(FACTS) do
        local fact, text = self.facts[key], facts[key]
        fact.label:SetShown(text ~= nil)
        fact.value:SetShown(text ~= nil)
        if text then
            fact.value:SetText(text)
            fact.label:SetPoint("TOPLEFT", PADDING, -top)
            fact.value:SetPoint("TOPLEFT", PADDING + LABEL_WIDTH, -top)
            top = top + math.ceil(math.max(fact.value:GetStringHeight(), 13 * LINE)) + ROW_GAP
        end
    end
end

--- The next guide is being read. Until it is there, the last one stays as it is.
---@param ref GFGuideRef|nil
function Detail:Wait(ref)
    if self.drawn then
        self.frame:Show()
    else
        self:Show(ref, nil)
    end
end

--- Walking paths were found, so the way looks different now.
function Detail:Invalidate()
    self.drawn = nil
end

function Detail:Hide()
    self.frame:Hide()
end
