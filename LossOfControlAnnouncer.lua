local _, NS = ...

local DEFAULT_CC_TEMPLATE = "CC'd: {cc} ({duration}) [{dispel}]!"
local DEFAULT_DISPEL_CC_TEMPLATE = "Dispel me! CC'd: {cc} ({duration}) [{dispel}]!"

local LOC_CATEGORIES = {
    { key = "STUN",         label = "Stun (Hammer of Justice, Cheap Shot, etc.)" },
    { key = "FEAR",         label = "Fear / Horror (Psychic Scream, Fear, etc.)" },
    { key = "INCAPACITATE", label = "Incapacitate / Polymorph / Sap / Freeze" },
    { key = "CHARM",        label = "Charm / Mind Control / Possess" },
    { key = "ROOT",         label = "Root (Frost Nova, Entangling Roots, etc.)" },
    { key = "SILENCE",      label = "Silence / Pacify / Disarm" },
}

local LOC_TYPE_MAP = {
    STUN             = "STUN",
    STUN_MECHANIC    = "STUN",
    FEAR             = "FEAR",
    FEAR_MECHANIC    = "FEAR",
    HORROR           = "FEAR",
    CONFUSE          = "INCAPACITATE",
    INCAPACITATE     = "INCAPACITATE",
    POLYMORPH        = "INCAPACITATE",
    SAP              = "INCAPACITATE",
    FREEZE           = "INCAPACITATE",
    SHACKLE_UNDEAD   = "INCAPACITATE",
    CYCLONE          = "INCAPACITATE",
    BANISH           = "INCAPACITATE",
    CHARM            = "CHARM",
    POSSESS          = "CHARM",
    ROOT             = "ROOT",
    SILENCE          = "SILENCE",
    PACIFY           = "SILENCE",
    PACIFYSILENCE    = "SILENCE",
    DISARM           = "SILENCE",
}

local defaults = {
    enabled = true,
    onlyDispellable = false,
    minDuration = 1.5,
    cooldown = 4,
    channel = "AUTO",
    template = DEFAULT_CC_TEMPLATE,
    dispelTemplate = DEFAULT_DISPEL_CC_TEMPLATE,
    types = {
        STUN = true,
        FEAR = true,
        INCAPACITATE = true,
        CHARM = true,
        ROOT = false,
        SILENCE = false,
    },
}

local lastAnnounced = {}

local function GetMatchingDebuffInfo(spellID, displayText)
    local isDebuff = false
    local dispelType = nil
    local matchedName = nil
    local matchedSpellID = nil

    local validSpellID = (spellID and not issecretvalue(spellID)) and spellID or nil
    local validText = (displayText and not issecretvalue(displayText)) and displayText or nil

    AuraUtil.ForEachAura("player", "HARMFUL", nil, function(aura)
        if not aura then return end
        local auraSpellID = (not issecretvalue(aura.spellId)) and aura.spellId or nil
        local auraName = (not issecretvalue(aura.name)) and aura.name or nil

        if (validSpellID and auraSpellID and auraSpellID == validSpellID)
            or (validText and auraName and auraName == validText) then
            isDebuff = true
            matchedName = auraName
            matchedSpellID = auraSpellID
            if not issecretvalue(aura.dispelName) and aura.dispelName and aura.dispelName ~= "" then
                dispelType = aura.dispelName
            end
            return true
        end
    end, true)

    return isDebuff, dispelType, matchedName, matchedSpellID
end

local function FormatLOCMessage(template, fallback, ccName, category, duration, dispelType)
    local durText = (duration and duration > 0) and string.format("%.1fs", duration) or "0.0s"
    local dispelText = dispelType or "Undispellable"
    local msg = (template and template ~= "") and template or fallback
    msg = msg:gsub("{cc}", tostring(ccName))
    msg = msg:gsub("{type}", tostring(category))
    msg = msg:gsub("{duration}", durText)
    msg = msg:gsub("{dispel}", dispelText)
    return msg
end

local function CreateOptionsPanel(db)
    local panel = CreateFrame("Frame")
    panel.name = "Loss of Control"
    local content = NS.CreateScrollableOptionsPanel(panel, 790)

    NS.CreateOptionsHeader(
        content,
        "Loss of Control",
        "Announce stuns, fears, roots, silences, and other crowd-control effects affecting you."
    )

    local general = NS.CreateOptionsCard(
        content,
        "ANNOUNCEMENTS",
        "Enable loss-of-control alerts and preview the message sent to your group.",
        82,
        92
    )

    local enableCB = NS.CreateOptionsCheckbox(
        general,
        "Enable Loss of Control Announcements",
        db.enabled,
        function(value) db.enabled = value end
    )
    enableCB:SetPoint("TOPLEFT", general, "TOPLEFT", 18, -52)
    NS.locEnableCB = enableCB

    local testBtn = NS.CreateOptionsButton(general, "Test Alert", 110, function()
        local msg = FormatLOCMessage(
            db.dispelTemplate,
            DEFAULT_DISPEL_CC_TEMPLATE,
            "Polymorph",
            "INCAPACITATE",
            8.0,
            "Magic"
        )
        NS.SendAlert(msg, db.channel, true)
    end)
    testBtn:SetPoint("LEFT", enableCB.Text, "RIGHT", 18, 0)

    local categories = NS.CreateOptionsCard(
        content,
        "CONTROL TYPES",
        "Select the effects to announce. Enable the dispellable-only filter to ignore effects without a matching dispellable debuff.",
        184,
        250
    )

    local dispellableOnlyCB = NS.CreateOptionsCheckbox(
        categories,
        "Only announce controls caused by a dispellable debuff (Magic / Curse / Poison / Disease)",
        db.onlyDispellable,
        function(value) db.onlyDispellable = value end
    )
    dispellableOnlyCB:SetPoint("TOPLEFT", categories, "TOPLEFT", 18, -53)

    local categoryLabels = {
        "Stuns (Hammer of Justice, Cheap Shot)",
        "Fear / horror (Psychic Scream, Fear)",
        "Incapacitate (Polymorph, Sap, Freeze)",
        "Charm / mind control / possess",
        "Roots (Frost Nova, Entangling Roots)",
        "Silence / pacify / disarm"
    }

    for index, category in ipairs(LOC_CATEGORIES) do
        local categoryKey = category.key
        local isRightColumn = index % 2 == 0
        local row = math.floor((index - 1) / 2)
        local checkbox = NS.CreateOptionsCheckbox(
            categories,
            categoryLabels[index] or category.label,
            db.types[categoryKey],
            function(value) db.types[categoryKey] = value end
        )
        if isRightColumn then
            checkbox:SetPoint("TOPLEFT", categories, "TOP", 0, -91 - (row * 43))
        else
            checkbox:SetPoint("TOPLEFT", categories, "TOPLEFT", 18, -91 - (row * 43))
        end
        checkbox.Text:SetWidth(250)
        checkbox.Text:SetWordWrap(false)
    end

    local delivery = NS.CreateOptionsCard(
        content,
        "THRESHOLD & DELIVERY",
        "Ignore very short controls and choose the chat channel for announcements.",
        448,
        100
    )

    local slider = NS.CreateSlider(
        delivery,
        "Minimum Duration",
        0.0,
        10.0,
        0.5,
        db.minDuration,
        function(value) db.minDuration = value end
    )
    slider:SetPoint("TOPLEFT", delivery, "TOPLEFT", 22, -56)

    local chanLabel = NS.CreateChannelSelector(delivery, db.channel, function(value)
        db.channel = value
    end)
    chanLabel:SetPoint("LEFT", slider, "RIGHT", 22, 0)

    local templates = NS.CreateOptionsCard(
        content,
        "MESSAGE TEMPLATES",
        "Use separate messages for effects that can and cannot be dispelled.",
        564,
        190
    )

    local dispelTplLabel, dispelTplBox, dispelTplHint = NS.CreateTemplateBox(
        templates,
        "Dispellable CC:",
        "Placeholders: {cc}, {type}, {duration}, {dispel}",
        db.dispelTemplate,
        DEFAULT_DISPEL_CC_TEMPLATE,
        function(value) db.dispelTemplate = value end,
        205
    )
    dispelTplLabel:SetPoint("TOPLEFT", templates, "TOPLEFT", 18, -54)
    dispelTplBox:SetPoint("TOPLEFT", dispelTplLabel, "BOTTOMLEFT", 4, -6)
    dispelTplHint:SetWidth(280)

    local tplLabel, tplBox, tplHint = NS.CreateTemplateBox(
        templates,
        "Undispellable / unknown CC:",
        "Used when an effect has no confirmed dispel type.",
        db.template,
        DEFAULT_CC_TEMPLATE,
        function(value) db.template = value end,
        205
    )
    tplLabel:SetPoint("TOPLEFT", templates, "TOP", 0, -54)
    tplLabel:SetWidth(250)
    tplBox:SetPoint("TOPLEFT", tplLabel, "BOTTOMLEFT", 4, -6)
    tplHint:SetWidth(280)

    local subCategory = Settings.RegisterCanvasLayoutSubcategory(NS.mainCategory, panel, panel.name)
    NS.locCategoryID = subCategory:GetID()
end


function NS.InitLOC()
    local db = NS.db.loc
    if db.enabled == nil then db.enabled = defaults.enabled end
    if db.onlyDispellable == nil then db.onlyDispellable = defaults.onlyDispellable end
    if db.minDuration == nil then db.minDuration = defaults.minDuration end
    db.cooldown = db.cooldown or defaults.cooldown
    db.channel = db.channel or defaults.channel
    if db.template == nil then db.template = defaults.template end
    if db.dispelTemplate == nil then db.dispelTemplate = defaults.dispelTemplate end
    db.types = db.types or {}
    for k, v in pairs(defaults.types) do
        if db.types[k] == nil then db.types[k] = v end
    end

    CreateOptionsPanel(db)

    local frame = CreateFrame("Frame")
    frame:RegisterEvent("LOSS_OF_CONTROL_ADDED")
    frame:SetScript("OnEvent", function(_self, _event, unitTarget, effectIndex)
        if not db.enabled then return end
        if unitTarget ~= "player" then return end
        if issecretvalue(effectIndex) or type(effectIndex) ~= "number" then return end
        if effectIndex < 1 or effectIndex > 4294967295 or effectIndex % 1 ~= 0 then return end
        if not NS.CanSendToChannel(db.channel) then return end

        local data = C_LossOfControl.GetActiveLossOfControlData(effectIndex)
        if not data or issecretvalue(data.locType) then return end

        local category = LOC_TYPE_MAP[data.locType]
        if not category or not db.types[category] then return end

        local duration = (not issecretvalue(data.duration) and data.duration) or 0
        if duration > 0 and duration < db.minDuration then return end

        local dispelType
        local matchedName
        local matchedSpellID
        if NS.AreAurasRestricted() then
            -- The control event is still usable, but its matching player aura
            -- cannot be inspected. Do not claim it is undispellable or dispellable.
            if db.onlyDispellable then
                return
            end
            dispelType = "Unknown"
        else
            local _, auraDispelType, auraName, auraSpellID = GetMatchingDebuffInfo(data.spellID, data.displayText)
            dispelType = auraDispelType
            matchedName = auraName
            matchedSpellID = auraSpellID
        end

        if db.onlyDispellable and not dispelType then
            return
        end

        local rawSpellID = matchedSpellID or ((not issecretvalue(data.spellID)) and data.spellID) or nil
        local displayText = matchedName
            or (not issecretvalue(data.displayText) and data.displayText)
            or category

        local cooldownKey
        if rawSpellID then
            cooldownKey = "id:" .. tostring(rawSpellID)
        elseif displayText and displayText ~= "" then
            cooldownKey = "name:" .. tostring(displayText)
        else
            cooldownKey = "category:" .. category
        end

        local now = GetTime()
        if lastAnnounced[cooldownKey] and (now - lastAnnounced[cooldownKey]) < db.cooldown then
            return
        end

        -- Claim immediately before sending so both event handlers cannot
        -- announce the same application.
        if not NS.TryClaimSpellAlert(rawSpellID, displayText, 3.0) then
            return
        end

        lastAnnounced[cooldownKey] = now

        if dispelType and dispelType ~= "Unknown" then
            NS.SendAlert(FormatLOCMessage(db.dispelTemplate, DEFAULT_DISPEL_CC_TEMPLATE, displayText, category, duration, dispelType), db.channel, false)
        else
            -- Unknown is deliberately not treated as either dispellable or
            -- undispellable; avoid issuing an incorrect "Dispel me!" request.
            NS.SendAlert(FormatLOCMessage(db.template, DEFAULT_CC_TEMPLATE, displayText, category, duration, dispelType), db.channel, false)
        end
    end)

    SLASH_FOREVERLOC1 = "/floc"
    SlashCmdList["FOREVERLOC"] = function()
        if NS.locCategoryID then
            Settings.OpenToCategory(NS.locCategoryID)
        end
    end
end
