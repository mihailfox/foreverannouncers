local luaunit = require("luaunit")
local WoWMocks = require("support.wow_mocks")

TestCoreSpellAlerts = {}

function TestCoreSpellAlerts:setUp()
    self.env = WoWMocks.new()
    self.NS = self.env.NS
end

function TestCoreSpellAlerts:test_claim_is_atomic_for_spell_id_and_name()
    luaunit.assertTrue(self.NS.TryClaimSpellAlert(12345, "Polymorph", 3.0))
    luaunit.assertFalse(self.NS.TryClaimSpellAlert(12345, "Polymorph", 3.0))
    luaunit.assertTrue(self.NS.WasSpellRecentlyAnnounced(12345, nil, 3.0))
    luaunit.assertTrue(self.NS.WasSpellRecentlyAnnounced(nil, "Polymorph", 3.0))
end

function TestCoreSpellAlerts:test_claim_can_be_reacquired_after_duplicate_window()
    luaunit.assertTrue(self.NS.TryClaimSpellAlert(12345, "Polymorph", 3.0))
    self.env:advance(3.01)
    luaunit.assertFalse(self.NS.WasSpellRecentlyAnnounced(12345, "Polymorph", 3.0))
    luaunit.assertTrue(self.NS.TryClaimSpellAlert(12345, "Polymorph", 3.0))
end

function TestCoreSpellAlerts:test_announcement_since_detects_claim_made_after_queueing()
    local queuedAt = self.env.clock.now
    self.env:advance(1.25)
    self.NS.MarkSpellAnnounced(54321, "Hex")

    luaunit.assertTrue(self.NS.WasSpellAnnouncedSince(54321, "Hex", queuedAt))
    luaunit.assertFalse(self.NS.WasSpellAnnouncedSince(99999, "Other Spell", queuedAt))
end

function TestCoreSpellAlerts:test_announcement_history_is_bounded()
    self.NS.MarkSpellAnnounced(54321, "Hex")
    luaunit.assertTrue(self.NS.WasSpellAnnouncedSince(54321, "Hex", 0))

    self.env:advance(301)
    luaunit.assertFalse(self.NS.WasSpellRecentlyAnnounced(54321, "Hex", 3.0))
    luaunit.assertFalse(self.NS.WasSpellAnnouncedSince(54321, "Hex", 0))
end

function TestCoreSpellAlerts:test_auto_channel_prefers_raid_then_instance_then_party()
    self.env.group.raid = true
    self.env.group.instance = true
    self.NS.SendAlert("Raid message", "AUTO", false)
    luaunit.assertEquals(self.env.chatMessages[1].channel, "RAID")

    self.env.group.raid = false
    self.NS.SendAlert("Instance message", "AUTO", false)
    luaunit.assertEquals(self.env.chatMessages[2].channel, "INSTANCE_CHAT")

    self.env.group.instance = false
    self.NS.SendAlert("Party message", "AUTO", false)
    luaunit.assertEquals(self.env.chatMessages[3].channel, "PARTY")
end

function TestCoreSpellAlerts:test_self_channel_is_always_available()
    luaunit.assertTrue(self.NS.CanSendToChannel("SELF"))
end
