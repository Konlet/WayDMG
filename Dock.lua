local _, ns = ...

-- Lets Waynotes and DMG snap to one another's sides.
--
-- KEEP THIS FILE IDENTICAL IN BOTH ADDONS. Each addon registers its window in
-- the shared _G.WayDock table, so either addon works alone and both cooperate
-- when loaded together.
--
-- When a window is dropped near the side of another registered window it
-- docks: it remembers which corner of the other window it touches and the
-- offset from it. A docked window follows its leader when the leader moves or
-- resizes (for example when Waynotes grows to fit more steps).
--
--   mode "native": the window is anchored straight to the leader, so the game
--                  keeps it attached with no extra work.
--   mode "manual": the window keeps absolute screen anchors and is moved each
--                  frame. Use this for a window that can become protected
--                  during combat, since a protected frame must not be anchored
--                  to a frame the addon resizes in combat.

local SNAP = 20 -- how close (screen units) an edge must be to snap
local GAP = 6 -- space left between docked windows (matches the step list)
local EPSILON = 0.05

local Dock = {}
ns.Dock = Dock

local shared = _G.WayDock
if type(shared) ~= "table" or type(shared.windows) ~= "table" then
    shared = { windows = {} }
    _G.WayDock = shared
end
local windows = shared.windows

local CORNERS = { TOPLEFT = true, TOPRIGHT = true, BOTTOMLEFT = true, BOTTOMRIGHT = true }

local function validRecord(record)
    return type(record) == "table"
        and type(record.target) == "string"
        and CORNERS[record.point]
        and CORNERS[record.relPoint]
        and type(record.x) == "number"
        and type(record.y) == "number"
end

-- True when the dock is above or below the leader (not beside it).
local function isStacked(saved)
    if not saved then
        return false
    end
    if saved.matchWidth then
        return true
    end
    local point, rel = saved.point, saved.relPoint
    return (string.find(point, "TOP", 1, true) and string.find(rel, "BOTTOM", 1, true))
        or (string.find(point, "BOTTOM", 1, true) and string.find(rel, "TOP", 1, true))
end

-- Ratio between the frame's own units and UIParent units.
local function scaleRatio(frame)
    local ui = UIParent:GetEffectiveScale()
    local own = frame:GetEffectiveScale()
    if not ui or ui == 0 or not own or own == 0 then
        return 1
    end
    return own / ui
end

-- Left, right, top, bottom in UIParent units, or nil before the frame has a
-- position.
local function rectOf(frame)
    if not frame or not frame.GetLeft then
        return nil
    end
    local left, right, top, bottom = frame:GetLeft(), frame:GetRight(), frame:GetTop(), frame:GetBottom()
    if not (left and right and top and bottom) then
        return nil
    end
    local ratio = scaleRatio(frame)
    return left * ratio, right * ratio, top * ratio, bottom * ratio
end

local function cornerOf(left, right, top, bottom, point)
    local x = string.find(point, "LEFT", 1, true) and left or right
    local y = string.find(point, "TOP", 1, true) and top or bottom
    return x, y
end

-- Finds the closest side of one window to the dragged rectangle. Returns the
-- distance, the corner of the dragged window, the corner of the other window,
-- and the offset between them, or nil when nothing is in range.
local function nearest(l, r, t, b, ol, orr, ot, ob)
    local bestDist, bestPoint, bestRel, bestX, bestY
    local function offer(dist, point, relPoint, x, y)
        if dist <= SNAP and (not bestDist or dist < bestDist) then
            bestDist, bestPoint, bestRel, bestX, bestY = dist, point, relPoint, x, y
        end
    end

    -- Above or below: the windows share some horizontal span. The gap sits
    -- between them (negative when below, positive when above). Stacked docks
    -- always share the left edge so a matching width lines both sides up.
    if l < orr + SNAP and r > ol - SNAP then
        local function stacked(vert, relVert, dist, pad)
            offer(dist, vert .. "LEFT", relVert .. "LEFT", 0, pad)
        end
        stacked("TOP", "BOTTOM", math.abs(t - ob), -GAP) -- below the other window
        stacked("BOTTOM", "TOP", math.abs(b - ot), GAP) -- above the other window
    end

    -- Beside: the windows share some vertical span. The gap sits between them
    -- (positive when right, negative when left).
    if b < ot + SNAP and t > ob - SNAP then
        local function beside(side, relSide, dist, pad)
            local dt, db = math.abs(t - ot), math.abs(b - ob)
            if dt <= SNAP and dt <= db then
                offer(dist, "TOP" .. side, "TOP" .. relSide, pad, 0)
            elseif db <= SNAP then
                offer(dist, "BOTTOM" .. side, "BOTTOM" .. relSide, pad, 0)
            else
                offer(dist, "TOP" .. side, "TOP" .. relSide, pad, t - ot)
            end
        end
        beside("LEFT", "RIGHT", math.abs(l - orr), GAP) -- right of the other window
        beside("RIGHT", "LEFT", math.abs(r - ol), -GAP) -- left of the other window
    end

    return bestDist, bestPoint, bestRel, bestX, bestY
end

-- opts:
--   name      global name of the window's frame (also its dock key)
--   getFrame  returns the frame, or nil if it is not created yet
--   getBounds optional. Returns the frame that measures the window's edges for
--             docking. Use it when attachments hang outside the window (the
--             bounds frame covers them). Defaults to the window's own frame
--   getDB     returns the saved variables table (the dock is kept in db.dock)
--   mode      "native" or "manual"
--   canMove   manual mode only. Returns false when the frame must not be moved
--   persist   called at logout so the saved absolute position matches
--   fallback  native mode only. Places the window on the screen again when a
--             dock cannot be applied
--   onApply   called after a dock is applied, with (saved, leaderFrame). Also
--             runs each frame while docked, so a follower can keep matching
--             the leader's width when stacked above or below it
--   onRelease called when the dock is cleared
function Dock.Register(opts)
    local win = { name = opts.name, getFrame = opts.getFrame }
    function win.getBounds()
        return (opts.getBounds and opts.getBounds()) or opts.getFrame()
    end
    local manual = opts.mode == "manual"
    local handle = {}

    local function record()
        local db = opts.getDB()
        local saved = db and db.dock
        if validRecord(saved) then
            return saved, db
        end
        return nil, db
    end

    local function leaderFrame()
        local saved = record()
        if not saved then
            return nil
        end
        local other = windows[saved.target]
        local frame = other and other.getBounds()
        return frame, saved
    end

    function win.leader()
        local saved = record()
        return saved and saved.target or nil
    end

    -- True when this window is docked to `name`, directly or through others.
    local function dependsOn(name)
        local lead = win.leader()
        for _ = 1, 6 do
            if not lead then
                return false
            end
            if lead == name then
                return true
            end
            local other = windows[lead]
            lead = other and other.leader()
        end
        return false
    end
    win.dependsOn = dependsOn

    local function notifyApply(saved, leader)
        if opts.onApply and saved and leader then
            pcall(opts.onApply, saved, leader)
        end
    end

    local function notifyRelease()
        if opts.onRelease then
            pcall(opts.onRelease)
        end
    end

    -- Native: anchor straight to the leader. Returns true when anchored.
    local function applyNative()
        local frame = win.getFrame()
        local leader, saved = leaderFrame()
        if not frame or not leader or leader == frame then
            return false
        end
        local ratio = scaleRatio(frame)
        frame:ClearAllPoints()
        local ok = pcall(frame.SetPoint, frame, saved.point, leader, saved.relPoint, saved.x / ratio, saved.y / ratio)
        if not ok then
            -- The game refused the anchor (for example a loop). Give up the dock.
            local _, db = record()
            if db then
                db.dock = nil
            end
            notifyRelease()
            if opts.fallback then
                opts.fallback()
            end
            return false
        end
        notifyApply(saved, leader)
        return true
    end

    -- Manual: keep the matching corner of this window's bounds on the leader's
    -- corner. The window moves by however far its bounds are off.
    local function follow()
        local frame = win.getFrame()
        local bounds = win.getBounds()
        local leader, saved = leaderFrame()
        if not frame or not bounds or not leader or leader == frame or leader == bounds then
            return false
        end
        local ll, lr, lt, lb = rectOf(leader)
        local bl, br, bt, bb = rectOf(bounds)
        local fl, fr, ft, fb = rectOf(frame)
        if not ll or not bl or not fl then
            notifyApply(saved, leader)
            return true
        end
        local cx, cy = cornerOf(ll, lr, lt, lb, saved.relPoint)
        local targetX, targetY = cx + saved.x, cy + saved.y
        local nowX, nowY = cornerOf(bl, br, bt, bb, saved.point)
        if math.abs(nowX - targetX) >= EPSILON or math.abs(nowY - targetY) >= EPSILON then
            if opts.canMove and not opts.canMove() then
                notifyApply(saved, leader)
                return true
            end
            local frameX, frameY = cornerOf(fl, fr, ft, fb, saved.point)
            local ratio = scaleRatio(frame)
            frame:ClearAllPoints()
            frame:SetPoint(
                saved.point,
                UIParent,
                "BOTTOMLEFT",
                (frameX + targetX - nowX) / ratio,
                (frameY + targetY - nowY) / ratio
            )
        end
        notifyApply(saved, leader)
        return true
    end

    win.apply = manual and follow or applyNative
    handle.Apply = win.apply

    -- Stops following. A native window is re-anchored to the screen where it
    -- sits, so call this before moving it.
    function handle.Release()
        local saved, db = record()
        if not saved then
            return
        end
        local frame = win.getFrame()
        if not manual and frame then
            local left, _, top = rectOf(frame)
            if left then
                local ratio = scaleRatio(frame)
                frame:ClearAllPoints()
                frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / ratio, top / ratio)
            end
        end
        db.dock = nil
        notifyRelease()
    end

    -- Call when a drag ends. Docks to the nearest window in range, or undocks.
    -- Returns true when the window docked.
    function handle.Snap()
        local frame = win.getFrame()
        local _, db = record()
        db = db or opts.getDB()
        if not frame or not db then
            return false
        end
        local l, r, t, b = rectOf(win.getBounds())
        if not l then
            return false
        end
        local bestDist, bestName, bestPoint, bestRel, bestX, bestY
        for name, other in pairs(windows) do
            local otherFrame = other ~= win and other.getFrame()
            -- A window that already follows this one is attached to it, so it
            -- cannot also become this window's leader.
            if otherFrame and otherFrame:IsShown() and not other.dependsOn(win.name) then
                local ol, orr, ot, ob = rectOf(other.getBounds())
                if ol then
                    local dist, point, relPoint, x, y = nearest(l, r, t, b, ol, orr, ot, ob)
                    if dist and (not bestDist or dist < bestDist) then
                        bestDist, bestName, bestPoint, bestRel, bestX, bestY = dist, name, point, relPoint, x, y
                    end
                end
            end
        end
        if not bestName then
            if db.dock then
                db.dock = nil
                notifyRelease()
            end
            return false
        end
        local stacked = isStacked({ point = bestPoint, relPoint = bestRel })
        db.dock = {
            target = bestName,
            point = bestPoint,
            relPoint = bestRel,
            x = bestX,
            y = bestY,
            matchWidth = stacked or nil,
        }
        win.apply()
        return true
    end

    windows[win.name] = win

    local driver = CreateFrame("Frame")
    driver:RegisterEvent("PLAYER_LOGOUT")
    -- Manual mode follows every frame. Native mode still runs onApply so a
    -- stacked follower can keep matching the leader's width as it resizes.
    driver:SetScript("OnUpdate", function()
        local saved = record()
        if not saved then
            return
        end
        if manual then
            follow()
        elseif opts.onApply then
            local leader = select(1, leaderFrame())
            notifyApply(saved, leader)
        end
    end)
    driver:SetScript("OnEvent", function()
        if opts.persist and record() then
            pcall(opts.persist)
        end
    end)

    -- A window that registered earlier may have been waiting for this one.
    for _, other in pairs(windows) do
        if other.apply and other.leader() == win.name then
            other.apply()
        end
    end

    return handle
end
