-- EzSequencer: Out-of-combat sequence compiler, sweep-interval throttler & secure executor buttons.
local _, EZS = ...

EZS.executors = {}    -- [seqId] = SecureActionButton frame
EZS.compiled = {}     -- [seqId] = compiled metadata table
EZS.pendingRebuild = false

local CLICK_SNIPPET = [[
    -- 1. Stateless modifier intercept: fires overlay immediately without advancing rotation or burning sweeps.
    if IsShiftKeyDown() then
        local mm = self:GetAttribute("modMacro_shift")
        if mm and mm ~= "" then
            self:SetAttribute("macrotext", mm)
            self:CallMethod("UpdateVisuals")
            return
        end
    end
    if IsControlKeyDown() then
        local mm = self:GetAttribute("modMacro_ctrl")
        if mm and mm ~= "" then
            self:SetAttribute("macrotext", mm)
            self:CallMethod("UpdateVisuals")
            return
        end
    end
    if IsAltKeyDown() then
        local mm = self:GetAttribute("modMacro_alt")
        if mm and mm ~= "" then
            self:SetAttribute("macrotext", mm)
            self:CallMethod("UpdateVisuals")
            return
        end
    end

    -- 2. Bounded sweep-interval search across unrolled order[1..orderLen].
    local orderLen = self:GetAttribute("orderLen") or 1
    local pos = self:GetAttribute("pos") or 1
    local sweep = self:GetAttribute("sweep") or 1
    local chosenStep = nil
    local minReady = nil

    for _ = 1, orderLen do
        local stepIdx = self:GetAttribute("order_" .. pos) or 1
        local readyAt = self:GetAttribute("readySweep_" .. stepIdx) or 0
        if sweep >= readyAt then
            chosenStep = stepIdx
            local every = self:GetAttribute("every_" .. stepIdx) or 1
            if every > 1 then
                self:SetAttribute("readySweep_" .. stepIdx, sweep + every)
            end
            pos = pos + 1
            if pos > orderLen then
                pos = 1
                sweep = sweep + 1
            end
            break
        end
        if not minReady or readyAt < minReady then
            minReady = readyAt
        end
        pos = pos + 1
        if pos > orderLen then
            pos = 1
            sweep = sweep + 1
        end
    end

    -- Edge case: every step is currently throttled. Jump sweep forward to minReady so it never deadlocks.
    if not chosenStep then
        if minReady and minReady > sweep then
            sweep = minReady
        end
        for _ = 1, orderLen do
            local stepIdx = self:GetAttribute("order_" .. pos) or 1
            local readyAt = self:GetAttribute("readySweep_" .. stepIdx) or 0
            pos = pos + 1
            local wrapped = false
            if pos > orderLen then
                pos = 1
                wrapped = true
            end
            if sweep >= readyAt then
                chosenStep = stepIdx
                local every = self:GetAttribute("every_" .. stepIdx) or 1
                if every > 1 then
                    self:SetAttribute("readySweep_" .. stepIdx, sweep + every)
                end
                if wrapped then
                    sweep = sweep + 1
                end
                break
            end
            if wrapped then
                sweep = sweep + 1
            end
        end
    end

    if not chosenStep then
        chosenStep = self:GetAttribute("order_" .. pos) or 1
        pos = pos + 1
        if pos > orderLen then
            pos = 1
            sweep = sweep + 1
        end
    end

    self:SetAttribute("macrotext", self:GetAttribute("macro_" .. chosenStep) or "")
    self:SetAttribute("pos", pos)
    self:SetAttribute("sweep", sweep)

    -- 3. Look ahead to the next unthrottled step for live action-button visuals (read-only).
    local pPos = pos
    local pSweep = sweep
    local previewStep = nil
    local pMinReady = nil
    for _ = 1, orderLen do
        local cand = self:GetAttribute("order_" .. pPos) or 1
        local readyAt = self:GetAttribute("readySweep_" .. cand) or 0
        if pSweep >= readyAt then
            previewStep = cand
            break
        end
        if not pMinReady or readyAt < pMinReady then
            pMinReady = readyAt
        end
        pPos = pPos + 1
        if pPos > orderLen then
            pPos = 1
            pSweep = pSweep + 1
        end
    end
    if not previewStep then
        if pMinReady and pMinReady > pSweep then
            pSweep = pMinReady
        end
        for _ = 1, orderLen do
            local cand = self:GetAttribute("order_" .. pPos) or 1
            local readyAt = self:GetAttribute("readySweep_" .. cand) or 0
            if pSweep >= readyAt then
                previewStep = cand
                break
            end
            pPos = pPos + 1
            if pPos > orderLen then
                pPos = 1
                pSweep = pSweep + 1
            end
        end
    end
    self:SetAttribute("activeStep", previewStep or (self:GetAttribute("order_" .. pos) or 1))
    self:CallMethod("UpdateVisuals")
]]

local function formatSlashLine(line)
    local lower = string.lower(line)
    if not lower:match("^/cast") and not lower:match("^/use") then
        return line
    end
    if lower:match("nochanneling") then
        return line
    end
    local prefix, bracket, rest = line:match("^(/%a+%s*)(%[.-%])%s*(.*)")
    if bracket then
        local inner = EZS.Trim(string.sub(bracket, 2, -2))
        if inner == "" then
            return prefix .. "[nochanneling] " .. rest
        end
        return prefix .. "[nochanneling, " .. inner .. "] " .. rest
    end
    local prefix2, rest2 = line:match("^(/%a+%s+)(.+)")
    if prefix2 and rest2 then
        return prefix2 .. "[nochanneling] " .. rest2
    end
    return line
end

local function formatPrePostRow(row)
    if type(row) ~= "table" then return nil end
    local text = EZS.Trim(row.text or "")
    if text == "" or text:match("^%-%-") then
        return nil
    end
    if string.sub(text, 1, 1) == "/" or row.actionType == "raw" then
        return formatSlashLine(text)
    end
    if row.actionType == "item" then
        local cleaned = EZS.StripBrackets(text)
        if cleaned == "" then return nil end
        return "/use [nochanneling] " .. cleaned
    end
    -- Spell row: auto-prefix /cast [nochanneling] and resolve base name
    local castText = EZS:ResolveCastableSpell(text, nil)
    if castText == "" then return nil end
    return "/cast [nochanneling] " .. castText
end

local function buildCondition(target, mod)
    local parts = {}
    if target and target ~= "" and target ~= "default" then
        parts[#parts + 1] = "@" .. target
    end
    if mod == "shift" or mod == "ctrl" or mod == "alt" then
        parts[#parts + 1] = "mod:" .. mod
    elseif mod ~= "any" then
        parts[#parts + 1] = "nomod"
    end
    parts[#parts + 1] = "nochanneling"
    return "[" .. table.concat(parts, ", ") .. "]"
end

local function buildOrder(count, stepFunction)
    local order = {}
    if count <= 0 then
        order[1] = 1
        return order
    end
    if stepFunction == "Priority" then
        for limit = 1, count do
            for step = 1, limit do
                order[#order + 1] = step
            end
        end
    else
        for step = 1, count do
            order[#order + 1] = step
        end
    end
    return order
end

--- Pure compiler: transforms a sequence data record into macro strings, unrolled step order,
--- modifier overlay macros, and visual metadata for live action-bar display.
function EZS:CompileSequence(seq)
    local preLines = {}
    if type(seq.preActions) == "table" then
        for i = 1, #seq.preActions do
            local line = formatPrePostRow(seq.preActions[i])
            if line then preLines[#preLines + 1] = line end
        end
    end

    local postLines = {}
    if type(seq.postActions) == "table" then
        for i = 1, #seq.postActions do
            local line = formatPrePostRow(seq.postActions[i])
            if line then postLines[#postLines + 1] = line end
        end
    end

    local groupedSteps = {}
    local modifierOverlayLines = {}
    local overlayOnlyByMod = { shift = {}, ctrl = {}, alt = {} }
    local overlayByMod = {}

    if type(seq.steps) == "table" then
        for i = 1, #seq.steps do
            local raw = seq.steps[i]
            if type(raw) == "table" and not raw.disabled then
                local cleaned = EZS.StripBrackets(raw.spell or "")
                if cleaned ~= "" then
                    local actionType = (raw.actionType == "item") and "item" or "spell"
                    local mod = type(raw.modifier) == "string" and string.lower(raw.modifier) or "none"
                    local target = (type(raw.target) == "string" and raw.target ~= "") and raw.target or "default"
                    local resolved = self:ResolveActionIconAndID(actionType, cleaned, raw.rank)
                    local castTarget = (actionType == "item") and cleaned or (resolved.castText or cleaned)

                    if raw.chained and #groupedSteps > 0 then
                        local parent = groupedSteps[#groupedSteps]
                        parent.chainList[#parent.chainList + 1] = castTarget
                        if raw.resetTgt == false then
                            parent.resetTgt = false
                        end
                    elseif mod == "shift" or mod == "ctrl" or mod == "alt" then
                        local cmd = (actionType == "item") and "/use" or "/cast"
                        local line = cmd .. " " .. buildCondition(target, mod) .. " " .. castTarget
                        modifierOverlayLines[#modifierOverlayLines + 1] = line
                        overlayOnlyByMod[mod][#overlayOnlyByMod[mod] + 1] = line
                        if not overlayByMod[mod] then
                            overlayByMod[mod] = {
                                actionType = actionType,
                                name = castTarget,
                                spellID = resolved.spellID,
                                itemID = resolved.itemID,
                                iconID = resolved.iconID or EZS.FALLBACK_ICON,
                                subtext = resolved.subtext,
                            }
                        end
                    else
                        local every = math.max(1, math.min(99, math.floor(tonumber(raw.every) or 1)))
                        groupedSteps[#groupedSteps + 1] = {
                            actionType = actionType,
                            name = castTarget,
                            chainList = { castTarget },
                            spellID = resolved.spellID,
                            itemID = resolved.itemID,
                            iconID = resolved.iconID or EZS.FALLBACK_ICON,
                            subtext = resolved.subtext,
                            target = target,
                            mod = (mod == "any") and "any" or "none",
                            every = every,
                            resetTgt = (raw.resetTgt ~= false),
                        }
                    end
                end
            end
        end
    end

    local baseSteps = {}
    if #groupedSteps == 0 then
        local lines = {}
        for i = 1, #preLines do lines[#lines + 1] = preLines[i] end
        for i = 1, #modifierOverlayLines do lines[#lines + 1] = modifierOverlayLines[i] end
        for i = 1, #postLines do lines[#lines + 1] = postLines[i] end
        baseSteps[1] = {
            macro = table.concat(lines, "\n"),
            actionType = "spell",
            name = seq.name or "Empty Sequence",
            iconID = EZS.FALLBACK_ICON,
            every = 1,
            resetTgt = false,
            isEmpty = (#lines == 0),
        }
    else
        for i = 1, #groupedSteps do
            local g = groupedSteps[i]
            local cond = buildCondition(g.target, g.mod)
            local mainLine
            if #g.chainList > 1 then
                local resetClause = g.resetTgt and "combat/target" or "combat"
                mainLine = "/castsequence " .. cond .. " reset=" .. resetClause .. " " .. table.concat(g.chainList, ", ")
            else
                local cmd = (g.actionType == "item") and "/use" or "/cast"
                mainLine = cmd .. " " .. cond .. " " .. g.name
            end

            local lines = {}
            for j = 1, #preLines do lines[#lines + 1] = preLines[j] end
            for j = 1, #modifierOverlayLines do lines[#lines + 1] = modifierOverlayLines[j] end
            lines[#lines + 1] = mainLine
            for j = 1, #postLines do lines[#lines + 1] = postLines[j] end

            baseSteps[i] = {
                macro = table.concat(lines, "\n"),
                actionType = g.actionType,
                name = g.name,
                spellID = g.spellID,
                itemID = g.itemID,
                iconID = g.iconID,
                subtext = g.subtext,
                every = g.every,
                resetTgt = g.resetTgt,
            }
        end
    end

    local modMacros = {}
    for _, mod in ipairs({ "shift", "ctrl", "alt" }) do
        local list = overlayOnlyByMod[mod]
        if #list > 0 then
            local lines = {}
            for j = 1, #preLines do lines[#lines + 1] = preLines[j] end
            for j = 1, #list do lines[#lines + 1] = list[j] end
            for j = 1, #postLines do lines[#lines + 1] = postLines[j] end
            modMacros[mod] = table.concat(lines, "\n")
        else
            modMacros[mod] = ""
        end
    end

    local order = buildOrder(#baseSteps, seq.stepFunction)

    -- Build human-readable compiled preview text for the UI inspector modal.
    local preview = {}
    preview[#preview + 1] = "-- " .. (seq.name or "Sequence") .. " (" .. (seq.stepFunction or "Sequential") .. ", " .. tostring(#baseSteps) .. " step(s), " .. tostring(#order) .. " slots in cycle)"
    for _, mod in ipairs({ "shift", "ctrl", "alt" }) do
        if modMacros[mod] ~= "" then
            preview[#preview + 1] = ""
            preview[#preview + 1] = "[MOD OVERLAY: " .. string.upper(mod) .. "]"
            preview[#preview + 1] = modMacros[mod]
        end
    end
    for i = 1, #baseSteps do
        local st = baseSteps[i]
        local tag = (st.every and st.every > 1) and ("  (every " .. st.every .. " sweeps" .. (st.resetTgt and ", tgt reset" or "") .. ")") or ""
        preview[#preview + 1] = ""
        preview[#preview + 1] = "[STEP " .. i .. "]" .. tag
        preview[#preview + 1] = st.macro ~= "" and st.macro or "-- (empty)"
    end

    return {
        id = seq.id,
        baseSteps = baseSteps,
        order = order,
        modMacros = modMacros,
        overlayByMod = overlayByMod,
        previewText = table.concat(preview, "\n"),
    }
end

function EZS:OnExecutorStepChanged(btn)
    if not btn then return end
    local seqId = btn._ezsSeqId
    if seqId and self.RefreshVisualsForSequence then
        self:RefreshVisualsForSequence(seqId)
    end
end

function EZS:CreateOrUpdateExecutor(seq)
    if not seq or not seq.id then return nil end
    local compiled = self:CompileSequence(seq)
    self.compiled[seq.id] = compiled

    if InCombatLockdown and InCombatLockdown() then
        self.pendingRebuild = true
        return self.executors[seq.id]
    end

    local execName = "EzSeqExec_" .. seq.id
    local btn = self.executors[seq.id] or _G[execName]
    if not btn then
        btn = CreateFrame("Button", execName, nil, "SecureActionButtonTemplate,SecureHandlerBaseTemplate")
        btn:SetAttribute("type", "macro")
        btn:RegisterForClicks("AnyUp")
        btn:SetAttribute("useOnKeyDown", false)
        btn.UpdateVisuals = function(frame)
            EZS:OnExecutorStepChanged(frame)
        end
    end

    if not btn._ezsWrapped then
        btn._ezsWrapped = true
        btn:WrapScript(btn, "OnClick", CLICK_SNIPPET)
    end

    btn._ezsSeqId = seq.id
    self.executors[seq.id] = btn

    -- Clean out stale attributes from any longer previous build
    local oldBase = tonumber(btn:GetAttribute("baseCount")) or 0
    for i = 1, oldBase do
        btn:SetAttribute("macro_" .. i, nil)
        btn:SetAttribute("every_" .. i, nil)
        btn:SetAttribute("resetTgt_" .. i, nil)
        btn:SetAttribute("readySweep_" .. i, nil)
    end
    local oldOrder = tonumber(btn:GetAttribute("orderLen")) or 0
    for i = 1, oldOrder do
        btn:SetAttribute("order_" .. i, nil)
    end

    local baseCount = #compiled.baseSteps
    for i = 1, baseCount do
        local st = compiled.baseSteps[i]
        btn:SetAttribute("macro_" .. i, st.macro or "")
        btn:SetAttribute("every_" .. i, st.every or 1)
        btn:SetAttribute("resetTgt_" .. i, st.resetTgt and true or false)
        btn:SetAttribute("readySweep_" .. i, 0)
    end

    local orderLen = #compiled.order
    for i = 1, orderLen do
        btn:SetAttribute("order_" .. i, compiled.order[i])
    end

    btn:SetAttribute("baseCount", baseCount)
    btn:SetAttribute("orderLen", orderLen)
    btn:SetAttribute("modMacro_shift", compiled.modMacros.shift or "")
    btn:SetAttribute("modMacro_ctrl", compiled.modMacros.ctrl or "")
    btn:SetAttribute("modMacro_alt", compiled.modMacros.alt or "")
    btn:SetAttribute("pos", 1)
    btn:SetAttribute("sweep", 1)
    local firstStep = compiled.order[1] or 1
    btn:SetAttribute("activeStep", firstStep)
    btn:SetAttribute("macrotext", compiled.baseSteps[firstStep] and compiled.baseSteps[firstStep].macro or "")
    btn._resetCombat = (seq.resetCombat ~= false)
    btn._resetTarget = (seq.resetTarget == true)

    return btn
end

function EZS:RebuildAllSequences()
    if InCombatLockdown and InCombatLockdown() then
        self.pendingRebuild = true
        return
    end
    self.pendingRebuild = false
    if not self.db or not self.db.sequences then return end
    for _, seq in pairs(self.db.sequences) do
        if self:IsSequenceForPlayer(seq) then
            self:CreateOrUpdateExecutor(seq)
        else
            -- Keep compiled preview available even for other-class sequences
            self.compiled[seq.id] = self:CompileSequence(seq)
        end
    end
    if self.RefreshAllVisuals then
        self:RefreshAllVisuals()
    end
end

function EZS:ResetExecutor(seqId, resetAllSteps, forceResetPos)
    if InCombatLockdown and InCombatLockdown() then return end
    local btn = self.executors[seqId]
    if not btn then return end
    local baseCount = tonumber(btn:GetAttribute("baseCount")) or 0
    for i = 1, baseCount do
        if resetAllSteps or btn:GetAttribute("resetTgt_" .. i) then
            btn:SetAttribute("readySweep_" .. i, 0)
        end
    end
    if forceResetPos then
        local firstStep = tonumber(btn:GetAttribute("order_1")) or 1
        btn:SetAttribute("pos", 1)
        btn:SetAttribute("sweep", 1)
        btn:SetAttribute("activeStep", firstStep)
        btn:SetAttribute("macrotext", btn:GetAttribute("macro_" .. firstStep) or "")
    end
    if self.RefreshVisualsForSequence then
        self:RefreshVisualsForSequence(seqId)
    end
end

function EZS:ResetAllExecutors(forceResetPos)
    if InCombatLockdown and InCombatLockdown() then return end
    for seqId in pairs(self.executors) do
        self:ResetExecutor(seqId, true, forceResetPos)
    end
end

--- Resolves the display action { iconID, spellID, itemID, name, subtext, isOverlay } for a sequence.
function EZS:GetDisplayActionForSequence(seqId)
    local seq = self:GetSequence(seqId)
    local compiled = self.compiled[seqId]
    if not seq or not compiled then
        return { iconID = EZS.FALLBACK_ICON, name = "Unknown" }
    end

    -- Explicit custom pinned icon overrides dynamic next-step display.
    if seq.icon and seq.icon ~= "" then
        local numIcon = tonumber(seq.icon)
        if numIcon and numIcon > 0 then
            return { iconID = numIcon, name = seq.name }
        end
        local resolved = self:ResolveActionIconAndID("spell", seq.icon, nil)
        if resolved.iconID == EZS.FALLBACK_ICON then
            local itemRes = self:ResolveActionIconAndID("item", seq.icon, nil)
            if itemRes.iconID ~= EZS.FALLBACK_ICON then
                resolved = itemRes
            end
        end
        return {
            iconID = resolved.iconID or EZS.FALLBACK_ICON,
            spellID = resolved.spellID,
            itemID = resolved.itemID,
            subtext = resolved.subtext,
            name = seq.name,
        }
    end

    -- Live modifier overlay preview while holding Shift / Ctrl / Alt.
    if IsShiftKeyDown and IsShiftKeyDown() and compiled.overlayByMod.shift then
        local ov = compiled.overlayByMod.shift
        return {
            iconID = ov.iconID or EZS.FALLBACK_ICON,
            spellID = ov.spellID,
            itemID = ov.itemID,
            subtext = ov.subtext,
            name = ov.name,
            isOverlay = true,
        }
    end
    if IsControlKeyDown and IsControlKeyDown() and compiled.overlayByMod.ctrl then
        local ov = compiled.overlayByMod.ctrl
        return {
            iconID = ov.iconID or EZS.FALLBACK_ICON,
            spellID = ov.spellID,
            itemID = ov.itemID,
            subtext = ov.subtext,
            name = ov.name,
            isOverlay = true,
        }
    end
    if IsAltKeyDown and IsAltKeyDown() and compiled.overlayByMod.alt then
        local ov = compiled.overlayByMod.alt
        return {
            iconID = ov.iconID or EZS.FALLBACK_ICON,
            spellID = ov.spellID,
            itemID = ov.itemID,
            subtext = ov.subtext,
            name = ov.name,
            isOverlay = true,
        }
    end

    local exec = self.executors[seqId]
    local activeStep = (exec and tonumber(exec:GetAttribute("activeStep"))) or (compiled.order[1] or 1)
    local stepData = compiled.baseSteps[activeStep] or compiled.baseSteps[1]
    if not stepData then
        return { iconID = EZS.FALLBACK_ICON, name = seq.name }
    end
    return stepData
end

function EZS:DeleteSequence(seqId)
    if not seqId or not self.db then return false end
    if InCombatLockdown and InCombatLockdown() then
        self:Print("Cannot delete a sequence while in combat.")
        return false
    end

    if self.UnbindSequenceEverywhere then
        self:UnbindSequenceEverywhere(seqId)
    end

    local btn = self.executors[seqId] or _G["EzSeqExec_" .. seqId]
    if btn then
        local oldBase = tonumber(btn:GetAttribute("baseCount")) or 0
        for i = 1, oldBase do
            btn:SetAttribute("macro_" .. i, nil)
            btn:SetAttribute("every_" .. i, nil)
            btn:SetAttribute("resetTgt_" .. i, nil)
            btn:SetAttribute("readySweep_" .. i, nil)
        end
        local oldOrder = tonumber(btn:GetAttribute("orderLen")) or 0
        for i = 1, oldOrder do
            btn:SetAttribute("order_" .. i, nil)
        end
        btn:SetAttribute("macrotext", "")
        btn:SetAttribute("modMacro_shift", "")
        btn:SetAttribute("modMacro_ctrl", "")
        btn:SetAttribute("modMacro_alt", "")
        btn:SetAttribute("baseCount", 0)
        btn:SetAttribute("orderLen", 0)
        btn._ezsSeqId = nil
    end

    self.executors[seqId] = nil
    self.compiled[seqId] = nil
    self.db.sequences[seqId] = nil
    if self.charDb and self.charDb.lastSequenceId == seqId then
        self.charDb.lastSequenceId = nil
    end
    self:Fire("SEQUENCE_DELETED", seqId)
    return true
end

---------------------------------------------------------------------------
-- Combat & Target Reset Events
---------------------------------------------------------------------------
EZS:On("PLAYER_REGEN_ENABLED", function()
    if EZS.pendingRebuild then
        EZS:RebuildAllSequences()
    end
    for seqId, btn in pairs(EZS.executors) do
        -- Clear all sweep-throttle counters between fights so DoTs always fire immediately on next pull.
        EZS:ResetExecutor(seqId, true, btn._resetCombat == true)
    end
end)

EZS:On("PLAYER_TARGET_CHANGED", function()
    if InCombatLockdown and InCombatLockdown() then return end
    for seqId, btn in pairs(EZS.executors) do
        EZS:ResetExecutor(seqId, false, btn._resetTarget == true)
    end
end)

EZS:On("MODIFIER_STATE_CHANGED", function()
    if EZS.RefreshAllVisuals then
        EZS:RefreshAllVisuals()
    end
end)
