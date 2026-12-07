local _, NS = ...

local DEFAULT_TEMPLATE = "Dispel me! [{spell}] ({type})"

local defaults = {
    enabled = true,
    cooldown = 5,
    minDuration = 0.0,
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
local DISPEL_TYPE_ORDER = { "Magic", "Curse", "Poison", "Disease" }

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

local function ScanDebuffs(db)
    if not db.enabled then
        activeDebuffs = {}
        pendingDebuffs = {}
        pendingTimerGeneration = pendingTimerGeneration + 1
        pendingTimerDue = nil
        return
    end

    -- AuraUtil.ForEachAura calls GetAuraSlots, which raises an error while
    -- aura data is secret. Preserve state until the client allows a safe scan.
    if NS.AreAurasRestricted() then
        return
    end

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

        if not activeDebuffs[key] and not pendingDebuffs[key]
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
    ProcessPendingDebuffs(db)
end

local function CreateOptionsPanel(db)
    local panel = CreateFrame("Frame")
    panel.name = "Debuffs"

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Debuffs")

    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetText("Select which debuff types announce to your chosen channel.")

    local enableCB = CreateFrame("CheckButton", nil, panel, "InterfaceOptionsCheckButtonTemplate")
    enableCB:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -14)
    enableCB.Text:SetText("Enable Debuff Announcements")
    enableCB:SetChecked(db.enabled)
    enableCB:SetScript("OnClick", function(self)
        db.enabled = self:GetChecked()
    end)
    NS.debuffEnableCB = enableCB

    local testBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    testBtn:SetSize(110, 24)
    testBtn:SetPoint("LEFT", enableCB.Text, "RIGHT", 24, 0)
    testBtn:SetText("Test Alert")
    testBtn:SetScript("OnClick", function()
        local msg = FormatDebuffMessage(db.template, "Polymorph", "Magic", 8.0)
        NS.SendAlert(msg, db.channel, true)
    end)

    local order = {"Magic", "Curse", "Poison", "Disease"}
    local anchor = enableCB
    for _, dType in ipairs(order) do
        local cb = CreateFrame("CheckButton", nil, panel, "InterfaceOptionsCheckButtonTemplate")
        cb:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", anchor == enableCB and 16 or 0, -8)
        cb.Text:SetText("Announce " .. dType)
        cb:SetChecked(db.types[dType])
        cb:SetScript("OnClick", function(self)
            db.types[dType] = self:GetChecked()
        end)
        anchor = cb
    end

    local chanLabel = NS.CreateChannelSelector(panel, db.channel, function(val)
        db.channel = val
        ProcessPendingDebuffs(db)
    end)
    chanLabel:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -16)

    local slider = NS.CreateSlider(panel, "Minimum Duration", 0.0, 15.0, 0.5, db.minDuration, function(val)
        db.minDuration = val
    end)
    slider:SetPoint("TOPLEFT", chanLabel, "BOTTOMLEFT", 4, -26)

    local tplLabel, tplBox = NS.CreateTemplateBox(panel, "Message Template:",
        "Placeholders: {spell} = Debuff name, {type} = Dispel type, {duration} = Remaining time", db.template,
        DEFAULT_TEMPLATE, function(val)
            db.template = val
        end)
    tplLabel:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", -4, -22)
    tplBox:SetPoint("TOPLEFT", tplLabel, "BOTTOMLEFT", 4, -6)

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

        ScanDebuffs(db)
    end)

    SLASH_FOREVERDEBUFF1 = "/fda"
    SlashCmdList["FOREVERDEBUFF"] = function()
        if NS.debuffCategoryID then
            Settings.OpenToCategory(NS.debuffCategoryID)
        end
    end
end
