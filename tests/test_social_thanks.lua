local luaunit = require("luaunit")
local WoWMocks = require("support.wow_mocks")

TestSocialThanks = {}

local function makeAura(id, spellID, name, casterGUID, duration, fromLocalPlayerOrPet)
    return {
        auraInstanceID = id,
        spellId = spellID,
        name = name,
        duration = duration or 1800,
        isHelpful = true,
        helpful = true,
        isFromPlayerOrPlayerPet = fromLocalPlayerOrPet == true,
        casterGUID = casterGUID
    }
end

local function newSocialEnv(overrides)
    overrides = overrides or {}
    return WoWMocks.new({
        socialThanks = true,
        auras = overrides.auras or {},
        playerInfoByGUID = overrides.playerInfoByGUID or {},
        socialThanksDB = {
            enabled = overrides.enabled ~= false,
            sendWhisper = overrides.sendWhisper ~= false,
            sendEmote = overrides.sendEmote == true,
            emote = overrides.emote or "THANK",
            ignoreGroupMembers = overrides.ignoreGroupMembers == true,
            ignorePlayers = overrides.ignorePlayers or "",
            ignoreSpellIDs = overrides.ignoreSpellIDs or "",
            minDuration = overrides.minDuration == nil and 5 or overrides.minDuration,
            playerCooldown = overrides.playerCooldown or 300,
            responseDelay = overrides.responseDelay == nil and 1.2 or overrides.responseDelay,
            template = overrides.template or "Thanks for {spells}, {player} ({class})!"
        }
    })
end

local function addPlayer(env, guid, name, class)
    env:setPlayerInfo(guid, {
        name = name,
        class = class or "PRIEST",
        race = "Human"
    })
end

local function applyAuras(env, auras)
    env:setAuras(auras)
    env:fireAuraUpdate()
end

local function flush(env)
    env:advance(10)
end

function TestSocialThanks.test_new_player_buff_sends_a_templated_whisper()
    local env = newSocialEnv()
    local casterGUID = "Player-0-0002"
    addPlayer(env, casterGUID, "KindPriest", "PRIEST")

    applyAuras(env, {
        makeAura(101, 21562, "Power Word: Fortitude", casterGUID)
    })
    flush(env)

    luaunit.assertEquals(#env.chatMessages, 1)
    luaunit.assertEquals(env.chatMessages[1].channel, "WHISPER")
    luaunit.assertEquals(env.chatMessages[1].target, "KindPriest")
    luaunit.assertEquals(
        env.chatMessages[1].message,
        "Thanks for Power Word: Fortitude, KindPriest (PRIEST)!"
    )
    luaunit.assertEquals(#env.emoteActions, 0)
end

function TestSocialThanks.test_multiple_buffs_from_one_caster_are_aggregated()
    local env = newSocialEnv()
    local casterGUID = "Player-0-0003"
    addPlayer(env, casterGUID, "BuffDruid", "DRUID")

    applyAuras(env, {
        makeAura(201, 1126, "Mark of the Wild", casterGUID),
        makeAura(202, 467, "Thorns", casterGUID)
    })
    flush(env)

    luaunit.assertEquals(#env.chatMessages, 1)
    luaunit.assertStrContains(env.chatMessages[1].message, "Mark of the Wild")
    luaunit.assertStrContains(env.chatMessages[1].message, "Thorns")
end

function TestSocialThanks.test_emote_can_be_used_without_a_whisper()
    local env = newSocialEnv({
        sendWhisper = false,
        sendEmote = true,
        emote = "WAVE"
    })
    local casterGUID = "Player-0-0004"
    addPlayer(env, casterGUID, "HelpfulMage", "MAGE")

    applyAuras(env, {
        makeAura(301, 1459, "Arcane Intellect", casterGUID)
    })
    flush(env)

    luaunit.assertEquals(#env.chatMessages, 0)
    luaunit.assertEquals(#env.emoteActions, 1)
    luaunit.assertEquals(env.emoteActions[1].emote, "WAVE")
    luaunit.assertEquals(env.emoteActions[1].target, "HelpfulMage")
end

function TestSocialThanks.test_initial_auras_are_seeded_without_thanking_their_casters()
    local casterGUID = "Player-0-0005"
    local aura = makeAura(401, 21562, "Power Word: Fortitude", casterGUID)
    local env = newSocialEnv({
        auras = { aura },
        playerInfoByGUID = {
            [casterGUID] = { name = "AlreadyBuffed", class = "PRIEST" }
        }
    })

    env:fireAuraUpdate()
    flush(env)

    luaunit.assertEquals(#env.chatMessages, 0)
end

function TestSocialThanks.test_unknown_or_non_player_casters_are_ignored()
    local env = newSocialEnv()
    local knownGUID = "Player-0-0006"
    addPlayer(env, knownGUID, "KnownPlayer", "PRIEST")

    applyAuras(env, {
        makeAura(501, 21562, "Player Buff", nil),
        makeAura(502, 1459, "NPC or Totem Aura", "Creature-0-0006")
    })
    flush(env)

    luaunit.assertEquals(#env.chatMessages, 0)
end

function TestSocialThanks.test_minimum_duration_and_ignored_spell_ids_are_respected()
    local env = newSocialEnv({
        minDuration = 30,
        ignoreSpellIDs = "1126, 467"
    })
    local casterGUID = "Player-0-0007"
    addPlayer(env, casterGUID, "FilteredDruid", "DRUID")

    applyAuras(env, {
        makeAura(601, 1126, "Ignored Spell", casterGUID, 1800),
        makeAura(602, 467, "Another Ignored Spell", casterGUID, 1800),
        makeAura(603, 1459, "Short Buff", casterGUID, 10)
    })
    flush(env)

    luaunit.assertEquals(#env.chatMessages, 0)
end

function TestSocialThanks.test_ignored_player_names_are_respected()
    local env = newSocialEnv({ ignorePlayers = "DoNotThank, AnotherPlayer" })
    local casterGUID = "Player-0-0008"
    addPlayer(env, casterGUID, "DoNotThank", "PRIEST")

    applyAuras(env, {
        makeAura(701, 21562, "Power Word: Fortitude", casterGUID)
    })
    flush(env)

    luaunit.assertEquals(#env.chatMessages, 0)
end

function TestSocialThanks.test_group_members_can_be_excluded()
    local casterGUID = "Player-0-0009"
    local env = newSocialEnv({ ignoreGroupMembers = true })
    addPlayer(env, casterGUID, "GroupPriest", "PRIEST")
    env:setGroupMembers({
        { class = "PRIEST", guid = casterGUID }
    })

    applyAuras(env, {
        makeAura(801, 21562, "Power Word: Fortitude", casterGUID)
    })
    flush(env)

    luaunit.assertEquals(#env.chatMessages, 0)
end

function TestSocialThanks.test_each_player_has_an_independent_cooldown()
    local env = newSocialEnv({ playerCooldown = 300 })
    local casterGUID = "Player-0-0010"
    addPlayer(env, casterGUID, "RepeatPriest", "PRIEST")

    applyAuras(env, {
        makeAura(901, 21562, "Power Word: Fortitude", casterGUID)
    })
    flush(env)
    luaunit.assertEquals(#env.chatMessages, 1)

    applyAuras(env, {
        makeAura(901, 21562, "Power Word: Fortitude", casterGUID),
        makeAura(902, 1459, "Arcane Intellect", casterGUID)
    })
    flush(env)

    luaunit.assertEquals(#env.chatMessages, 1)
end

function TestSocialThanks.test_combat_or_aura_restrictions_do_not_backfill_old_buffs()
    local env = newSocialEnv()
    local casterGUID = "Player-0-0011"
    addPlayer(env, casterGUID, "CombatPriest", "PRIEST")
    env:setPlayerState(true, false)
    env:setAuraDataRestricted(true)

    applyAuras(env, {
        makeAura(1001, 21562, "Power Word: Fortitude", casterGUID)
    })
    flush(env)
    luaunit.assertEquals(#env.chatMessages, 0)

    env:setPlayerState(false, false)
    env:setAuraDataRestricted(false)
    env:fire("PLAYER_REGEN_ENABLED")
    flush(env)

    luaunit.assertEquals(#env.chatMessages, 0)
end

function TestSocialThanks.test_chat_lockdown_drops_pending_auto_responses()
    local env = newSocialEnv()
    local casterGUID = "Player-0-0012"
    addPlayer(env, casterGUID, "ChatLockedMage", "MAGE")

    applyAuras(env, {
        makeAura(1101, 1459, "Arcane Intellect", casterGUID)
    })
    env:setChatRestricted(true)
    flush(env)

    luaunit.assertEquals(#env.chatMessages, 0)
    luaunit.assertEquals(#env.emoteActions, 0)
end

function TestSocialThanks.test_disabled_module_does_not_send_responses()
    local env = newSocialEnv({ enabled = false })
    local casterGUID = "Player-0-0013"
    addPlayer(env, casterGUID, "IgnoredByDisabledModule", "PRIEST")

    applyAuras(env, {
        makeAura(1201, 21562, "Power Word: Fortitude", casterGUID)
    })
    flush(env)

    luaunit.assertEquals(#env.chatMessages, 0)
end

function TestSocialThanks.test_preview_and_settings_slash_command_are_registered()
    local env = newSocialEnv()

    luaunit.assertTrue(env.registeredSlashCommands["/FTHANKS"] ~= nil)
    luaunit.assertTrue(env:runSlashCommand("/fthanks"))
end

function TestSocialThanks.test_self_applied_auras_are_not_thanked()
    local env = newSocialEnv()
    local playerGUID = "Player-0-0001"
    addPlayer(env, playerGUID, "MyCharacter", "MAGE")

    applyAuras(env, {
        makeAura(1301, 1459, "Arcane Intellect", playerGUID, 1800, true)
    })
    flush(env)

    luaunit.assertEquals(#env.chatMessages, 0)
end

function TestSocialThanks.test_combined_whisper_and_targeted_emote()
    local env = newSocialEnv({ sendEmote = true, emote = "THANK" })
    local casterGUID = "Player-0-0014"
    addPlayer(env, casterGUID, "HelpfulPriest", "PRIEST")

    applyAuras(env, {
        makeAura(1401, 21562, "Power Word: Fortitude", casterGUID)
    })
    flush(env)

    luaunit.assertEquals(#env.chatMessages, 1)
    luaunit.assertEquals(env.chatMessages[1].target, "HelpfulPriest")
    luaunit.assertEquals(#env.emoteActions, 1)
    luaunit.assertEquals(env.emoteActions[1].emote, "THANK")
    luaunit.assertEquals(env.emoteActions[1].target, "HelpfulPriest")
end

function TestSocialThanks.test_cross_realm_player_is_whispered_using_full_name()
    local env = newSocialEnv()
    local casterGUID = "Player-0-0015"
    env:setPlayerInfo(casterGUID, {
        name = "OtherPlayer",
        realmName = "OtherRealm",
        class = "DRUID"
    })

    applyAuras(env, {
        makeAura(1501, 1126, "Mark of the Wild", casterGUID)
    })
    flush(env)

    luaunit.assertEquals(#env.chatMessages, 1)
    luaunit.assertEquals(env.chatMessages[1].target, "OtherPlayer-OtherRealm")
end

function TestSocialThanks.test_pending_thanks_are_cancelled_on_world_transition()
    local env = newSocialEnv()
    local casterGUID = "Player-0-0016"
    addPlayer(env, casterGUID, "DungeonPriest", "PRIEST")

    applyAuras(env, {
        makeAura(1601, 21562, "Power Word: Fortitude", casterGUID)
    })

    -- The normal response delay has not elapsed yet.
    luaunit.assertEquals(#env.chatMessages, 0)
    env:fire("PLAYER_ENTERING_WORLD")
    flush(env)

    luaunit.assertEquals(#env.chatMessages, 0)
    luaunit.assertEquals(#env.emoteActions, 0)
end

function TestSocialThanks.test_aura_update_during_world_transition_is_seeded_not_thanked()
    local env = newSocialEnv()
    local casterGUID = "Player-0-0017"
    addPlayer(env, casterGUID, "DungeonDruid", "DRUID")

    -- Simulate aura access being unavailable while the player is still in the
    -- dungeon. This clears the current aura snapshot.
    env:setPlayerState(true, false)
    env:setAuraDataRestricted(true)
    applyAuras(env, {
        makeAura(1701, 1126, "Mark of the Wild", casterGUID)
    })

    env:setPlayerState(false, false)
    env:setAuraDataRestricted(false)
    env:fire("PLAYER_ENTERING_WORLD")

    -- UNIT_AURA can arrive before the delayed post-load baseline scan.
    applyAuras(env, {
        makeAura(1702, 1126, "Mark of the Wild", casterGUID)
    })

    flush(env)

    luaunit.assertEquals(#env.chatMessages, 0)
    luaunit.assertEquals(#env.emoteActions, 0)
end
