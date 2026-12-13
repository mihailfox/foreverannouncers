local luaunit = require("luaunit")
local WoWMocks = require("support.wow_mocks")

TestMinimapSync = {}

local function newAddon(savedVariables, auras, playerInfoByGUID)
    return WoWMocks.new({
        coreInit = true,
        debuffs = true,
        buffs = true,
        loc = true,
        socialThanks = true,
        savedVariables = savedVariables,
        auras = auras or {},
        playerInfoByGUID = playerInfoByGUID or {}
    })
end

function TestMinimapSync.test_saved_toggle_states_are_available_before_menu_is_opened()
    local savedVariables = {
        debuffs = { enabled = false },
        buffs = { enabled = true },
        loc = { enabled = false },
        socialThanks = { enabled = true },
        minimap = { hide = true, angle = 145 }
    }
    local env = newAddon(savedVariables)
    local NS = env.NS
    local menu = NS.minimapMenu

    luaunit.assertNotNil(menu)
    luaunit.assertFalse(menu:IsShown())
    luaunit.assertFalse(NS.minimapButton:IsShown())
    luaunit.assertFalse(NS.minimapEnableCB:GetChecked())

    luaunit.assertFalse(menu.cbDebuff:GetChecked())
    luaunit.assertTrue(menu.cbBuff:GetChecked())
    luaunit.assertFalse(menu.cbLOC:GetChecked())
    luaunit.assertTrue(menu.cbSocial:GetChecked())

    luaunit.assertFalse(NS.debuffEnableCB:GetChecked())
    luaunit.assertTrue(NS.buffEnableCB:GetChecked())
    luaunit.assertFalse(NS.locEnableCB:GetChecked())
    luaunit.assertTrue(NS.socialThanksEnableCB:GetChecked())
end

function TestMinimapSync.test_settings_page_toggle_updates_minimap_menu_immediately()
    local savedVariables = {
        debuffs = { enabled = false },
        buffs = { enabled = true },
        loc = { enabled = true },
        socialThanks = { enabled = true },
        minimap = { hide = false, angle = 220 }
    }
    local env = newAddon(savedVariables)
    local checkbox = env.NS.debuffEnableCB
    local menuCheckbox = env.NS.minimapMenu.cbDebuff

    checkbox:SetChecked(true)
    checkbox.scripts.OnClick(checkbox)

    luaunit.assertTrue(savedVariables.debuffs.enabled)
    luaunit.assertTrue(menuCheckbox:GetChecked())
end

function TestMinimapSync.test_minimap_menu_toggle_updates_individual_settings_page()
    local savedVariables = {
        debuffs = { enabled = true },
        buffs = { enabled = true },
        loc = { enabled = true },
        socialThanks = { enabled = true },
        minimap = { hide = false, angle = 220 }
    }
    local env = newAddon(savedVariables)
    local menuCheckbox = env.NS.minimapMenu.cbBuff

    menuCheckbox:SetChecked(false)
    menuCheckbox.scripts.OnClick(menuCheckbox)

    luaunit.assertFalse(savedVariables.buffs.enabled)
    luaunit.assertFalse(env.NS.buffEnableCB:GetChecked())
end

function TestMinimapSync.test_menu_refresh_reloads_database_values_without_user_interaction()
    local savedVariables = {
        debuffs = { enabled = true },
        buffs = { enabled = true },
        loc = { enabled = false },
        socialThanks = { enabled = true },
        minimap = { hide = false, angle = 220 }
    }
    local env = newAddon(savedVariables)

    savedVariables.loc.enabled = true
    env.NS.minimapMenu.scripts.OnShow(env.NS.minimapMenu)

    luaunit.assertTrue(env.NS.minimapMenu.cbLOC:GetChecked())
    luaunit.assertTrue(env.NS.locEnableCB:GetChecked())
end

function TestMinimapSync.test_enabling_social_thanks_from_quick_menu_establishes_aura_baseline()
    local casterGUID = "Player-0-0099"
    local savedVariables = {
        debuffs = { enabled = true },
        buffs = { enabled = false },
        loc = { enabled = true },
        socialThanks = { enabled = false },
        minimap = { hide = false, angle = 220 }
    }
    local aura = {
        auraInstanceID = 9901,
        spellId = 1126,
        name = "Mark of the Wild",
        duration = 1800,
        helpful = true,
        casterGUID = casterGUID
    }
    local env = newAddon(savedVariables, { aura }, {
        [casterGUID] = { name = "HelpfulDruid", class = "DRUID" }
    })

    local menuCheckbox = env.NS.minimapMenu.cbSocial
    menuCheckbox:SetChecked(true)
    menuCheckbox.scripts.OnClick(menuCheckbox)
    env:fireAuraUpdate()
    env:advance(5)

    luaunit.assertTrue(savedVariables.socialThanks.enabled)
    luaunit.assertEquals(#env.chatMessages, 0)
end

function TestMinimapSync.test_show_minimap_button_checkbox_updates_visibility_and_saved_state()
    local savedVariables = {
        debuffs = { enabled = true },
        buffs = { enabled = true },
        loc = { enabled = true },
        socialThanks = { enabled = true },
        minimap = { hide = true, angle = 220 }
    }
    local env = newAddon(savedVariables)
    local checkbox = env.NS.minimapEnableCB

    checkbox:SetChecked(true)
    checkbox.scripts.OnClick(checkbox)
    luaunit.assertFalse(savedVariables.minimap.hide)
    luaunit.assertTrue(env.NS.minimapButton:IsShown())

    checkbox:SetChecked(false)
    checkbox.scripts.OnClick(checkbox)
    luaunit.assertTrue(savedVariables.minimap.hide)
    luaunit.assertFalse(env.NS.minimapButton:IsShown())
end
