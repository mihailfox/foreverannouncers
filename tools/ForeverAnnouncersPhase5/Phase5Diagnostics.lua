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
local reportWindow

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
    print("[FA5] Start with /fa5 start; open the report window with /fa5 report")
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

local function BuildReportText()
    local count = #records
    local shown = math.min(count, REPORT_LIMIT)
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

    local lines = {
        "Forever Announcers - Phase 5 Compatibility Report",
        string.format("Client: %s | build=%s | buildDate=%s | TOC=%s",
            tostring(version or "unknown"),
            tostring(build or "unknown"),
            tostring(buildDate or "unknown"),
            tostring(tocVersion or "unknown")),
        string.format("Records: %d (showing latest %d)", count, shown),
        ""
    }

    if count == 0 then
        table.insert(lines, "No diagnostic records yet.")
        table.insert(lines, "Run /fa5 start, reproduce the scenario, then /fa5 stop and /fa5 report.")
    else
        local first = math.max(1, count - REPORT_LIMIT + 1)
        for index = first, count do
            table.insert(lines, FormatRecord(records[index]))
        end
    end

    return table.concat(lines, "\n")
end

local function CreateReportWindow()
    if reportWindow then
        return reportWindow
    end

    local window = CreateFrame("Frame", "FA5ReportWindow", UIParent, "BackdropTemplate")
    window:SetSize(900, 600)
    window:SetPoint("CENTER")
    window:SetFrameStrata("DIALOG")
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    window:SetBackdrop({
        bgFile = "Interface/Tooltips/UI-Tooltip-Background",
        edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
        tile = true,
        tileSize = 16,
        edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 }
    })
    window:SetBackdropColor(0.04, 0.04, 0.04, 0.98)
    window:SetBackdropBorderColor(0.65, 0.65, 0.65, 1)

    local title = window:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", window, "TOPLEFT", 18, -18)
    title:SetText("Phase 5 Compatibility Report")

    local subtitle = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    subtitle:SetText("Select and copy the diagnostic trace")

    local closeButton = CreateFrame("Button", nil, window, "UIPanelCloseButton")
    closeButton:SetPoint("TOPRIGHT", window, "TOPRIGHT", -4, -4)
    closeButton:SetScript("OnClick", function()
        window:Hide()
    end)

    local scrollFrame = CreateFrame("ScrollFrame", nil, window, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", window, "TOPLEFT", 18, -76)
    scrollFrame:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -38, 72)

    local editBox = CreateFrame("EditBox", nil, scrollFrame)
    editBox:SetMultiLine(true)
    editBox:SetAutoFocus(false)
    editBox:SetFontObject(GameFontHighlightSmall)
    editBox:SetTextInsets(6, 6, 6, 6)
    editBox:SetMaxLetters(0)
    editBox:SetWidth(820)
    editBox:SetHeight(440)
    editBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    scrollFrame:SetScrollChild(editBox)

    local hint = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", 20, 24)
    hint:SetText("Click Copy report, then press Ctrl+C to copy to your clipboard.")

    local copyButton = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    copyButton:SetSize(130, 26)
    copyButton:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -18, 18)
    copyButton:SetText("Copy report")
    copyButton:SetScript("OnClick", function()
        editBox:SetFocus()
        editBox:HighlightText()
        hint:SetText("Report selected. Press Ctrl+C to copy it.")
    end)

    window:SetScript("OnHide", function()
        editBox:ClearFocus()
    end)

    window.reportEditBox = editBox
    window.reportScrollFrame = scrollFrame
    window.reportHint = hint
    window.copyButton = copyButton

    reportWindow = window
    window:Hide()
    return window
end

local function ShowReport()
    local window = CreateReportWindow()
    local reportText = BuildReportText()
    local editBox = window.reportEditBox

    local visualLines = 0
    for line in string.gmatch(reportText .. "\n", "(.-)\n") do
        visualLines = visualLines + math.max(1, math.ceil(#line / 116))
    end

    editBox:SetWidth(820)
    editBox:SetHeight(math.max(440, visualLines * 15 + 20))
    editBox:SetText(reportText)
    editBox:SetCursorPosition(0)
    editBox:HighlightText(0, 0)

    window.reportScrollFrame:SetVerticalScroll(0)
    window.reportHint:SetText(
        "Click Copy report to select all, then press Ctrl+C to copy to your clipboard."
    )
    window:Show()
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
    print("[FA5] Recording stopped. Use /fa5 report to open the report window.")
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
        ShowReport()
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
SLASH_FA51 = "/fa5"

NS.StartRecording = StartRecording
NS.StopRecording = StopRecording
NS.ScanPlayerAuras = ScanPlayerAuras
NS.GetRecords = function()
    return records
end
NS.GetSnapshot = BuildSnapshot
NS.BuildReportText = BuildReportText
NS.GetReportWindow = function()
    return reportWindow
end
