local View = require("view")
local Tiles = require("tiles")
local BigMap = require("bigmap")
local Scan = require("scan")
local Safe = require("safe")

local TAG = "[MiseryMap] "
local function log(message) print(TAG .. message .. "\n") end
local valid, try = Safe.valid, Hub.ui.try
local call, get = Safe.call, Safe.get

local T = Hub.translate({
    ru = {
        ["Map and compass"] = "Карта и компас",
        ["Mini-map"] = "Мини-карта",
        ["Mini-map size"] = "Размер мини-карты",
        ["Mini-map range (m)"] = "Охват мини-карты (м)",
        ["Rotate mini-map with view"] = "Поворачивать мини-карту за взглядом",
        ["Fog of war (experimental)"] = "Туман войны (экспериментально)",
        ["Compass"] = "Компас",
        ["Compass only while holding it"] = "Компас только в руке",
        ["The compass bar shows while the game's own compass is in your hand"] = "Полоса компаса видна, пока компас игры у вас в руке",
        ["Open the map"] = "Открыть карту",
        ["Show containers and bodies"] = "Показывать контейнеры и тела",
        ["Show traders and wells"] = "Показывать торговцев и колодцы",
        ["Show the nearest exit"] = "Показывать ближайший выход",
        ["Show people and animals"] = "Показывать людей и животных",
        ["Show anomalies"] = "Показывать аномалии",
        ["Searched containers"] = "Обысканные контейнеры",
        ["Show"] = "Показывать",
        ["Hide when empty"] = "Скрывать пустые",
        ["Hide"] = "Скрывать",
        ["Show artifacts"] = "Показывать артефакты",
        ["Off"] = "Выкл.",
        ["Once detected"] = "После обнаружения",
        ["All"] = "Все",
        ["Artifact"] = "Артефакт",
        ["Exit"] = "Выход",
        ["Expeditions"] = "Экспедиции",
        ["Tailor"] = "Портной",
        ["Medic"] = "Медик",
        ["Technician"] = "Техник",
        ["Gun dealer"] = "Оружейник",
        ["Barman"] = "Бармен",
        ["Resource trader"] = "Торговец ресурсами",
        ["Hunter"] = "Охотник",
        ["Well"] = "Колодец",
        ["Workbench"] = "Верстак",
        ["Car"] = "Машина",
        ["Anomaly"] = "Аномалия",
        ["Radiation"] = "Радиация",
        ["Waypoint"] = "Метка",
        ["Waypoint %d"] = "Метка %d",
        ["Trader or place"] = "Торговец или место",
        ["Not opened yet"] = "Ещё не открыт",
        ["Still has items"] = "Есть вещи",
        ["Empty"] = "Пусто",
        ["Body"] = "Тело",
        ["Anomaly or radiation"] = "Аномалия или радиация",
        ["Hostile"] = "Враг",
        ["Person"] = "Человек",
        ["Animal"] = "Животное",
        ["From another mod"] = "Из другого мода",
        ["Map"] = "Карта",
        ["Click: set or remove a waypoint   Drag: move   Wheel: zoom   M or Esc: close"] = "Щелчок: поставить или убрать метку   Перетаскивание: сдвиг   Колесо: масштаб   M или Esc: закрыть",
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
    { key = "fog_of_war", label = "Fog of war (experimental)", type = "toggle", default = false },
    { key = "mapKey", label = "Open the map", type = "keybind", default = "M" },
    { key = "compass", label = "Compass", type = "toggle", default = true },
    {
        key = "compass_held", label = "Compass only while holding it", type = "toggle", default = false,
        description = "The compass bar shows while the game's own compass is in your hand",
    },
    { key = "death_marker", label = "Mark where you last died", type = "toggle", default = true },
    { key = "loot_markers", label = "Show containers and bodies", type = "toggle", default = true },
    {
        key = "searched_containers", label = "Searched containers", type = "choice", default = "show",
        choices = { { value = "show", label = "Show" }, { value = "empty", label = "Hide when empty" }, { value = "hide", label = "Hide" } },
    },
    { key = "place_markers", label = "Show traders and wells", type = "toggle", default = true },
    { key = "exit_markers", label = "Show the nearest exit", type = "toggle", default = true },
    { key = "creature_markers", label = "Show people and animals", type = "toggle", default = false },
    { key = "hazard_markers", label = "Show anomalies", type = "toggle", default = false },
    {
        key = "artifact_markers", label = "Show artifacts", type = "choice", default = "off",
        choices = { { value = "off", label = "Off" }, { value = "detected", label = "Once detected" }, { value = "all", label = "All" } },
    },
    { key = "markKey", label = "Mark this spot", type = "keybind", default = "" },
    { key = "markNow", label = "Mark this spot now", type = "button", text = "Mark" },
    { key = "clearMarks", label = "Clear marks", type = "button", text = "Clear" },
})

local MARK_LIMIT, BASE_SPREAD, PLACES_SECONDS, SLOT_SECONDS, MARKER_SECONDS, REACH_SHARE = 9, 4000, 5, 5, 0.25, 0.75
local MENU_TICKS, OBJECT_SECONDS = 5, 0.5

local state = { player = nil, marks = nil, slot = nil, slotAt = -100, places = {}, placesAt = -100, base = nil, markersAt = -100, list = {}, resized = true, drawn = { left = 0 } }

local playerInventory = Hub.player

local readAt = {}

local function cached(name, read, argument)
    local now = os.clock()
    local value = state[name]
    if valid(value) and now - (readAt[name] or -100) < OBJECT_SECONDS then return value end
    value = read(argument)
    state[name], readAt[name] = valid(value) and value or nil, now
    return state[name]
end

local COMPASS_MONTAGE, HOLD_CHECK_SECONDS, NORTH_CHECK_SECONDS = "A_clocksFP_Montage", 0.1, 1

local function northBearing(pawn, here)
    local now = os.clock()
    if state.northAt and now - state.northAt < NORTH_CHECK_SECONDS then return state.north end
    state.northAt = now
    local location = get(pawn, "NorthLocation")
    local rawX, rawY = location and get(location, "X"), location and get(location, "Y")
    local x, y = rawX ~= nil and rawY ~= nil and tonumber(rawX) or nil, rawX ~= nil and rawY ~= nil and tonumber(rawY) or nil
    local dx, dy = x and x - here.X, y and y - here.Y
    if not (dx and dy) or (x == 0 and y == 0) or dx * dx + dy * dy < 1 then
        state.north = View.NORTH_YAW
    else
        state.north = math.deg(math.atan(dy, dx))
    end
    return state.north
end

local function readArmsAnim(pawn)
    local arms = get(pawn, "FirstPersonArms")
    return valid(arms) and call(arms, "GetAnimInstance") or nil
end

local function holdingCompass(pawn)
    local now = os.clock()
    if state.holdAt and now - state.holdAt < HOLD_CHECK_SECONDS then return state.holding end
    state.holdAt = now
    local anim = cached("armsAnim", readArmsAnim, pawn)
    local montage = valid(anim) and call(anim, "GetCurrentActiveMontage")
    if not valid(montage) then
        state.holding = false
        return false
    end
    local address = montage:GetAddress()
    if state.montageAddress ~= address then
        state.montageAddress = address
        state.montageIsCompass = (try(function() return montage:GetFName():ToString() end) or "") == COMPASS_MONTAGE
    end
    state.holding = state.montageIsCompass
    return state.holding
end

local function readPawn()
    local player = playerInventory()
    return player and get(player, "SGKCharacter")
end

local function playerPawn()
    return cached("pawnObject", readPawn)
end

local function saveSlot()
    local slot = Hub.slot()
    return slot and (slot:gsub("[^%w_%-]", "_")) or nil
end

local function marksName() return "marks-" .. state.slot .. ".txt" end

local function loadMarks()
    if state.marks and os.clock() - state.slotAt < SLOT_SECONDS then return state.marks end
    state.slotAt = os.clock()
    local slot = saveSlot()
    if not slot then return state.marks or { marks = {}, death = nil } end
    if state.marks and state.slot == slot then return state.marks end
    state.slot, state.marks = slot, { marks = {}, death = nil }
    for line in (Hub.readData(marksName()) or ""):gmatch("[^\r\n]+") do
        local kind, x, y, z = line:match("^(%a+)%s+(%-?[%d.]+)%s+(%-?[%d.]+)%s+(%-?[%d.]+)")
        local spot = kind and { X = tonumber(x), Y = tonumber(y), Z = tonumber(z) }
        if kind == "mark" then state.marks.marks[#state.marks.marks + 1] = spot end
        if kind == "death" then state.marks.death = spot end
    end
    return state.marks
end

local function saveMarks()
    if not state.slot or not state.marks then return end
    local lines = {}
    local function add(kind, spot) lines[#lines + 1] = string.format("%s %.0f %.0f %.0f", kind, spot.X, spot.Y, spot.Z) end
    for _, spot in ipairs(state.marks.marks) do add("mark", spot) end
    if state.marks.death then add("death", state.marks.death) end
    Hub.writeData(marksName(), table.concat(lines, "\n") .. "\n")
end

local function markHere()
    local pawn = playerPawn()
    local here = pawn and try(function() return pawn:K2_GetActorLocation() end)
    if not here then return end
    local marks = loadMarks().marks
    if not state.slot then
        log("mark not saved: no save is loaded")
        return
    end
    if #marks >= MARK_LIMIT then table.remove(marks, 1) end
    marks[#marks + 1] = { X = here.X, Y = here.Y, Z = here.Z }
    saveMarks()
    log(string.format("marked %.0f %.0f %.0f (%d marks)", here.X, here.Y, here.Z, #marks))
end

local function clearMarks()
    loadMarks().marks = {}
    if not state.slot then
        log("marks not cleared: no save is loaded")
        return
    end
    saveMarks()
    log("cleared marks")
end

settings.onPress("markKey", markHere)
settings.onPress("markNow", markHere)
settings.onPress("clearMarks", clearMarks)
settings.onPress("mapKey", function() state.toggleMap = true end)
pcall(RegisterKeyBind, Key.ESCAPE, function()
    if BigMap.isOpen() then state.closeMap = true end
end)
settings.onChange(function()
    state.resized = true
    Tiles.setWholeArea(settings.fog_of_war ~= true)
end)
Tiles.setWholeArea(settings.fog_of_war ~= true)

local DEATH_CLEAR_METERS, DEATH_LEAVE_METERS = 6, 25

local function checkDeath(here)
    local death = state.marks and state.marks.death
    if not death then return end
    local meters = math.sqrt((death.X - here.X) ^ 2 + (death.Y - here.Y) ^ 2) / 100
    if meters > DEATH_LEAVE_METERS then state.leftDeath = true end
    if state.leftDeath and meters <= DEATH_CLEAR_METERS then
        state.marks.death, state.leftDeath, state.markersAt = nil, false, -100
        saveMarks()
        log("death marker reached and cleared")
    end
end

Hub.events.on("death", function(event)
    local here = event.location
    if not here then return end
    loadMarks().death = { X = here.X, Y = here.Y, Z = here.Z }
    state.leftDeath = false
    saveMarks()
    log(string.format("death at %.0f %.0f %.0f", here.X, here.Y, here.Z))
end)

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

local function debugState()
    local legends = {}
    for _, marker in ipairs(state.list or {}) do
        if marker.legend then legends[marker.legend] = (legends[marker.legend] or 0) + 1 end
    end
    return {
        slot = state.slot, bigMap = BigMap.isOpen(), markers = legends, tiles = Tiles.debug(), scan = Scan.debug(),
        compass = View.debugCompass(state.holding == true),
    }
end

Hub.share({ addMarker = addMarker, removeMarker = removeMarker, debug = debugState })

local LOOT_COLORS = {
    unopened = { R = 0.85, G = 0.85, B = 0.8, A = 0.55 },
    full = { R = 0.95, G = 0.8, B = 0.35, A = 0.95 },
    empty = { R = 0.5, G = 0.5, B = 0.5, A = 0.6 },
}
local EXIT_REACH, OUTDOOR_HEIGHT, INDOOR_HEIGHT, TICK_SECONDS = 80000, 1000, 400, 1 / 120
local MINIMAP_MARGIN, SETTLE_DRAWS = 0.025, 3

local markerPool, markerRound = {}, 0

local function markers(here)
    local list = {}
    markerRound = markerRound + 1
    local function add(key, kind, spot, name, color, minor)
        local dx, dy = spot.X - here.X, spot.Y - here.Y
        local marker = markerPool[key]
        if not marker then
            marker = {}
            markerPool[key] = marker
        elseif marker.round == markerRound then
            marker = {}
        end
        marker.key, marker.kind, marker.X, marker.Y, marker.Z, marker.color, marker.name = key, kind, spot.X, spot.Y, spot.Z, color, name
        marker.pin, marker.small, marker.label, marker.bearing, marker.text = not minor, minor == "small", name ~= nil, nil, nil
        marker.round = markerRound
        if marker.pin then
            local meters = math.floor(math.sqrt(dx * dx + dy * dy + (spot.Z - here.Z) ^ 2) / 100 + 0.5)
            marker.bearing, marker.text = math.deg(math.atan(dy, dx)), string.format(T("%s %dm"), name, meters)
        end
        marker.legend = kind
        list[#list + 1] = marker
        return marker
    end
    for key, marker in pairs(external) do add("ext:" .. key, "external", marker, marker.label, marker.color) end
    local base = findBase()
    if base then add("base", "base", base, T("Base")) end
    local marks = loadMarks()
    for index, spot in ipairs(marks.marks) do add("mark" .. index, "mark", spot, T("Waypoint %d", index)) end
    if settings.death_marker and marks.death then add("death", "death", marks.death, T("Death")) end
    local groups = {
        loot = settings.loot_markers, places = settings.place_markers, exits = settings.exit_markers,
        creatures = settings.creature_markers, hazards = settings.hazard_markers, artifacts = settings.artifact_markers ~= "off",
    }
    local searched = settings.searched_containers
    local exit, exitDistance
    local height = Tiles.floor() == "out" and OUTDOOR_HEIGHT or INDOOR_HEIGHT
    Scan.each(groups, function(found, opened)
        if found.group ~= "exits" and math.abs(found.Z - here.Z) > height then return end
        if found.group == "exits" then
            local distance = (found.X - here.X) ^ 2 + (found.Y - here.Y) ^ 2
            if distance <= EXIT_REACH * EXIT_REACH and (not exit or distance < exitDistance) then exit, exitDistance = found, distance end
        elseif found.group == "creatures" then
            if Tiles.revealedAt(found) then add(found.key, found.kind, found, nil, nil, "small") end
        elseif Tiles.revealedAt(found) then
            if found.group == "loot" then
                local loot = opened == nil and (found.kind == "body" and "body" or "unopened") or (opened and "empty" or "full")
                local hidden = opened ~= nil and (searched == "hide" or (searched == "empty" and opened))
                if not hidden then add("loot" .. found.key, found.kind, found, nil, LOOT_COLORS[loot], "small").legend = loot end
            elseif found.group == "artifacts" then
                if valid(found.object) and (settings.artifact_markers == "all" or Scan.detected(found)) then
                    add("artifact" .. found.key, "artifact", found, found.title or T(found.name), nil, "minor")
                end
            elseif found.group == "hazards" then
                add(found.group .. found.key, found.kind, found, nil, nil, "minor")
            else
                add(found.group .. found.key, found.kind, found, T(found.name), nil, "minor")
            end
        end
    end)
    if exit then add("exit", "exit", exit, T(exit.name)) end
    for key, marker in pairs(markerPool) do
        if marker.round ~= markerRound then markerPool[key] = nil end
    end
    return list
end

local LEGEND = {
    { "mark", "Waypoint" }, { "base", "Base" }, { "death", "Death" }, { "exit", "Exit" }, { "place", "Trader or place" },
    { "unopened", "Not opened yet" }, { "full", "Still has items" }, { "empty", "Empty" }, { "body", "Body" },
    { "hazard", "Anomaly or radiation" }, { "artifact", "Artifact" }, { "hostile", "Hostile" }, { "person", "Person" }, { "animal", "Animal" },
    { "external", "From another mod" },
}

local legendCache = {}

local function legendOf(list)
    if legendCache.list == list then return legendCache.entries end
    local sample = {}
    for _, marker in ipairs(list) do
        if marker.legend and not sample[marker.legend] then sample[marker.legend] = marker end
    end
    local entries = {}
    for _, entry in ipairs(LEGEND) do
        local marker = sample[entry[1]]
        if marker then entries[#entries + 1] = { key = entry[1], label = T(entry[2]), color = View.colorOf(marker) } end
    end
    legendCache.list, legendCache.entries = list, entries
    return entries
end

local function clickMap(worldX, worldY, hit)
    local marks = loadMarks().marks
    if hit and hit.kind == "death" then
        state.marks.death = nil
    elseif hit then
        table.remove(marks, tonumber(hit.key:match("%d+")))
    else
        local pawn = playerPawn()
        local here = pawn and try(function() return pawn:K2_GetActorLocation() end)
        if #marks >= MARK_LIMIT then table.remove(marks, 1) end
        marks[#marks + 1] = { X = worldX, Y = worldY, Z = here and here.Z or 0 }
    end
    saveMarks()
    state.markersAt = -100
end

local function toggleMap(hud, pawn, here, menuOpen)
    local wanted = state.toggleMap
    state.toggleMap = nil
    if BigMap.isOpen() then
        if wanted or state.closeMap or menuOpen then
            BigMap.close()
            log(string.format("large map closed: key=%s esc=%s inventory=%s paused=%s", tostring(wanted == true), tostring(state.closeMap == true),
                tostring(state.inventoryOpen == true), tostring(menuOpen and not state.inventoryOpen)))
        end
    elseif wanted and not menuOpen then
        local view = View.screen(pawn)
        if view then BigMap.open(hud, pawn, view, View.templates(hud) or {}, here, T) else log("large map: no screen size") end
    elseif wanted then
        log("large map: not opened while a menu is open")
    end
    state.closeMap = nil
end

local function shareScreen(bigMap, minimap)
    if not Hub.layout then return end
    if state.claimed ~= bigMap then
        state.claimed = bigMap
        if bigMap then Hub.layout.claim("bigmap") else Hub.layout.release("bigmap") end
    end
    local share = minimap and (MINIMAP_MARGIN + settings.map_size) or nil
    if state.reserved ~= share then
        state.reserved = share
        if share then Hub.layout.reserve("minimap", "right", share) else Hub.layout.unreserve("minimap") end
    end
end

local function forgetWorld(live)
    BigMap.destroy()
    if live then View.destroy() else View.forget() end
    shareScreen(false, false)
    Scan.reset()
    Tiles.reset()
    state.slot, state.marks, state.slotAt, state.player, state.list = nil, nil, -100, nil, {}
end

local stepOptions = {}

local function readHud(player) return get(player, "PlayerHUD") end
local function readController(pawn) return call(pawn, "GetController") end

local function tick()
    local player = playerInventory()
    local hud = player and cached("hudObject", readHud, player)
    local pawn = playerPawn()
    if not valid(hud) or not pawn then
        if state.world then
            state.world, state.worldHud, state.worldPawn = nil, nil, nil
            forgetWorld(valid(hud))
        end
        return
    end
    local hudAddress, pawnAddress = hud:GetAddress(), pawn:GetAddress()
    if not state.world or state.worldHud ~= hudAddress or state.worldPawn ~= pawnAddress then
        if state.world then forgetWorld(true) end
        state.world, state.worldHud, state.worldPawn = true, hudAddress, pawnAddress
    end
    if not valid(state.gameplay) then state.gameplay = StaticFindObject("/Script/Engine.Default__GameplayStatics") end
    local gameplay = state.gameplay
    state.ticks = (state.ticks or 0) + 1
    if state.ticks % MENU_TICKS == 1 or state.menuOpen == nil or BigMap.isOpen() or state.toggleMap then
        local paused = valid(gameplay) and call(gameplay, "IsGamePaused", pawn) == true
        state.inventoryOpen = get(player, "InventoryOpen") == true
        state.menuOpen = paused or state.inventoryOpen
    end
    local menuOpen = state.menuOpen
    local here = call(pawn, "K2_GetActorLocation")
    local controller = cached("controllerObject", readController, pawn)
    local rotation = valid(controller) and get(controller, "ControlRotation")
    if not here or not rotation then
        if BigMap.isOpen() then log("large map closed: no player position or view") end
        BigMap.close()
        return
    end
    toggleMap(hud, pawn, here, menuOpen)
    local open = BigMap.isOpen()
    shareScreen(open, settings.minimap and not menuOpen and not open)
    local compassShown = settings.compass and (not settings.compass_held or holdingCompass(pawn))
    local options = stepOptions
    options.compass, options.compassShown, options.minimap, options.mapSize = settings.compass, compassShown, settings.minimap, settings.map_size
    options.hidden, options.resized = menuOpen or open, state.resized
    state.resized = false
    local showing = View.step(hud, pawn, options, T)
    if not showing and not open then
        Tiles.save()
        if state.slot and (state.inventoryOpen or Scan.watching()) then Scan.update(here, os.clock(), state.slot, state.inventoryOpen == true, false) end
        return
    end
    local facing = rotation.Yaw
    local now = os.clock()
    if now - state.markersAt >= MARKER_SECONDS then
        state.markersAt = now
        state.list = markers(here)
    end
    loadMarks()
    checkDeath(here)
    if not state.slot then return end
    local reach = settings.map_range * 100 * REACH_SHARE
    Tiles.update(hud, pawn, here, reach, state.slot, now)
    Scan.update(here, now, state.slot, state.inventoryOpen == true, settings.creature_markers)
    if Tiles.needsGeneration() and Scan.ready() then Tiles.checkGeneration(Scan.fingerprints(Tiles.REGION)) end
    if open then
        local center, wide = BigMap.center(), BigMap.reach()
        Tiles.fill(pawn, here, center, wide, now)
        BigMap.step(pawn, here, facing, Tiles.visible(center, wide), Tiles.SIZE, state.list, View.colorOf, clickMap, legendOf(state.list))
        return
    end
    local drawn = state.drawn
    local still = drawn.X == here.X and drawn.Y == here.Y and drawn.Z == here.Z and drawn.facing == facing and drawn.list == state.list
        and drawn.compass == compassShown and not options.resized
    drawn.left = still and drawn.left - 1 or SETTLE_DRAWS
    if drawn.left <= 0 then return end
    drawn.X, drawn.Y, drawn.Z, drawn.facing, drawn.list, drawn.compass = here.X, here.Y, here.Z, facing, state.list, compassShown
    if compassShown then View.updateCompass(facing, state.list, northBearing(pawn, here)) end
    if settings.minimap then
        View.updateMap(here, settings.map_rotate and facing or View.NORTH_YAW, settings.map_range, Tiles.visible(here, reach), Tiles.SIZE, state.list, facing)
    end
end

local reported = false
local lastTick = -100
LoopInGameThreadAfterFrames(1, function()
    local now = os.clock()
    if now - lastTick < TICK_SECONDS then return end
    lastTick = now
    local ok, problem = pcall(tick)
    if not ok and not reported then
        reported = true
        log("tick failed: " .. tostring(problem))
    end
end)

Hub.onUnload(function()
    BigMap.destroy()
    Scan.reset()
    View.destroy()
    Tiles.reset()
end)
log("START")
