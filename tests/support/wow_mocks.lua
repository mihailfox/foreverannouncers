local M = {}

local Widget = {}
Widget.__index = Widget

local function newWidget()
    local widget = setmetatable({
        scripts = {},
        registeredEvents = {},
        shown = true,
        checked = false,
        focused = false
    }, Widget)

    return widget
end

function Widget:RegisterEvent(event)
    self.registeredEvents[event] = true
end

function Widget:RegisterUnitEvent(event, unit)
    self.registeredEvents[event] = unit or true
end

function Widget:SetScript(scriptName, callback)
    self.scripts[scriptName] = callback
end

function Widget:HookScript(scriptName, callback)
    local previous = self.scripts[scriptName]
    if previous then
        self.scripts[scriptName] = function(...)
            previous(...)
            callback(...)
        end
    else
        self.scripts[scriptName] = callback
    end
end

function Widget.CreateFontString(_self)
    return newWidget()
end

function Widget.CreateTexture(_self)
    return newWidget()
end

function Widget.CreateMaskTexture(_self)
    return newWidget()
end

function Widget.AddMaskTexture(_self)
end

function Widget:SetText(value)
    self.text = value
end

function Widget:SetTexture(value)
    self.texture = value
end

function Widget:SetTexCoord(...)
    self.texCoord = { ... }
end

function Widget:SetVertexColor(...)
    self.vertexColor = { ... }
end

function Widget:SetTextColor(...)
    self.textColor = { ... }
end

function Widget:SetWordWrap(value)
    self.wordWrap = value
end

function Widget:GetText()
    return self.text
end

function Widget:SetChecked(value)
    self.checked = not not value
end

function Widget:GetChecked()
    return self.checked
end

function Widget:SetSize(width, height)
    self.width = width
    self.height = height
end

function Widget:SetWidth(width)
    self.width = width
end

function Widget:SetHeight(height)
    self.height = height
end

function Widget:SetPoint(...)
    self.points = self.points or {}
    table.insert(self.points, { ... })
end

function Widget:SetAutoFocus(value)
    self.autoFocus = value
end

function Widget:SetCursorPosition(position)
    self.cursorPosition = position
end

function Widget:SetMultiLine(value)
    self.multiLine = value
end

function Widget:SetMaxLetters(value)
    self.maxLetters = value
end

function Widget:SetTextInsets(left, right, top, bottom)
    self.textInsets = { left, right, top, bottom }
end

function Widget:SetFocus()
    self.focused = true
end

function Widget:ClearFocus()
    self.focused = false
end

function Widget:HighlightText(start, stop)
    self.highlighted = true
    self.highlightStart = start
    self.highlightStop = stop
end

function Widget:SetJustifyH(value)
    self.justifyH = value
end

function Widget:SetSpacing(value)
    self.spacing = value
end

function Widget:SetScrollChild(child)
    self.scrollChild = child
end

function Widget:SetVerticalScroll(value)
    self.verticalScroll = value
end

function Widget:GetVerticalScroll()
    return self.verticalScroll or 0
end

function Widget:GetVerticalScrollRange()
    return math.max(0, (self.scrollChild and self.scrollChild.height or 0) - (self.height or 0))
end

function Widget:GetHeight()
    return self.height or 0
end

function Widget:EnableMouseWheel(value)
    self.mouseWheelEnabled = value
end

function Widget:SetMovable(value)
    self.movable = value
end

function Widget:EnableMouse(value)
    self.mouseEnabled = value
end

function Widget:SetBackdrop(backdrop)
    self.backdrop = backdrop
end

function Widget:SetBackdropColor(...)
    self.backdropColor = { ... }
end

function Widget:SetBackdropBorderColor(...)
    self.backdropBorderColor = { ... }
end

function Widget:SetClampedToScreen(value)
    self.clampedToScreen = value
end

function Widget:SetFrameStrata(value)
    self.frameStrata = value
end

function Widget:RegisterForDrag(...)
    self.dragButtons = { ... }
end

function Widget:StartMoving()
    self.moving = true
end

function Widget:StopMovingOrSizing()
    self.moving = false
end

function Widget.SetMinMaxValues(_self)
end

function Widget.SetValueStep(_self)
end

function Widget.SetObeyStepOnDrag(_self)
end

function Widget:SetValue(value)
    self.value = value
end

function Widget:GetValue()
    return self.value
end

function Widget:SetFontObject(value)
    self.fontObject = value
end

function Widget.SetHighlightTexture(_self)
end

function Widget.SetFrameLevel(_self)
end

function Widget.ClearAllPoints(_self)
end

function Widget:Hide()
    self.shown = false
end

function Widget:Show()
    self.shown = true
end

function Widget:IsShown()
    return self.shown
end

function Widget.IsMouseOver(_self)
    return false
end

function Widget.GetWidth(_self)
    return 140
end

function Widget.GetCenter(_self)
    return 0, 0
end

function Widget.GetEffectiveScale(_self)
    return 1
end

function Widget.RegisterForClicks(_self)
end

function Widget.RegisterForDrag(_self)
end

local function setGlobal(name, value)
    rawset(_G, name, value)
end

local function loadAddonFile(path, addonName, namespace)
    local chunk, loadError = loadfile(path)
    assert(chunk, loadError)
    chunk(addonName, namespace)
end

function M.new(options)
    options = options or {}

    local env = {
        clock = { now = 0 },
        frames = {},
        timers = {},
        nextTimerId = 0,
        nextCategoryId = 0,
        auras = options.auras or {},
        auraDataRestricted = false,
        chatRestricted = false,
        playerGUID = options.playerGUID or "Player-0-0001",
        playerInfoByGUID = options.playerInfoByGUID or {},
        emoteActions = {},
        auraScanCalls = 0,
        restrictionStates = options.restrictionStates or {
            [0] = 0, [1] = 0, [2] = 0, [3] = 0, [4] = 0, [5] = 0
        },
        playerClass = options.playerClass or "MAGE",
        playerInCombat = false,
        playerFrameLockdown = false,
        playerIsDead = false,
        locData = {},
        locDataLookupCalls = 0,
        locDataLookupIndexes = {},
        chatMessages = {},
        registeredSlashCommands = {},
        group = {
            home = true,
            instance = false,
            raid = false,
            inInstance = false,
            members = options.groupMembers or {},
            raidMembers = options.raidMembers or {}
        }
    }

    local function createFrame(frameType, name, parent, template)
        local frame = newWidget()
        frame.frameType = frameType
        frame.frameName = name
        frame.parent = parent
        frame.template = template
        frame.Text = newWidget()
        frame.Low = newWidget()
        frame.High = newWidget()
        table.insert(env.frames, frame)
        return frame
    end

    setGlobal("CreateFrame", createFrame)
    setGlobal("UIParent", newWidget())
    setGlobal("Minimap", newWidget())
    setGlobal("GameTooltip", newWidget())
    local slashCommandList = setmetatable({}, {
        __newindex = function(list, name, handler)
            rawset(list, name, handler)
            local index = 1
            while true do
                local alias = rawget(_G, "SLASH_" .. name .. index)
                if type(alias) ~= "string" then
                    break
                end
                env.registeredSlashCommands[string.upper(alias)] = handler
                index = index + 1
            end
        end
    })
    setGlobal("SlashCmdList", slashCommandList)
    setGlobal("LE_PARTY_CATEGORY_HOME", 1)
    setGlobal("LE_PARTY_CATEGORY_INSTANCE", 2)
    setGlobal("issecretvalue", function(value)
        return type(value) == "table" and value.__secretValue == true
    end)

    setGlobal("GetTime", function()
        return env.clock.now
    end)

    setGlobal("GetTimePreciseSec", function()
        return env.clock.now
    end)

    setGlobal("GetBuildInfo", function()
        return "1.60.1", "71037", "Nov 25 2026", 16001
    end)

    setGlobal("C_Timer", {
        After = function(delay, callback)
            env.nextTimerId = env.nextTimerId + 1
            table.insert(env.timers, {
                id = env.nextTimerId,
                due = env.clock.now + math.max(0, delay or 0),
                callback = callback
            })
        end
    })

    setGlobal("AuraUtil", {
        ForEachAura = function(unit, filter, maxCount, callback)
            if env.auraDataRestricted then
                error("GetAuraSlots(): Auras cannot be accessed when secret while tainted by 'ForeverAnnouncers'")
            end
            env.auraScanCalls = env.auraScanCalls + 1
            if unit ~= "player" then
                return
            end

            local visited = 0
            for _, aura in ipairs(env.auras) do
                local matches = (filter == "HELPFUL" and aura.helpful == true)
                    or (filter == "HARMFUL" and aura.helpful ~= true)
                if matches then
                    visited = visited + 1
                    if callback(aura) == true then
                        break
                    end
                    if maxCount and visited >= maxCount then
                        break
                    end
                end
            end
        end
    })

    setGlobal("C_Secrets", {
        ShouldAurasBeSecret = function()
            return env.auraDataRestricted
        end,
        HasSecretRestrictions = function()
            return true
        end
    })

    setGlobal("C_RestrictedActions", {
        GetAddOnRestrictionState = function(restrictionType)
            return env.restrictionStates[restrictionType] or 0
        end,
        IsAddOnRestrictionActive = function(restrictionType)
            return env.restrictionStates[restrictionType] == 2
        end,
        InCombatLockdown = function()
            return env.playerFrameLockdown
        end
    })

    setGlobal("C_ChatInfo", {
        SendChatMessage = function(message, channel, _languageID, target)
            table.insert(env.chatMessages, {
                message = message,
                channel = channel,
                target = target
            })
        end,
        InChatMessagingLockdown = function()
            return env.chatRestricted
        end,
        PerformEmote = function(emote, target, _suppressMoveError)
            table.insert(env.emoteActions, {
                emote = emote,
                target = target
            })
            return true
        end
    })

    setGlobal("C_UnitAuras", {
        GetAuraCasterGUID = function(unit, auraInstanceID)
            if unit ~= "player" then
                return nil
            end
            for _, aura in ipairs(env.auras) do
                if aura.auraInstanceID == auraInstanceID then
                    return aura.casterGUID
                end
            end
            return nil
        end
    })

    setGlobal("GetPlayerInfoByGUID", function(guid)
        local info = env.playerInfoByGUID[guid]
        if not info then
            return nil
        end
        return info.localizedClass or info.class or "Priest",
            info.class or "PRIEST",
            info.localizedRace or info.race or "Human",
            info.race or "Human",
            info.sex or 2,
            info.name,
            info.realmName or ""
    end)

    setGlobal("UnitNameFromGUID", function(guid)
        local info = env.playerInfoByGUID[guid]
        if not info then
            return nil
        end
        return info.name, info.realmName or ""
    end)

    setGlobal("C_LossOfControl", {
        GetActiveLossOfControlData = function(index)
            if type(index) ~= "number"
                or index < 0
                or index > 4294967295
                or index % 1 ~= 0 then
                error("bad argument #1 to 'GetActiveLossOfControlData' (outside of expected range 0 to 4294967295)")
            end

            env.locDataLookupCalls = env.locDataLookupCalls + 1
            table.insert(env.locDataLookupIndexes, index)
            return env.locData[index]
        end
    })

    setGlobal("Settings", {
        RegisterCanvasLayoutSubcategory = function()
            env.nextCategoryId = env.nextCategoryId + 1
            return {
                GetID = function()
                    return env.nextCategoryId
                end
            }
        end,
        RegisterCanvasLayoutCategory = function()
            env.nextCategoryId = env.nextCategoryId + 1
            return {
                GetID = function()
                    return env.nextCategoryId
                end
            }
        end,
        RegisterAddOnCategory = function()
        end,
        OpenToCategory = function()
        end
    })

    setGlobal("IsInRaid", function()
        return env.group.raid
    end)

    setGlobal("IsInGroup", function(category)
        if category == 2 then
            return env.group.instance
        end
        return env.group.home or env.group.raid
    end)

    setGlobal("IsInInstance", function()
        return env.group.inInstance
    end)

    local function getUnitInfo(unit)
        if unit == "player" then
            return { class = env.playerClass, connected = true, exists = true, isPlayer = true }
        end

        local prefix, index = string.match(unit or "", "^(%a+)(%d+)$")
        index = tonumber(index)
        if prefix == "party" then
            return env.group.members[index]
        elseif prefix == "raid" then
            return env.group.raidMembers[index]
        end
        return nil
    end

    setGlobal("UnitClass", function(unit)
        local info = getUnitInfo(unit)
        local class = info and info.class
        return class, class
    end)

    setGlobal("UnitGUID", function(unit)
        if unit == "player" then
            return env.playerGUID
        end
        local info = getUnitInfo(unit)
        return info and info.guid or nil
    end)

    setGlobal("UnitIsPlayer", function(unit)
        if unit == "player" then
            return true
        end
        local info = getUnitInfo(unit)
        return info ~= nil and info.isPlayer ~= false
    end)

    setGlobal("GetNumGroupMembers", function()
        if env.group.raid then
            return #env.group.raidMembers
        end
        if (env.group.home or env.group.instance) and #env.group.members > 0 then
            return #env.group.members + 1
        end
        return 0
    end)

    setGlobal("UnitExists", function(unit)
        local info = getUnitInfo(unit)
        return info ~= nil and info.exists ~= false
    end)

    setGlobal("UnitIsConnected", function(unit)
        local info = getUnitInfo(unit)
        return info ~= nil and info.connected ~= false
    end)

    setGlobal("UnitIsUnit", function(unitA, unitB)
        if unitA == unitB then
            return true
        end
        local info = getUnitInfo(unitA)
        return info ~= nil and info.isPlayer == true and unitB == "player"
    end)

    setGlobal("UnitIsDeadOrGhost", function(unit)
        return unit == "player" and env.playerIsDead
    end)

    setGlobal("InCombatLockdown", function()
        return env.playerFrameLockdown
    end)

    setGlobal("UnitAffectingCombat", function(unit)
        return unit == "player" and env.playerInCombat
    end)

    setGlobal("GetCursorPosition", function()
        return 0, 0
    end)

    setGlobal("IsMouseButtonDown", function()
        return false
    end)

    local namespace = {}
    local addonName = "ForeverAnnouncers"
    loadAddonFile("Core.lua", addonName, namespace)

    if options.debuffs then
        loadAddonFile("DebuffAnnouncer.lua", addonName, namespace)
    end
    if options.buffs then
        loadAddonFile("BuffAnnouncer.lua", addonName, namespace)
    end
    if options.loc then
        loadAddonFile("LossOfControlAnnouncer.lua", addonName, namespace)
    end
    if options.socialThanks then
        loadAddonFile("SocialThanks.lua", addonName, namespace)
    end
    if options.phase5 then
        env.phase5Namespace = {}
        loadAddonFile("tools/ForeverAnnouncersPhase5/Phase5Diagnostics.lua",
            "ForeverAnnouncersPhase5", env.phase5Namespace)
    end

    env.NS = namespace

    if options.coreInit then
        -- Exercise Core.lua's real ADDON_LOADED initialization path with
        -- caller-provided SavedVariables rather than manually initializing
        -- feature modules as the isolated-module tests do.
        setGlobal("ForeverAnnouncersDB", options.savedVariables or {})
        for _, frame in ipairs(env.frames) do
            if frame.registeredEvents.ADDON_LOADED and frame.scripts.OnEvent then
                frame.scripts.OnEvent(frame, "ADDON_LOADED", addonName)
            end
        end
        env.db = ForeverAnnouncersDB
    else
        env.db = {
            debuffs = options.debuffDB or {},
            buffs = options.buffDB or {},
            loc = options.locDB or {},
            socialThanks = options.socialThanksDB or {}
        }
        namespace.db = env.db
        namespace.mainCategory = {}

        if options.debuffs then
            namespace.InitDebuffs()
        end
        if options.buffs then
            namespace.InitBuffs()
        end
        if options.loc then
            namespace.InitLOC()
        end
        if options.socialThanks then
            namespace.InitSocialThanks()
        end
    end

    function env:runSlashCommand(line)
        local command, message = string.match(line or "", "^%s*(%S+)%s*(.-)%s*$")
        if not command then
            return false
        end

        local handler = self.registeredSlashCommands[string.upper(command)]
        if not handler then
            return false
        end

        handler(message)
        return true
    end

    function env:fire(event, ...)
        local args = { ... }
        for _, frame in ipairs(self.frames) do
            local unitFilter = frame.registeredEvents[event]
            local handler = frame.scripts.OnEvent
            local unitMatches = type(unitFilter) ~= "string" or args[1] == unitFilter
            if unitFilter and handler and unitMatches then
                handler(frame, event, unpack(args))
            end
        end
    end

    function env:fireAuraUpdate()
        self:fire("UNIT_AURA", "player")
    end

    function env:setAuras(auras)
        self.auras = auras or {}
    end

    function env:setPlayerInfo(guid, info)
        self.playerInfoByGUID[guid] = info
    end

    function env:setChatRestricted(restricted)
        self.chatRestricted = restricted == true
    end

    function env:setAuraDataRestricted(restricted)
        self.auraDataRestricted = restricted == true
    end

    function env:setLOCData(index, data)
        self.locData[index] = data
    end

    function env:advance(seconds)
        local target = self.clock.now + seconds
        local executed = 0

        while true do
            local nextIndex
            local nextTimer

            for index, timer in ipairs(self.timers) do
                if timer.due <= target
                    and (not nextTimer
                        or timer.due < nextTimer.due
                        or (timer.due == nextTimer.due and timer.id < nextTimer.id)) then
                    nextIndex = index
                    nextTimer = timer
                end
            end

            if not nextTimer then
                break
            end

            table.remove(self.timers, nextIndex)
            self.clock.now = nextTimer.due
            nextTimer.callback()

            executed = executed + 1
            assert(executed <= 1000, "Mock timer loop exceeded 1000 callbacks")
        end

        self.clock.now = target
    end

    function env:messages()
        local messages = {}
        for index, item in ipairs(self.chatMessages) do
            messages[index] = item.message
        end
        return messages
    end

    function env:clearMessages()
        self.chatMessages = {}
    end

    function env:setGroupAvailable(available)
        self.group.home = available
    end

    function env:setPlayerClass(class)
        self.playerClass = class
    end

    function env:setGroupMembers(members)
        self.group.members = members or {}
        self.group.home = #self.group.members > 0
        self.group.instance = false
        self.group.raid = false
    end

    function env:setRaidMembers(members)
        self.group.raidMembers = members or {}
        self.group.raid = #self.group.raidMembers > 0
        self.group.home = false
        self.group.instance = false
    end

    function env:setPlayerState(inCombat, isDead, frameLockdown)
        self.playerInCombat = inCombat == true
        self.playerIsDead = isDead == true
        if frameLockdown == nil then
            self.playerFrameLockdown = inCombat == true
        else
            self.playerFrameLockdown = frameLockdown == true
        end
    end

    function env:setRestrictionState(restrictionType, state)
        self.restrictionStates[restrictionType] = state
    end

    return env
end

return M
