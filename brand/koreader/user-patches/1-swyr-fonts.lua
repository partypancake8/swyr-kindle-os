-- swyr look, part 1: menu and dialog font. A KOReader user patch, run before anything is loaded.
-- Not done with the "fontmap" setting on purpose: KOReader stops at start when a font named
-- there is missing, and the same settings file is read by the KOReader on Amazon's system,
-- which does not carry these files. Here the change only happens where the files are.
local regular, bold = "swyr/Inter-Medium.ttf", "swyr/Inter-Bold.ttf"
for _, name in ipairs({ regular, bold }) do
    local f = io.open("./fonts/" .. name, "rb")
    if not f then return end
    f:close()
end

package.preload["ui/font"] = function(...)
    local Font = assert(loadfile(assert(package.searchpath("ui/font", package.path))))(...)
    local swap = { ["NotoSans-Regular.ttf"] = regular, ["NotoSans-Bold.ttf"] = bold }
    for name, file in pairs(Font.fontmap) do Font.fontmap[name] = swap[file] or file end
    -- Bold text uses the real bold file instead of a thickened regular.
    Font.bold_font_variant[regular] = bold
    Font.regular_font_variant[bold] = regular
    return Font
end
