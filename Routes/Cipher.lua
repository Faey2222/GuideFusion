local _, ns = ...

-- SHA-256 (FIPS 180-4) and ChaCha (RFC 8439 layout, 8 rounds), written for
-- GuideFusion. 8 rounds are not broken and keep the login short.
---@class GFCipher
local Cipher = {}
ns.Cipher = Cipher

local bxor, band, bor, lshift, rshift = bit.bxor, bit.band, bit.bor, bit.lshift, bit.rshift
local char, byte = string.char, string.byte
local WORD = 4294967296
local ROUNDS = 8

---@param value number
---@param count number
---@return number
local function rotateRight(value, count)
    return bor(rshift(value, count), lshift(value, 32 - count))
end

--- First 32 bits of the fractional parts of the roots of the first primes.
---@param count number
---@param power number
---@return number[]
local function primeRoots(count, power)
    local roots, candidate = {}, 2
    while #roots < count do
        local isPrime = true
        for divisor = 2, math.floor(math.sqrt(candidate)) do
            if candidate % divisor == 0 then
                isPrime = false
                break
            end
        end
        if isPrime then
            roots[#roots + 1] = math.floor(candidate ^ power % 1 * WORD)
        end
        candidate = candidate + 1
    end
    return roots
end
local ROUND_KEYS = primeRoots(64, 1 / 3)
local START_STATE = primeRoots(8, 1 / 2)

---@param value number
---@return string  4 bytes, high byte first
local function bigEndian(value)
    return char(rshift(value, 24) % 256, rshift(value, 16) % 256, rshift(value, 8) % 256, value % 256)
end

---@param message string
---@return string  32 bytes
function Cipher.Sha256(message)
    local state = {}
    for i, value in ipairs(START_STATE) do
        state[i] = value
    end
    local padded = message .. "\128" .. ("\0"):rep((55 - #message) % 64) .. "\0\0\0\0" .. bigEndian(#message * 8)
    local words = {}
    for block = 1, #padded, 64 do
        for i = 1, 16 do
            local b1, b2, b3, b4 = byte(padded, block + i * 4 - 4, block + i * 4 - 1)
            words[i] = b1 * 16777216 + b2 * 65536 + b3 * 256 + b4
        end
        for i = 17, 64 do
            local w15, w2 = words[i - 15], words[i - 2]
            local s0 = bxor(bxor(rotateRight(w15, 7), rotateRight(w15, 18)), rshift(w15, 3))
            local s1 = bxor(bxor(rotateRight(w2, 17), rotateRight(w2, 19)), rshift(w2, 10))
            words[i] = (words[i - 16] + s0 + words[i - 7] + s1) % WORD
        end
        local a, b, c, d, e, f, g, h = unpack(state)
        for i = 1, 64 do
            local s1 = bxor(bxor(rotateRight(e, 6), rotateRight(e, 11)), rotateRight(e, 25))
            local choice = bxor(g, band(e, bxor(f, g)))
            local t1 = (h + s1 + choice + ROUND_KEYS[i] + words[i]) % WORD
            local s0 = bxor(bxor(rotateRight(a, 2), rotateRight(a, 13)), rotateRight(a, 22))
            local majority = bor(band(a, b), band(c, bor(a, b)))
            h, g, f, e = g, f, e, (d + t1) % WORD
            d, c, b, a = c, b, a, (t1 + s0 + majority) % WORD
        end
        for i, value in ipairs({ a, b, c, d, e, f, g, h }) do
            state[i] = (state[i] + value) % WORD
        end
    end
    local out = {}
    for i = 1, 8 do
        out[i] = bigEndian(state[i])
    end
    return table.concat(out)
end

---@param text string
---@param first number
---@return number
local function littleEndian(text, first)
    local b1, b2, b3, b4 = byte(text, first, first + 3)
    return b1 + b2 * 256 + b3 * 65536 + b4 * 16777216
end

---@param x number[]
local function quarterRound(x, a, b, c, d)
    local xa, xb, xc, xd = x[a], x[b], x[c], x[d]
    xa = (xa + xb) % WORD
    xd = bxor(xd, xa)
    xd = bor(lshift(xd, 16), rshift(xd, 16))
    xc = (xc + xd) % WORD
    xb = bxor(xb, xc)
    xb = bor(lshift(xb, 12), rshift(xb, 20))
    xa = (xa + xb) % WORD
    xd = bxor(xd, xa)
    xd = bor(lshift(xd, 8), rshift(xd, 24))
    xc = (xc + xd) % WORD
    xb = bxor(xb, xc)
    x[a], x[b], x[c], x[d] = xa, bor(lshift(xb, 7), rshift(xb, 25)), xc, xd
end

--- Encrypts and decrypts, both are the same operation.
---@param text string
---@param key string    32 bytes
---@param nonce string  12 bytes, never used twice with the same key
---@return string
function Cipher.Apply(text, key, nonce)
    local start = { 0x61707865, 0x3320646e, 0x79622d32, 0x6b206574 }
    for i = 0, 7 do
        start[5 + i] = littleEndian(key, i * 4 + 1)
    end
    start[13] = 0
    for i = 0, 2 do
        start[14 + i] = littleEndian(nonce, i * 4 + 1)
    end

    local out, x, stream = {}, {}, {}
    for block = 1, #text, 64 do
        for i = 1, 16 do
            x[i] = start[i]
        end
        for _ = 1, ROUNDS / 2 do
            quarterRound(x, 1, 5, 9, 13)
            quarterRound(x, 2, 6, 10, 14)
            quarterRound(x, 3, 7, 11, 15)
            quarterRound(x, 4, 8, 12, 16)
            quarterRound(x, 1, 6, 11, 16)
            quarterRound(x, 2, 7, 12, 13)
            quarterRound(x, 3, 8, 9, 14)
            quarterRound(x, 4, 5, 10, 15)
        end
        local data = { byte(text, block, block + 63) }
        for i = 1, 16 do
            local word = (x[i] + start[i]) % WORD
            local at = i * 4 - 3
            stream[at], stream[at + 1] = word % 256, math.floor(word / 256) % 256
            stream[at + 2], stream[at + 3] = math.floor(word / 65536) % 256, math.floor(word / 16777216)
        end
        for i = 1, #data do
            data[i] = bxor(data[i], stream[i])
        end
        out[#out + 1] = char(unpack(data))
        start[13] = start[13] + 1
    end
    return table.concat(out)
end
