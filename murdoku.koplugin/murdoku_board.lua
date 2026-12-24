--[[--
Custom-painted widgets for the Murdoku game screen:
  * Board      – the crime scene grid

Drawing uses greys by default, with optional color fills on color screens.
--]]

local Blitbuffer = require("ffi/blitbuffer")
local DataStorage = require("datastorage")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local RenderText = require("ui/rendertext")
local Size = require("ui/size")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local Puzzle = require("murdoku_puzzle")
local SVG = require("murdoku_svg")
local BoardLayout = require("murdoku_boardlayout")
local BoardPath = require("murdoku_boardpath")
local Screen = Device.screen

local C = Blitbuffer
local AREA_TINTS = { C.COLOR_WHITE, C.COLOR_GRAY_E, C.Color8(0xF6), C.COLOR_GRAY_D }
local COLOR_AREA_TINTS = {
    C.colorFromString("#F8CFC2"), C.colorFromString("#CBE8DA"),
    C.colorFromString("#CCDFF6"), C.colorFromString("#F8E3A7"),
}
-- Squares nobody can stand on: dark fill, white icon/label.
local BLOCKED = C.Color8(0x58)

-- Font:getFace() scales sizes by DPI; we want exact pixel sizes.
local function face(name, px)
    local unit = Screen:scaleBySize(1000) / 1000
    return Font:getFace(name, math.max(5, math.floor(px / unit)))
end

local function textWidth(f, text, bold)
    return RenderText:sizeUtf8Text(0, Screen:getWidth(), f, text, true, bold).x
end

-- Shrink text (by abbreviating) until it fits in max_w.
local function fitText(f, text, max_w, bold)
    if textWidth(f, text, bold) <= max_w then return text end
    -- try abbreviations: "Lily Pad" -> "Lily", then first letters
    local first = text:match("^(%S+)")
    if first and first ~= text and textWidth(f, first, bold) <= max_w then return first end
    for n = #text - 1, 2, -1 do
        local s = text:sub(1, n):gsub("[%s%p]+$", "") .. "…"
        if textWidth(f, s, bold) <= max_w then return s end
    end
    return ""
end

-- Draw text centred at (cx, cy).
local function drawCentered(bb, f, text, cx, cy, color, bold)
    if text == "" then return end
    local w = textWidth(f, text, bold)
    local h, asc = f.ftsize:getHeightAndAscender()
    local baseline = math.floor(cy - h / 2 + asc)
    RenderText:renderUtf8Text(bb, math.floor(cx - w / 2), baseline, f, text, true, bold, color)
end

local function drawLeft(bb, f, text, x, top, color, bold)
    if text == "" then return end
    local _, asc = f.ftsize:getHeightAndAscender()
    RenderText:renderUtf8Text(bb, x, math.floor(top + asc), f, text, true, bold, color)
end

local function drawCross(bb, x, y, size, thick, color)
    for i = 0, size - thick do
        bb:paintRect(x + i, y + i, thick, thick, color)
        bb:paintRect(x + size - thick - i, y + i, thick, thick, color)
    end
end

--------------------------------------------------------------------------------
-- Board
--------------------------------------------------------------------------------

local Board = InputContainer:extend{
    puzzle = nil,
    game = nil,      -- owner, provides state & callbacks
    width = nil,     -- max width available
    height = nil,    -- max height available
}

function Board:init()
    local p = self.puzzle
    -- Edge labels read "R1".."Rn" down the side and "C1".."Cn" across the top.
    local lsz = math.floor(math.min(self.width, self.height) * 0.032)
    lsz = math.max(lsz, Screen:scaleBySize(11))
    -- keep "C16" inside its column on big boards
    local approx = math.min(self.width / (p.w + 0.6), self.height / (p.h + 0.4))
    lsz = math.min(lsz, math.floor(approx * 0.36))
    self.f_label = face("NotoSans-Regular.ttf", lsz)
    local lh = self.f_label.ftsize:getHeightAndAscender()
    self.label_h = math.floor(lh * 1.15)
    self.label_w = textWidth(self.f_label, "R" .. p.h) + math.floor(lsz * 0.5)
    local cell = math.floor(math.min(
        (self.width - self.label_w) / p.w,
        (self.height - self.label_h) / p.h))
    self.cell = cell
    self.grid_w = cell * p.w
    self.grid_h = cell * p.h
    self.dimen = Geom:new{ x = 0, y = 0, w = self.grid_w + self.label_w, h = self.grid_h + self.label_h }

    self.thick = math.max(3, math.floor(cell / 14))
    self.thin = 1
    self.f_letter = face("NotoSans-Bold.ttf", cell * 0.62)
    self.f_object = face("NotoSans-Regular.ttf", math.max(10, cell * 0.2))
    self.f_object_small = face("NotoSans-Regular.ttf", math.max(9, cell * 0.15))
    self.f_room = face("NotoSans-Bold.ttf", math.max(9, cell * 0.17))
    self.f_room_small = face("NotoSans-Bold.ttf", math.max(8, cell * 0.13))
    self.f_note = face("NotoSans-Bold.ttf", math.max(9, cell * 0.21))

    self:computeTints()
    self:computeRoomLabels()

    local range = function() return self.dimen end
    self.ges_events = {
        TouchBoard = { GestureRange:new{ ges = "touch", range = range } },
        PanBoard = { GestureRange:new{ ges = "pan", range = range } },
        PanReleaseBoard = { GestureRange:new{ ges = "pan_release", range = range } },
        TapBoard = { GestureRange:new{ ges = "tap", range = range } },
        HoldBoard = { GestureRange:new{ ges = "hold", range = range } },
        SwipeBoard = { GestureRange:new{ ges = "swipe", range = range } },
        MultiSwipeBoard = { GestureRange:new{ ges = "multiswipe", range = range } },
    }
end

-- Greedy colouring so neighbouring areas get different light greys.
function Board:computeTints()
    local p = self.puzzle
    local neighbours = {}
    for r = 1, p.h do
        for c = 1, p.w do
            local a = p.cells[r][c].area
            neighbours[a] = neighbours[a] or {}
            for _, d in ipairs({ { 0, 1 }, { 1, 0 } }) do
                local n = p.cells[r + d[1]] and p.cells[r + d[1]][c + d[2]]
                if n and n.area ~= a then
                    neighbours[a][n.area] = true
                    neighbours[n.area] = neighbours[n.area] or {}
                    neighbours[n.area][a] = true
                end
            end
        end
    end
    local areas = {}
    for a in pairs(p.rooms) do table.insert(areas, a) end
    table.sort(areas)
    self.tint = {}
    for _, a in ipairs(areas) do
        local used = {}
        for n in pairs(neighbours[a] or {}) do
            if self.tint[n] then used[self.tint[n]] = true end
        end
        local pick = 1
        while used[pick] and pick < #AREA_TINTS do pick = pick + 1 end
        self.tint[a] = pick
    end
end

-- Each area's name is written at its top-left cell, spanning the run of
-- same-area cells to the right.
function Board:computeRoomLabels()
    -- Each area's name goes at the start of its widest horizontal run of
    -- squares (topmost, then leftmost on ties), so long names get room.
    local p = self.puzzle
    self.room_label = {}
    local best = {}
    for r = 1, p.h do
        local c = 1
        while c <= p.w do
            local cell = p.cells[r][c]
            local run = 1
            while c + run <= p.w and p.cells[r][c + run].area == cell.area do run = run + 1 end
            if not cell.void and p.rooms[cell.area] then
                local b = best[cell.area]
                if not b or run > b.span then best[cell.area] = { r = r, c = c, span = run } end
            end
            c = c + run
        end
    end
    for area, b in pairs(best) do
        self.room_label[b.r .. "," .. b.c] = { name = p.rooms[area].name, span = b.span }
    end
end

-- Pick the biggest font that fits the whole name, else abbreviate.
function Board:objectLabel(name, max_w)
    if textWidth(self.f_object, name) <= max_w then return self.f_object, name end
    if textWidth(self.f_object_small, name) <= max_w then return self.f_object_small, name end
    return self.f_object_small, fitText(self.f_object_small, name, max_w)
end

function Board:cellAt(x, y)
    local gx = x - self.dimen.x - self.label_w
    local gy = y - self.dimen.y - self.label_h
    if gx < 0 or gy < 0 or gx >= self.grid_w or gy >= self.grid_h then return nil end
    return math.floor(gy / self.cell) + 1, math.floor(gx / self.cell) + 1
end

function Board:cellRect(r, c)
    return self.dimen.x + self.label_w + (c - 1) * self.cell,
           self.dimen.y + self.label_h + (r - 1) * self.cell
end

-- Object on a square: an icon filling most of it (white on the dark fill for
-- obstacles, black on light for things you can stand on). Falls back to the
-- object's name if there is no icon.
local lfs = require("libs/libkoreader-lfs")
local ICON_DIR = (debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or ".") .. "/icons/"
local ICON_CACHE_DIR = DataStorage:getDataDir() .. "/murdoku/icons/"
local ICON_COLORS = { "#B9473F", "#287B70", "#396FB0", "#B87528" }
local ICON_LIGHT_COLORS = { "#F0A59A", "#9CD1C1", "#A6C4EF", "#E9C07A" }

local function colorIconFile(fn, id, white)
    local icon_id = tostring(id):gsub("[^%w_-]", "_")
    local color_index = ((tonumber(id) or 1) - 1) % #ICON_COLORS + 1
    local color = (white and ICON_LIGHT_COLORS or ICON_COLORS)[color_index]
    local color_file = ICON_CACHE_DIR .. "v1_" .. icon_id .. (white and "_light.svg" or ".svg")
    if lfs.attributes(color_file, "mode") == "file" then return color_file end

    local source = io.open(fn, "r")
    if not source then return fn end
    local svg = source:read("*a")
    source:close()
    local recolored = SVG.recolorFills(svg, color)
    if recolored == svg then return fn end

    local root = DataStorage:getDataDir() .. "/murdoku"
    if lfs.attributes(root, "mode") ~= "directory" then lfs.mkdir(root) end
    local cache = DataStorage:getDataDir() .. "/murdoku/icons"
    if lfs.attributes(cache, "mode") ~= "directory" then lfs.mkdir(cache) end
    local output = io.open(color_file, "w")
    if not output then return fn end
    output:write(recolored)
    output:close()
    return color_file
end

function Board:icon(id, white, size)
    self.icons = self.icons or {}
    local color_mode = self.game.options.display_mode == "color"
    local key = id .. (white and "w" or "b") .. (color_mode and "c" or "g") .. size
    local w = self.icons[key]
    if w == nil then
        local fn = ICON_DIR .. (white and "w/" or "") .. id .. ".svg"
        if lfs.attributes(fn, "mode") == "file" then
            if color_mode then fn = colorIconFile(fn, id, white) end
            local ImageWidget = require("ui/widget/imagewidget")
            w = ImageWidget:new{ file = fn, width = size, height = size, alpha = true, is_icon = true }
        else
            w = false
        end
        self.icons[key] = w
    end
    return w
end

function Board:paintObject(bb, id, obj, blocked, cx, cy, cs, marked, has_carpet)
    local pad = math.max(2, math.floor(cs * 0.08))
    local note_height = self.f_note.ftsize:getHeightAndAscender()
    local icon_pad = math.max(2, math.floor(cs * 0.04))
    local left, right = cx + icon_pad, cx + cs - icon_pad
    if has_carpet and not blocked then
        local carpet_size = math.floor(cs * 0.22)
        right = cx + cs - carpet_size - 2 * icon_pad
    end

    local size, ix, iy
    if blocked then
        size = math.floor(cs * 0.72)
        ix = math.floor(cx + (cs - size) / 2)
        iy = math.floor(cy + (cs - size) / 2)
    else
        ix, iy, size = BoardLayout.noteSafeBox(cx, cy, cs, math.floor(cs * 0.62), note_height, left, right)
    end
    local img = self:icon(id, blocked, size)
    if img then
        img:paintTo(bb, ix, iy)
        if marked then bb:lightenRect(ix, iy, size, size, 0.65) end
        return
    end
    if blocked then
        local f, label = self:objectLabel(obj.name, cs - 2 * pad)
        drawCentered(bb, f, label, cx + cs / 2, cy + cs / 2, C.COLOR_WHITE)
    elseif not marked then
        local f, label = self:objectLabel(obj.name, right - left)
        local fh = f.ftsize:getHeightAndAscender()
        local bh = math.floor(fh + pad)
        local content_top = cy + math.max(2, math.floor(cs * 0.06))
        local content_bottom = BoardLayout.noteTop(cy, cs, note_height) - math.max(2, math.floor(cs * 0.03))
        local by = math.floor(content_top + (content_bottom - content_top - bh) / 2)
        bb:paintBorder(left, by, right - left, bh, 2, C.COLOR_GRAY_5)
        drawCentered(bb, f, label, (left + right) / 2, by + bh / 2, C.COLOR_GRAY_2)
    end
end

local Textures = require("murdoku_textures")

function Board:paintTexture(bb, cell, cx, cy, cs)
    if not self.game.options.textures then return end
    self.tex = self.tex or {}
    local t = self.tex[cell.area]
    if t == nil then
        local room = self.puzzle.rooms[cell.area]
        t = Textures.forName(room and room.name) or false
        self.tex[cell.area] = t
    end
    if t then
        local tint = self.tint[cell.area]
        t(bb, cx, cy, cs, cs, tint == 4 and C.Color8(0xC4) or C.Color8(0xDD))
    end
end

-- Clue highlight: a light frame inside the square.
function Board:paintHighlight(bb, cx, cy, cs)
    local t = math.max(3, math.floor(cs / 14))
    local inset = math.max(2, math.floor(cs * 0.06)) + math.floor(self.thick / 2)
    bb:paintBorder(cx + inset, cy + inset, cs - 2 * inset, cs - 2 * inset, t, C.COLOR_GRAY_6)
end

function Board:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local p, g = self.puzzle, self.game
    local state = g.state
    local cs = self.cell
    local ox, oy = x + self.label_w, y + self.label_h
    local opts = g.options
    local display_mode = opts.display_mode or "grayscale"
    local use_color = display_mode == "color"

    bb:paintRect(x, y, self.dimen.w, self.dimen.h, C.COLOR_WHITE)

    -- row / column numbers
    for c = 1, p.w do
        drawCentered(bb, self.f_label, "C" .. c, ox + (c - 0.5) * cs, y + self.label_h * 0.45, C.COLOR_GRAY_3)
    end
    for r = 1, p.h do
        drawCentered(bb, self.f_label, "R" .. r, x + (self.label_w - self.thick) / 2, oy + (r - 0.5) * cs, C.COLOR_GRAY_3)
    end

    local occupant = {}
    for i, pos in pairs(state.placed) do
        occupant[pos[1] .. "," .. pos[2]] = i
    end
    local hl = g.highlight or {}
    local selected = g.selected
    local conflicts = g.conflicts or {}
    local wrong = g.wrong_cells or {}

    for r = 1, p.h do
        for c = 1, p.w do
            local cell = p.cells[r][c]
            local cx, cy = ox + (c - 1) * cs, oy + (r - 1) * cs
            local k = r .. "," .. c
            local standable = Puzzle.standable(p, r, c)
            local who = occupant[k]

            -- background: blocked squares are dark, everything standable is light
            local obj = Puzzle.objectInfo(cell.obj)
            local blocked = not cell.void and not standable
            if cell.void then
                bb:paintRect(cx, cy, cs, cs, C.COLOR_GRAY_2)
            elseif blocked then
                bb:paintRect(cx, cy, cs, cs, BLOCKED)
            else
                local tint_index = self.tint[cell.area]
                if use_color then
                    local tint = COLOR_AREA_TINTS[tint_index]
                    if Screen.night_mode then tint = tint:invert() end
                    bb:paintRectRGB32(cx, cy, cs, cs, tint)
                else
                    bb:paintRect(cx, cy, cs, cs, AREA_TINTS[tint_index] or C.COLOR_WHITE)
                end
                self:paintTexture(bb, cell, cx, cy, cs)
                if hl[k] then self:paintHighlight(bb, cx, cy, cs) end
            end
            if cell.carpet and not cell.void and not blocked then
                -- Keep carpet art above the note strip; use a separate corner lane under objects.
                local alone = not obj
                if not (who and alone) then
                    local note_height = self.f_note.ftsize:getHeightAndAscender()
                    local size = math.floor(cs * (alone and 0.62 or 0.22))
                    local ix, iy
                    if alone then
                        ix, iy, size = BoardLayout.noteSafeBox(cx, cy, cs, size, note_height)
                    else
                        local pad = math.max(2, math.floor(cs * 0.04))
                        local right = cx + cs - pad
                        ix, iy, size = BoardLayout.noteSafeBox(cx, cy, cs, size, note_height,
                            right - size, right, true, true)
                    end
                    local img = self:icon(5, false, size)
                    if img then
                        img:paintTo(bb, ix, iy)
                        if state.marks[k] then bb:lightenRect(ix, iy, size, size, 0.65) end
                    end
                end
            end

            -- object
            if obj and not cell.void and not (who and not blocked) then
                self:paintObject(bb, cell.obj, obj, blocked, cx, cy, cs, state.marks[k] and true, cell.carpet)
            end

            -- player marks
            if who then
                local s = p.suspects[who]
                local box = math.floor(cs * 0.72)
                local bx, by = math.floor(cx + (cs - box) / 2), math.floor(cy + (cs - box) / 2)
                if who == selected then
                    bb:paintRect(bx, by, box, box, C.COLOR_BLACK)
                    drawCentered(bb, self.f_letter, s.letter, cx + cs / 2, cy + cs / 2, C.COLOR_WHITE, true)
                else
                    bb:paintRect(bx, by, box, box, C.COLOR_WHITE)
                    bb:paintBorder(bx, by, box, box, 2, C.COLOR_BLACK)
                    drawCentered(bb, self.f_letter, s.letter, cx + cs / 2, cy + cs / 2, C.COLOR_BLACK, true)
                end
                if conflicts[who] or wrong[k] then
                    -- warn: heavy frame + corner tag
                    bb:paintBorder(cx + 2, cy + 2, cs - 4, cs - 4, math.max(3, self.thick), C.COLOR_BLACK)
                    drawCentered(bb, self.f_note, "!", cx + cs * 0.88, cy + cs * 0.18, C.COLOR_BLACK, true)
                end
            elseif not cell.void and not blocked then
                if state.marks[k] then
                    local note_height = self.f_note.ftsize:getHeightAndAscender()
                    local x, y, size = BoardLayout.noteSafeBox(cx, cy, cs, math.floor(cs * 0.5), note_height)
                    drawCross(bb, x, y, size, math.min(size, math.max(2, math.floor(cs / 18))), C.COLOR_BLACK)
                end
                local notes = state.notes[k]
                if notes then
                    local letters = {}
                    for i = 1, #p.suspects do
                        if notes[i] then table.insert(letters, p.suspects[i].letter) end
                    end
                    if #letters > 0 then
                        local text = table.concat(letters, "")
                        text = fitText(self.f_note, text, cs - 6, true)
                        local w = textWidth(self.f_note, text, true)
                        local h = self.f_note.ftsize:getHeightAndAscender()
                        local ny = BoardLayout.noteTop(cy, cs, h)
                        bb:paintRect(math.floor(cx + (cs - w) / 2) - 2, ny, w + 4, h, C.COLOR_WHITE)
                        drawLeft(bb, self.f_note, text, math.floor(cx + (cs - w) / 2), ny, C.COLOR_BLACK, true)
                    end
                end
            end
        end
    end

    -- grid lines: thin inside areas, thick between areas
    for r = 1, p.h do
        for c = 1, p.w do
            local cell = p.cells[r][c]
            local cx, cy = ox + (c - 1) * cs, oy + (r - 1) * cs
            local right = p.cells[r][c + 1]
            local below = p.cells[r + 1] and p.cells[r + 1][c]
            if right then
                if right.area ~= cell.area then
                    bb:paintRect(cx + cs - math.floor(self.thick / 2), cy, self.thick, cs, C.COLOR_BLACK)
                else
                    bb:paintRect(cx + cs, cy, self.thin, cs, C.COLOR_GRAY_9)
                end
            end
            if below then
                if below.area ~= cell.area then
                    bb:paintRect(cx, cy + cs - math.floor(self.thick / 2), cs, self.thick, C.COLOR_BLACK)
                else
                    bb:paintRect(cx, cy + cs, cs, self.thin, C.COLOR_GRAY_9)
                end
            end
        end
    end
    -- fix the little gaps where thick lines cross
    for r = 1, p.h - 1 do
        for c = 1, p.w - 1 do
            local tl, tr = p.cells[r][c].area, p.cells[r][c + 1].area
            local bl, br = p.cells[r + 1][c].area, p.cells[r + 1][c + 1].area
            if tl ~= tr or bl ~= br or tl ~= bl or tr ~= br then
                bb:paintRect(ox + c * cs - math.floor(self.thick / 2), oy + r * cs - math.floor(self.thick / 2),
                    self.thick, self.thick, C.COLOR_BLACK)
            end
        end
    end
    -- windows / doors: draw a white gap with a thin line across thick walls
    for key, kind in pairs(p.windows_h) do
        local r, c = key:match("(%d+),(%d+)")
        r, c = tonumber(r), tonumber(c)
        local wx, wy = ox + (c - 1) * cs, oy + (r - 1) * cs - math.floor(self.thick / 2)
        bb:paintRect(wx + cs * 0.2, wy, cs * 0.6, self.thick, C.COLOR_WHITE)
        if kind == 1 then bb:paintRect(wx + cs * 0.2, wy + math.floor(self.thick / 2), cs * 0.6, 1, C.COLOR_BLACK) end
    end
    for key, kind in pairs(p.windows_v) do
        local r, c = key:match("(%d+),(%d+)")
        r, c = tonumber(r), tonumber(c)
        local wx, wy = ox + (c - 1) * cs - math.floor(self.thick / 2), oy + (r - 1) * cs
        bb:paintRect(wx, wy + cs * 0.2, self.thick, cs * 0.6, C.COLOR_WHITE)
        if kind == 1 then bb:paintRect(wx + math.floor(self.thick / 2), wy + cs * 0.2, 1, cs * 0.6, C.COLOR_BLACK) end
    end
    bb:paintBorder(ox - math.floor(self.thick / 2), oy - math.floor(self.thick / 2),
        self.grid_w + self.thick, self.grid_h + self.thick, self.thick, C.COLOR_BLACK)

    -- room names (on top of everything except placed letters)
    if opts.room_names then
        local pad = math.max(2, math.floor(cs * 0.06))
        for key, info in pairs(self.room_label) do
            local r, c = key:match("(%d+),(%d+)")
            r, c = tonumber(r), tonumber(c)
            local cx, cy = ox + (c - 1) * cs, oy + (r - 1) * cs
            local max_w = info.span * cs - 2 * pad - self.thick
            local lx, ly = cx + pad + math.floor(self.thick / 2), cy + math.floor(self.thick / 2)
            -- full name at the normal size, then smaller, then on two lines,
            -- and only then shortened
            local lines, font
            for _, f in ipairs({ self.f_room, self.f_room_small }) do
                if textWidth(f, info.name, true) <= max_w then lines, font = { info.name }, f break end
            end
            if not lines then
                local a, b = info.name:match("^(.-)%s+(%S+)$")
                if a and textWidth(self.f_room_small, a, true) <= max_w
                        and textWidth(self.f_room_small, b, true) <= max_w then
                    lines, font = { a, b }, self.f_room_small
                end
            end
            if not lines then
                font = self.f_room_small
                lines = { fitText(font, info.name, max_w, true) }
            end
            local h = font.ftsize:getHeightAndAscender()
            for n, text in ipairs(lines) do
                if text ~= "" then
                    local w = textWidth(font, text, true)
                    local y = ly + (n - 1) * h
                    bb:paintRect(lx - 2, y, w + 4, h, C.COLOR_WHITE)
                    drawLeft(bb, font, text, lx, y, C.COLOR_BLACK, true)
                end
            end
        end
    end
end

function Board:onTapBoard(_, ges)
    local r, c = self:cellAt(ges.pos.x, ges.pos.y)
    if r then self.game:onCellTap(r, c) end
    return true
end

function Board:onHoldBoard(_, ges)
    local r, c = self:cellAt(ges.pos.x, ges.pos.y)
    if r then self.game:onCellHold(r, c) end
    return true
end

function Board:onTouchBoard(_, ges)
    self.swipe_points = { { x = ges.pos.x, y = ges.pos.y } }
    return true
end

function Board:onPanBoard(_, ges)
    self.swipe_points = self.swipe_points or {}
    if #self.swipe_points == 0 and ges.start_pos then
        table.insert(self.swipe_points, { x = ges.start_pos.x, y = ges.start_pos.y })
    end
    if ges.pos then
        table.insert(self.swipe_points, { x = ges.pos.x, y = ges.pos.y })
    end
    return true
end

-- Convert sampled touch positions into the ordered cells crossed by the stroke.
function Board:onSwipeBoard(_, ges)
    local start_pos, end_pos = ges.pos, ges.end_pos
    local sampled_points = self.swipe_points or {}
    self.swipe_points = nil
    if not start_pos or not end_pos then return true end

    local start_row, start_column = self:cellAt(start_pos.x, start_pos.y)
    if not start_row then return true end

    local min_x = self.dimen.x + self.label_w
    local min_y = self.dimen.y + self.label_h
    local max_x = min_x + self.grid_w - 1
    local max_y = min_y + self.grid_h - 1
    local points = {}
    local function addPoint(point)
        local x = math.max(min_x, math.min(point.x, max_x))
        local y = math.max(min_y, math.min(point.y, max_y))
        local row, column = self:cellAt(x, y)
        if row then table.insert(points, { row, column }) end
    end

    addPoint(start_pos)
    for _, point in ipairs(sampled_points) do addPoint(point) end
    addPoint(end_pos)
    self.game:onCellsSwipe(BoardPath.cells(points))
    return true
end

function Board:onMultiSwipeBoard(_, ges)
    return self:onSwipeBoard(nil, ges)
end

function Board:onPanReleaseBoard(_, ges)
    local sampled_points = self.swipe_points or {}
    local start_pos = sampled_points[1] or ges.start_pos
    if not start_pos or not ges.pos then
        self.swipe_points = nil
        return true
    end
    return self:onSwipeBoard(nil, { pos = start_pos, end_pos = ges.pos })
end

--------------------------------------------------------------------------------
-- Toolbar: a row of icon buttons (no text). Active tools are drawn inverted.
--------------------------------------------------------------------------------

local ImageWidget = require("ui/widget/imagewidget")
local PLUGIN_DIR = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

local Toolbar = InputContainer:extend{
    width = nil,
    height = nil,
    items = nil, -- { { id=, icon=, callback=, active=function() } }
}

function Toolbar:init()
    local n = #self.items
    self.btn_w = math.floor(self.width / n)
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    local isz = math.floor(self.height * 0.56)
    self.isz = isz
    for _, it in ipairs(self.items) do
        it.img = ImageWidget:new{ file = PLUGIN_DIR .. "/toolbar/" .. it.icon .. ".svg",
            width = isz, height = isz, alpha = true, is_icon = true }
        it.img_w = ImageWidget:new{ file = PLUGIN_DIR .. "/toolbar/" .. it.icon .. "-w.svg",
            width = isz, height = isz, alpha = true, is_icon = true }
    end
    local range = function() return self.dimen end
    self.ges_events = {
        TapTool = { GestureRange:new{ ges = "tap", range = range } },
        HoldTool = { GestureRange:new{ ges = "hold", range = range } },
    }
end

function Toolbar:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    bb:paintRect(x, y, self.dimen.w, self.dimen.h, C.COLOR_WHITE)
    local gap = Screen:scaleBySize(3)
    for i, it in ipairs(self.items) do
        local bx = x + (i - 1) * self.btn_w + gap
        local w, h = self.btn_w - 2 * gap, self.dimen.h - 2 * gap
        local active = it.active and it.active()
        local enabled = not it.enabled or it.enabled()
        if active then
            bb:paintRect(bx, y + gap, w, h, C.COLOR_BLACK)
        else
            bb:paintBorder(bx, y + gap, w, h, Size.border.thin, enabled and C.COLOR_BLACK or C.COLOR_GRAY_9)
        end
        local img = active and it.img_w or it.img
        img:paintTo(bb, math.floor(bx + (w - self.isz) / 2), math.floor(y + gap + (h - self.isz) / 2))
        if not enabled then
            -- grey it out with a light veil
            bb:lightenRect(bx + 2, y + gap + 2, w - 4, h - 4, 0.6)
        end
    end
end

function Toolbar:itemAt(x)
    local i = math.floor((x - self.dimen.x) / self.btn_w) + 1
    return self.items[i]
end

function Toolbar:onTapTool(_, ges)
    local it = self:itemAt(ges.pos.x)
    if it and (not it.enabled or it.enabled()) then it.callback() end
    return true
end

function Toolbar:onHoldTool(_, ges)
    local it = self:itemAt(ges.pos.x)
    if it and it.label then
        UIManager:show(InfoMessage:new{ text = it.label, timeout = 2 })
    end
    return true
end

return {
    Board = Board,
    Toolbar = Toolbar,
}
