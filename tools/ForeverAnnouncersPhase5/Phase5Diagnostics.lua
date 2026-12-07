local ADDON_NAME, NS = ...
NS = NS or {}

local MAX_RECORDS = 100
local REPORT_LIMIT = 40

local RESTRICTION_TYPES = {
    [0] = "Combat",
    [1] = "Encounter",
    [2] = "ChallengeMode",
    [3] = "PvPMatch",
    [4] = "Map",
    [5] = "Chat"
}

local RESTRICTION_STATES = {
    [0] = "Inactive",
    [1] = "Activating",
    [2] = "Active"
}

local records = {}
local recording = false
local startedAt

local function IsSecret(value)
    if type(issecretvalue) ~= "function" then
        return false
    end

    local ok, result = pcall(issecretvalue, value)
    return ok and result == true
end

local function SafeRead(callback)
    local ok, value = pcall(callback)
    if not ok then
        return nil, "error"
    end
    if IsSecret(value) then
        return nil, "secret"
    end
    return value
end

local function SafeLabel(value, labels)
    if value == nil then
        return "n/a"
    end
    if IsSecret(value) then
        return "secret"
    end
    if type(value) == "number" then
        return labels[value] or tostring(value)
    end
    if type(value) == "boolean" then
        return value and "true" or "false"
    end
    if type(value) == "string" then
        return value
    end
    return type(value)
end

local function BoolLabel(value)
    if value == nil then
        return "n/a"
    end
    return value and "true" or "false"
end

local function GetClock()
    if type(GetTimePreciseSec) == "function" then
        local value = SafeRead(GetTimePreciseSec)
        if type(value) == "number" then
            return value
        end
    end

    local value = SafeRead(GetTime)
    return type(value) == "number" and value or 0
end

local function GetAuraRestriction()
    if not C_Secrets or type(C_Secrets.ShouldAurasBeSecret) ~= "function" then
        return nil
    end
    return SafeRead(C_Secrets.ShouldAurasBeSecret)
end

local function GetSecretRestrictionsEnabled()
    if not C_Secrets or type(C_Secrets.HasSecretRestrictions) ~= "function" then
        return nil
    end
    return SafeRead(C_Secrets.HasSecretRestrictions)
end

local function GetRestrictionState(restrictionType)
    if not C_RestrictedActions
        or type(C_RestrictedActions.GetAddOnRestrictionState) ~= "function" then
        return nil
    end

    return SafeRead(function()
        return C_RestrictedActions.GetAddOnRestrictionState(restrictionType)
    end)
end

local function GetFrameLockdown()
    if type(InCombatLockdown) ~= "function" then
        return nil
    end
    return SafeRead(InCombatLockdown)
end

local function GetRestrictedFrameLockdown()
    if not C_RestrictedActions
        or type(C_RestrictedActions.InCombatLockdown) ~= "function" then
        return nil
    end
    return SafeRead(C_RestrictedActions.InCombatLockdown)
end

local function GetPlayerCombatState()
    if type(UnitAffectingCombat) ~= "function" then
        return nil
    end
    return SafeRead(function()
        return UnitAffectingCombat("player")
    end)
end

local function BuildRestrictionSummary()
    local parts = {}
    for restrictionType = 0, 5 do
        local state = GetRestrictionState(restrictionType)
        table.insert(parts, RESTRICTION_TYPES[restrictionType] .. "="
            .. SafeLabel(state, RESTRICTION_STATES))
    end
    return table.concat(parts, " ")
end

local function BuildSnapshot(label, eventType, eventState)
    return {
        time = GetClock(),
        label = label,
        auraSecret = BoolLabel(GetAuraRestriction()),
        secretRestrictions = BoolLabel(GetSecretRestrictionsEnabled()),
        frameLockdown = BoolLabel(GetFrameLockdown()),
        restrictedFrameLockdown = BoolLabel(GetRestrictedFrameLockdown()),
        playerCombat = BoolLabel(GetPlayerCombatState()),
        restrictions = BuildRestrictionSummary(),
        eventType = eventType and SafeLabel(eventType, RESTRICTION_TYPES) or nil,
        eventState = eventState and SafeLabel(eventState, RESTRICTION_STATES) or nil
    }
end

local function AddRecord(label, eventType, eventState, force)
    if not recording and not force then
        return
    end

    local record = BuildSnapshot(label, eventType, eventState)
    table.insert(records, record)

    while #records > MAX_RECORDS do
        table.remove(records, 1)
    end
end

local function FormatRecord(record)
    local elapsed = startedAt and (record.time - startedAt) or record.time
    local suffix = ""
    if record.eventType then
        suffix = suffix .. " type=" .. record.eventType
    end
    if record.eventState then
        suffix = suffix .. " state=" .. record.eventState
    end

    return string.format(
        "[FA5 +%.3fs] %-34s auraSecret=%s frameLockdown=%s restrictedFrameLockdown=%s playerCombat=%s restrictions={%s}%s",
        elapsed,
        record.label,
        record.auraSecret,
        record.frameLockdown,
        record.restrictedFrameLockdown,
        record.playerCombat,
        record.restrictions,
        suffix
    )
end

local function PrintStatus()
    local snapshot = BuildSnapshot("STATUS")
    local version
    local build
    local buildDate
    local tocVersion
    if type(GetBuildInfo) == "function" then
        local ok
        ok, version, build, buildDate, tocVersion = pcall(GetBuildInfo)
        if not ok then
            version = nil
            build = nil
            buildDate = nil
            tocVersion = nil
        end
    end

    print("[FA5] " .. ADDON_NAME .. " diagnostics")
    print("[FA5] Client=" .. tostring(version or "unknown")
        .. " build=" .. tostring(build or "unknown")
        .. " buildDate=" .. tostring(buildDate or "unknown")
        .. " TOC=" .. tostring(tocVersion or "unknown"))
    print("[FA5] C_Secrets=" .. BoolLabel(C_Secrets ~= nil)
        .. " C_RestrictedActions=" .. BoolLabel(C_RestrictedActions ~= nil)
        .. " AuraUtil.ForEachAura=" .. BoolLabel(AuraUtil and type(AuraUtil.ForEachAura) == "function"))
    print("[FA5] auraSecret=" .. snapshot.auraSecret
        .. " secretRestrictions=" .. snapshot.secretRestrictions
        .. " InCombatLockdown=" .. snapshot.frameLockdown
        .. " C_RestrictedActions.InCombatLockdown=" .. snapshot.restrictedFrameLockdown
        .. " UnitAffectingCombat(player)=" .. snapshot.playerCombat)
    print("[FA5] Restriction states: " .. snapshot.restrictions)
    print("[FA5] Start recording with /fa5 start; stop and print with /fa5 report")
end

local function ScanPlayerAuras()
    local auraSecret = GetAuraRestriction()
    if auraSecret ~= false then
        AddRecord("AURA_SCAN_SKIPPED_RESTRICTION", nil, nil, true)
        print("[FA5] Aura scan skipped: ShouldAurasBeSecret() is not explicitly false.")
        return
    end

    if not AuraUtil or type(AuraUtil.ForEachAura) ~= "function" then
        AddRecord("AURA_SCAN_UNAVAILABLE", nil, nil, true)
        print("[FA5] Aura scan unavailable: AuraUtil.ForEachAura is missing.")
        return
    end

    local counts = { HELPFUL = 0, HARMFUL = 0 }
    for _, filter in ipairs({ "HELPFUL", "HARMFUL" }) do
        local ok = pcall(function()
            AuraUtil.ForEachAura("player", filter, nil, function(_aura)
                counts[filter] = counts[filter] + 1
            end, true)
        end)

        if not ok then
            AddRecord("AURA_SCAN_" .. filter .. "_ERROR", nil, nil, true)
            print("[FA5] " .. filter .. " scan failed despite the preflight check.")
            return
        end
    end

    AddRecord("AURA_SCAN_OK", nil, nil, true)
    print("[FA5] Safe aura scan passed. Helpful=" .. counts.HELPFUL
        .. " Harmful=" .. counts.HARMFUL
        .. ". Only aura counts were read; no aura fields were inspected.")
end

local function PrintReport()
    local count = #records
    print("[FA5] Event report: " .. count .. " recorded entries")
    if count == 0 then
        print("[FA5] No records. Run /fa5 start before entering combat.")
        return
    end

    local first = math.max(1, count - REPORT_LIMIT + 1)
    for index = first, count do
        print(FormatRecord(records[index]))
    end
    print("[FA5] Report complete. Share the output together with your client build number.")
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_LEAVING_WORLD")
eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
eventFrame:RegisterEvent("LOSS_OF_CONTROL_ADDED")
eventFrame:RegisterEvent("ADDON_ACTION_BLOCKED")
eventFrame:RegisterEvent("ADDON_ACTION_FORBIDDEN")
if type(eventFrame.RegisterUnitEvent) == "function" then
    eventFrame:RegisterUnitEvent("UNIT_AURA", "player")
else
    eventFrame:RegisterEvent("UNIT_AURA")
end

eventFrame:SetScript("OnEvent", function(_self, event, eventArg1, eventArg2)
    if not recording then
        return
    end

    if event == "ADDON_RESTRICTION_STATE_CHANGED" then
        AddRecord("RESTRICTION_EVENT", eventArg1, eventArg2)

        -- The event is dispatched before activation or after deactivation.
        -- Sample again after dispatch to record the effective state.
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(0, function()
                AddRecord("RESTRICTION_POST_DISPATCH", eventArg1, eventArg2)
            end)
        end
    elseif event == "UNIT_AURA" then
        -- Do not inspect updateInfo: it can be fully secret while restricted.
        AddRecord("UNIT_AURA_PLAYER")
    else
        AddRecord(event)
    end
end)

local function StartRecording()
    records = {}
    startedAt = GetClock()
    recording = true
    AddRecord("RECORDING_STARTED")
    print("[FA5] Recording started. Reproduce the combat and aura transition now.")
end

local function StopRecording()
    AddRecord("RECORDING_STOPPED", nil, nil, true)
    recording = false
    print("[FA5] Recording stopped. Use /fa5 report to print the trace.")
end

local function HandleCommand(message)
    local command = string.lower(message or "")
    command = string.match(command, "^%s*(.-)%s*$")

    if command == "" or command == "status" then
        PrintStatus()
    elseif command == "start" then
        StartRecording()
    elseif command == "stop" then
        StopRecording()
    elseif command == "report" then
        PrintReport()
    elseif command == "clear" then
        records = {}
        if recording then
            startedAt = GetClock()
            AddRecord("RECORDING_CLEARED")
        end
        print("[FA5] Event report cleared.")
    elseif command == "scan" then
        ScanPlayerAuras()
    else
        print("[FA5] Commands: /fa5 status | start | stop | scan | report | clear")
    end
end

SlashCmdList["FA5"] = HandleCommand
SLASH_FA5_1 = "/fa5"

NS.StartRecording = StartRecording
NS.StopRecording = StopRecording
NS.ScanPlayerAuras = ScanPlayerAuras
NS.GetRecords = function()
    return records
end
NS.GetSnapshot = BuildSnapshot
