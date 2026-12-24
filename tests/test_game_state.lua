local here = arg[0]:match("^(.*)/tests/") or "."
package.path = here .. "/murdoku.koplugin/?.lua;" .. package.path

local modules = {
    "ffi/blitbuffer", "ui/widget/buttondialog", "ui/widget/buttontable", "ui/widget/confirmbox",
    "ui/font", "ui/widget/container/framecontainer", "ui/event", "ui/geometry",
    "ui/widget/horizontalgroup", "ui/widget/horizontalspan", "ui/gesturerange",
    "ui/widget/container/centercontainer", "ui/widget/infomessage", "ui/size",
    "ui/widget/textboxwidget", "ui/widget/textviewer", "ui/widget/titlebar", "ui/uimanager",
    "ui/widget/verticalgroup", "ui/widget/verticalspan", "murdoku_store", "murdoku_board",
    "murdoku_html", "murdoku_cards", "murdoku_clueparse",
}
for _, name in ipairs(modules) do
    package.preload[name] = function() return {} end
end
package.preload.device = function() return { screen = {} } end
package.preload["ui/widget/container/inputcontainer"] = function()
    return { extend = function(_, defaults) return defaults end }
end
package.preload.murdoku_puzzle = function()
    return { standable = function() return true end }
end

local Game = require("murdoku_game")
local Store = require("murdoku_store")
local UIManager = require("ui/uimanager")
local InfoMessage = require("ui/widget/infomessage")
local Puzzle = require("murdoku_puzzle")
local stored_options = {}
local dirty_update
Store.setOption = function(name, value) stored_options[name] = value end
UIManager.setDirty = function(_, update) dirty_update = update end
local game = setmetatable({
    puzzle = {
        w = 3, h = 3,
        cells = {
            { { void = false }, { void = false }, { void = false } },
            { { void = false }, { void = false }, { void = false } },
            { { void = false }, { void = false }, { void = false } },
        },
    },
    state = {
        placed = {}, marks = {}, history = {}, solved = false,
        notes = {
            ["1,1"] = { [1] = true, [2] = true },
            ["1,2"] = { [1] = true },
            ["2,1"] = { [1] = true },
        },
    },
}, { __index = Game })
game.afterChange = function() end
game.refresh = function() end
game.updateHighlight = function() end
game.updateClue = function() end

-- The default unselected state shows X active, while selection and Eraser override it.
assert(game:isToolActive("mark"))
game.selected = 1
assert(not game:isToolActive("mark"))
game.selected = nil
game.tool = "erase"
assert(not game:isToolActive("mark") and game:isToolActive("erase"))
game.tool = nil

-- Fixing suspect 1 clears their notes everywhere, but keeps other suspects' notes.
game:place(1, 3, 3)
assert(game.state.placed[1][1] == 3 and game.state.placed[1][2] == 3)
assert(game.state.notes["1,1"][2] and game.state.notes["1,1"][1] == nil)
assert(game.state.notes["1,2"] == nil and game.state.notes["2,1"] == nil)

-- One undo removes the placement and restores all notes cleared by it.
game:undo()
assert(game.state.placed[1] == nil)
assert(game.state.notes["1,1"][1] and game.state.notes["1,1"][2])
assert(game.state.notes["1,2"][1] and game.state.notes["2,1"][1])

-- Adding a manual X clears every candidate note on that square.
game.state.notes["2,2"] = { [1] = true, [2] = true }
game:toggleMark(2, 2)
assert(game.state.marks["2,2"] and game.state.notes["2,2"] == nil)
-- Undo removes the X and restores those candidate notes.
game:undo()
assert(game.state.marks["2,2"] == nil and game.state.notes["2,2"][1] and game.state.notes["2,2"][2])

-- Tapping an X with a suspect selected does not place or toggle a candidate note.
game.selected = 1
game.state.notes["1,1"] = nil
game.state.marks["1,1"] = true
game:onCellTap(1, 1)
assert(game.state.marks["1,1"] and game.state.notes["1,1"] == nil)
game.state.marks["1,1"] = nil
game.selected = nil

-- Automatic row and column Xs also clear candidate notes on crossed squares.
game.state.notes["1,3"] = { [2] = true }
game:place(1, 3, 3)
assert(game.state.marks["1,3"] == "auto" and game.state.notes["1,3"] == nil)
-- Undo removes the placement and restores notes cleared by its automatic Xs.
game:undo()
assert(game.state.placed[1] == nil and game.state.notes["1,3"][2])

-- Swipe marking clears notes on newly crossed squares and undo restores them.
game.state.notes["1,1"] = { [2] = true }
game:onCellsSwipe({ { 1, 1 } })
assert(game.state.marks["1,1"] and game.state.notes["1,1"] == nil)
game:undo()
assert(game.state.marks["1,1"] == nil and game.state.notes["1,1"][2])

-- The first square controls whether a suspect swipe adds or removes notes.
game.selected = 1
game.state.notes["2,1"] = { [1] = true, [2] = true }
game.state.marks["2,2"] = true
game.state.notes["2,3"] = { [1] = true }
game.state.notes["3,3"] = nil
game:onCellsSwipe({ { 2, 1 }, { 2, 2 }, { 2, 3 }, { 3, 3 } })
assert(game.state.notes["2,1"][1] == nil and game.state.notes["2,1"][2])
assert(game.state.notes["2,2"] == nil and game.state.marks["2,2"])
assert(game.state.notes["2,3"] == nil and game.state.notes["3,3"] == nil)
assert(not game.state.marks["2,1"] and not game.state.marks["2,3"])
-- Undo restores every removed note and leaves the X untouched.
game:undo()
assert(game.state.notes["2,1"][1] and game.state.notes["2,1"][2])
assert(game.state.notes["2,2"] == nil and game.state.marks["2,2"])
assert(game.state.notes["2,3"][1] and game.state.notes["3,3"] == nil)

-- If the first square has no note, add only missing notes and preserve existing ones.
game.state.notes["3,1"] = { [2] = true }
game.state.notes["3,2"] = { [1] = true, [2] = true }
game.state.notes["3,3"] = nil
game:onCellsSwipe({ { 3, 1 }, { 3, 2 }, { 3, 3 } })
assert(game.state.notes["3,1"][1] and game.state.notes["3,1"][2])
assert(game.state.notes["3,2"][1] and game.state.notes["3,2"][2])
assert(game.state.notes["3,3"][1])
game:undo()
assert(game.state.notes["3,1"][1] == nil and game.state.notes["3,1"][2])
assert(game.state.notes["3,2"][1] and game.state.notes["3,2"][2])
assert(game.state.notes["3,3"] == nil)
game.state.marks["2,2"] = nil

-- Candidate-note highlighting persists across suspect changes and clears when selecting a tool.
local Parse = require("murdoku_clueparse")
Parse.cells = function(_, suspect) return { ["3," .. suspect] = true } end
game.options = { highlight = true }
game.updateHighlight = Game.updateHighlight

local function assertHighlight(expected)
    local actual = game.highlight
    if not expected then
        assert(actual == nil)
        return
    end
    assert(actual)
    for key in pairs(expected) do assert(actual[key]) end
    for key in pairs(actual) do assert(expected[key]) end
end

game.state.notes = {
    ["1,1"] = { [1] = true, [2] = true },
    ["1,2"] = { [2] = true },
    ["2,1"] = { [1] = true },
}
local candidate_cells = {
    [1] = { ["1,1"] = true, ["2,1"] = true },
    [2] = { ["1,1"] = true, ["1,2"] = true },
}

-- With a suspect selected, locator off and clue highlighting on shows eligible cells.
game.selected, game.locate_notes, game.options.highlight = 1, false, true
game:updateHighlight()
assertHighlight({ ["3,1"] = true })

-- Locator on replaces clue cells with that suspect's candidate-note cells.
game.locate_notes = true
game:updateHighlight()
assertHighlight(candidate_cells[1])

-- Locator off with clue highlighting disabled shows neither kind of box.
game.locate_notes, game.options.highlight = false, false
game:updateHighlight()
assertHighlight(nil)

-- Locator on still shows candidate notes when clue highlighting is disabled.
game.locate_notes = true
game:updateHighlight()
assertHighlight(candidate_cells[1])

-- With no suspect selected, all clue-option and locator combinations show no boxes.
game.selected = nil
for _, settings in ipairs({
    { clue = true, locator = false },
    { clue = true, locator = true },
    { clue = false, locator = false },
    { clue = false, locator = true },
}) do
    game.options.highlight = settings.clue
    game.locate_notes = settings.locator
    game:updateHighlight()
    assertHighlight(nil)
end

-- Locator mode can be explicitly toggled without a suspect, but draws no boxes.
game.locate_notes = false
game:toggleNoteLocator()
assert(game.locate_notes)
game:updateHighlight()
assertHighlight(nil)
game:toggleNoteLocator()
assert(not game.locate_notes)

-- Switching suspects keeps locator mode on and changes the highlighted notes.
game.selected, game.options.highlight, game.locate_notes = 1, true, true
game:updateHighlight()
assertHighlight(candidate_cells[1])
game:select(2)
assert(game.selected == 2 and game.locate_notes)
assertHighlight(candidate_cells[2])
game:onSuspectTap(1)
assert(game.selected == 1 and game.locate_notes)
assertHighlight(candidate_cells[1])

-- Turning locator mode off restores eligible cells when clue highlighting is enabled.
game.options.highlight = true
game:toggleNoteLocator()
assert(not game.locate_notes)
assertHighlight({ ["3,1"] = true })
game:toggleNoteLocator()
assert(game.locate_notes)
assertHighlight(candidate_cells[1])

-- Turning locator mode off restores clue boxes only when its option is enabled.
game.options.highlight = false
game:updateHighlight()
game:toggleNoteLocator()
assert(not game.locate_notes)
assertHighlight(nil)
game.options.highlight = true
game:updateHighlight()
assertHighlight({ ["3,1"] = true })

-- Selecting X keeps locator mode on but shows no boxes without a suspect selected.
game.locate_notes = true
game:updateHighlight()
assertHighlight(candidate_cells[1])
game:setTool("mark")
assert(game.selected == nil and game.locate_notes)
assertHighlight(nil)
-- The locator can still be explicitly switched off while X mode is active.
game:toggleNoteLocator()
assert(not game.locate_notes)

-- Placing a suspect also clears boxes, but preserves the locator toggle.
game:onSuspectTap(1)
game.locate_notes = true
game:updateHighlight()
assertHighlight(candidate_cells[1])
game:place(1, 3, 3)
assert(game.selected == nil and game.locate_notes)
game:updateHighlight()
assertHighlight(nil)

-- Display-mode changes persist, request the expected refresh, and reject invalid modes.
game.options = { display_mode = "grayscale" }
assert(game:setDisplayMode("color"))
assert(game.options.display_mode == "color" and stored_options.display_mode == "color")
local refresh_kind, refresh_region, dithered = dirty_update()
assert(refresh_kind == "full" and refresh_region == nil and dithered)
-- Color mode uses partial updates between periodic dithered full refreshes.
for _ = 1, 5 do
    game:refresh()
    assert(dirty_update() == "ui")
end
game:refresh()
refresh_kind, refresh_region, dithered = dirty_update()
assert(refresh_kind == "full" and refresh_region == nil and dithered)
assert(game:setDisplayMode("grayscale"))
assert(game.options.display_mode == "grayscale" and stored_options.display_mode == "grayscale")
assert(dirty_update == "flashui")
game:refreshDisplay(true)
assert(dirty_update == "full")
assert(not game:setDisplayMode("original"))
assert(not game:setDisplayMode("unknown"))
assert(game.options.display_mode == "grayscale" and stored_options.display_mode == "grayscale")

-- Solving keeps notes, X marks, and history; Undo reopens the case and undoes one action.
local original_check = Puzzle.check
local original_show = UIManager.show
local original_close = UIManager.close
local original_info_new = InfoMessage.new
local original_save_state = Store.saveState
local saved_state
Puzzle.check = function() return { solved = true } end
UIManager.show = function() end
InfoMessage.new = function(_, message) return message end
Store.saveState = function(_, state) saved_state = state end
game.bankTime = function() end
game.updateTitle = function() end
game.puzzle.has_solution = true
game.puzzle.murderer = 1
game.puzzle.victim = 2
game.puzzle.suspects = { { name = "Mira" }, { name = "Noah" } }
game.state = {
    placed = {}, marks = { ["1,2"] = true }, notes = { ["2,1"] = { [2] = true } },
    history = {}, solved = false,
}
game:action(function() game:change("placed", 1, { 1, 1 }) end)
local solve_history_count = #game.state.history
game:check()
assert(game.state.solved)
assert(game.state.marks["1,2"] and game.state.notes["2,1"][2])
assert(#game.state.history == solve_history_count)
assert(saved_state.solved and #saved_state.history == solve_history_count)
game:undo()
assert(not game.state.solved and game.state.placed[1] == nil)
assert(game.state.marks["1,2"] and game.state.notes["2,1"][2])
assert(#game.state.history == solve_history_count - 1)

-- Closing a solved case discards undo history but keeps its solved board state.
game:action(function() game:change("marks", "3,2", true) end)
game:check()
UIManager.close = function() end
game.puzzle.id = "test-case"
game:onClose()
assert(game.state.solved and #game.state.history == 0)
assert(saved_state.solved and #saved_state.history == 0)
assert(saved_state.marks["1,2"] and saved_state.marks["3,2"])
assert(saved_state.notes["2,1"][2])
-- Closing an unsolved case still saves its undo history.
game.state.solved = false
game:onClose()
assert(#game.state.history == 1 and #saved_state.history == 1)
Store.saveState = original_save_state
UIManager.close = original_close
Puzzle.check = original_check
UIManager.show = original_show
InfoMessage.new = original_info_new

print("Game state checks passed")