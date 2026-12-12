local _, ns = ...

-- The damage meter window.
--
-- Forever blocks addons from reading the combat log, so this displays the
-- client's built-in C_DamageMeter data (you, your group, pets merged by the
-- client). Values can be "secret" during combat, so numbers are only used for
-- math when they are plain, and are otherwise handed straight to widgets.
-- Rows use class icons and class colors.

-- Layout values. readMetrics() recomputes them from the settings.
local HEADER = 18 -- height of the header content (0 when the header is hidden)
local ROW = 18
local FONT_SIZE = 12
local ICON_BORDER = 2 -- thickness of the black outline around class icons
local ICON_SIZE = ROW - (ICON_BORDER * 2) - 2
-- Column widths scale with the font size (these match FONT_SIZE 12).
local PCT_W = 42
local DPS_W = 46
local VALUE_W = 52
local PAD = 4
local MAX_ROWS = 6
local SPACING = 1 -- gap between rows
local SHOW_HEADER = true
local HDR_BG = 22 -- height of the darkened header background
local RADIUS = 8 -- outer corner radius
local INSET = 0 -- border thickness (0 without a border)
local INNER_R = 8 -- corner radius of the background inside the border
local PADX = 4 -- space between the window edge and the rows (sides and bottom)
local ROWTOP = 26 -- distance from the window top to the first row
local ICON_TEXTURE = "Interface\\WorldStateFrame\\Icons-Classes"
local BAR_DARKEN = 0.6 -- multiplies the class color for bars and row backgrounds so white text reads on bright classes
local DETAIL_R, DETAIL_G, DETAIL_B = 0.82, 0.82, 0.82

local FALLBACK_COORDS = {
    WARRIOR = { 0, 0.25, 0, 0.25 },
    MAGE = { 0.25, 0.5, 0, 0.25 },
    ROGUE = { 0.5, 0.75, 0, 0.25 },
    DRUID = { 0.75, 1, 0, 0.25 },
    HUNTER = { 0, 0.25, 0.25, 0.5 },
    SHAMAN = { 0.25, 0.5, 0.25, 0.5 },
    PRIEST = { 0.5, 0.75, 0.25, 0.5 },
    WARLOCK = { 0.75, 1, 0.25, 0.5 },
    PALADIN = { 0, 0.25, 0.5, 0.75 },
}

local EMPTY = {}
local filtered = {}
local groupGuids = {}
local groupNames = {}
local lastDungeonKey = nil
local historyIndex = nil -- which saved session is on screen, or nil for live data
local dataZone = nil -- where the latest live damage was recorded
local dungeonWatchReady = false

local panel
local skin
local borderBox
local backgroundBox
local headerBox
local headerBar
local titleButton
local titleText
local resetButton
local emptyText
local rows = {}
local manualOverall -- click override: true, false, or nil (follow the setting)
local inCombat = false
local heldCurrent = false
local scrollOffset = 0
local sourceCount = 0
local running = false
local reported = false
local fadeAlpha = 1

local driver = CreateFrame("Frame")

local function enabled()
    return ns.db and ns.db.enabled and true or false
end

-- Settings with a default and range applied (see ns.Get in Core.lua).
local function setting(key)
    return ns.Get(key)
end

local function whole(key)
    return math.floor(setting(key) + 0.5)
end

local function colorOf(key)
    local color = setting(key)
    return color[1], color[2], color[3]
end

-- The layout values above follow the options. Call before laying out frames.
local function readMetrics()
    ROW = whole("rowHeight")
    FONT_SIZE = whole("fontSize")
    SPACING = whole("rowSpacing")
    MAX_ROWS = whole("maxRows")
    SHOW_HEADER = setting("showHeader")
    HEADER = SHOW_HEADER and ROW or 0
    HDR_BG = SHOW_HEADER and (HEADER + 4) or 0
    ICON_SIZE = math.max(8, ROW - (ICON_BORDER * 2) - 2)
    PCT_W = math.ceil(FONT_SIZE * 3.5)
    DPS_W = math.ceil(FONT_SIZE * 3.85)
    VALUE_W = math.ceil(FONT_SIZE * 4.35)

    -- The corner radius cannot be more than half the window's minimum height.
    local border = setting("showBorder") and whole("borderSize") or 0
    local minHeight = (border * 2) + ROW + 8 + (SHOW_HEADER and (HDR_BG + 2) or 0)
    local radius = math.min(whole("cornerRadius"), math.floor(minHeight / 2))
    if radius > 0 and border > radius then
        border = radius
    end
    RADIUS = radius
    INSET = border
    INNER_R = math.max(0, radius - border)

    -- Keep rows clear of the rounded bottom corners.
    local clearance = math.max(PAD, math.ceil(INNER_R * 0.3))
    PADX = INSET + clearance
    ROWTOP = SHOW_HEADER and (INSET + HDR_BG + 2) or PADX
end

local function barTexturePath()
    local id = setting("barTexture")
    for _, entry in ipairs(ns.barTextures) do
        if entry.id == id then
            return entry.path
        end
    end
    return ns.barTextures[1].path
end

local function fontPath()
    local id = setting("fontFace")
    for _, entry in ipairs(ns.fonts) do
        if entry.id == id and entry.path then
            return entry.path
        end
    end
    return GameFontHighlight and GameFontHighlight:GetFont() or "Fonts\\FRIZQT__.TTF"
end

local function fontFlags()
    local id = setting("fontOutline")
    for _, entry in ipairs(ns.outlines) do
        if entry.id == id then
            return entry.flags
        end
    end
    return ""
end

local function inGroup()
    if IsInGroup then
        return IsInGroup() and true or false
    end
    return GetNumGroupMembers ~= nil and GetNumGroupMembers() > 1
end

local function isSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) and true or false
end

local function plainNumber(value)
    return type(value) == "number" and not isSecret(value)
end

-- Every string uses the chosen font, outline, and shadow.
local function applyFont(fs, size)
    local flags = fontFlags()
    if not fs:SetFont(fontPath(), size, flags) then
        if not fs:SetFont("Fonts\\FRIZQT__.TTF", size, flags) then
            fs:SetFont("Fonts\\FRIZQT__.TTF", size)
        end
    end
    if setting("textShadow") then
        fs:SetShadowOffset(1, -1)
        fs:SetShadowColor(0, 0, 0, 1)
    else
        fs:SetShadowOffset(0, 0)
        fs:SetShadowColor(0, 0, 0, 0)
    end
end

-- Create a font string that already has a font, so SetText is always safe.
local function makeText(parent, size)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    applyFont(fs, size)
    return fs
end

local function classColor(class)
    if type(class) == "string" and not isSecret(class) then
        local colors = _G.CUSTOM_CLASS_COLORS or _G.RAID_CLASS_COLORS
        local c = colors and colors[class]
        if c then
            return c.r, c.g, c.b
        end
    end
    return 0.6, 0.6, 0.6
end

local function shortNumber(n)
    if n >= 1000000 then
        return string.format("%.2fM", n / 1000000)
    elseif n >= 10000 then
        return string.format("%.1fK", n / 1000)
    end
    return tostring(math.floor(n + 0.5))
end

-- Plain numbers are formatted here; secret ones go through the client's own
-- abbreviator, which accepts them.
local function formatAmount(value, wholeOnly)
    if plainNumber(value) then
        if wholeOnly then
            return string.format("%d", math.floor(value + 0.5))
        end
        return shortNumber(value)
    end
    -- Per-second values arrive with long fractions (147.5, 20.875). Round
    -- them with the client's secret-safe rounder so they fit their column.
    if wholeOnly and value ~= nil and C_StringUtil and C_StringUtil.RoundToNearestString then
        local ok, text = pcall(C_StringUtil.RoundToNearestString, value, 0)
        if ok and type(text) == "string" then
            return text
        end
    end
    if value ~= nil and AbbreviateNumbers then
        local ok, text = pcall(AbbreviateNumbers, value)
        if ok and text then
            return text
        end
    end
    return ""
end

local function clock(seconds)
    seconds = math.floor(seconds + 0.5)
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

local function showTooltipNow()
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Data (C_DamageMeter)
---------------------------------------------------------------------------

local function apiReady()
    return C_DamageMeter
        and C_DamageMeter.GetCombatSessionFromType
        and Enum
        and Enum.DamageMeterSessionType
        and Enum.DamageMeterType
        and true
        or false
end

local function wantOverall()
    if manualOverall ~= nil then
        return manualOverall
    end
    local mode = ns.db and ns.db.view or "auto"
    if mode == "overall" then
        return true
    elseif mode == "current" then
        return false
    elseif mode == "hold" then
        return not heldCurrent
    end
    return not inCombat
end

local function currentSessionType()
    local types = Enum.DamageMeterSessionType
    if wantOverall() then
        return types.Overall
    end
    return types.Current
end

-- Returns session table, or nil plus a reason ("api" or "off" or "none").
local function getSession()
    if not apiReady() then
        return nil, "api"
    end
    if C_DamageMeter.IsDamageMeterAvailable then
        local ok, available = pcall(C_DamageMeter.IsDamageMeterAvailable)
        if ok and available == false then
            return nil, "off"
        end
    end
    local ok, session = pcall(C_DamageMeter.GetCombatSessionFromType, currentSessionType(), Enum.DamageMeterType.DamageDone)
    if ok and type(session) == "table" then
        return session
    end
    return nil, "none"
end

-- The client normally returns sources highest first. Re-sort only when every
-- amount is plain, since secret values cannot be compared.
local function sortIfPlain(sources)
    for index = 1, #sources do
        local source = sources[index]
        if type(source) ~= "table" or not plainNumber(source.totalAmount) then
            return
        end
    end
    table.sort(sources, function(a, b)
        return a.totalAmount > b.totalAmount
    end)
end

local function validClass(class)
    local colors = _G.RAID_CLASS_COLORS
    return colors ~= nil and colors[class] ~= nil
end

-- True when a source looks like a player. Anything the client hides from us
-- (secret values) gets the benefit of the doubt.
local function isPlayerSource(source)
    local guid = source.sourceGUID
    if type(guid) == "string" and not isSecret(guid) then
        return guid:find("^Player") ~= nil
    end
    local creatureID = source.sourceCreatureID
    if plainNumber(creatureID) and creatureID > 0 then
        return false
    end
    local class = source.classFilename
    if isSecret(class) then
        return true
    end
    -- Players always have a class; NPCs do not.
    return type(class) == "string" and validClass(class)
end

-- Snapshot who is currently in the group so leavers can be dropped from the
-- meter. The client keeps their combat data; we just stop showing them.
local function refreshRoster()
    wipe(groupGuids)
    wipe(groupNames)
    local function addUnit(unit)
        local guid = UnitGUID and UnitGUID(unit)
        if type(guid) == "string" and guid ~= "" and not isSecret(guid) then
            groupGuids[guid] = true
        end
        local name, realm = UnitName and UnitName(unit)
        if type(name) == "string" and name ~= "" and not isSecret(name) then
            groupNames[name] = true
            if type(realm) == "string" and realm ~= "" and not isSecret(realm) then
                groupNames[name .. "-" .. realm] = true
            end
        end
    end
    addUnit("player")
    if IsInRaid and IsInRaid() then
        local count = GetNumGroupMembers and GetNumGroupMembers() or 0
        for index = 1, count do
            addUnit("raid" .. index)
        end
    elseif inGroup() then
        local count = GetNumGroupMembers and GetNumGroupMembers() or 0
        for index = 1, math.max(0, count - 1) do
            addUnit("party" .. index)
        end
    end
end

-- Drop anyone who is no longer in the group. Secret fields stay visible until
-- the client reveals them (same approach as isPlayerSource).
local function isActiveGroupMember(source)
    if source.isLocalPlayer == true then
        return true
    end
    local guid = source.sourceGUID
    if type(guid) == "string" and not isSecret(guid) then
        return groupGuids[guid] == true
    end
    local name = source.name
    if type(name) == "string" and not isSecret(name) then
        if groupNames[name] then
            return true
        end
        local base = name:match("^([^%-]+)")
        return base ~= nil and groupNames[base] == true
    end
    if isSecret(guid) or isSecret(name) or isSecret(source.isLocalPlayer) then
        return true
    end
    return false
end

-- Keep only real players still in the group. The client's list can include
-- non-player sources (for example a dungeon boss) and people who already left.
-- Returns the list plus a max and total computed from it, or nil for those
-- when any amount is secret.
local function playersOnly(sources)
    wipe(filtered)
    local allPlain = true
    local top, sum = 0, 0
    for index = 1, #sources do
        local source = sources[index]
        if type(source) == "table" and isPlayerSource(source) and isActiveGroupMember(source) then
            filtered[#filtered + 1] = source
            if plainNumber(source.totalAmount) then
                sum = sum + source.totalAmount
                if source.totalAmount > top then
                    top = source.totalAmount
                end
            else
                allPlain = false
            end
        end
    end
    if allPlain then
        return filtered, top, sum
    end
    return filtered, nil, nil
end

---------------------------------------------------------------------------
-- History: the overall session is copied into the saved variables before
-- every reset. Only plain values are saved; anything the client still marks
-- as secret is skipped.
---------------------------------------------------------------------------

local function zoneLabel()
    local name
    if IsInInstance and IsInInstance() and GetInstanceInfo then
        name = GetInstanceInfo()
    end
    if type(name) ~= "string" or name == "" then
        name = GetRealZoneText and GetRealZoneText() or nil
    end
    if type(name) ~= "string" or name == "" then
        name = "Unknown"
    end
    return name
end

local function trimHistory()
    local history = ns.db and ns.db.history
    if type(history) ~= "table" then
        return
    end
    local keep = setting("historySize")
    for index = #history, keep + 1, -1 do
        history[index] = nil
    end
    if historyIndex and historyIndex > #history then
        historyIndex = nil
    end
end

local function saveHistory()
    if not ns.db or not apiReady() or setting("historySize") <= 0 then
        return
    end
    local ok, session = pcall(
        C_DamageMeter.GetCombatSessionFromType,
        Enum.DamageMeterSessionType.Overall,
        Enum.DamageMeterType.DamageDone
    )
    if not ok or type(session) ~= "table" or type(session.combatSources) ~= "table" then
        return
    end
    local list, sum = {}, 0
    for index = 1, #session.combatSources do
        local source = session.combatSources[index]
        if type(source) == "table" and isPlayerSource(source) then
            local name = source.name
            local amount = source.totalAmount
            if type(name) == "string" and not isSecret(name) and plainNumber(amount) and amount > 0 then
                local class = source.classFilename
                if isSecret(class) or type(class) ~= "string" then
                    class = nil
                end
                local dps = source.amountPerSecond
                list[#list + 1] = {
                    name = name,
                    classFilename = class,
                    totalAmount = amount,
                    amountPerSecond = plainNumber(dps) and dps or nil,
                }
                sum = sum + amount
            end
        end
    end
    if #list == 0 then
        return
    end
    table.sort(list, function(a, b)
        return a.totalAmount > b.totalAmount
    end)
    local duration = session.durationSeconds
    if type(ns.db.history) ~= "table" then
        ns.db.history = {}
    end
    table.insert(ns.db.history, 1, {
        time = time(),
        label = dataZone or zoneLabel(),
        duration = plainNumber(duration) and duration or nil,
        total = sum,
        rows = list,
    })
    trimHistory()
end

local function historyEntry()
    local history = ns.db and ns.db.history
    if historyIndex and type(history) == "table" then
        return history[historyIndex]
    end
    return nil
end

local function resetData()
    saveHistory()
    if C_DamageMeter and C_DamageMeter.ResetAllCombatSessions then
        pcall(C_DamageMeter.ResetAllCombatSessions)
    end
    heldCurrent = false
    scrollOffset = 0
    historyIndex = nil
    dataZone = nil
end

-- Stable key for the current dungeon: name plus map id when the client has it.
local function dungeonKey()
    if not GetInstanceInfo then
        return nil
    end
    local name, _, _, _, _, _, _, mapID = GetInstanceInfo()
    if type(name) ~= "string" or name == "" then
        return nil
    end
    if plainNumber(mapID) then
        return name .. "#" .. tostring(mapID)
    end
    return name
end

local function isGhostOrDead()
    return UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") and true or false
end

-- Clear the meter once per dungeon entry when the option is on. The zone key is
-- kept while you are dead or a ghost so releasing outside and walking back in
-- does not look like a new run. Leaving alive clears the key. The first
-- observation after load only remembers the zone so a reload mid-run is safe.
local function considerDungeonReset()
    if not IsInInstance then
        return
    end
    local inInstance, instanceType = IsInInstance()
    if not inInstance or instanceType ~= "party" then
        if lastDungeonKey and isGhostOrDead() then
            -- Still on the same run: spirit release / corpse run outside.
            return
        end
        lastDungeonKey = nil
        dungeonWatchReady = true
        return
    end
    local key = dungeonKey()
    if not key then
        return
    end
    if not dungeonWatchReady then
        lastDungeonKey = key
        dungeonWatchReady = true
        return
    end
    if lastDungeonKey == key then
        return
    end
    lastDungeonKey = key
    if enabled() and ns.db.resetOnDungeonEnter then
        resetData()
    end
end

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------

local function spellName(spellID)
    if not spellID then
        return "Unknown"
    end
    if C_Spell and C_Spell.GetSpellName then
        local ok, name = pcall(C_Spell.GetSpellName, spellID)
        if ok and name then
            return name
        end
    end
    if GetSpellInfo then
        local ok, name = pcall(GetSpellInfo, spellID)
        if ok and name then
            return name
        end
    end
    return "Spell " .. tostring(spellID)
end

local function fillTooltip(row)
    GameTooltip:SetText(row.name:GetText() or "Unknown", row.r or 1, row.g or 1, row.b or 1)
    GameTooltip:AddDoubleLine("Damage", row.value:GetText() or "", 0.9, 0.9, 0.9, 1, 1, 1)
    if not (C_DamageMeter and C_DamageMeter.GetCombatSessionSourceFromType) then
        return
    end
    local ok, detail = pcall(
        C_DamageMeter.GetCombatSessionSourceFromType,
        row.sessionType,
        Enum.DamageMeterType.DamageDone,
        row.guid
    )
    local spells = ok and type(detail) == "table" and detail.combatSpells
    if type(spells) ~= "table" then
        return
    end
    sortIfPlain(spells)
    for index = 1, math.min(10, #spells) do
        local spell = spells[index]
        GameTooltip:AddDoubleLine(spellName(spell.spellID), formatAmount(spell.totalAmount), 0.85, 0.85, 0.85, 1, 1, 1)
    end
end

local function showRowTip(row)
    if not row.guid then
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    local ok = pcall(fillTooltip, row)
    if not ok then
        GameTooltip:ClearLines()
        GameTooltip:SetText(row.name:GetText() or "Unknown", 1, 1, 1)
    end
    showTooltipNow()
end

-- Position is stored as the window's top left corner in screen units, so it
-- survives a scale change.
local function savePosition()
    if not panel or not ns.db then
        return
    end
    local left, top = panel:GetLeft(), panel:GetTop()
    if type(left) ~= "number" or type(top) ~= "number" then
        return
    end
    local ratio = panel:GetEffectiveScale() / UIParent:GetEffectiveScale()
    ns.db.point = { x = left * ratio, y = top * ratio }
end

-- While docked above or below Waynotes, the meter matches that window's width.
-- The user's saved width is left alone and restored when the dock ends.
local dockedWidth

local function clearDockedWidth()
    if not dockedWidth then
        return
    end
    dockedWidth = nil
    if panel then
        panel:SetWidth(setting("width"))
    end
end

local function matchGuideWidth(saved, leader)
    if not panel or not saved or not leader then
        return
    end
    local stacked = saved.matchWidth
        or (string.find(saved.point, "TOP", 1, true) and string.find(saved.relPoint, "BOTTOM", 1, true))
        or (string.find(saved.point, "BOTTOM", 1, true) and string.find(saved.relPoint, "TOP", 1, true))
    if not stacked then
        clearDockedWidth()
        return
    end
    local left, right = leader:GetLeft(), leader:GetRight()
    if type(left) ~= "number" or type(right) ~= "number" then
        return
    end
    local leaderScale = leader:GetEffectiveScale()
    local panelScale = panel:GetEffectiveScale()
    if not leaderScale or not panelScale or panelScale == 0 then
        return
    end
    local width = (right - left) * (leaderScale / panelScale)
    if width < 1 then
        return
    end
    if dockedWidth and math.abs(dockedWidth - width) < 0.5 and math.abs((panel:GetWidth() or 0) - width) < 0.5 then
        return
    end
    dockedWidth = width
    panel:SetWidth(width)
end

local function applyPosition()
    if not panel then
        return
    end
    -- Docked to Waynotes: stay anchored to its side (see Dock.lua).
    if ns.dockHandle and ns.dockHandle.Apply() then
        return
    end
    local scale = panel:GetScale()
    if type(scale) ~= "number" or scale <= 0 then
        scale = 1
    end
    panel:ClearAllPoints()
    local saved = ns.db and ns.db.point
    if type(saved) == "table" and type(saved.x) == "number" and type(saved.y) == "number" then
        panel:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", saved.x / scale, saved.y / scale)
    else
        panel:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -30 / scale, 220 / scale)
    end
end

-- Docking with Waynotes (see Dock.lua). Dropping the meter near the side of
-- the Waynotes tracker anchors it there, so it moves and follows the tracker
-- when the tracker resizes. Waynotes docks to the meter the same way. Docked
-- above or below the guide, the meter also matches the guide's width.
ns.dockHandle = ns.Dock and ns.Dock.Register({
    name = "DMGMeter",
    mode = "native",
    getFrame = function()
        return panel
    end,
    getDB = function()
        return ns.db
    end,
    persist = savePosition,
    fallback = function()
        applyPosition()
    end,
    onApply = matchGuideWidth,
    onRelease = clearDockedWidth,
})

-- Dragging works from the title bar, the empty text and every row.
local function makeDraggable(frame)
    frame:RegisterForDrag("LeftButton")
    frame:HookScript("OnDragStart", function()
        if panel and not (ns.db and ns.db.locked) then
            panel.moving = true
            if ns.dockHandle then
                ns.dockHandle.Release()
            end
            panel:StartMoving()
        end
    end)
    frame:HookScript("OnDragStop", function()
        if panel and panel.moving then
            panel.moving = nil
            panel:StopMovingOrSizing()
            if ns.dockHandle then
                ns.dockHandle.Snap()
            end
            savePosition()
        end
    end)
end

-- Places the value columns and the name according to which columns are on.
-- The percent column also gives its space back when the client hides the
-- numbers it needs (row.pctAvailable is false).
local function applyColumns(row)
    local pctOn = setting("showPercent") and row.pctAvailable ~= false
    local dpsOn = setting("showDps")
    local valueOn = setting("showValue")
    local iconsOn = setting("showIcons")
    local key = (pctOn and 1 or 0) + (dpsOn and 2 or 0) + (valueOn and 4 or 0) + (iconsOn and 8 or 0)
    if row.columnKey == key then
        return
    end
    row.columnKey = key

    row.pct:SetShown(pctOn)
    row.dps:SetShown(dpsOn)
    row.value:SetShown(valueOn)
    row.pct:SetWidth(pctOn and PCT_W or 1)
    row.dps:SetWidth(dpsOn and DPS_W or 1)
    row.value:SetWidth(valueOn and VALUE_W or 1)

    row.pct:ClearAllPoints()
    row.pct:SetPoint("RIGHT", row.overlay, "RIGHT", -4, 0)
    row.dps:ClearAllPoints()
    row.dps:SetPoint("RIGHT", row.pct, "LEFT", pctOn and -4 or 0, 0)
    row.value:ClearAllPoints()
    row.value:SetPoint("RIGHT", row.dps, "LEFT", dpsOn and -4 or 0, 0)

    row.name:ClearAllPoints()
    if iconsOn then
        row.name:SetPoint("LEFT", row.icon, "RIGHT", ICON_BORDER + 4, 0)
    else
        row.name:SetPoint("LEFT", row.overlay, "LEFT", 6, 0)
    end
    row.name:SetPoint("RIGHT", row.value, "LEFT", valueOn and -6 or 0, 0)
end

-- Re-apply the current size, font, and colors to an existing row.
local function layoutRow(row, index)
    local top = ROWTOP + (index - 1) * (ROW + SPACING)
    row:SetHeight(ROW)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", panel, "TOPLEFT", PADX, -top)
    row:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PADX, -top)
    row.icon:SetSize(ICON_SIZE, ICON_SIZE)
    row.icon:ClearAllPoints()
    row.icon:SetPoint("LEFT", row.overlay, "LEFT", ICON_BORDER + 1, 0)
    for _, stamp in ipairs(row.outline) do
        stamp:SetSize(ICON_SIZE, ICON_SIZE)
    end
    local r, g, b = colorOf("textColor")
    for _, fs in ipairs({ row.pct, row.dps, row.value, row.name }) do
        applyFont(fs, FONT_SIZE)
        fs:SetTextColor(r, g, b)
    end
    row.columnKey = nil
    applyColumns(row)
end

local function acquireRow(index)
    local row = rows[index]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, panel)
    row:SetHeight(ROW)
    row:EnableMouse(true)
    row:EnableMouseWheel(true)
    row:RegisterForClicks("RightButtonUp")

    local flat = ns.barTextures[1].path
    row.back = row:CreateTexture(nil, "BACKGROUND")
    row.back:SetPoint("TOPLEFT", 0, 0)
    row.back:SetPoint("BOTTOMRIGHT", 0, 0)
    row.back:SetTexture(flat)

    row.bar = CreateFrame("StatusBar", nil, row)
    row.bar:SetPoint("TOPLEFT", 0, 0)
    row.bar:SetPoint("BOTTOMRIGHT", 0, 0)
    row.bar:SetStatusBarTexture(flat)
    row.barTexture = flat
    row.bar:SetMinMaxValues(0, 1)
    row.bar:SetValue(0)
    row.bar:SetFrameLevel(row:GetFrameLevel() + 1)

    local overlay = CreateFrame("Frame", nil, row)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(row:GetFrameLevel() + 2)
    row.overlay = overlay

    row.icon = overlay:CreateTexture(nil, "OVERLAY")
    row.icon:SetSize(ICON_SIZE, ICON_SIZE)
    row.icon:SetPoint("LEFT", ICON_BORDER + 1, 0)
    row.icon:SetTexture(ICON_TEXTURE)

    -- Black outline that follows the icon's own shape: black copies of the
    -- icon stamped around it in eight directions, drawn behind the real one.
    row.outline = {}
    local d = ICON_BORDER
    local offsets = { { -d, 0 }, { d, 0 }, { 0, -d }, { 0, d }, { -d, -d }, { d, -d }, { -d, d }, { d, d } }
    for index, offset in ipairs(offsets) do
        local stamp = overlay:CreateTexture(nil, "ARTWORK")
        stamp:SetSize(ICON_SIZE, ICON_SIZE)
        stamp:SetPoint("CENTER", row.icon, "CENTER", offset[1], offset[2])
        stamp:SetTexture(ICON_TEXTURE)
        stamp:SetVertexColor(0, 0, 0, 1)
        row.outline[index] = stamp
    end

    row.pct = makeText(overlay, FONT_SIZE)
    row.pct:SetJustifyH("RIGHT")

    row.dps = makeText(overlay, FONT_SIZE)
    row.dps:SetJustifyH("RIGHT")

    row.value = makeText(overlay, FONT_SIZE)
    row.value:SetJustifyH("RIGHT")

    row.name = makeText(overlay, FONT_SIZE)
    row.name:SetJustifyH("LEFT")
    if row.name.SetWordWrap then
        row.name:SetWordWrap(false)
    end
    if row.name.SetMaxLines then
        row.name:SetMaxLines(1)
    end

    row:SetScript("OnEnter", showRowTip)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    row:SetScript("OnClick", function(_, button)
        if button == "RightButton" and ns.OpenOptions then
            ns.OpenOptions()
        end
    end)
    row:SetScript("OnMouseWheel", function(_, delta)
        ns.Scroll(delta)
    end)
    makeDraggable(row)

    rows[index] = row
    layoutRow(row, index)
    return row
end

local function paintRow(row, source, maxAmount, total, sessionType)
    local class = source.classFilename
    if isSecret(class) or type(class) ~= "string" then
        class = nil
    end
    local r, g, b = classColor(class)
    row.r, row.g, row.b = r, g, b
    row.guid = source.sourceGUID
    row.sessionType = sessionType

    local coords = class and ((_G.CLASS_ICON_TCOORDS and _G.CLASS_ICON_TCOORDS[class]) or FALLBACK_COORDS[class])
    if coords and setting("showIcons") then
        row.icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
        row.icon:Show()
        for _, stamp in ipairs(row.outline) do
            stamp:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
            stamp:Show()
        end
    else
        row.icon:Hide()
        for _, stamp in ipairs(row.outline) do
            stamp:Hide()
        end
    end

    local shadeR, shadeG, shadeB
    if setting("classColors") then
        shadeR, shadeG, shadeB = r * BAR_DARKEN, g * BAR_DARKEN, b * BAR_DARKEN
    else
        shadeR, shadeG, shadeB = colorOf("barColor")
    end
    local texture = barTexturePath()
    if row.barTexture ~= texture then
        row.barTexture = texture
        row.bar:SetStatusBarTexture(texture)
    end
    row.back:SetVertexColor(shadeR, shadeG, shadeB, setting("rowBackground"))
    row.bar:SetStatusBarColor(shadeR, shadeG, shadeB, setting("barOpacity"))

    if setting("classColorNames") then
        row.name:SetTextColor(r, g, b)
    else
        row.name:SetTextColor(colorOf("textColor"))
    end

    if not isSecret(maxAmount) and (type(maxAmount) ~= "number" or maxAmount <= 0) then
        maxAmount = 1
    end
    pcall(row.bar.SetMinMaxValues, row.bar, 0, maxAmount)
    pcall(row.bar.SetValue, row.bar, source.totalAmount or 0)

    local okName = source.name ~= nil and pcall(row.name.SetText, row.name, source.name)
    if not okName then
        row.name:SetText("Unknown")
    end
    row.value:SetText(formatAmount(source.totalAmount))
    row.dps:SetText(formatAmount(source.amountPerSecond, true))

    local showPct = plainNumber(total) and plainNumber(source.totalAmount) and total > 0
    if showPct then
        row.pct:SetText(string.format("%d%%", math.floor(source.totalAmount / total * 100 + 0.5)))
    else
        row.pct:SetText("")
    end
    -- Percent needs plain numbers. When it is unavailable, give its column
    -- back instead of leaving a blank gap.
    row.pctAvailable = showPct and true or false
    applyColumns(row)
    row:Show()
end

local function drawRows()
    if not panel or not panel:IsShown() then
        return
    end
    refreshRoster()
    local entry = historyEntry()
    local session, why
    if entry then
        -- A saved session: already filtered and sorted when it was saved.
        session = {
            combatSources = entry.rows,
            maxAmount = entry.rows[1] and entry.rows[1].totalAmount,
            totalAmount = entry.total,
            durationSeconds = entry.duration,
        }
    else
        session, why = getSession()
    end
    local sources = session and session.combatSources
    local maxAmount = session and session.maxAmount
    local total = session and session.totalAmount
    if type(sources) ~= "table" then
        sources = EMPTY
    elseif entry then
        sourceCount = #sources
    else
        local top, sum
        sources, top, sum = playersOnly(sources)
        sortIfPlain(sources)
        if top and sum then
            maxAmount, total = top, sum
        end
    end
    local count = #sources
    sourceCount = count

    local maxOffset = math.max(0, count - MAX_ROWS)
    if scrollOffset > maxOffset then
        scrollOffset = maxOffset
    end

    if count > 0 and not entry then
        dataZone = zoneLabel()
    end

    local sessionType = (not entry and apiReady()) and currentSessionType() or nil
    local shown = math.min(MAX_ROWS, count)
    for index = 1, math.max(MAX_ROWS, #rows) do
        local source = sources[scrollOffset + index]
        if index <= shown and index <= MAX_ROWS and type(source) == "table" then
            paintRow(acquireRow(index), source, maxAmount, total, sessionType)
        elseif rows[index] then
            rows[index].guid = nil
            rows[index]:Hide()
        end
    end

    if count == 0 then
        if why == "api" then
            emptyText:SetText("Damage data is not available on this client.")
        elseif why == "off" then
            emptyText:SetText("Turn on the built-in damage meter to collect data.")
        else
            emptyText:SetText("No damage recorded yet.")
        end
        emptyText:Show()
    else
        emptyText:Hide()
    end

    local visible = math.max(1, shown)
    panel:SetHeight(ROWTOP + (visible * ROW) + ((visible - 1) * SPACING) + PADX)

    local label = wantOverall() and "Overall" or "Current"
    local duration = session and session.durationSeconds
    local prefix = "Damage: " .. label
    if entry then
        prefix = string.format("Past %d: %s", historyIndex, tostring(entry.label))
    end
    if plainNumber(duration) and setting("showTimer") then
        titleText:SetText(string.format("%s  %s", prefix, clock(duration)))
    else
        titleText:SetText(prefix)
    end
end

function ns.Scroll(delta)
    local maxOffset = math.max(0, sourceCount - MAX_ROWS)
    local nextOffset = scrollOffset - delta
    if nextOffset < 0 then
        nextOffset = 0
    elseif nextOffset > maxOffset then
        nextOffset = maxOffset
    end
    if nextOffset ~= scrollOffset then
        scrollOffset = nextOffset
        drawRows()
    end
end

local function paintHeader()
    titleText:SetTextColor(colorOf("titleColor"))
    resetButton.text:SetTextColor(DETAIL_R, DETAIL_G, DETAIL_B)
    emptyText:SetTextColor(DETAIL_R, DETAIL_G, DETAIL_B)
    applyFont(titleText, FONT_SIZE)
    applyFont(resetButton.text, math.max(8, FONT_SIZE - 1))
    applyFont(emptyText, FONT_SIZE)
end

-- Draws the window shape: an optional rounded border, the rounded background
-- inside it, and the darkened header strip across the top.
local function stylePanel()
    if not panel or not skin then
        return
    end
    panel:SetWidth(dockedWidth or setting("width"))
    panel:SetScale(setting("scale"))

    borderBox:SetEnabled(INSET > 0)
    borderBox:Layout(0, 0, 0, 0, RADIUS, INSET)
    local br, bg, bb = colorOf("borderColor")
    borderBox:SetColor(br, bg, bb, setting("borderOpacity"))

    backgroundBox:Layout(INSET, INSET, INSET, INSET, INNER_R)
    local r, g, b = colorOf("backgroundColor")
    backgroundBox:SetColor(r, g, b, setting("background"))

    headerBox:SetEnabled(SHOW_HEADER)
    headerBox:Layout(INSET, INSET, INSET, 0, math.min(INNER_R, HDR_BG), HDR_BG)
    local hr, hg, hb = colorOf("headerColor")
    headerBox:SetColor(hr, hg, hb, setting("headerOpacity"))
end

-- Apply new layout and style values to a panel that already exists.
local function relayout()
    if not panel then
        return
    end
    stylePanel()

    headerBar:SetShown(SHOW_HEADER)
    headerBar:ClearAllPoints()
    headerBar:SetPoint("TOPLEFT", panel, "TOPLEFT", PADX, -(INSET + 2))
    headerBar:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PADX, -(INSET + 2))
    headerBar:SetHeight(math.max(1, HEADER))

    local showReset = setting("showReset")
    resetButton:SetShown(showReset)
    resetButton:SetSize(math.ceil(FONT_SIZE * 3.7), math.max(1, HEADER))
    titleButton:ClearAllPoints()
    titleButton:SetPoint("TOPLEFT", headerBar, "TOPLEFT", 0, 0)
    if showReset then
        titleButton:SetPoint("BOTTOMRIGHT", resetButton, "BOTTOMLEFT", -4, 0)
    else
        titleButton:SetPoint("BOTTOMRIGHT", headerBar, "BOTTOMRIGHT", 0, 0)
    end

    emptyText:ClearAllPoints()
    emptyText:SetPoint("TOPLEFT", panel, "TOPLEFT", PADX + 4, -ROWTOP)
    emptyText:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -(PADX + 4), -ROWTOP)
    emptyText:SetHeight(ROW)
    for index, row in pairs(rows) do
        layoutRow(row, index)
    end
    paintHeader()
end

local function ensurePanel()
    if panel then
        return panel
    end

    panel = CreateFrame("Frame", "DMGMeter", UIParent)
    panel:SetSize(setting("width"), ROWTOP + ROW + PADX)
    -- The meter shares the MEDIUM strata with the default HUD and the game's
    -- windows (bags, character, map). A raised frame level puts it in front of
    -- the HUD, but it is not a "toplevel" frame, so it never raises itself.
    -- When the user opens or clicks a window, the game raises that window
    -- above every other frame in the strata, which includes this meter.
    panel:SetFrameStrata("MEDIUM")
    panel:SetFrameLevel(50)
    panel:SetToplevel(false)
    panel:SetMovable(true)
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    panel:EnableMouseWheel(true)
    panel:Hide()

    -- The window shape lives in one frame so its pieces layer in a fixed
    -- order (border, background, header) underneath the rows.
    skin = CreateFrame("Frame", nil, panel)
    skin:SetAllPoints()
    skin:SetFrameLevel(panel:GetFrameLevel())
    borderBox = ns.CreateBox(skin, "BACKGROUND", -8, "ring")
    backgroundBox = ns.CreateBox(skin, "BACKGROUND", -7, "fill")
    headerBox = ns.CreateBox(skin, "BACKGROUND", -6, "top")
    panel:SetScale(setting("scale"))
    applyPosition()

    headerBar = CreateFrame("Frame", nil, panel)
    headerBar:SetHeight(math.max(1, HEADER))
    headerBar:SetPoint("TOPLEFT", panel, "TOPLEFT", PADX, -(INSET + 2))
    headerBar:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PADX, -(INSET + 2))

    resetButton = CreateFrame("Button", nil, headerBar)
    resetButton:SetSize(math.ceil(FONT_SIZE * 3.7), math.max(1, HEADER))
    resetButton:SetPoint("RIGHT", 0, 0)
    resetButton.text = makeText(resetButton, math.max(8, FONT_SIZE - 1))
    resetButton.text:SetAllPoints()
    resetButton.text:SetJustifyH("RIGHT")
    resetButton.text:SetText("Reset")
    resetButton:SetScript("OnClick", function()
        resetData()
        drawRows()
    end)
    resetButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Reset damage meter", 1, 1, 1)
        GameTooltip:AddLine("Clears the current and overall damage data.", 0.9, 0.9, 0.9, true)
        showTooltipNow()
    end)
    resetButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    titleButton = CreateFrame("Button", nil, headerBar)
    titleButton:SetPoint("TOPLEFT", 0, 0)
    titleButton:SetPoint("BOTTOMRIGHT", resetButton, "BOTTOMLEFT", -4, 0)
    titleButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    titleText = makeText(titleButton, FONT_SIZE)
    titleText:SetAllPoints()
    titleText:SetJustifyH("LEFT")
    titleText:SetText("Damage")
    titleButton:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            if ns.OpenOptions then
                ns.OpenOptions()
            end
            return
        end
        if IsShiftKeyDown() then
            -- Shift-click steps through the saved sessions, then back to live.
            local count = #(ns.db.history or EMPTY)
            if count == 0 then
                ns.Say("No saved sessions yet. A session is saved each time the meter resets.")
                return
            end
            historyIndex = (historyIndex or 0) + 1
            if historyIndex > count then
                historyIndex = nil
            end
            scrollOffset = 0
            drawRows()
            return
        end
        if historyIndex then
            historyIndex = nil
            scrollOffset = 0
            drawRows()
            return
        end
        -- Manual switch holds until combat starts or ends.
        manualOverall = not wantOverall()
        scrollOffset = 0
        drawRows()
    end)
    titleButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("DMG", 1, 1, 1)
        GameTooltip:AddLine("Click to switch between the current fight and the overall total.", 0.9, 0.9, 0.9, true)
        GameTooltip:AddLine("Shift-click to browse saved past sessions.", 0.9, 0.9, 0.9, true)
        GameTooltip:AddLine("Drag to move. Right-click for options.", 0.9, 0.9, 0.9, true)
        GameTooltip:AddLine("Mouse wheel scrolls. Hover a row for a spell breakdown.", 0.9, 0.9, 0.9, true)
        showTooltipNow()
    end)
    titleButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    makeDraggable(titleButton)
    makeDraggable(panel)

    -- A frame of its own keeps this text above the window shape.
    local emptyLayer = CreateFrame("Frame", nil, panel)
    emptyLayer:SetAllPoints()
    emptyLayer:SetFrameLevel(panel:GetFrameLevel() + 3)
    emptyText = makeText(emptyLayer, FONT_SIZE)
    emptyText:SetPoint("TOPLEFT", panel, "TOPLEFT", PADX + 4, -ROWTOP)
    emptyText:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -(PADX + 4), -ROWTOP)
    emptyText:SetHeight(ROW)
    emptyText:SetJustifyH("LEFT")
    emptyText:SetJustifyV("MIDDLE")
    emptyText:SetText("No damage recorded yet.")

    panel:SetScript("OnMouseWheel", function(_, delta)
        ns.Scroll(delta)
    end)
    panel:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" and ns.OpenOptions then
            ns.OpenOptions()
        end
    end)

    paintHeader()
    return panel
end

-- The meter has its own visibility settings (idle and combat). `instant`
-- skips the smooth fade.
local function fadeTarget()
    local db = ns.db or ns.defaults
    local target = 1
    if db.fadeUnlessHover and not (panel and panel:IsShown() and panel:IsMouseOver()) then
        target = db.idleAlpha or 0.4
    end
    if db.fadeInCombat and UnitAffectingCombat and UnitAffectingCombat("player") then
        target = math.min(target, db.combatAlpha or 0.3)
    end
    -- Keep it fully visible while the options are open so changes can be seen.
    if ns.OptionsShown and ns.OptionsShown() then
        target = 1
    end
    return target
end

local function updateFade(dt, instant)
    if not panel then
        return
    end
    local target = fadeTarget()
    if instant or type(dt) ~= "number" then
        fadeAlpha = target
    else
        fadeAlpha = fadeAlpha + (target - fadeAlpha) * math.min(1, dt * 10)
        if math.abs(fadeAlpha - target) < 0.01 then
            fadeAlpha = target
        end
    end
    if math.abs((panel:GetAlpha() or 1) - fadeAlpha) > 0.005 then
        panel:SetAlpha(fadeAlpha)
    end
end

local function safe(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok and not reported then
        reported = true
        DEFAULT_CHAT_FRAME:AddMessage("|cffff8080DMG:|r " .. tostring(err))
    end
end

-- Show only when enabled, and while grouped when "only in a group" is on.
-- The options window forces it open so the settings can be previewed.
local function wantShown()
    if not enabled() then
        return false
    end
    if ns.OptionsShown and ns.OptionsShown() then
        return true
    end
    return not ns.db.groupOnly or inGroup()
end

local tickElapsed = 0

local function onUpdate(_, elapsed)
    safe(updateFade, elapsed)
    tickElapsed = tickElapsed + elapsed
    if tickElapsed < 0.5 then
        return
    end
    tickElapsed = 0
    -- Show or hide as the group state changes (the "only in a group" option).
    local shown = panel and panel:IsShown() or false
    if wantShown() ~= shown then
        ns.Refresh(true)
        return
    end
    if shown then
        safe(drawRows)
    end
end

local function setRunning(on)
    if on == running then
        return
    end
    running = on
    if on then
        tickElapsed = 1
        inCombat = UnitAffectingCombat and UnitAffectingCombat("player") and true or false
        heldCurrent = inCombat
        manualOverall = nil
        refreshRoster()
        considerDungeonReset()
        driver:RegisterEvent("PLAYER_REGEN_DISABLED")
        driver:RegisterEvent("PLAYER_REGEN_ENABLED")
        driver:RegisterEvent("GROUP_ROSTER_UPDATE")
        driver:RegisterEvent("PLAYER_ENTERING_WORLD")
        driver:RegisterEvent("ZONE_CHANGED_NEW_AREA")
        -- Keystone runs also reset when the key actually starts. Not every
        -- client has this event.
        pcall(driver.RegisterEvent, driver, "CHALLENGE_MODE_START")
        driver:SetScript("OnEvent", function(_, event)
            if event == "CHALLENGE_MODE_START" then
                if ns.db.resetOnDungeonEnter then
                    resetData()
                end
                safe(drawRows)
                return
            end
            if event == "GROUP_ROSTER_UPDATE" then
                refreshRoster()
                scrollOffset = 0
                safe(drawRows)
                return
            end
            if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
                considerDungeonReset()
                safe(drawRows)
                return
            end
            inCombat = event == "PLAYER_REGEN_DISABLED"
            if inCombat then
                heldCurrent = true
                historyIndex = nil -- a new fight goes back to live data
            end
            -- A manual switch only lasts until the next combat change.
            manualOverall = nil
            scrollOffset = 0
            safe(drawRows)
        end)
        driver:SetScript("OnUpdate", onUpdate)
    else
        driver:UnregisterAllEvents()
        driver:SetScript("OnEvent", nil)
        driver:SetScript("OnUpdate", nil)
    end
end

-- Called when the view setting changes so a stale click override is dropped.
local function resetView()
    manualOverall = nil
    scrollOffset = 0
    if inCombat then
        heldCurrent = true
    end
end

function ns.Refresh(force)
    if not enabled() then
        setRunning(false)
        if panel then
            panel:Hide()
        end
        return
    end
    setRunning(true)

    if not wantShown() then
        if panel then
            panel:Hide()
        end
        return
    end

    readMetrics()
    ensurePanel()
    relayout()
    panel:Show()
    safe(drawRows)
    updateFade(0, true)
end

function ns.ResetData()
    resetData()
    drawRows()
end

-- /dmg history lists the saved sessions. With a number it shows that
-- session on the meter, and "clear" deletes them all.
function ns.History(arg)
    local history = ns.db and ns.db.history
    if type(history) ~= "table" then
        return
    end
    arg = strlower(strtrim(arg or ""))
    if arg == "clear" then
        wipe(history)
        historyIndex = nil
        ns.Say("History cleared.")
        drawRows()
        return
    end
    local number = tonumber(arg)
    if number then
        if history[number] then
            historyIndex = number
            scrollOffset = 0
            drawRows()
        else
            ns.Say("No saved session " .. number .. ".")
        end
        return
    end
    if #history == 0 then
        ns.Say("No saved sessions yet. A session is saved each time the meter resets.")
        return
    end
    for index, entry in ipairs(history) do
        local top = entry.rows and entry.rows[1]
        local length = entry.duration and ("  " .. clock(entry.duration)) or ""
        ns.Say(string.format(
            "%d. %s  %s%s  total %s%s",
            index,
            date("%m/%d %H:%M", entry.time or 0),
            tostring(entry.label),
            length,
            shortNumber(entry.total or 0),
            top and ("  top: " .. top.name .. " " .. shortNumber(top.totalAmount)) or ""
        ))
    end
    ns.Say("Use /dmg history <number> to view one, or shift-click the meter title.")
end

ns.OnChange(function(key)
    if key == "view" then
        resetView()
    end
    if key == "historySize" or key == nil then
        trimHistory()
    end
    if key == "point" or key == nil or key == "scale" then
        -- A scale change keeps the top left corner where it is on screen.
        if key == "scale" and panel then
            savePosition()
            panel:SetScale(ns.db.scale or 1)
        end
        if key == nil and panel then
            panel:SetScale(ns.db.scale or 1)
        end
        applyPosition()
    end
    ns.Refresh(true)
end)

function ns.OnLoaded()
    ns.Refresh(true)
end

-- /dmg debug prints the raw fields of every source the client returns, so
-- filtering problems can be diagnosed. Secret values print as "secret".
function ns.Debug()
    local session, why = getSession()
    if not session then
        ns.Say("no session (" .. tostring(why) .. ")")
        return
    end
    local sources = session.combatSources
    if type(sources) ~= "table" then
        ns.Say("no sources")
        return
    end
    local function show(value)
        if isSecret(value) then
            return "secret"
        end
        return tostring(value)
    end
    for index = 1, #sources do
        local source = sources[index]
        print(string.format(
            "%d: name=%s guid=%s creature=%s class=%s player=%s",
            index,
            show(source.name),
            show(source.sourceGUID),
            show(source.sourceCreatureID),
            show(source.classFilename),
            tostring(isPlayerSource(source))
        ))
    end
end
