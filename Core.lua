local ADDON_NAME, NS = ...
NS.ADDON_NAME = ADDON_NAME

local ADDON_ICON = "Interface\\Icons\\Ability_Warrior_BattleShout"

-- UnitAura enumeration is unavailable to addon code while the client marks
-- aura data as secret (for example during combat on WoW Forever 1.60.1).
-- Feature-detect this API so older clients retain their existing behavior.
function NS.AreAurasRestricted()
    return C_Secrets
        and C_Secrets.ShouldAurasBeSecret
        and C_Secrets.ShouldAurasBeSecret()
        or false
end

-- Shared de-duplication registry between Debuff Announcer and Loss of Control Announcer.
-- Keep entries long enough for queued debuffs to detect an announcement made
-- by the other module while they were waiting for their category cooldown.
local recentSpellAlerts = {}
local SPELL_ALERT_RETENTION = 300

local function GetSpellAlertKeys(spellID, spellName)
    local idKey
    local nameKey

    if spellID and not issecretvalue(spellID) then
        idKey = "id:" .. tostring(spellID)
    end
    if spellName and not issecretvalue(spellName) and spellName ~= "" then
        nameKey = "name:" .. tostring(spellName)
    end

    return idKey, nameKey
end

local function CleanupRecentSpellAlerts(now)
    for key, timestamp in pairs(recentSpellAlerts) do
        if (now - timestamp) > SPELL_ALERT_RETENTION then
            recentSpellAlerts[key] = nil
        end
    end
end

function NS.MarkSpellAnnounced(spellID, spellName)
    local now = GetTime()
    CleanupRecentSpellAlerts(now)

    local idKey, nameKey = GetSpellAlertKeys(spellID, spellName)
    if idKey then
        recentSpellAlerts[idKey] = now
    end
    if nameKey then
        recentSpellAlerts[nameKey] = now
    end
end

function NS.WasSpellRecentlyAnnounced(spellID, spellName, window)
    local now = GetTime()
    window = window or 3.0
    CleanupRecentSpellAlerts(now)

    local idKey, nameKey = GetSpellAlertKeys(spellID, spellName)
    local idTime = idKey and recentSpellAlerts[idKey]
    local nameTime = nameKey and recentSpellAlerts[nameKey]

    return (idTime and (now - idTime) < window)
        or (nameTime and (now - nameTime) < window)
        or false
end

-- Detect an announcement made after an event entered the pending queue.
function NS.WasSpellAnnouncedSince(spellID, spellName, sinceTime)
    if not sinceTime then
        return false
    end

    local now = GetTime()
    CleanupRecentSpellAlerts(now)

    local idKey, nameKey = GetSpellAlertKeys(spellID, spellName)
    local idTime = idKey and recentSpellAlerts[idKey]
    local nameTime = nameKey and recentSpellAlerts[nameKey]

    return (idTime and idTime >= sinceTime)
        or (nameTime and nameTime >= sinceTime)
        or false
end

-- Atomically check and record a spell immediately before an announcement.
function NS.TryClaimSpellAlert(spellID, spellName, window)
    if NS.WasSpellRecentlyAnnounced(spellID, spellName, window) then
        return false
    end

    NS.MarkSpellAnnounced(spellID, spellName)
    return true
end

NS.CHANNEL_ORDER = { "AUTO", "PARTY", "RAID", "INSTANCE", "SAY", "YELL", "SELF" }
NS.CHANNEL_LABELS = {
    AUTO     = "Auto (Raid / Party)",
    PARTY    = "Party Only",
    RAID     = "Raid Only",
    INSTANCE = "Instance Chat",
    SAY      = "Say (Instances Only)",
    YELL     = "Yell (Instances Only)",
    SELF     = "Self (Local Chat)",
}

function NS.CanSendToChannel(channel)
    channel = channel or "AUTO"
    if channel == "SELF" then
        return true
    elseif channel == "AUTO" then
        return IsInRaid() or IsInGroup(LE_PARTY_CATEGORY_INSTANCE) or IsInGroup(LE_PARTY_CATEGORY_HOME)
    elseif channel == "PARTY" then
        return IsInGroup(LE_PARTY_CATEGORY_HOME)
    elseif channel == "RAID" then
        return IsInRaid()
    elseif channel == "INSTANCE" then
        return IsInGroup(LE_PARTY_CATEGORY_INSTANCE)
    elseif channel == "SAY" or channel == "YELL" then
        return IsInInstance()
    end
    return false
end

function NS.SendAlert(msg, channel, isTest)
    if not msg or msg == "" then return end
    channel = channel or "AUTO"

    if channel == "SELF" then
        print("|cff33ff99[Forever Announcers]|r " .. msg)
        return
    end

    if channel == "AUTO" then
        if IsInRaid() then
            C_ChatInfo.SendChatMessage(msg, "RAID")
            return
        elseif IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
            C_ChatInfo.SendChatMessage(msg, "INSTANCE_CHAT")
            return
        elseif IsInGroup(LE_PARTY_CATEGORY_HOME) then
            C_ChatInfo.SendChatMessage(msg, "PARTY")
            return
        end
    elseif channel == "PARTY" and IsInGroup(LE_PARTY_CATEGORY_HOME) then
        C_ChatInfo.SendChatMessage(msg, "PARTY")
        return
    elseif channel == "RAID" and IsInRaid() then
        C_ChatInfo.SendChatMessage(msg, "RAID")
        return
    elseif channel == "INSTANCE" and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
        C_ChatInfo.SendChatMessage(msg, "INSTANCE_CHAT")
        return
    elseif (channel == "SAY" or channel == "YELL") and IsInInstance() then
        C_ChatInfo.SendChatMessage(msg, channel)
        return
    end

    if isTest then
        print("|cff33ff99[Forever Announcers Test - " .. (NS.CHANNEL_LABELS[channel] or channel) .. "]|r " .. msg)
    end
end

function NS.CreateChannelSelector(parent, currentChannel, onChanged)
    local label = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    label:SetText("Output Channel:")

    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(185, 22)
    btn:SetPoint("LEFT", label, "RIGHT", 10, 0)

    local idx = 1
    for i, key in ipairs(NS.CHANNEL_ORDER) do
        if key == currentChannel then
            idx = i
            break
        end
    end

    local function Refresh()
        local key = NS.CHANNEL_ORDER[idx]
        btn:SetText(NS.CHANNEL_LABELS[key] or key)
    end

    btn:SetScript("OnClick", function()
        idx = (idx % #NS.CHANNEL_ORDER) + 1
        local newKey = NS.CHANNEL_ORDER[idx]
        Refresh()
        onChanged(newKey)
    end)

    Refresh()
    return label, btn
end

function NS.CreateSlider(parent, labelText, minVal, maxVal, step, initialVal, onChanged)
    local slider = CreateFrame("Slider", nil, parent, "OptionsSliderTemplate")
    slider:SetWidth(220)
    slider:SetMinMaxValues(minVal, maxVal)
    slider:SetValueStep(step)
    slider:SetObeyStepOnDrag(true)
    slider:SetValue(initialVal)

    slider.Low:SetText(string.format("%.1fs", minVal))
    slider.High:SetText(string.format("%.1fs", maxVal))
    slider.Text:SetText(string.format("%s: %.1fs", labelText, initialVal))

    slider:SetScript("OnValueChanged", function(self, value)
        local rounded = math.floor(value / step + 0.5) * step
        self.Text:SetText(string.format("%s: %.1fs", labelText, rounded))
        onChanged(rounded)
    end)

    return slider
end

function NS.CreateTemplateBox(parent, labelText, hintText, initialText, defaultText, onChanged, inputWidth)
    local label = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    label:SetText(labelText)

    local editBox = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    editBox:SetSize(inputWidth or 340, 22)
    editBox:SetAutoFocus(false)
    editBox:SetText(initialText or defaultText)
    editBox:SetCursorPosition(0)

    local resetBtn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    resetBtn:SetSize(65, 22)
    resetBtn:SetPoint("LEFT", editBox, "RIGHT", 10, 0)
    resetBtn:SetText("Reset")

    local hint = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", editBox, "BOTTOMLEFT", -4, -6)
    hint:SetText(hintText)

    editBox:SetScript("OnTextChanged", function(self)
        onChanged(self:GetText())
    end)
    editBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)
    editBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)

    resetBtn:SetScript("OnClick", function()
        editBox:SetText(defaultText)
        onChanged(defaultText)
    end)

    return label, editBox, hint
end

-- Shared visual building blocks for all Settings canvas pages.
-- Keep these helpers deliberately lightweight and compatible with the WoW UI API.
function NS.CreateOptionsHeader(parent, titleText, subtitleText)
    local accent = parent:CreateTexture(nil, "ARTWORK")
    accent:SetTexture("Interface\\Buttons\\WHITE8X8")
    accent:SetVertexColor(0.20, 0.62, 0.92, 1)
    accent:SetSize(3, 38)
    accent:SetPoint("TOPLEFT", parent, "TOPLEFT", 17, -17)

    local icon = parent:CreateTexture(nil, "ARTWORK")
    icon:SetSize(30, 30)
    icon:SetTexture(ADDON_ICON)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetPoint("LEFT", accent, "RIGHT", 10, 0)

    local title = parent:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("LEFT", icon, "RIGHT", 10, 0)
    title:SetText(titleText)
    title:SetTextColor(1, 0.82, 0.35)

    local subtitle = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", 0, -6)
    subtitle:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -12, -36)
    subtitle:SetJustifyH("LEFT")
    subtitle:SetWordWrap(true)
    subtitle:SetText(subtitleText or "")

    return 72
end

function NS.CreateOptionsCard(parent, titleText, descriptionText, topOffset, height)
    local card = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    card:SetPoint("TOPLEFT", parent, "TOPLEFT", 18, -topOffset)
    card:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -18, -topOffset)
    card:SetHeight(height)
    card:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = false,
        edgeSize = 12,
        insets = { left = 4, right = 4, top = 4, bottom = 4 }
    })
    card:SetBackdropColor(0.025, 0.035, 0.055, 0.92)
    card:SetBackdropBorderColor(0.24, 0.34, 0.46, 0.85)

    local accent = card:CreateTexture(nil, "ARTWORK")
    accent:SetTexture("Interface\\Buttons\\WHITE8X8")
    accent:SetVertexColor(0.20, 0.62, 0.92, 0.9)
    accent:SetSize(2, 22)
    accent:SetPoint("TOPLEFT", card, "TOPLEFT", 13, -11)

    local heading = card:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    heading:SetPoint("LEFT", accent, "RIGHT", 8, 0)
    heading:SetText(titleText)
    heading:SetTextColor(0.55, 0.78, 1)

    if descriptionText and descriptionText ~= "" then
        local description = card:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        description:SetPoint("TOPLEFT", card, "TOPLEFT", 18, -36)
        description:SetPoint("TOPRIGHT", card, "TOPRIGHT", -16, -36)
        description:SetJustifyH("LEFT")
        description:SetText(descriptionText)
    end

    local divider = card:CreateTexture(nil, "ARTWORK")
    divider:SetTexture("Interface\\Buttons\\WHITE8X8")
    divider:SetVertexColor(0.24, 0.34, 0.46, 0.55)
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -51)
    divider:SetPoint("TOPRIGHT", card, "TOPRIGHT", -16, -51)

    return card
end

function NS.CreateOptionsCheckbox(parent, labelText, initialValue, onChanged)
    local checkbox = CreateFrame("CheckButton", nil, parent, "InterfaceOptionsCheckButtonTemplate")
    checkbox:SetSize(26, 26)
    checkbox.Text:SetFontObject("GameFontHighlight")
    checkbox.Text:SetText(labelText)
    checkbox:SetChecked(initialValue and true or false)
    checkbox:SetScript("OnClick", function(self)
        onChanged(self:GetChecked())
    end)
    return checkbox
end

function NS.CreateOptionsButton(parent, labelText, width, onClick)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width or 110, 26)
    button:SetText(labelText)
    button:SetScript("OnClick", onClick)
    return button
end

-- Put the options page content in a scroll child. Settings canvas panels do
-- not automatically scroll their contents, so every category page needs its
-- own viewport and content frame.
function NS.CreateScrollableOptionsPanel(panel, contentHeight)
    local scrollFrame = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", panel, "TOPLEFT", 4, -6)
    scrollFrame:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -30, 6)
    scrollFrame:EnableMouseWheel(true)

    local content = CreateFrame("Frame", nil, scrollFrame)
    content:SetSize(640, contentHeight)
    scrollFrame:SetScrollChild(content)

    local function UpdateContentWidth(self, width)
        local availableWidth = width or self:GetWidth()
        if availableWidth and availableWidth > 200 then
            content:SetWidth(availableWidth - 8)
        end
    end

    scrollFrame:HookScript("OnSizeChanged", UpdateContentWidth)
    UpdateContentWidth(scrollFrame, scrollFrame:GetWidth())

    scrollFrame:SetScript("OnMouseWheel", function(self, delta)
        local current = self:GetVerticalScroll() or 0
        local maxScroll = self:GetVerticalScrollRange()
        if not maxScroll then
            maxScroll = math.max(0, content:GetHeight() - self:GetHeight())
        end
        local step = math.max(60, self:GetHeight() * 0.25)
        self:SetVerticalScroll(math.max(0, math.min(maxScroll, current - (delta * step))))
    end)

    panel.optionsScrollFrame = scrollFrame
    panel.optionsContent = content
    return content
end

-- Custom Right-Click Dropdown Menu
local dropdownMenu
local function ToggleMinimapDropdown(owner)
    if dropdownMenu and dropdownMenu:IsShown() then
        dropdownMenu:Hide()
        return
    end

    if not dropdownMenu then
        dropdownMenu = CreateFrame("Frame", "ForeverAnnouncersDropdown", UIParent, "BackdropTemplate")
        dropdownMenu:SetSize(245, 285)
        dropdownMenu:SetFrameStrata("DIALOG")
        dropdownMenu:SetClampedToScreen(true)
        dropdownMenu:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 14,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })

        local title = dropdownMenu:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        title:SetPoint("TOPLEFT", 12, -10)
        title:SetText("Forever Announcers")

        local function AddToggle(yOffset, labelText, getFunc, setFunc)
            local cb = CreateFrame("CheckButton", nil, dropdownMenu, "UICheckButtonTemplate")
            cb:SetSize(22, 22)
            cb:SetPoint("TOPLEFT", 10, yOffset)
            cb.Text:SetFontObject("GameFontHighlightSmall")
            cb.Text:SetPoint("LEFT", cb, "RIGHT", 4, 0)
            cb.Text:SetText(labelText)
            cb:SetScript("OnClick", function(self)
                setFunc(self:GetChecked())
            end)
            cb.Refresh = function()
                cb:SetChecked(getFunc())
            end
            return cb
        end

        dropdownMenu.cbDebuff = AddToggle(-30, "Debuff Announcer",
            function() return NS.db.debuffs.enabled end,
            function(v)
                NS.db.debuffs.enabled = v
                if NS.debuffEnableCB then NS.debuffEnableCB:SetChecked(v) end
            end
        )

        dropdownMenu.cbBuff = AddToggle(-54, "Missing Buffs Announcer",
            function() return NS.db.buffs.enabled end,
            function(v)
                NS.db.buffs.enabled = v
                if NS.buffEnableCB then NS.buffEnableCB:SetChecked(v) end
            end
        )

        dropdownMenu.cbLOC = AddToggle(-78, "Loss of Control Announcer",
            function() return NS.db.loc.enabled end,
            function(v)
                NS.db.loc.enabled = v
                if NS.locEnableCB then NS.locEnableCB:SetChecked(v) end
            end
        )

        dropdownMenu.cbSocial = AddToggle(-102, "Social Thanks",
            function() return NS.db.socialThanks.enabled end,
            function(v)
                NS.db.socialThanks.enabled = v
                if NS.socialThanksEnableCB then NS.socialThanksEnableCB:SetChecked(v) end
            end
        )

        local function AddMenuBtn(yOffset, text, onClick)
            local b = CreateFrame("Button", nil, dropdownMenu, "UIPanelButtonTemplate")
            b:SetSize(191, 20)
            b:SetPoint("TOPLEFT", 12, yOffset)
            b:SetText(text)
            b:SetScript("OnClick", function()
                dropdownMenu:Hide()
                onClick()
            end)
            return b
        end

        AddMenuBtn(-132, "Check Missing Buffs Now", function()
            if SlashCmdList["FOREVERBUFF"] then
                SlashCmdList["FOREVERBUFF"]("check")
            end
        end)

        AddMenuBtn(-158, "Debuff Options (/fda)", function()
            if NS.debuffCategoryID then Settings.OpenToCategory(NS.debuffCategoryID) end
        end)

        AddMenuBtn(-184, "Missing Buffs Options (/fba)", function()
            if NS.buffCategoryID then Settings.OpenToCategory(NS.buffCategoryID) end
        end)

        AddMenuBtn(-210, "Loss of Control (/floc)", function()
            if NS.locCategoryID then Settings.OpenToCategory(NS.locCategoryID) end
        end)

        AddMenuBtn(-236, "Social Thanks (/fthanks)", function()
            if NS.socialThanksCategoryID then Settings.OpenToCategory(NS.socialThanksCategoryID) end
        end)

        dropdownMenu:SetScript("OnShow", function()
            dropdownMenu.cbDebuff:Refresh()
            dropdownMenu.cbBuff:Refresh()
            dropdownMenu.cbLOC:Refresh()
            dropdownMenu.cbSocial:Refresh()
            dropdownMenu.openTime = GetTime()
        end)

        dropdownMenu:SetScript("OnUpdate", function(self)
            if IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton") then
                if (GetTime() - (self.openTime or 0)) > 0.15 and not self:IsMouseOver() and not owner:IsMouseOver() then
                    self:Hide()
                end
            end
        end)
    end

    dropdownMenu:ClearAllPoints()
    dropdownMenu:SetPoint("TOPRIGHT", owner, "BOTTOMLEFT", 0, 0)
    dropdownMenu:Show()
end

-- Draggable Round Minimap Button
local function CreateMinimapButton(minimapDB)
    local btn = CreateFrame("Button", "ForeverAnnouncersMinimapButton", Minimap)
    btn:SetSize(31, 31)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local overlay = btn:CreateTexture(nil, "OVERLAY")
    overlay:SetSize(53, 53)
    overlay:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    overlay:SetPoint("TOPLEFT")

    local background = btn:CreateTexture(nil, "BACKGROUND")
    background:SetSize(20, 20)
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    background:SetPoint("CENTER", 0, 1)

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetTexture(ADDON_ICON)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetPoint("CENTER", 0, 1)

    local mask = btn:CreateMaskTexture()
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetSize(20, 20)
    mask:SetPoint("CENTER", 0, 1)
    icon:AddMaskTexture(mask)
    background:AddMaskTexture(mask)

    local function UpdatePosition()
        local angle = math.rad(minimapDB.angle or 220)
        local radius = (Minimap:GetWidth() / 2) + 5
        btn:ClearAllPoints()
        btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
    end

    btn:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            cx, cy = cx / scale, cy / scale
            minimapDB.angle = math.deg(math.atan2(cy - my, cx - mx))
            UpdatePosition()
        end)
    end)

    btn:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    btn:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            GameTooltip:Hide()
            ToggleMinimapDropdown(self)
        elseif NS.mainCategoryID then
            if dropdownMenu then dropdownMenu:Hide() end
            Settings.OpenToCategory(NS.mainCategoryID)
        end
    end)

    btn:SetScript("OnEnter", function(self)
        if dropdownMenu and dropdownMenu:IsShown() then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Forever Announcers", 1, 0.82, 0)
        GameTooltip:AddLine("Left-Click: Open Options", 1, 1, 1)
        GameTooltip:AddLine("Right-Click: Quick Menu", 1, 1, 1)
        GameTooltip:AddLine("Drag: Move Icon Around Minimap", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)

    btn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    UpdatePosition()
    if minimapDB.hide then
        btn:Hide()
    else
        btn:Show()
    end

    NS.minimapButton = btn
end

local function CreateParentPanel(minimapDB)
    local panel = CreateFrame("Frame")
    panel.name = "Forever Announcers"

    NS.CreateOptionsHeader(
        panel,
        "Forever Announcers",
        "Choose an announcer to configure. Changes are saved automatically."
    )

    local navigation = NS.CreateOptionsCard(
        panel,
        "ANNOUNCER SETTINGS",
        "Configure what gets announced, when it is announced, and where messages are sent.",
        88,
        184
    )

    local function AddNavigationButton(text, column, y, categoryGetter)
        local button = NS.CreateOptionsButton(navigation, text, 270, function()
            local categoryID = categoryGetter()
            if categoryID then
                Settings.OpenToCategory(categoryID)
            end
        end)
        if column == "right" then
            button:SetPoint("TOPLEFT", navigation, "TOP", 12, y)
        else
            button:SetPoint("TOPLEFT", navigation, "TOPLEFT", 18, y)
        end
        return button
    end

    AddNavigationButton("Debuff Announcer", "left", -66, function() return NS.debuffCategoryID end)
    AddNavigationButton("Missing Buffs", "right", -66, function() return NS.buffCategoryID end)
    AddNavigationButton("Loss of Control", "left", -123, function() return NS.locCategoryID end)
    AddNavigationButton("Social Thanks", "right", -123, function() return NS.socialThanksCategoryID end)

    local utility = NS.CreateOptionsCard(
        panel,
        "MINIMAP",
        "Keep the minimap shortcut visible for quick access to the settings.",
        292,
        110
    )

    local minimapCB = NS.CreateOptionsCheckbox(
        utility,
        "Show Minimap Button",
        not minimapDB.hide,
        function(value)
            minimapDB.hide = not value
            if NS.minimapButton then
                if minimapDB.hide then
                    NS.minimapButton:Hide()
                else
                    NS.minimapButton:Show()
                end
            end
        end
    )
    minimapCB:SetPoint("TOPLEFT", utility, "TOPLEFT", 18, -66)

    panel:SetHeight(430)

    local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
    Settings.RegisterAddOnCategory(category)
    NS.mainCategory = category
    NS.mainCategoryID = category:GetID()
end

local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("ADDON_LOADED")
initFrame:SetScript("OnEvent", function(_self, _event, arg1)
    if arg1 ~= ADDON_NAME then return end

    ForeverAnnouncersDB = ForeverAnnouncersDB or {}
    ForeverAnnouncersDB.debuffs = ForeverAnnouncersDB.debuffs or {}
    ForeverAnnouncersDB.buffs = ForeverAnnouncersDB.buffs or {}
    ForeverAnnouncersDB.loc = ForeverAnnouncersDB.loc or {}
    ForeverAnnouncersDB.socialThanks = ForeverAnnouncersDB.socialThanks or {}
    ForeverAnnouncersDB.minimap = ForeverAnnouncersDB.minimap or { hide = false, angle = 220 }
    NS.db = ForeverAnnouncersDB

    CreateParentPanel(NS.db.minimap)
    CreateMinimapButton(NS.db.minimap)

    if NS.InitDebuffs then NS.InitDebuffs() end
    if NS.InitBuffs then NS.InitBuffs() end
    if NS.InitLOC then NS.InitLOC() end
    if NS.InitSocialThanks then NS.InitSocialThanks() end

    SLASH_FOREVERANNOUNCERS1 = "/fa"
    SlashCmdList["FOREVERANNOUNCERS"] = function()
        if NS.mainCategoryID then
            Settings.OpenToCategory(NS.mainCategoryID)
        end
    end
end)
