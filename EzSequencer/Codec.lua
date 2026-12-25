-- EzSequencer: Checksummed EZS1 share string codec + legacy AscensionSequencer ("AS...") importer.
local _, EZS = ...

local B64_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

local function base64Encode(data)
    if type(data) ~= "string" then return "" end
    local out = {}
    local len = #data
    local i = 1
    while i <= len do
        local a = string.byte(data, i) or 0
        local b = string.byte(data, i + 1) or 0
        local c = string.byte(data, i + 2) or 0
        local n = a * 65536 + b * 256 + c

        local c1 = math.floor(n / 262144) % 64 + 1
        local c2 = math.floor(n / 4096) % 64 + 1
        local c3 = math.floor(n / 64) % 64 + 1
        local c4 = n % 64 + 1

        out[#out + 1] = string.sub(B64_CHARS, c1, c1)
        out[#out + 1] = string.sub(B64_CHARS, c2, c2)
        out[#out + 1] = (i + 1 <= len) and string.sub(B64_CHARS, c3, c3) or "="
        out[#out + 1] = (i + 2 <= len) and string.sub(B64_CHARS, c4, c4) or "="
        i = i + 3
    end
    return table.concat(out)
end

local B64_MAP = {}
for i = 1, #B64_CHARS do
    B64_MAP[string.sub(B64_CHARS, i, i)] = i - 1
end

local function base64Decode(str)
    if type(str) ~= "string" then return nil end
    local cleaned = str:gsub("[^A-Za-z0-9+/=]", "")
    local len = #cleaned
    if len == 0 or (len % 4) ~= 0 then return nil end
    local out = {}
    local i = 1
    while i <= len do
        local ch1 = string.sub(cleaned, i, i)
        local ch2 = string.sub(cleaned, i + 1, i + 1)
        local ch3 = string.sub(cleaned, i + 2, i + 2)
        local ch4 = string.sub(cleaned, i + 3, i + 3)

        local v1 = B64_MAP[ch1] or 0
        local v2 = B64_MAP[ch2] or 0
        local v3 = (ch3 == "=") and 0 or (B64_MAP[ch3] or 0)
        local v4 = (ch4 == "=") and 0 or (B64_MAP[ch4] or 0)

        local n = v1 * 262144 + v2 * 4096 + v3 * 64 + v4
        out[#out + 1] = string.char(math.floor(n / 65536) % 256)
        if ch3 ~= "=" then
            out[#out + 1] = string.char(math.floor(n / 256) % 256)
        end
        if ch4 ~= "=" then
            out[#out + 1] = string.char(n % 256)
        end
        i = i + 4
    end
    return table.concat(out)
end

-- 16-bit Fletcher checksum formatted as 4 uppercase hex digits.
local function fletcher16(data)
    local sum1, sum2 = 0, 0
    for i = 1, #data do
        sum1 = (sum1 + string.byte(data, i)) % 255
        sum2 = (sum2 + sum1) % 255
    end
    return string.format("%04X", sum2 * 256 + sum1)
end

local ESC_MAP = {
    ["\\"] = "\\\\",
    ["\n"] = "\\n",
    ["\r"] = "\\r",
    ["\t"] = "\\t",
    ["|"]  = "\\p",
    ["~"]  = "\\d",
    ["^"]  = "\\c",
    ["="]  = "\\e",
}

local UNESC_MAP = {
    ["\\"] = "\\",
    ["n"]  = "\n",
    ["r"]  = "\r",
    ["t"]  = "\t",
    ["p"]  = "|",
    ["d"]  = "~",
    ["c"]  = "^",
    ["e"]  = "=",
}

local function escapeField(val)
    local s = tostring(val or "")
    return (s:gsub("[\\\n\r\t|~^=]", ESC_MAP))
end

local function unescapeField(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("\\(.)", function(ch)
        return UNESC_MAP[ch] or ("\\" .. ch)
    end))
end

local function encodeActionList(list)
    local parts = {}
    if type(list) == "table" then
        for i = 1, #list do
            local r = list[i]
            parts[#parts + 1] = escapeField(r.actionType or "spell") .. "=" .. escapeField(r.text or "")
        end
    end
    return table.concat(parts, "^")
end

local function decodeActionList(raw)
    local list = {}
    if type(raw) ~= "string" or raw == "" then return list end
    local rows = EZS.SplitPlain(raw, "^")
    for i = 1, #rows do
        local kv = EZS.SplitPlain(rows[i], "=")
        if #kv >= 2 then
            local at = unescapeField(kv[1])
            if at ~= "item" and at ~= "raw" then at = "spell" end
            list[#list + 1] = {
                actionType = at,
                text = unescapeField(kv[2]),
            }
        end
    end
    return list
end

local function encodeSteps(steps)
    local parts = {}
    if type(steps) == "table" then
        for i = 1, #steps do
            local st = steps[i]
            local fields = {
                escapeField(st.spell or ""),
                escapeField(st.rank or ""),
                escapeField(st.actionType or "spell"),
                escapeField(st.target or "default"),
                escapeField(st.modifier or "none"),
                escapeField(tostring(math.max(1, tonumber(st.every) or 1))),
                st.resetTgt ~= false and "1" or "0",
                st.chained == true and "1" or "0",
                st.disabled == true and "1" or "0",
            }
            parts[#parts + 1] = table.concat(fields, "~")
        end
    end
    return table.concat(parts, "^")
end

local function decodeSteps(raw)
    local list = {}
    if type(raw) ~= "string" or raw == "" then return list end
    local rows = EZS.SplitPlain(raw, "^")
    for i = 1, #rows do
        local f = EZS.SplitPlain(rows[i], "~")
        if #f >= 6 then
            list[#list + 1] = EZS:EnsureStepDefaults({
                spell = unescapeField(f[1]),
                rank = unescapeField(f[2]),
                actionType = unescapeField(f[3]),
                target = unescapeField(f[4]),
                modifier = unescapeField(f[5]),
                every = tonumber(unescapeField(f[6])) or 1,
                resetTgt = (f[7] ~= "0"),
                chained = (f[8] == "1"),
                disabled = (f[9] == "1"),
            })
        end
    end
    return list
end

--- Exports a sequence table into a checksummed EZS1:<HEX>:<BASE64> share string.
function EZS:ExportSequence(seq)
    if type(seq) ~= "table" then return "" end
    local header = {
        "1", -- schema version
        escapeField(seq.name or "Untitled"),
        tostring(tonumber(seq.classID) or 0),
        escapeField(seq.icon or ""),
        escapeField(seq.stepFunction or "Sequential"),
        seq.resetCombat ~= false and "1" or "0",
        seq.resetTarget == true and "1" or "0",
        encodeActionList(seq.preActions),
        encodeActionList(seq.postActions),
        encodeSteps(seq.steps),
    }
    -- Single-character "|" delimiter with explicit escaping ensures 100% lossless round-trips.
    local payload = table.concat(header, "|")
    local b64 = base64Encode(payload)
    local csum = fletcher16(b64)
    return "EZS1:" .. csum .. ":" .. b64
end

local function importLegacyAscension(rawStr)
    local b64 = string.sub(rawStr, 3)
    local decoded = base64Decode(b64)
    if not decoded or decoded == "" then
        return nil, "Invalid legacy AS Base64 payload."
    end
    -- Use plain string.find splitting for "||" (fixes AscensionSequencer's strsplit("||") bug).
    local parts = EZS.SplitPlain(decoded, "||")
    if #parts < 9 then
        return nil, "Incomplete legacy AS sequence data."
    end

    local seq = EZS:NewSequence("Imported AS Sequence", EZS:GetPlayerClassID())
    seq.stepFunction = (parts[4] == "Priority") and "Priority" or "Sequential"
    seq.resetCombat = (parts[5] == "true")
    seq.resetTarget = (parts[6] == "true")
    seq.icon = parts[7] or ""

    local function parseLegacyLines(block)
        local out = {}
        if type(block) ~= "string" or block == "" then return out end
        local lines = EZS.SplitPlain(block, "\n")
        for i = 1, #lines do
            local t = EZS.Trim(lines[i])
            if t ~= "" and not t:match("^%-%-") then
                local at = (t:sub(1, 1) == "/") and "raw" or "spell"
                out[#out + 1] = { actionType = at, text = t }
            end
        end
        return out
    end

    seq.preActions = parseLegacyLines(parts[1])
    seq.postActions = parseLegacyLines(parts[2])

    if parts[9] and parts[9] ~= "" then
        local rows = EZS.SplitPlain(parts[9], "^")
        for i = 1, #rows do
            local sp = EZS.SplitPlain(rows[i], "~")
            local timerSec = tonumber(sp[4]) or 0
            local every = 1
            if timerSec > 0 then
                every = math.max(2, math.min(12, math.ceil(timerSec / 4)))
            end
            seq.steps[#seq.steps + 1] = EZS:EnsureStepDefaults({
                spell = sp[1] or "",
                rank = "",
                actionType = (sp[2] == "item") and "item" or "spell",
                target = (sp[3] and sp[3] ~= "") and sp[3] or "default",
                every = every,
                resetTgt = (sp[5] ~= "false"),
                chained = (sp[6] == "true"),
                modifier = (sp[7] and sp[7] ~= "") and sp[7] or "none",
            })
        end
    end
    return EZS:EnsureSequenceDefaults(seq), nil
end

--- Imports an EZS1:<HEX>:<BASE64> string (or legacy AscensionSequencer "AS..." string).
--- Always mints a fresh sequence ID so importing never silently clobbers an existing sequence.
function EZS:ImportSequence(rawStr)
    if type(rawStr) ~= "string" then
        return nil, "Import string is empty."
    end
    local trimmed = EZS.Trim(rawStr)
    if trimmed == "" then
        return nil, "Import string is empty."
    end

    -- Legacy AscensionSequencer support
    if string.sub(trimmed, 1, 2) == "AS" and string.sub(trimmed, 1, 5) ~= "EZS1:" then
        return importLegacyAscension(trimmed)
    end

    local csum, b64 = trimmed:match("^EZS1:([0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]):(.+)$")
    if not csum or not b64 then
        return nil, "Invalid header – expected EZS1:<HEX>:<DATA> or legacy AS... string."
    end
    if fletcher16(b64) ~= string.upper(csum) then
        return nil, "Checksum mismatch – string appears truncated or corrupted."
    end

    local decoded = base64Decode(b64)
    if not decoded or decoded == "" then
        return nil, "Could not decode Base64 payload."
    end

    local fields = EZS.SplitPlain(decoded, "|")
    if #fields < 10 or fields[1] ~= "1" then
        return nil, "Unsupported EzSequencer schema version."
    end

    local seq = {
        id = self:GenerateSequenceId(),
        name = unescapeField(fields[2]),
        classID = tonumber(fields[3]) or 0,
        icon = unescapeField(fields[4]),
        stepFunction = unescapeField(fields[5]),
        resetCombat = (fields[6] ~= "0"),
        resetTarget = (fields[7] == "1"),
        preActions = decodeActionList(fields[8]),
        postActions = decodeActionList(fields[9]),
        steps = decodeSteps(fields[10]),
        updatedAt = (time and time()) or 0,
    }
    return self:EnsureSequenceDefaults(seq), nil
end
