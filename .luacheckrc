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
    "SLASH_FATHANKS1",
    "SLASH_FA51",
    "SlashCmdList",
    "TestCoreSpellAlerts",
    "TestBuffProcessing",
    "TestDebuffProcessing",
    "TestLossOfControlProcessing",
    "TestPhase5Diagnostics",
    "TestModuleIntegration",
    "TestSocialThanks",
}

-- WoW client API globals referenced by the addon.
read_globals = {
    "AuraUtil",
    "C_ChatInfo",
    "C_Secrets",
    "C_RestrictedActions",
    "C_LossOfControl",
    "C_UnitAuras",
    "C_Timer",
    "CreateFrame",
    "GameFontHighlightSmall",
    "GameFontNormalLarge",
    "GameTooltip",
    "GetCursorPosition",
    "GetNumGroupMembers",
    "GetTime",
    "GetTimePreciseSec",
    "GetBuildInfo",
    "GetPlayerInfoByGUID",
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
    "UnitAffectingCombat",
    "UnitClass",
    "UnitExists",
    "UnitGUID",
    "UnitIsConnected",
    "UnitIsDeadOrGhost",
    "UnitIsPlayer",
    "UnitIsUnit",
    "UnitNameFromGUID",
    "issecretvalue",
}
