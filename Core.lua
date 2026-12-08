local addonName, ns = ...

-- DMG: standalone damage meter. Core holds the saved settings, a small
-- change notification, and the slash commands. Draw.lua builds rounded boxes,
-- Meter.lua draws the window and Options.lua builds the settings window.

ns.name = addonName

ns.defaults = {
    -- Behavior
    enabled = true,
    view = "auto",
    locked = false,
    groupOnly = true,
    resetOnDungeonEnter = true,
    historySize = 5,
    fadeUnlessHover = false,
    idleAlpha = 0.4,
    fadeInCombat = false,
    combatAlpha = 0.3,

    -- Window
    width = 315,
    scale = 1,
    maxRows = 6,
    cornerRadius = 8,
    background = 0.55,
    backgroundColor = { 0.09, 0.09, 0.11 },
    showBorder = false,
    borderSize = 1,
    borderOpacity = 0.8,
    borderColor = { 0.4, 0.4, 0.45 },

    -- Header
    showHeader = true,
    headerOpacity = 0.5,
    headerColor = { 0, 0, 0 },
    titleColor = { 1, 0.82, 0 },
    showTimer = true,
    showReset = true,

    -- Rows
    rowHeight = 18,
    rowSpacing = 1,
    showIcons = true,
    classColors = true,
    barColor = { 0.3, 0.5, 0.8 },
    barOpacity = 0.85,
    rowBackground = 0.22,
    barTexture = "flat",
    showValue = true,
    showDps = true,
    showPercent = true,

    -- Text
    fontFace = "default",
    fontSize = 12,
    fontOutline = "none",
    textShadow = true,
    textColor = { 1, 1, 1 },
    classColorNames = false,
}

-- Limits for numeric settings. Used by the options sliders and to clean up
-- saved values.
ns.ranges = {
    historySize = { min = 0, max = 10, step = 1 },
    width = { min = 180, max = 500, step = 5 },
    scale = { min = 0.5, max = 2, step = 0.05 },
    maxRows = { min = 1, max = 15, step = 1 },
    cornerRadius = { min = 0, max = 16, step = 1 },
    background = { min = 0, max = 1, step = 0.05 },
    borderSize = { min = 1, max = 4, step = 1 },
    borderOpacity = { min = 0, max = 1, step = 0.05 },
    headerOpacity = { min = 0, max = 1, step = 0.05 },
    rowHeight = { min = 14, max = 32, step = 1 },
    rowSpacing = { min = 0, max = 6, step = 1 },
    barOpacity = { min = 0, max = 1, step = 0.05 },
    rowBackground = { min = 0, max = 1, step = 0.05 },
    fontSize = { min = 8, max = 20, step = 1 },
    idleAlpha = { min = 0, max = 1, step = 0.05 },
    combatAlpha = { min = 0, max = 1, step = 0.05 },
}

-- Lists behind the dropdown settings. The first entry is the fallback.
ns.fonts = {
    { id = "default", label = "Game default" },
    { id = "friz", label = "Friz Quadrata", path = "Fonts\\FRIZQT__.TTF" },
    { id = "arial", label = "Arial Narrow", path = "Fonts\\ARIALN.TTF" },
    { id = "skurri", label = "Skurri", path = "Fonts\\skurri.ttf" },
    { id = "morpheus", label = "Morpheus", path = "Fonts\\MORPHEUS.ttf" },
}

ns.outlines = {
    { id = "none", label = "None", flags = "" },
    { id = "outline", label = "Thin outline", flags = "OUTLINE" },
    { id = "thick", label = "Thick outline", flags = "THICKOUTLINE" },
}

ns.barTextures = {
    { id = "flat", label = "Flat", path = "Interface\\BUTTONS\\WHITE8X8" },
    { id = "blizzard", label = "Blizzard", path = "Interface\\TargetingFrame\\UI-StatusBar" },
    { id = "raid", label = "Raid", path = "Interface\\RaidFrame\\Raid-Bar-Hp-Fill" },
    { id = "skills", label = "Skills", path = "Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar" },
}

ns.choices = {
    fontFace = ns.fonts,
    fontOutline = ns.outlines,
    barTexture = ns.barTextures,
}

-- Whole style bundles. Anything a preset leaves out keeps its current value.
ns.presets = {
    {
        id = "modern",
        label = "Modern",
        tip = "Rounded corners, no border, and a darkened header.",
        values = {
            cornerRadius = 8,
            background = 0.55,
            backgroundColor = { 0.09, 0.09, 0.11 },
            showBorder = false,
            showHeader = true,
            headerOpacity = 0.5,
            headerColor = { 0, 0, 0 },
            rowSpacing = 1,
            rowBackground = 0.22,
            barOpacity = 0.85,
            barTexture = "flat",
            classColors = true,
            showValue = true,
            showDps = true,
            showPercent = true,
        },
    },
    {
        id = "classic",
        label = "Classic",
        tip = "Square corners with a thin gold border.",
        values = {
            cornerRadius = 0,
            background = 0.4,
            backgroundColor = { 0, 0, 0 },
            showBorder = true,
            borderSize = 1,
            borderOpacity = 0.85,
            borderColor = { 1, 0.82, 0 },
            showHeader = true,
            headerOpacity = 0,
            rowSpacing = 0,
            rowBackground = 0.22,
            barOpacity = 0.85,
            barTexture = "flat",
            classColors = true,
            showValue = true,
            showDps = true,
            showPercent = true,
        },
    },
    {
        id = "minimal",
        label = "Minimal",
        tip = "No header, light background, and only the damage total.",
        values = {
            cornerRadius = 6,
            background = 0.25,
            backgroundColor = { 0, 0, 0 },
            showBorder = false,
            showHeader = false,
            rowSpacing = 2,
            rowBackground = 0,
            barOpacity = 0.7,
            barTexture = "flat",
            classColors = true,
            showValue = true,
            showDps = false,
            showPercent = false,
        },
    },
}

ns.views = {
    {
        id = "auto",
        label = "Overall, current while in combat",
        tip = "Shows overall damage. While you are in combat it switches to the current fight, and goes back to overall when combat ends.",
    },
    {
        id = "hold",
        label = "Overall, then keep current after combat",
        tip = "Shows overall damage until you enter combat, then stays on the current fight until you reset or click the title.",
    },
    {
        id = "overall",
        label = "Always overall",
        tip = "Always shows the overall total.",
    },
    {
        id = "current",
        label = "Always current fight",
        tip = "Always shows the current (or most recent) fight.",
    },
}

local listeners = {}

-- Register a function called as fn(key) whenever a setting changes. The key is
-- nil when everything changed (for example after a reset).
function ns.OnChange(fn)
    listeners[#listeners + 1] = fn
end

local function notify(key)
    for index = 1, #listeners do
        local ok, err = pcall(listeners[index], key)
        if not ok and not ns.reportedError then
            ns.reportedError = true
            DEFAULT_CHAT_FRAME:AddMessage("|cffff8080DMG:|r " .. tostring(err))
        end
    end
end

-- Colors are stored as { r, g, b } tables.
local function copyValue(value)
    if type(value) == "table" then
        return { value[1], value[2], value[3] }
    end
    return value
end

local function validColor(color)
    return type(color) == "table"
        and type(color[1]) == "number"
        and type(color[2]) == "number"
        and type(color[3]) == "number"
end

-- Returns the saved value of a setting, or its default when it is missing or
-- the wrong type. Numbers are kept inside their range.
function ns.Get(key)
    local default = ns.defaults[key]
    local value = ns.db and ns.db[key]
    if type(value) ~= type(default) then
        value = default
    elseif type(default) == "table" and not validColor(value) then
        value = default
    end
    local range = ns.ranges[key]
    if range and type(value) == "number" then
        value = math.max(range.min, math.min(range.max, value))
    end
    return value
end

function ns.Set(key, value)
    if not ns.db then
        return
    end
    local range = ns.ranges[key]
    if range and type(value) == "number" then
        value = math.max(range.min, math.min(range.max, value))
    end
    if type(value) == "table" then
        value = copyValue(value)
    elseif ns.db[key] == value then
        return
    end
    ns.db[key] = value
    notify(key)
end

function ns.ResetSettings()
    if not ns.db then
        return
    end
    for key, value in pairs(ns.defaults) do
        ns.db[key] = copyValue(value)
    end
    ns.db.point = nil
    ns.db.dock = nil
    notify(nil)
end

function ns.ApplyPreset(id)
    if not ns.db then
        return
    end
    for _, preset in ipairs(ns.presets) do
        if preset.id == id then
            for key, value in pairs(preset.values) do
                ns.db[key] = copyValue(value)
            end
            notify(nil)
            return
        end
    end
end

local function inList(list, id)
    for _, entry in ipairs(list) do
        if entry.id == id then
            return true
        end
    end
    return false
end

local function sanitize(db)
    for key, value in pairs(ns.defaults) do
        if type(value) == "table" then
            if not validColor(db[key]) then
                db[key] = copyValue(value)
            else
                for index = 1, 3 do
                    db[key][index] = math.max(0, math.min(1, db[key][index]))
                end
            end
        elseif type(db[key]) ~= type(value) then
            db[key] = value
        end
    end
    for key, range in pairs(ns.ranges) do
        db[key] = math.max(range.min, math.min(range.max, db[key]))
    end
    if not inList(ns.views, db.view) then
        db.view = ns.defaults.view
    end
    for key, list in pairs(ns.choices) do
        if not inList(list, db[key]) then
            db[key] = list[1].id
        end
    end
    -- Saved sessions are kept apart from the settings, so a settings reset
    -- never wipes them.
    if type(db.history) ~= "table" then
        db.history = {}
    end
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:SetScript("OnEvent", function(self, _, loaded)
    if loaded ~= addonName then
        return
    end
    self:UnregisterEvent("ADDON_LOADED")
    -- Prefer DMGDB; carry over WayDMGDB from the previous name if needed.
    if type(_G.DMGDB) ~= "table" then
        if type(_G.WayDMGDB) == "table" then
            _G.DMGDB = _G.WayDMGDB
        else
            _G.DMGDB = {}
        end
    end
    ns.db = _G.DMGDB
    sanitize(ns.db)
    if ns.OnLoaded then
        ns.OnLoaded()
    end
end)

local function say(text)
    print("|cff66ccffDMG:|r " .. text)
end
ns.Say = say

local function help()
    say("/dmg  opens the options")
    say("/dmg show | hide | toggle  shows or hides the meter")
    say("/dmg reset  clears the damage data (the session is saved to history first)")
    say("/dmg history [number | clear]  lists saved sessions, shows one, or clears them")
    say("/dmg lock | unlock  locks or unlocks the window position")
    say("/dmg center  moves the window back to the middle of the screen")
    say("/dmg style modern | classic | minimal  applies a style preset")
    say("/dmg debug  prints the raw sources the client returns")
end

SLASH_DMG1 = "/dmg"
SLASH_DMG2 = "/wdmg"
SLASH_DMG3 = "/waydmg"
SlashCmdList["DMG"] = function(message)
    local command, rest = strmatch(strlower(strtrim(message or "")), "^(%S*)%s*(.-)$")
    if not ns.db then
        return
    end
    if command == "" or command == "options" or command == "config" then
        if ns.OpenOptions then
            ns.OpenOptions()
        end
    elseif command == "show" then
        ns.Set("enabled", true)
    elseif command == "hide" then
        ns.Set("enabled", false)
    elseif command == "toggle" then
        ns.Set("enabled", not ns.db.enabled)
    elseif command == "reset" then
        if ns.ResetData then
            ns.ResetData()
        end
    elseif command == "history" then
        if ns.History then
            ns.History(rest)
        end
    elseif command == "lock" then
        ns.Set("locked", true)
        say("Window locked.")
    elseif command == "unlock" then
        ns.Set("locked", false)
        say("Window unlocked. Drag the title bar to move it.")
    elseif command == "center" then
        ns.db.point = nil
        ns.db.dock = nil
        notify("point")
        say("Window moved to the center.")
    elseif command == "style" then
        if rest ~= "" and inList(ns.presets, rest) then
            ns.ApplyPreset(rest)
            say("Applied the " .. rest .. " style.")
        else
            say("Styles: modern, classic, minimal")
        end
    elseif command == "debug" then
        if ns.Debug then
            ns.Debug()
        end
    else
        help()
    end
end
