std = "lua51"

-- WoW source files intentionally contain long UI labels and message templates.
max_line_length = false

-- Globals written by the addon.
globals = {
    "ForeverAnnouncersDB",
    "SLASH_FOREVERANNOUNCERS1",
    "SLASH_FOREVERBUFF1",
    "SLASH_FOREVERDEBUFF1",
    "SLASH_FOREVERLOC1",
    "SlashCmdList",
    "TestCoreSpellAlerts",
    "TestBuffProcessing",
    "TestDebuffProcessing",
    "TestLossOfControlProcessing",
    "TestModuleIntegration",
}

-- WoW client API globals referenced by the addon.
read_globals = {
    "AuraUtil",
    "C_ChatInfo",
    "C_Secrets",
    "C_LossOfControl",
    "C_Timer",
    "CreateFrame",
    "GameTooltip",
    "GetCursorPosition",
    "GetNumGroupMembers",
    "GetTime",
    "InCombatLockdown",
    "IsInGroup",
    "IsInInstance",
    "IsInRaid",
    "IsMouseButtonDown",
    "LE_PARTY_CATEGORY_HOME",
    "LE_PARTY_CATEGORY_INSTANCE",
    "Minimap",
    "Settings",
    "UIParent",
    "UnitClass",
    "UnitExists",
    "UnitIsConnected",
    "UnitIsDeadOrGhost",
    "UnitIsUnit",
    "issecretvalue",
}
