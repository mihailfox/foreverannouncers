local luaunit = require("luaunit")
local WoWMocks = require("support.wow_mocks")

local function makeAura(spellID, spellName, dispelType, auraInstanceID, duration)
    return {
        spellId = spellID,
        name = spellName,
        dispelName = dispelType,
        auraInstanceID = auraInstanceID,
        duration = duration or 12
    }
end

local function newDebuffEnv(overrides, includeLOC)
    return WoWMocks.new({
        debuffs = true,
        loc = includeLOC == true,
        debuffDB = overrides or {
            enabled = true,
            cooldown = 5,
            minDuration = 0,
            channel = "PARTY"
        },
        locDB = {
            enabled = true,
            cooldown = 4,
            minDuration = 0,
            channel = "PARTY"
        }
    })
end

TestDebuffProcessing = {}

function TestDebuffProcessing:setUp()
    self.env = newDebuffEnv()
end

function TestDebuffProcessing:test_new_debuff_is_announced_once_across_repeated_aura_updates()
    local aura = makeAura(1001, "Curse of Weakness", "Magic", 11)
    self.env:setAuras({ aura })

    self.env:fireAuraUpdate()
    self.env:fireAuraUpdate()

    luaunit.assertEquals(#self.env.chatMessages, 1)
    luaunit.assertStrContains(self.env.chatMessages[1].message, "Curse of Weakness")
    luaunit.assertEquals(self.env.chatMessages[1].channel, "PARTY")
end

function TestDebuffProcessing:test_same_type_debuffs_wait_for_cooldown_and_drain_in_order()
    local first = makeAura(1001, "First Magic", "Magic", 11)
    local second = makeAura(1002, "Second Magic", "Magic", 12)
    local third = makeAura(1003, "Third Magic", "Magic", 13)

    self.env:setAuras({ first })
    self.env:fireAuraUpdate()
    luaunit.assertEquals(#self.env.chatMessages, 1)

    self.env:setAuras({ first, second, third })
    self.env:fireAuraUpdate()
    luaunit.assertEquals(#self.env.chatMessages, 1)

    self.env:advance(5)
    luaunit.assertEquals(#self.env.chatMessages, 2)
    luaunit.assertStrContains(self.env.chatMessages[2].message, "Second Magic")

    self.env:advance(5)
    luaunit.assertEquals(#self.env.chatMessages, 3)
    luaunit.assertStrContains(self.env.chatMessages[3].message, "Third Magic")
end

function TestDebuffProcessing:test_pending_debuff_is_removed_when_aura_disappears()
    local first = makeAura(2001, "First Magic", "Magic", 21)
    local pending = makeAura(2002, "Removed Before Delivery", "Magic", 22)

    self.env:setAuras({ first })
    self.env:fireAuraUpdate()
    self.env:setAuras({ first, pending })
    self.env:fireAuraUpdate()
    luaunit.assertEquals(#self.env.chatMessages, 1)

    self.env:setAuras({ first })
    self.env:fireAuraUpdate()
    self.env:advance(10)

    luaunit.assertEquals(#self.env.chatMessages, 1)
end

function TestDebuffProcessing:test_dispel_types_have_independent_cooldowns()
    local firstMagic = makeAura(3001, "First Magic", "Magic", 31)
    local secondMagic = makeAura(3002, "Second Magic", "Magic", 32)
    local curse = makeAura(3003, "Curse", "Curse", 33)

    self.env:setAuras({ firstMagic })
    self.env:fireAuraUpdate()
    self.env:advance(1)

    self.env:setAuras({ firstMagic, secondMagic, curse })
    self.env:fireAuraUpdate()

    luaunit.assertEquals(#self.env.chatMessages, 2)
    luaunit.assertStrContains(self.env.chatMessages[2].message, "Curse")

    self.env:advance(4)
    luaunit.assertEquals(#self.env.chatMessages, 3)
    luaunit.assertStrContains(self.env.chatMessages[3].message, "Second Magic")
end

function TestDebuffProcessing:test_pending_debuff_is_suppressed_when_loc_announces_same_spell()
    local first = makeAura(4001, "Initial Magic", "Magic", 41)
    local pending = makeAura(4002, "Polymorph", "Magic", 42)

    self.env = newDebuffEnv(nil, true)
    self.env:setAuras({ first })
    self.env:fireAuraUpdate()
    self.env:advance(1)

    self.env:setAuras({ first, pending })
    self.env:fireAuraUpdate()
    luaunit.assertEquals(#self.env.chatMessages, 1)

    self.env:setLOCData(7, {
        locType = "POLYMORPH",
        duration = 6,
        spellID = 4002,
        displayText = "Polymorph"
    })
    self.env:fire("LOSS_OF_CONTROL_ADDED", "player", 7)
    luaunit.assertEquals(#self.env.chatMessages, 2)
    luaunit.assertStrContains(self.env.chatMessages[2].message, "Polymorph")

    self.env:advance(4)
    luaunit.assertEquals(#self.env.chatMessages, 2)
end

function TestDebuffProcessing:test_pending_entry_waits_until_party_channel_becomes_available()
    self.env = newDebuffEnv({
        enabled = true,
        cooldown = 5,
        minDuration = 0,
        channel = "PARTY"
    })
    self.env:setGroupAvailable(false)
    self.env:setAuras({ makeAura(5001, "Queued Until Group", "Magic", 51) })
    self.env:fireAuraUpdate()

    luaunit.assertEquals(#self.env.chatMessages, 0)

    self.env:setGroupAvailable(true)
    self.env:fire("GROUP_ROSTER_UPDATE")
    luaunit.assertEquals(#self.env.chatMessages, 1)
    luaunit.assertStrContains(self.env.chatMessages[1].message, "Queued Until Group")
end

function TestDebuffProcessing:test_minimum_duration_filter_is_applied()
    self.env = newDebuffEnv({
        enabled = true,
        cooldown = 5,
        minDuration = 3,
        channel = "PARTY"
    })
    self.env:setAuras({ makeAura(6001, "Short Debuff", "Magic", 61, 2) })
    self.env:fireAuraUpdate()

    luaunit.assertEquals(#self.env.chatMessages, 0)
end

function TestDebuffProcessing:test_fallback_tracking_without_aura_instance_id_is_stable()
    local aura = makeAura(7001, "Fallback Aura", "Magic", nil)
    self.env:setAuras({ aura })

    self.env:fireAuraUpdate()
    self.env:fireAuraUpdate()

    luaunit.assertEquals(#self.env.chatMessages, 1)
end

function TestDebuffProcessing:test_disabled_module_does_not_announce()
    self.env.db.debuffs.enabled = false
    self.env:setAuras({ makeAura(8001, "Disabled Debuff", "Magic", 81) })
    self.env:fireAuraUpdate()

    luaunit.assertEquals(#self.env.chatMessages, 0)
end

function TestDebuffProcessing:test_secret_aura_restriction_skips_scan_and_rescans_when_lifted()
    self.env:setAuraDataRestricted(true)
    self.env:setAuras({ makeAura(9001, "Applied While Restricted", "Magic", 91) })

    -- The mock AuraUtil raises the same GetAuraSlots error if the scan is attempted.
    self.env:fireAuraUpdate()
    luaunit.assertEquals(#self.env.chatMessages, 0)

    self.env:setAuraDataRestricted(false)
    self.env:fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)

    luaunit.assertEquals(#self.env.chatMessages, 1)
    luaunit.assertStrContains(self.env.chatMessages[1].message, "Applied While Restricted")
end

function TestDebuffProcessing:test_pending_alert_waits_for_safe_rescan_before_delivery()
    local first = makeAura(9101, "Initial Magic", "Magic", 101)
    local removed = makeAura(9102, "Removed During Restriction", "Magic", 102)

    self.env:setAuras({ first })
    self.env:fireAuraUpdate()
    self.env:advance(1)

    self.env:setAuras({ first, removed })
    self.env:fireAuraUpdate()
    luaunit.assertEquals(#self.env.chatMessages, 1)

    self.env:setAuraDataRestricted(true)
    self.env:setAuras({ first })
    self.env:fireAuraUpdate()
    self.env:advance(10)
    luaunit.assertEquals(#self.env.chatMessages, 1)

    self.env:setAuraDataRestricted(false)
    self.env:fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    self.env:advance(10)
    luaunit.assertEquals(#self.env.chatMessages, 1)
end
