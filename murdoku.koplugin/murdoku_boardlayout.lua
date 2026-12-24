local Layout = {}

function Layout.noteTop(cell_y, cell_size, note_height)
    return cell_y + cell_size - note_height - math.max(2, math.floor(cell_size * 0.04))
end

function Layout.noteSafeBox(cx, cy, cell_size, requested_size, note_height, left, right, align_right, align_bottom)
    local pad = math.max(2, math.floor(cell_size * 0.04))
    left = left or cx + pad
    right = right or cx + cell_size - pad

    local top = cy + math.max(2, math.floor(cell_size * 0.06))
    local gap = math.max(2, math.floor(cell_size * 0.03))
    local bottom = Layout.noteTop(cy, cell_size, note_height) - gap
    local available_width = math.max(1, right - left)
    local available_height = math.max(1, bottom - top)
    local size = math.max(1, math.min(requested_size, available_width, available_height))

    local x = align_right and (right - size) or (left + math.floor((available_width - size) / 2))
    local y = align_bottom and (bottom - size) or (top + math.floor((available_height - size) / 2))
    return x, y, size
end

return Layout