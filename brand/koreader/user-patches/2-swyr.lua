-- swyr look, part 2: name and first screen. A KOReader user patch, run at every start just
-- before the first screen. No program file is changed, and the About box still credits
-- KOReader and its licence.
-- Does nothing under Amazon's system, which reads the same patches folder: this file is only in swyr.
local swyr = io.open("/etc/kos-release")
if not swyr then return end
swyr:close()

local FileChooser = require("ui/widget/filechooser")
local FileManager = require("apps/filemanager/filemanager")

FileManager.title = "swyr"

-- Things Amazon's system left beside the book folders. Not shown, not deleted.
table.insert(FileChooser.exclude_dirs, "^dictionaries$")
for _, pattern in ipairs({ "^Kindle_Users_Guide%.", "^Software Update Letter_PSNL", "^My Clippings%.txt$" }) do
    table.insert(FileChooser.exclude_files, pattern)
end
