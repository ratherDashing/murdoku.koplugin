local SVG = {}

function SVG.recolorFills(svg, color)
    assert(type(color) == "string" and color:match("^#%x%x%x%x%x%x$"), "expected a hex RGB color")
    svg = svg:gsub('(fill%s*=%s*["\'])#[%x]+(["\'])', function(prefix, suffix)
        return prefix .. color .. suffix
    end)
    return svg:gsub('(fill%s*:%s*)#[%x]+', function(prefix)
        return prefix .. color
    end)
end

function SVG.replaceTokens(svg, replacements)
    for token, color in pairs(replacements) do
        svg = svg:gsub(token, function() return color end)
    end
    return svg
end

return SVG