local _, NS = ...

local DEFAULT_TEMPLATE = "Missing buffs: {buffs} please!"

local ALL_BUFFS = {{
    key = "FORTITUDE",
    label = "Power Word: Fortitude (Priest)",
    class = "PRIEST",
    requestText = "Fortitude",
    validNames = {
        ["Power Word: Fortitude"] = true,
        ["Prayer of Fortitude"] = true
    }
}, {
    key = "SPIRIT",
    label = "Divine Spirit (Priest)",
    class = "PRIEST",
    requestText = "Spirit",
    validNames = {
        ["Divine Spirit"] = true,
        ["Prayer of Spirit"] = true
    }
}, {
    key = "SHADOWPROT",
    label = "Shadow Protection (Priest)",
    class = "PRIEST",
    requestText = "Shadow Protection",
    validNames = {
        ["Shadow Protection"] = true,
        ["Prayer of Shadow Protection"] = true
    }
}, {
    key = "INTELLECT",
    label = "Arcane Intellect (Mage)",
    class = "MAGE",
    requestText = "Arcane Intellect",
    validNames = {
        ["Arcane Intellect"] = true,
        ["Arcane Brilliance"] = true
    }
}, {
    key = "MOTW",
    label = "Mark of the Wild (Druid)",
    class = "DRUID",
    requestText = "Mark of the Wild",
    validNames = {
        ["Mark of the Wild"] = true,
        ["Gift of the Wild"] = true
    }
}, {
    key = "THORNS",
    label = "Thorns (Druid)",
    class = "DRUID",
    requestText = "Thorns",
    validNames = {
        ["Thorns"] = true
    }
}, {
    key = "BOK",
    label = "Blessing of Kings (Paladin)",
    class = "PALADIN",
    requestText = "Blessing of Kings",
    validNames = {
        ["Blessing of Kings"] = true,
        ["Greater Blessing of Kings"] = true
    }
}, {
    key = "BOM",
    label = "Blessing of Might (Paladin)",
    class = "PALADIN",
    requestText = "Blessing of Might",
    validNames = {
        ["Blessing of Might"] = true,
        ["Greater Blessing of Might"] = true
    }
}, {
    key = "BOW",
    label = "Blessing of Wisdom (Paladin)",
    class = "PALADIN",
    requestText = "Blessing of Wisdom",
    validNames = {
        ["Blessing of Wisdom"] = true,
        ["Greater Blessing of Wisdom"] = true
    }
}, {
    key = "BOS",
    label = "Blessing of Salvation (Paladin)",
    class = "PALADIN",
    requestText = "Blessing of Salvation",
    validNames = {
        ["Blessing of Salvation"] = true,
        ["Greater Blessing of Salvation"] = true
    }
}, {
    key = "BOSANC",
    label = "Blessing of Sanctuary (Paladin)",
    class = "PALADIN",
    requestText = "Blessing of Sanctuary",
    validNames = {
        ["Blessing of Sanctuary"] = true,
        ["Greater Blessing of Sanctuary"] = true
    }
}}

local CLASS_RECOMMENDED = {
    WARRIOR = {
        FORTITUDE = true,
        MOTW = true,
        THORNS = true
    },
    ROGUE = {
        FORTITUDE = true,
        MOTW = true
    },
    HUNTER = {
        FORTITUDE = true,
        MOTW = true,
        INTELLECT = true,
        SPIRIT = true
    },
    MAGE = {
        FORTITUDE = true,
        MOTW = true,
        INTELLECT = true,
        SPIRIT = true
    },
    WARLOCK = {
        FORTITUDE = true,
        MOTW = true,
        INTELLECT = true,
        SPIRIT = true
    },
    PRIEST = {
        FORTITUDE = true,
        MOTW = true,
        INTELLECT = true,
        SPIRIT = true
    },
    DRUID = {
        FORTITUDE = true,
        MOTW = true,
        INTELLECT = true,
        SPIRIT = true,
        THORNS = true
    },
    SHAMAN = {
        FORTITUDE = true,
        MOTW = true,
        INTELLECT = true,
        SPIRIT = true
    },
    PALADIN = {
        FORTITUDE = true,
        MOTW = true,
        INTELLECT = true,
        SPIRIT = true,
        THORNS = true
    }
}

local PALADIN_PRIORITY = {
    WARRIOR = {"BOK", "BOM", "BOSANC", "BOW"},
    ROGUE = {"BOK", "BOM", "BOS", "BOW"},
    HUNTER = {"BOK", "BOM", "BOW", "BOS"},
    MAGE = {"BOK", "BOW", "BOS", "BOM"},
    WARLOCK = {"BOK", "BOW", "BOS", "BOM"},
    PRIEST = {"BOK", "BOW", "BOS", "BOM"},
    SHAMAN = {"BOK", "BOW", "BOS", "BOM"},
    DRUID = {"BOK", "BOM", "BOW", "BOS"},
    PALADIN = {"BOK", "BOM", "BOW", "BOS"}
}

local lastRequested = {}
local REQUEST_COOLDOWN = 30

local function FormatBuffMessage(template, buffsText)
    local msg = (template and template ~= "") and template or DEFAULT_TEMPLATE
    msg = msg:gsub("{buffs}", tostring(buffsText))
    return msg
end

local function GetGroupClassCounts()
    local counts = {}
    local _, playerClass = UnitClass("player")
    if playerClass then
        counts[playerClass] = 1
    end

    local numGroup = GetNumGroupMembers()
    local prefix = IsInRaid() and "raid" or "party"
    for i = 1, numGroup do
        local unit = (prefix == "party" and i == numGroup) and "player" or (prefix .. i)
        if UnitExists(unit) and UnitIsConnected(unit) and not UnitIsUnit(unit, "player") then
            local _, cls = UnitClass(unit)
            if cls then
                counts[cls] = (counts[cls] or 0) + 1
            end
        end
    end
    return counts, playerClass or "WARRIOR"
end

local function GetActivePlayerBuffNames()
    local active = {}
    AuraUtil.ForEachAura("player", "HELPFUL", nil, function(aura)
        if aura and not issecretvalue(aura.name) and aura.name then
            active[aura.name] = true
        end
    end, true)
    return active
end

local function IsBuffWanted(db, buff, playerClass, classCounts)
    local mode = db.overrides[buff.key] or "AUTO"
    if mode == "OFF" then
        return false
    end
    if (classCounts[buff.class] or 0) == 0 then
        return false
    end
    if mode == "ON" then
        return true
    end

    if buff.class == "PALADIN" then
        local paladinCount = classCounts["PALADIN"] or 0
        local prioList = PALADIN_PRIORITY[playerClass] or PALADIN_PRIORITY.WARRIOR
        local slot = 0
        for _, pKey in ipairs(prioList) do
            if (db.overrides[pKey] or "AUTO") ~= "OFF" then
                slot = slot + 1
                if slot <= paladinCount and pKey == buff.key then
                    return true
                end
            end
        end
        return false
    else
        local rec = CLASS_RECOMMENDED[playerClass] or {}
        return rec[buff.key] == true
    end
end

local function CheckAndRequestBuffs(db, force)
    if not db or not db.enabled then
        return
    end
    if InCombatLockdown() or UnitIsDeadOrGhost("player") then
        return
    end
    if NS.AreAurasRestricted() then
        return
    end
    if not NS.CanSendToChannel(db.channel) then
        return
    end

    local classCounts, playerClass = GetGroupClassCounts()
    local activeBuffs = GetActivePlayerBuffNames()
    local now = GetTime()
    local missingList = {}

    for _, buff in ipairs(ALL_BUFFS) do
        if IsBuffWanted(db, buff, playerClass, classCounts) then
            local hasBuff = false
            for validName in pairs(buff.validNames) do
                if activeBuffs[validName] then
                    hasBuff = true
                    break
                end
            end

            if not hasBuff then
                if force or not lastRequested[buff.key] or (now - lastRequested[buff.key]) >= REQUEST_COOLDOWN then
                    lastRequested[buff.key] = now
                    table.insert(missingList, buff.requestText)
                end
            end
        end
    end

    if #missingList > 0 then
        NS.SendAlert(FormatBuffMessage(db.template, table.concat(missingList, ", ")), db.channel, false)
    end
end

local MODE_LABELS = {
    AUTO = "|cff00ff00[Auto]|r",
    ON = "|cff3399ff[Force On]|r",
    OFF = "|cffff4444[Off]|r"
}

local function CycleMode(current)
    if current == "AUTO" then
        return "ON"
    elseif current == "ON" then
        return "OFF"
    else
        return "AUTO"
    end
end

local function CreateOptionsPanel(db)
    local panel = CreateFrame("Frame")
    panel.name = "Missing Buffs"

    local _, playerClass = UnitClass("player")
    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Missing Buffs (" .. (playerClass or "Auto") .. ")")

    local enableCB = CreateFrame("CheckButton", nil, panel, "InterfaceOptionsCheckButtonTemplate")
    enableCB:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    enableCB.Text:SetText("Enable Automatic Requests (Out of Combat)")
    enableCB:SetChecked(db.enabled)
    enableCB:SetScript("OnClick", function(self)
        db.enabled = self:GetChecked()
    end)
    NS.buffEnableCB = enableCB

    local checkNowBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    checkNowBtn:SetSize(115, 22)
    checkNowBtn:SetPoint("LEFT", enableCB.Text, "RIGHT", 14, 0)
    checkNowBtn:SetText("Check Now")
    checkNowBtn:SetScript("OnClick", function()
        CheckAndRequestBuffs(db, true)
    end)

    local testBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    testBtn:SetSize(95, 22)
    testBtn:SetPoint("LEFT", checkNowBtn, "RIGHT", 6, 0)
    testBtn:SetText("Test Alert")
    testBtn:SetScript("OnClick", function()
        local msg = FormatBuffMessage(db.template, "Fortitude, Blessing of Kings")
        NS.SendAlert(msg, db.channel, true)
    end)

    local resetBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    resetBtn:SetSize(100, 22)
    resetBtn:SetPoint("LEFT", testBtn, "RIGHT", 6, 0)
    resetBtn:SetText("Reset Auto")

    local modeButtons = {}
    local col1Anchor = enableCB
    local col2Anchor = nil
    for i, buff in ipairs(ALL_BUFFS) do
        local rowBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        rowBtn:SetSize(88, 20)

        if i <= 6 then
            rowBtn:SetPoint("TOPLEFT", col1Anchor, "BOTTOMLEFT", i == 1 and 8 or 0, -5)
            col1Anchor = rowBtn
        else
            if i == 7 then
                rowBtn:SetPoint("TOPLEFT", enableCB, "BOTTOMLEFT", 310, -5)
            else
                rowBtn:SetPoint("TOPLEFT", col2Anchor, "BOTTOMLEFT", 0, -5)
            end
            col2Anchor = rowBtn
        end

        local label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        label:SetPoint("LEFT", rowBtn, "RIGHT", 8, 0)
        label:SetText(buff.label)

        local function RefreshButton()
            local mode = db.overrides[buff.key] or "AUTO"
            rowBtn:SetText(MODE_LABELS[mode])
        end

        rowBtn:SetScript("OnClick", function()
            db.overrides[buff.key] = CycleMode(db.overrides[buff.key] or "AUTO")
            RefreshButton()
        end)

        RefreshButton()
        table.insert(modeButtons, RefreshButton)
    end

    resetBtn:SetScript("OnClick", function()
        for _, buff in ipairs(ALL_BUFFS) do
            db.overrides[buff.key] = "AUTO"
        end
        for _, refresh in ipairs(modeButtons) do
            refresh()
        end
    end)

    local slider = NS.CreateSlider(panel, "Minimum Duration (Check Delay)", 0.5, 10.0, 0.5, db.minDuration,
        function(val)
            db.minDuration = val
        end)
    slider:SetPoint("TOPLEFT", col1Anchor, "BOTTOMLEFT", 0, -22)

    local chanLabel = NS.CreateChannelSelector(panel, db.channel, function(val)
        db.channel = val
    end)
    chanLabel:SetPoint("LEFT", slider, "RIGHT", 24, 0)

    local tplLabel, tplBox = NS.CreateTemplateBox(panel, "Message Template:",
        "Placeholders: {buffs} = Comma-separated list of missing buffs", db.template, DEFAULT_TEMPLATE, function(val)
            db.template = val
        end)
    tplLabel:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", -4, -22)
    tplBox:SetPoint("TOPLEFT", tplLabel, "BOTTOMLEFT", 4, -6)

    local subCategory = Settings.RegisterCanvasLayoutSubcategory(NS.mainCategory, panel, panel.name)
    NS.buffCategoryID = subCategory:GetID()
end

function NS.InitBuffs()
    local db = NS.db.buffs
    if db.enabled == nil then
        db.enabled = true
    end
    if db.minDuration == nil then
        db.minDuration = 2.5
    end
    db.channel = db.channel or "AUTO"
    if db.template == nil then
        db.template = DEFAULT_TEMPLATE
    end
    db.overrides = db.overrides or {}
    for _, buff in ipairs(ALL_BUFFS) do
        if db.overrides[buff.key] == nil then
            db.overrides[buff.key] = "AUTO"
        end
    end

    CreateOptionsPanel(db)

    local frame = CreateFrame("Frame")
    frame:RegisterEvent("GROUP_ROSTER_UPDATE")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:RegisterUnitEvent("UNIT_AURA", "player")
    if C_Secrets and C_Secrets.ShouldAurasBeSecret then
        frame:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
    end

    local pendingTimer = false
    frame:SetScript("OnEvent", function()
        if pendingTimer then
            return
        end
        pendingTimer = true
        C_Timer.After(db.minDuration or 2.5, function()
            pendingTimer = false
            CheckAndRequestBuffs(db, false)
        end)
    end)

    SLASH_FOREVERBUFF1 = "/fba"
    SlashCmdList["FOREVERBUFF"] = function(msg)
        if msg == "check" then
            CheckAndRequestBuffs(db, true)
        elseif NS.buffCategoryID then
            Settings.OpenToCategory(NS.buffCategoryID)
        end
    end
end
