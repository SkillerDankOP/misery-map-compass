local Scan = {}

local UI = Hub.ui
local valid, try = UI.valid, UI.try

local SCAN_SECONDS, OPEN_SECONDS, RESOLVE_PER_FRAME, CREATURES_PER_FRAME = 5, 0.3, 12, 4
local SCAN_PER_FRAME, BODIES_PER_FRAME, BODY_TICKS = 40, 2, 10
local CREATURE_REACH = 8000
local STORAGE_CLASS = "/Game/SurvivalGameKitV2/Blueprints/BuildParts/BP_MasterStorageBuildPart.BP_MasterStorageBuildPart_C"
local OCCUPIED = "Occupied_7_0F396F8C4E8A3B8E24C3BF9D4E366AAC"
local GENERATED = "/WorldGeneration/"
local PLAYER_OWNERS = { BP_SGKController_C = true, BP_GlobalInventoryManager_C = true }
local CONTAINER_NAME = "ContainerName_12_EE9C9F0B4A29370B9E8EF09A188E8C15"
local ANIMALS = { "Deer", "Boar", "Bat", "Dwarf", "Dog", "Wolf", "Rat", "Swamper" }

local STATICS = {
    BP_DungeonDoor_C = { kind = "exit", name = "Exit", group = "exits" },
    BP_ExpeditionDoor_C = { kind = "exit", name = "Expeditions", group = "exits" },
    BP_Vasya_C = { kind = "place", name = "Tailor", group = "places" },
    BP_Medic_C = { kind = "place", name = "Medic", group = "places" },
    BP_Technician_C = { kind = "place", name = "Technician", group = "places" },
    BP_GunDealerReal_C = { kind = "place", name = "Gun dealer", group = "places" },
    BP_Barman_C = { kind = "place", name = "Barman", group = "places" },
    BP_ResourseSaler_C = { kind = "place", name = "Resource trader", group = "places" },
    BP_Hunter_C = { kind = "place", name = "Hunter", group = "places" },
    BP_WellInteracion_C = { kind = "place", name = "Well", group = "places" },
    BP_CraftingBenchWorld_C = { kind = "place", name = "Workbench", group = "places" },
    BP_UAZCar_C = { kind = "place", name = "Car", group = "places" },
    BP_AnomalyZone_C = { kind = "hazard", name = "Anomaly", group = "hazards" },
    BP_Tramplin_Anomaly_C = { kind = "hazard", name = "Anomaly", group = "hazards" },
    BP_TeleportAnomaly_C = { kind = "hazard", name = "Anomaly", group = "hazards" },
    BP_RadioactiveWaste_C = { kind = "hazard", name = "Radiation", group = "hazards" },
    BP_InsanityZone_C = { kind = "hazard", name = "Anomaly", group = "hazards" },
    BP_DamageZone_C = { kind = "hazard", name = "Anomaly", group = "hazards" },
    BP_ArtifactSpawner_C = { kind = "artifact", name = "Artifact", group = "artifacts" },
}
local SKIPPED_OWNERS = {
    BP_GlobalInventoryManager_C = true, BP_SGKController_C = true, BP_SGKMasterCharacter_C = true, BP_DungeonDoor_C = true,
    BP_Vasya_C = true, BP_Medic_C = true, BP_Technician_C = true, BP_GunDealerReal_C = true, BP_Barman_C = true,
    BP_ResourseSaler_C = true, BP_Hunter_C = true, BP_ConstructionStation_C = true, BP_INCINERATOR_C = true,
}

local state = {
    found = {}, queue = {}, queued = {}, scanAt = -100, openAt = -100, storageClass = nil,
    creatures = {}, creatureList = {}, creatureIndex = 1, opened = {}, sessionOpened = {}, slot = nil,
    job = nil, bodies = {}, bodyIndex = 0, watch = {}, closedAt = nil,
}

local function className(object)
    return UI.className(object) or ""
end

local function keyOf(spot)
    return string.format("%d,%d,%d", math.floor(spot.X / 10 + 0.5), math.floor(spot.Y / 10 + 0.5), math.floor(spot.Z / 10 + 0.5))
end

local SAVE_SECONDS, CLOSED_SECONDS = 5, 3

local function openedName(slot) return "opened-" .. slot .. ".txt" end

local function saveOpened()
    if not state.slot or not state.openedDirty then return end
    state.openedDirty, state.savedAt = false, os.clock()
    local lines = {}
    for key, empty in pairs(state.opened) do lines[#lines + 1] = key .. " " .. (empty and "1" or "0") end
    table.sort(lines)
    Hub.writeData(openedName(state.slot), table.concat(lines, "\n") .. "\n")
end

local function loadOpened(slot)
    saveOpened()
    state.slot, state.opened, state.sessionOpened, state.openedDirty, state.savedAt = slot, {}, {}, false, os.clock()
    for line in ((slot and Hub.readData(openedName(slot))) or ""):gmatch("[^\r\n]+") do
        local key, empty = line:match("^(%-?%d+,%-?%d+,%-?%d+) ([01])$")
        if key then state.opened[key] = empty == "1" end
    end
end

local function moved(found, object, kind)
    local actor = object
    if kind == "inventory" then
        actor = try(function() return object:GetOwner() end)
        if not valid(actor) then return false end
    end
    local spot = try(function() return actor:K2_GetActorLocation() end)
    return spot ~= nil and keyOf(spot) ~= found.key
end

local function enqueue(object, kind)
    local address = object:GetAddress()
    if state.queued[address] then return address, false end
    local found = state.found[address]
    local checked = found and not found.ai
    if checked and moved(found, object, kind) then state.found[address], found = nil, nil end
    if found ~= nil then return address, checked end
    state.queued[address] = true
    state.queue[#state.queue + 1] = { object = object, address = address, kind = kind }
    return address, checked
end

local function dead(character)
    local component = try(function() return character.BP_AIComponent end)
    if not valid(component) then return nil end
    return try(function() return component.Dead end) == true
end

local function storageClass()
    if not valid(state.storageClass) then state.storageClass = StaticFindObject(STORAGE_CLASS) end
    return state.storageClass
end

local function usedCells(inventory)
    local used = 0
    pcall(function()
        inventory.Inventory:ForEach(function(_, wrapped)
            if wrapped:get()[OCCUPIED] then used = used + 1 end
        end)
    end)
    return used
end

local function resolveContainer(inventory)
    local owner = try(function() return inventory:GetOwner() end)
    if not valid(owner) then return false end
    local ownerClass = className(owner)
    if SKIPPED_OWNERS[ownerClass] then return false end
    local storage = storageClass()
    local generated = (try(function() return owner:GetFullName() end) or ""):find(GENERATED, 1, true) ~= nil
    local owners = try(function() return owner.Owners:GetArrayNum() end) or 0
    if valid(storage) and try(function() return owner:IsA(storage) end) == true and not generated and owners > 0 then return false end
    local spot = try(function() return owner:K2_GetActorLocation() end)
    if not spot then return nil end
    local character = try(function() return owner.BP_AIComponent end)
    local kind = (valid(character) or ownerClass:find("DeadBody", 1, true)) and "body" or "container"
    local name = try(function() return inventory.InventoryDetails[CONTAINER_NAME] end)
    local key = keyOf(spot)
    if generated and state.opened[key] ~= nil then state.opened[key], state.openedDirty = nil, true end
    return {
        kind = kind, group = "loot", X = spot.X, Y = spot.Y, Z = spot.Z, key = key, owner = owner,
        name = type(name) == "string" and name or "", ai = valid(character), generated = generated,
    }
end

local function resolve(entry)
    if not valid(entry.object) then return false end
    if entry.kind == "inventory" then return resolveContainer(entry.object) end
    local spot = try(function() return entry.object:K2_GetActorLocation() end)
    if not spot then return nil end
    local info = STATICS[entry.kind]
    local found = { kind = info.kind, group = info.group, X = spot.X, Y = spot.Y, Z = spot.Z, key = keyOf(spot), name = info.name }
    if info.kind == "artifact" then
        found.object = entry.object
        found.title = try(function() return entry.object.Name:ToString() end)
    end
    return found
end

function Scan.detected(found)
    return valid(found.object) and try(function() return found.object.Visible end) == true
end

local SOURCES = { "BP_MasterInventory_C" }
for class in pairs(STATICS) do SOURCES[#SOURCES + 1] = class end
table.sort(SOURCES)

local function startScan()
    state.job = { source = 1, objects = nil, index = 1, seen = {} }
end

local function stepScan()
    local job = state.job
    local budget = SCAN_PER_FRAME
    while budget > 0 do
        if not job.objects then
            local class = SOURCES[job.source]
            if not class then
                for address in pairs(state.found) do
                    if not job.seen[address] then state.found[address] = nil end
                end
                state.job = nil
                return
            end
            job.objects, job.index, job.kind = FindAllOf(class) or {}, 1, class == "BP_MasterInventory_C" and "inventory" or class
            return
        end
        local object = job.objects[job.index]
        if object == nil then
            job.objects, job.source = nil, job.source + 1
        else
            job.index = job.index + 1
            local checked = false
            if valid(object) then
                local address
                address, checked = enqueue(object, job.kind)
                job.seen[address] = true
            end
            budget = budget - (checked and 2 or 1)
        end
    end
end

local function refreshCreatures()
    local list, alive = {}, {}
    for _, character in ipairs(FindAllOf("BP_MasterAICharacter_C") or {}) do
        if valid(character) then
            list[#list + 1] = character
            alive[character:GetAddress()] = true
        end
    end
    for address in pairs(state.creatures) do
        if not alive[address] then state.creatures[address] = nil end
    end
    state.creatureList, state.creatureIndex = list, 1
end

local function checkBodies()
    local bodies = state.bodies
    if not bodies or #bodies == 0 then return end
    for _ = 1, math.min(BODIES_PER_FRAME, #bodies) do
        state.bodyIndex = state.bodyIndex % #bodies + 1
        local found = bodies[state.bodyIndex]
        found.dead = valid(found.owner) and dead(found.owner) == true
        if found.dead then
            local spot = try(function() return found.owner:K2_GetActorLocation() end)
            if spot then found.X, found.Y, found.Z = spot.X, spot.Y, spot.Z end
        end
    end
end

local function drainQueue()
    local done = 0
    while done < RESOLVE_PER_FRAME and #state.queue > 0 do
        local entry = table.remove(state.queue)
        state.queued[entry.address] = nil
        local result = resolve(entry)
        if result then
            state.found[entry.address] = result
            if result.ai then state.bodies[#state.bodies + 1] = result end
        end
        if result == false then state.found[entry.address] = false end
        done = done + 1
    end
end

local function trackCreatures(here)
    local list = state.creatureList
    for _ = 1, math.min(CREATURES_PER_FRAME, #list) do
        local index = state.creatureIndex
        state.creatureIndex = index % #list + 1
        local character = list[index]
        if valid(character) then
            local address = character:GetAddress()
            local spot = try(function() return character:K2_GetActorLocation() end)
            local close = spot and (spot.X - here.X) ^ 2 + (spot.Y - here.Y) ^ 2 <= CREATURE_REACH * CREATURE_REACH
            if close and not dead(character) then
                local name = className(character)
                local animal = false
                for _, word in ipairs(ANIMALS) do
                    if name:find(word, 1, true) then animal = true end
                end
                local component = try(function() return character.BP_AIComponent end)
                local fighting = valid(component) and try(function() return component.Combat end) == true
                state.creatures[address] = { X = spot.X, Y = spot.Y, Z = spot.Z, kind = fighting and "hostile" or (animal and "animal" or "person") }
            else
                state.creatures[address] = nil
            end
        end
    end
end

local function openInventories()
    local list = {}
    for _, class in ipairs({ "BP_ContainerWindow_C", "BP_InventoryPanel_C" }) do
        for _, widget in ipairs(FindAllOf(class) or {}) do
            if valid(widget) and try(function() return widget:IsVisible() end) == true then
                local inventory = try(function() return widget.InventoryComponent end)
                local owner = valid(inventory) and try(function() return inventory:GetOwner() end)
                if valid(owner) and not PLAYER_OWNERS[className(owner)] then list[#list + 1] = inventory end
            end
        end
    end
    return list
end

local function recordOpened(found, inventory)
    local empty = usedCells(inventory) == 0
    if found.generated then
        state.sessionOpened[found.key] = empty
    elseif state.opened[found.key] ~= empty then
        state.opened[found.key], state.openedDirty = empty, true
    end
end

local function openedOf(found)
    if found.generated then return state.sessionOpened[found.key] end
    return state.opened[found.key]
end

local function trackOpened()
    for _, inventory in ipairs(openInventories()) do
        local address = inventory:GetAddress()
        local found = state.found[address]
        if found and not found.ai and moved(found, inventory, "inventory") then found = nil end
        if found == nil then
            found = resolveContainer(inventory)
            state.found[address] = found or false
        end
        if found then
            recordOpened(found, inventory)
            state.watch[address] = { found = found, inventory = inventory }
        end
    end
end

local function recheckClosed(now)
    state.closedAt = state.closedAt or now
    for address, entry in pairs(state.watch) do
        if valid(entry.inventory) then recordOpened(entry.found, entry.inventory) else state.watch[address] = nil end
    end
    if now - state.closedAt >= CLOSED_SECONDS then state.watch, state.closedAt = {}, nil end
end

function Scan.watching()
    return next(state.watch) ~= nil
end

function Scan.update(here, now, slot, inventoryOpen, creatures)
    if slot ~= state.slot then loadOpened(slot) end
    if now - state.scanAt >= SCAN_SECONDS and not state.job then
        state.scanAt = now
        startScan()
        refreshCreatures()
        local bodies = {}
        for _, found in pairs(state.found) do
            if found and found.ai then bodies[#bodies + 1] = found end
        end
        state.bodies, state.bodyIndex = bodies, 0
    end
    if state.job then stepScan() end
    drainQueue()
    state.ticks = (state.ticks or 0) + 1
    if state.ticks % BODY_TICKS == 0 then checkBodies() end
    if creatures then trackCreatures(here) end
    if now - state.openAt >= OPEN_SECONDS then
        if inventoryOpen then
            state.openAt, state.closedAt = now, nil
            trackOpened()
        elseif next(state.watch) then
            state.openAt = now
            recheckClosed(now)
        end
    end
    if state.openedDirty and now - (state.savedAt or -100) >= SAVE_SECONDS then saveOpened() end
end

function Scan.each(groups, visit)
    for _, found in pairs(state.found) do
        if found and groups[found.group] then
            if found.ai and not found.dead then found = nil end
            if found then
                visit(found, openedOf(found))
            end
        end
    end
    if groups.creatures then
        for address, creature in pairs(state.creatures) do visit({ kind = creature.kind, group = "creatures", X = creature.X, Y = creature.Y, Z = creature.Z, key = "npc" .. address }, nil) end
    end
end

function Scan.ready()
    return state.scanAt > -100 and state.job == nil and #state.queue == 0
end

function Scan.fingerprints(regionSize)
    local keys = {}
    for _, found in pairs(state.found) do
        if found and found.generated and not found.ai then
            local tile = math.floor(found.X / regionSize) .. "_" .. math.floor(found.Y / regionSize)
            keys[tile] = keys[tile] or {}
            table.insert(keys[tile], found.key)
        end
    end
    local result = {}
    for tile, list in pairs(keys) do
        table.sort(list)
        result[tile] = table.concat(list, ";")
    end
    return result
end

function Scan.debug()
    local kinds, opened, creatures = {}, 0, 0
    for _, found in pairs(state.found) do
        if found then kinds[found.kind] = (kinds[found.kind] or 0) + 1 end
    end
    for _ in pairs(state.opened) do opened = opened + 1 end
    for _ in pairs(state.creatures) do creatures = creatures + 1 end
    return { found = kinds, opened = opened, creatures = creatures, queued = #state.queue, scanning = state.job ~= nil }
end

function Scan.reset()
    saveOpened()
    state.found, state.queue, state.queued, state.creatures, state.creatureList, state.scanAt = {}, {}, {}, {}, {}, -100
    state.job, state.bodies, state.bodyIndex, state.opened, state.sessionOpened, state.slot = nil, {}, 0, {}, {}, nil
    state.watch, state.closedAt = {}, nil
end

return Scan
