local luaunit = require("luaunit")
local WoWMocks = require("support.wow_mocks")

TestBuffProcessing = {}

function TestBuffProcessing:test_buff_scan_waits_until_aura_restrictions_are_lifted(_self)
    local env = WoWMocks.new({
        buffs = true,
        buffDB = {
            enabled = true,
            minDuration = 0,
            channel = "PARTY",
            template = "Missing buffs: {buffs}"
        }
    })

    env:setAuraDataRestricted(true)
    env:fire("GROUP_ROSTER_UPDATE")
    env:advance(3)
    luaunit.assertEquals(#env.chatMessages, 0)

    env:setAuraDataRestricted(false)
    env:fire("PLAYER_REGEN_ENABLED")
    env:advance(3)

    luaunit.assertEquals(#env.chatMessages, 1)
    luaunit.assertStrContains(env.chatMessages[1].message, "Arcane Intellect")
end
