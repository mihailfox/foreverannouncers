local luaunit = require("luaunit")
local WoWMocks = require("support.wow_mocks")

TestPhase5Diagnostics = {}

local function newDiagnosticEnv()
    return WoWMocks.new({
        phase5 = true
    })
end

local function findRecord(records, label)
    for _, record in ipairs(records) do
        if record.label == label then
            return record
        end
    end
    return nil
end

function TestPhase5Diagnostics.test_slash_alias_registers_and_dispatches_status_and_report()
    local env = newDiagnosticEnv()

    luaunit.assertNotNil(env.registeredSlashCommands["/FA5"])
    luaunit.assertEquals(env.registeredSlashCommands["/FA5"], SlashCmdList["FA5"])
    luaunit.assertTrue(env:runSlashCommand("/fa5 status"))
    luaunit.assertTrue(env:runSlashCommand("/fa5 report"))
    luaunit.assertFalse(env:runSlashCommand("/fa5x status"))
end

function TestPhase5Diagnostics.test_report_command_opens_scrollable_window_with_build_and_trace()
    local env = newDiagnosticEnv()

    SlashCmdList["FA5"]("start")
    env:fire("PLAYER_REGEN_DISABLED")
    SlashCmdList["FA5"]("stop")
    SlashCmdList["FA5"]("report")

    local window = env.phase5Namespace.GetReportWindow()
    luaunit.assertNotNil(window)
    luaunit.assertTrue(window:IsShown())
    luaunit.assertTrue(window.reportEditBox.multiLine)
    luaunit.assertEquals(window.reportScrollFrame.scrollChild, window.reportEditBox)

    local report = window.reportEditBox:GetText()
    luaunit.assertStrContains(report, "Phase 5 Compatibility Report")
    luaunit.assertStrContains(report, "Client: 1.60.1")
    luaunit.assertStrContains(report, "RECORDING_STARTED")
    luaunit.assertStrContains(report, "PLAYER_REGEN_DISABLED")
    luaunit.assertStrContains(report, "RECORDING_STOPPED")
end

function TestPhase5Diagnostics.test_copy_report_button_selects_all_and_prompts_ctrl_c()
    local env = newDiagnosticEnv()
    SlashCmdList["FA5"]("start")
    SlashCmdList["FA5"]("report")

    local window = env.phase5Namespace.GetReportWindow()
    local editBox = window.reportEditBox
    window.copyButton.scripts.OnClick()

    luaunit.assertTrue(editBox.focused)
    luaunit.assertTrue(editBox.highlighted)
    luaunit.assertNil(editBox.highlightStart)
    luaunit.assertNil(editBox.highlightStop)
    luaunit.assertStrContains(window.reportHint:GetText(), "Ctrl+C")
end

function TestPhase5Diagnostics.test_report_viewer_handles_empty_record_set()
    local env = newDiagnosticEnv()
    SlashCmdList["FA5"]("report")

    local window = env.phase5Namespace.GetReportWindow()
    luaunit.assertTrue(window:IsShown())
    luaunit.assertStrContains(window.reportEditBox:GetText(), "No diagnostic records yet.")
end

function TestPhase5Diagnostics.test_restricted_aura_scan_is_skipped_before_for_each_aura()
    local env = newDiagnosticEnv()
    env:setAuraDataRestricted(true)
    env:setRestrictionState(0, 2)

    SlashCmdList["FA5"]("start")
    SlashCmdList["FA5"]("scan")

    luaunit.assertEquals(env.auraScanCalls, 0)
    local record = findRecord(env.phase5Namespace.GetRecords(), "AURA_SCAN_SKIPPED_RESTRICTION")
    luaunit.assertNotNil(record)
    luaunit.assertEquals(record.auraSecret, "true")
end

function TestPhase5Diagnostics.test_safe_aura_scan_runs_both_filters_only_when_preflight_is_false()
    local env = newDiagnosticEnv()
    env:setAuras({
        { name = "Helpful Test Aura", helpful = true },
        { name = "Harmful Test Aura", helpful = false }
    })

    SlashCmdList["FA5"]("scan")

    luaunit.assertEquals(env.auraScanCalls, 2)
    luaunit.assertTrue(env.phase5Namespace.GetRecords()[1].label == "AURA_SCAN_OK")
end

function TestPhase5Diagnostics.test_restriction_event_records_pre_and_post_dispatch_states()
    local env = newDiagnosticEnv()
    env:setPlayerState(true, false, true)

    SlashCmdList["FA5"]("start")
    env:setRestrictionState(0, 1)
    env:fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)

    local immediate = findRecord(env.phase5Namespace.GetRecords(), "RESTRICTION_EVENT")
    luaunit.assertNotNil(immediate)
    luaunit.assertEquals(immediate.eventType, "Combat")
    luaunit.assertEquals(immediate.eventState, "Activating")
    luaunit.assertEquals(immediate.frameLockdown, "true")
    luaunit.assertEquals(immediate.playerCombat, "true")

    env:setRestrictionState(0, 2)
    env:setAuraDataRestricted(true)
    env:advance(0)

    local post = findRecord(env.phase5Namespace.GetRecords(), "RESTRICTION_POST_DISPATCH")
    luaunit.assertNotNil(post)
    luaunit.assertEquals(post.auraSecret, "true")
    luaunit.assertStrContains(post.restrictions, "Combat=Active")
end

function TestPhase5Diagnostics.test_unit_aura_event_payload_is_ignored_while_restricted()
    local env = newDiagnosticEnv()
    env:setAuraDataRestricted(true)
    env:setRestrictionState(0, 2)

    SlashCmdList["FA5"]("start")
    env:fire("UNIT_AURA", "player", { __secretValue = true })

    luaunit.assertEquals(env.auraScanCalls, 0)
    luaunit.assertNotNil(findRecord(env.phase5Namespace.GetRecords(), "UNIT_AURA_PLAYER"))
end

function TestPhase5Diagnostics.test_frame_lockdown_and_unit_combat_are_recorded_independently()
    local env = newDiagnosticEnv()
    env:setPlayerState(true, false, false)

    SlashCmdList["FA5"]("start")
    SlashCmdList["FA5"]("status")

    local record = findRecord(env.phase5Namespace.GetRecords(), "RECORDING_STARTED")
    luaunit.assertNotNil(record)
    luaunit.assertEquals(record.frameLockdown, "false")
    luaunit.assertEquals(record.playerCombat, "true")

    local snapshot = env.phase5Namespace.GetSnapshot("ASSERTION")
    luaunit.assertEquals(snapshot.frameLockdown, "false")
    luaunit.assertEquals(snapshot.restrictedFrameLockdown, "false")
    luaunit.assertEquals(snapshot.playerCombat, "true")
end

function TestPhase5Diagnostics.test_out_of_combat_transition_allows_safe_scan_again()
    local env = newDiagnosticEnv()
    SlashCmdList["FA5"]("start")

    env:setRestrictionState(0, 2)
    env:setAuraDataRestricted(true)
    SlashCmdList["FA5"]("scan")
    luaunit.assertEquals(env.auraScanCalls, 0)

    env:setRestrictionState(0, 0)
    env:setAuraDataRestricted(false)
    env:fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    env:advance(0)
    SlashCmdList["FA5"]("scan")

    luaunit.assertEquals(env.auraScanCalls, 2)
    local post = findRecord(env.phase5Namespace.GetRecords(), "RESTRICTION_POST_DISPATCH")
    luaunit.assertNotNil(post)
    luaunit.assertEquals(post.auraSecret, "false")
    luaunit.assertStrContains(post.restrictions, "Combat=Inactive")
end
