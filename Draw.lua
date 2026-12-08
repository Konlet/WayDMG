local addonName, ns = ...

-- Rounded boxes without borders from the client's textures.
--
-- Media\Corners is an atlas of corner shapes (see tools\make_corners.py). A
-- box is four corner pieces plus flat rectangles between them, so every color
-- and opacity (including translucent ones) draws cleanly and the radius can be
-- any whole number from 0 to 16.
--
-- Kinds:
--   "fill"  solid rounded rectangle
--   "top"   solid rectangle with only the top corners rounded (for headers)
--   "ring"  rounded outline of a given thickness with a hollow middle

local ATLAS = "Interface\\AddOns\\" .. addonName .. "\\Media\\Corners"
local FLAT = "Interface\\BUTTONS\\WHITE8X8"
local CELL = 16
local ATLAS_W, ATLAS_H = 256, 128

ns.MAX_RADIUS = 16

local floor, min, max = math.floor, math.min, math.max

-- Texture coordinates of one atlas cell, trimmed by half a texel so the
-- filtering never reads the neighbouring cell.
local function cell(radius, row, flipX, flipY)
    local px = (radius - 1) * CELL
    local py = row * CELL
    local left = (px + 0.5) / ATLAS_W
    local right = (px + CELL - 0.5) / ATLAS_W
    local top = (py + 0.5) / ATLAS_H
    local bottom = (py + CELL - 0.5) / ATLAS_H
    if flipX then
        left, right = right, left
    end
    if flipY then
        top, bottom = bottom, top
    end
    return left, right, top, bottom
end

local Box = {}
Box.__index = Box

function ns.CreateBox(frame, layer, sublevel, kind)
    local box = setmetatable({
        frame = frame,
        kind = kind,
        enabled = true,
        parts = {},
        r = 1,
        g = 1,
        b = 1,
        a = 1,
    }, Box)

    local function part(path)
        local texture = frame:CreateTexture(nil, layer, nil, sublevel)
        texture:SetTexture(path)
        texture:Hide()
        box.parts[#box.parts + 1] = texture
        return texture
    end

    box.tl = part(ATLAS)
    box.tr = part(ATLAS)
    box.bl = part(ATLAS)
    box.br = part(ATLAS)
    box.ra = part(FLAT)
    box.rb = part(FLAT)
    box.rc = part(FLAT)
    box.rd = part(FLAT)
    return box
end

function Box:SetColor(r, g, b, a)
    self.r, self.g, self.b, self.a = r, g, b, a
    for _, texture in ipairs(self.parts) do
        texture:SetVertexColor(r, g, b, a)
    end
end

function Box:SetEnabled(on)
    self.enabled = on and true or false
    if not self.enabled then
        for _, texture in ipairs(self.parts) do
            texture:Hide()
        end
    end
end

local function corner(texture, point, frame, x, y, size, row, radius, flipX, flipY)
    texture:ClearAllPoints()
    texture:SetPoint(point, frame, point, x, y)
    texture:SetSize(size, size)
    texture:SetTexCoord(cell(radius, row, flipX, flipY))
    texture:Show()
end

local function span(texture, frame, p1, x1, y1, p2, x2, y2)
    texture:ClearAllPoints()
    texture:SetPoint(p1, frame, p1, x1, y1)
    texture:SetPoint(p2, frame, p2, x2, y2)
    texture:Show()
end

-- l, t, r, b are the insets from the frame's edges. `extra` is the thickness
-- for rings and the height for the "top" kind; it is unused for "fill".
function Box:Layout(l, t, r, b, radius, extra)
    local frame = self.frame
    for _, texture in ipairs(self.parts) do
        texture:ClearAllPoints()
        texture:Hide()
    end
    if not self.enabled then
        return
    end

    local R = max(0, min(ns.MAX_RADIUS, floor((radius or 0) + 0.5)))
    local kind = self.kind

    if kind == "ring" then
        local thick = max(1, floor((extra or 1) + 0.5))
        if R > 0 then
            thick = min(thick, R, 4)
            corner(self.tl, "TOPLEFT", frame, l, -t, R, thick, R, false, false)
            corner(self.tr, "TOPRIGHT", frame, -r, -t, R, thick, R, true, false)
            corner(self.bl, "BOTTOMLEFT", frame, l, b, R, thick, R, false, true)
            corner(self.br, "BOTTOMRIGHT", frame, -r, b, R, thick, R, true, true)
            span(self.ra, frame, "TOPLEFT", l + R, -t, "TOPRIGHT", -(r + R), -t)
            self.ra:SetHeight(thick)
            span(self.rb, frame, "BOTTOMLEFT", l + R, b, "BOTTOMRIGHT", -(r + R), b)
            self.rb:SetHeight(thick)
            span(self.rc, frame, "TOPLEFT", l, -(t + R), "BOTTOMLEFT", l, b + R)
            self.rc:SetWidth(thick)
            span(self.rd, frame, "TOPRIGHT", -r, -(t + R), "BOTTOMRIGHT", -r, b + R)
            self.rd:SetWidth(thick)
        else
            span(self.ra, frame, "TOPLEFT", l, -t, "TOPRIGHT", -r, -t)
            self.ra:SetHeight(thick)
            span(self.rb, frame, "BOTTOMLEFT", l, b, "BOTTOMRIGHT", -r, b)
            self.rb:SetHeight(thick)
            span(self.rc, frame, "TOPLEFT", l, -(t + thick), "BOTTOMLEFT", l, b + thick)
            self.rc:SetWidth(thick)
            span(self.rd, frame, "TOPRIGHT", -r, -(t + thick), "BOTTOMRIGHT", -r, b + thick)
            self.rd:SetWidth(thick)
        end
    elseif kind == "top" then
        local height = max(1, floor((extra or 1) + 0.5))
        R = min(R, height)
        if R > 0 then
            corner(self.tl, "TOPLEFT", frame, l, -t, R, 0, R, false, false)
            corner(self.tr, "TOPRIGHT", frame, -r, -t, R, 0, R, true, false)
            span(self.ra, frame, "TOPLEFT", l + R, -t, "TOPRIGHT", -(r + R), -t)
            self.ra:SetHeight(R)
            if height > R then
                span(self.rb, frame, "TOPLEFT", l, -(t + R), "TOPRIGHT", -r, -(t + R))
                self.rb:SetHeight(height - R)
            end
        else
            span(self.rb, frame, "TOPLEFT", l, -t, "TOPRIGHT", -r, -t)
            self.rb:SetHeight(height)
        end
    else
        if R > 0 then
            corner(self.tl, "TOPLEFT", frame, l, -t, R, 0, R, false, false)
            corner(self.tr, "TOPRIGHT", frame, -r, -t, R, 0, R, true, false)
            corner(self.bl, "BOTTOMLEFT", frame, l, b, R, 0, R, false, true)
            corner(self.br, "BOTTOMRIGHT", frame, -r, b, R, 0, R, true, true)
            span(self.ra, frame, "TOPLEFT", l + R, -t, "TOPRIGHT", -(r + R), -t)
            self.ra:SetHeight(R)
            span(self.rb, frame, "BOTTOMLEFT", l + R, b, "BOTTOMRIGHT", -(r + R), b)
            self.rb:SetHeight(R)
            span(self.rc, frame, "TOPLEFT", l, -(t + R), "BOTTOMRIGHT", -r, b + R)
        else
            span(self.rc, frame, "TOPLEFT", l, -t, "BOTTOMRIGHT", -r, b)
        end
    end
end
