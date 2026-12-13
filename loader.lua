-- Spider-Man v35 modular loader
-- Fetches and concatenates the source fragments in their original order.
local BASE = "https://raw.githubusercontent.com/Dreamhacker-Fear/Spidermanv2/main/parts/"
local FILES = {
    "01_engine.lua",
    "02_animation_config.lua",
    "03_spider_system.lua",
    "04_menu.lua",
    "05_anti_fling_fall.lua",
    "06_spider_esp.lua",
    "07_spider_sense_plus.lua",
    "08_cinematic_mode.lua",
    "09_spider_hud.lua",
    "10_damage_scanner.lua",
    "11_photo_mode.lua",
    "12_traversal_trials.lua",
}

if not game:IsLoaded() then game.Loaded:Wait() end
local source = {}
for _, name in ipairs(FILES) do
    local ok, result = pcall(function()
        return game:HttpGet(BASE .. name)
    end)
    if not ok or type(result) ~= "string" or #result == 0 then
        error("[Spider-Man v35] Could not load " .. name .. ": " .. tostring(result))
    end
    source[#source + 1] = result
end

local chunk, compileError = loadstring(table.concat(source, "\n"))
if not chunk then error("[Spider-Man v35] Compile error: " .. tostring(compileError)) end
return chunk()
