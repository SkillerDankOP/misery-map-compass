local Tiles = {}

local UI = Hub.ui
local Safe = require("safe")
local valid, try, call, get = Safe.valid, UI.try, Safe.call, Safe.get

local TILE, TARGET_SIZE, CELLS, TARGET_FORMAT = 20000, 1024, 32, 3
local ORTHOGRAPHIC, BASE_COLOR, LOD_FACTOR, ADDITIVE = 1, 7, 3, 3
local SKY_HEIGHT, OUTDOOR_DEPTH, INDOOR_DEPTH = 4000, 8000, 2500
local CEILING_REACH, CEILING_MIN, CEILING_GAP, TRACE_CHANNEL, PROBE_OFFSET, SKY_HITS, DEFAULT_CEILING = 1200, 100, 5, 0, 150, 2, 250
local FLOOR_BAND, FLOOR_SLACK, MODE_CHECKS = 350, 250, 3
local REVEAL_RADIUS, NEAR_REVEAL = 3500, 400
local EYE_HEIGHT, SIGHT_RISE, SIGHT_PER_FRAME, BLOCK_RESET = 60, 0.08, 3, 300
local FILL_SECONDS, REFRESH_SECONDS, REGION = 0.1, 180, 5000
local CAPTURE_SECONDS, REVEAL_SECONDS, MODE_SECONDS, SAVE_SECONDS, TILE_LIMIT = 0.3, 0.25, 0.2, 10, 24
local PLACEHOLDER_MATERIAL, PLACEHOLDERS_PER_FRAME = "/Engine/BasicShapes/BasicShapeMaterial.BasicShapeMaterial", 40
local FOG = { R = 0.035, G = 0.035, B = 0.03, A = 1 }
local BRIGHT = { R = 1.35, G = 1.35, B = 1.35, A = 1 }
local NO_COLOR = { R = 0, G = 0, B = 0, A = 0 }
local IDENTITY = { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = { X = 0, Y = 0, Z = 0 }, Scale3D = { X = 1, Y = 1, Z = 1 } }
local HIDDEN_FLAGS = {
    "Lighting", "PostProcessing", "Fog", "VolumetricFog", "Atmosphere", "Particles", "InstancedGrass", "Decals", "Translucency",
    "DynamicShadows", "AmbientOcclusion", "SkyLighting", "Bloom", "AntiAliasing", "TemporalAA", "MotionBlur",
    "ScreenSpaceReflections", "LumenGlobalIllumination", "LumenReflections", "DistanceFieldAO", "ContactShadows",
    "VolumetricLightmap", "ReflectionEnvironment", "SkeletalMeshes",
}

Tiles.SIZE = TILE
Tiles.REGION = REGION

local state = {
    tiles = {}, count = 0, hud = nil, pawn = nil, revealed = {}, slot = nil,
    mode = nil, pending = nil, pendingCount = 0, band = nil, ceiling = nil,
    captureAt = -100, revealAt = -100, modeAt = -100, saveAt = -100, dirty = false, wholeArea = false, used = 0,
    candidates = {}, blocked = {}, blockedFrom = nil, placeholders = {}, placeholderJob = nil,
}

local function library(name)
    local object = StaticFindObject("/Script/Engine.Default__" .. name)
    if valid(object) then return object end
end

local function keyOf(tx, ty, floor) return tx .. "_" .. ty .. "_" .. floor end

local function revealName() return "reveal-" .. state.slot .. ".txt" end

local function loadRevealed(slot)
    state.slot, state.revealed, state.sigs, state.sigsChecked, state.dirty = slot, {}, {}, false, false
    for line in (Hub.readData(revealName()) or ""):gmatch("[^\r\n]+") do
        local key, cells = line:match("^(%-?%d+_%-?%d+_[%w%-]+)%s+(%S+)")
        local sigTile, sig = line:match("^sig%s+(%-?%d+_%-?%d+)%s+(%S+)")
        if sigTile then state.sigs[sigTile] = sig end
        if key then
            local set = {}
            for index in cells:gmatch("%d+") do set[tonumber(index)] = true end
            state.revealed[key] = set
        end
    end
end

function Tiles.save()
    if not state.slot or not state.dirty then return end
    local lines = {}
    for key, set in pairs(state.revealed) do
        local cells = {}
        for index in pairs(set) do cells[#cells + 1] = index end
        table.sort(cells)
        if #cells > 0 then lines[#lines + 1] = key .. " " .. table.concat(cells, ",") end
    end
    for tile, sig in pairs(state.sigs or {}) do lines[#lines + 1] = "sig " .. tile .. " " .. sig end
    table.sort(lines)
    if Hub.writeData(revealName(), table.concat(lines, "\n") .. "\n") then state.dirty = false end
end

local function destroy(component)
    if valid(component) then pcall(function() component:K2_DestroyComponent(component) end) end
end

local function release(tile)
    destroy(tile.capture)
    destroy(tile.pin)
end

local function drop(tile)
    release(tile)
    if state.tiles[tile.key] == tile then
        state.tiles[tile.key] = nil
        state.count = state.count - 1
    end
end

function Tiles.reset()
    Tiles.save()
    for _, tile in pairs(state.tiles) do release(tile) end
    state.tiles, state.count, state.pawn, state.hud = {}, 0, nil, nil
    state.candidates, state.blocked, state.blockedFrom, state.sigsChecked = {}, {}, nil, false
    state.mode, state.pending, state.pendingCount, state.band, state.shelter = nil, nil, 0, nil, nil
    state.placeholders, state.placeholderJob = {}, nil
end

local function newTarget(world, clear)
    local rendering = library("KismetRenderingLibrary")
    local target = rendering and try(function() return rendering:CreateRenderTarget2D(world, TARGET_SIZE, TARGET_SIZE, TARGET_FORMAT, clear, false, false) end)
    if valid(target) then return target end
end

local function component(pawn, target, configure)
    local class = StaticFindObject("/Script/Engine.SceneCaptureComponent2D")
    local capture = valid(class) and try(function() return pawn:AddComponentByClass(class, false, IDENTITY, false) end)
    if not valid(capture) then return nil end
    local ok = pcall(function()
        capture.bCaptureEveryFrame = false
        capture.bCaptureOnMovement = false
        if configure then
            capture.ProjectionType = ORTHOGRAPHIC
            capture.CaptureSource = BASE_COLOR
            capture.LODDistanceFactor = LOD_FACTOR
            capture.OrthoWidth = TILE
            local flags = capture.ShowFlagSettings
            for index, name in ipairs(HIDDEN_FLAGS) do flags[index] = { ShowFlagName = name, Enabled = false } end
        end
        capture.TextureTarget = target
    end)
    if not ok then
        destroy(capture)
        return nil
    end
    if configure then
        pcall(function() capture:HideActorComponents(pawn, true) end)
        for _, actor in ipairs(state.placeholders) do
            if valid(actor) then pcall(function() capture:HideActorComponents(actor, false) end) end
        end
    end
    return capture
end

-- WHY: the level keeps visible blockout boxes in the engine's white BasicShapeMaterial beside the playable ground,
-- and BaseColor captures drew them as white blocks; captures wait until they are found and hidden.
local function findPlaceholders()
    local job = state.placeholderJob
    if job == true then return true end
    if not job then
        local material = StaticFindObject(PLACEHOLDER_MATERIAL)
        state.placeholderJob = { objects = FindAllOf("StaticMeshActor") or {}, index = 1, material = valid(material) and material:GetAddress() or nil }
        return false
    end
    for _ = 1, PLACEHOLDERS_PER_FRAME do
        local actor = job.material and job.objects[job.index]
        if not actor then
            state.placeholderJob = true
            return true
        end
        job.index = job.index + 1
        local shown = valid(actor) and get(actor, "bHidden") == false
        local mesh = shown and get(actor, "StaticMeshComponent")
        local material = valid(mesh) and call(mesh, "GetMaterial", 0)
        if valid(material) and material:GetAddress() == job.material then
            state.placeholders[#state.placeholders + 1] = actor
            for _, tile in pairs(state.tiles) do
                local capture = tile.capture
                if valid(capture) then pcall(function() capture:HideActorComponents(actor, false) end) end
            end
        end
    end
    return false
end

local foliageClasses = {}

local function foliage(hit)
    local handle = get(hit, "Component")
    local struck = handle ~= nil and call(handle, "Get")
    local owner = valid(struck) and call(struck, "GetOwner")
    local class = valid(owner) and call(owner, "GetClass")
    if not valid(class) then return false end
    local address = class:GetAddress()
    local known = foliageClasses[address]
    if known == nil then
        known = UI.className(owner) == "InstancedFoliageActor"
        foliageClasses[address] = known
    end
    return known
end

local NO_IGNORED = {}
-- WHY: five ceiling traces every 0.2 s were the largest garbage source left (each fills a hit table of ~2.5 KB);
-- a player standing still under static geometry gets the same answer, so it is reused for a second.
local SHELTER_SECONDS, STILL_DISTANCE = 1, 1
local ceilingEnd, probeSpot = { X = 0, Y = 0, Z = 0 }, { X = 0, Y = 0, Z = 0 }
local PROBES = { { 0, 0 }, { PROBE_OFFSET, 0 }, { -PROBE_OFFSET, 0 }, { 0, PROBE_OFFSET }, { 0, -PROBE_OFFSET } }

local function traceUp(kismet, pawn, spot, hit)
    kismet:LineTraceSingle(pawn, spot, ceilingEnd, TRACE_CHANNEL, false, NO_IGNORED, 0, hit, true, NO_COLOR, NO_COLOR, 0)
end

local ceilingHit = {}

local function ceiling(pawn, spot)
    local kismet = library("KismetSystemLibrary")
    if not kismet then return nil end
    local hit = ceilingHit
    ceilingEnd.X, ceilingEnd.Y, ceilingEnd.Z = spot.X, spot.Y, spot.Z + CEILING_REACH
    local ok = pcall(traceUp, kismet, pawn, spot, hit)
    if not ok or not hit.bBlockingHit or foliage(hit) then return "sky" end
    if type(hit.Distance) == "number" and hit.Distance > CEILING_MIN then return hit.Distance end
    return "inside"
end

local function sheltered(pawn, here)
    local lowest, sky = nil, 0
    for _, offset in ipairs(PROBES) do
        probeSpot.X, probeSpot.Y, probeSpot.Z = here.X + offset[1], here.Y + offset[2], here.Z
        local result = ceiling(pawn, probeSpot)
        if result == "sky" then
            sky = sky + 1
        elseif type(result) == "number" then
            lowest = math.min(lowest or result, result)
        end
    end
    if sky >= SKY_HITS then return nil end
    return lowest or DEFAULT_CEILING
end

local function updateMode(pawn, here, now)
    if now - state.modeAt < MODE_SECONDS and state.mode then return end
    state.modeAt = now
    local shelter = state.shelter
    local still = shelter and now - shelter.at < SHELTER_SECONDS and math.abs(here.X - shelter.X) < STILL_DISTANCE
        and math.abs(here.Y - shelter.Y) < STILL_DISTANCE and math.abs(here.Z - shelter.Z) < STILL_DISTANCE
    if not still then
        shelter = shelter or {}
        shelter.roof, shelter.at, shelter.X, shelter.Y, shelter.Z = sheltered(pawn, here), now, here.X, here.Y, here.Z
        state.shelter = shelter
    end
    local roof = shelter.roof
    local wanted = roof and "in" or "out"
    if wanted ~= state.mode then
        if state.pending == wanted then state.pendingCount = state.pendingCount + 1 else state.pending, state.pendingCount = wanted, 1 end
        if state.mode == nil or state.pendingCount >= MODE_CHECKS then
            state.mode, state.pending, state.pendingCount, state.band = wanted, nil, 0, nil
        end
    else
        state.pending, state.pendingCount = nil, 0
    end
    if state.mode == "in" then
        if roof then state.ceiling = roof end
        if not state.band or math.abs(here.Z - state.band * FLOOR_BAND) > FLOOR_SLACK then state.band = math.floor(here.Z / FLOOR_BAND + 0.5) end
    end
end

function Tiles.floor()
    if state.mode == "in" and state.band then return "f" .. state.band end
    return "out"
end

local function bounds(tile)
    return tile.tx * TILE, tile.ty * TILE
end

local function drawCells(tile, cells)
    local rendering = library("KismetRenderingLibrary")
    if not rendering or not valid(tile.display) or not valid(tile.source) or not valid(state.pawnObject) then return end
    local canvasOut, sizeOut, context = {}, {}, {}
    local ok = pcall(function() rendering:BeginDrawCanvasToRenderTarget(state.pawnObject, tile.display, canvasOut, sizeOut, context) end)
    if not ok then return end
    local canvas = canvasOut.Canvas
    if valid(canvas) and valid(context.RenderTarget) then
        local step, share = TARGET_SIZE / CELLS, 1 / CELLS
        pcall(function()
            for _, index in ipairs(cells) do
                local row, column = index // CELLS, index % CELLS
                canvas:K2_DrawTexture(tile.source, { X = column * step, Y = row * step }, { X = step, Y = step },
                    { X = column * share, Y = row * share }, { X = share, Y = share }, BRIGHT, ADDITIVE, 0, { X = 0.5, Y = 0.5 })
            end
        end)
    end
    pcall(function() rendering:EndDrawCanvasToRenderTarget(state.pawnObject, context) end)
end

local function allCells()
    local cells = {}
    for index = 0, CELLS * CELLS - 1 do cells[#cells + 1] = index end
    return cells
end

local function paint(tile)
    if not tile.captured then return end
    if state.wholeArea then
        drawCells(tile, allCells())
        return
    end
    local set = state.revealed[tile.key]
    if not set then return end
    local cells = {}
    for index in pairs(set) do cells[#cells + 1] = index end
    if #cells > 0 then drawCells(tile, cells) end
end

local function evict()
    if state.count < TILE_LIMIT then return true end
    local oldest
    for _, tile in pairs(state.tiles) do
        if tile.used < state.used - 1 and (not oldest or tile.used < oldest.used) then oldest = tile end
    end
    if not oldest then return false end
    drop(oldest)
    return true
end

local function tileAt(pawn, tx, ty, floor)
    local key = keyOf(tx, ty, floor)
    local tile = state.tiles[key]
    if tile then
        tile.used = state.used
        return tile
    end
    if state.frame == state.createdFrame then return nil end
    state.createdFrame = state.frame
    if not evict() then return nil end
    local source, display = newTarget(pawn, NO_COLOR), newTarget(pawn, FOG)
    if not source or not display then return nil end
    tile = { key = key, tx = tx, ty = ty, floor = floor, source = source, display = display, captured = false, used = state.used }
    tile.capture, tile.pin = component(pawn, source, true), component(pawn, display, false)
    if not tile.capture or not tile.pin then
        release(tile)
        return nil
    end
    state.tiles[key] = tile
    state.count = state.count + 1
    return tile
end

local function capture(pawn, tile, here)
    local component = tile.capture
    if not valid(component) or not valid(tile.display) then
        drop(tile)
        return false
    end
    local x, y = bounds(tile)
    local indoor = tile.floor ~= "out"
    local height = indoor and math.max(CEILING_MIN, (state.ceiling or CEILING_MIN) - CEILING_GAP) or SKY_HEIGHT
    local ok = pcall(function()
        component.MaxViewDistanceOverride = height + (indoor and INDOOR_DEPTH or OUTDOOR_DEPTH)
        component:K2_SetWorldLocationAndRotation({ X = x + TILE / 2, Y = y + TILE / 2, Z = here.Z + height }, { Pitch = -90, Yaw = 0, Roll = 0 }, false, {}, false)
        component:CaptureScene()
    end)
    if not ok then return false end
    local rendering = library("KismetRenderingLibrary")
    if tile.captured and rendering then pcall(function() rendering:ClearRenderTarget2D(pawn, tile.display, FOG) end) end
    tile.captured, tile.capturedAt = true, os.clock()
    paint(tile)
    return true
end

local function markRevealed(tile, cells)
    local set = state.revealed[tile.key]
    if not set then
        set = {}
        state.revealed[tile.key] = set
    end
    for _, index in ipairs(cells) do set[index] = true end
    state.dirty = true
    if tile.captured and not state.wholeArea then drawCells(tile, cells) end
end

local function reveal(tile, here, radius, candidates)
    local x, y = bounds(tile)
    local size = TILE / CELLS
    local set = state.revealed[tile.key]
    local near = {}
    local first = math.max(0, math.floor((x + TILE - here.X - radius) / size))
    local last = math.min(CELLS - 1, math.floor((x + TILE - here.X + radius) / size))
    local left = math.max(0, math.floor((here.Y - radius - y) / size))
    local right = math.min(CELLS - 1, math.floor((here.Y + radius - y) / size))
    for row = first, last do
        local centerX = x + TILE - (row + 0.5) * size
        for column = left, right do
            local centerY = y + (column + 0.5) * size
            local index = row * CELLS + column
            local distance = (centerX - here.X) ^ 2 + (centerY - here.Y) ^ 2
            if distance <= radius * radius and not (set and set[index]) and not state.blocked[tile.key .. ":" .. index] then
                if distance <= NEAR_REVEAL * NEAR_REVEAL then
                    near[#near + 1] = index
                else
                    candidates[#candidates + 1] = { tile = tile, index = index, X = centerX, Y = centerY, distance = distance }
                end
            end
        end
    end
    if #near > 0 then markRevealed(tile, near) end
end

local sightEye, sightTarget, sightIgnored = { X = 0, Y = 0, Z = 0 }, { X = 0, Y = 0, Z = 0 }, {}

local function traceSight(kismet, pawn, hit)
    kismet:LineTraceSingle(pawn, sightEye, sightTarget, TRACE_CHANNEL, false, sightIgnored, 0, hit, true, NO_COLOR, NO_COLOR, 0)
end

local function inSight(pawn, here, cell)
    local kismet = library("KismetSystemLibrary")
    if not kismet then return true end
    local distance = math.sqrt(cell.distance)
    sightEye.X, sightEye.Y, sightEye.Z = here.X, here.Y, here.Z + EYE_HEIGHT
    sightTarget.X, sightTarget.Y, sightTarget.Z = cell.X, cell.Y, here.Z + EYE_HEIGHT + distance * SIGHT_RISE
    sightIgnored[1] = pawn
    local hit = {}
    local ok = pcall(traceSight, kismet, pawn, hit)
    if not ok or not hit.bBlockingHit or foliage(hit) then return true end
    return type(hit.Distance) == "number" and hit.Distance >= distance - TILE / CELLS * 0.7
end

local function checkSight(pawn, here)
    local queue = state.candidates
    if not queue or #queue == 0 then return end
    if not state.blockedFrom or (here.X - state.blockedFrom.X) ^ 2 + (here.Y - state.blockedFrom.Y) ^ 2 > BLOCK_RESET * BLOCK_RESET then
        state.blocked, state.blockedFrom = {}, { X = here.X, Y = here.Y }
    end
    local seen = {}
    for _ = 1, math.min(SIGHT_PER_FRAME, #queue) do
        local cell = table.remove(queue)
        local set = state.revealed[cell.tile.key]
        if state.tiles[cell.tile.key] == cell.tile and not (set and set[cell.index]) then
            if inSight(pawn, here, cell) then
                seen[cell.tile] = seen[cell.tile] or {}
                table.insert(seen[cell.tile], cell.index)
            else
                state.blocked[cell.tile.key .. ":" .. cell.index] = true
            end
        end
    end
    for tile, cells in pairs(seen) do markRevealed(tile, cells) end
end

function Tiles.setWholeArea(whole)
    if state.wholeArea == whole then return end
    state.wholeArea = whole
    local rendering = library("KismetRenderingLibrary")
    if not valid(state.pawnObject) then return end
    for _, tile in pairs(state.tiles) do
        if rendering and valid(tile.display) then pcall(function() rendering:ClearRenderTarget2D(state.pawnObject, tile.display, FOG) end) end
        paint(tile)
    end
end

function Tiles.update(hud, pawn, here, reach, slot, now)
    if slot ~= state.slot then
        Tiles.reset()
        loadRevealed(slot)
    end
    local hudAddress, pawnAddress = hud:GetAddress(), pawn:GetAddress()
    if state.hud ~= hudAddress or state.pawn ~= pawnAddress then
        Tiles.reset()
        state.hud, state.pawn = hudAddress, pawnAddress
    end
    state.pawnObject = pawn
    state.frame = (state.frame or 0) + 1
    updateMode(pawn, here, now)
    local floor = Tiles.floor()
    state.used = state.used + 1
    local radius = REVEAL_RADIUS
    if now - state.revealAt >= REVEAL_SECONDS then
        state.revealAt = now
        local candidates = {}
        for tx = math.floor((here.X - radius) / TILE), math.floor((here.X + radius) / TILE) do
            for ty = math.floor((here.Y - radius) / TILE), math.floor((here.Y + radius) / TILE) do
                local tile = tileAt(pawn, tx, ty, floor)
                if tile then reveal(tile, here, radius, candidates) end
            end
        end
        table.sort(candidates, function(a, b) return a.distance > b.distance end)
        state.candidates = candidates
    end
    checkSight(pawn, here)
    if findPlaceholders() and now - state.captureAt >= CAPTURE_SECONDS then
        local best, bestDistance
        for tx = math.floor((here.X - reach) / TILE), math.floor((here.X + reach) / TILE) do
            for ty = math.floor((here.Y - reach) / TILE), math.floor((here.Y + reach) / TILE) do
                local tile = tileAt(pawn, tx, ty, floor)
                if tile and not tile.captured then
                    local distance = (tx * TILE + TILE / 2 - here.X) ^ 2 + (ty * TILE + TILE / 2 - here.Y) ^ 2
                    if not best or distance < bestDistance then best, bestDistance = tile, distance end
                end
            end
        end
        if not best then
            local current = state.tiles[keyOf(math.floor(here.X / TILE), math.floor(here.Y / TILE), floor)]
            if current and current.captured and now - (current.capturedAt or now) >= REFRESH_SECONDS then best = current end
        end
        if best then
            state.captureAt = now
            capture(pawn, best, here)
        end
    end
    if state.dirty and now - state.saveAt >= SAVE_SECONDS then
        state.saveAt = now
        Tiles.save()
    end
end

function Tiles.fill(pawn, here, center, reach, now)
    if state.placeholderJob ~= true or now - state.captureAt < FILL_SECONDS then return end
    local floor = Tiles.floor()
    local best, bestDistance
    for key in pairs(state.revealed) do
        local tx, ty, tileFloor = key:match("^(%-?%d+)_(%-?%d+)_([%w%-]+)$")
        tx, ty = tonumber(tx), tonumber(ty)
        if tileFloor == floor and tx then
            local distance = (tx * TILE + TILE / 2 - center.X) ^ 2 + (ty * TILE + TILE / 2 - center.Y) ^ 2
            local tile = state.tiles[key]
            if distance <= (reach + TILE) ^ 2 and not (tile and tile.captured) and (not best or distance < bestDistance) then
                best, bestDistance = { tx, ty }, distance
            end
        end
    end
    if not best then return end
    local tile = tileAt(pawn, best[1], best[2], floor)
    if tile then
        state.captureAt = now
        capture(pawn, tile, here)
    end
end

function Tiles.needsGeneration()
    return state.slot ~= nil and not state.sigsChecked
end

local function keySet(text)
    local set = {}
    for key in text:gmatch("[^;]+") do set[key] = true end
    return set
end

local function covers(outer, inner)
    for key in pairs(inner) do
        if not outer[key] then return false end
    end
    return true
end

function Tiles.checkGeneration(fingerprints)
    if state.sigsChecked or not state.slot then return end
    state.sigsChecked = true
    local regions, changed = {}, {}
    for region in pairs(state.sigs) do regions[region] = true end
    for region in pairs(fingerprints) do regions[region] = true end
    local reset = 0
    for region in pairs(regions) do
        local current, stored = fingerprints[region], state.sigs[region]
        if current and stored and stored ~= current and stored:find(",", 1, true) then
            local now, before = keySet(current), keySet(stored)
            if covers(before, now) then
                current = nil
            elseif not covers(now, before) then
                changed[region] = true
                reset = reset + 1
            end
        end
        if current then state.sigs[region] = current end
    end
    state.generationResets = reset
    state.dirty = true
    if reset == 0 then return end
    local size = TILE / CELLS
    local touched = {}
    for key, set in pairs(state.revealed) do
        local tx, ty = key:match("^(%-?%d+)_(%-?%d+)_")
        tx, ty = tonumber(tx), tonumber(ty)
        for index in pairs(set) do
            local row, column = index // CELLS, index % CELLS
            local x, y = (tx + 1) * TILE - (row + 0.5) * size, ty * TILE + (column + 0.5) * size
            if changed[math.floor(x / REGION) .. "_" .. math.floor(y / REGION)] then
                set[index] = nil
                touched[key] = true
            end
        end
    end
    local rendering = library("KismetRenderingLibrary")
    for key in pairs(touched) do
        local tile = state.tiles[key]
        if tile and tile.captured and rendering and valid(state.pawnObject) and valid(tile.display) then
            pcall(function() rendering:ClearRenderTarget2D(state.pawnObject, tile.display, FOG) end)
            paint(tile)
        end
    end
end

function Tiles.debug()
    local tiles, revealed, totals = {}, {}, { out = 0, indoor = 0 }
    for key, tile in pairs(state.tiles) do tiles[key] = { captured = tile.captured, age = tile.capturedAt and math.floor(os.clock() - tile.capturedAt) or nil } end
    for key, set in pairs(state.revealed) do
        local count = 0
        for _ in pairs(set) do count = count + 1 end
        revealed[key] = count
        local bucket = key:match("_out$") and "out" or "indoor"
        totals[bucket] = totals[bucket] + count
    end
    local blocked = 0
    for _ in pairs(state.blocked) do blocked = blocked + 1 end
    return {
        mode = state.mode, floor = Tiles.floor(), band = state.band, ceiling = state.ceiling, wholeArea = state.wholeArea,
        tiles = tiles, revealed = revealed, totals = totals, candidates = #state.candidates,
        generationChecked = state.sigsChecked, generationResets = state.generationResets, blocked = blocked, slot = state.slot,
        placeholders = #state.placeholders, placeholdersScanned = state.placeholderJob == true,
    }
end

local BAND_OFFSETS = { 0, -1, 1 }

function Tiles.revealedAt(spot)
    if state.wholeArea then return true end
    local tx, ty = math.floor(spot.X / TILE), math.floor(spot.Y / TILE)
    local size = TILE / CELLS
    local index = math.floor(((tx + 1) * TILE - spot.X) / size) * CELLS + math.floor((spot.Y - ty * TILE) / size)
    local band = math.floor(spot.Z / FLOOR_BAND + 0.5)
    local set = state.revealed[keyOf(tx, ty, "out")]
    if set and set[index] then return true end
    for _, offset in ipairs(BAND_OFFSETS) do
        set = state.revealed[keyOf(tx, ty, "f" .. (band + offset))]
        if set and set[index] then return true end
    end
    return false
end

local visibleList = {}

function Tiles.visible(here, reach)
    local floor = Tiles.floor()
    local list = visibleList
    for index = #list, 1, -1 do list[index] = nil end
    for tx = math.floor((here.X - reach) / TILE), math.floor((here.X + reach) / TILE) do
        for ty = math.floor((here.Y - reach) / TILE), math.floor((here.Y + reach) / TILE) do
            local tile = state.tiles[keyOf(tx, ty, floor)]
            if tile and not valid(tile.display) then
                drop(tile)
            elseif tile and tile.captured then
                tile.used = state.used
                list[#list + 1] = tile
            end
        end
    end
    return list
end

return Tiles
