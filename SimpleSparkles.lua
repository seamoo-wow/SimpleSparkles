-- Simple Sparkles
-- Two kinds of sparkle:
--   * the built-in loot and quest-item sparkle, kept visible by a CVar;
--   * seven gold glints on herbs, ore and skinnable corpses.
-- No libraries, no node database, no custom artwork. CVars are saved before
-- they are changed and put back on logout/disable; nothing is written in combat.

local ADDON_NAME = ...

local DEFAULTS = {
    enabled = true,
    lootSparkles = true,
    herbs = true,
    ore = true,
    skinning = true,
    lockboxes = true,
}

local LOOT_CVAR = "outlineModeShowLootEffectWhenDisabled"
local NAMEPLATE_CVAR = "SoftTargetNameplateInteract"

local NODE_SET = {
    SoftTargetInteract = "3",            -- interaction soft target always on
    SoftTargetIconGameObject = "1",      -- world objects get a nameplate
    SoftTargetInteractRange = "60",
    SoftTargetInteractArc = "2",         -- all around the player
    SoftTargetInteractOnlyInRange = "0", -- find objects before you are in range
}
local LOOT_SET = { [LOOT_CVAR] = "1" }

local managedSet = {}
for _, set in ipairs({ NODE_SET, LOOT_SET }) do
    for name in pairs(set) do managedSet[name] = true end
end
managedSet[NAMEPLATE_CVAR] = true
local MANAGED = {}
for name in pairs(managedSet) do MANAGED[#MANAGED + 1] = name end
table.sort(MANAGED)

-- CVAR_UPDATE passes the name in mixed case, so everything is lowercased.
-- The nameplate CVar is deliberately left out: Gate() writes it constantly,
-- and watching it would make the addon re-apply itself in a loop.
local WATCHED = { graphicsquality = true }
for name in pairs(managedSet) do
    if name ~= NAMEPLATE_CVAR then WATCHED[strlower(name)] = true end
end

local db, saved, ticker, reapplyTimer
local pendingApply = false
local activePlate
local nameplateBase = "0"

local ApplyCVars, RestoreCVars, Start, Stop, Gate, ScheduleReapply

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------

local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

local function IsRogue()
    local _, class = UnitClass("player")
    return class == "ROGUE"
end

local function SafeCall(func, ...)
    if not func then return end
    local ok, result = pcall(func, ...)
    if not ok or IsSecret(result) then return end
    return result
end

local function GetCVar(name)
    return SafeCall(C_CVar.GetCVar, name)
end

-- Writes only on a real change, and never during combat.
local function SetCVar(name, value)
    if InCombatLockdown() then return false end
    value = tostring(value)
    if GetCVar(name) == value then return true end
    return pcall(C_CVar.SetCVar, name, value)
end

-------------------------------------------------------------------------------
-- Node classification
-------------------------------------------------------------------------------

-- Reads the object's cursor icon. The client returns a fileID or a path/atlas
-- whose name contains Herb / Mine / Skin in every language we need.
local probe = UIParent:CreateTexture(nil, "BACKGROUND")
probe:Hide()

-- The client often returns a numeric fileID instead of a readable path.
local CURSOR_PATHS = {
    { "Interface\\Cursor\\Mine", "ore" },
    { "Interface\\Cursor\\UnableMine", "ore" },
    { "Interface\\Cursor\\GatherHerbs", "herb" },
    { "Interface\\Cursor\\UnableGatherHerbs", "herb" },
    { "Interface\\Cursor\\Skinning", "skinning" },
    { "Interface\\Cursor\\UnableSkinning", "skinning" },
    { "Interface\\Cursor\\Lockpick", "lockbox" },
    { "Interface\\Cursor\\UnableLockpick", "lockbox" },
}
local cursorIDs = {}
if GetFileIDFromPath then
    for _, entry in ipairs(CURSOR_PATHS) do
        local id = SafeCall(GetFileIDFromPath, entry[1])
            or SafeCall(GetFileIDFromPath, entry[1] .. ".blp")
        if id then cursorIDs[id] = entry[2] end
    end
end

local function Classify(unit)
    if not SafeCall(SetUnitCursorTexture, probe, unit, nil, true, true) then
        return nil
    end
    local texture = probe:GetTexture()
    local atlas = SafeCall(probe.GetAtlas, probe)
    if IsSecret(texture) then texture = nil end
    if IsSecret(atlas) then atlas = nil end
    if type(texture) == "number" and cursorIDs[texture] then
        return cursorIDs[texture]
    end
    local name = (tostring(texture or "") .. " " .. tostring(atlas or "")):lower()
    if name:find("herb", 1, true) or name:find("gather", 1, true) then return "herb" end
    if name:find("mine", 1, true) or name:find("mining", 1, true) then return "ore" end
    if name:find("skin", 1, true) then return "skinning" end
    if name:find("lockpick", 1, true) then return "lockbox" end
    local unitName = SafeCall(UnitName, unit)
    if type(unitName) == "string" then
        local lower = unitName:lower()
        if lower:find("lockbox", 1, true) or lower:find("footlocker", 1, true) then return "lockbox" end
    end
    return nil
end

-------------------------------------------------------------------------------
-- The glints: the same seven-star, golden, additive flare the game puts on
-- lootable quest items. Each star fades in, drifts up, spins and respawns.
-------------------------------------------------------------------------------

local GOLD = { 1.00, 0.88, 0.52 }
local GLINT_COUNT, GLINT_SIZE, SPREAD = 7, 34, 46
local sin, cos, sqrt, random, min, max, pi =
    math.sin, math.cos, math.sqrt, math.random, math.min, math.max, math.pi

local fx = CreateFrame("Frame")
fx:SetSize(1, 1)
fx:Hide()

local glints = {}

local function Respawn(glint, now)
    local angle = random() * 2 * pi
    local reach = sqrt(random())
    glint.x = cos(angle) * reach * SPREAD
    glint.y = sin(angle) * reach * SPREAD * 0.75
    glint.life = 0.6 + random() * 0.8
    glint.scale = 0.5 + random() * 0.7
    glint.angle = random() * 2 * pi
    glint.turn = (random() - 0.5) * 2
    glint.age = now and 0 or -0.6 * random()
end

for i = 1, GLINT_COUNT do
    local dot = fx:CreateTexture(nil, "OVERLAY")
    dot:SetTexture("Interface\\Cooldown\\star4")
    dot:SetBlendMode("ADD")
    dot:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 0)
    if dot.SetSnapToPixelGrid then
        dot:SetSnapToPixelGrid(false)
        dot:SetTexelSnappingBias(0)
    end
    glints[i] = { texture = dot }
    Respawn(glints[i], true)
end

local function Animate(self, elapsed)
    if elapsed > 0.1 then elapsed = 0.1 end
    for _, glint in ipairs(glints) do
        glint.age = glint.age + elapsed
        if glint.age >= glint.life then Respawn(glint) end
        local shine = glint.age > 0 and sin(pi * glint.age / glint.life) or 0
        local dot = glint.texture
        dot:SetPoint("CENTER", self, "CENTER", glint.x, glint.y + 10 * max(glint.age, 0))
        local size = max(GLINT_SIZE * glint.scale * (0.35 + 0.65 * shine), 0.01)
        dot:SetSize(size, size)
        dot:SetRotation(glint.angle + glint.turn * max(glint.age, 0))
        dot:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], min(shine, 1))
    end
end
fx:SetScript("OnUpdate", Animate)

local function HideSparkle()
    fx:Hide()
    activePlate = nil
end

-- Keeping the last plate means we only move the effect when the target changes.
local function ShowSparkle(plate)
    plate = plate or SafeCall(C_NamePlate.GetNamePlateForUnit, "softinteract")
    if not plate then HideSparkle(); return end
    if plate ~= activePlate then
        fx:SetParent(plate)
        fx:ClearAllPoints()
        fx:SetPoint("CENTER", plate, "CENTER", 0, -45)
        activePlate = plate
    end
    fx:Show()
end

-------------------------------------------------------------------------------
-- Soft target and CVar handling
-------------------------------------------------------------------------------

-- A world object does not "exist" as far as UnitExists is concerned.
local function SoftTargetExists()
    local isUnit = SafeCall(UnitExists, "softinteract")
    local isObject = SafeCall(UnitIsGameObject, "softinteract")
    if isUnit == true or isObject == true then return true end
    if isUnit == false and isObject == false then return false end
    return nil -- the client won't say (secret value)
end

local function Evaluate()
    if not db or not db.enabled or InCombatLockdown() then
        HideSparkle()
        return
    end
    if SoftTargetExists() == false then
        Gate(false)
        HideSparkle()
        return
    end
    local plate = SafeCall(C_NamePlate.GetNamePlateForUnit, "softinteract")
    local kind = Classify("softinteract")
    local wanted = kind and ((kind == "herb" and db.herbs)
        or (kind == "ore" and db.ore)
        or (kind == "skinning" and db.skinning)
        or (kind == "lockbox" and db.lockboxes and IsRogue()))
    if not wanted then
        Gate(false)
        HideSparkle()
        return
    end
    Gate(true)
    ShowSparkle(plate)
end

Start = function()
    if not db or not db.enabled or InCombatLockdown() then return end
    if not (db.herbs or db.ore or db.skinning or db.lockboxes) then return end
    if not ticker then
        ticker = C_Timer.NewTicker(0.1, Evaluate)
    end
    Evaluate()
end

Stop = function()
    HideSparkle()
    if ticker then
        ticker:Cancel()
        ticker = nil
    end
end

-- Only force the nameplate on for a node. Otherwise restore the player's own
-- value instead of forcing it off.
Gate = function(open)
    if InCombatLockdown() then return end
    if open then
        SetCVar(NAMEPLATE_CVAR, "1")
    elseif nameplateBase then
        SetCVar(NAMEPLATE_CVAR, nameplateBase)
    end
end

ApplyCVars = function()
    if InCombatLockdown() then
        pendingApply = true
        return
    end
    saved = saved or {}
    for _, name in ipairs(MANAGED) do
        if saved[name] == nil then
            saved[name] = GetCVar(name) or false
        end
    end
    if saved[NAMEPLATE_CVAR] then nameplateBase = saved[NAMEPLATE_CVAR] end

    -- The built-in loot/quest-item sparkle.
    SetCVar(LOOT_CVAR, db.lootSparkles and "1" or "0")

    -- Node sparkles need the soft target and its nameplate.
    if db.herbs or db.ore or db.skinning or db.lockboxes then
        for name, value in pairs(NODE_SET) do SetCVar(name, value) end
        Start()
    else
        for name in pairs(NODE_SET) do
            if saved[name] then SetCVar(name, saved[name]) end
        end
        Stop()
        Gate(false)
    end
end

RestoreCVars = function()
    Stop()
    if not saved then return end
    Gate(false)
    for name, value in pairs(saved) do
        if value then SetCVar(name, value) end
    end
    saved = nil
end

-- Debounced so several CVar changes in one frame only schedule one re-apply.
ScheduleReapply = function(delay)
    if reapplyTimer then reapplyTimer:Cancel() end
    reapplyTimer = C_Timer.After(delay or 1, function()
        reapplyTimer = nil
        if db and db.enabled then ApplyCVars() end
    end)
end

-------------------------------------------------------------------------------
-- Options
-------------------------------------------------------------------------------

local OPTIONS = {
    { key = "enabled",      label = "Enable sparkles", desc = "Turn both kinds of sparkle on or off." },
    { key = "lootSparkles", label = "Loot sparkles",   desc = "Keep the built-in loot and quest-item sparkle visible." },
    { key = "herbs",        label = "Herbs",           desc = "Sparkle on herb nodes." },
    { key = "ore",          label = "Ore",             desc = "Sparkle on mining nodes." },
    { key = "skinning",     label = "Skinning",        desc = "Sparkle on corpses that show the skinning cursor." },
    { key = "lockboxes",    label = "Lockboxes (rogues)", desc = "Sparkle on lockboxes. Only for rogues, who can pick them." },
}

local function RegisterOptions()
    if not Settings or not Settings.RegisterVerticalLayoutCategory then return end
    local category = Settings.RegisterVerticalLayoutCategory("Simple Sparkles")
    for _, option in ipairs(OPTIONS) do
        local setting = Settings.RegisterAddOnSetting(category, "SS_" .. option.key:upper(),
            option.key, db, Settings.VarType.Boolean, option.label, Settings.Default.True)
        setting:SetValueChangedCallback(function()
            if db.enabled then ApplyCVars() else RestoreCVars() end
            Evaluate()
        end)
        Settings.CreateCheckbox(category, setting, option.desc)
    end
    Settings.RegisterAddOnCategory(category)
end

local function Debug()
    if not db then print("|cff7cff8fSS debug:|r not loaded yet") return end
    local exists = SoftTargetExists()
    local isObject = SafeCall(UnitIsGameObject, "softinteract")
    local texture, atlas
    if exists and SafeCall(SetUnitCursorTexture, probe, "softinteract", nil, true, true) then
        texture = probe:GetTexture()
        atlas = SafeCall(probe.GetAtlas, probe)
        if IsSecret(texture) then texture = "<secret>" end
        if IsSecret(atlas) then atlas = "<secret>" end
    end
    local plate = SafeCall(C_NamePlate.GetNamePlateForUnit, "softinteract")
    local kind = Classify("softinteract")
    print("|cff7cff8fSS debug:|r enabled=" .. tostring(db.enabled) .. " ticker=" .. tostring(ticker ~= nil))
    print("  loot=" .. tostring(db.lootSparkles) .. " nodes=" .. tostring(db.herbs or db.ore or db.skinning)
        .. " lockboxes=" .. tostring(db.lockboxes) .. " rogue=" .. tostring(IsRogue()))
    print("  softinteract=" .. tostring(exists) .. " isObject=" .. tostring(isObject) .. " kind=" .. tostring(kind))
    print("  texture=" .. tostring(texture) .. " atlas=" .. tostring(atlas) .. " plate=" .. tostring(plate ~= nil))
    print("  combat=" .. tostring(InCombatLockdown()) .. " base=" .. tostring(nameplateBase))
    for _, name in ipairs(MANAGED) do
        print("  " .. name .. "=" .. tostring(GetCVar(name)))
    end
end

SLASH_SIMPLESPARKLES1 = "/ss"
SLASH_SIMPLESPARKLES2 = "/sns"
SlashCmdList.SIMPLESPARKLES = function(msg)
    if msg and msg:lower() == "debug" then Debug(); return end
    if not db then return end
    local value = not db.enabled
    local applied = false
    if Settings and Settings.SetValue then
        applied = pcall(Settings.SetValue, "SS_ENABLED", value)
    end
    if not applied then
        db.enabled = value
        if value then ApplyCVars() else RestoreCVars() end
    end
    print("|cff7cff8fSimple Sparkles:|r " .. (value and "on" or "off"))
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:RegisterEvent("PLAYER_LOGOUT")
frame:RegisterEvent("GX_RESTARTED")
pcall(frame.RegisterEvent, frame, "CVAR_UPDATE")

local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded

frame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON_NAME then return end
        self:UnregisterEvent("ADDON_LOADED")
        -- Carry over settings from the earlier addon names.
        SimpleSparklesDB = SimpleSparklesDB or SimpleSparklesAndIconsDB
            or SimpleNodeSparklesDB or {}
        db = SimpleSparklesDB
        SimpleSparklesAndIconsDB = nil
        SimpleNodeSparklesDB = nil
        for key, value in pairs(DEFAULTS) do
            if db[key] == nil then db[key] = value end
        end
        RegisterOptions()

    elseif event == "PLAYER_LOGIN" then
        for _, name in ipairs({ "SimpleLootSparkles", "ForeverLootSparkles_Coloring",
            "NodeSightSparkles" }) do
            if isLoaded and isLoaded(name) then
                print("|cff7cff8fSimple Sparkles:|r " .. name
                    .. " is also enabled; disable it, its work is now built in.")
            end
        end
        ApplyCVars()

    elseif event == "PLAYER_ENTERING_WORLD" then
        ApplyCVars()

    elseif event == "PLAYER_REGEN_DISABLED" then
        Stop()

    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingApply then
            pendingApply = false
            ApplyCVars()
        else
            Start()
        end

    elseif event == "PLAYER_LOGOUT" then
        RestoreCVars()

    elseif event == "GX_RESTARTED" then
        ScheduleReapply(1)

    elseif event == "CVAR_UPDATE" and not InCombatLockdown() then
        if type(arg1) == "string" then
            local name = strlower(arg1)
            -- The client can switch this one back when the soft target
            -- changes. Push it straight back on for a selected node.
            if name == strlower(NAMEPLATE_CVAR) then
                if db and db.enabled and (db.herbs or db.ore or db.skinning or db.lockboxes)
                    and GetCVar(NAMEPLATE_CVAR) ~= "1"
                    and SoftTargetExists() ~= false then
                    SetCVar(NAMEPLATE_CVAR, "1")
                end
            elseif WATCHED[name] then
                ScheduleReapply(1)
            end
        end
    end
end)
