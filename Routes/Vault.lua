local _, ns = ...

local Cipher, Graph = ns.Cipher, ns.Graph

-- Turns a table into an encrypted text for the saved variables and back. The key
-- comes from the player's Battle.net account, so a copied file is useless elsewhere.
-- This keeps honest people honest: whoever has the account name and this code can
-- rebuild the key. It is no protection against a determined attacker.
---@class GFVault
local Vault = {}
ns.Vault = Vault

local PURPOSE = "GuideFusion route 1"
local NONCE_LENGTH = 12
-- Written before the data, to tell a wrong account from a damaged file.
local MARK = "GFR1"

local nonceCount = 0

---@return string|nil  nil while Battle.net is not connected
local function accountName()
    if type(BNGetInfo) ~= "function" then
        return nil
    end
    local _, tag = BNGetInfo()
    if ns.Plain(tag) == nil then
        return nil
    end
    return type(tag) == "string" and tag ~= "" and tag or nil
end

---@return boolean
function Vault.IsReady()
    return accountName() ~= nil and C_EncodingUtil ~= nil
end

---@param account string
---@return string
local function keyFor(account)
    return Cipher.Sha256(PURPOSE .. "\0" .. account)
end

---@return string
local function newNonce()
    nonceCount = nonceCount + 1
    local seed = table.concat({ time(), GetTime(), debugprofilestop(), math.random(), nonceCount,
        UnitGUID("player") or "" }, "|")
    return Cipher.Sha256(seed):sub(1, NONCE_LENGTH)
end

---@param value table
---@param options GFGraphOptions
---@return string|nil  nil without a Battle.net account
function Vault.Lock(value, options)
    local account = accountName()
    if not account then
        return nil
    end
    local packed = C_EncodingUtil.CompressString(Graph.Write(value, options), Enum.CompressionMethod.Zlib)
    local nonce = newNonce()
    return C_EncodingUtil.EncodeBase64(nonce .. Cipher.Apply(MARK .. packed, keyFor(account), nonce))
end

---@param text string
---@param options GFGraphOptions
---@return table|nil value
---@return "offline"|"account"|"damaged"|nil problem
function Vault.Open(text, options)
    local account = accountName()
    if not account then
        return nil, "offline"
    end
    local data = C_EncodingUtil.DecodeBase64(text)
    if type(data) ~= "string" or #data <= NONCE_LENGTH then
        return nil, "damaged"
    end
    local plain = Cipher.Apply(data:sub(NONCE_LENGTH + 1), keyFor(account), data:sub(1, NONCE_LENGTH))
    if plain:sub(1, #MARK) ~= MARK then
        return nil, "account"
    end
    local ok, value = pcall(function()
        return Graph.Read(C_EncodingUtil.DecompressString(plain:sub(#MARK + 1), Enum.CompressionMethod.Zlib), options)
    end)
    if not ok or type(value) ~= "table" then
        return nil, "damaged"
    end
    return value, nil
end
