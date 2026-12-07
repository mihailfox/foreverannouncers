local luaunit = require("luaunit")
local WoWMocks = require("support.wow_mocks")

local function makeAura(spellID, spellName, dispelType, auraInstanceID, duration)
    return {
        spellId = spellID,
        name = spellName,
        dispelName = dispelType,
        auraInstanceID = auraInstanceID,
        duration = duration or 8
    }
end

local function newLOCEnv(overrides)
    return WoWMocks.new({
        loc = true,
        locDB = overrides or {
            enabled = true,
            onlyDispellable = false,
            minDuration = 0,
            cooldown = 4,
            channel = "PARTY"
        }
    })
end

TestLossOfControlProcessing = {}

function TestLossOfControlProcessing:setUp()
    self.env = newLOCEnv()
end

function TestLossOfControlProcessing:test_loc_added_event_uses_numeric_effect_index_after_unit_target()
    self.env:setLOCData(7, {
        locType = "STUN",
        duration = 5,
        spellID = 9007,
        displayText = "Indexed Stun"
    })

    self.env:fire("LOSS_OF_CONTROL_ADDED", "player", 7)

    luaunit.assertEquals(self.env.locDataLookupCalls, 1)
    luaunit.assertEquals(self.env.locDataLookupIndexes[1], 7)
    luaunit.assertEquals(#self.env.chatMessages, 1)
    luaunit.assertStrContains(self.env.chatMessages[1].message, "Indexed Stun")
end

function TestLossOfControlProcessing:test_loc_added_event_ignores_non_player_unit_target()
    self.env:setLOCData(1, {
        locType = "STUN",
        duration = 5,
        spellID = 9008,
        displayText = "Party Member Stun"
    })

    self.env:fire("LOSS_OF_CONTROL_ADDED", "party1", 1)

    luaunit.assertEquals(self.env.locDataLookupCalls, 0)
    luaunit.assertEquals(#self.env.chatMessages, 0)
end

function TestLossOfControlProcessing:test_loc_added_event_ignores_non_numeric_effect_index()
    self.env:setLOCData(1, {
        locType = "STUN",
        duration = 5,
        spellID = 9009,
        displayText = "Invalid Index Stun"
    })

    self.env:fire("LOSS_OF_CONTROL_ADDED", "player", "player")

    luaunit.assertEquals(self.env.locDataLookupCalls, 0)
    luaunit.assertEquals(#self.env.chatMessages, 0)
end

function TestLossOfControlProcessing:test_magic_polymorph_uses_dispellable_template()
    self.env:setAuras({ makeAura(9001, "Polymorph", "Magic", 91) })
    self.env:setLOCData(1, {
        locType = "POLYMORPH",
        duration = 8,
        spellID = 9001,
        displayText = "Polymorph"
    })

    self.env:fire("LOSS_OF_CONTROL_ADDED", "player", 1)

    luaunit.assertEquals(#self.env.chatMessages, 1)
    luaunit.assertStrContains(
        self.env.chatMessages[1].message,
        "Dispel me! CC'd: Polymorph (8.0s) [Magic]"
    )
end

function TestLossOfControlProcessing:test_physical_stun_uses_undispellable_template()
    self.env:setAuras({ makeAura(9002, "Cheap Shot", nil, 92) })
    self.env:setLOCData(2, {
        locType = "STUN",
        duration = 6,
        spellID = 9002,
        displayText = "Cheap Shot"
    })

    self.env:fire("LOSS_OF_CONTROL_ADDED", "player", 2)

    luaunit.assertEquals(#self.env.chatMessages, 1)
    luaunit.assertStrContains(
        self.env.chatMessages[1].message,
        "CC'd: Cheap Shot (6.0s) [Undispellable]"
    )
    luaunit.assertNil(string.find(self.env.chatMessages[1].message, "Dispel me!", 1, true))
end

function TestLossOfControlProcessing:test_different_stuns_are_not_suppressed_by_category_cooldown()
    self.env:setAuras({
        makeAura(9101, "Cheap Shot", nil, 101),
        makeAura(9102, "Hammer of Justice", nil, 102)
    })
    self.env:setLOCData(1, {
        locType = "STUN",
        duration = 5,
        spellID = 9101,
        displayText = "Cheap Shot"
    })
    self.env:setLOCData(2, {
        locType = "STUN",
        duration = 5,
        spellID = 9102,
        displayText = "Hammer of Justice"
    })

    self.env:fire("LOSS_OF_CONTROL_ADDED", "player", 1)
    self.env:fire("LOSS_OF_CONTROL_ADDED", "player", 2)

    luaunit.assertEquals(#self.env.chatMessages, 2)
end

function TestLossOfControlProcessing:test_same_spell_is_suppressed_during_spell_cooldown()
    self.env:setAuras({ makeAura(9201, "Repeated Stun", nil, 111) })
    self.env:setLOCData(1, {
        locType = "STUN",
        duration = 5,
        spellID = 9201,
        displayText = "Repeated Stun"
    })

    self.env:fire("LOSS_OF_CONTROL_ADDED", "player", 1)
    self.env:fire("LOSS_OF_CONTROL_ADDED", "player", 1)

    luaunit.assertEquals(#self.env.chatMessages, 1)
end

function TestLossOfControlProcessing:test_only_dispellable_rejects_unmatched_control_effect()
    self.env = newLOCEnv({
        enabled = true,
        onlyDispellable = true,
        minDuration = 0,
        cooldown = 4,
        channel = "PARTY"
    })
    self.env:setLOCData(1, {
        locType = "POLYMORPH",
        duration = 8,
        spellID = 9301,
        displayText = "Unmatched Control"
    })

    self.env:fire("LOSS_OF_CONTROL_ADDED", "player", 1)

    luaunit.assertEquals(#self.env.chatMessages, 0)
end

function TestLossOfControlProcessing:test_only_dispellable_allows_magic_debuff()
    self.env = newLOCEnv({
        enabled = true,
        onlyDispellable = true,
        minDuration = 0,
        cooldown = 4,
        channel = "PARTY"
    })
    self.env:setAuras({ makeAura(9302, "Magic Control", "Magic", 121) })
    self.env:setLOCData(1, {
        locType = "POLYMORPH",
        duration = 8,
        spellID = 9302,
        displayText = "Magic Control"
    })

    self.env:fire("LOSS_OF_CONTROL_ADDED", "player", 1)

    luaunit.assertEquals(#self.env.chatMessages, 1)
    luaunit.assertStrContains(self.env.chatMessages[1].message, "[Magic]")
end

function TestLossOfControlProcessing:test_minimum_duration_and_disabled_categories_are_respected()
    self.env = newLOCEnv({
        enabled = true,
        onlyDispellable = false,
        minDuration = 2,
        cooldown = 4,
        channel = "PARTY"
    })
    self.env:setLOCData(1, {
        locType = "STUN",
        duration = 1,
        spellID = 9401,
        displayText = "Short Stun"
    })
    self.env:fire("LOSS_OF_CONTROL_ADDED", "player", 1)
    luaunit.assertEquals(#self.env.chatMessages, 0)

    self.env.db.loc.minDuration = 0
    self.env.db.loc.types.STUN = false
    self.env:setLOCData(2, {
        locType = "STUN",
        duration = 8,
        spellID = 9402,
        displayText = "Disabled Category"
    })
    self.env:fire("LOSS_OF_CONTROL_ADDED", "player", 2)

    luaunit.assertEquals(#self.env.chatMessages, 0)
end

function TestLossOfControlProcessing:test_secret_aura_restriction_reports_unknown_dispel_status()
    self.env:setAuraDataRestricted(true)
    self.env:setLOCData(1, {
        locType = "POLYMORPH",
        duration = 8,
        spellID = 9601,
        displayText = "Restricted Polymorph"
    })

    self.env:fire("LOSS_OF_CONTROL_ADDED", "player", 1)

    luaunit.assertEquals(#self.env.chatMessages, 1)
    luaunit.assertStrContains(self.env.chatMessages[1].message, "Restricted Polymorph")
    luaunit.assertStrContains(self.env.chatMessages[1].message, "[Unknown]")
    luaunit.assertNil(string.find(self.env.chatMessages[1].message, "Dispel me!", 1, true))
end

function TestLossOfControlProcessing:test_only_dispellable_skips_when_aura_status_is_restricted()
    self.env = newLOCEnv({
        enabled = true,
        onlyDispellable = true,
        minDuration = 0,
        cooldown = 4,
        channel = "PARTY"
    })
    self.env:setAuraDataRestricted(true)
    self.env:setLOCData(1, {
        locType = "POLYMORPH",
        duration = 8,
        spellID = 9602,
        displayText = "Unknown Dispel Status"
    })

    self.env:fire("LOSS_OF_CONTROL_ADDED", "player", 1)
    luaunit.assertEquals(#self.env.chatMessages, 0)
end

function TestLossOfControlProcessing:test_debuff_module_announcement_suppresses_matching_loc_announcement()
    self.env = WoWMocks.new({
        debuffs = true,
        loc = true,
        debuffDB = {
            enabled = true,
            cooldown = 5,
            minDuration = 0,
            channel = "PARTY"
        },
        locDB = {
            enabled = true,
            onlyDispellable = false,
            minDuration = 0,
            cooldown = 4,
            channel = "PARTY"
        }
    })

    self.env:setAuras({ makeAura(9501, "Shared Spell", "Magic", 131) })
    self.env:fireAuraUpdate()
    luaunit.assertEquals(#self.env.chatMessages, 1)

    self.env:setLOCData(1, {
        locType = "POLYMORPH",
        duration = 8,
        spellID = 9501,
        displayText = "Shared Spell"
    })
    self.env:fire("LOSS_OF_CONTROL_ADDED", "player", 1)

    luaunit.assertEquals(#self.env.chatMessages, 1)
end
