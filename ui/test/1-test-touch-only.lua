-- Test only: the emulator has keys and a colour screen, the Paperwhite has neither.
package.preload["device"] = function(...)
    local Device = assert(loadfile(assert(package.searchpath("device", package.path))))(...)
    local function no() return false end
    for _, name in ipairs({ "hasKeyboard", "hasKeys", "hasDPad", "hasSymKey", "hasColorScreen", "hasNaturalLight", "supportsGamepad" }) do
        Device[name] = no
    end
    return Device
end
