local _, ns = ...

-- Standalone options window. Open it with /dmg or right-click the meter.
-- Settings are grouped in tabs: General, Appearance, Rows, and Text.

local WIDTH = 560
local COLUMN_W = 240
local LEFT_X = 16
local RIGHT_X = 300
local PAGE_TOP = -84
local PAGE_H = 336

local frame
local controls = {}
local pages = {}
local tabs = {}
local sliderCount = 0
local checkCount = 0
local radioCount = 0

local function showTip(owner, title, text)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title, 1, 1, 1)
    if text then
        GameTooltip:AddLine(text, 0.9, 0.9, 0.9, true)
    end
    GameTooltip:Show()
end

local function setEnabled(control, on)
    if control.SetEnabled then
        control:SetEnabled(on)
    elseif on then
        control:Enable()
    else
        control:Disable()
    end
end

-- dependsOn is a setting name (the control is active while it is on) or a
-- function returning true while the control should be active.
local function isActive(dependsOn)
    if dependsOn == nil then
        return true
    end
    if type(dependsOn) == "function" then
        return dependsOn() and true or false
    end
    return ns.db[dependsOn] and true or false
end

local function createLabel(parent, text, x, y)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("TOPLEFT", x, y)
    label:SetText(text)
    return label
end

local function createCheck(parent, text, tip, key, x, y, dependsOn)
    checkCount = checkCount + 1
    local name = "DMGCheck" .. checkCount
    local box = CreateFrame("CheckButton", name, parent, "UICheckButtonTemplate")
    box:SetPoint("TOPLEFT", x, y)
    local fs = _G[name .. "Text"]
    if fs then
        fs:SetFontObject(GameFontHighlight)
        fs:SetText(text)
    end
    box:SetScript("OnClick", function(self)
        ns.Set(key, self:GetChecked() and true or false)
    end)
    box:SetScript("OnEnter", function(self)
        showTip(self, text, tip)
    end)
    box:SetScript("OnLeave", GameTooltip_Hide)
    function box:Refresh()
        self:SetChecked(ns.db[key] and true or false)
        local on = isActive(dependsOn)
        setEnabled(self, on)
        self:SetAlpha(on and 1 or 0.45)
    end
    controls[#controls + 1] = box
    return box
end

local function createSlider(parent, text, tip, key, x, y, kind, dependsOn)
    sliderCount = sliderCount + 1
    local range = ns.ranges[key]
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(COLUMN_W, 40)
    holder:SetPoint("TOPLEFT", x, y)

    local label = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("TOPLEFT", 0, 0)
    label:SetText(text)

    local valueText = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    valueText:SetPoint("TOPRIGHT", 0, 0)

    local slider = CreateFrame("Slider", "DMGSlider" .. sliderCount, holder, "UISliderTemplate")
    slider:SetPoint("TOPLEFT", 4, -20)
    slider:SetPoint("TOPRIGHT", -4, -20)
    slider:SetHeight(16)
    slider:SetMinMaxValues(range.min, range.max)
    slider:SetValueStep(range.step)
    if slider.SetObeyStepOnDrag then
        slider:SetObeyStepOnDrag(true)
    end
    for _, piece in ipairs({ "Low", "High", "Text" }) do
        local fs = _G[slider:GetName() .. piece]
        if fs then
            fs:Hide()
        end
    end

    local suppress = false

    local function showValue(value)
        if kind == "percent" then
            valueText:SetText(string.format("%d%%", math.floor(value * 100 + 0.5)))
        elseif kind == "scale" then
            valueText:SetText(string.format("%.2f", value))
        else
            valueText:SetText(string.format("%d", math.floor(value + 0.5)))
        end
    end

    slider:SetScript("OnValueChanged", function(_, value)
        local snapped = tonumber(string.format("%.3f", math.floor(value / range.step + 0.5) * range.step))
        showValue(snapped)
        if suppress or not ns.db then
            return
        end
        ns.Set(key, snapped)
    end)
    slider:SetScript("OnEnter", function(self)
        showTip(self, text, tip)
    end)
    slider:SetScript("OnLeave", GameTooltip_Hide)

    function holder:Refresh()
        local value = ns.Get(key)
        suppress = true
        slider:SetValue(value)
        suppress = false
        showValue(value)
        local on = isActive(dependsOn)
        setEnabled(slider, on)
        holder:SetAlpha(on and 1 or 0.45)
    end

    controls[#controls + 1] = holder
    return holder
end

-- Opens the client's color picker for a color and calls onChange(r, g, b)
-- while it is being adjusted. Works with both the old and new picker APIs.
local function pickColor(r, g, b, onChange)
    local picker = ColorPickerFrame
    if not picker then
        return
    end
    local function current()
        return picker:GetColorRGB()
    end
    if picker.SetupColorPickerAndShow then
        picker:SetupColorPickerAndShow({
            r = r,
            g = g,
            b = b,
            hasOpacity = false,
            swatchFunc = function()
                onChange(current())
            end,
            cancelFunc = function()
                onChange(r, g, b)
            end,
        })
    else
        picker.hasOpacity = false
        picker.opacity = 1
        picker.previousValues = { r = r, g = g, b = b }
        picker.func = function()
            onChange(current())
        end
        picker.opacityFunc = nil
        picker.cancelFunc = function()
            onChange(r, g, b)
        end
        picker:SetColorRGB(r, g, b)
        picker:Hide()
        picker:Show()
    end
end

local function createColor(parent, text, tip, key, x, y, dependsOn)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(COLUMN_W, 24)
    holder:SetPoint("TOPLEFT", x, y)

    local swatch = CreateFrame("Button", nil, holder)
    swatch:SetSize(28, 18)
    swatch:SetPoint("LEFT", 4, 0)
    local edge = swatch:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints()
    edge:SetColorTexture(0.7, 0.7, 0.7, 1)
    local fill = swatch:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", -1, 1)
    fill:SetColorTexture(1, 1, 1, 1)

    local label = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", swatch, "RIGHT", 8, 0)
    label:SetText(text)

    swatch:SetScript("OnClick", function()
        local color = ns.Get(key)
        pickColor(color[1], color[2], color[3], function(r, g, b)
            ns.Set(key, { r, g, b })
        end)
    end)
    swatch:SetScript("OnEnter", function(self)
        showTip(self, text, tip)
    end)
    swatch:SetScript("OnLeave", GameTooltip_Hide)

    function holder:Refresh()
        local color = ns.Get(key)
        fill:SetColorTexture(color[1], color[2], color[3], 1)
        local on = isActive(dependsOn)
        setEnabled(swatch, on)
        holder:SetAlpha(on and 1 or 0.45)
    end

    controls[#controls + 1] = holder
    return holder
end

-- A dropdown: a button that opens a short list of choices. One menu is shared
-- by every dropdown.
local menu
local catcher
local menuEntries = {}

local function closeMenu()
    if menu then
        menu:Hide()
        catcher:Hide()
    end
end

local function buildMenu()
    catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:SetFrameLevel(1)
    catcher:Hide()
    catcher:SetScript("OnClick", closeMenu)

    menu = CreateFrame("Frame", "DMGChoiceMenu", UIParent, "BackdropTemplate")
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetFrameLevel(10)
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    menu:SetBackdrop({
        bgFile = "Interface\\BUTTONS\\WHITE8X8",
        edgeFile = "Interface\\BUTTONS\\WHITE8X8",
        edgeSize = 1,
    })
    menu:SetBackdropColor(0.08, 0.08, 0.1, 0.98)
    menu:SetBackdropBorderColor(0.4, 0.4, 0.45, 1)
    menu:Hide()
end

local function openMenu(owner, list, current, onPick)
    if not menu then
        buildMenu()
    end
    if menu:IsShown() and menu.owner == owner then
        closeMenu()
        return
    end
    menu.owner = owner
    local width = owner:GetWidth()
    for index, info in ipairs(list) do
        local entry = menuEntries[index]
        if not entry then
            entry = CreateFrame("Button", nil, menu)
            entry:SetHeight(20)
            entry.text = entry:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            entry.text:SetPoint("LEFT", 8, 0)
            entry.text:SetPoint("RIGHT", -8, 0)
            entry.text:SetJustifyH("LEFT")
            local highlight = entry:CreateTexture(nil, "HIGHLIGHT")
            highlight:SetAllPoints()
            highlight:SetColorTexture(1, 1, 1, 0.12)
            menuEntries[index] = entry
        end
        entry:ClearAllPoints()
        entry:SetPoint("TOPLEFT", menu, "TOPLEFT", 2, -(2 + (index - 1) * 20))
        entry:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -2, -(2 + (index - 1) * 20))
        local selected = info.id == current
        entry.text:SetText(info.label)
        if selected then
            entry.text:SetTextColor(1, 0.82, 0)
        else
            entry.text:SetTextColor(1, 1, 1)
        end
        entry:SetScript("OnClick", function()
            closeMenu()
            onPick(info.id)
        end)
        entry:Show()
    end
    for index = #list + 1, #menuEntries do
        menuEntries[index]:Hide()
    end
    menu:SetSize(width, 4 + #list * 20)
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
    catcher:Show()
    menu:Show()
end

local function labelFor(list, id)
    for _, info in ipairs(list) do
        if info.id == id then
            return info.label
        end
    end
    return list[1].label
end

local function createChoice(parent, text, tip, key, x, y, dependsOn)
    local list = ns.choices[key]
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(COLUMN_W, 42)
    holder:SetPoint("TOPLEFT", x, y)

    local label = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("TOPLEFT", 0, 0)
    label:SetText(text)

    local button = CreateFrame("Button", nil, holder, "UIPanelButtonTemplate")
    button:SetSize(COLUMN_W - 8, 22)
    button:SetPoint("TOPLEFT", 4, -18)
    button:SetScript("OnClick", function(self)
        openMenu(self, list, ns.db[key], function(id)
            ns.Set(key, id)
        end)
    end)
    button:SetScript("OnEnter", function(self)
        showTip(self, text, tip)
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)

    function holder:Refresh()
        button:SetText(labelFor(list, ns.db[key]))
        local on = isActive(dependsOn)
        setEnabled(button, on)
        holder:SetAlpha(on and 1 or 0.45)
    end

    controls[#controls + 1] = holder
    return holder
end

local function createViewPicker(parent, x, y)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(COLUMN_W + 30, 18 + #ns.views * 22)
    holder:SetPoint("TOPLEFT", x, y)

    local label = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("TOPLEFT", 0, 0)
    label:SetText("View")

    local radios = {}
    for index, info in ipairs(ns.views) do
        radioCount = radioCount + 1
        local name = "DMGView" .. radioCount
        local radio = CreateFrame("CheckButton", name, holder, "UIRadioButtonTemplate")
        radio:SetPoint("TOPLEFT", 0, -(16 + (index - 1) * 22))
        local fs = _G[name .. "Text"]
        if fs then
            fs:SetFontObject(GameFontHighlightSmall)
            fs:SetText(info.label)
        end
        radio:SetScript("OnClick", function()
            ns.Set("view", info.id)
            holder:Refresh()
        end)
        radio:SetScript("OnEnter", function(self)
            showTip(self, info.label, info.tip)
        end)
        radio:SetScript("OnLeave", GameTooltip_Hide)
        radios[#radios + 1] = { button = radio, id = info.id }
    end

    function holder:Refresh()
        for _, entry in ipairs(radios) do
            entry.button:SetChecked(entry.id == ns.db.view)
        end
    end

    controls[#controls + 1] = holder
    return holder
end

local function createButton(parent, text, width, point, x, y, onClick, tip)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetPoint(point, x, y)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    if tip then
        button:SetScript("OnEnter", function(self)
            showTip(self, text, tip)
        end)
        button:SetScript("OnLeave", GameTooltip_Hide)
    end
    return button
end

local function refreshAll()
    if not frame then
        return
    end
    for _, control in ipairs(controls) do
        control:Refresh()
    end
end

---------------------------------------------------------------------------
-- Tabs
---------------------------------------------------------------------------

local function selectTab(index)
    closeMenu()
    for position, page in ipairs(pages) do
        page:SetShown(position == index)
        local tab = tabs[position]
        if position == index then
            tab.text:SetTextColor(1, 0.82, 0)
            tab.underline:Show()
        else
            tab.text:SetTextColor(0.8, 0.8, 0.8)
            tab.underline:Hide()
        end
    end
    frame.selectedTab = index
end

local function createPage(parent, label)
    local index = #pages + 1
    local page = CreateFrame("Frame", nil, parent)
    page:SetSize(WIDTH, PAGE_H)
    page:SetPoint("TOPLEFT", 0, PAGE_TOP)
    page:Hide()
    pages[index] = page

    local tab = CreateFrame("Button", nil, parent)
    tab:SetSize(96, 24)
    tab:SetPoint("TOPLEFT", 16 + (index - 1) * 100, -56)
    tab.text = tab:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    tab.text:SetPoint("CENTER", 0, 0)
    tab.text:SetText(label)
    tab.underline = tab:CreateTexture(nil, "ARTWORK")
    tab.underline:SetHeight(2)
    tab.underline:SetPoint("BOTTOMLEFT", 0, 0)
    tab.underline:SetPoint("BOTTOMRIGHT", 0, 0)
    tab.underline:SetColorTexture(1, 0.82, 0, 1)
    local hover = tab:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 1, 1, 0.08)
    tab:SetScript("OnClick", function()
        selectTab(index)
    end)
    tabs[index] = tab
    return page
end

---------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------

local function buildGeneral(page)
    local y = -4
    createCheck(page, "Show damage meter", "Turns the meter on or off.", "enabled", LEFT_X, y)
    y = y - 26
    createCheck(page, "Only show in a group", "Hides the meter while you are not in a party or raid, and shows it when you join one.", "groupOnly", LEFT_X, y)
    y = y - 26
    createCheck(page, "Reset on dungeon enter", "Clears the meter when you enter a dungeon so the run starts from a clean slate.", "resetOnDungeonEnter", LEFT_X, y)
    y = y - 26
    createCheck(page, "Lock position", "Stops the meter from being dragged.", "locked", LEFT_X, y)
    y = y - 34
    createViewPicker(page, LEFT_X + 4, y)
    y = y - (18 + #ns.views * 22) - 14
    createSlider(page, "Saved sessions", "How many past sessions to keep when the meter is reset (including the automatic reset on dungeon enter). Shift-click the meter title to browse them. Zero turns history off.", "historySize", LEFT_X, y, "number")

    y = -4
    createSlider(page, "Width", "Width of the meter window.", "width", RIGHT_X, y, "number")
    y = y - 46
    createSlider(page, "Scale", "Overall size of the meter window.", "scale", RIGHT_X, y, "scale")
    y = y - 46
    createSlider(page, "Visible rows", "How many players are shown before you need to scroll.", "maxRows", RIGHT_X, y, "number")
    y = y - 52
    createCheck(page, "Fade unless the cursor is over it", "Dims the meter until you mouse over it.", "fadeUnlessHover", RIGHT_X - 4, y)
    y = y - 28
    createSlider(page, "Idle visibility", "How visible the meter is while the cursor is somewhere else.", "idleAlpha", RIGHT_X, y, "percent", "fadeUnlessHover")
    y = y - 50
    createCheck(page, "Fade while in combat", "Caps the meter's visibility while you are in combat.", "fadeInCombat", RIGHT_X - 4, y)
    y = y - 28
    createSlider(page, "Combat visibility", "Visibility of the meter during combat.", "combatAlpha", RIGHT_X, y, "percent", "fadeInCombat")
end

local function buildAppearance(page)
    createLabel(page, "Style", LEFT_X, -8)
    local x = 70
    for _, preset in ipairs(ns.presets) do
        createButton(page, preset.label, 90, "TOPLEFT", x, -4, function()
            ns.ApplyPreset(preset.id)
        end, preset.tip)
        x = x + 96
    end

    createLabel(page, "Window", LEFT_X, -42)
    local y = -62
    createSlider(page, "Corner radius", "How round the window corners are. Zero is square.", "cornerRadius", LEFT_X, y, "number")
    y = y - 46
    createColor(page, "Background color", "Color behind the rows.", "backgroundColor", LEFT_X, y)
    y = y - 28
    createSlider(page, "Background opacity", "How opaque the window background is.", "background", LEFT_X, y, "percent")
    y = y - 50
    createCheck(page, "Border", "Draws an outline around the window. It follows the corner radius.", "showBorder", LEFT_X - 4, y)
    y = y - 28
    createSlider(page, "Border thickness", "Thickness of the border in pixels. It cannot be thicker than the corner radius.", "borderSize", LEFT_X, y, "number", "showBorder")
    y = y - 46
    createColor(page, "Border color", "Color of the border.", "borderColor", LEFT_X, y, "showBorder")
    y = y - 28
    createSlider(page, "Border opacity", "How opaque the border is.", "borderOpacity", LEFT_X, y, "percent", "showBorder")

    createLabel(page, "Header", RIGHT_X, -42)
    y = -62
    createCheck(page, "Show header", "Shows the title bar with the view name, timer, and reset button. Without it, right-click the meter for options.", "showHeader", RIGHT_X - 4, y)
    y = y - 30
    createColor(page, "Header color", "Color of the header background. Dark colors darken the header.", "headerColor", RIGHT_X, y, "showHeader")
    y = y - 28
    createSlider(page, "Header opacity", "How strongly the header background is drawn over the window.", "headerOpacity", RIGHT_X, y, "percent", "showHeader")
    y = y - 50
    createColor(page, "Title color", "Color of the title text.", "titleColor", RIGHT_X, y, "showHeader")
    y = y - 30
    createCheck(page, "Show fight timer", "Adds the fight length to the title.", "showTimer", RIGHT_X - 4, y, "showHeader")
    y = y - 26
    createCheck(page, "Show reset button", "Shows the Reset button in the header.", "showReset", RIGHT_X - 4, y, "showHeader")
end

local function buildRows(page)
    createLabel(page, "Bars", LEFT_X, -4)
    local y = -26
    createCheck(page, "Show class icons", "Shows each player's class icon.", "showIcons", LEFT_X - 4, y)
    y = y - 26
    createCheck(page, "Use class colors", "Colors each bar by the player's class. Turn off to use one color for every bar.", "classColors", LEFT_X - 4, y)
    y = y - 30
    createColor(page, "Bar color", "Color of every bar when class colors are off.", "barColor", LEFT_X, y, function()
        return not ns.db.classColors
    end)
    y = y - 28
    createSlider(page, "Bar opacity", "How opaque the damage bars are.", "barOpacity", LEFT_X, y, "percent")
    y = y - 46
    createSlider(page, "Row background", "Opacity of the faint strip behind each bar.", "rowBackground", LEFT_X, y, "percent")
    y = y - 48
    createChoice(page, "Bar texture", "Fill texture of the damage bars.", "barTexture", LEFT_X, y)

    createLabel(page, "Layout", RIGHT_X, -4)
    y = -26
    createSlider(page, "Row height", "Height of each damage meter row.", "rowHeight", RIGHT_X, y, "number")
    y = y - 46
    createSlider(page, "Row spacing", "Gap between rows in pixels.", "rowSpacing", RIGHT_X, y, "number")
    y = y - 54
    createLabel(page, "Columns", RIGHT_X, y)
    y = y - 22
    createCheck(page, "Damage total", "Shows each player's total damage.", "showValue", RIGHT_X - 4, y)
    y = y - 26
    createCheck(page, "Damage per second", "Shows each player's damage per second.", "showDps", RIGHT_X - 4, y)
    y = y - 26
    createCheck(page, "Percent of group damage", "Shows each player's share of the group total (when the client allows it).", "showPercent", RIGHT_X - 4, y)
end

local function buildText(page)
    local y = -4
    createChoice(page, "Font", "Typeface used for all meter text.", "fontFace", LEFT_X, y)
    y = y - 54
    createChoice(page, "Outline", "Outline drawn around the text.", "fontOutline", LEFT_X, y)
    y = y - 54
    createSlider(page, "Font size", "Size of the damage meter text.", "fontSize", LEFT_X, y, "number")

    y = -4
    createCheck(page, "Text shadow", "Draws a soft shadow behind the text.", "textShadow", RIGHT_X - 4, y)
    y = y - 32
    createColor(page, "Text color", "Color of the numbers and names.", "textColor", RIGHT_X, y)
    y = y - 30
    createCheck(page, "Class colored names", "Colors each name by the player's class instead of the text color.", "classColorNames", RIGHT_X - 4, y)
end

-- Fills a parent frame (the AddOns settings panel, or the fallback window)
-- with every option control.
local function populate(root)
    local title = root:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -14)
    title:SetText("DMG")

    local subtitle = root:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    subtitle:SetText("Damage meter options. Drag the meter's title bar to move it.")

    createButton(root, "Reset settings", 110, "TOPRIGHT", -16, -10, function()
        ns.ResetSettings()
    end, "Puts every setting back to its default.")
    createButton(root, "Reset data", 90, "TOPRIGHT", -132, -10, function()
        ns.ResetData()
    end, "Clears the current and overall damage data.")

    local line = root:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 16, -80)
    line:SetPoint("TOPRIGHT", -16, -80)
    line:SetColorTexture(1, 1, 1, 0.15)

    buildGeneral(createPage(root, "General"))
    buildAppearance(createPage(root, "Appearance"))
    buildRows(createPage(root, "Rows"))
    buildText(createPage(root, "Text"))

    root:HookScript("OnShow", function()
        refreshAll()
        selectTab(root.selectedTab or 1)
        ns.Refresh(true)
    end)
    root:HookScript("OnHide", function()
        closeMenu()
        ns.Refresh(true)
    end)
    frame = frame or root
    selectTab(1)
end

-- Fallback window for clients without an AddOns settings panel.
local function buildStandalone()
    local window = CreateFrame("Frame", "DMGOptions", UIParent, "BackdropTemplate")
    window:SetSize(WIDTH, 440)
    window:SetPoint("CENTER")
    window:SetFrameStrata("DIALOG")
    window:SetMovable(true)
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    window:SetBackdrop({
        bgFile = "Interface\\BUTTONS\\WHITE8X8",
        edgeFile = "Interface\\BUTTONS\\WHITE8X8",
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    window:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
    window:SetBackdropBorderColor(1, 0.82, 0, 0.85)
    window:Hide()

    local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)

    frame = window
    populate(window)
    if UISpecialFrames then
        tinsert(UISpecialFrames, "DMGOptions")
    end
    return window
end

local settingsCategory -- new Settings API category
local legacyPanel -- old InterfaceOptions panel

-- Registers the options in the game's Options > AddOns list.
local function register()
    if frame then
        return
    end
    local panel = CreateFrame("Frame", "DMGOptionsPanel", UIParent)
    panel.name = "DMG"
    panel:Hide()
    panel.OnRefresh = refreshAll
    panel.OnCommit = function() end
    panel.OnDefault = function()
        ns.ResetSettings()
    end

    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        frame = panel
        populate(panel)
        settingsCategory = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        Settings.RegisterAddOnCategory(settingsCategory)
    elseif InterfaceOptions_AddCategory then
        frame = panel
        populate(panel)
        panel.refresh = refreshAll
        panel.default = function()
            ns.ResetSettings()
        end
        InterfaceOptions_AddCategory(panel)
        legacyPanel = panel
    else
        buildStandalone()
    end
end

function ns.OptionsShown()
    return frame ~= nil and frame:IsShown()
end

function ns.OpenOptions()
    if not ns.db then
        return
    end
    register()
    if settingsCategory then
        local id = settingsCategory.GetID and settingsCategory:GetID() or settingsCategory
        Settings.OpenToCategory(id)
    elseif legacyPanel then
        -- Called twice because the first call can land on the wrong tab.
        InterfaceOptionsFrame_OpenToCategory(legacyPanel)
        InterfaceOptionsFrame_OpenToCategory(legacyPanel)
    elseif frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
    end
end

-- Add the options to the AddOns list as soon as the saved settings are ready.
local previousOnLoaded = ns.OnLoaded
function ns.OnLoaded()
    if previousOnLoaded then
        previousOnLoaded()
    end
    register()
end

ns.OnChange(function()
    refreshAll()
end)
