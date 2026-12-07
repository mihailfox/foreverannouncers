local _, NS = ...

local DEFAULT_TEMPLATE = "Dispel me! [{spell}] ({type})"

local defaults = {
    enabled = true,
    cooldown = 5,
    minDuration = 0.0,
    channel = "AUTO",
    template = DEFAULT_TEMPLATE,
    types = {
        Magic = true,
        Curse = true,
        Poison = true,
        Disease = true
    }
}

local activeDebuffs = {}
local lastAnnounced = {}

local function FormatDebuffMessage(template, spellName, dType, duration)
    local durText = (duration and duration > 0) and string.format("%.1fs", duration) or "0.0s"
    local msg = (template and template ~= "") and template or DEFAULT_TEMPLATE
    msg = msg:gsub("{spell}", tostring(spellName))
    msg = msg:gsub("{type}", tostring(dType))
    msg = msg:gsub("{duration}", durText)
    return msg
end

local function CreateOptionsPanel(db)
    local panel = CreateFrame("Frame")
    panel.name = "Debuffs"

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Debuffs")

    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetText("Select which debuff types announce to your chosen channel.")

    local enableCB = CreateFrame("CheckButton", nil, panel, "InterfaceOptionsCheckButtonTemplate")
    enableCB:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -14)
    enableCB.Text:SetText("Enable Debuff Announcements")
    enableCB:SetChecked(db.enabled)
    enableCB:SetScript("OnClick", function(self)
        db.enabled = self:GetChecked()
    end)
    NS.debuffEnableCB = enableCB

    local testBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    testBtn:SetSize(110, 24)
    testBtn:SetPoint("LEFT", enableCB.Text, "RIGHT", 24, 0)
    testBtn:SetText("Test Alert")
    testBtn:SetScript("OnClick", function()
        local msg = FormatDebuffMessage(db.template, "Polymorph", "Magic", 8.0)
        NS.SendAlert(msg, db.channel, true)
    end)

    local order = {"Magic", "Curse", "Poison", "Disease"}
    local anchor = enableCB
    for _, dType in ipairs(order) do
        local cb = CreateFrame("CheckButton", nil, panel, "InterfaceOptionsCheckButtonTemplate")
        cb:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", anchor == enableCB and 16 or 0, -8)
        cb.Text:SetText("Announce " .. dType)
        cb:SetChecked(db.types[dType])
        cb:SetScript("OnClick", function(self)
            db.types[dType] = self:GetChecked()
        end)
        anchor = cb
    end

    local chanLabel = NS.CreateChannelSelector(panel, db.channel, function(val)
        db.channel = val
    end)
    chanLabel:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -16)

    local slider = NS.CreateSlider(panel, "Minimum Duration", 0.0, 15.0, 0.5, db.minDuration, function(val)
        db.minDuration = val
    end)
    slider:SetPoint("TOPLEFT", chanLabel, "BOTTOMLEFT", 4, -26)

    local tplLabel, tplBox = NS.CreateTemplateBox(panel, "Message Template:",
        "Placeholders: {spell} = Debuff name, {type} = Dispel type, {duration} = Remaining time", db.template,
        DEFAULT_TEMPLATE, function(val)
            db.template = val
        end)
    tplLabel:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", -4, -22)
    tplBox:SetPoint("TOPLEFT", tplLabel, "BOTTOMLEFT", 4, -6)

    local subCategory = Settings.RegisterCanvasLayoutSubcategory(NS.mainCategory, panel, panel.name)
    NS.debuffCategoryID = subCategory:GetID()
end

function NS.InitDebuffs()
    local db = NS.db.debuffs
    if db.enabled == nil then
        db.enabled = defaults.enabled
    end
    db.cooldown = db.cooldown or defaults.cooldown
    if db.minDuration == nil then
        db.minDuration = defaults.minDuration
    end
    db.channel = db.channel or defaults.channel
    if db.template == nil then
        db.template = defaults.template
    end
    db.types = db.types or {}
    for k, v in pairs(defaults.types) do
        if db.types[k] == nil then
            db.types[k] = v
        end
    end

    CreateOptionsPanel(db)

    local frame = CreateFrame("Frame")
    frame:RegisterUnitEvent("UNIT_AURA", "player")
    frame:SetScript("OnEvent", function(self, event, unit)
        if unit ~= "player" or not db.enabled then
            return
        end
        if not NS.CanSendToChannel(db.channel) then
            return
        end

        local current = {}
        AuraUtil.ForEachAura("player", "HARMFUL", nil, function(aura)
            if not aura or issecretvalue(aura.dispelName) then
                return
            end
            local dType = aura.dispelName
            if dType and db.types[dType] then
                local duration = (not issecretvalue(aura.duration) and aura.duration) or 0
                if duration > 0 and duration < db.minDuration then
                    return
                end

                local spellID = (not issecretvalue(aura.spellId)) and aura.spellId or nil
                local rawName = (not issecretvalue(aura.name)) and aura.name or nil
                local key = aura.auraInstanceID or (dType .. tostring(rawName))
                current[key] = true
                if not activeDebuffs[key] then
                    if NS.WasSpellRecentlyAnnounced(spellID, rawName, 3.0) then
                        return
                    end
                    local now = GetTime()
                    if not lastAnnounced[dType] or (now - lastAnnounced[dType]) >= db.cooldown then
                        lastAnnounced[dType] = now
                        NS.MarkSpellAnnounced(spellID, rawName)
                        local spellName = rawName or dType
                        NS.SendAlert(FormatDebuffMessage(db.template, spellName, dType, duration), db.channel, false)
                    end
                end
            end
        end, true)
        activeDebuffs = current
    end)

    SLASH_FOREVERDEBUFF1 = "/fda"
    SlashCmdList["FOREVERDEBUFF"] = function()
        if NS.debuffCategoryID then
            Settings.OpenToCategory(NS.debuffCategoryID)
        end
    end
end
