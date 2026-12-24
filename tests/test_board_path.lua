local here = arg[0]:match("^(.*)/tests/") or "."
package.path = here .. "/murdoku.koplugin/?.lua;" .. package.path

local Path = require("murdoku_boardpath")

-- Each turn contributes its segment cells in travel order.
local cells = Path.cells({ { 1, 1 }, { 1, 3 }, { 3, 3 } })
assert(#cells == 5)
assert(cells[1][1] == 1 and cells[1][2] == 1)
assert(cells[2][1] == 1 and cells[2][2] == 2)
assert(cells[3][1] == 1 and cells[3][2] == 3)
assert(cells[4][1] == 2 and cells[4][2] == 3)
assert(cells[5][1] == 3 and cells[5][2] == 3)

-- Sparse diagonal samples fill intermediate cells rather than skipping them.
cells = Path.cells({ { 1, 1 }, { 4, 4 } })
assert(#cells == 4)
assert(cells[2][1] == 2 and cells[2][2] == 2)
assert(cells[3][1] == 3 and cells[3][2] == 3)

-- Retracing a segment does not duplicate cells in the swipe action.
cells = Path.cells({ { 1, 1 }, { 1, 3 }, { 1, 1 } })
assert(#cells == 3)

print("Board path checks passed")