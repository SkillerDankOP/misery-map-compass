local View = require("view")

local TAG = "[MiseryMap] "
local function log(message) print(TAG .. message .. "\n") end
local valid, try = Hub.ui.valid, Hub.ui.try

local T = Hub.translate({
    ru = {
        ["Map and compass"] = "Карта и компас",
        ["Mini-map"] = "Мини-карта",
        ["Mini-map size"] = "Размер мини-карты",
        ["Mini-map range (m)"] = "Охват мини-карты (м)",
        ["Rotate mini-map with view"] = "Поворачивать мини-карту за взглядом",
        ["Mini-map updates per second"] = "Обновлений мини-карты в секунду",
        ["Compass"] = "Компас",
        ["Mark where you last died"] = "Отмечать место последней смерти",
        ["Mark this spot"] = "Отметить это место",
        ["Mark this spot now"] = "Отметить это место сейчас",
        ["Mark"] = "Отметить",
        ["Clear marks"] = "Удалить отметки",
        ["Clear"] = "Удалить",
        ["N"] = "С", ["NE"] = "СВ", ["E"] = "В", ["SE"] = "ЮВ", ["S"] = "Ю", ["SW"] = "ЮЗ", ["W"] = "З", ["NW"] = "СЗ",
        ["Base"] = "База",
        ["Death"] = "Смерть",
        ["%s %dm"] = "%s %d м",
    },
})

local settings = Hub.settings({
    title = "Map and compass",
    translate = T,
    { key = "minimap", label = "Mini-map", type = "toggle", default = true },
    { key = "map_size", label = "Mini-map size", type = "number", min = 0.15, max = 0.45, step = 0.01, default = 0.25, display = "percent" },
    { key = "map_range", label = "Mini-map range (m)", type = "number", min = 20, max = 200, step = 10, default = 60 },
    { key = "map_rotate", label = "Rotate mini-map with view", type = "toggle", default = true },
    { key = "map_rate", label = "Mini-map updates per second", type = "number", min = 2, max = 30, step = 1, default = 10 },
    { key = "compass", label = "Compass", type = "toggle", default = true },
    { key = "death_marker", label = "Mark where you last died", type = "toggle", default = true },
    { key = "markKey", label = "Mark this spot", type = "keybind", default = "" },
    { key = "markNow", label = "Mark this spot now", type = "button", text = "Mark" },
    { key = "clearMarks", label = "Clear marks", type = "button", text = "Clear" },
})

local DEATH_HOOK = "/Game/SurvivalGameKitV2/Blueprints/Characters/BP_SGKMasterCharacter.BP_SGKMasterCharacter_C:OnDied"
local MARK_LIMIT, BASE_SPREAD, PLACES_SECONDS, SLOT_SECONDS = 9, 4000, 5, 5

local state = { player = nil, marks = nil, slot = nil, slotAt = -100, places = {}, placesAt = -100, base = nil, captureAt = -100, hooked = false, resized = true }

local function playerInventory()
    if valid(state.player) then return state.player end
    for _, inventory in ipairs(FindAllOf("BP_PlayerInventory_C") or {}) do
        if valid(inventory) and not (try(function() return inventory:GetFullName() end) or "Default__"):find("Default__", 1, true) then
            state.player = inventory
            return inventory
        end
    end
end

local function playerPawn()
    local player = playerInventory()
    local pawn = player and try(function() return player.SGKCharacter end)
    if valid(pawn) then return pawn end
end

local function saveSlot()
    local system = FindFirstOf("BP_SaveSystem_C")
    local slot = valid(system) and try(function() return system.SlotName:ToString() end)
    return (slot and slot ~= "") and slot:gsub("[^%w_%-]", "_") or "default"
end

local function marksPath() return Hub.dataPath("marks-" .. state.slot .. ".txt") end

local function loadMarks()
    if state.marks and os.clock() - state.slotAt < SLOT_SECONDS then return state.marks end
    state.slotAt = os.clock()
    local slot = saveSlot()
    if state.marks and state.slot == slot then return state.marks end
    state.slot, state.marks = slot, { marks = {}, death = nil }
    local file = io.open(marksPath(), "r")
    if file then
        for line in file:lines() do
            local kind, x, y, z = line:match("^(%a+)%s+(%-?[%d.]+)%s+(%-?[%d.]+)%s+(%-?[%d.]+)")
            local spot = kind and { X = tonumber(x), Y = tonumber(y), Z = tonumber(z) }
            if kind == "mark" then state.marks.marks[#state.marks.marks + 1] = spot end
            if kind == "death" then state.marks.death = spot end
        end
        file:close()
    end
    return state.marks
end

local function saveMarks()
    local lines = {}
    local function add(kind, spot) lines[#lines + 1] = string.format("%s %.0f %.0f %.0f", kind, spot.X, spot.Y, spot.Z) end
    for _, spot in ipairs(state.marks.marks) do add("mark", spot) end
    if state.marks.death then add("death", state.marks.death) end
    local file = io.open(marksPath(), "w")
    if file then
        file:write(table.concat(lines, "\n"), "\n")
        file:close()
    end
end

local function markHere()
    local pawn = playerPawn()
    local here = pawn and try(function() return pawn:K2_GetActorLocation() end)
    if not here then return end
    local marks = loadMarks().marks
    if #marks >= MARK_LIMIT then table.remove(marks, 1) end
    marks[#marks + 1] = { X = here.X, Y = here.Y, Z = here.Z }
    saveMarks()
    log(string.format("marked %.0f %.0f %.0f (%d marks)", here.X, here.Y, here.Z, #marks))
end

local function clearMarks()
    loadMarks().marks = {}
    saveMarks()
    log("cleared marks")
end

settings.onPress("markKey", markHere)
settings.onPress("markNow", markHere)
settings.onPress("clearMarks", clearMarks)
settings.onChange(function() state.resized = true end)

local function hookDeath()
    if state.hooked then return end
    state.hooked = true
    local ok, problem = pcall(RegisterHook, DEATH_HOOK, function(context)
        local character = try(function() return context:get() end)
        local pawn = playerPawn()
        if not valid(character) or not pawn or character:GetAddress() ~= pawn:GetAddress() then return end
        local here = try(function() return character:K2_GetActorLocation() end)
        if not here then return end
        loadMarks().death = { X = here.X, Y = here.Y, Z = here.Z }
        saveMarks()
        log(string.format("death at %.0f %.0f %.0f", here.X, here.Y, here.Z))
    end)
    if not ok then log("death hook unavailable: " .. tostring(problem)) end
end

local function findBase()
    if os.clock() - state.placesAt < PLACES_SECONDS then return state.base end
    state.placesAt = os.clock()
    local shared = Hub.shared and Hub.shared("MiseryStorage")
    local places = shared and shared.places and try(shared.places) or {}
    local best, bestCount = nil, 0
    for _, center in ipairs(places) do
        local count, x, y, z = 0, 0, 0, 0
        for _, other in ipairs(places) do
            if (other.X - center.X) ^ 2 + (other.Y - center.Y) ^ 2 <= BASE_SPREAD * BASE_SPREAD then
                count, x, y, z = count + 1, x + other.X, y + other.Y, z + other.Z
            end
        end
        if count > bestCount then best, bestCount = { X = x / count, Y = y / count, Z = z / count }, count end
    end
    state.base = best
    return best
end

local EXTERNAL_LIMIT = 64
local external, externalCount = {}, 0

local function cleanColor(color)
    if type(color) ~= "table" then return nil end
    local red, green, blue = tonumber(color.R), tonumber(color.G), tonumber(color.B)
    if not (red and green and blue) then return nil end
    return { R = red, G = green, B = blue, A = tonumber(color.A) or 1 }
end

local function addMarker(key, spot, label, color)
    if type(key) ~= "string" or key == "" or type(spot) ~= "table" then return false end
    local x, y, z = tonumber(spot.X), tonumber(spot.Y), tonumber(spot.Z) or 0
    if not x or not y then return false end
    if not external[key] then
        if externalCount >= EXTERNAL_LIMIT then return false end
        externalCount = externalCount + 1
    end
    external[key] = { X = x, Y = y, Z = z, label = tostring(label or key), color = cleanColor(color) }
    return true
end

local function removeMarker(key)
    if external[key] then
        external[key] = nil
        externalCount = externalCount - 1
    end
end

Hub.share({ addMarker = addMarker, removeMarker = removeMarker })

local function markers(here)
    local list = {}
    local function add(key, kind, spot, name, color)
        local dx, dy = spot.X - here.X, spot.Y - here.Y
        local meters = math.floor(math.sqrt(dx * dx + dy * dy + (spot.Z - here.Z) ^ 2) / 100 + 0.5)
        list[#list + 1] = {
            key = key, kind = kind, X = spot.X, Y = spot.Y, Z = spot.Z, color = color,
            bearing = math.deg(math.atan(dy, dx)), text = string.format(T("%s %dm"), name, meters),
        }
    end
    for key, marker in pairs(external) do add("ext:" .. key, "external", marker, marker.label, marker.color) end
    local base = findBase()
    if base then add("base", "base", base, T("Base")) end
    local marks = loadMarks()
    for index, spot in ipairs(marks.marks) do add("mark" .. index, "mark", spot, tostring(index)) end
    if settings.death_marker and marks.death then add("death", "death", marks.death, T("Death")) end
    return list
end

local function tick()
    local player = playerInventory()
    local hud = player and try(function() return player.PlayerHUD end)
    local pawn = playerPawn()
    if not valid(hud) or not pawn then return end
    hookDeath()
    if not valid(state.gameplay) then state.gameplay = StaticFindObject("/Script/Engine.Default__GameplayStatics") end
    local gameplay = state.gameplay
    local paused = valid(gameplay) and try(function() return gameplay:IsGamePaused(pawn) end) == true
    local menuOpen = paused or try(function() return player.InventoryOpen end) == true
    local options = {
        compass = settings.compass, minimap = settings.minimap, mapSize = settings.map_size,
        hidden = menuOpen, resized = state.resized,
    }
    state.resized = false
    if not View.step(hud, pawn, options, T) then return end
    local here = try(function() return pawn:K2_GetActorLocation() end)
    local controller = try(function() return pawn:GetController() end)
    local rotation = valid(controller) and try(function() return controller:GetControlRotation() end)
    if not here or not rotation then return end
    local facing = rotation.Yaw
    local list = markers(here)
    if settings.compass then View.updateCompass(facing, list) end
    if settings.minimap and os.clock() - state.captureAt >= 1 / settings.map_rate then
        state.captureAt = os.clock()
        View.captureMap(pawn, here, settings.map_rotate and facing or 0, settings.map_range, list, facing)
    end
end

local reported = false
LoopInGameThreadAfterFrames(1, function()
    local ok, problem = pcall(tick)
    if not ok and not reported then
        reported = true
        log("tick failed: " .. tostring(problem))
    end
end)

Hub.onUnload(View.destroy)
log("START")
