-- EzSequencer: Core namespace, SavedVariables, event bus, Forever 16001 spell/item indexing, minimap & settings.
local ADDON_NAME, EZS = ...
_G.EzSequencer = EZS

EZS.name = ADDON_NAME
EZS.version = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")) or "0.1.0"
EZS.DEDICATED_SLOTS = 12
EZS.FALLBACK_ICON = 134400 -- INV_Misc_QuestionMark
EZS.isSecret = _G.issecretvalue or function() return false end

local _, _, _, tocVersion = GetBuildInfo()
EZS.toc = tocVersion or 0
EZS.isForever = type(tocVersion) == "number" and tocVersion >= 16000 and tocVersion < 17000

-- Declare WoW Key Bindings labels at file load time so Key Bindings UI displays cleanly immediately.
_G["BINDING_HEADER_EZSEQUENCER"] = "|cFF33D1FFEz|rSequencer"
for i = 1, EZS.DEDICATED_SLOTS do
    _G["BINDING_NAME_CLICK EzSeqButton" .. i .. ":LeftButton"] = "EzSequencer Slot " .. i
end

local CHAT_PREFIX = "|cFF33D1FFEzSequencer|r: "

function EZS:Print(...)
    local parts = {}
    for i = 1, select("#", ...) do
        parts[i] = tostring((select(i, ...)))
    end
    print(CHAT_PREFIX .. table.concat(parts, " "))
end

function EZS.Trim(s)
    if type(s) ~= "string" then return "" end
    local trimmed = s:match("^[ \t\r\n]*(.-)[ \t\r\n]*$")
    return trimmed or ""
end

function EZS.PlayClick()
    if PlaySound then
        local soundId = (SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) or 856
        PlaySound(soundId)
    end
end

function EZS.SplitPlain(str, sep)
    local out = {}
    if type(str) ~= "string" or str == "" then
        return out
    end
    local pos = 1
    local sepLen = #sep
    while true do
        local s, e = string.find(str, sep, pos, true)
        if not s then
            out[#out + 1] = string.sub(str, pos)
            break
        end
        out[#out + 1] = string.sub(str, pos, s - 1)
        pos = e + 1
    end
    return out
end

function EZS.StripBrackets(s)
    if type(s) ~= "string" then return "" end
    local cleaned = s:gsub("%[", ""):gsub("%]", "")
    return EZS.Trim(cleaned)
end

---------------------------------------------------------------------------
-- Event dispatcher & internal pub/sub callbacks
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local listeners = {}
local callbacks = {}

function EZS:On(event, fn)
    if not listeners[event] then
        listeners[event] = {}
        pcall(eventFrame.RegisterEvent, eventFrame, event)
    end
    local list = listeners[event]
    list[#list + 1] = fn
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = listeners[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then
            EZS:Print("|cFFFF5555Error (" .. tostring(event) .. "):|r " .. tostring(err))
        end
    end
end)

function EZS:RegisterCallback(name, fn)
    if not callbacks[name] then callbacks[name] = {} end
    local list = callbacks[name]
    list[#list + 1] = fn
end

function EZS:Fire(name, ...)
    local list = callbacks[name]
    if not list then return end
    for i = 1, #list do
        pcall(list[i], ...)
    end
end

---------------------------------------------------------------------------
-- Defaults & SavedVariables
---------------------------------------------------------------------------
local DEFAULT_SETTINGS = {
    showMinimap = true,
    minimapAngle = 225,
    showDedicatedBar = false,
    barSlotsCount = 6,
    barCols = 6,
    barScale = 1.0,
    barVisibility = "SHOW", -- "SHOW" | "INCOMBAT" | "MOUSEOVER" | "HIDE"
    barPoint = { "BOTTOM", "BOTTOM", 0, 190 },
    showWatermark = true,
    uiPoint = nil,
}

local function mergeDefaults(dst, defaults)
    for k, v in pairs(defaults) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then
                dst[k] = {}
            end
            mergeDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

local seqIdCounter = 0

function EZS:GenerateSequenceId()
    seqIdCounter = seqIdCounter + 1
    local ts = (time and time()) or 0
    local rnd = (math.random and math.random(0, 0xFFFFFF)) or seqIdCounter
    return string.format("seq_%d_%d_%06x", ts, seqIdCounter, rnd)
end

function EZS:GetPlayerClassID()
    if UnitClass then
        local _, _, classID = UnitClass("player")
        if type(classID) == "number" then return classID end
    end
    return 0
end

function EZS:GetClassName(classID)
    if classID == 0 or classID == nil then return "Global" end
    if C_CreatureInfo and C_CreatureInfo.GetClassInfo then
        local info = C_CreatureInfo.GetClassInfo(classID)
        if info and info.className then return info.className end
    end
    return "Class " .. tostring(classID)
end

function EZS:GetClassColorHex(classID)
    if classID == 0 or classID == nil then return "FFD100" end
    local classFile
    if C_CreatureInfo and C_CreatureInfo.GetClassInfo then
        local info = C_CreatureInfo.GetClassInfo(classID)
        classFile = info and info.classFile
    end
    if classFile and C_ClassColor and C_ClassColor.GetClassColor then
        local color = C_ClassColor.GetClassColor(classFile)
        if color and color.GenerateHexColor then
            return color:GenerateHexColor():sub(3) -- drop leading FF alpha
        end
    end
    return "FFFFFF"
end

function EZS:NewSequence(name, classID)
    local cid = classID
    if cid == nil then
        cid = self:GetPlayerClassID()
    end
    return {
        id = self:GenerateSequenceId(),
        name = (name and EZS.Trim(name) ~= "" and EZS.Trim(name)) or "New Sequence",
        classID = cid,
        icon = "",
        stepFunction = "Sequential", -- "Sequential" | "Priority"
        resetCombat = true,
        resetTarget = false,
        preActions = {},
        postActions = {},
        steps = {},
        updatedAt = (time and time()) or 0,
    }
end

function EZS:EnsureStepDefaults(step)
    step.spell = type(step.spell) == "string" and step.spell or ""
    if step.rank == nil then step.rank = "" end
    step.actionType = (step.actionType == "item") and "item" or "spell"
    step.target = (type(step.target) == "string" and step.target ~= "") and step.target or "default"
    local m = type(step.modifier) == "string" and string.lower(step.modifier) or "none"
    if m ~= "shift" and m ~= "ctrl" and m ~= "alt" and m ~= "any" then m = "none" end
    step.modifier = m
    local ev = tonumber(step.every) or 1
    if ev < 1 then ev = 1 end
    if ev > 99 then ev = 99 end
    step.every = math.floor(ev)
    step.resetTgt = (step.resetTgt ~= false)
    step.chained = (step.chained == true)
    step.disabled = (step.disabled == true)
    return step
end

function EZS:EnsureSequenceDefaults(seq)
    if type(seq) ~= "table" then return nil end
    if type(seq.id) ~= "string" or seq.id == "" then
        seq.id = self:GenerateSequenceId()
    end
    seq.name = (type(seq.name) == "string" and EZS.Trim(seq.name) ~= "") and EZS.Trim(seq.name) or "Untitled"
    seq.classID = (type(seq.classID) == "number") and seq.classID or 0
    seq.icon = (type(seq.icon) == "string" or type(seq.icon) == "number") and seq.icon or ""
    seq.stepFunction = (seq.stepFunction == "Priority") and "Priority" or "Sequential"
    seq.resetCombat = (seq.resetCombat ~= false)
    seq.resetTarget = (seq.resetTarget == true)
    seq.preActions = type(seq.preActions) == "table" and seq.preActions or {}
    seq.postActions = type(seq.postActions) == "table" and seq.postActions or {}
    seq.steps = type(seq.steps) == "table" and seq.steps or {}
    for i = 1, #seq.steps do
        self:EnsureStepDefaults(seq.steps[i])
    end
    for i = 1, #seq.preActions do
        local row = seq.preActions[i]
        if row.actionType ~= "item" and row.actionType ~= "raw" then row.actionType = "spell" end
        row.text = type(row.text) == "string" and row.text or ""
    end
    for i = 1, #seq.postActions do
        local row = seq.postActions[i]
        if row.actionType ~= "item" and row.actionType ~= "raw" then row.actionType = "spell" end
        row.text = type(row.text) == "string" and row.text or ""
    end
    seq.updatedAt = tonumber(seq.updatedAt) or ((time and time()) or 0)
    return seq
end

function EZS:IsSequenceForPlayer(seq)
    if not seq then return false end
    return seq.classID == 0 or seq.classID == nil or seq.classID == self:GetPlayerClassID()
end

function EZS:GetSequence(id)
    if not self.db or not id then return nil end
    return self.db.sequences[id]
end

function EZS:FindSequenceByName(name)
    if not self.db or type(name) ~= "string" or name == "" then return nil end
    local target = string.lower(EZS.Trim(name))
    local playerClass = self:GetPlayerClassID()
    local fallback = nil
    for _, seq in pairs(self.db.sequences) do
        if string.lower(seq.name or "") == target then
            if seq.classID == playerClass then
                return seq
            elseif seq.classID == 0 then
                fallback = fallback or seq
            end
        end
    end
    return fallback
end

function EZS:ListSequencesForPlayer(includeOtherClasses)
    local playerClass = self:GetPlayerClassID()
    local list = {}
    if not self.db then return list end
    for _, seq in pairs(self.db.sequences) do
        if includeOtherClasses or seq.classID == playerClass or seq.classID == 0 or seq.classID == nil then
            list[#list + 1] = seq
        end
    end
    table.sort(list, function(a, b)
        local ga = (a.classID == playerClass and 0) or (a.classID == 0 and 1) or 2
        local gb = (b.classID == playerClass and 0) or (b.classID == 0 and 1) or 2
        if ga ~= gb then return ga < gb end
        return string.lower(a.name or "") < string.lower(b.name or "")
    end)
    return list
end

function EZS:SaveSequence(seq)
    if not self.db then return nil end
    seq = self:EnsureSequenceDefaults(seq)
    if not seq then return nil end
    seq.updatedAt = (time and time()) or 0
    self.db.sequences[seq.id] = seq
    if self.charDb then
        self.charDb.lastSequenceId = seq.id
    end
    if self.CreateOrUpdateExecutor then
        self:CreateOrUpdateExecutor(seq)
    end
    if self.RefreshVisualsForSequence then
        self:RefreshVisualsForSequence(seq.id)
    end
    self:Fire("SEQUENCE_SAVED", seq.id, seq)
    return seq
end

---------------------------------------------------------------------------
-- Forever 16001 SpellRank, C_SpellBook & C_Container scanners
---------------------------------------------------------------------------
local spellIndex = nil
local pendingRankLoads = {}

function EZS.SplitSpellRank(text)
    if type(text) ~= "string" then return "", nil, nil end
    local trimmed = EZS.Trim(text)
    local base, paren = trimmed:match("^(.-)%s*%(([^%(%)]+)%)%s*$")
    if base and paren then
        -- Handle Druid qualifier like "Maul(Rank 2)(Bear)"
        local base2, innerRank = base:match("^(.-)%s*%(([^%(%)]+)%)%s*$")
        local rnum = tonumber(paren:match("(%d+)"))
        if base2 and innerRank then
            local innerNum = tonumber(innerRank:match("(%d+)"))
            if innerNum then
                return EZS.Trim(base2), innerNum, innerRank .. ")(" .. paren
            end
        end
        if rnum then
            return EZS.Trim(base), rnum, paren
        end
    end
    return trimmed, nil, nil
end

local function isPassiveSpell(spellID, itemInfo)
    if itemInfo and itemInfo.isPassive then return true end
    if C_Spell and C_Spell.IsSpellPassive and spellID then
        local ok, passive = pcall(C_Spell.IsSpellPassive, spellID)
        if ok and passive then return true end
    end
    return false
end

local function buildSpellBookData()
    local data = {
        categories = {},
        ranksByName = {},
        byID = {},
    }

    local numSkillLines = C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines
    local getSkillLine = C_SpellBook and C_SpellBook.GetSpellBookSkillLineInfo
    local getItemInfo = C_SpellBook and C_SpellBook.GetSpellBookItemInfo
    local getItemName = C_SpellBook and C_SpellBook.GetSpellBookItemName

    if not (numSkillLines and getSkillLine and getItemInfo) then
        return data
    end

    local bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
    local futureType = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.FutureSpell
    local flyoutType = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Flyout

    local lineCount = numSkillLines() or 0
    for line = 1, lineCount do
        local lineInfo = getSkillLine(line)
        if not lineInfo then break end
        local offset = lineInfo.itemIndexOffset or 0
        local count = lineInfo.numSpellBookItems or 0
        local spells = {}

        for i = 1, count do
            local slotIndex = offset + i
            local info = getItemInfo(slotIndex, bank)
            if info and (futureType == nil or info.itemType ~= futureType)
                and (flyoutType == nil or info.itemType ~= flyoutType)
                and not isPassiveSpell(info.spellID, info) then
                local name = info.name
                local subtext = info.subName
                if (not name or name == "") and getItemName then
                    local ok, n, sub = pcall(getItemName, slotIndex, bank)
                    if ok then
                        name = name or n
                        subtext = subtext or sub
                    end
                end
                local spellID = tonumber(info.spellID)
                if spellID and name and name ~= "" then
                    local iconID = info.iconID
                    if not iconID and C_Spell and C_Spell.GetSpellInfo then
                        local ok, sInfo = pcall(C_Spell.GetSpellInfo, spellID)
                        if ok and sInfo then
                            iconID = sInfo.iconID
                            if (not subtext or subtext == "") and C_Spell.GetSpellSubtext then
                                local okSub, fetched = pcall(C_Spell.GetSpellSubtext, spellID)
                                if okSub and type(fetched) == "string" and fetched ~= "" then
                                    subtext = fetched
                                end
                            end
                        end
                    end
                    local rankNum = type(subtext) == "string" and tonumber(subtext:match("(%d+)")) or nil
                    local entry = {
                        name = name,
                        spellID = spellID,
                        iconID = iconID or EZS.FALLBACK_ICON,
                        rank = rankNum,
                        subtext = (type(subtext) == "string" and subtext ~= "") and subtext or nil,
                    }
                    spells[#spells + 1] = entry
                    data.byID[spellID] = entry
                    if not data.ranksByName[name] then
                        data.ranksByName[name] = {}
                    end
                    table.insert(data.ranksByName[name], entry)
                end
            end
        end

        if #spells > 0 then
            data.categories[#data.categories + 1] = {
                name = lineInfo.name or "General",
                iconID = lineInfo.iconID or EZS.FALLBACK_ICON,
                spells = spells,
            }
        end
    end

    for _, list in pairs(data.ranksByName) do
        table.sort(list, function(a, b)
            local ra = a.rank or 0
            local rb = b.rank or 0
            if ra ~= rb then return ra < rb end
            return a.spellID < b.spellID
        end)
    end

    return data
end

function EZS:InvalidateSpellIndex()
    spellIndex = nil
end

function EZS:GetSpellBookData()
    if not spellIndex then
        local ok, data = pcall(buildSpellBookData)
        spellIndex = (ok and data) or { categories = {}, ranksByName = {}, byID = {} }
    end
    return spellIndex
end

function EZS:GetKnownRanks(spellName)
    local base = EZS.SplitSpellRank(EZS.StripBrackets(spellName))
    if base == "" then return {} end
    local list = self:GetSpellBookData().ranksByName[base]
    if not list then return {} end
    local ranked = {}
    for i = 1, #list do
        if list[i].rank then
            ranked[#ranked + 1] = list[i]
        end
    end
    return ranked
end

function EZS:GetSpellSubtext(spellID)
    spellID = tonumber(spellID)
    if not spellID then return nil end
    local entry = self:GetSpellBookData().byID[spellID]
    if entry and entry.subtext then return entry.subtext end
    if C_Spell and C_Spell.GetSpellSubtext then
        local ok, sub = pcall(C_Spell.GetSpellSubtext, spellID)
        if ok and type(sub) == "string" and sub ~= "" then
            return sub
        end
        if C_Spell.RequestLoadSpellData and not pendingRankLoads[spellID] then
            pendingRankLoads[spellID] = true
            pcall(C_Spell.RequestLoadSpellData, spellID)
        end
    end
    return nil
end

--- Resolves a spell name + optional desiredRank (""/"Max"/nil or integer rank) to:
--- castText (for /cast), spellID, iconID, subtext.
--- Downranks cap safely at the highest rank the character currently knows <= desiredRank.
function EZS:ResolveCastableSpell(spellName, desiredRank)
    local cleaned = EZS.StripBrackets(spellName or "")
    if cleaned == "" then
        return "", nil, EZS.FALLBACK_ICON, nil
    end
    local base, inlineRank, inlineSub = EZS.SplitSpellRank(cleaned)
    local targetRank = tonumber(desiredRank)
    if (not targetRank or targetRank <= 0) and inlineRank then
        targetRank = inlineRank
    end

    local sb = self:GetSpellBookData()
    local knownList = sb.ranksByName[base]

    if targetRank and targetRank > 0 then
        local chosen = nil
        if knownList then
            for i = 1, #knownList do
                local entry = knownList[i]
                if entry.rank and entry.rank <= targetRank then
                    chosen = entry
                end
            end
        end
        if chosen then
            local sub = chosen.subtext or ("Rank " .. tostring(chosen.rank))
            return base .. "(" .. sub .. ")", chosen.spellID, chosen.iconID, sub
        end
        -- Fallback when rank index has no entries (e.g. unlearned rank or uncached book)
        local fallbackSub = inlineSub or ("Rank " .. tostring(targetRank))
        local castText = base .. "(" .. fallbackSub .. ")"
        local spellID, iconID = nil, EZS.FALLBACK_ICON
        if C_Spell and C_Spell.GetSpellInfo then
            local ok, sInfo = pcall(C_Spell.GetSpellInfo, castText)
            if not (ok and sInfo) then
                ok, sInfo = pcall(C_Spell.GetSpellInfo, base)
            end
            if ok and sInfo then
                spellID = sInfo.spellID
                iconID = sInfo.iconID or EZS.FALLBACK_ICON
            end
        end
        return castText, spellID, iconID, fallbackSub
    end

    -- Max Rank (unranked bare spell name lets WoW always cast highest known rank)
    if knownList and #knownList > 0 then
        local highest = knownList[#knownList]
        return base, highest.spellID, highest.iconID, highest.subtext
    end
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, sInfo = pcall(C_Spell.GetSpellInfo, base)
        if ok and sInfo then
            return sInfo.name or base, sInfo.spellID, sInfo.iconID or EZS.FALLBACK_ICON, self:GetSpellSubtext(sInfo.spellID)
        end
    end
    return base, nil, EZS.FALLBACK_ICON, nil
end

function EZS:ResolveActionIconAndID(actionType, rawName, desiredRank)
    local cleaned = EZS.StripBrackets(rawName or "")
    if cleaned == "" then
        return { iconID = EZS.FALLBACK_ICON }
    end
    if actionType == "item" then
        local itemID, iconID, link
        if C_Item and C_Item.GetItemInfoInstant then
            local ok, id, _, _, _, tex = pcall(C_Item.GetItemInfoInstant, cleaned)
            if ok and id then
                itemID = id
                iconID = tex
            end
        end
        if C_Item and C_Item.GetItemInfo then
            local ok, _, itemLink, _, _, _, _, _, _, _, tex = pcall(C_Item.GetItemInfo, itemID or cleaned)
            if ok then
                link = itemLink
                iconID = iconID or tex
            end
        end
        return {
            itemID = itemID,
            iconID = iconID or EZS.FALLBACK_ICON,
            link = link,
        }
    end
    local castText, spellID, iconID, subtext = self:ResolveCastableSpell(cleaned, desiredRank)
    return {
        castText = castText,
        spellID = spellID,
        iconID = iconID or EZS.FALLBACK_ICON,
        subtext = subtext,
    }
end

function EZS:ScanUsableItems()
    local equipped, consumables, other = {}, {}, {}
    local seen = {}
    local consumableClass = (Enum and Enum.ItemClass and Enum.ItemClass.Consumable) or 0

    local function addItem(bucket, itemID, itemLink)
        if not itemID then return end
        local spellName
        if C_Item and C_Item.GetItemSpell then
            local ok, sp = pcall(C_Item.GetItemSpell, itemID)
            if ok then spellName = sp end
        end
        if not spellName or spellName == "" then return end

        local name, link, iconID, classID
        if C_Item and C_Item.GetItemInfo then
            local ok, n, l, _, _, _, _, _, _, _, tex, _, cID = pcall(C_Item.GetItemInfo, itemLink or itemID)
            if ok then
                name, link, iconID, classID = n, l, tex, cID
            end
        end
        if C_Item and C_Item.GetItemInfoInstant and (not iconID or not classID) then
            local ok, _, _, _, _, tex, cID = pcall(C_Item.GetItemInfoInstant, itemID)
            if ok then
                iconID = iconID or tex
                classID = classID or cID
            end
        end
        if not name or name == "" or seen[name] then return end
        seen[name] = true
        bucket[#bucket + 1] = {
            name = name,
            itemID = itemID,
            link = link or itemLink,
            iconID = iconID or EZS.FALLBACK_ICON,
            classID = classID,
        }
    end

    if GetInventoryItemID then
        for slot = 1, 19 do
            local itemID = GetInventoryItemID("player", slot)
            local link = GetInventoryItemLink and GetInventoryItemLink("player", slot) or nil
            if itemID then
                addItem(equipped, itemID, link)
            end
        end
    end

    local getNumSlots = C_Container and C_Container.GetContainerNumSlots
    local getSlotInfo = C_Container and C_Container.GetContainerItemInfo
    if getNumSlots and getSlotInfo then
        for bag = 0, 4 do
            local slots = getNumSlots(bag) or 0
            for slot = 1, slots do
                local info = getSlotInfo(bag, slot)
                if info and info.itemID then
                    local classID
                    if C_Item and C_Item.GetItemInfoInstant then
                        local ok, _, _, _, _, _, cID = pcall(C_Item.GetItemInfoInstant, info.itemID)
                        if ok then classID = cID end
                    end
                    local targetBucket = (classID == consumableClass) and consumables or other
                    addItem(targetBucket, info.itemID, info.hyperlink)
                end
            end
        end
    end

    local categories = {}
    if #equipped > 0 then categories[#categories + 1] = { name = "Equipped", items = equipped } end
    if #consumables > 0 then categories[#categories + 1] = { name = "Consumables", items = consumables } end
    if #other > 0 then categories[#categories + 1] = { name = "Other", items = other } end
    return categories
end

---------------------------------------------------------------------------
-- Minimap button, Addon Compartment, Settings panel & Slash commands
---------------------------------------------------------------------------
local minimapBtn

local function updateMinimapPosition()
    if not minimapBtn or not EZS.db or not Minimap then return end
    local angle = math.rad(EZS.db.settings.minimapAngle or 225)
    local radius = ((Minimap:GetWidth() or 140) / 2) + 5
    minimapBtn:ClearAllPoints()
    minimapBtn:SetPoint("CENTER", Minimap, "CENTER", radius * math.cos(angle), radius * math.sin(angle))
    minimapBtn:SetShown(EZS.db.settings.showMinimap ~= false)
end

local function createMinimapButton()
    if minimapBtn or not Minimap then return end
    minimapBtn = CreateFrame("Button", "EzSequencerMinimapButton", Minimap)
    minimapBtn:SetSize(32, 32)
    minimapBtn:SetFrameStrata("MEDIUM")
    minimapBtn:SetFrameLevel(8)
    minimapBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    minimapBtn:RegisterForDrag("LeftButton")

    local border = minimapBtn:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(54, 54)
    border:SetPoint("TOPLEFT", 0, 0)

    local bg = minimapBtn:CreateTexture(nil, "BACKGROUND")
    bg:SetColorTexture(0.06, 0.08, 0.11, 0.92)
    bg:SetSize(22, 22)
    bg:SetPoint("CENTER", 0, 0)

    local icon = minimapBtn:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
    icon:SetSize(18, 18)
    icon:SetPoint("CENTER", 0, 0)

    minimapBtn.dragging = false
    minimapBtn:SetScript("OnDragStart", function(self) self.dragging = true end)
    minimapBtn:SetScript("OnDragStop", function(self) self.dragging = false end)
    minimapBtn:SetScript("OnUpdate", function(self)
        if not self.dragging or not GetCursorPosition or not UIParent then return end
        local cx, cy = GetCursorPosition()
        local scale = UIParent:GetScale() or 1
        local left, bottom = Minimap:GetLeft() or 0, Minimap:GetBottom() or 0
        local mx = (cx / scale) - left - (Minimap:GetWidth() or 140) / 2
        local my = (cy / scale) - bottom - (Minimap:GetHeight() or 140) / 2
        local deg = math.deg(math.atan2(my, mx))
        EZS.db.settings.minimapAngle = deg
        updateMinimapPosition()
    end)

    minimapBtn:SetScript("OnClick", function(_, button)
        EZS.PlayClick()
        if button == "RightButton" then
            if EZS.ToggleDedicatedBar then EZS:ToggleDedicatedBar() end
        else
            if EZS.ToggleUI then EZS:ToggleUI() end
        end
    end)

    minimapBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("|cFF33D1FFEz|rSequencer", 1, 1, 1, 1)
        GameTooltip:AddLine("Left-Click: Open sequence editor", 1, 1, 1)
        GameTooltip:AddLine("Right-Click: Toggle dedicated bar", 0.85, 0.85, 0.85)
        GameTooltip:AddLine("Drag: Move button", 0.65, 0.65, 0.65)
        GameTooltip:Show()
    end)
    minimapBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    updateMinimapPosition()
end

function EZS:SetMinimapShown(shown)
    if not self.db then return end
    self.db.settings.showMinimap = shown and true or false
    updateMinimapPosition()
end

local function registerSettingsPanel()
    if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnSetting
        and Settings.CreateCheckbox and Settings.RegisterAddOnCategory) then
        return
    end
    local category = Settings.RegisterVerticalLayoutCategory("EzSequencer")
    local s = EZS.db.settings

    local barSetting = Settings.RegisterAddOnSetting(
        category, "EZS_SHOW_DEDICATED_BAR", "showDedicatedBar", s, "boolean",
        "Show Dedicated Action Bar", false
    )
    if barSetting and barSetting.SetValueChangedCallback then
        barSetting:SetValueChangedCallback(function(_, val)
            if EZS.SetDedicatedBarShown then EZS:SetDedicatedBarShown(val) end
        end)
    end
    Settings.CreateCheckbox(category, barSetting, "Show the movable EzSequencer bar (EzSeqButton1–12). Keybinds remain active even when hidden.")

    local miniSetting = Settings.RegisterAddOnSetting(
        category, "EZS_SHOW_MINIMAP", "showMinimap", s, "boolean",
        "Show Minimap Button", true
    )
    if miniSetting and miniSetting.SetValueChangedCallback then
        miniSetting:SetValueChangedCallback(function(_, val)
            EZS:SetMinimapShown(val)
        end)
    end
    Settings.CreateCheckbox(category, miniSetting, "Toggle the EzSequencer minimap button.")

    local wmSetting = Settings.RegisterAddOnSetting(
        category, "EZS_SHOW_WATERMARK", "showWatermark", s, "boolean",
        "Show Corner 'Ez' Badge on Bound Slots", true
    )
    if wmSetting and wmSetting.SetValueChangedCallback then
        wmSetting:SetValueChangedCallback(function()
            if EZS.RefreshAllVisuals then EZS:RefreshAllVisuals() end
        end)
    end
    Settings.CreateCheckbox(category, wmSetting, "Display a small cyan Ez badge in the bottom-right corner of EzSequencer action buttons.")

    Settings.RegisterAddOnCategory(category)
end

-- Addon Compartment handler referenced by EzSequencer.toc
_G.EzSequencer_OnCompartmentClick = function(_, buttonName)
    EZS.PlayClick()
    if buttonName == "RightButton" then
        if EZS.ToggleDedicatedBar then EZS:ToggleDedicatedBar() end
    else
        if EZS.ToggleUI then EZS:ToggleUI() end
    end
end

-- Slash commands
_G.SLASH_EZSEQUENCER1 = "/ezs"
_G.SLASH_EZSEQUENCER2 = "/ezseq"
SlashCmdList["EZSEQUENCER"] = function(msg)
    local cmd = string.lower(EZS.Trim(msg or ""))
    if cmd == "bar" then
        if EZS.ToggleDedicatedBar then EZS:ToggleDedicatedBar() end
    elseif cmd == "reset" then
        if EZS.ResetAllExecutors then
            EZS:ResetAllExecutors(true)
            EZS:Print("All sequence executors reset to step 1.")
        end
    else
        if EZS.ToggleUI then EZS:ToggleUI() end
    end
end

---------------------------------------------------------------------------
-- Lifecycle wiring
---------------------------------------------------------------------------
EZS:On("ADDON_LOADED", function(addonName)
    if addonName ~= ADDON_NAME then return end

    _G.EzSequencerDB = type(_G.EzSequencerDB) == "table" and _G.EzSequencerDB or {}
    _G.EzSequencerCharDB = type(_G.EzSequencerCharDB) == "table" and _G.EzSequencerCharDB or {}

    EZS.db = _G.EzSequencerDB
    EZS.charDb = _G.EzSequencerCharDB

    EZS.db.version = EZS.db.version or 1
    EZS.db.sequences = type(EZS.db.sequences) == "table" and EZS.db.sequences or {}
    EZS.db.settings = type(EZS.db.settings) == "table" and EZS.db.settings or {}
    mergeDefaults(EZS.db.settings, DEFAULT_SETTINGS)

    EZS.charDb.slotOverrides = type(EZS.charDb.slotOverrides) == "table" and EZS.charDb.slotOverrides or {}
    EZS.charDb.dedicatedSlots = type(EZS.charDb.dedicatedSlots) == "table" and EZS.charDb.dedicatedSlots or {}

    for id, seq in pairs(EZS.db.sequences) do
        seq.id = id
        EZS:EnsureSequenceDefaults(seq)
    end

    createMinimapButton()
    registerSettingsPanel()

    if EZS.RebuildAllSequences then
        EZS:RebuildAllSequences()
    end
    if EZS.InitBars then
        EZS:InitBars()
    end
    EZS:Print("v" .. EZS.version .. " loaded. Type /ezs to open.")
end)

EZS:On("SPELLS_CHANGED", function()
    EZS:InvalidateSpellIndex()
    if EZS.RebuildAllSequences then EZS:RebuildAllSequences() end
end)

EZS:On("SPELL_DATA_LOAD_RESULT", function(spellID)
    spellID = tonumber(spellID)
    if spellID and pendingRankLoads[spellID] then
        pendingRankLoads[spellID] = nil
        EZS:InvalidateSpellIndex()
        if EZS.RebuildAllSequences then EZS:RebuildAllSequences() end
    end
end)
