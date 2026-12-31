local _, ns = ...

-- Three letters that tell the tabs of the open guides apart, made from the names of their zones: WPL for "Westliche
-- Pestländer", UNG for "Un'Goro-Krater".
---@class GFTabLabels
local TabLabels = {}
ns.TabLabels = TabLabels

local LENGTH = 3
-- A letter with everything that belongs to it in UTF-8.
local LETTER = "[%z\1-\127\194-\244][\128-\191]*"
-- Words that say nothing about the place.
local FILLERS = {
    the = true, of = true, der = true, die = true, das = true, des = true, von = true, ["in"] = true, im = true,
    guide = true, guides = true, adv = true, launch = true,
}

---@param text string
---@return string
local function upper(text)
    -- The small letters with accents, such as "ö", stand 32 places behind the large ones.
    return (text:gsub("[a-z]+", string.upper):gsub("\195([\160-\182\184-\190])", function(byte) return "\195" .. string.char(byte:byte() - 32) end))
end

---@param word string
---@return string[]
local function lettersOf(word)
    local letters = {}
    for letter in word:gmatch(LETTER) do
        if #letter > 1 or letter:match("[A-Za-z]") then
            letters[#letters + 1] = letter
        end
    end
    return letters
end

--- The words that count of the first zone in a name.
---@param name string
---@return string[]
local function wordsOf(name)
    local place = name:gsub("%b()", ""):gsub("^[^:]*:%s*", ""):match("^%s*([^/,&+;]+)") or name
    local words = {}
    for word in place:gmatch("[^%s%-]+") do
        if not FILLERS[word:lower()] and not word:find("%d") and #lettersOf(word) > 0 then
            words[#words + 1] = word
        end
    end
    return words
end

---@param name string  without levels
---@return string
function TabLabels.Short(name)
    local words = wordsOf(name)
    local first, second = words[1], words[2]
    if not first then
        return upper(table.concat(lettersOf(name), "", 1, math.min(LENGTH, #lettersOf(name))))
    end
    local letters, others = lettersOf(first), second and lettersOf(second) or {}
    local picked
    if not second or first:find("'", 1, true) then
        picked = letters
    elseif words[3] then
        picked = { letters[1], others[1], lettersOf(words[3])[1] }
    elseif second:find("..l[a\195][\164n]") then
        picked = { letters[1], others[1], "l" } -- "Plaguelands", "Pestländer"
    elseif #letters <= LENGTH then
        picked = { letters[1], others[1], others[2] }
    else
        picked = { letters[1], letters[2], others[1] }
    end
    return upper(table.concat(picked, "", 1, math.min(LENGTH, #picked)))
end

--- The labels of guides that are open side by side. Where two would look the same, the later one gives way.
---@param names string[]  without levels
---@return string[]
function TabLabels.Of(names)
    ---@type string[], table<string, boolean>
    local labels, taken = {}, {}
    for i, name in ipairs(names) do
        local short = TabLabels.Short(name)
        local letters = lettersOf(short)
        local start = table.concat(letters, "", 1, math.min(LENGTH - 1, #letters))
        local sameName = 1
        for k = 1, i - 1 do
            sameName = sameName + (names[k] == name and 1 or 0)
        end
        if sameName > 1 then
            short = start .. sameName
        elseif taken[short] then
            for _, letter in ipairs(lettersOf(name)) do
                local other = start .. upper(letter)
                if not taken[other] then
                    short = other
                    break
                end
            end
        end
        labels[i], taken[short] = short, true
    end
    return labels
end
