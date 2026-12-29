local _, ns = ...

-- Copies and stores tables that refer to each other. Guide steps do: every element
-- points back to its step. Frames, user data and runtime state are left out.
---@class GFGraph
local Graph = {}
ns.Graph = Graph

---@class GFGraphOptions
---@field skip table<string, boolean>|nil               keys that are never followed
---@field nameOf (fun(value: function): string|nil)|nil names functions that may be stored
---@field byName (fun(name: string): function|nil)|nil  finds them again

---@param value table
---@return boolean
local function isFrame(value)
    return type(rawget(value, 0)) == "userdata"
end

---@param value any
---@param options GFGraphOptions|nil
---@return any
function Graph.Copy(value, options)
    local skip = options and options.skip or {}
    local copies = {}

    local function copy(original)
        local kind = type(original)
        if kind == "table" then
            if copies[original] then
                return copies[original]
            end
            if isFrame(original) then
                return nil
            end
            local result = {}
            copies[original] = result
            for key, item in pairs(original) do
                if not skip[key] then
                    result[key] = copy(item)
                end
            end
            return result
        end
        if kind == "userdata" or kind == "thread" then
            return nil
        end
        return original
    end
    return copy(value)
end

-- Format: one letter per value, then its data.
--   s<length>:<bytes>  n<number>;  t  f  F<length>:<name>  r<table number>;  { key value ... }

---@param value any
---@param options GFGraphOptions|nil
---@return string
function Graph.Write(value, options)
    local skip = options and options.skip or {}
    local nameOf = options and options.nameOf
    local parts, count = {}, 0
    local numbers, tables = {}, 0

    local function put(text)
        count = count + 1
        parts[count] = text
    end
    ---@return boolean  false if the value cannot be stored
    local function canWrite(item)
        local kind = type(item)
        if kind == "function" then
            return nameOf ~= nil and nameOf(item) ~= nil
        end
        return kind == "string" or kind == "boolean" or (kind == "number" and item == item)
            or (kind == "table" and not isFrame(item))
    end
    local function write(item)
        local kind = type(item)
        if kind == "string" then
            put("s" .. #item .. ":")
            put(item)
        elseif kind == "number" then
            put(("n%.14g;"):format(item))
        elseif kind == "boolean" then
            put(item and "t" or "f")
        elseif kind == "function" then
            local name = nameOf(item)
            put("F" .. #name .. ":" .. name)
        elseif numbers[item] then
            put("r" .. numbers[item] .. ";")
        else
            tables = tables + 1
            numbers[item] = tables
            put("{")
            for key, child in pairs(item) do
                if not skip[key] and canWrite(key) and canWrite(child) then
                    write(key)
                    write(child)
                end
            end
            put("}")
        end
    end
    write(value)
    return table.concat(parts)
end

---@param text string
---@param options GFGraphOptions|nil
---@return any
function Graph.Read(text, options)
    local byName = options and options.byName
    local position, tables = 1, {}
    local find, sub, byte = string.find, string.sub, string.byte
    local STRING, NUMBER, TRUE, FALSE = byte("s"), byte("n"), byte("t"), byte("f")
    local FUNCTION, REFERENCE, OPEN, CLOSE = byte("F"), byte("r"), byte("{"), byte("}")

    local function bytes()
        local stop = find(text, ":", position, true)
        local length = tonumber(sub(text, position, stop - 1))
        local result = sub(text, stop + 1, stop + length)
        position = stop + length + 1
        return result
    end
    local function number()
        local stop = find(text, ";", position, true)
        local result = tonumber(sub(text, position, stop - 1))
        position = stop + 1
        return result
    end
    local function read()
        local kind = byte(text, position)
        position = position + 1
        if kind == STRING then
            return bytes()
        elseif kind == NUMBER then
            return number()
        elseif kind == TRUE or kind == FALSE then
            return kind == TRUE
        elseif kind == FUNCTION then
            local name = bytes()
            return byName and byName(name) or nil
        elseif kind == REFERENCE then
            return tables[number()]
        elseif kind == OPEN then
            local result = {}
            tables[#tables + 1] = result
            while byte(text, position) ~= CLOSE do
                local key = read()
                local item = read()
                if key ~= nil then
                    result[key] = item
                end
            end
            position = position + 1
            return result
        end
        error("damaged data at " .. position)
    end
    return read()
end
