# break.sh   read by run-inside.sh when BREAK names one thing the look depends on. Each is broken on purpose in the test copy.
P=/mnt/us/koreader/patches I=/mnt/us/koreader/icons
early() { cat >$P/1-zz-break.lua; }
case "$BREAK" in
none) ;;
no-icons) mv $I /tmp/icons-gone ;;
bad-icon) echo 'this is no drawing' >$I/swyr.fill.flask.svg ;;
no-userpatch) early <<'L'
package.preload["userpatch"] = function() local real = assert(loadfile("frontend/userpatch.lua"))("userpatch") real.getUpValue = nil return real end
L
;;
no-upvalue) early <<'L'
local up = require("userpatch") up.getUpValue = function() end
L
;;
no-touchmenu) early <<'L'
package.preload["ui/widget/touchmenu"] = function() local real = assert(loadfile("frontend/ui/widget/touchmenu.lua"))("ui/widget/touchmenu") real.updateItems = function() end return real end
L
;;
no-listmenu) early <<'L'
package.preload["listmenu"] = function() local real = assert(loadfile("plugins/coverbrowser.koplugin/listmenu.lua"))("listmenu") local build = real._updateItemsBuildUI real._updateItemsBuildUI = function(...) return build(...) end return real end
L
;;
other-titlebar) early <<'L'
package.preload["ui/widget/titlebar"] = function() local real = assert(loadfile("frontend/ui/widget/titlebar.lua"))("ui/widget/titlebar") local init = real.init real.init = function(self, ...) init(self, ...) table.insert(self.title_group, 1, require("ui/widget/verticalspan"):new{ width = 0 }) self.title_group:resetLayout() end return real end
L
;;
no-iconwidget) early <<'L'
package.preload["ui/widget/iconwidget"] = function() local real = assert(loadfile("frontend/ui/widget/iconwidget.lua"))("ui/widget/iconwidget") local new = real.new real.new = function(self, o) if o and o.icon and o.icon:find("^swyr") then error("broken on purpose") end return new(self, o) end return real end
L
;;
no-module) early <<'L'
local real = require
require = function(name) if name == "ui/widget/container/topcontainer" and debug.getinfo(2, "S").source:find("2-swyr-ui", 1, true) then error("broken on purpose") end return real(name) end
L
;;
*) echo "unknown $BREAK"; exit 1 ;;
esac
