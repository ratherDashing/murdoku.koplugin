local here = arg[0]:match("^(.*)/tests/") or "."
package.path = here .. "/murdoku.koplugin/?.lua;" .. package.path

local Layout = require("murdoku_boardlayout")

-- Notes use the same bottom-aligned strip regardless of cell content.
local note_top = Layout.noteTop(10, 100, 20)
assert(note_top == 86)

-- A main object icon stays above the note strip.
local _, icon_y, icon_size = Layout.noteSafeBox(0, 0, 100, 62, 20)
assert(icon_y + icon_size <= note_top - 3)

-- A carpet badge stays in its corner lane and above the note strip.
local badge_x, badge_y, badge_size = Layout.noteSafeBox(0, 0, 100, 22, 20, 74, 96, true, true)
assert(badge_x + badge_size == 96)
assert(badge_y + badge_size <= note_top - 3)

-- Small cells shrink icons when needed to preserve the note strip.
local small_top = Layout.noteTop(0, 32, 10)
local _, small_y, small_size = Layout.noteSafeBox(0, 0, 32, 20, 10)
assert(small_size < 20 and small_y + small_size < small_top)

print("Board layout checks passed")