-- EzSequencer: Single-scroll categorized Spell & Item Picker (supports Classic rank pinning).
local _, EZS = ...

local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil

local pickerFrame
local pTitle
local pSearchInput
local pAllRanksChk
local pAllRanksLbl
local pScrollChild
local pickerButtons = {}
local pickerHeaders = {}
local currentMode = "spell"
local onPickCallback = nil

local function applyFlatBackdrop(frame, r, g, b, a, br, bg, bb, ba)
    if frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
            edgeFile = "Interface\\ChatFrame\\ChatFrameBackground",
            tile = false,
            tileSize = 0,
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        frame:SetBackdropColor(r or 0.08, g or 0.09, b or 0.12, a or 0.96)
        frame:SetBackdropBorderColor(br or 0.22, bg or 0.26, bb or 0.34, ba or 1)
    end
end

local function makePickerButton(parent, text, w, h, br, bg, bb)
    local b = CreateFrame("Button", nil, parent, BACKDROP_TEMPLATE)
    b:SetSize(w, h)
    applyFlatBackdrop(b, 0.16, 0.18, 0.22, 1, 0, 0, 0, 1)
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("CENTER", 0, 0)
    fs:SetText(text)
    b._fs = fs
    b:SetScript("OnEnter", function(self)
        if self.SetBackdropColor then self:SetBackdropColor(br or 0.30, bg or 0.34, bb or 0.42, 1) end
    end)
    b:SetScript("OnLeave", function(self)
        if self.SetBackdropColor then self:SetBackdropColor(0.16, 0.18, 0.22, 1) end
    end)
    return b
end

local function stripScrollBar(scrollName)
    local sb = _G[scrollName .. "ScrollBar"]
    if not sb then return end
    local up = _G[scrollName .. "ScrollBarScrollUpButton"]
    local down = _G[scrollName .. "ScrollBarScrollDownButton"]
    if up then up:SetAlpha(0); up:SetSize(1, 1) end
    if down then down:SetAlpha(0); down:SetSize(1, 1) end
    if sb.GetThumbTexture then
        local th = sb:GetThumbTexture()
        if th then
            th:SetColorTexture(0.28, 0.34, 0.44, 0.85)
            th:SetSize(8, 36)
        end
    end
end

local function clearPool()
    for i = 1, #pickerButtons do
        pickerButtons[i]:ClearAllPoints()
        pickerButtons[i]:Hide()
    end
    for i = 1, #pickerHeaders do
        pickerHeaders[i]:ClearAllPoints()
        pickerHeaders[i]:Hide()
    end
end

local function getIconButton(idx)
    local btn = pickerButtons[idx]
    if not btn then
        btn = CreateFrame("Button", nil, pScrollChild)
        btn:SetSize(38, 38)

        local tex = btn:CreateTexture(nil, "BACKGROUND")
        tex:SetAllPoints()
        btn.tex = tex

        local rankTag = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        rankTag:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
        local f, _, fl = rankTag:GetFont()
        if f then rankTag:SetFont(f, 9, fl or "OUTLINE") end
        btn.rankTag = rankTag

        local hl = btn:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
        hl:SetBlendMode("ADD")

        btn:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
        pickerButtons[idx] = btn
    end
    return btn
end

local function getHeader(idx)
    local h = pickerHeaders[idx]
    if not h then
        h = pScrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        pickerHeaders[idx] = h
    end
    h:Show()
    return h
end

local function rebuildPicker()
    if not pickerFrame then return end
    clearPool()

    local filter = string.lower(EZS.Trim(pSearchInput:GetText() or ""))
    local showAllRanks = pAllRanksChk and pAllRanksChk._checked or false
    local cols = 12
    local size = 38
    local pad = 4
    local yOffset = 2
    local btnIdx = 0
    local hdrIdx = 0

    if currentMode == "spell" then
        local sb = EZS:GetSpellBookData()
        for c = 1, #sb.categories do
            local cat = sb.categories[c]
            local entries = {}
            if showAllRanks then
                for i = 1, #cat.spells do
                    local sp = cat.spells[i]
                    if filter == "" or string.find(string.lower(sp.name), filter, 1, true) then
                        entries[#entries + 1] = sp
                    end
                end
            else
                -- Keep highest rank per spell name inside each category
                local bestByName = {}
                local order = {}
                for i = 1, #cat.spells do
                    local sp = cat.spells[i]
                    if filter == "" or string.find(string.lower(sp.name), filter, 1, true) then
                        local prev = bestByName[sp.name]
                        if not prev then
                            bestByName[sp.name] = sp
                            order[#order + 1] = sp.name
                        elseif (sp.rank or 0) >= (prev.rank or 0) then
                            bestByName[sp.name] = sp
                        end
                    end
                end
                for i = 1, #order do
                    entries[#entries + 1] = bestByName[order[i]]
                end
            end

            if #entries > 0 then
                hdrIdx = hdrIdx + 1
                local hdr = getHeader(hdrIdx)
                hdr:ClearAllPoints()
                hdr:SetPoint("TOPLEFT", pScrollChild, "TOPLEFT", 2, -yOffset)
                hdr:SetText("|cFFFFD100" .. cat.name .. "|r")
                yOffset = yOffset + 20

                for j = 1, #entries do
                    local sp = entries[j]
                    btnIdx = btnIdx + 1
                    local btn = getIconButton(btnIdx)
                    btn.tex:SetTexture(sp.iconID or EZS.FALLBACK_ICON)
                    if showAllRanks and sp.rank then
                        btn.rankTag:SetText("|cFF33D1FFR" .. sp.rank .. "|r")
                        btn.rankTag:Show()
                    else
                        btn.rankTag:SetText("")
                        btn.rankTag:Hide()
                    end

                    local col = (j - 1) % cols
                    local row = math.floor((j - 1) / cols)
                    btn:ClearAllPoints()
                    btn:SetPoint("TOPLEFT", pScrollChild, "TOPLEFT", 2 + col * (size + pad), -(yOffset + row * (size + pad)))
                    btn:Show()

                    btn:SetScript("OnEnter", function(self)
                        if not GameTooltip then return end
                        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                        if sp.spellID and GameTooltip.SetSpellByID then
                            GameTooltip:SetSpellByID(sp.spellID)
                            local rightLine = _G["GameTooltipTextRight1"]
                            if sp.subtext and rightLine and (not rightLine:GetText() or rightLine:GetText() == "") then
                                rightLine:SetText(sp.subtext)
                                rightLine:SetTextColor(0.6, 0.6, 0.6)
                                rightLine:Show()
                            end
                        else
                            GameTooltip:SetText(sp.name, 1, 1, 1, 1)
                        end
                        if showAllRanks and sp.rank then
                            GameTooltip:AddLine("Pins Rank " .. sp.rank .. " (downrank-safe)", 0.2, 0.82, 1.0)
                        else
                            GameTooltip:AddLine("Uses Max Rank automatically", 0.7, 0.7, 0.7)
                        end
                        GameTooltip:Show()
                    end)
                    btn:SetScript("OnClick", function()
                        EZS.PlayClick()
                        local cb = onPickCallback
                        pickerFrame:Hide()
                        if cb then
                            cb({
                                actionType = "spell",
                                name = sp.name,
                                rank = (showAllRanks and sp.rank) and sp.rank or "",
                                spellID = sp.spellID,
                                iconID = sp.iconID or EZS.FALLBACK_ICON,
                                subtext = sp.subtext,
                            })
                        end
                    end)
                end
                local rows = math.ceil(#entries / cols)
                yOffset = yOffset + rows * (size + pad) + 10
            end
        end
    else
        local categories = EZS:ScanUsableItems()
        for c = 1, #categories do
            local cat = categories[c]
            local filtered = {}
            for i = 1, #cat.items do
                local it = cat.items[i]
                if filter == "" or string.find(string.lower(it.name), filter, 1, true) then
                    filtered[#filtered + 1] = it
                end
            end
            if #filtered > 0 then
                hdrIdx = hdrIdx + 1
                local hdr = getHeader(hdrIdx)
                hdr:ClearAllPoints()
                hdr:SetPoint("TOPLEFT", pScrollChild, "TOPLEFT", 2, -yOffset)
                hdr:SetText("|cFFFFD100" .. cat.name .. "|r")
                yOffset = yOffset + 20

                for j = 1, #filtered do
                    local it = filtered[j]
                    btnIdx = btnIdx + 1
                    local btn = getIconButton(btnIdx)
                    btn.tex:SetTexture(it.iconID or EZS.FALLBACK_ICON)
                    btn.rankTag:SetText("")
                    btn.rankTag:Hide()

                    local col = (j - 1) % cols
                    local row = math.floor((j - 1) / cols)
                    btn:ClearAllPoints()
                    btn:SetPoint("TOPLEFT", pScrollChild, "TOPLEFT", 2 + col * (size + pad), -(yOffset + row * (size + pad)))
                    btn:Show()

                    btn:SetScript("OnEnter", function(self)
                        if not GameTooltip then return end
                        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                        if it.link and GameTooltip.SetHyperlink then
                            GameTooltip:SetHyperlink(it.link)
                        else
                            GameTooltip:SetText(it.name, 1, 1, 1, 1)
                        end
                        GameTooltip:Show()
                    end)
                    btn:SetScript("OnClick", function()
                        EZS.PlayClick()
                        local cb = onPickCallback
                        pickerFrame:Hide()
                        if cb then
                            cb({
                                actionType = "item",
                                name = it.name,
                                rank = "",
                                itemID = it.itemID,
                                iconID = it.iconID or EZS.FALLBACK_ICON,
                            })
                        end
                    end)
                end
                local rows = math.ceil(#filtered / cols)
                yOffset = yOffset + rows * (size + pad) + 10
            end
        end
    end

    if btnIdx == 0 then
        hdrIdx = hdrIdx + 1
        local hdr = getHeader(hdrIdx)
        hdr:ClearAllPoints()
        hdr:SetPoint("TOPLEFT", pScrollChild, "TOPLEFT", 8, -12)
        hdr:SetText("|cFF888888No matching " .. (currentMode == "item" and "usable items" or "spells") .. " found.|r")
        yOffset = 40
    end

    pScrollChild:SetHeight(math.max(yOffset, 10))
end

local function ensurePickerFrame()
    if pickerFrame then return end

    pickerFrame = CreateFrame("Frame", "EzSequencerPickerFrame", UIParent, BACKDROP_TEMPLATE)
    pickerFrame:SetSize(560, 460)
    pickerFrame:SetPoint("CENTER")
    pickerFrame:SetFrameStrata("DIALOG")
    pickerFrame:SetMovable(true)
    pickerFrame:EnableMouse(true)
    pickerFrame:RegisterForDrag("LeftButton")
    pickerFrame:SetScript("OnDragStart", pickerFrame.StartMoving)
    pickerFrame:SetScript("OnDragStop", pickerFrame.StopMovingOrSizing)
    applyFlatBackdrop(pickerFrame, 0.08, 0.09, 0.12, 0.98, 0.25, 0.60, 0.80, 1)

    pTitle = pickerFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    pTitle:SetPoint("TOP", 0, -10)
    pTitle:SetText("Select a Spell")

    local closeBtn = makePickerButton(pickerFrame, "X", 22, 22, 0.78, 0.22, 0.22)
    closeBtn:SetPoint("TOPRIGHT", -6, -6)
    closeBtn:SetScript("OnClick", function()
        EZS.PlayClick()
        pickerFrame:Hide()
    end)

    local sLbl = pickerFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sLbl:SetPoint("TOPLEFT", 16, -38)
    sLbl:SetText("Search:")

    local sBox = CreateFrame("Frame", nil, pickerFrame, BACKDROP_TEMPLATE)
    sBox:SetSize(260, 22)
    sBox:SetPoint("LEFT", sLbl, "RIGHT", 6, 0)
    applyFlatBackdrop(sBox, 0.04, 0.05, 0.07, 1, 0.18, 0.22, 0.28, 1)

    pSearchInput = CreateFrame("EditBox", nil, sBox)
    pSearchInput:SetFontObject("ChatFontNormal")
    pSearchInput:SetPoint("LEFT", 6, 0)
    pSearchInput:SetPoint("RIGHT", -6, 0)
    pSearchInput:SetHeight(22)
    pSearchInput:SetAutoFocus(false)
    pSearchInput:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    pSearchInput:HookScript("OnTextChanged", function(_, userInput)
        if userInput then rebuildPicker() end
    end)

    pAllRanksChk = CreateFrame("Button", nil, pickerFrame, BACKDROP_TEMPLATE)
    pAllRanksChk:SetSize(18, 18)
    pAllRanksChk:SetPoint("LEFT", sBox, "RIGHT", 18, 0)
    applyFlatBackdrop(pAllRanksChk, 0.05, 0.06, 0.08, 1, 0.22, 0.26, 0.34, 1)
    local fill = pAllRanksChk:CreateTexture(nil, "OVERLAY")
    fill:SetSize(10, 10)
    fill:SetPoint("CENTER", 0, 0)
    fill:SetColorTexture(0.20, 0.82, 1.0, 1)
    fill:Hide()
    pAllRanksChk._checked = false
    pAllRanksChk:SetScript("OnClick", function(self)
        EZS.PlayClick()
        self._checked = not self._checked
        fill:SetShown(self._checked)
        rebuildPicker()
    end)

    pAllRanksLbl = pickerFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pAllRanksLbl:SetPoint("LEFT", pAllRanksChk, "RIGHT", 6, 0)
    pAllRanksLbl:SetText("All Ranks (pin downrank)")

    local scrollBg = CreateFrame("Frame", nil, pickerFrame, BACKDROP_TEMPLATE)
    scrollBg:SetPoint("TOPLEFT", 14, -64)
    scrollBg:SetPoint("BOTTOMRIGHT", -14, 14)
    applyFlatBackdrop(scrollBg, 0.04, 0.05, 0.07, 1, 0.14, 0.17, 0.22, 1)

    local scrollFrame = CreateFrame("ScrollFrame", "EzSeqPickerScroll", scrollBg, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", 8, -8)
    scrollFrame:SetPoint("BOTTOMRIGHT", -16, 8)
    stripScrollBar("EzSeqPickerScroll")

    pScrollChild = CreateFrame("Frame", nil, scrollFrame)
    pScrollChild:SetSize(510, 10)
    scrollFrame:SetScrollChild(pScrollChild)

    pickerFrame:Hide()
end

function EZS:OpenPicker(mode, onPickFn)
    ensurePickerFrame()
    currentMode = (mode == "item") and "item" or "spell"
    onPickCallback = onPickFn
    pTitle:SetText(currentMode == "item" and "Select a Usable Item" or "Select a Spell")
    pSearchInput:SetText("")
    pAllRanksChk:SetShown(currentMode == "spell")
    pAllRanksLbl:SetShown(currentMode == "spell")
    rebuildPicker()
    pickerFrame:Show()
end
