local luaunit = require("luaunit")
local WoWMocks = require("support.wow_mocks")

TestBuffProcessing = {}

local function newBuffEnv(playerClass, groupMembers, overrides, minDuration)
    return WoWMocks.new({
        buffs = true,
        playerClass = playerClass or "MAGE",
        groupMembers = groupMembers or {},
        buffDB = {
            enabled = true,
            minDuration = minDuration == nil and 0 or minDuration,
            channel = "PARTY",
            template = "Missing: {buffs}",
            overrides = overrides or {}
        }
    })
end

local function runAutomaticCheck(env)
    env:fire("GROUP_ROSTER_UPDATE")
    env:advance(env.db.buffs.minDuration)
end

local function runForcedCheck()
    SlashCmdList["FOREVERBUFF"]("check")
end

local function getRequestedBuffs(env)
    local result = {}
    local messages = env:messages()
    if #messages == 0 then
        return result
    end

    local payload = string.match(messages[#messages], "^Missing: (.*)$")
    luaunit.assertNotNil(payload)

    for item in string.gmatch(payload, "([^,]+)") do
        item = string.gsub(item, "^%s+", "")
        item = string.gsub(item, "%s+$", "")
        result[item] = true
    end
    return result
end

local function assertRequestedBuffs(env, expected)
    local actual = getRequestedBuffs(env)
    luaunit.assertEquals(actual, expected)
end

local function expectedSet(items)
    local result = {}
    for _, item in ipairs(items) do
        result[item] = true
    end
    return result
end

local function paladinMembers(count)
    local members = {}
    for index = 1, count do
        members[index] = { class = "PALADIN" }
    end
    return members
end

function TestBuffProcessing.test_all_nine_class_recommendation_profiles()
    local profiles = {
        WARRIOR = { "Fortitude", "Mark of the Wild", "Thorns" },
        ROGUE = { "Fortitude", "Mark of the Wild" },
        HUNTER = { "Fortitude", "Spirit", "Arcane Intellect", "Mark of the Wild" },
        MAGE = { "Fortitude", "Spirit", "Arcane Intellect", "Mark of the Wild" },
        WARLOCK = { "Fortitude", "Spirit", "Arcane Intellect", "Mark of the Wild" },
        PRIEST = { "Fortitude", "Spirit", "Arcane Intellect", "Mark of the Wild" },
        DRUID = { "Fortitude", "Spirit", "Arcane Intellect", "Mark of the Wild", "Thorns" },
        SHAMAN = { "Fortitude", "Spirit", "Arcane Intellect", "Mark of the Wild" },
        PALADIN = {
            "Fortitude", "Spirit", "Arcane Intellect", "Mark of the Wild",
            "Thorns", "Blessing of Kings"
        }
    }

    for class, expected in pairs(profiles) do
        local env = newBuffEnv(class, {
            { class = "PRIEST" },
            { class = "DRUID" },
            { class = "MAGE" }
        }, {
            BOK = "OFF",
            BOM = "OFF",
            BOW = "OFF",
            BOS = "OFF",
            BOSANC = "OFF"
        })
        runForcedCheck()
        assertRequestedBuffs(env, expectedSet(expected))
    end
end

function TestBuffProcessing.test_paladin_priority_profiles_for_all_nine_player_classes()
    local allocations = {
        WARRIOR = { "Blessing of Kings", "Blessing of Might", "Blessing of Sanctuary", "Blessing of Wisdom" },
        ROGUE = { "Blessing of Kings", "Blessing of Might", "Blessing of Salvation", "Blessing of Wisdom" },
        HUNTER = { "Blessing of Kings", "Blessing of Might", "Blessing of Wisdom", "Blessing of Salvation" },
        MAGE = { "Blessing of Kings", "Blessing of Wisdom", "Blessing of Salvation", "Blessing of Might" },
        WARLOCK = { "Blessing of Kings", "Blessing of Wisdom", "Blessing of Salvation", "Blessing of Might" },
        PRIEST = { "Blessing of Kings", "Blessing of Wisdom", "Blessing of Salvation", "Blessing of Might" },
        DRUID = { "Blessing of Kings", "Blessing of Might", "Blessing of Wisdom", "Blessing of Salvation" },
        SHAMAN = { "Blessing of Kings", "Blessing of Wisdom", "Blessing of Salvation", "Blessing of Might" },
        PALADIN = { "Blessing of Kings", "Blessing of Might", "Blessing of Wisdom", "Blessing of Salvation" }
    }
    local allBlessings = {
        "Blessing of Kings",
        "Blessing of Might",
        "Blessing of Wisdom",
        "Blessing of Salvation",
        "Blessing of Sanctuary"
    }

    for class, expected in pairs(allocations) do
        local paladinCount = class == "PALADIN" and 3 or 4
        local env = newBuffEnv(class, paladinMembers(paladinCount))
        runForcedCheck()

        local actual = getRequestedBuffs(env)
        local expectedBlessings = expectedSet(expected)
        for _, blessing in ipairs(allBlessings) do
            luaunit.assertEquals(
                actual[blessing] == true,
                expectedBlessings[blessing] == true,
                class .. " allocation mismatch for " .. blessing
            )
        end
    end
end

function TestBuffProcessing.test_multiple_paladins_allocate_more_blessings_and_react_to_roster_changes()
    local env = newBuffEnv("MAGE", paladinMembers(1))

    runForcedCheck()
    local onePaladin = getRequestedBuffs(env)
    luaunit.assertTrue(onePaladin["Blessing of Kings"])
    luaunit.assertNil(onePaladin["Blessing of Wisdom"])

    env:setGroupMembers(paladinMembers(2))
    runForcedCheck()
    local twoPaladins = getRequestedBuffs(env)
    luaunit.assertTrue(twoPaladins["Blessing of Kings"])
    luaunit.assertTrue(twoPaladins["Blessing of Wisdom"])
    luaunit.assertNil(twoPaladins["Blessing of Salvation"])

    env:setGroupMembers(paladinMembers(3))
    runForcedCheck()
    local threePaladins = getRequestedBuffs(env)
    luaunit.assertTrue(threePaladins["Blessing of Kings"])
    luaunit.assertTrue(threePaladins["Blessing of Wisdom"])
    luaunit.assertTrue(threePaladins["Blessing of Salvation"])
end

function TestBuffProcessing.test_overrides_support_auto_on_and_off_modes()
    local env = newBuffEnv("MAGE", {
        { class = "PALADIN" },
        { class = "DRUID" },
        { class = "PRIEST" }
    }, {
        FORTITUDE = "OFF",
        SPIRIT = "OFF",
        SHADOWPROT = "ON",
        THORNS = "ON",
        BOK = "OFF"
    })

    runForcedCheck()
    assertRequestedBuffs(env, expectedSet({
        "Arcane Intellect",
        "Mark of the Wild",
        "Shadow Protection",
        "Thorns",
        "Blessing of Wisdom"
    }))
end

function TestBuffProcessing.test_on_override_does_not_ignore_missing_provider_class()
    local env = newBuffEnv("MAGE", {}, { THORNS = "ON" })

    runForcedCheck()
    local actual = getRequestedBuffs(env)
    luaunit.assertNil(actual["Thorns"])
end

function TestBuffProcessing.test_alternative_buff_names_satisfy_all_buff_entries()
    local allOverrides = {
        FORTITUDE = "ON",
        SPIRIT = "ON",
        SHADOWPROT = "ON",
        INTELLECT = "ON",
        MOTW = "ON",
        THORNS = "ON",
        BOK = "ON",
        BOM = "ON",
        BOW = "ON",
        BOS = "ON",
        BOSANC = "ON"
    }
    local env = newBuffEnv("MAGE", {
        { class = "PRIEST" },
        { class = "DRUID" },
        { class = "PALADIN" }
    }, allOverrides)

    local alternateNames = {
        "Prayer of Fortitude",
        "Prayer of Spirit",
        "Prayer of Shadow Protection",
        "Arcane Brilliance",
        "Gift of the Wild",
        "Thorns",
        "Greater Blessing of Kings",
        "Greater Blessing of Might",
        "Greater Blessing of Wisdom",
        "Greater Blessing of Salvation",
        "Greater Blessing of Sanctuary"
    }
    local auras = {}
    for _, name in ipairs(alternateNames) do
        table.insert(auras, { name = name, helpful = true })
    end
    env:setAuras(auras)

    runForcedCheck()
    luaunit.assertEquals(#env.chatMessages, 0)
end

function TestBuffProcessing.test_automatic_requests_obey_thirty_second_cooldown()
    local env = newBuffEnv("MAGE", {
        { class = "PRIEST" },
        { class = "DRUID" }
    }, nil, 0.5)

    runAutomaticCheck(env)
    luaunit.assertEquals(#env.chatMessages, 1)

    runAutomaticCheck(env)
    luaunit.assertEquals(#env.chatMessages, 1)

    env:advance(29)
    runAutomaticCheck(env)
    luaunit.assertEquals(#env.chatMessages, 2)
end

function TestBuffProcessing.test_combat_and_dead_player_restrictions_block_automatic_and_forced_checks()
    local states = {
        { name = "combat", inCombat = true, isDead = false },
        { name = "dead", inCombat = false, isDead = true }
    }

    for _, state in ipairs(states) do
        local env = newBuffEnv("MAGE")
        env:setPlayerState(state.inCombat, state.isDead)

        runAutomaticCheck(env)
        runForcedCheck()

        luaunit.assertEquals(#env.chatMessages, 0, state.name .. " player must not request buffs")
    end
end

function TestBuffProcessing.test_forced_check_bypasses_the_request_cooldown()
    local env = newBuffEnv("MAGE", {
        { class = "PRIEST" },
        { class = "DRUID" }
    }, nil, 0.5)

    runAutomaticCheck(env)
    luaunit.assertEquals(#env.chatMessages, 1)

    runForcedCheck()
    luaunit.assertEquals(#env.chatMessages, 2)
end

function TestBuffProcessing.test_disconnected_provider_does_not_count_for_forced_buffs()
    local env = newBuffEnv("MAGE", {
        { class = "DRUID", connected = false }
    }, {
        THORNS = "ON"
    })

    runForcedCheck()
    luaunit.assertNil(getRequestedBuffs(env)["Thorns"])
end

function TestBuffProcessing.test_buff_scan_waits_until_aura_restrictions_are_lifted()
    local env = newBuffEnv("MAGE", {}, nil, 0)

    env:setAuraDataRestricted(true)
    env:fire("GROUP_ROSTER_UPDATE")
    env:advance(0)
    luaunit.assertEquals(#env.chatMessages, 0)

    env:setAuraDataRestricted(false)
    env:fire("PLAYER_REGEN_ENABLED")
    env:advance(0)

    luaunit.assertTrue(getRequestedBuffs(env)["Arcane Intellect"])
end
