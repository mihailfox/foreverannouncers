local _, NS = ...

local DEFAULT_TEMPLATE = "Thanks for the {spells}, {player}!"

local DEFAULTS = {
    enabled = true,
    sendWhisper = true,
    sendEmote = false,
    emote = "THANK",
    ignoreGroupMembers = false,
    ignorePlayers = "",
    ignoreSpellIDs = "",
    template = DEFAULT_TEMPLATE,
    minDuration = 5,
    playerCooldown = 300,
    responseDelay = 1.2
}

local EMOTES = {
    { token = "THANK", label = "Thank" },
    { token = "WAVE", label = "Wave" },
    { token = "BOW", label = "Bow" },
    { token = "SALUTE", label = "Salute" },
    { token = "CHEER", label = "Cheer" },
    { token = "APPLAUD", label = "Applaud" }
}

local activeAuras
local auraBaselinePending = true
local worldTransitionPending = false
local worldTransitionID = 0
local pendingByCaster = {}
local lastThanked = {}
local nextGlobalResponseAt = 0
local ignoredPlayers = {}
local ignoredSpellIDs = {}

local function IsSecret(value)
    return issecretvalue and issecretvalue(value) or false
end

local function Trim(value)
    return (string.gsub(string.gsub(value or "", "^%s+", ""), "%s+$", ""))
end

local function ParseList(value, convert)
    local result = {}
    for item in string.gmatch(value or "", "[^,;]+") do
        item = Trim(item)
        if item ~= "" then
            result[convert and convert(item) or item] = true
        end
    end
    return result
end

local function RefreshIgnoreLists(db)
    ignoredPlayers = ParseList(db.ignorePlayers, string.lower)
    ignoredSpellIDs = ParseList(db.ignoreSpellIDs, function(value)
        local id = tonumber(value)
        return id and tostring(id) or nil
    end)
end

local function IsIgnoredPlayer(name, fullName)
    local shortName = string.lower(name or "")
    local full = string.lower(fullName or name or "")
    return ignoredPlayers[shortName] == true or ignoredPlayers[full] == true
end

local function IsGroupMember(guid)
    if not guid then
        return false
    end

    local count = GetNumGroupMembers and GetNumGroupMembers() or 0
    if count <= 0 then
        return false
    end

    if IsInRaid and IsInRaid() then
        for index = 1, count do
            local unitGUID = UnitGUID("raid" .. index)
            if not IsSecret(unitGUID) and unitGUID == guid then
                return true
            end
        end
    else
        -- GetNumGroupMembers includes the player; party unit tokens do not.
        for index = 1, math.max(0, count - 1) do
            local unitGUID = UnitGUID("party" .. index)
            if not IsSecret(unitGUID) and unitGUID == guid then
                return true
            end
        end
    end

    return false
end

local function ResolveCaster(aura)
    if not aura or not aura.auraInstanceID or IsSecret(aura.auraInstanceID) then
        return nil
    end

    -- isFromPlayerOrPlayerPet is relative to the local player: true means
    -- this character or its pet applied the aura. False does not mean the
    -- caster is an NPC; it may be another player, so resolve the caster GUID.
    local casterGUID
    if C_UnitAuras and C_UnitAuras.GetAuraCasterGUID then
        local ok, value = pcall(C_UnitAuras.GetAuraCasterGUID, "player", aura.auraInstanceID)
        if ok and not IsSecret(value) and type(value) == "string" then
            casterGUID = value
        end
    end

    -- sourceUnit is a useful fallback on clients where the caster-GUID API
    -- is unavailable, but it is only trusted when it resolves to a player.
    if not casterGUID and aura.sourceUnit and not IsSecret(aura.sourceUnit)
        and type(aura.sourceUnit) == "string" and UnitIsPlayer
        and UnitIsPlayer(aura.sourceUnit) then
        local value = UnitGUID(aura.sourceUnit)
        if not IsSecret(value) and type(value) == "string" then
            casterGUID = value
        end
    end

    if not casterGUID then
        return nil
    end

    local playerGUID = UnitGUID("player")
    if IsSecret(playerGUID) or casterGUID == playerGUID then
        return nil
    end

    if not GetPlayerInfoByGUID then
        return nil
    end

    local playerInfo = { pcall(GetPlayerInfoByGUID, casterGUID) }
    local playerName = playerInfo[7]
    local englishClass = playerInfo[3]
    local realmName = playerInfo[8]
    if not playerInfo[1] or IsSecret(playerName) or type(playerName) ~= "string" or playerName == "" then
        return nil
    end

    if IsSecret(englishClass) then
        englishClass = nil
    end
    if IsSecret(realmName) or type(realmName) ~= "string" then
        realmName = ""
    end

    local whisperTarget = playerName
    local fullName = playerName
    if realmName ~= "" then
        whisperTarget = playerName .. "-" .. realmName
        fullName = whisperTarget
    end

    return {
        guid = casterGUID,
        name = playerName,
        fullName = fullName,
        whisperTarget = whisperTarget,
        class = englishClass or ""
    }
end

local function FormatThanks(template, caster, spellNames)
    local firstSpell = spellNames[1] or "the buff"
    local allSpells = table.concat(spellNames, ", ")
    local message = template
    if type(message) ~= "string" or message == "" then
        message = DEFAULT_TEMPLATE
    end

    local replacements = {
        player = caster.name,
        spell = firstSpell,
        spells = allSpells,
        class = caster.class
    }

    return (message:gsub("{([%a]+)}", function(key)
        return replacements[key] or ("{" .. key .. "}")
    end))
end

local function AppendUniqueSpell(pending, spellName)
    if not spellName or spellName == "" then
        return
    end

    if pending.spellLookup[spellName] then
        return
    end

    pending.spellLookup[spellName] = true
    table.insert(pending.spellNames, spellName)
end

local function IsChatRestricted()
    return C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
        and C_ChatInfo.InChatMessagingLockdown() or false
end

local function DispatchThanks(pending, db)
    if pendingByCaster[pending.guid] ~= pending then
        return
    end

    if not db.enabled then
        pendingByCaster[pending.guid] = nil
        return
    end

    local now = GetTime()
    local waitTime = nextGlobalResponseAt - now
    if waitTime > 0 then
        C_Timer.After(waitTime, function()
            DispatchThanks(pending, db)
        end)
        return
    end

    pendingByCaster[pending.guid] = nil

    if IsChatRestricted() then
        return
    end

    local message = FormatThanks(db.template, pending.caster, pending.spellNames)
    if #message > 255 then
        message = string.sub(message, 1, 255)
    end

    local sent = false
    if db.sendEmote and C_ChatInfo and C_ChatInfo.PerformEmote then
        local ok, result = pcall(C_ChatInfo.PerformEmote, db.emote, pending.caster.whisperTarget, true)
        sent = (ok and result ~= false) or sent
    end

    if db.sendWhisper and C_ChatInfo and C_ChatInfo.SendChatMessage then
        local ok, result = pcall(
            C_ChatInfo.SendChatMessage,
            message,
            "WHISPER",
            nil,
            pending.caster.whisperTarget
        )
        sent = (ok and result ~= false) or sent
    end

    if sent then
        lastThanked[pending.guid] = now
        nextGlobalResponseAt = now + 2.5
    end
end

local function QueueThanks(caster, spellName, db)
    if not caster or not caster.guid or IsIgnoredPlayer(caster.name, caster.fullName) then
        return
    end

    if db.ignoreGroupMembers and IsGroupMember(caster.guid) then
        return
    end

    local now = GetTime()
    local lastTime = lastThanked[caster.guid]
    if lastTime and now - lastTime < db.playerCooldown then
        return
    end

    local pending = pendingByCaster[caster.guid]
    if pending then
        AppendUniqueSpell(pending, spellName)
        return
    end

    pending = {
        guid = caster.guid,
        caster = caster,
        spellNames = {},
        spellLookup = {}
    }
    AppendUniqueSpell(pending, spellName)
    pendingByCaster[caster.guid] = pending

    C_Timer.After(db.responseDelay, function()
        DispatchThanks(pending, db)
    end)
end

local function CanReadAuras()
    if NS.AreAurasRestricted() then
        return false
    end
    if InCombatLockdown and InCombatLockdown() then
        return false
    end
    if UnitAffectingCombat and UnitAffectingCombat("player") then
        return false
    end
    return true
end

local function ScanAuras(db, allowNotifications)
    if not db.enabled then
        activeAuras = nil
        pendingByCaster = {}
        return true
    end

    if not CanReadAuras() then
        -- We deliberately do not backfill combat-time auras after restrictions
        -- lift. A fresh baseline prevents delayed, out-of-context thank-yous.
        activeAuras = nil
        return false
    end

    local current = {}
    local ok = pcall(function()
        AuraUtil.ForEachAura("player", "HELPFUL", nil, function(aura)
            if not aura then
                return
            end

            local auraID = aura.auraInstanceID
            if not auraID or IsSecret(auraID) then
                return
            end

            local key = tostring(auraID)
            current[key] = true

            if not allowNotifications or not activeAuras or activeAuras[key] then
                return
            end

            if aura.spellId and not IsSecret(aura.spellId)
                and ignoredSpellIDs[tostring(aura.spellId)] then
                return
            end

            local duration = aura.duration
            if duration and not IsSecret(duration) and type(duration) == "number"
                and duration > 0 and duration < db.minDuration then
                return
            end

            if aura.name and not IsSecret(aura.name) and type(aura.name) == "string" then
                local caster = ResolveCaster(aura)
                if caster then
                    QueueThanks(caster, aura.name, db)
                end
            end
        end, true)
    end)

    if not ok then
        activeAuras = nil
        return false
    end

    activeAuras = current
    return true
end

local function EstablishAuraBaseline(db)
    auraBaselinePending = not ScanAuras(db, false)
end

local function CreateOptionsPanel(db)
    local panel = CreateFrame("Frame")
    panel.name = "Social Thanks"
    local content = NS.CreateScrollableOptionsPanel(panel, 870)

    NS.CreateOptionsHeader(
        content,
        "Social Thanks",
        "Automatically acknowledge players who apply helpful buffs while you are out of combat."
    )

    local general = NS.CreateOptionsCard(
        content,
        "RESPONSE BEHAVIOR",
        "Choose how the addon responds and which players should be excluded.",
        88,
        218
    )

    local enabledCB = NS.CreateOptionsCheckbox(
        general,
        "Enable automatic thank-you responses",
        db.enabled,
        function(value)
            NS.SetModuleEnabled("socialThanks", value)
        end
    )
    enabledCB:SetPoint("TOPLEFT", general, "TOPLEFT", 18, -65)
    NS.socialThanksEnableCB = enabledCB

    local whisperCB = NS.CreateOptionsCheckbox(
        general,
        "Send a private whisper",
        db.sendWhisper,
        function(value) db.sendWhisper = value end
    )
    whisperCB:SetPoint("TOPLEFT", general, "TOPLEFT", 18, -108)

    local emoteCB = NS.CreateOptionsCheckbox(
        general,
        "Perform a targeted emote",
        db.sendEmote,
        function(value) db.sendEmote = value end
    )
    emoteCB:SetPoint("TOPLEFT", general, "TOP", 12, -108)

    local emoteIndex = 1
    for index, emote in ipairs(EMOTES) do
        if emote.token == db.emote then
            emoteIndex = index
            break
        end
    end

    local emoteButton
    local function RefreshEmoteButton()
        emoteButton:SetText("Emote: " .. EMOTES[emoteIndex].label)
    end

    emoteButton = NS.CreateOptionsButton(general, "", 135, function()
        emoteIndex = (emoteIndex % #EMOTES) + 1
        db.emote = EMOTES[emoteIndex].token
        RefreshEmoteButton()
    end)
    emoteButton:SetPoint("TOPLEFT", general, "TOP", 12, -140)
    RefreshEmoteButton()

    local ignoreGroupCB = NS.CreateOptionsCheckbox(
        general,
        "Do not respond to party or raid members",
        db.ignoreGroupMembers,
        function(value) db.ignoreGroupMembers = value end
    )
    ignoreGroupCB:SetPoint("TOPLEFT", general, "TOPLEFT", 18, -174)

    local message = NS.CreateOptionsCard(
        content,
        "WHISPER MESSAGE",
        "Customize the response. Multiple buffs from one player are combined into one message.",
        326,
        134
    )

    local templateLabel, templateBox, templateHint = NS.CreateTemplateBox(
        message,
        "Whisper Template:",
        "Placeholders: {player}, {spell}, {spells}, {class}",
        db.template,
        DEFAULT_TEMPLATE,
        function(value) db.template = value end,
        290
    )
    templateLabel:SetPoint("TOPLEFT", message, "TOPLEFT", 18, -66)
    templateBox:SetPoint("TOPLEFT", templateLabel, "BOTTOMLEFT", 4, -8)
    templateHint:SetWidth(390)
    templateHint:SetText("One message per player; buffs received together are combined.")

    local testButton = NS.CreateOptionsButton(message, "Preview Message", 125, function()
        local previewCaster = {
            name = "PlayerName",
            class = "PRIEST"
        }
        local preview = FormatThanks(db.template, previewCaster, { "Power Word: Fortitude" })
        print("|cff33ff99[Forever Announcers - Social Thanks]|r " .. preview)
    end)
    testButton:SetPoint("TOPRIGHT", message, "TOPRIGHT", -18, -66)

    local filters = NS.CreateOptionsCard(
        content,
        "IGNORE FILTERS",
        "Enter comma-separated values. Player names are matched case-insensitively.",
        480,
        160
    )

    local ignoreLabel = filters:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    ignoreLabel:SetPoint("TOPLEFT", filters, "TOPLEFT", 18, -66)
    ignoreLabel:SetText("Ignored player names")
    local ignoreBox = CreateFrame("EditBox", nil, filters, "InputBoxTemplate")
    ignoreBox:SetSize(230, 22)
    ignoreBox:SetAutoFocus(false)
    ignoreBox:SetText(db.ignorePlayers or "")
    ignoreBox:SetCursorPosition(0)
    ignoreBox:SetPoint("TOPLEFT", ignoreLabel, "BOTTOMLEFT", 4, -9)
    ignoreBox:SetScript("OnTextChanged", function(self)
        db.ignorePlayers = self:GetText()
        RefreshIgnoreLists(db)
    end)

    local spellIgnoreLabel = filters:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    spellIgnoreLabel:SetPoint("TOPLEFT", filters, "TOP", 12, -66)
    spellIgnoreLabel:SetText("Ignored spell IDs")
    local spellIgnoreBox = CreateFrame("EditBox", nil, filters, "InputBoxTemplate")
    spellIgnoreBox:SetSize(230, 22)
    spellIgnoreBox:SetAutoFocus(false)
    spellIgnoreBox:SetText(db.ignoreSpellIDs or "")
    spellIgnoreBox:SetCursorPosition(0)
    spellIgnoreBox:SetPoint("TOPLEFT", spellIgnoreLabel, "BOTTOMLEFT", 4, -9)
    spellIgnoreBox:SetScript("OnTextChanged", function(self)
        db.ignoreSpellIDs = self:GetText()
        RefreshIgnoreLists(db)
    end)

    local timing = NS.CreateOptionsCard(
        content,
        "TIMING",
        "Adjust filtering and response pacing.",
        660,
        184
    )

    local minDurationSlider = NS.CreateSlider(
        timing,
        "Ignore buffs shorter than",
        0,
        60,
        5,
        db.minDuration,
        function(value) db.minDuration = value end
    )
    minDurationSlider:SetPoint("TOPLEFT", timing, "TOPLEFT", 22, -68)

    local cooldownSlider = NS.CreateSlider(
        timing,
        "Per-player cooldown",
        30,
        600,
        30,
        db.playerCooldown,
        function(value) db.playerCooldown = value end
    )
    cooldownSlider:SetPoint("TOPLEFT", timing, "TOP", 12, -68)

    local delaySlider = NS.CreateSlider(
        timing,
        "Response delay",
        0,
        5,
        0.2,
        db.responseDelay,
        function(value) db.responseDelay = value end
    )
    delaySlider:SetPoint("TOPLEFT", timing, "TOPLEFT", 22, -130)

    local subCategory = Settings.RegisterCanvasLayoutSubcategory(NS.mainCategory, panel, panel.name)
    NS.socialThanksCategoryID = subCategory:GetID()
end


function NS.InitSocialThanks()
    local db = NS.db.socialThanks
    for key, value in pairs(DEFAULTS) do
        if db[key] == nil then
            db[key] = value
        end
    end

    RefreshIgnoreLists(db)

    NS.RegisterModuleEnableHandler("socialThanks", function(enabled)
        activeAuras = nil
        if enabled then
            EstablishAuraBaseline(db)
        else
            pendingByCaster = {}
            auraBaselinePending = true
        end
    end)

    CreateOptionsPanel(db)

    local frame = CreateFrame("Frame")
    frame:RegisterUnitEvent("UNIT_AURA", "player")
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    if C_Secrets and C_Secrets.ShouldAurasBeSecret then
        frame:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
    end

    frame:SetScript("OnEvent", function(_self, event, unit)
        if event == "UNIT_AURA" then
            if unit ~= "player" or worldTransitionPending then
                return
            end

            if auraBaselinePending then
                -- The first readable update after combat/restrictions is a
                -- baseline, not evidence that these auras were just applied.
                EstablishAuraBaseline(db)
                return
            end

            if not ScanAuras(db, true) then
                auraBaselinePending = true
            end
        elseif event == "PLAYER_REGEN_ENABLED" then
            if not worldTransitionPending then
                EstablishAuraBaseline(db)
            end
        elseif event == "ADDON_RESTRICTION_STATE_CHANGED" then
            if NS.AreAurasRestricted() then
                activeAuras = nil
                auraBaselinePending = true
                return
            end
            C_Timer.After(0, function()
                if not worldTransitionPending then
                    EstablishAuraBaseline(db)
                end
            end)
        elseif event == "PLAYER_ENTERING_WORLD" then
            -- A world transition invalidates queued acknowledgements and the
            -- previous aura snapshot. Ignore UNIT_AURA until the delayed scan
            -- has seeded the new world's baseline.
            worldTransitionID = worldTransitionID + 1
            local transitionID = worldTransitionID
            worldTransitionPending = true
            auraBaselinePending = true
            activeAuras = nil
            pendingByCaster = {}

            C_Timer.After(0.2, function()
                if transitionID ~= worldTransitionID then
                    return
                end
                worldTransitionPending = false
                EstablishAuraBaseline(db)
            end)
        end
    end)

    -- Establish an initial baseline before processing aura changes.
    EstablishAuraBaseline(db)

    SLASH_FATHANKS1 = "/fthanks"
    SlashCmdList["FATHANKS"] = function()
        if NS.socialThanksCategoryID then
            Settings.OpenToCategory(NS.socialThanksCategoryID)
        end
    end
end
