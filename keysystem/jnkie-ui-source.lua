-- JNKIE > Lua scripts > bitchbot > Edit > UI source
local Bbot = loadstring(game:HttpGet(
    "https://raw.githubusercontent.com/jugmm/BestMM2script/main/keysystem/bbot-keysystem.lua"
))()

if not Bbot:LaunchJunkie({
    Service = 126593, -- MM2 Monitor
    Identifier = "1149670",
    Provider = "Script Key",
}) then
    getgenv().UI_CLOSED = true
    return
end
-- JNKIE continues into the existing protected script after this UI completes.
