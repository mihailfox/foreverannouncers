local _, NS = ...

local DEFAULT_TEMPLATE = "Dispel me! [{spell}] ({type})"

local defaults = {
    enabled = true,
    cooldown = 5,
    minDuration = 0.0,
    groupJoinDelay = 5.0,
    channel = "AUTO",
    template = DEFAULT_TEMPLATE,
    types = {
        Magic = true,
        Curse = true,
        Poison = true,
        Disease = true
    }
}

local activeDebuffs = {}
local pendingDebuffs = {}
local lastAnnounced = {}
local pendingSequence = 0
local pendingTimerGeneration = 0
local pendingTimerDue
local groupJoinPending = false
local groupJoinTimerGeneration = 0
local baselinePending = false
local DISPEL_TYPE_ORDER = { "Magic", "Curse", "Poison", "Disease" }

local function CancelPendingDebuffs()
    pendingDebuffs = {}
    pendingTimerGeneration = pendingTimerGeneration + 1
    pendingTimerDue = nil
end

local function IsPlayerInGroup()
    return IsInRaid()
        or IsInGroup(LE_PARTY_CATEGORY_HOME)
        or IsInGroup(LE_PARTY_CATEGORY_INSTANCE)
end

local function FormatDebuffMessage(template, spellName, dType, duration)
    local durText = (duration and duration > 0) and string.format("%.1fs", duration) or "0.0s"
    local msg = (template and template ~= "") and template or DEFAULT_TEMPLATE
    msg = msg:gsub("{spell}", tostring(spellName))
    msg = msg:gsub("{type}", tostring(dType))
    msg = msg:gsub("{duration}", durText)
    return msg
end


local function GetDebuffTrackingKey(aura, dType, spellID, spellName)
    local auraInstanceID = aura.auraInstanceID
    if auraInstanceID and not issecretvalue(auraInstanceID) then
        return "aura:" .. tostring(auraInstanceID)
    end

    if spellID then
        return "spell:" .. tostring(spellID) .. ":" .. dType
    end

    return "name:" .. dType .. ":" .. tostring(spellName or "unknown")
end

local function GetOldestPendingForType(dType)
    local oldestKey
    local oldest

    for key, pending in pairs(pendingDebuffs) do
        if pending.dispelType == dType then
            if not oldest
                or pending.firstSeen < oldest.firstSeen
                or (pending.firstSeen == oldest.firstSeen and pending.sequence < oldest.sequence) then
                oldestKey = key
                oldest = pending
            end
        end
    end

    return oldestKey, oldest
end

local ProcessPendingDebuffs

local function SchedulePendingFlush(db)
    local now = GetTime()
    local earliestDue

    for _, dType in ipairs(DISPEL_TYPE_ORDER) do
        local _, pending = GetOldestPendingForType(dType)
        if pending then
            local lastTime = lastAnnounced[dType]
            local due = lastTime and (lastTime + (db.cooldown or 0)) or now
            if not earliestDue or due < earliestDue then
                earliestDue = due
            end
        end
    end

    if not earliestDue then
        pendingTimerGeneration = pendingTimerGeneration + 1
        pendingTimerDue = nil
        return
    end

    local scheduledDue = math.max(now + 0.05, earliestDue)
    if pendingTimerDue and pendingTimerDue <= scheduledDue then
        return
    end

    pendingTimerGeneration = pendingTimerGeneration + 1
    local generation = pendingTimerGeneration
    pendingTimerDue = scheduledDue

    C_Timer.After(math.max(0.05, scheduledDue - now), function()
        if generation ~= pendingTimerGeneration then
            return
        end

        pendingTimerDue = nil
        ProcessPendingDebuffs(db)
    end)
end

ProcessPendingDebuffs = function(db)
    if not db or not db.enabled then
        return
    end

    -- Do not process queued alerts while aura visibility is restricted. The
    -- next restriction-state event will rescan and discard auras that expired.
    if NS.AreAurasRestricted() then
        pendingTimerGeneration = pendingTimerGeneration + 1
        pendingTimerDue = nil
        return
    end

    local now = GetTime()
    if not NS.CanSendToChannel(db.channel) then
        pendingTimerGeneration = pendingTimerGeneration + 1
        pendingTimerDue = nil
        return
    end

    -- Each dispel type has an independent cooldown. Keep later arrivals queued
    -- until the category becomes eligible instead of silently forgetting them.
    for _, dType in ipairs(DISPEL_TYPE_ORDER) do
        local key, pending = GetOldestPendingForType(dType)
        if pending then
            local lastTime = lastAnnounced[dType]
            local readyAt = lastTime and (lastTime + (db.cooldown or 0)) or now

            if now >= readyAt then
                pendingDebuffs[key] = nil

                local announcedWhileQueued = NS.WasSpellAnnouncedSince(
                    pending.spellID,
                    pending.spellName,
                    pending.firstSeen
                )

                if not announcedWhileQueued
                    and NS.TryClaimSpellAlert(pending.spellID, pending.spellName, 3.0) then
                    lastAnnounced[dType] = now
                    local message = FormatDebuffMessage(
                        db.template,
                        pending.spellName or dType,
                        dType,
                        pending.duration
                    )
                    NS.SendAlert(message, db.channel, false)
                end
            end
        end
    end

    SchedulePendingFlush(db)
end

local function ScanDebuffs(db, allowNotifications)
    if not db.enabled then
        activeDebuffs = {}
        CancelPendingDebuffs()
        baselinePending = true
        return false
    end

    -- A group roster transition intentionally pauses all scans. The timer
    -- performs one non-notifying scan after the configured delay to establish
    -- the new group's baseline.
    if groupJoinPending then
        return false
    end

    -- AuraUtil.ForEachAura calls GetAuraSlots, which raises an error while
    -- aura data is secret. Preserve the baseline request until a safe scan.
    if NS.AreAurasRestricted() then
        return false
    end

    local establishBaseline = allowNotifications == false or baselinePending
    local now = GetTime()
    local current = {}

    AuraUtil.ForEachAura("player", "HARMFUL", nil, function(aura)
        if not aura or issecretvalue(aura.dispelName) then
            return
        end

        local dType = aura.dispelName
        if not dType or not db.types[dType] then
            return
        end

        local duration = (not issecretvalue(aura.duration) and aura.duration) or 0
        if duration > 0 and duration < db.minDuration then
            return
        end

        local spellID = (not issecretvalue(aura.spellId)) and aura.spellId or nil
        local spellName = (not issecretvalue(aura.name)) and aura.name or nil
        local key = GetDebuffTrackingKey(aura, dType, spellID, spellName)

        current[key] = true

        if not establishBaseline and not activeDebuffs[key] and not pendingDebuffs[key]
            and not NS.WasSpellRecentlyAnnounced(spellID, spellName, 3.0) then
            pendingSequence = pendingSequence + 1
            pendingDebuffs[key] = {
                dispelType = dType,
                spellID = spellID,
                spellName = spellName,
                duration = duration,
                firstSeen = now,
                sequence = pendingSequence
            }
        end
    end, true)

    -- A pending notification is valid only while its aura remains on the player.
    for key in pairs(pendingDebuffs) do
        if not current[key] then
            pendingDebuffs[key] = nil
        end
    end

    activeDebuffs = current

    if establishBaseline then
        baselinePending = false
        CancelPendingDebuffs()
        return true
    end

    ProcessPendingDebuffs(db)
    return true
end

local function CreateOptionsPanel(db)
    local panel = CreateFrame("Frame")
    panel.name = "Debuffs"
    local content = NS.CreateScrollableOptionsPanel(panel, 650)

    NS.CreateOptionsHeader(
        content,
        "Debuff Announcer",
        "Announce dispellable debuffs applied to you, so your group can react."
    )

    local general = NS.CreateOptionsCard(
        content,
        "ANNOUNCEMENTS",
        "Enable alerts, test the message, and choose where announcements are sent.",
        88,
        136
    )

    local enableCB = NS.CreateOptionsCheckbox(
        general,
        "Enable Debuff Announcements",
        db.enabled,
        function(value) NS.SetModuleEnabled("debuffs", value) end
    )
    enableCB:SetPoint("TOPLEFT", general, "TOPLEFT", 18, -65)
    NS.debuffEnableCB = enableCB

    local testBtn = NS.CreateOptionsButton(general, "Test Alert", 110, function()
        local msg = FormatDebuffMessage(db.template, "Polymorph", "Magic", 8.0)
        NS.SendAlert(msg, db.channel, true)
    end)
    testBtn:SetPoint("LEFT", enableCB.Text, "RIGHT", 18, 0)

    local chanLabel = NS.CreateChannelSelector(general, db.channel, function(value)
        db.channel = value
        ProcessPendingDebuffs(db)
    end)
    chanLabel:SetPoint("TOPLEFT", general, "TOPLEFT", 22, -98)

    local types = NS.CreateOptionsCard(
        content,
        "DISPEL TYPES",
        "Choose which dispel categories should trigger an announcement.",
        244,
        158
    )

    local order = { "Magic", "Curse", "Poison", "Disease" }
    for index, dType in ipairs(order) do
        local dispelType = dType
        local isRightColumn = index % 2 == 0
        local row = math.floor((index - 1) / 2)
        local checkbox = NS.CreateOptionsCheckbox(
            types,
            "Announce " .. dispelType,
            db.types[dispelType],
            function(value) db.types[dispelType] = value end
        )
        if isRightColumn then
            checkbox:SetPoint("TOPLEFT", types, "TOP", 12, -68 - (row * 44))
        else
            checkbox:SetPoint("TOPLEFT", types, "TOPLEFT", 18, -68 - (row * 44))
        end
    end

    local message = NS.CreateOptionsCard(
        content,
        "THRESHOLD & MESSAGE",
        "Filter very short debuffs, set a delay after group roster changes, and customize the announcement text.",
        422,
        190
    )

    local slider = NS.CreateSlider(
        message,
        "Minimum Duration",
        0.0,
        15.0,
        0.5,
        db.minDuration,
        function(value) db.minDuration = value end
    )
    slider:SetPoint("TOPLEFT", message, "TOPLEFT", 22, -68)

    local groupDelaySlider = NS.CreateSlider(
        message,
        "Group Join Delay",
        0.0,
        30.0,
        0.5,
        db.groupJoinDelay,
        function(value) db.groupJoinDelay = value end
    )
    groupDelaySlider:SetPoint("TOPLEFT", message, "TOP", 12, -68)

    local tplLabel, tplBox, tplHint = NS.CreateTemplateBox(
        message,
        "Message Template:",
        "Placeholders: {spell} = debuff name, {type} = dispel type, {duration} = remaining time",
        db.template,
        DEFAULT_TEMPLATE,
        function(value) db.template = value end,
        390
    )
    tplLabel:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", -4, -22)
    tplBox:SetPoint("TOPLEFT", tplLabel, "BOTTOMLEFT", 4, -8)
    tplHint:SetWidth(540)

    local subCategory = Settings.RegisterCanvasLayoutSubcategory(NS.mainCategory, panel, panel.name)
    NS.debuffCategoryID = subCategory:GetID()
end


function NS.InitDebuffs()
    local db = NS.db.debuffs
    if db.enabled == nil then
        db.enabled = defaults.enabled
    end
    db.cooldown = db.cooldown or defaults.cooldown
    if db.minDuration == nil then
        db.minDuration = defaults.minDuration
    end
    if db.groupJoinDelay == nil then
        db.groupJoinDelay = defaults.groupJoinDelay
    end
    db.channel = db.channel or defaults.channel
    if db.template == nil then
        db.template = defaults.template
    end
    db.types = db.types or {}
    for k, v in pairs(defaults.types) do
        if db.types[k] == nil then
            db.types[k] = v
        end
    end

    CreateOptionsPanel(db)

    local frame = CreateFrame("Frame")
    frame:RegisterUnitEvent("UNIT_AURA", "player")
    frame:RegisterEvent("GROUP_ROSTER_UPDATE")
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    if C_Secrets and C_Secrets.ShouldAurasBeSecret then
        frame:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
    end
    frame:SetScript("OnEvent", function(_self, event, unit)
        if event == "UNIT_AURA" and unit ~= "player" then
            return
        end

        if event == "GROUP_ROSTER_UPDATE" then
            groupJoinTimerGeneration = groupJoinTimerGeneration + 1
            local generation = groupJoinTimerGeneration

            -- Any roster change invalidates queued alerts. When the player is
            -- grouped, restart the delay so a succession of joins/leaves cannot
            -- release stale notifications from an earlier roster.
            CancelPendingDebuffs()
            baselinePending = true

            if not IsPlayerInGroup() then
                groupJoinPending = false
                ScanDebuffs(db, false)
                return
            end

            groupJoinPending = true
            local delay = tonumber(db.groupJoinDelay)
            if not delay then
                delay = defaults.groupJoinDelay
            end
            delay = math.max(0, math.min(30, delay))

            local function FinishGroupJoinDelay()
                if generation ~= groupJoinTimerGeneration then
                    return
                end

                groupJoinPending = false
                -- The player may have left before this callback ran, even if a
                -- roster event was delayed or missed.
                baselinePending = true
                ScanDebuffs(db, false)
            end

            if delay == 0 then
                FinishGroupJoinDelay()
            else
                C_Timer.After(delay, FinishGroupJoinDelay)
            end
            return
        end

        if event == "PLAYER_ENTERING_WORLD" then
            groupJoinTimerGeneration = groupJoinTimerGeneration + 1
            groupJoinPending = false
            baselinePending = true
            CancelPendingDebuffs()
            ScanDebuffs(db, false)
            return
        end

        ScanDebuffs(db)
    end)

    -- Establish an initial baseline so debuffs already present when the addon
    -- initializes are not mistaken for newly applied effects.
    baselinePending = true
    ScanDebuffs(db, false)

    SLASH_FOREVERDEBUFF1 = "/fda"
    SlashCmdList["FOREVERDEBUFF"] = function()
        if NS.debuffCategoryID then
            Settings.OpenToCategory(NS.debuffCategoryID)
        end
    end
end
