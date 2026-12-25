-- EzSequencer: Dedicated Bindings.xml bar, taint-free action bar overrides, drag-and-drop & live visuals.
local _, EZS = ...

local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
local SHOWGRID_BIT = 262144 -- 0x40000 private reason bit

local BLIZZARD_BAR_COMMANDS = {
    ActionButton = "ACTIONBUTTON",
    MultiBarBottomLeftButton = "MULTIACTIONBAR1BUTTON",
    MultiBarBottomRightButton = "MULTIACTIONBAR2BUTTON",
    MultiBarRightButton = "MULTIACTIONBAR3BUTTON",
    MultiBarLeftButton = "MULTIACTIONBAR4BUTTON",
    MultiBar5Button = "MULTIACTIONBAR5BUTTON",
    MultiBar6Button = "MULTIACTIONBAR6BUTTON",
    MultiBar7Button = "MULTIACTIONBAR7BUTTON",
}

local BLIZZARD_BAR_PREFIXES = {
    "ActionButton",
    "MultiBarBottomLeftButton",
    "MultiBarBottomRightButton",
    "MultiBarRightButton",
    "MultiBarLeftButton",
    "MultiBar5Button",
    "MultiBar6Button",
    "MultiBar7Button",
}

local SHBT -- SecureHandlerBaseTemplate frame created lazily in InitBars
local bindOwner -- Owner frame for SetOverrideBindingClick key proxies
local dedicatedBar
local dedicatedButtons = {}
local activeOverrides = {} -- [buttonName] = seqId
local wrappedButtons = {}  -- [buttonName] = true
local routedButtons = {}   -- [buttonName] = commandName | true (attr) | false (field)
local routedKeys = {}      -- [key] = targetName
local buttonVisuals = setmetatable({}, { __mode = "k" }) -- [button] = { badge, alert, spellID }
local slotContextMenu
local inCombat = false

local BAR_SWAP_RESOLVE = [[
    local slot = self:GetID()
    local page = slot > 0 and self:GetEffectiveAttribute("actionpage") or nil
    local effAction = (slot == 0 or not page) and self:GetEffectiveAttribute("action")
        or (page and (slot + page * 12 - 12)) or nil
    if not effAction and slot > 0 then effAction = slot end
    local bonus = GetBonusBarOffset and GetBonusBarOffset() or 0
    if effAction and effAction <= 12 and bonus >= 1 and bonus <= 4 and self:GetAttribute("ezs-bonus-paged") then
        effAction = effAction + (6 + bonus - 1) * 12
    end
    if effAction then
        local at = GetActionInfo(effAction)
        if at == nil then
            self:SetAttribute("type", "click")
        else
            self:SetAttribute("type", "action")
        end
    else
        self:SetAttribute("type", "click")
    end
]]

local BAR_SWAP_OAC = [[
    if name ~= "action" and name ~= "pressandholdaction" then return end
    if not self:GetAttribute("ezs-secure") then return end
]] .. BAR_SWAP_RESOLVE

local BAR_SWAP_ONCLICK = [[
    if not self:GetAttribute("ezs-secure") then return end
]] .. BAR_SWAP_RESOLVE

local function ensureSecureManager()
    if SHBT then return SHBT end
    SHBT = CreateFrame("Frame", "EzSeqSecureManager", nil, "SecureHandlerBaseTemplate,SecureFrameTemplate")
    bindOwner = CreateFrame("Frame", "EzSeqBindOwner", UIParent)
    return SHBT
end

local function isBonusPaged(btn)
    local name = btn and btn.GetName and btn:GetName()
    local n = name and tonumber(name:match("^ActionButton(%d+)$"))
    return n ~= nil and n <= 12 and btn.SetShowGridInsecure == nil
end

local function getBlizzardBarCommand(buttonName)
    if type(buttonName) ~= "string" then return nil end
    local prefix, num = buttonName:match("^(.-)(%d+)$")
    local cmd = prefix and BLIZZARD_BAR_COMMANDS[prefix]
    return cmd and (cmd .. num) or nil
end

local function getEffectiveSlot(btn)
    if not btn or btn._ezsDedicated then return nil end
    local attrAction = tonumber(btn:GetAttribute("action"))
    if attrAction and attrAction > 0 then return attrAction end
    if type(btn.action) == "number" and btn.action > 0 then return btn.action end
    local id = btn.GetID and btn:GetID() or 0
    if id > 0 then
        local page = tonumber(btn:GetAttribute("actionpage")) or 1
        return id + (page - 1) * 12
    end
    return nil
end

local function slotHasForeignAction(btn)
    if not btn or btn._ezsDedicated then return false end
    local slot = getEffectiveSlot(btn)
    if not slot or not GetActionInfo then return false end
    local actionType = GetActionInfo(slot)
    return actionType ~= nil
end

local function isOverrideShowing(btn)
    if not btn then return false end
    if btn._ezsDedicated then
        return btn:GetAttribute("ezs-seq") ~= nil
    end
    if not btn:GetAttribute("ezs-seq") then return false end
    if btn:GetAttribute("type") ~= "click" then return false end
    return not slotHasForeignAction(btn)
end

local function formatButtonLabel(buttonName)
    if type(buttonName) ~= "string" then return "Slot" end
    local ezIdx = buttonName:match("^EzSeqButton(%d+)$")
    if ezIdx then return "EzSeq #" .. ezIdx end
    local abIdx = buttonName:match("^ActionButton(%d+)$")
    if abIdx then return "Bar 1 #" .. abIdx end
    local blIdx = buttonName:match("^MultiBarBottomLeftButton(%d+)$")
    if blIdx then return "Bar 2 #" .. blIdx end
    local brIdx = buttonName:match("^MultiBarBottomRightButton(%d+)$")
    if brIdx then return "Bar 3 #" .. brIdx end
    local rIdx = buttonName:match("^MultiBarRightButton(%d+)$")
    if rIdx then return "Bar 4 #" .. rIdx end
    local lIdx = buttonName:match("^MultiBarLeftButton(%d+)$")
    if lIdx then return "Bar 5 #" .. lIdx end
    local mIdx, sIdx = buttonName:match("^MultiBar(%d+)Button(%d+)$")
    if mIdx and sIdx then return "Bar " .. mIdx .. " #" .. sIdx end
    return buttonName
end

local function getHotkeyForButton(buttonName)
    if not GetBindingKey then return nil end
    local ezIdx = buttonName:match("^EzSeqButton(%d+)$")
    local cmd = ezIdx and ("CLICK " .. buttonName .. ":LeftButton") or getBlizzardBarCommand(buttonName)
    if not cmd then
        local btn = _G[buttonName]
        if btn then
            cmd = (btn.GetAttribute and btn:GetAttribute("commandName")) or btn.commandName
        end
    end
    if not cmd then return nil end
    local key = GetBindingKey(cmd)
    if not key or key == "" then return nil end
    return (GetBindingText and GetBindingText(key)) or key
end

function EZS:GetBindingsSummaryForSequence(seqId)
    if not seqId or not self.charDb then return "Not bound" end
    local parts = {}
    for i = 1, EZS.DEDICATED_SLOTS do
        if self.charDb.dedicatedSlots[i] == seqId then
            local bName = "EzSeqButton" .. i
            local hk = getHotkeyForButton(bName)
            parts[#parts + 1] = "EzSeq #" .. i .. (hk and (" [" .. hk .. "]") or "")
        end
    end
    for bName, sid in pairs(self.charDb.slotOverrides) do
        if sid == seqId then
            local hk = getHotkeyForButton(bName)
            parts[#parts + 1] = formatButtonLabel(bName) .. (hk and (" [" .. hk .. "]") or "")
        end
    end
    if #parts == 0 then return "Not bound (drag icon or Assign Slot)" end
    table.sort(parts)
    return table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- Live Visuals (Icon, Cooldown, Count, Usability, Range, Glow, Badge, Tooltip)
---------------------------------------------------------------------------
local function getOrCreateVisuals(btn)
    local v = buttonVisuals[btn]
    if v then return v end
    local badge = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    badge:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
    badge:SetText("|cFF33D1FFEz|r")
    local f, _, fl = badge:GetFont()
    if f then badge:SetFont(f, 9, fl or "OUTLINE") end
    v = { badge = badge, alert = nil, spellID = nil, glowing = false }
    buttonVisuals[btn] = v
    return v
end

local function getOrCreateAlertFrame(btn, v)
    if v.alert ~= nil then
        return v.alert or nil
    end
    local ok, alert = pcall(CreateFrame, "Frame", nil, btn, "ActionButtonSpellAlertTemplate")
    if ok and alert then
        local w, h = btn:GetWidth() or 36, btn:GetHeight() or 36
        alert:SetSize(w * 1.4, h * 1.4)
        alert:SetPoint("CENTER", btn, "CENTER", 0, 0)
        alert:Hide()
        v.alert = alert
        return alert
    end
    v.alert = false
    return nil
end

local function applySpellCooldown(btn, spellID)
    local cd = btn.cooldown
    if not (cd and cd.Clear and cd.SetCooldown) then return end
    if not spellID then
        cd:Clear()
        return
    end
    if C_Spell and C_Spell.GetSpellCooldownDuration and cd.SetCooldownFromDurationObject then
        local ok, durObj = pcall(C_Spell.GetSpellCooldownDuration, spellID)
        if ok and durObj then
            cd:SetCooldownFromDurationObject(durObj)
            return
        end
    end
    if C_Spell and C_Spell.GetSpellCooldown then
        local ok, info = pcall(C_Spell.GetSpellCooldown, spellID)
        if ok and info and not EZS.isSecret(info.startTime) and not EZS.isSecret(info.duration) then
            if info.startTime and info.duration and info.duration > 0 then
                cd:SetCooldown(info.startTime, info.duration, info.modRate or 1)
                return
            end
        end
    end
    cd:Clear()
end

local function applySpellCount(btn, spellID)
    local bName = btn.GetName and btn:GetName()
    local countText = btn.Count or (bName and _G[bName .. "Count"])
    if not (countText and countText.SetText) then return end
    if not spellID then
        countText:SetText("")
        return
    end
    if C_Spell and C_Spell.GetSpellDisplayCount then
        local ok, txt = pcall(C_Spell.GetSpellDisplayCount, spellID)
        if ok and txt ~= nil then
            countText:SetText(txt)
            return
        end
    end
    if C_Spell and C_Spell.GetSpellCastCount then
        local ok, cnt = pcall(C_Spell.GetSpellCastCount, spellID)
        if ok and type(cnt) == "number" and not EZS.isSecret(cnt) and cnt > 0 then
            countText:SetText(tostring(cnt))
            return
        end
    end
    if C_Spell and C_Spell.GetSpellCharges then
        local ok, ch = pcall(C_Spell.GetSpellCharges, spellID)
        if ok and ch and not EZS.isSecret(ch.maxCharges) and ch.maxCharges and ch.maxCharges > 1 then
            countText:SetText(tostring(ch.currentCharges or 0))
            return
        end
    end
    countText:SetText("")
end

local function applyUsabilityTint(btn, icon, spellID)
    if not (icon and icon.SetVertexColor) then return end
    if not spellID or not (C_Spell and C_Spell.IsSpellUsable) then
        icon:SetVertexColor(1, 1, 1)
        return
    end
    local ok, usable, noMana = pcall(C_Spell.IsSpellUsable, spellID)
    if not ok or EZS.isSecret(usable) or EZS.isSecret(noMana) then
        return
    end
    if usable then
        icon:SetVertexColor(1, 1, 1)
    elseif noMana then
        icon:SetVertexColor(0.5, 0.5, 1)
    else
        icon:SetVertexColor(0.4, 0.4, 0.4)
    end
end

local function applyRangeIndicator(btn, spellID)
    if not (btn.HotKey and spellID and C_Spell and C_Spell.IsSpellInRange) then return end
    local ok, inRange = pcall(C_Spell.IsSpellInRange, spellID, "target")
    if not ok or EZS.isSecret(inRange) then return end
    local updateRange = _G["ActionButton_UpdateRangeIndicator"]
    if updateRange then
        pcall(updateRange, btn, inRange ~= nil, inRange)
    elseif btn.HotKey.SetVertexColor then
        if inRange == false then
            btn.HotKey:SetVertexColor(1.0, 0.1, 0.1)
        else
            btn.HotKey:SetVertexColor(0.8, 0.8, 0.8)
        end
    end
end

local function applyProcGlow(btn, v, spellID)
    local overlay = _G.C_SpellActivationOverlay
    if not (overlay and overlay.IsSpellOverlayed) then return end
    local lit = false
    if spellID then
        local ok, res = pcall(overlay.IsSpellOverlayed, spellID)
        if not ok or EZS.isSecret(res) then return end
        lit = res and true or false
    end
    if lit == v.glowing then return end
    v.glowing = lit
    local alert = getOrCreateAlertFrame(btn, v)
    if not alert then return end
    if lit then
        alert:Show()
        if alert.ProcStartAnim then alert.ProcStartAnim:Play() end
    else
        alert:Hide()
        if alert.ProcStartAnim then alert.ProcStartAnim:Stop() end
    end
end

local function updateButtonVisual(btn)
    if not btn or not btn.GetAttribute then return end
    local v = getOrCreateVisuals(btn)
    local seqId = btn:GetAttribute("ezs-seq")
    local showWm = EZS.db and EZS.db.settings.showWatermark ~= false
    v.badge:SetShown(seqId ~= nil and showWm and isOverrideShowing(btn))

    if not seqId then
        v.spellID = nil
        if btn._ezsDedicated then
            local bName = btn.GetName and btn:GetName()
            local icon = btn.icon or (bName and _G[bName .. "Icon"])
            if icon then
                icon:SetTexture(nil)
                icon:Hide()
            end
            applySpellCooldown(btn, nil)
            applySpellCount(btn, nil)
            applyProcGlow(btn, v, nil)
        end
        return
    end

    if not isOverrideShowing(btn) then return end

    local action = EZS:GetDisplayActionForSequence(seqId)
    local bName = btn.GetName and btn:GetName()
    local icon = btn.icon or (bName and _G[bName .. "Icon"])
    if icon then
        icon:SetTexture(action.iconID or EZS.FALLBACK_ICON)
        icon:Show()
        applyUsabilityTint(btn, icon, action.spellID)
    end
    v.spellID = action.spellID
    applySpellCooldown(btn, action.spellID)
    applySpellCount(btn, action.spellID)
    applyProcGlow(btn, v, action.spellID)
end

local function showButtonTooltip(btn)
    if not (GameTooltip and btn and btn.GetAttribute) then return end
    local seqId = btn:GetAttribute("ezs-seq")
    if not seqId then
        if btn._ezsDedicated then
            GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
            GameTooltip:SetText("|cFF33D1FFEzSequencer|r Slot " .. tostring(btn._ezsSlotIndex or ""), 1, 1, 1, 1)
            GameTooltip:AddLine("Drag a sequence here or Right-Click to assign.\nBind its key in WoW Key Bindings under EzSequencer.", 1, 1, 1, true)
            GameTooltip:Show()
        end
        return
    end
    if not isOverrideShowing(btn) then return end
    local seq = EZS:GetSequence(seqId)
    local action = EZS:GetDisplayActionForSequence(seqId)
    GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
    if action.spellID and GameTooltip.SetSpellByID then
        GameTooltip:SetSpellByID(action.spellID)
        local rankText = action.subtext or EZS:GetSpellSubtext(action.spellID)
        local rightLine = _G["GameTooltipTextRight1"]
        if rankText and rightLine and (not rightLine:GetText() or rightLine:GetText() == "") then
            rightLine:SetText(rankText)
            rightLine:SetTextColor(0.6, 0.6, 0.6)
            rightLine:Show()
        end
        if seq then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cFF33D1FFEzSequencer:|r " .. seq.name .. (action.isOverlay and " [Overlay]" or ""), 0.85, 0.85, 0.85)
        end
    else
        GameTooltip:SetText(seq and seq.name or "EzSequencer", 0.2, 0.82, 1.0)
        if action.name and action.name ~= "" then
            GameTooltip:AddLine("Next: " .. action.name, 1, 1, 1)
        end
    end
    GameTooltip:Show()
end

function EZS:RefreshVisualsForSequence(seqId)
    for i = 1, #dedicatedButtons do
        local btn = dedicatedButtons[i]
        if btn and btn:GetAttribute("ezs-seq") == seqId then
            updateButtonVisual(btn)
        end
    end
    for bName, sid in pairs(activeOverrides) do
        if sid == seqId then
            local btn = _G[bName]
            if btn then updateButtonVisual(btn) end
        end
    end
end

function EZS:RefreshAllVisuals()
    for i = 1, #dedicatedButtons do
        updateButtonVisual(dedicatedButtons[i])
    end
    for bName in pairs(activeOverrides) do
        local btn = _G[bName]
        if btn then updateButtonVisual(btn) end
    end
end

---------------------------------------------------------------------------
-- Key proxy routing (Blizzard / Dominos / Ellesmere keybind forwarding)
---------------------------------------------------------------------------
local function getRoutedCommand(buttonName)
    local btn = _G[buttonName]
    if not btn then return nil end
    local from = routedButtons[buttonName]
    if type(from) == "string" then return from end
    if from == true then return btn.GetAttribute and btn:GetAttribute("commandName") end
    return btn.commandName
end

local function ensureKeyProxy(buttonName)
    local proxyName = "EzSeqKeyProxy_" .. buttonName
    local proxy = _G[proxyName]
    if not proxy then
        proxy = CreateFrame("Button", proxyName, nil, "SecureActionButtonTemplate")
        proxy:RegisterForClicks("AnyUp", "AnyDown")
        proxy:SetAttribute("type", "click")
    end
    proxy:SetAttribute("clickbutton", _G[buttonName])
    return proxyName
end

local function rerouteAllKeys()
    if not bindOwner or (InCombatLockdown and InCombatLockdown()) then return end
    local wanted, changed = {}, false
    for bName in pairs(routedButtons) do
        local cmd = getRoutedCommand(bName)
        if cmd and GetBindingKey then
            local target = (type(routedButtons[bName]) == "string") and ensureKeyProxy(bName) or bName
            local k1, k2 = GetBindingKey(cmd)
            if k1 then wanted[k1] = target end
            if k2 then wanted[k2] = target end
        end
    end
    for k, t in pairs(wanted) do
        if routedKeys[k] ~= t then changed = true break end
    end
    if not changed then
        for k in pairs(routedKeys) do
            if wanted[k] == nil then changed = true break end
        end
    end
    if not changed then return end
    if ClearOverrideBindings then ClearOverrideBindings(bindOwner) end
    routedKeys = {}
    if SetOverrideBindingClick then
        for k, t in pairs(wanted) do
            SetOverrideBindingClick(bindOwner, true, k, t)
            routedKeys[k] = t
        end
    end
end

---------------------------------------------------------------------------
-- Compact Flat Slot Context Menu (no legacy UIDropDownMenuTemplate)
---------------------------------------------------------------------------
local function hideSlotMenu()
    if slotContextMenu then slotContextMenu:Hide() end
end

local function createFlatMenuRow(parent, width, text, colorHex, onClick)
    local b = CreateFrame("Button", nil, parent, BACKDROP_TEMPLATE)
    b:SetSize(width, 20)
    if b.SetBackdrop then
        b:SetBackdrop({ bgFile = "Interface\\ChatFrame\\ChatFrameBackground" })
        b:SetBackdropColor(0.14, 0.16, 0.20, 0.95)
    end
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", 6, 0)
    fs:SetPoint("RIGHT", -6, 0)
    fs:SetJustifyH("LEFT")
    fs:SetText((colorHex and ("|cFF" .. colorHex) or "|cFFFFFFFF") .. text .. "|r")
    b:SetScript("OnEnter", function(self)
        if self.SetBackdropColor then self:SetBackdropColor(0.24, 0.34, 0.48, 1) end
    end)
    b:SetScript("OnLeave", function(self)
        if self.SetBackdropColor then self:SetBackdropColor(0.14, 0.16, 0.20, 0.95) end
    end)
    b:SetScript("OnClick", function()
        EZS.PlayClick()
        hideSlotMenu()
        if onClick then onClick() end
    end)
    return b
end

local function openSlotContextMenu(anchorBtn)
    if InCombatLockdown and InCombatLockdown() then
        EZS:Print("Cannot change sequence bindings during combat.")
        return
    end
    if not slotContextMenu then
        slotContextMenu = CreateFrame("Frame", "EzSeqSlotMenu", UIParent, BACKDROP_TEMPLATE)
        slotContextMenu:SetFrameStrata("DIALOG")
        slotContextMenu:EnableMouse(true)
        if slotContextMenu.SetBackdrop then
            slotContextMenu:SetBackdrop({
                bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
                edgeFile = "Interface\\ChatFrame\\ChatFrameBackground",
                edgeSize = 1,
                insets = { left = 1, right = 1, top = 1, bottom = 1 },
            })
            slotContextMenu:SetBackdropColor(0.08, 0.09, 0.12, 0.98)
            slotContextMenu:SetBackdropBorderColor(0.25, 0.65, 0.85, 0.9)
        end
        slotContextMenu:SetScript("OnHide", function(self)
            if self._rows then
                for i = 1, #self._rows do self._rows[i]:Hide() end
            end
        end)
        slotContextMenu:Hide()
    end

    if slotContextMenu._rows then
        for i = 1, #slotContextMenu._rows do slotContextMenu._rows[i]:Hide() end
    end
    slotContextMenu._rows = {}

    local bName = anchorBtn:GetName()
    local curSeqId = anchorBtn:GetAttribute("ezs-seq")
    local width = 188
    local items = {}

    if curSeqId then
        items[#items + 1] = {
            text = "Open in EzSequencer",
            color = "33D1FF",
            fn = function()
                if EZS.OpenUIWithSequence then EZS:OpenUIWithSequence(curSeqId) end
            end,
        }
        items[#items + 1] = {
            text = "Clear Slot",
            color = "FF6666",
            fn = function()
                if anchorBtn._ezsDedicated then
                    EZS:AssignToDedicatedSlot(anchorBtn._ezsSlotIndex, nil)
                else
                    EZS:ClearButtonOverride(bName)
                end
            end,
        }
    end

    local seqs = EZS:ListSequencesForPlayer(false)
    for i = 1, #seqs do
        local sq = seqs[i]
        items[#items + 1] = {
            text = (curSeqId == sq.id and "* " or "") .. sq.name,
            color = EZS:GetClassColorHex(sq.classID),
            fn = function()
                if anchorBtn._ezsDedicated then
                    EZS:AssignToDedicatedSlot(anchorBtn._ezsSlotIndex, sq.id)
                else
                    EZS:AssignToActionButton(bName, sq.id)
                end
            end,
        }
    end
    if #items == 0 then
        items[#items + 1] = {
            text = "Create a sequence...",
            color = "FFD100",
            fn = function()
                if EZS.ToggleUI then EZS:ToggleUI(true) end
            end,
        }
    end

    local y = 6
    for i = 1, #items do
        local row = createFlatMenuRow(slotContextMenu, width - 12, items[i].text, items[i].color, items[i].fn)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", slotContextMenu, "TOPLEFT", 6, -y)
        row:Show()
        slotContextMenu._rows[#slotContextMenu._rows + 1] = row
        y = y + 22
    end

    slotContextMenu:SetSize(width, y + 4)
    slotContextMenu:ClearAllPoints()
    slotContextMenu:SetPoint("BOTTOMLEFT", anchorBtn, "TOPLEFT", 0, 4)
    slotContextMenu:Show()
end

---------------------------------------------------------------------------
-- Dedicated Bindings.xml Bar (EzSeqButton1–12)
---------------------------------------------------------------------------
local function updateDedicatedHotKeys()
    local show = true
    for i = 1, #dedicatedButtons do
        local btn = dedicatedButtons[i]
        if btn.HotKey then
            local hk = getHotkeyForButton(btn:GetName())
            btn.HotKey:SetText(show and (hk or "") or "")
            btn.HotKey:SetShown(show and hk ~= nil)
        end
    end
end

local function dedicatedBarAlpha()
    if not EZS.db then return 0 end
    local s = EZS.db.settings
    if not s.showDedicatedBar then return 0 end
    local vis = s.barVisibility or "SHOW"
    if vis == "SHOW" then return 1 end
    if vis == "INCOMBAT" then return inCombat and 1 or 0 end
    if vis == "MOUSEOVER" then
        return (dedicatedBar and dedicatedBar:IsMouseOver()) and 1 or 0
    end
    return 0
end

local function applyDedicatedBarLayout()
    if not dedicatedBar or not EZS.db or (InCombatLockdown and InCombatLockdown()) then return end
    local s = EZS.db.settings
    local count = math.max(1, math.min(EZS.DEDICATED_SLOTS, tonumber(s.barSlotsCount) or 6))
    local cols = math.max(1, math.min(count, tonumber(s.barCols) or count))
    local rows = math.ceil(count / cols)
    local btnSize = 36
    local spacing = 4
    local pad = 4

    dedicatedBar:SetScale(math.max(0.6, math.min(1.8, tonumber(s.barScale) or 1.0)))
    dedicatedBar:SetSize(cols * btnSize + (cols - 1) * spacing + pad * 2, rows * btnSize + (rows - 1) * spacing + pad * 2)
    dedicatedBar:ClearAllPoints()
    local pt = s.barPoint
    if type(pt) == "table" and pt[1] and pt[2] then
        dedicatedBar:SetPoint(pt[1], UIParent, pt[2], pt[3] or 0, pt[4] or 190)
    else
        dedicatedBar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 190)
    end

    local vis = s.barVisibility or "SHOW"
    local enableMouse = (s.showDedicatedBar == true) and (vis ~= "HIDE")

    for i = 1, EZS.DEDICATED_SLOTS do
        local btn = dedicatedButtons[i]
        local col = (i - 1) % cols
        local row = math.floor((i - 1) / cols)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", dedicatedBar, "TOPLEFT", pad + col * (btnSize + spacing), -(pad + row * (btnSize + spacing)))
        btn:SetShown(i <= count)
        btn:EnableMouse(enableMouse)
    end

    dedicatedBar:SetAlpha(dedicatedBarAlpha())
    dedicatedBar:Show() -- always Shown so Bindings.xml keys remain active even at alpha 0
    updateDedicatedHotKeys()
end

local function createDedicatedBar()
    if dedicatedBar then return end
    ensureSecureManager()

    dedicatedBar = CreateFrame("Frame", "EzSeqBarFrame", UIParent, BACKDROP_TEMPLATE)
    dedicatedBar:SetClampedToScreen(true)
    dedicatedBar:SetMovable(true)
    dedicatedBar:EnableMouse(true)
    dedicatedBar:RegisterForDrag("LeftButton")
    if dedicatedBar.SetBackdrop then
        dedicatedBar:SetBackdrop({
            bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
            edgeFile = "Interface\\ChatFrame\\ChatFrameBackground",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        dedicatedBar:SetBackdropColor(0.06, 0.07, 0.10, 0.55)
        dedicatedBar:SetBackdropBorderColor(0.20, 0.25, 0.32, 0.80)
    end
    dedicatedBar:SetScript("OnDragStart", function(self)
        if not (InCombatLockdown and InCombatLockdown()) and EZS.db and EZS.db.settings.showDedicatedBar then
            self:StartMoving()
        end
    end)
    dedicatedBar:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint(1)
        if p and rp and EZS.db then
            EZS.db.settings.barPoint = { p, rp, x or 0, y or 0 }
        end
    end)

    local elapsed = 0
    dedicatedBar:SetScript("OnUpdate", function(self, delta)
        elapsed = elapsed + delta
        if elapsed < 0.1 then return end
        elapsed = 0
        if EZS.db and EZS.db.settings.showDedicatedBar and EZS.db.settings.barVisibility == "MOUSEOVER" then
            self:SetAlpha(dedicatedBarAlpha())
        end
    end)

    for i = 1, EZS.DEDICATED_SLOTS do
        local btnName = "EzSeqButton" .. i
        -- SecureActionButtonTemplate MUST come last so ActionButtonTemplate does not overwrite OnClick.
        local btn = CreateFrame("CheckButton", btnName, dedicatedBar, "ActionButtonTemplate, SecureActionButtonTemplate")
        btn._ezsDedicated = true
        btn._ezsSlotIndex = i
        btn:RegisterForClicks("AnyUp", "AnyDown")
        btn:SetAttribute("type2", "")
        btn:SetAttribute("type", "click")

        local qkbMixin = _G["QuickKeybindButtonTemplateMixin"]
        if qkbMixin and _G["KeybindFrames_InQuickKeybindMode"] then
            Mixin(btn, qkbMixin)
            btn.commandName = "CLICK " .. btnName .. ":LeftButton"
            local hl = btn:CreateTexture(nil, "OVERLAY")
            hl:SetAllPoints()
            if hl.SetAtlas then
                hl:SetAtlas("UI-HUD-ActionBar-IconFrame-Mouseover")
            else
                hl:SetColorTexture(0.2, 0.7, 1.0, 0.35)
            end
            hl:SetBlendMode("ADD")
            hl:SetAlpha(0.4)
            hl:Hide()
            btn.QuickKeybindHighlightTexture = hl
            btn:HookScript("OnEnter", btn.QuickKeybindButtonOnEnter)
            btn:HookScript("OnLeave", btn.QuickKeybindButtonOnLeave)
        end

        btn:HookScript("OnClick", function(self, mouseBtn)
            if mouseBtn == "RightButton" then
                openSlotContextMenu(self)
            end
        end)
        btn:HookScript("OnEnter", showButtonTooltip)
        btn:HookScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)

        dedicatedButtons[i] = btn
    end
end

function EZS:AssignToDedicatedSlot(slotIndex, seqId)
    slotIndex = tonumber(slotIndex)
    if not slotIndex or slotIndex < 1 or slotIndex > EZS.DEDICATED_SLOTS then return false end
    if InCombatLockdown and InCombatLockdown() then
        self:Print("Cannot assign sequences in combat.")
        return false
    end
    createDedicatedBar()
    ensureSecureManager()

    local btn = dedicatedButtons[slotIndex]
    if not btn then return false end

    if seqId then
        local seq = self:GetSequence(seqId)
        if not seq or not self:IsSequenceForPlayer(seq) then
            self:Print("Only sequences for this class (or Global) can be assigned.")
            return false
        end
        local exec = self.executors[seqId] or self:CreateOrUpdateExecutor(seq)
        if not exec then return false end
        self.charDb.dedicatedSlots[slotIndex] = seqId
        btn:SetAttribute("ezs-seq", seqId)
        -- Real frame object must be set on clickbutton outside restricted snippets.
        btn:SetAttribute("clickbutton", exec)
        SHBT:SetFrameRef("targetBtn", btn)
        SHBT:Execute([[
            local b = self:GetFrameRef("targetBtn")
            if b then b:SetAttribute("type", "click") end
        ]])
    else
        self.charDb.dedicatedSlots[slotIndex] = nil
        btn:SetAttribute("ezs-seq", nil)
        btn:SetAttribute("clickbutton", nil)
        SHBT:SetFrameRef("targetBtn", btn)
        SHBT:Execute([[
            local b = self:GetFrameRef("targetBtn")
            if b then b:SetAttribute("type", "click") end
        ]])
    end

    updateButtonVisual(btn)
    self:Fire("BINDINGS_CHANGED")
    return true
end

function EZS:SetDedicatedBarShown(shown)
    if not self.db then return end
    self.db.settings.showDedicatedBar = shown and true or false
    if dedicatedBar then
        dedicatedBar:SetAlpha(dedicatedBarAlpha())
        if not (InCombatLockdown and InCombatLockdown()) then
            applyDedicatedBarLayout()
        end
    end
    self:Fire("BINDINGS_CHANGED")
end

function EZS:ToggleDedicatedBar()
    if not self.db then return end
    self:SetDedicatedBarShown(not self.db.settings.showDedicatedBar)
    self:Print("Dedicated bar: " .. (self.db.settings.showDedicatedBar and "Shown" or "Hidden (keybinds still active)"))
end

---------------------------------------------------------------------------
-- Existing Action Bar Overrides (Blizzard / Dominos / LibActionButton)
---------------------------------------------------------------------------
local function setShowGridSecure(btn, show)
    if not btn or (InCombatLockdown and InCombatLockdown()) then return end
    if btn.SetShowGridInsecure then
        btn:SetShowGridInsecure(show and true or false, SHOWGRID_BIT, true)
        return
    end
    if btn.GetShowGrid and btn.bar and btn.bar.UpdateShownButtons then
        SHBT:SetFrameRef("gridBtn", btn)
        if show then
            SHBT:Execute([[
                local b = self:GetFrameRef("gridBtn")
                if not b then return end
                local g = b:GetAttribute("showgrid") or 0
                if math.floor(g / 262144) % 2 == 0 then b:SetAttribute("showgrid", g + 262144) end
                b:Show()
            ]])
        else
            SHBT:Execute([[
                local b = self:GetFrameRef("gridBtn")
                if not b then return end
                local g = b:GetAttribute("showgrid") or 0
                if math.floor(g / 262144) % 2 == 1 then b:SetAttribute("showgrid", g - 262144) end
            ]])
        end
    end
end

function EZS:AssignToActionButton(buttonName, seqId)
    if InCombatLockdown and InCombatLockdown() then
        self:Print("Cannot override action buttons in combat.")
        return false
    end
    if type(buttonName) ~= "string" then return false end
    local ezIdx = buttonName:match("^EzSeqButton(%d+)$")
    if ezIdx then
        return self:AssignToDedicatedSlot(tonumber(ezIdx), seqId)
    end
    local btn = _G[buttonName]
    if not btn then
        self:Print("Action button '" .. buttonName .. "' not found.")
        return false
    end
    if not seqId then
        return self:ClearButtonOverride(buttonName)
    end
    local seq = self:GetSequence(seqId)
    if not seq or not self:IsSequenceForPlayer(seq) then
        self:Print("Only sequences for this class (or Global) can be assigned.")
        return false
    end
    if not activeOverrides[buttonName] and slotHasForeignAction(btn) then
        self:Print("That action slot already holds a spell or item. Empty it first.")
        return false
    end

    local exec = self.executors[seqId] or self:CreateOrUpdateExecutor(seq)
    if not exec then return false end
    ensureSecureManager()

    self.charDb.slotOverrides[buttonName] = seqId
    activeOverrides[buttonName] = seqId

    btn:SetAttribute("ezs-seq", seqId)
    -- Real frame reference set outside restricted Lua (WoW clickbutton requirement).
    btn:SetAttribute("clickbutton", exec)

    if not wrappedButtons[buttonName] then
        wrappedButtons[buttonName] = true
        SHBT:WrapScript(btn, "OnClick", BAR_SWAP_ONCLICK)
        SHBT:WrapScript(btn, "OnAttributeChanged", BAR_SWAP_OAC)
        btn:HookScript("OnClick", function(self, mouseBtn)
            if mouseBtn == "RightButton" and IsAltKeyDown and IsAltKeyDown() and self:GetAttribute("ezs-seq") then
                openSlotContextMenu(self)
            end
        end)
        btn:HookScript("OnEnter", function(self)
            if self:GetAttribute("ezs-seq") and isOverrideShowing(self) then
                showButtonTooltip(self)
            end
        end)
        btn:HookScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
    end

    SHBT:SetFrameRef("targetBtn", btn)
    SHBT:Execute([[
        local b = self:GetFrameRef("targetBtn")
        if not b then return end
        b:SetAttribute("ezs-secure", true)
        b:SetAttribute("type", "click")
    ]] .. (isBonusPaged(btn) and [[
        b:SetAttribute("ezs-bonus-paged", true)
    ]] or ""))

    setShowGridSecure(btn, true)

    local blizzCmd = getBlizzardBarCommand(buttonName)
    if blizzCmd then
        routedButtons[buttonName] = blizzCmd
    elseif btn.SetShowGridInsecure ~= nil then
        routedButtons[buttonName] = true
    elseif btn.commandName then
        routedButtons[buttonName] = false
    end
    rerouteAllKeys()

    updateButtonVisual(btn)
    self:Fire("BINDINGS_CHANGED")
    return true
end

function EZS:ClearButtonOverride(buttonName)
    if InCombatLockdown and InCombatLockdown() then
        self:Print("Cannot clear overrides in combat.")
        return false
    end
    local ezIdx = type(buttonName) == "string" and buttonName:match("^EzSeqButton(%d+)$")
    if ezIdx then
        return self:AssignToDedicatedSlot(tonumber(ezIdx), nil)
    end
    local btn = buttonName and _G[buttonName]
    if self.charDb and self.charDb.slotOverrides then
        self.charDb.slotOverrides[buttonName] = nil
    end
    activeOverrides[buttonName] = nil
    routedButtons[buttonName] = nil
    if btn then
        btn:SetAttribute("ezs-seq", nil)
        btn:SetAttribute("clickbutton", nil)
        if SHBT then
            SHBT:SetFrameRef("targetBtn", btn)
            SHBT:Execute([[
                local b = self:GetFrameRef("targetBtn")
                if not b then return end
                b:SetAttribute("ezs-secure", nil)
                b:SetAttribute("ezs-bonus-paged", nil)
                b:SetAttribute("type", "action")
            ]])
        end
        setShowGridSecure(btn, false)
        updateButtonVisual(btn)
    end
    rerouteAllKeys()
    self:Fire("BINDINGS_CHANGED")
    return true
end

function EZS:UnbindSequenceEverywhere(seqId)
    if not self.charDb then return end
    for i = 1, EZS.DEDICATED_SLOTS do
        if self.charDb.dedicatedSlots[i] == seqId then
            self:AssignToDedicatedSlot(i, nil)
        end
    end
    local toClear = {}
    for bName, sid in pairs(self.charDb.slotOverrides) do
        if sid == seqId then
            toClear[#toClear + 1] = bName
        end
    end
    for i = 1, #toClear do
        self:ClearButtonOverride(toClear[i])
    end
end

---------------------------------------------------------------------------
-- Drag-and-Drop Sequence onto Any Action Bar Button
---------------------------------------------------------------------------
local dragState = nil
local dragIconFrame = nil
local dragHighlight = nil

local function collectTargetButtons()
    local list = {}
    for i = 1, #dedicatedButtons do
        if dedicatedButtons[i] and dedicatedButtons[i]:IsVisible() then
            list[#list + 1] = dedicatedButtons[i]
        end
    end
    for _, prefix in ipairs(BLIZZARD_BAR_PREFIXES) do
        for i = 1, 12 do
            local btn = _G[prefix .. i]
            if btn and btn.IsVisible and btn:IsVisible() then
                list[#list + 1] = btn
            end
        end
    end
    return list
end

local function targetUnderMouse(candidates)
    for i = 1, #candidates do
        local b = candidates[i]
        if b and b.IsMouseOver and b:IsMouseOver() then
            return b
        end
    end
    return nil
end

local function endSequenceDrag()
    dragState = nil
    if dragIconFrame then
        dragIconFrame:UnregisterAllEvents()
        dragIconFrame:Hide()
    end
    if dragHighlight then
        dragHighlight:Hide()
    end
end

local function finishSequenceDrag()
    if not dragState then return end
    local seqId = dragState.seqId
    local target = targetUnderMouse(dragState.candidates)
    endSequenceDrag()
    if not target or (InCombatLockdown and InCombatLockdown()) then return end
    local bName = target:GetName()
    if bName then
        local ok = EZS:AssignToActionButton(bName, seqId)
        if ok then
            local seq = EZS:GetSequence(seqId)
            EZS:Print("Assigned '" .. (seq and seq.name or seqId) .. "' to " .. formatButtonLabel(bName) .. ".")
        end
    end
end

function EZS:BeginSequenceDrag(seqId)
    if InCombatLockdown and InCombatLockdown() then
        self:Print("Cannot drag sequences onto action bars in combat.")
        return false
    end
    local seq = self:GetSequence(seqId)
    if not seq or not self:IsSequenceForPlayer(seq) then
        self:Print("Save a sequence for this class (or Global) before dragging.")
        return false
    end

    if not dragIconFrame then
        dragIconFrame = CreateFrame("Frame", "EzSeqDragIcon", UIParent)
        dragIconFrame:SetSize(32, 32)
        dragIconFrame:SetFrameStrata("TOOLTIP")
        local tex = dragIconFrame:CreateTexture(nil, "ARTWORK")
        tex:SetAllPoints()
        dragIconFrame.tex = tex
        dragIconFrame:SetScript("OnUpdate", function(self)
            if not dragState or not GetCursorPosition or not UIParent then return end
            local scale = UIParent:GetEffectiveScale() or 1
            local x, y = GetCursorPosition()
            self:ClearAllPoints()
            self:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / scale, y / scale)
            local hovered = targetUnderMouse(dragState.candidates)
            if hovered and dragHighlight then
                dragHighlight:ClearAllPoints()
                dragHighlight:SetAllPoints(hovered)
                dragHighlight:Show()
            elseif dragHighlight then
                dragHighlight:Hide()
            end
        end)
        dragIconFrame:SetScript("OnEvent", function(_, event)
            if event == "PLAYER_REGEN_DISABLED" then
                endSequenceDrag()
            else
                finishSequenceDrag()
            end
        end)
    end

    if not dragHighlight then
        dragHighlight = CreateFrame("Frame", nil, UIParent, BACKDROP_TEMPLATE)
        dragHighlight:SetFrameStrata("HIGH")
        if dragHighlight.SetBackdrop then
            dragHighlight:SetBackdrop({
                edgeFile = "Interface\\ChatFrame\\ChatFrameBackground",
                edgeSize = 2,
            })
            dragHighlight:SetBackdropBorderColor(0.2, 0.85, 1.0, 1)
        end
        dragHighlight:Hide()
    end

    local action = self:GetDisplayActionForSequence(seqId)
    dragIconFrame.tex:SetTexture(action.iconID or EZS.FALLBACK_ICON)
    dragState = {
        seqId = seqId,
        candidates = collectTargetButtons(),
    }
    pcall(dragIconFrame.RegisterEvent, dragIconFrame, "GLOBAL_MOUSE_UP")
    dragIconFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
    dragIconFrame:Show()
    return true
end

---------------------------------------------------------------------------
-- Initialization & Runtime Visual Event Loop
---------------------------------------------------------------------------
local visualLoopFrame

function EZS:InitBars()
    ensureSecureManager()
    createDedicatedBar()
    applyDedicatedBarLayout()

    -- Restore saved dedicated slot bindings
    if self.charDb and self.charDb.dedicatedSlots then
        for i = 1, EZS.DEDICATED_SLOTS do
            local sid = self.charDb.dedicatedSlots[i]
            if sid and self:GetSequence(sid) then
                self:AssignToDedicatedSlot(i, sid)
            end
        end
    end

    -- Restore saved action bar overrides
    if self.charDb and self.charDb.slotOverrides then
        for bName, sid in pairs(self.charDb.slotOverrides) do
            if sid and self:GetSequence(sid) and _G[bName] then
                self:AssignToActionButton(bName, sid)
            end
        end
    end

    if not visualLoopFrame then
        visualLoopFrame = CreateFrame("Frame")
        local sinceRange = 0
        visualLoopFrame:SetScript("OnUpdate", function(_, elapsed)
            sinceRange = sinceRange + elapsed
            if sinceRange < 0.2 then return end
            sinceRange = 0
            for i = 1, #dedicatedButtons do
                local btn = dedicatedButtons[i]
                local v = buttonVisuals[btn]
                if v and v.spellID then applyRangeIndicator(btn, v.spellID) end
            end
            for bName in pairs(activeOverrides) do
                local btn = _G[bName]
                local v = btn and buttonVisuals[btn]
                if v and v.spellID and isOverrideShowing(btn) then
                    applyRangeIndicator(btn, v.spellID)
                end
            end
        end)
    end
end

EZS:On("PLAYER_REGEN_DISABLED", function()
    inCombat = true
    if dedicatedBar then dedicatedBar:SetAlpha(dedicatedBarAlpha()) end
end)

EZS:On("PLAYER_REGEN_ENABLED", function()
    inCombat = false
    if dedicatedBar then applyDedicatedBarLayout() end
    rerouteAllKeys()
end)

EZS:On("PLAYER_ENTERING_WORLD", function()
    if EZS.db and not (InCombatLockdown and InCombatLockdown()) then
        EZS:InitBars()
        rerouteAllKeys()
    end
    EZS:RefreshAllVisuals()
end)

EZS:On("UPDATE_BINDINGS", function()
    updateDedicatedHotKeys()
    rerouteAllKeys()
    EZS:Fire("BINDINGS_CHANGED")
end)

EZS:On("SPELL_UPDATE_COOLDOWN", function() EZS:RefreshAllVisuals() end)
EZS:On("SPELL_UPDATE_USABLE", function() EZS:RefreshAllVisuals() end)
EZS:On("ACTIONBAR_UPDATE_USABLE", function() EZS:RefreshAllVisuals() end)
EZS:On("SPELL_UPDATE_CHARGES", function() EZS:RefreshAllVisuals() end)
EZS:On("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", function() EZS:RefreshAllVisuals() end)
EZS:On("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", function() EZS:RefreshAllVisuals() end)
EZS:On("PLAYER_TARGET_CHANGED", function() EZS:RefreshAllVisuals() end)
