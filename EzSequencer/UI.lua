-- EzSequencer: Single-window flat dark visual sequence builder (zero legacy UIDropDownMenuTemplate).
local _, EZS = ...

local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil

local TARGET_CYCLE = { "default", "mouseover", "focus", "player", "cursor", "pet" }
local MOD_CYCLE = { "none", "shift", "ctrl", "alt", "any" }

local MOD_LABELS = {
    none = "None",
    shift = "Shift",
    ctrl = "Ctrl",
    alt = "Alt",
    any = "Any",
}

local TYPE_LABELS = {
    spell = "Spell",
    item = "Item",
    raw = "Raw",
}

local mainFrame
local activeSeq -- deep working copy edited inside UI
local nameInput
local seqSelectBtn
local scopeBtn
local barToggleBtn
local dragTile
local dragTileTex
local bindingStatusLbl
local stepFuncBtn
local chkResetCombat
local chkResetTarget
local iconOverrideInput
local preRows, preRowFrames, preAddBtn, preScrollChild = {}, {}, nil, nil
local postRows, postRowFrames, postAddBtn, postScrollChild = {}, {}, nil, nil
local stepData, stepRowFrames, addStepBtn, stepScrollChild = {}, {}, nil, nil
local popupMenu
local modalFrame, modalTitle, modalEditBox, modalActionBtn

-- Forward declarations
local SyncUIToWorkingCopy
local RefreshStepRows
local RefreshPreRows
local RefreshPostRows
local LoadSequenceIntoUI
local RefreshHeaderBindings

---------------------------------------------------------------------------
-- Flat UI Primitives
---------------------------------------------------------------------------
local function applyBackdrop(frame, r, g, b, a, br, bg, bb, ba)
    if frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
            edgeFile = "Interface\\ChatFrame\\ChatFrameBackground",
            tile = false,
            tileSize = 0,
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        frame:SetBackdropColor(r or 0.10, g or 0.11, b or 0.14, a or 0.96)
        frame:SetBackdropBorderColor(br or 0.0, bg or 0.0, bb or 0.0, ba or 1)
    end
end

local function createFlatButton(parent, text, w, h, variant)
    local btn = CreateFrame("Button", nil, parent, BACKDROP_TEMPLATE)
    btn:SetSize(w, h)
    local nr, ng, nb = 0.18, 0.20, 0.25
    local hr, hg, hb = 0.30, 0.34, 0.42
    if variant == "red" then
        hr, hg, hb = 0.78, 0.22, 0.22
    elseif variant == "green" then
        hr, hg, hb = 0.18, 0.62, 0.32
    elseif variant == "blue" then
        hr, hg, hb = 0.18, 0.48, 0.78
    elseif variant == "accent" then
        nr, ng, nb = 0.14, 0.30, 0.40
        hr, hg, hb = 0.20, 0.50, 0.68
    end
    applyBackdrop(btn, nr, ng, nb, 1, 0, 0, 0, 1)

    local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("CENTER", 0, 0)
    fs:SetText(text)
    btn._fs = fs
    btn._enabled = true

    btn:SetScript("OnEnter", function(self)
        if self._enabled and self.SetBackdropColor then
            self:SetBackdropColor(hr, hg, hb, 1)
        end
    end)
    btn:SetScript("OnLeave", function(self)
        if self.SetBackdropColor then
            self:SetBackdropColor(nr, ng, nb, 1)
        end
    end)
    btn:SetScript("OnMouseDown", function(self)
        if self._enabled and self.SetBackdropColor then
            self:SetBackdropColor(hr * 0.65, hg * 0.65, hb * 0.65, 1)
            self._fs:SetPoint("CENTER", 1, -1)
        end
    end)
    btn:SetScript("OnMouseUp", function(self)
        self._fs:SetPoint("CENTER", 0, 0)
        if self._enabled and self.SetBackdropColor then
            self:SetBackdropColor(hr, hg, hb, 1)
        end
    end)

    btn.SetText = function(self, newText) self._fs:SetText(newText) end
    btn.GetText = function(self) return self._fs:GetText() or "" end
    btn.SetButtonEnabled = function(self, state)
        self._enabled = state and true or false
        self:EnableMouse(self._enabled)
        self:SetAlpha(self._enabled and 1.0 or 0.35)
    end
    return btn
end

local function createFlatInput(parent, w, h)
    local frame = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    frame:SetSize(w, h)
    applyBackdrop(frame, 0.04, 0.05, 0.07, 1, 0.16, 0.19, 0.25, 1)

    local edit = CreateFrame("EditBox", nil, frame)
    edit:SetFontObject("ChatFontNormal")
    edit:SetPoint("LEFT", 5, 0)
    edit:SetPoint("RIGHT", -5, 0)
    edit:SetHeight(h)
    edit:SetAutoFocus(false)
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return frame, edit
end

local function createFlatCheckbox(parent, size)
    local btn = CreateFrame("Button", nil, parent, BACKDROP_TEMPLATE)
    btn:SetSize(size, size)
    applyBackdrop(btn, 0.06, 0.07, 0.09, 1, 0.20, 0.24, 0.30, 1)

    local fill = btn:CreateTexture(nil, "OVERLAY")
    fill:SetSize(math.max(4, size - 8), math.max(4, size - 8))
    fill:SetPoint("CENTER", 0, 0)
    fill:SetColorTexture(0.20, 0.82, 1.0, 1)
    fill:Hide()

    btn._checked = false
    btn._fill = fill
    btn.GetChecked = function(self) return self._checked end
    btn.SetChecked = function(self, state)
        self._checked = state and true or false
        self._fill:SetShown(self._checked)
    end
    btn:SetScript("OnClick", function(self)
        EZS.PlayClick()
        self:SetChecked(not self._checked)
    end)
    return btn
end

local function attachTooltip(frame, title, body)
    frame:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 1, 1, 1)
        if body then GameTooltip:AddLine(body, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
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

local function deepCopySequence(src)
    local copy = EZS:NewSequence(src.name, src.classID)
    copy.id = src.id
    copy.icon = src.icon or ""
    copy.stepFunction = src.stepFunction or "Sequential"
    copy.resetCombat = (src.resetCombat ~= false)
    copy.resetTarget = (src.resetTarget == true)
    copy.preActions = {}
    for i = 1, #(src.preActions or {}) do
        copy.preActions[i] = {
            actionType = src.preActions[i].actionType or "spell",
            text = src.preActions[i].text or "",
        }
    end
    copy.postActions = {}
    for i = 1, #(src.postActions or {}) do
        copy.postActions[i] = {
            actionType = src.postActions[i].actionType or "spell",
            text = src.postActions[i].text or "",
        }
    end
    copy.steps = {}
    for i = 1, #(src.steps or {}) do
        local st = src.steps[i]
        copy.steps[i] = EZS:EnsureStepDefaults({
            spell = st.spell,
            rank = st.rank,
            actionType = st.actionType,
            target = st.target,
            modifier = st.modifier,
            every = st.every,
            resetTgt = st.resetTgt,
            chained = st.chained,
            disabled = st.disabled,
        })
    end
    return copy
end

local function openFlatMenu(anchor, width, items)
    if not popupMenu then
        popupMenu = CreateFrame("Frame", "EzSeqPopupMenu", UIParent, BACKDROP_TEMPLATE)
        popupMenu:SetFrameStrata("DIALOG")
        popupMenu:EnableMouse(true)
        applyBackdrop(popupMenu, 0.07, 0.08, 0.11, 0.98, 0.24, 0.60, 0.80, 1)
        popupMenu._rows = {}
        popupMenu:Hide()
    end
    for i = 1, #popupMenu._rows do
        popupMenu._rows[i]:Hide()
    end
    local y = 6
    for i = 1, #items do
        local item = items[i]
        local row = popupMenu._rows[i]
        if not row then
            row = CreateFrame("Button", nil, popupMenu, BACKDROP_TEMPLATE)
            applyBackdrop(row, 0.12, 0.14, 0.18, 1, 0, 0, 0, 0)
            local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetPoint("LEFT", 6, 0)
            fs:SetPoint("RIGHT", -6, 0)
            fs:SetJustifyH("LEFT")
            row._fs = fs
            row:SetScript("OnEnter", function(self)
                if not self._header and self.SetBackdropColor then
                    self:SetBackdropColor(0.22, 0.34, 0.48, 1)
                end
            end)
            row:SetScript("OnLeave", function(self)
                if self.SetBackdropColor then
                    self:SetBackdropColor(self._header and 0.07 or 0.12, self._header and 0.08 or 0.14, self._header and 0.11 or 0.18, 1)
                end
            end)
            popupMenu._rows[i] = row
        end
        row._header = item.isHeader and true or false
        row:SetSize(width - 12, item.isHeader and 16 or 20)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", popupMenu, "TOPLEFT", 6, -y)
        row._fs:SetText((item.color and ("|cFF" .. item.color) or "|cFFFFFFFF") .. item.text .. "|r")
        if row.SetBackdropColor then
            row:SetBackdropColor(item.isHeader and 0.07 or 0.12, item.isHeader and 0.08 or 0.14, item.isHeader and 0.11 or 0.18, 1)
        end
        row:EnableMouse(not item.isHeader)
        row:SetScript("OnClick", function()
            if item.isHeader then return end
            EZS.PlayClick()
            popupMenu:Hide()
            if item.fn then item.fn() end
        end)
        row:Show()
        y = y + (item.isHeader and 18 or 22)
    end
    popupMenu:SetSize(width, y + 4)
    popupMenu:ClearAllPoints()
    popupMenu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    popupMenu:Show()
end

---------------------------------------------------------------------------
-- Modal for Share Strings (EZS1 / legacy AS) & Compiled Macro Preview
---------------------------------------------------------------------------
local function ensureModal()
    if modalFrame then return end
    modalFrame = CreateFrame("Frame", "EzSeqModalFrame", UIParent, BACKDROP_TEMPLATE)
    modalFrame:SetSize(520, 320)
    modalFrame:SetPoint("CENTER")
    modalFrame:SetFrameStrata("DIALOG")
    modalFrame:SetMovable(true)
    modalFrame:EnableMouse(true)
    modalFrame:RegisterForDrag("LeftButton")
    modalFrame:SetScript("OnDragStart", modalFrame.StartMoving)
    modalFrame:SetScript("OnDragStop", modalFrame.StopMovingOrSizing)
    applyBackdrop(modalFrame, 0.07, 0.08, 0.11, 0.98, 0.24, 0.60, 0.80, 1)

    modalTitle = modalFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    modalTitle:SetPoint("TOP", 0, -10)

    local close = createFlatButton(modalFrame, "X", 22, 22, "red")
    close:SetPoint("TOPRIGHT", -6, -6)
    close:SetScript("OnClick", function() EZS.PlayClick(); modalFrame:Hide() end)

    local bg = CreateFrame("Frame", nil, modalFrame, BACKDROP_TEMPLATE)
    bg:SetPoint("TOPLEFT", 14, -36)
    bg:SetPoint("BOTTOMRIGHT", -14, 46)
    applyBackdrop(bg, 0.04, 0.05, 0.07, 1, 0.16, 0.19, 0.25, 1)

    local scroll = CreateFrame("ScrollFrame", "EzSeqModalScroll", bg, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 8, -8)
    scroll:SetPoint("BOTTOMRIGHT", -18, 8)
    stripScrollBar("EzSeqModalScroll")

    modalEditBox = CreateFrame("EditBox", nil, scroll)
    modalEditBox:SetMultiLine(true)
    modalEditBox:SetFontObject("ChatFontNormal")
    modalEditBox:SetWidth(455)
    modalEditBox:SetHeight(400)
    modalEditBox:SetAutoFocus(false)
    modalEditBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    scroll:SetScrollChild(modalEditBox)

    modalActionBtn = createFlatButton(modalFrame, "Import", 100, 24, "green")
    modalActionBtn:SetPoint("BOTTOM", 0, 12)
    modalFrame:Hide()
end

---------------------------------------------------------------------------
-- Row Sync & Drag Cursor Helper
---------------------------------------------------------------------------
local function nextInCycle(list, current)
    for i = 1, #list do
        if list[i] == current then
            return list[(i % #list) + 1]
        end
    end
    return list[1]
end

local function readCursorAction()
    if not GetCursorInfo then return nil end
    local infoType, id, subType = GetCursorInfo()
    if infoType == "spell" then
        if C_SpellBook and C_SpellBook.GetSpellBookItemName and id then
            local bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
            local ok, name, sub = pcall(C_SpellBook.GetSpellBookItemName, id, bank)
            if ok and name then
                local r = type(sub) == "string" and tonumber(sub:match("(%d+)")) or ""
                if ClearCursor then ClearCursor() end
                return { actionType = "spell", name = name, rank = r or "" }
            end
        end
        if C_Spell and C_Spell.GetSpellInfo and id then
            local ok, sInfo = pcall(C_Spell.GetSpellInfo, id)
            if ok and sInfo and sInfo.name then
                if ClearCursor then ClearCursor() end
                return { actionType = "spell", name = sInfo.name, rank = "" }
            end
        end
        if subType and tonumber(subType) and C_Spell and C_Spell.GetSpellInfo then
            local ok, sInfo = pcall(C_Spell.GetSpellInfo, tonumber(subType))
            if ok and sInfo and sInfo.name then
                if ClearCursor then ClearCursor() end
                return { actionType = "spell", name = sInfo.name, rank = "" }
            end
        end
    elseif infoType == "item" and id then
        if C_Item and C_Item.GetItemInfo then
            local ok, itemName = pcall(C_Item.GetItemInfo, id)
            if ok and itemName then
                if ClearCursor then ClearCursor() end
                return { actionType = "item", name = itemName, rank = "" }
            end
        end
    end
    return nil
end

local function syncActionPool(dataList, frameList)
    for i = 1, #dataList do
        local f = frameList[i]
        if f and f:IsShown() then
            dataList[i].text = f.input:GetText() or ""
        end
    end
end

SyncUIToWorkingCopy = function()
    if not activeSeq or not mainFrame then return end
    activeSeq.name = EZS.Trim(nameInput:GetText() or "")
    if activeSeq.name == "" then activeSeq.name = "Untitled" end
    activeSeq.icon = EZS.Trim(iconOverrideInput:GetText() or "")
    activeSeq.stepFunction = (stepFuncBtn:GetText() == "Priority") and "Priority" or "Sequential"
    activeSeq.resetCombat = chkResetCombat:GetChecked()
    activeSeq.resetTarget = chkResetTarget:GetChecked()

    for i = 1, #stepData do
        local f = stepRowFrames[i]
        if f and f:IsShown() then
            stepData[i].spell = EZS.StripBrackets(f.nameInput:GetText() or "")
            local ev = tonumber(f.everyInput:GetText() or "") or 1
            stepData[i].every = math.max(1, math.min(99, math.floor(ev)))
            stepData[i].chained = f.chainChk:GetChecked()
        end
    end
    syncActionPool(preRows, preRowFrames)
    syncActionPool(postRows, postRowFrames)

    activeSeq.steps = stepData
    activeSeq.preActions = preRows
    activeSeq.postActions = postRows
end

---------------------------------------------------------------------------
-- Pre / Post Action Row Pools (structured Spell | Item | Raw)
---------------------------------------------------------------------------
local function refreshActionPool(dataList, frameList, scrollChild, addBtn, makeRefreshFn)
    for i = 1, #frameList do
        frameList[i]:Hide()
    end
    local y = 2
    for i = 1, #dataList do
        local row = dataList[i]
        local f = frameList[i]
        if not f then
            f = CreateFrame("Frame", nil, scrollChild)
            f:SetSize(602, 22)

            local iconBtn = CreateFrame("Button", nil, f, BACKDROP_TEMPLATE)
            iconBtn:SetSize(20, 20)
            iconBtn:SetPoint("LEFT", 2, 0)
            applyBackdrop(iconBtn, 0.08, 0.09, 0.12, 1, 0, 0, 0, 1)
            local iconTex = iconBtn:CreateTexture(nil, "ARTWORK")
            iconTex:SetPoint("TOPLEFT", 1, -1)
            iconTex:SetPoint("BOTTOMRIGHT", -1, 1)
            iconBtn.tex = iconTex
            f.iconBtn = iconBtn

            local typeBtn = createFlatButton(f, "Spell", 46, 20)
            typeBtn:SetPoint("LEFT", iconBtn, "RIGHT", 4, 0)
            f.typeBtn = typeBtn

            local inFrame, inEdit = createFlatInput(f, 502, 20)
            inFrame:SetPoint("LEFT", typeBtn, "RIGHT", 4, 0)
            f.input = inEdit

            local delBtn = createFlatButton(f, "X", 20, 20, "red")
            delBtn:SetPoint("LEFT", inFrame, "RIGHT", 4, 0)
            f.delBtn = delBtn

            frameList[i] = f
        end

        local function updateRowIcon()
            if row.actionType == "raw" then
                f.iconBtn.tex:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
            else
                local res = EZS:ResolveActionIconAndID(row.actionType, f.input:GetText() or "", nil)
                f.iconBtn.tex:SetTexture(res.iconID or EZS.FALLBACK_ICON)
            end
        end

        f.typeBtn:SetText(TYPE_LABELS[row.actionType or "spell"] or "Spell")
        f.input:SetText(row.text or "")
        updateRowIcon()

        -- Fresh closures on every refresh (prevents stale row indices).
        f.typeBtn:SetScript("OnClick", function()
            EZS.PlayClick()
            syncActionPool(dataList, frameList)
            if row.actionType == "spell" then row.actionType = "item"
            elseif row.actionType == "item" then row.actionType = "raw"
            else row.actionType = "spell" end
            makeRefreshFn()
        end)

        f.iconBtn:SetScript("OnClick", function()
            EZS.PlayClick()
            local mode = (row.actionType == "item") and "item" or "spell"
            EZS:OpenPicker(mode, function(picked)
                syncActionPool(dataList, frameList)
                row.actionType = picked.actionType
                row.text = picked.name
                makeRefreshFn()
            end)
        end)
        attachTooltip(f.iconBtn, "Pick Action", "Click to pick a spell or item.\nEngine auto-prefixes /cast or /use [nochanneling].")

        f.input:SetScript("OnTextChanged", function(_, userInput)
            if userInput then
                row.text = f.input:GetText() or ""
                updateRowIcon()
            end
        end)

        f.delBtn:SetScript("OnClick", function()
            EZS.PlayClick()
            syncActionPool(dataList, frameList)
            table.remove(dataList, i)
            makeRefreshFn()
        end)

        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -y)
        f:Show()
        y = y + 25
    end

    if addBtn then
        addBtn:ClearAllPoints()
        addBtn:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 2, -y)
    end
    scrollChild:SetHeight(y + 26)
end

RefreshPreRows = function()
    refreshActionPool(preRows, preRowFrames, preScrollChild, preAddBtn, RefreshPreRows)
end

RefreshPostRows = function()
    refreshActionPool(postRows, postRowFrames, postScrollChild, postAddBtn, RefreshPostRows)
end

---------------------------------------------------------------------------
-- Main Sequence Step Rows (52px tall cards, clean alignment, zero clipping)
---------------------------------------------------------------------------
local function styleStepCard(f, row)
    local isOverlay = (not row.chained) and (row.modifier == "shift" or row.modifier == "ctrl" or row.modifier == "alt")
    if f.SetBackdropColor then
        if row.chained then
            f:SetBackdropColor(0.15, 0.19, 0.34, 1)
            f:SetBackdropBorderColor(0.28, 0.38, 0.68, 0.9)
        elseif isOverlay then
            f:SetBackdropColor(0.11, 0.22, 0.19, 1)
            f:SetBackdropBorderColor(0.20, 0.56, 0.44, 0.9)
        else
            f:SetBackdropColor(0.13, 0.14, 0.18, 1)
            f:SetBackdropBorderColor(0.20, 0.23, 0.29, 0.9)
        end
    end

    f.badgeLbl:SetText(row.chained and "|cFF88AAFFCHAIN|r" or (isOverlay and "|cFF55E0B0OVERLAY|r" or ""))
    f.targetBtn:SetButtonEnabled(not row.chained)
    f.everyInput:EnableMouse(not row.chained)
    f.everyFrame:SetAlpha(row.chained and 0.30 or 1.0)
    f.resetTgtBtn:SetButtonEnabled(not row.chained)
    f.modBtn:SetButtonEnabled(not row.chained)

    if isOverlay then
        f.everyInput:EnableMouse(false)
        f.everyFrame:SetAlpha(0.30)
        f.resetTgtBtn:SetButtonEnabled(false)
    end
end

RefreshStepRows = function()
    for i = 1, #stepRowFrames do
        stepRowFrames[i]:Hide()
    end

    local y = 2
    for i = 1, #stepData do
        local row = stepData[i]
        local f = stepRowFrames[i]
        if not f then
            f = CreateFrame("Frame", nil, stepScrollChild, BACKDROP_TEMPLATE)
            f:SetSize(608, 52)
            applyBackdrop(f, 0.13, 0.14, 0.18, 1, 0.20, 0.23, 0.29, 0.9)

            local badgeLbl = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            badgeLbl:SetPoint("TOPLEFT", 6, -3)
            local bf, _, bfl = badgeLbl:GetFont()
            if bf then badgeLbl:SetFont(bf, 8, bfl or "OUTLINE") end
            f.badgeLbl = badgeLbl

            local chainChk = createFlatCheckbox(f, 18)
            chainChk:SetPoint("LEFT", f, "LEFT", 6, -7)
            f.chainChk = chainChk

            local iconBtn = CreateFrame("Button", nil, f, BACKDROP_TEMPLATE)
            iconBtn:SetSize(28, 28)
            iconBtn:SetPoint("LEFT", chainChk, "RIGHT", 5, 0)
            applyBackdrop(iconBtn, 0.05, 0.06, 0.08, 1, 0, 0, 0, 1)
            local iconTex = iconBtn:CreateTexture(nil, "ARTWORK")
            iconTex:SetPoint("TOPLEFT", 1, -1)
            iconTex:SetPoint("BOTTOMRIGHT", -1, 1)
            iconBtn.tex = iconTex
            f.iconBtn = iconBtn

            local nameFrame, nameEdit = createFlatInput(f, 134, 22)
            nameFrame:SetPoint("LEFT", iconBtn, "RIGHT", 6, 0)
            f.nameInput = nameEdit

            local rankBtn = createFlatButton(f, "Max", 38, 22)
            rankBtn:SetPoint("LEFT", nameFrame, "RIGHT", 4, 0)
            f.rankBtn = rankBtn

            local modBtn = createFlatButton(f, "None", 52, 22)
            modBtn:SetPoint("LEFT", rankBtn, "RIGHT", 5, 0)
            f.modBtn = modBtn

            local typeBtn = createFlatButton(f, "Spell", 46, 22)
            typeBtn:SetPoint("LEFT", modBtn, "RIGHT", 5, 0)
            f.typeBtn = typeBtn

            local targetBtn = createFlatButton(f, "@default", 78, 22)
            targetBtn:SetPoint("LEFT", typeBtn, "RIGHT", 5, 0)
            f.targetBtn = targetBtn

            local everyFrame, everyEdit = createFlatInput(f, 38, 22)
            everyFrame:SetPoint("LEFT", targetBtn, "RIGHT", 5, 0)
            everyEdit:SetNumeric(true)
            f.everyFrame = everyFrame
            f.everyInput = everyEdit

            local resetTgtBtn = createFlatButton(f, "Tgt:ON", 52, 22)
            resetTgtBtn:SetPoint("LEFT", everyFrame, "RIGHT", 5, 0)
            f.resetTgtBtn = resetTgtBtn

            local upBtn = createFlatButton(f, "^", 20, 22)
            upBtn:SetPoint("LEFT", resetTgtBtn, "RIGHT", 6, 0)
            f.upBtn = upBtn

            local downBtn = createFlatButton(f, "v", 20, 22)
            downBtn:SetPoint("LEFT", upBtn, "RIGHT", 2, 0)
            f.downBtn = downBtn

            local delBtn = createFlatButton(f, "X", 20, 22, "red")
            delBtn:SetPoint("LEFT", downBtn, "RIGHT", 2, 0)
            f.delBtn = delBtn

            -- Column headers positioned cleanly above controls inside the 52px card
            local function hdr(anchor, label)
                local fs = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                fs:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 2)
                fs:SetText(label)
            end
            hdr(nameFrame, "Name")
            hdr(rankBtn, "Rank")
            hdr(modBtn, "Mod")
            hdr(typeBtn, "Type")
            hdr(targetBtn, "Target")
            hdr(everyFrame, "Every")
            hdr(resetTgtBtn, "Reset")

            stepRowFrames[i] = f
        end

        local function updateRowIcon()
            local res = EZS:ResolveActionIconAndID(row.actionType, f.nameInput:GetText() or "", row.rank)
            f.iconBtn.tex:SetTexture(res.iconID or EZS.FALLBACK_ICON)
        end

        f.chainChk:SetChecked(row.chained == true)
        f.chainChk:SetShown(i > 1)
        f.nameInput:SetText(row.spell or "")
        local rnum = tonumber(row.rank)
        f.rankBtn:SetText((rnum and rnum > 0) and ("R" .. rnum) or "Max")
        f.rankBtn:SetButtonEnabled(row.actionType == "spell")
        f.modBtn:SetText(MOD_LABELS[row.modifier or "none"] or "None")
        f.typeBtn:SetText(TYPE_LABELS[row.actionType or "spell"] or "Spell")
        f.targetBtn:SetText("@" .. (row.target or "default"))
        f.everyInput:SetText((tonumber(row.every) or 1) > 1 and tostring(row.every) or "")
        f.resetTgtBtn:SetText(row.resetTgt ~= false and "Tgt:ON" or "Tgt:OFF")
        updateRowIcon()
        styleStepCard(f, row)

        -- Fresh OnClick handlers referencing current index `i`
        f.chainChk:SetScript("OnClick", function(self)
            EZS.PlayClick()
            self:SetChecked(not self._checked)
            SyncUIToWorkingCopy()
            row.chained = self:GetChecked()
            if row.chained then
                row.modifier = "none"
            end
            RefreshStepRows()
        end)
        attachTooltip(f.chainChk, "Chain to Previous", "Folds this action into the row above as a strict cast-confirmed /castsequence reset=combat combo.")

        f.iconBtn:SetScript("OnClick", function()
            EZS.PlayClick()
            EZS:OpenPicker(row.actionType, function(picked)
                SyncUIToWorkingCopy()
                row.actionType = picked.actionType
                row.spell = picked.name
                row.rank = picked.rank or ""
                RefreshStepRows()
            end)
        end)
        attachTooltip(f.iconBtn, "Pick Spell or Item", "Click to open the searchable picker, or drag a spell/item onto this slot.")

        f.iconBtn:SetScript("OnReceiveDrag", function()
            local got = readCursorAction()
            if got then
                SyncUIToWorkingCopy()
                row.actionType = got.actionType
                row.spell = got.name
                row.rank = got.rank or ""
                RefreshStepRows()
            end
        end)

        f.nameInput:SetScript("OnReceiveDrag", function()
            local got = readCursorAction()
            if got then
                SyncUIToWorkingCopy()
                row.actionType = got.actionType
                row.spell = got.name
                row.rank = got.rank or ""
                RefreshStepRows()
            end
        end)
        f.nameInput:SetScript("OnTextChanged", function(_, userInput)
            if userInput then
                row.spell = EZS.StripBrackets(f.nameInput:GetText() or "")
                updateRowIcon()
            end
        end)

        f.rankBtn:SetScript("OnClick", function()
            EZS.PlayClick()
            SyncUIToWorkingCopy()
            local ranks = EZS:GetKnownRanks(row.spell)
            if #ranks == 0 then
                row.rank = ""
            else
                local cur = tonumber(row.rank) or 0
                local nextRank = ""
                if cur == 0 then
                    nextRank = ranks[1].rank
                else
                    for ri = 1, #ranks do
                        if ranks[ri].rank == cur then
                            if ri < #ranks then
                                nextRank = ranks[ri + 1].rank
                            else
                                nextRank = ""
                            end
                            break
                        end
                    end
                end
                row.rank = nextRank
            end
            RefreshStepRows()
        end)
        attachTooltip(f.rankBtn, "Spell Rank", "Max = auto-cast highest learned rank.\nClick to cycle through known Classic ranks for downranking.")

        f.modBtn:SetScript("OnClick", function()
            EZS.PlayClick()
            SyncUIToWorkingCopy()
            row.modifier = nextInCycle(MOD_CYCLE, row.modifier or "none")
            if row.modifier == "shift" or row.modifier == "ctrl" or row.modifier == "alt" then
                row.chained = false
            end
            RefreshStepRows()
        end)
        attachTooltip(f.modBtn, "Modifier Overlay", "Shift/Ctrl/Alt rows become stateless overlays:\nHolding that key fires immediately without advancing your rotation step.")

        f.typeBtn:SetScript("OnClick", function()
            EZS.PlayClick()
            SyncUIToWorkingCopy()
            row.actionType = (row.actionType == "item") and "spell" or "item"
            if row.actionType == "item" then row.rank = "" end
            RefreshStepRows()
        end)

        f.targetBtn:SetScript("OnClick", function()
            EZS.PlayClick()
            SyncUIToWorkingCopy()
            row.target = nextInCycle(TARGET_CYCLE, row.target or "default")
            RefreshStepRows()
        end)

        attachTooltip(f.everyFrame, "Sweep Interval (Every N)", "Blank or 1 = try every rotation sweep.\n2–99 = fire once, then skip for N full sweeps.\nSpam-safe – never stalls under button mashing!")

        f.resetTgtBtn:SetScript("OnClick", function()
            EZS.PlayClick()
            SyncUIToWorkingCopy()
            row.resetTgt = not (row.resetTgt ~= false)
            RefreshStepRows()
        end)
        attachTooltip(f.resetTgtBtn, "Target Reset", "ON: resets this step's Every N throttle and chain when you switch targets.\nOFF: keep throttled across targets (good for self-buffs/CDs).")

        f.upBtn:SetScript("OnClick", function()
            EZS.PlayClick()
            SyncUIToWorkingCopy()
            if i > 1 then
                stepData[i], stepData[i - 1] = stepData[i - 1], stepData[i]
                if stepData[1] then stepData[1].chained = false end
                RefreshStepRows()
            end
        end)

        f.downBtn:SetScript("OnClick", function()
            EZS.PlayClick()
            SyncUIToWorkingCopy()
            if i < #stepData then
                stepData[i], stepData[i + 1] = stepData[i + 1], stepData[i]
                if stepData[1] then stepData[1].chained = false end
                RefreshStepRows()
            end
        end)

        f.delBtn:SetScript("OnClick", function()
            EZS.PlayClick()
            SyncUIToWorkingCopy()
            table.remove(stepData, i)
            if stepData[1] then stepData[1].chained = false end
            RefreshStepRows()
        end)

        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", stepScrollChild, "TOPLEFT", 0, -y)
        f:Show()
        y = y + 55
    end

    if addStepBtn then
        addStepBtn:ClearAllPoints()
        addStepBtn:SetPoint("TOPLEFT", stepScrollChild, "TOPLEFT", 2, -y + 2)
    end
    if stepScrollChild then
        stepScrollChild:SetHeight(y + 34)
    end
end

---------------------------------------------------------------------------
-- Header & Full Sequence Load
---------------------------------------------------------------------------
RefreshHeaderBindings = function()
    if not mainFrame or not activeSeq then return end
    local saved = EZS:GetSequence(activeSeq.id)
    local iconAction = saved and EZS:GetDisplayActionForSequence(saved.id) or { iconID = EZS.FALLBACK_ICON }
    dragTileTex:SetTexture(iconAction.iconID or EZS.FALLBACK_ICON)
    if saved then
        bindingStatusLbl:SetText("|cFF9AC8DF" .. EZS:GetBindingsSummaryForSequence(saved.id) .. "|r")
    else
        bindingStatusLbl:SetText("|cFF888888Unsaved sequence – click Save first|r")
    end
    barToggleBtn:SetText((EZS.db and EZS.db.settings.showDedicatedBar) and "Bar: ON" or "Bar: OFF")
end

LoadSequenceIntoUI = function(seq)
    if not seq then
        seq = EZS:NewSequence("New Sequence", EZS:GetPlayerClassID())
    end
    activeSeq = deepCopySequence(seq)
    stepData = activeSeq.steps
    preRows = activeSeq.preActions
    postRows = activeSeq.postActions

    nameInput:SetText(activeSeq.name or "")
    seqSelectBtn:SetText(activeSeq.name or "Select")
    local classHex = EZS:GetClassColorHex(activeSeq.classID)
    scopeBtn:SetText("|cFF" .. classHex .. EZS:GetClassName(activeSeq.classID) .. "|r")
    stepFuncBtn:SetText(activeSeq.stepFunction or "Sequential")
    chkResetCombat:SetChecked(activeSeq.resetCombat ~= false)
    chkResetTarget:SetChecked(activeSeq.resetTarget == true)
    iconOverrideInput:SetText(tostring(activeSeq.icon or ""))

    RefreshStepRows()
    RefreshPreRows()
    RefreshPostRows()
    RefreshHeaderBindings()
end

---------------------------------------------------------------------------
-- Build Main Editor Frame
---------------------------------------------------------------------------
local function ensureMainFrame()
    if mainFrame then return end

    mainFrame = CreateFrame("Frame", "EzSequencerMainFrame", UIParent, BACKDROP_TEMPLATE)
    mainFrame:SetSize(680, 790)
    mainFrame:SetPoint("CENTER")
    mainFrame:SetFrameStrata("HIGH")
    mainFrame:SetMovable(true)
    mainFrame:EnableMouse(true)
    mainFrame:RegisterForDrag("LeftButton")
    mainFrame:SetScript("OnDragStart", mainFrame.StartMoving)
    mainFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint(1)
        if p and rp and EZS.db then
            EZS.db.settings.uiPoint = { p, rp, x or 0, y or 0 }
        end
    end)
    applyBackdrop(mainFrame, 0.08, 0.09, 0.12, 0.97, 0.20, 0.50, 0.68, 1)

    local pt = EZS.db and EZS.db.settings.uiPoint
    if type(pt) == "table" and pt[1] and pt[2] then
        mainFrame:ClearAllPoints()
        mainFrame:SetPoint(pt[1], UIParent, pt[2], pt[3] or 0, pt[4] or 0)
    end

    -- Title bar
    local title = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOPLEFT", 20, -12)
    title:SetText("|cFF33D1FFEz|rSequencer |cFF8899AAv" .. EZS.version .. "|r")

    local closeBtn = createFlatButton(mainFrame, "X", 22, 22, "red")
    closeBtn:SetPoint("TOPRIGHT", -8, -8)
    closeBtn:SetScript("OnClick", function() EZS.PlayClick(); mainFrame:Hide() end)

    barToggleBtn = createFlatButton(mainFrame, "Bar: OFF", 68, 22, "accent")
    barToggleBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
    barToggleBtn:SetScript("OnClick", function()
        EZS.PlayClick()
        EZS:ToggleDedicatedBar()
        RefreshHeaderBindings()
    end)
    attachTooltip(barToggleBtn, "Dedicated Bar (EzSeqButton1–12)", "Toggle the movable EzSequencer bar.\nKeybinds work in WoW Key Bindings even while hidden.")

    local helpBtn = createFlatButton(mainFrame, "?", 22, 22)
    helpBtn:SetPoint("RIGHT", barToggleBtn, "LEFT", -6, 0)
    attachTooltip(helpBtn, "Quick Guide", "1. Add rows and click icons to pick spells or items.\n2. Mod = Shift/Ctrl/Alt makes a stateless overlay (never advances step).\n3. Every = 3 fires a DoT every 3 sweeps (spam-safe, resets on combat end).\n4. Check Chain to fold a row into a strict reset=combat combo.\n5. Save, then drag the square icon tile onto any empty action bar slot or click Assign Slot.")

    -- Row 1: Sequence Picker, Name, Scope
    local selLbl = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    selLbl:SetPoint("TOPLEFT", 20, -40)
    selLbl:SetText("Sequence")

    seqSelectBtn = createFlatButton(mainFrame, "Select...", 150, 22)
    seqSelectBtn:SetPoint("TOPLEFT", selLbl, "BOTTOMLEFT", 0, -4)
    seqSelectBtn:SetScript("OnClick", function(self)
        EZS.PlayClick()
        local items = {}
        local pClass = EZS:GetPlayerClassID()
        local seqs = EZS:ListSequencesForPlayer(false)
        local hasClass, hasGlobal = false, false
        for i = 1, #seqs do
            if seqs[i].classID == pClass then hasClass = true else hasGlobal = true end
        end
        if hasClass then
            items[#items + 1] = { text = EZS:GetClassName(pClass), color = EZS:GetClassColorHex(pClass), isHeader = true }
            for i = 1, #seqs do
                local sq = seqs[i]
                if sq.classID == pClass then
                    items[#items + 1] = {
                        text = sq.name,
                        color = "FFFFFF",
                        fn = function() LoadSequenceIntoUI(sq) end,
                    }
                end
            end
        end
        if hasGlobal then
            items[#items + 1] = { text = "Global", color = "FFD100", isHeader = true }
            for i = 1, #seqs do
                local sq = seqs[i]
                if sq.classID == 0 then
                    items[#items + 1] = {
                        text = sq.name,
                        color = "FFFFFF",
                        fn = function() LoadSequenceIntoUI(sq) end,
                    }
                end
            end
        end
        items[#items + 1] = {
            text = "+ Create New Sequence",
            color = "33D1FF",
            fn = function() LoadSequenceIntoUI(EZS:NewSequence("New Sequence", pClass)) end,
        }
        openFlatMenu(self, 190, items)
    end)

    local nameLbl = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    nameLbl:SetPoint("LEFT", selLbl, "LEFT", 162, 0)
    nameLbl:SetText("Name")

    local nameFrame
    nameFrame, nameInput = createFlatInput(mainFrame, 210, 22)
    nameFrame:SetPoint("LEFT", seqSelectBtn, "RIGHT", 12, 0)

    local scopeLbl = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    scopeLbl:SetPoint("LEFT", nameLbl, "LEFT", 222, 0)
    scopeLbl:SetText("Scope")

    scopeBtn = createFlatButton(mainFrame, "Class", 90, 22)
    scopeBtn:SetPoint("LEFT", nameFrame, "RIGHT", 12, 0)
    scopeBtn:SetScript("OnClick", function(self)
        EZS.PlayClick()
        local pClass = EZS:GetPlayerClassID()
        activeSeq.classID = (activeSeq.classID == 0) and pClass or 0
        self:SetText("|cFF" .. EZS:GetClassColorHex(activeSeq.classID) .. EZS:GetClassName(activeSeq.classID) .. "|r")
    end)
    attachTooltip(scopeBtn, "Sequence Scope", "Toggle between this class only or Global (shared across all characters).")

    -- Row 2: Drag-to-bar tile + Assign Slot menu + binding status
    dragTile = CreateFrame("Button", "EzSeqDragTile", mainFrame, BACKDROP_TEMPLATE)
    dragTile:SetSize(36, 36)
    dragTile:SetPoint("TOPLEFT", 20, -86)
    applyBackdrop(dragTile, 0.05, 0.06, 0.08, 1, 0.25, 0.72, 0.90, 1)
    dragTile:RegisterForDrag("LeftButton")
    dragTileTex = dragTile:CreateTexture(nil, "ARTWORK")
    dragTileTex:SetPoint("TOPLEFT", 2, -2)
    dragTileTex:SetPoint("BOTTOMRIGHT", -2, 2)
    dragTileTex:SetTexture(EZS.FALLBACK_ICON)
    dragTile:SetScript("OnDragStart", function()
        if activeSeq and EZS:GetSequence(activeSeq.id) then
            EZS:BeginSequenceDrag(activeSeq.id)
        else
            EZS:Print("Click Save first before dragging onto an action bar.")
        end
    end)
    attachTooltip(dragTile, "Drag onto Action Bar", "Drag this icon directly onto any empty Blizzard, Dominos, Bartender4, ElvUI, or EzSequencer button.")

    local assignBtn = createFlatButton(mainFrame, "Assign Slot v", 104, 24, "accent")
    assignBtn:SetPoint("LEFT", dragTile, "RIGHT", 10, 0)
    assignBtn:SetScript("OnClick", function(self)
        EZS.PlayClick()
        if not (activeSeq and EZS:GetSequence(activeSeq.id)) then
            EZS:Print("Save this sequence first before assigning it to a slot.")
            return
        end
        local items = {
            { text = "Dedicated EzSequencer Bar", color = "33D1FF", isHeader = true },
        }
        for s = 1, 6 do
            items[#items + 1] = {
                text = "EzSeq Slot " .. s,
                color = "FFFFFF",
                fn = function()
                    EZS:AssignToDedicatedSlot(s, activeSeq.id)
                    RefreshHeaderBindings()
                end,
            }
        end
        items[#items + 1] = { text = "Blizzard Bar 1 (Empty Slots)", color = "FFD100", isHeader = true }
        for s = 1, 12 do
            if _G["ActionButton" .. s] then
                items[#items + 1] = {
                    text = "Action Bar 1 #" .. s,
                    color = "FFFFFF",
                    fn = function()
                        EZS:AssignToActionButton("ActionButton" .. s, activeSeq.id)
                        RefreshHeaderBindings()
                    end,
                }
            end
        end
        items[#items + 1] = {
            text = "Clear All Bindings for This Sequence",
            color = "FF6666",
            fn = function()
                EZS:UnbindSequenceEverywhere(activeSeq.id)
                RefreshHeaderBindings()
            end,
        }
        openFlatMenu(self, 230, items)
    end)

    bindingStatusLbl = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bindingStatusLbl:SetPoint("LEFT", assignBtn, "RIGHT", 10, 0)
    bindingStatusLbl:SetPoint("RIGHT", mainFrame, "RIGHT", -20, 0)
    bindingStatusLbl:SetJustifyH("LEFT")
    bindingStatusLbl:SetText("")

    -- Main Sequence Steps Container
    local stepsLbl = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    stepsLbl:SetPoint("TOPLEFT", 20, -132)
    stepsLbl:SetText("Rotation Steps & Modifier Overlays")

    local seqBg = CreateFrame("Frame", nil, mainFrame, BACKDROP_TEMPLATE)
    seqBg:SetSize(640, 326)
    seqBg:SetPoint("TOPLEFT", stepsLbl, "BOTTOMLEFT", 0, -4)
    applyBackdrop(seqBg, 0.04, 0.05, 0.07, 1, 0.16, 0.19, 0.25, 1)

    local stepScroll = CreateFrame("ScrollFrame", "EzSeqStepsScroll", seqBg, "UIPanelScrollFrameTemplate")
    stepScroll:SetPoint("TOPLEFT", 8, -8)
    stepScroll:SetPoint("BOTTOMRIGHT", -18, 8)
    stripScrollBar("EzSeqStepsScroll")

    stepScrollChild = CreateFrame("Frame", nil, stepScroll)
    stepScrollChild:SetSize(610, 10)
    stepScroll:SetScrollChild(stepScrollChild)

    addStepBtn = createFlatButton(stepScrollChild, "+ Add Step", 110, 22, "blue")
    addStepBtn:SetScript("OnClick", function()
        EZS.PlayClick()
        SyncUIToWorkingCopy()
        stepData[#stepData + 1] = EZS:EnsureStepDefaults({ spell = "", actionType = "spell", target = "default", modifier = "none", every = 1, resetTgt = true, chained = false })
        RefreshStepRows()
    end)

    -- Pre-Macro List
    local preLbl = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    preLbl:SetPoint("TOPLEFT", seqBg, "BOTTOMLEFT", 0, -12)
    preLbl:SetText("Pre-Macro (runs before every step)")

    local prePreset = createFlatButton(mainFrame, "+ /startattack", 92, 18)
    prePreset:SetPoint("LEFT", preLbl, "RIGHT", 10, 0)
    prePreset:SetScript("OnClick", function()
        EZS.PlayClick()
        syncActionPool(preRows, preRowFrames)
        preRows[#preRows + 1] = { actionType = "raw", text = "/startattack" }
        RefreshPreRows()
    end)

    local preBg = CreateFrame("Frame", nil, mainFrame, BACKDROP_TEMPLATE)
    preBg:SetSize(640, 74)
    preBg:SetPoint("TOPLEFT", preLbl, "BOTTOMLEFT", 0, -4)
    applyBackdrop(preBg, 0.04, 0.05, 0.07, 1, 0.16, 0.19, 0.25, 1)

    local preScroll = CreateFrame("ScrollFrame", "EzSeqPreScroll", preBg, "UIPanelScrollFrameTemplate")
    preScroll:SetPoint("TOPLEFT", 6, -6)
    preScroll:SetPoint("BOTTOMRIGHT", -18, 6)
    stripScrollBar("EzSeqPreScroll")
    preScrollChild = CreateFrame("Frame", nil, preScroll)
    preScrollChild:SetSize(606, 10)
    preScroll:SetScrollChild(preScrollChild)

    preAddBtn = createFlatButton(preScrollChild, "+ Add Pre-Action", 120, 18)
    preAddBtn:SetScript("OnClick", function()
        EZS.PlayClick()
        syncActionPool(preRows, preRowFrames)
        preRows[#preRows + 1] = { actionType = "spell", text = "" }
        RefreshPreRows()
    end)

    -- Post-Macro List
    local postLbl = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    postLbl:SetPoint("TOPLEFT", preBg, "BOTTOMLEFT", 0, -10)
    postLbl:SetText("Post-Macro (runs after every step)")

    local trinket1Btn = createFlatButton(mainFrame, "+ Trinket 1 (13)", 98, 18)
    trinket1Btn:SetPoint("LEFT", postLbl, "RIGHT", 10, 0)
    trinket1Btn:SetScript("OnClick", function()
        EZS.PlayClick()
        syncActionPool(postRows, postRowFrames)
        postRows[#postRows + 1] = { actionType = "raw", text = "/use [combat] 13" }
        RefreshPostRows()
    end)

    local trinket2Btn = createFlatButton(mainFrame, "+ Trinket 2 (14)", 98, 18)
    trinket2Btn:SetPoint("LEFT", trinket1Btn, "RIGHT", 6, 0)
    trinket2Btn:SetScript("OnClick", function()
        EZS.PlayClick()
        syncActionPool(postRows, postRowFrames)
        postRows[#postRows + 1] = { actionType = "raw", text = "/use [combat] 14" }
        RefreshPostRows()
    end)

    local postBg = CreateFrame("Frame", nil, mainFrame, BACKDROP_TEMPLATE)
    postBg:SetSize(640, 74)
    postBg:SetPoint("TOPLEFT", postLbl, "BOTTOMLEFT", 0, -4)
    applyBackdrop(postBg, 0.04, 0.05, 0.07, 1, 0.16, 0.19, 0.25, 1)

    local postScroll = CreateFrame("ScrollFrame", "EzSeqPostScroll", postBg, "UIPanelScrollFrameTemplate")
    postScroll:SetPoint("TOPLEFT", 6, -6)
    postScroll:SetPoint("BOTTOMRIGHT", -18, 6)
    stripScrollBar("EzSeqPostScroll")
    postScrollChild = CreateFrame("Frame", nil, postScroll)
    postScrollChild:SetSize(606, 10)
    postScroll:SetScrollChild(postScrollChild)

    postAddBtn = createFlatButton(postScrollChild, "+ Add Post-Action", 120, 18)
    postAddBtn:SetScript("OnClick", function()
        EZS.PlayClick()
        syncActionPool(postRows, postRowFrames)
        postRows[#postRows + 1] = { actionType = "spell", text = "" }
        RefreshPostRows()
    end)

    -- Settings Row
    chkResetCombat = createFlatCheckbox(mainFrame, 18)
    chkResetCombat:SetPoint("TOPLEFT", postBg, "BOTTOMLEFT", 0, -14)
    local rcLbl = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rcLbl:SetPoint("LEFT", chkResetCombat, "RIGHT", 6, 0)
    rcLbl:SetText("Reset on Combat End")

    chkResetTarget = createFlatCheckbox(mainFrame, 18)
    chkResetTarget:SetPoint("LEFT", rcLbl, "RIGHT", 18, 0)
    local rtLbl = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rtLbl:SetPoint("LEFT", chkResetTarget, "RIGHT", 6, 0)
    rtLbl:SetText("Reset on Target")

    stepFuncBtn = createFlatButton(mainFrame, "Sequential", 82, 22)
    stepFuncBtn:SetPoint("LEFT", rtLbl, "RIGHT", 20, 0)
    stepFuncBtn:SetScript("OnClick", function(self)
        EZS.PlayClick()
        self:SetText(self:GetText() == "Sequential" and "Priority" or "Sequential")
    end)
    attachTooltip(stepFuncBtn, "Step Function", "Sequential: cycles 1, 2, 3 evenly.\nPriority: pyramid weighting (1, 1–2, 1–3, ...) favoring top slots.")

    local iconLbl = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    iconLbl:SetPoint("LEFT", stepFuncBtn, "RIGHT", 18, 0)
    iconLbl:SetText("Icon:")

    local iconFrame
    iconFrame, iconOverrideInput = createFlatInput(mainFrame, 118, 22)
    iconFrame:SetPoint("LEFT", iconLbl, "RIGHT", 6, 0)
    attachTooltip(iconFrame, "Icon Override", "Leave blank to show the live next ready spell (and held modifier overlay).\nEnter a spell/item name or icon ID to pin a static icon.")

    -- Footer Buttons
    local saveBtn = createFlatButton(mainFrame, "Save", 72, 26, "green")
    saveBtn:SetPoint("BOTTOMLEFT", 20, 16)
    saveBtn:SetScript("OnClick", function()
        EZS.PlayClick()
        SyncUIToWorkingCopy()
        local saved = EZS:SaveSequence(activeSeq)
        if saved then
            seqSelectBtn:SetText(saved.name)
            RefreshHeaderBindings()
            EZS:Print("Saved '" .. saved.name .. "'.")
        end
    end)

    local newBtn = createFlatButton(mainFrame, "New", 64, 26, "blue")
    newBtn:SetPoint("LEFT", saveBtn, "RIGHT", 6, 0)
    newBtn:SetScript("OnClick", function()
        EZS.PlayClick()
        LoadSequenceIntoUI(EZS:NewSequence("New Sequence", EZS:GetPlayerClassID()))
    end)

    local delBtn = createFlatButton(mainFrame, "Delete", 70, 26, "red")
    delBtn:SetPoint("LEFT", newBtn, "RIGHT", 6, 0)
    delBtn:SetScript("OnClick", function()
        EZS.PlayClick()
        if activeSeq and EZS:GetSequence(activeSeq.id) then
            local name = activeSeq.name
            if EZS:DeleteSequence(activeSeq.id) then
                EZS:Print("Deleted '" .. name .. "'.")
                local list = EZS:ListSequencesForPlayer(false)
                LoadSequenceIntoUI(list[1] or EZS:NewSequence("New Sequence", EZS:GetPlayerClassID()))
            end
        end
    end)

    local ieBtn = createFlatButton(mainFrame, "Import / Export", 112, 26, "blue")
    ieBtn:SetPoint("BOTTOMRIGHT", -20, 16)
    ieBtn:SetScript("OnClick", function()
        EZS.PlayClick()
        ensureModal()
        SyncUIToWorkingCopy()
        modalTitle:SetText("Import / Export Share String (EZS1 or legacy AS)")
        modalEditBox:SetText(EZS:ExportSequence(activeSeq))
        modalEditBox:HighlightText()
        modalActionBtn:SetText("Import String")
        modalActionBtn:Show()
        modalActionBtn:SetScript("OnClick", function()
            EZS.PlayClick()
            local seq, err = EZS:ImportSequence(modalEditBox:GetText() or "")
            if seq then
                EZS:SaveSequence(seq)
                LoadSequenceIntoUI(seq)
                EZS:Print("Imported '" .. seq.name .. "'.")
                modalFrame:Hide()
            else
                EZS:Print("|cFFFF5555Import failed:|r " .. tostring(err))
            end
        end)
        modalFrame:Show()
    end)

    local previewBtn = createFlatButton(mainFrame, "Compiled Preview", 122, 26)
    previewBtn:SetPoint("RIGHT", ieBtn, "LEFT", -6, 0)
    previewBtn:SetScript("OnClick", function()
        EZS.PlayClick()
        ensureModal()
        SyncUIToWorkingCopy()
        local compiled = EZS:CompileSequence(activeSeq)
        modalTitle:SetText("Compiled Output Preview")
        modalEditBox:SetText(compiled.previewText or "")
        modalEditBox:HighlightText(0, 0)
        modalActionBtn:Hide()
        modalFrame:Show()
    end)

    mainFrame:Hide()
end

EZS:RegisterCallback("BINDINGS_CHANGED", function()
    if mainFrame and mainFrame:IsShown() then
        RefreshHeaderBindings()
    end
end)

EZS:RegisterCallback("SEQUENCE_SAVED", function(seqId)
    if mainFrame and mainFrame:IsShown() and activeSeq and activeSeq.id == seqId then
        RefreshHeaderBindings()
    end
end)

function EZS:ToggleUI(forceShow)
    ensureMainFrame()
    if forceShow or not mainFrame:IsShown() then
        if not activeSeq then
            local initial = (self.charDb and self.charDb.lastSequenceId and self:GetSequence(self.charDb.lastSequenceId))
            if not initial then
                local list = self:ListSequencesForPlayer(false)
                initial = list[1]
            end
            LoadSequenceIntoUI(initial)
        else
            RefreshHeaderBindings()
        end
        mainFrame:Show()
    else
        mainFrame:Hide()
    end
end

function EZS:OpenUIWithSequence(seqId)
    ensureMainFrame()
    local seq = self:GetSequence(seqId)
    if seq then
        LoadSequenceIntoUI(seq)
    end
    mainFrame:Show()
end
