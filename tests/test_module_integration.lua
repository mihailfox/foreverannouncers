local luaunit = require("luaunit")
local WoWMocks = require("support.wow_mocks")

TestModuleIntegration = {}

local function makeAura(spellID, spellName, dispelType, auraInstanceID, duration, helpful)
    return {
        spellId = spellID,
        name = spellName,
        dispelName = dispelType,
        auraInstanceID = auraInstanceID,
        duration = duration or 8,
        helpful = helpful == true
    }
end

local function newIntegratedEnv(overrides)
    overrides = overrides or {}

    return WoWMocks.new({
        debuffs = true,
        buffs = true,
        loc = true,
        playerClass = overrides.playerClass or "MAGE",
        groupMembers = overrides.groupMembers or {
            { class = "PRIEST" },
            { class = "DRUID" }
        },
        debuffDB = {
            enabled = overrides.debuffEnabled ~= false,
            cooldown = overrides.debuffCooldown or 5,
            minDuration = 0,
            groupJoinDelay = overrides.groupJoinDelay == nil and 0 or overrides.groupJoinDelay,
            channel = "PARTY",
            template = "Debuff: {spell} [{type}]"
        },
        buffDB = {
            enabled = overrides.buffEnabled == true,
            minDuration = overrides.buffDelay == nil and 1 or overrides.buffDelay,
            channel = "PARTY",
            template = "Missing buffs: {buffs}"
        },
        locDB = {
            enabled = overrides.locEnabled ~= false,
            onlyDispellable = overrides.onlyDispellable == true,
            minDuration = 0,
            cooldown = overrides.locCooldown or 4,
            channel = "PARTY",
            template = "Control: {cc} [{dispel}]",
            dispelTemplate = "Dispel: {cc} [{dispel}]"
        }
    })
end

local function assertMessage(env, index, fragment)
    luaunit.assertNotNil(env.chatMessages[index], "Expected message " .. index)
    luaunit.assertStrContains(env.chatMessages[index].message, fragment)
    luaunit.assertEquals(env.chatMessages[index].channel, "PARTY")
end

local function makeLOC(env, index, spellID, displayText, locType, duration)
    env:setLOCData(index, {
        locType = locType or "POLYMORPH",
        duration = duration or 8,
        spellID = spellID,
        displayText = displayText
    })
    env:fire("LOSS_OF_CONTROL_ADDED", "player", index)
end

function TestModuleIntegration.test_all_three_modules_share_one_runtime_and_preserve_event_order()
    local env = newIntegratedEnv({ buffEnabled = true })
    local polymorph = makeAura(11001, "Polymorph", "Magic", 201)

    env:fire("GROUP_ROSTER_UPDATE")
    env:advance(0) -- Complete the configured zero-second join baseline.
    env:setAuras({ polymorph })
    env:fireAuraUpdate()
    makeLOC(env, 1, 11001, "Polymorph")

    luaunit.assertEquals(#env.chatMessages, 1)
    assertMessage(env, 1, "Debuff: Polymorph [Magic]")

    env:advance(1)

    luaunit.assertEquals(#env.chatMessages, 2)
    assertMessage(env, 2, "Missing buffs:")
    luaunit.assertStrContains(env.chatMessages[2].message, "Arcane Intellect")
end

function TestModuleIntegration.test_loc_first_suppresses_later_debuff_scan()
    local env = newIntegratedEnv()
    env:setAuras({ makeAura(11002, "Polymorph", "Magic", 202) })

    makeLOC(env, 1, 11002, "Polymorph")
    env:fireAuraUpdate()

    luaunit.assertEquals(#env.chatMessages, 1)
    assertMessage(env, 1, "Dispel: Polymorph [Magic]")
end

function TestModuleIntegration.test_debuff_first_suppresses_later_loc_event()
    local env = newIntegratedEnv()
    env:setAuras({ makeAura(11003, "Polymorph", "Magic", 203) })

    env:fireAuraUpdate()
    makeLOC(env, 1, 11003, "Polymorph")

    luaunit.assertEquals(#env.chatMessages, 1)
    assertMessage(env, 1, "Debuff: Polymorph [Magic]")
end

function TestModuleIntegration.test_loc_and_debuff_deduplicate_by_spell_id_when_names_differ()
    local env = newIntegratedEnv()
    env:setAuras({ makeAura(11004, "Aura-side Name", "Magic", 204) })

    makeLOC(env, 1, 11004, "Combat-log Display Name")
    env:fireAuraUpdate()

    luaunit.assertEquals(#env.chatMessages, 1)
    assertMessage(env, 1, "Dispel: Aura-side Name [Magic]")
end

function TestModuleIntegration.test_loc_and_debuff_deduplicate_by_name_when_spell_id_is_secret()
    local env = newIntegratedEnv()
    local secretSpellID = { __secretValue = true }
    env:setAuras({ makeAura(secretSpellID, "Name-only Identity", "Magic", 205) })

    makeLOC(env, 1, nil, "Name-only Identity")
    env:fireAuraUpdate()

    luaunit.assertEquals(#env.chatMessages, 1)
    assertMessage(env, 1, "Dispel: Name-only Identity [Magic]")
end

function TestModuleIntegration.test_pending_debuff_is_suppressed_when_loc_announces_same_spell()
    local env = newIntegratedEnv()
    local first = makeAura(11006, "First Magic", "Magic", 206)
    local queued = makeAura(11007, "Queued Polymorph", "Magic", 207)

    env:setAuras({ first })
    env:fireAuraUpdate()
    luaunit.assertEquals(#env.chatMessages, 1)

    env:advance(1)
    env:setAuras({ first, queued })
    env:fireAuraUpdate()
    luaunit.assertEquals(#env.chatMessages, 1)

    makeLOC(env, 2, 11007, "Queued Polymorph")
    luaunit.assertEquals(#env.chatMessages, 2)
    assertMessage(env, 2, "Dispel: Queued Polymorph [Magic]")

    env:advance(4)
    luaunit.assertEquals(#env.chatMessages, 2)
end

function TestModuleIntegration.test_unrelated_loc_event_does_not_consume_debuff_category_cooldown()
    local env = newIntegratedEnv()
    local first = makeAura(11008, "First Magic", "Magic", 208)
    local queued = makeAura(11009, "Second Magic", "Magic", 209)
    local curse = makeAura(11010, "Curse", "Curse", 210)

    env:setAuras({ first })
    env:fireAuraUpdate()
    luaunit.assertEquals(#env.chatMessages, 1)

    env:advance(1)
    env:setAuras({ first, queued, curse })
    env:fireAuraUpdate()
    luaunit.assertEquals(#env.chatMessages, 2)
    assertMessage(env, 2, "Debuff: Curse [Curse]")

    makeLOC(env, 3, 11999, "Unrelated Fear", "FEAR")
    luaunit.assertEquals(#env.chatMessages, 3)
    assertMessage(env, 3, "Control: Unrelated Fear")

    env:advance(4)
    luaunit.assertEquals(#env.chatMessages, 4)
    assertMessage(env, 4, "Debuff: Second Magic [Magic]")
end

function TestModuleIntegration.test_distinct_loc_spells_in_same_category_are_not_globally_throttled()
    local env = newIntegratedEnv()
    env:setAuras({
        makeAura(11011, "First Polymorph", "Magic", 211),
        makeAura(11012, "Second Polymorph", "Magic", 212)
    })

    makeLOC(env, 1, 11011, "First Polymorph")
    makeLOC(env, 2, 11012, "Second Polymorph")
    env:fireAuraUpdate()

    luaunit.assertEquals(#env.chatMessages, 2)
    assertMessage(env, 1, "Dispel: First Polymorph [Magic]")
    assertMessage(env, 2, "Dispel: Second Polymorph [Magic]")
end

function TestModuleIntegration.test_buff_request_does_not_claim_or_suppress_debuff_spell_alert()
    local env = newIntegratedEnv({ buffEnabled = true })

    env:fire("GROUP_ROSTER_UPDATE")
    env:advance(1)
    luaunit.assertEquals(#env.chatMessages, 1)
    assertMessage(env, 1, "Missing buffs:")

    env:setAuras({ makeAura(11013, "Arcane Intellect", "Magic", 213) })
    env:fireAuraUpdate()

    luaunit.assertEquals(#env.chatMessages, 2)
    assertMessage(env, 2, "Debuff: Arcane Intellect [Magic]")
end

function TestModuleIntegration.test_debuff_category_iteration_order_is_stable_across_mixed_auras()
    local env = newIntegratedEnv()
    env:setAuras({
        makeAura(11014, "Disease First In Aura List", "Disease", 214),
        makeAura(11015, "Poison Second In Aura List", "Poison", 215),
        makeAura(11016, "Curse Third In Aura List", "Curse", 216),
        makeAura(11017, "Magic Last In Aura List", "Magic", 217)
    })

    env:fireAuraUpdate()

    luaunit.assertEquals(#env.chatMessages, 4)
    assertMessage(env, 1, "Magic Last In Aura List")
    assertMessage(env, 2, "Curse Third In Aura List")
    assertMessage(env, 3, "Poison Second In Aura List")
    assertMessage(env, 4, "Disease First In Aura List")
end


function TestModuleIntegration.test_all_announcer_option_pages_have_functional_vertical_scroll_frames()
    local env = WoWMocks.new({
        debuffs = true,
        buffs = true,
        loc = true,
        socialThanks = true
    })

    local scrollFrames = {}
    for _, frame in ipairs(env.frames) do
        if frame.template == "UIPanelScrollFrameTemplate" then
            table.insert(scrollFrames, frame)
        end
    end

    luaunit.assertEquals(#scrollFrames, 4)

    for _, scrollFrame in ipairs(scrollFrames) do
        luaunit.assertTrue(scrollFrame.mouseWheelEnabled)
        luaunit.assertNotNil(scrollFrame.scrollChild)
        luaunit.assertTrue(scrollFrame.scrollChild.height > 500)

        scrollFrame:SetHeight(400)
        scrollFrame.scripts.OnMouseWheel(scrollFrame, -1)

        luaunit.assertEquals(scrollFrame.verticalScroll, 100)
        luaunit.assertTrue(
            scrollFrame.verticalScroll <= scrollFrame:GetVerticalScrollRange()
        )
    end
end

function TestModuleIntegration.test_options_cards_have_consistent_padding_and_vertical_gaps()
    local env = WoWMocks.new({
        debuffs = true,
        buffs = true,
        loc = true,
        socialThanks = true
    })

    local cardsByParent = {}
    local cardCount = 0

    for _, frame in ipairs(env.frames) do
        if frame.frameType == "Frame" and frame.template == "BackdropTemplate" then
            local topLeft
            local topRight
            for _, point in ipairs(frame.points or {}) do
                if point[2] == frame.parent and point[1] == "TOPLEFT" then
                    topLeft = point
                elseif point[2] == frame.parent and point[1] == "TOPRIGHT" then
                    topRight = point
                end
            end

            if topLeft and topRight then
                cardCount = cardCount + 1
                luaunit.assertEquals(topLeft[4], 18)
                luaunit.assertEquals(topRight[4], -18)

                cardsByParent[frame.parent] = cardsByParent[frame.parent] or {}
                table.insert(cardsByParent[frame.parent], {
                    top = -(topLeft[5] or 0),
                    height = frame.height or 0
                })
            end
        end
    end

    luaunit.assertEquals(cardCount, 14)

    local parentCount = 0
    for _, cards in pairs(cardsByParent) do
        if #cards > 1 then
            parentCount = parentCount + 1
            table.sort(cards, function(left, right)
                return left.top < right.top
            end)

            for index = 1, #cards - 1 do
                local gap = cards[index + 1].top - cards[index].top - cards[index].height
                luaunit.assertTrue(gap >= 20, "Options cards must have at least 20 px between them")
            end
        end
    end

    luaunit.assertEquals(parentCount, 4)
end
