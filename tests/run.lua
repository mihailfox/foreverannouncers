package.path = table.concat({
    "tests/?.lua",
    "tests/?/init.lua",
    package.path
}, ";")

require("test_core_spell_alerts")
require("test_debuff_processing")
require("test_buff_processing")
require("test_loc_processing")
require("test_module_integration")
require("test_phase5_diagnostics")
require("test_social_thanks")
require("test_minimap_sync")

os.exit(require("luaunit").LuaUnit.run())
