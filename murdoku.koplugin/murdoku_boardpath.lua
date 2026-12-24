local Path = {}

local function appendCell(cells, seen, row, column)
    local key = row .. "," .. column
    if not seen[key] then
        seen[key] = true
        table.insert(cells, { row, column })
    end
end

local function appendSegment(cells, seen, start_cell, end_cell)
    local row, column = start_cell[1], start_cell[2]
    local end_row, end_column = end_cell[1], end_cell[2]
    local column_delta = math.abs(end_column - column)
    local row_delta = math.abs(end_row - row)
    local column_step = column < end_column and 1 or -1
    local row_step = row < end_row and 1 or -1
    local error = column_delta - row_delta

    while true do
        appendCell(cells, seen, row, column)
        if row == end_row and column == end_column then break end

        local doubled_error = 2 * error
        if doubled_error > -row_delta then
            error = error - row_delta
            column = column + column_step
        end
        if doubled_error < column_delta then
            error = error + column_delta
            row = row + row_step
        end
    end
end

function Path.cells(points)
    local cells, seen = {}, {}
    if #points == 0 then return cells end

    appendCell(cells, seen, points[1][1], points[1][2])
    for index = 2, #points do
        appendSegment(cells, seen, points[index - 1], points[index])
    end
    return cells
end

return Path