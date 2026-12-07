local M = {}

local Widget = {}
Widget.__index = Widget

local function newWidget()
    local widget = setmetatable({
        scripts = {},
        registeredEvents = {},
        shown = true,
        checked = false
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

function Widget:CreateFontString()
    return newWidget()
end

function Widget:CreateTexture()
    return newWidget()
end

function Widget:CreateMaskTexture()
    return newWidget()
end

function Widget:AddMaskTexture()
end

function Widget:SetText(value)
    self.text = value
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

function Widget:SetSize()
end

function Widget:SetWidth()
end

function Widget:SetPoint()
end

function Widget:SetAutoFocus()
end

function Widget:SetCursorPosition()
end

function Widget:SetMinMaxValues()
end

function Widget:SetValueStep()
end

function Widget:SetObeyStepOnDrag()
end

function Widget:SetValue(value)
    self.value = value
end

function Widget:GetValue()
    return self.value
end

function Widget:SetFontObject()
end

function Widget:SetHighlightTexture()
end

function Widget:SetFrameStrata()
end

function Widget:SetFrameLevel()
end

function Widget:SetBackdrop()
end

function Widget:SetClampedToScreen()
end

function Widget:ClearAllPoints()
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

function Widget:IsMouseOver()
    return false
end

function Widget:GetWidth()
    return 140
end

function Widget:GetCenter()
    return 0, 0
end

function Widget:GetEffectiveScale()
    return 1
end

function Widget:RegisterForClicks()
end

function Widget:RegisterForDrag()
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
        auras = {},
        locData = {},
        chatMessages = {},
        group = {
            home = true,
            instance = false,
            raid = false,
            inInstance = false
        }
    }

    local function createFrame()
        local frame = newWidget()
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
    setGlobal("SlashCmdList", {})
    setGlobal("LE_PARTY_CATEGORY_HOME", 1)
    setGlobal("LE_PARTY_CATEGORY_INSTANCE", 2)
    setGlobal("issecretvalue", function(value)
        return type(value) == "table" and value.__secretValue == true
    end)

    setGlobal("GetTime", function()
        return env.clock.now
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

    setGlobal("C_ChatInfo", {
        SendChatMessage = function(message, channel)
            table.insert(env.chatMessages, {
                message = message,
                channel = channel
            })
        end
    })

    setGlobal("C_LossOfControl", {
        GetActiveLossOfControlData = function(index)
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

    setGlobal("UnitClass", function()
        return "Mage", "MAGE"
    end)

    setGlobal("GetNumGroupMembers", function()
        return 0
    end)

    setGlobal("UnitExists", function()
        return false
    end)

    setGlobal("UnitIsConnected", function()
        return true
    end)

    setGlobal("UnitIsUnit", function(unitA, unitB)
        return unitA == unitB
    end)

    setGlobal("UnitIsDeadOrGhost", function()
        return false
    end)

    setGlobal("InCombatLockdown", function()
        return false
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
    if options.loc then
        loadAddonFile("LossOfControlAnnouncer.lua", addonName, namespace)
    end

    env.NS = namespace
    env.db = {
        debuffs = options.debuffDB or {},
        loc = options.locDB or {}
    }
    namespace.db = env.db
    namespace.mainCategory = {}

    if options.debuffs then
        namespace.InitDebuffs()
    end
    if options.loc then
        namespace.InitLOC()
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

    return env
end

return M
