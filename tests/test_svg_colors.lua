local here = arg[0]:match("^(.*)/tests/") or "."
package.path = here .. "/murdoku.koplugin/?.lua;" .. package.path

local SVG = require("murdoku_svg")

-- Recoloring SVG paint values must preserve each vector path's geometry.
local icon = '<svg><path fill="#000" d="M1 2"/><path style="fill:#fff" d="M3 4"/></svg>'
local colored_icon = SVG.recolorFills(icon, "#C84A40")
assert(colored_icon:find('fill="#C84A40"', 1, true))
assert(colored_icon:find('style="fill:#C84A40"', 1, true))
assert(colored_icon:find('d="M1 2"', 1, true) and colored_icon:find('d="M3 4"', 1, true))

-- Portrait palette substitutions must color skin and clothing without changing hair.
local portrait = '<path fill="#SKIN0"/><path fill="#CLOTH0"/><path fill="#HAIR00"/>'
local colored_portrait = SVG.replaceTokens(portrait, {
    ["#SKIN0"] = "#D6A579",
    ["#CLOTH0"] = "#3D7186",
})
assert(colored_portrait:find('fill="#D6A579"', 1, true))
assert(colored_portrait:find('fill="#3D7186"', 1, true))
assert(colored_portrait:find('fill="#HAIR00"', 1, true))

print("SVG color checks passed")