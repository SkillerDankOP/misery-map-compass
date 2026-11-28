local View = {}

local UI = Hub.ui
local valid, try = UI.valid, UI.try

local COLORS = {
    player = { R = 0.95, G = 0.93, B = 0.85, A = 1 },
    base = { R = 0.55, G = 0.8, B = 0.45, A = 1 },
    mark = { R = 0.95, G = 0.75, B = 0.3, A = 1 },
    death = { R = 0.9, G = 0.32, B = 0.25, A = 1 },
    tick = { R = 1, G = 1, B = 1, A = 0.4 },
}
local COLLAPSED, PASS_THROUGH = 1, 3
local MARGIN_SHARE, INSET_SHARE, DOT_SHARE, HEADING_SHARE = 0.025, 0.035, 0.05, 0.09
local COMPASS_WIDTH_SHARE, COMPASS_HEIGHT_FONTS, COMPASS_SPAN, TICK_STEP, TICK_FONT_SHARE = 0.34, 2.4, 180, 15, 0.7
local TARGET_SIZE, TARGET_FORMAT, ORTHOGRAPHIC, FINAL_COLOR_HDR = 384, 3, 1, 8
local HIDDEN_FLAGS = {
    "Lighting", "PostProcessing", "Fog", "VolumetricFog", "Atmosphere", "Particles", "InstancedGrass", "Decals", "Translucency",
    "DynamicShadows", "AmbientOcclusion", "SkyLighting", "Bloom", "AntiAliasing", "TemporalAA", "MotionBlur",
    "ScreenSpaceReflections", "LumenGlobalIllumination", "LumenReflections", "DistanceFieldAO", "ContactShadows",
    "VolumetricLightmap", "ReflectionEnvironment", "SkeletalMeshes",
}
local LOD_FACTOR = 3
local CEILING_REACH, CEILING_MIN, CEILING_GAP, SKY_HEIGHT, TRACE_CHANNEL = 1200, 100, 5, 4000, 0
local SCREEN_CHECK_SECONDS = 1
local HEADINGS = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
local NO_COLOR = { R = 0, G = 0, B = 0, A = 0 }
local IDENTITY = { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = { X = 0, Y = 0, Z = 0 }, Scale3D = { X = 1, Y = 1, Z = 1 } }

local state = { hud = nil, compass = nil, map = nil, capture = nil, pawn = nil, target = nil, screen = nil }

local function wrap(angle)
    angle = (angle + 180) % 360
    return angle - 180
end

local function firstText(root)
    local pending = { root }
    while #pending > 0 do
        local widget = table.remove(pending, 1)
        if UI.className(widget) == "TextBlock" then return widget end
        for _, child in ipairs(UI.children(widget)) do pending[#pending + 1] = child end
    end
end

local function templates(hud)
    local hudRoot = UI.treeRoot(hud)
    local itemName = hudRoot and UI.find(hudRoot, "BP_ItemName")
    local root = valid(itemName) and UI.treeRoot(itemName)
    if not root then return nil end
    return { canvas = hudRoot, plate = UI.find(root, "Backround"), text = firstText(root) }
end

local function screen(pawn)
    local now = os.clock()
    if state.screen and now - state.screen.at < SCREEN_CHECK_SECONDS then return state.screen end
    local layout = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
    local size = valid(layout) and try(function() return layout:GetViewportSize(pawn) end)
    local scale = valid(layout) and try(function() return layout:GetViewportScale(pawn) end)
    if not size or type(size.X) ~= "number" or size.X <= 0 or type(scale) ~= "number" or scale <= 0 then return state.screen end
    local width, height = size.X / scale, size.Y / scale
    local changed = not state.screen or state.screen.width ~= width or state.screen.height ~= height
    state.screen = { width = width, height = height, at = now, changed = changed }
    return state.screen
end

local function place(slot, x, y, width, height)
    pcall(function()
        slot:SetPosition({ X = x, Y = y })
        if width then slot:SetSize({ X = width, Y = height }) end
    end)
end

local function addTo(panel, widget, alignX, alignY, autoSize)
    local slot = try(function() return panel:AddChildToCanvas(widget) end)
    if not valid(slot) then return nil end
    pcall(function()
        slot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 0, Y = 0 } })
        slot:SetAlignment({ X = alignX, Y = alignY })
        slot:SetAutoSize(autoSize == true)
    end)
    return slot
end

local function fill(panel, widget)
    local slot = try(function() return panel:AddChildToCanvas(widget) end)
    if not valid(slot) then return nil end
    pcall(function()
        slot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } })
        slot:SetOffsets({ Left = 0, Top = 0, Right = 0, Bottom = 0 })
    end)
    return slot
end

local function label(hud, template, text, color, sizeShare)
    local block = UI.make(hud, "TextBlock")
    if not valid(block) then return nil end
    if valid(template) then UI.copyStyle(block, template) end
    pcall(function() block:SetVisibility(PASS_THROUGH) end)
    if sizeShare then
        pcall(function()
            local font = block.Font
            font.Size = math.max(1, math.floor(font.Size * sizeShare + 0.5))
            block:SetFont(font)
        end)
    end
    if color then pcall(function() block:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 }) end) end
    UI.setText(block, text)
    return block
end

local function dot(hud, color, angle)
    local image = UI.make(hud, "Image")
    if not valid(image) then return nil end
    pcall(function()
        image:SetVisibility(PASS_THROUGH)
        image:SetColorAndOpacity(color)
        image:SetRenderTransformPivot({ X = 0.5, Y = 0.5 })
        if angle then image:SetRenderTransformAngle(angle) end
    end)
    return image
end

local function anchorTop(slot, alignX, ax)
    pcall(function()
        slot:SetAnchors({ Minimum = { X = ax, Y = 0 }, Maximum = { X = ax, Y = 0 } })
        slot:SetAlignment({ X = alignX, Y = 0 })
        slot:SetAutoSize(false)
    end)
end

local function buildCompass(hud, t, T)
    local root = UI.make(hud, "CanvasPanel")
    if not valid(root) then return nil end
    pcall(function() root:SetVisibility(PASS_THROUGH) end)
    local slot = try(function() return t.canvas:AddChildToCanvas(root) end)
    if not valid(slot) then return nil end
    anchorTop(slot, 0.5, 0.5)
    local plate = UI.make(hud, "Border")
    if valid(plate) then
        if valid(t.plate) then UI.copyStyle(plate, t.plate) end
        pcall(function() plate:SetVisibility(PASS_THROUGH) end)
        fill(root, plate)
    end
    local compass = { root = root, slot = slot, headings = {}, ticks = {}, markers = {}, hud = hud, t = t }
    for index, name in ipairs(HEADINGS) do
        local block = label(hud, t.text, T(name))
        if block then compass.headings[#compass.headings + 1] = { block = block, slot = addTo(root, block, 0.5, 0.5, true), angle = (index - 1) * 45 } end
    end
    for angle = 0, 359, TICK_STEP do
        if angle % 45 ~= 0 then
            local block = label(hud, t.text, "|", COLORS.tick, TICK_FONT_SHARE)
            if block then compass.ticks[#compass.ticks + 1] = { block = block, slot = addTo(root, block, 0.5, 0.5, true), angle = angle } end
        end
    end
    local size = try(function() return t.text.Font.Size end) or 16
    compass.fontSize = size
    return compass
end

local function buildMap(hud, t)
    local root = UI.make(hud, "CanvasPanel")
    if not valid(root) then return nil end
    pcall(function() root:SetVisibility(PASS_THROUGH) end)
    local slot = try(function() return t.canvas:AddChildToCanvas(root) end)
    if not valid(slot) then return nil end
    anchorTop(slot, 1, 1)
    local plate = UI.make(hud, "Border")
    if valid(plate) then
        if valid(t.plate) then UI.copyStyle(plate, t.plate) end
        pcall(function() plate:SetVisibility(PASS_THROUGH) end)
        fill(root, plate)
    end
    local image = UI.make(hud, "Image")
    if not valid(image) then return nil end
    pcall(function() image:SetVisibility(PASS_THROUGH) end)
    local map = { root = root, slot = slot, image = image, imageSlot = addTo(root, image, 0, 0, false), dots = {}, hud = hud }
    map.heading = dot(hud, COLORS.player)
    if map.heading then
        map.headingSlot = addTo(root, map.heading, 0.5, 1, false)
        pcall(function() map.heading:SetRenderTransformPivot({ X = 0.5, Y = 1 }) end)
    end
    map.player = dot(hud, COLORS.player, 45)
    if map.player then map.playerSlot = addTo(root, map.player, 0.5, 0.5, false) end
    return map
end

local function remove(widget)
    if valid(widget) then pcall(function() widget:RemoveFromParent() end) end
end

function View.destroy()
    if state.compass then remove(state.compass.root) end
    if state.map then remove(state.map.root) end
    if valid(state.capture) then pcall(function() state.capture:K2_DestroyComponent(state.capture) end) end
    state.compass, state.map, state.capture, state.pawn, state.hud, state.screen = nil, nil, nil, nil, nil, nil
end

local function ensure(hud, wantCompass, wantMap, T)
    local address = hud:GetAddress()
    if state.hud ~= address then
        View.destroy()
        state.hud = address
    end
    local needCompass = wantCompass and not (state.compass and valid(state.compass.root))
    local needMap = wantMap and not (state.map and valid(state.map.root))
    if not needCompass and not needMap then return end
    local t = templates(hud)
    if not t or not valid(t.canvas) then return end
    if needCompass then state.compass = buildCompass(hud, t, T) end
    if needMap then state.map = buildMap(hud, t) end
    if state.screen then state.screen.changed = true end
end

local shown = setmetatable({}, { __mode = "k" })

local function show(widget, visible)
    if widget == nil or shown[widget] == visible or not valid(widget) then return end
    shown[widget] = visible
    pcall(function() widget:SetVisibility(visible and PASS_THROUGH or COLLAPSED) end)
end

local function layoutCompass(compass, view)
    local width = view.width * COMPASS_WIDTH_SHARE
    local height = compass.fontSize * COMPASS_HEIGHT_FONTS
    local margin = view.height * MARGIN_SHARE
    place(compass.slot, 0, margin, width, height)
    compass.width, compass.height = width, height
    compass.yaw = nil
end

local function colorOf(marker)
    return marker.color or COLORS[marker.kind] or COLORS.mark
end

local function markerLabel(compass, marker)
    local entry = compass.markers[marker.key]
    if entry and valid(entry.block) then return entry end
    local block = label(compass.hud, compass.t.text, "", colorOf(marker), TICK_FONT_SHARE)
    if not block then return nil end
    entry = { block = block, slot = addTo(compass.root, block, 0.5, 0, true), text = "" }
    compass.markers[marker.key] = entry
    return entry
end

function View.updateCompass(yaw, markers)
    local compass = state.compass
    if not compass or not compass.width then return end
    local half = compass.width / 2
    local reach = half * 0.92
    local function position(entry, bearing, y, pinned)
        local diff = wrap(bearing - yaw)
        if pinned then diff = math.max(-COMPASS_SPAN / 2, math.min(COMPASS_SPAN / 2, diff)) end
        local inside = math.abs(diff) <= COMPASS_SPAN / 2
        show(entry.block, inside)
        if inside then place(entry.slot, half + diff / (COMPASS_SPAN / 2) * reach, y) end
    end
    if compass.yaw == nil or math.abs(wrap(compass.yaw - yaw)) > 0.05 then
        compass.yaw = yaw
        for _, entry in ipairs(compass.headings) do position(entry, entry.angle, compass.height / 2) end
        for _, entry in ipairs(compass.ticks) do position(entry, entry.angle, compass.height / 2) end
    end
    local used = {}
    for _, marker in ipairs(markers) do
        local entry = markerLabel(compass, marker)
        if entry then
            used[marker.key] = true
            if entry.text ~= marker.text then
                entry.text = marker.text
                UI.setText(entry.block, marker.text)
            end
            position(entry, marker.bearing, compass.height, true)
        end
    end
    for key, entry in pairs(compass.markers) do
        if not used[key] then show(entry.block, false) end
    end
end

local function layoutMap(map, view, sizeShare)
    local size = view.height * sizeShare
    local margin = view.height * MARGIN_SHARE
    local inset = size * INSET_SHARE
    place(map.slot, -margin, margin, size, size)
    place(map.imageSlot, inset, inset, size - inset * 2, size - inset * 2)
    local dotSize = size * DOT_SHARE
    if map.playerSlot then place(map.playerSlot, size / 2, size / 2, dotSize, dotSize) end
    if map.headingSlot then place(map.headingSlot, size / 2, size / 2, dotSize * 0.3, size * HEADING_SHARE) end
    map.size, map.inset, map.dotSize = size, inset, dotSize
    for _, entry in pairs(map.dots) do
        if entry.slot then place(entry.slot, 0, 0, dotSize, dotSize) end
    end
end

local function mapDot(map, marker)
    local entry = map.dots[marker.key]
    if entry and valid(entry.image) then return entry end
    local image = dot(map.hud, colorOf(marker), 45)
    if not image then return nil end
    entry = { image = image, slot = addTo(map.root, image, 0.5, 0.5, false) }
    if entry.slot and map.dotSize then place(entry.slot, 0, 0, map.dotSize, map.dotSize) end
    map.dots[marker.key] = entry
    return entry
end

local function ensureCapture(pawn)
    local target = state.target
    if not valid(target) then
        local rendering = StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
        target = valid(rendering) and try(function() return rendering:CreateRenderTarget2D(pawn, TARGET_SIZE, TARGET_SIZE, TARGET_FORMAT, NO_COLOR, false, false) end)
        if not valid(target) then return nil end
        state.target = target
        if state.map then pcall(function() state.map.image:SetBrushResourceObject(target) end) end
    end
    if valid(state.capture) and state.pawn == pawn:GetAddress() then return state.capture end
    local class = StaticFindObject("/Script/Engine.SceneCaptureComponent2D")
    local capture = valid(class) and try(function() return pawn:AddComponentByClass(class, false, IDENTITY, false) end)
    if not valid(capture) then return nil end
    local ok = pcall(function()
        capture.ProjectionType = ORTHOGRAPHIC
        capture.bCaptureEveryFrame = false
        capture.bCaptureOnMovement = false
        capture.CaptureSource = FINAL_COLOR_HDR
        capture.LODDistanceFactor = LOD_FACTOR
        capture.TextureTarget = target
        local flags = capture.ShowFlagSettings
        for index, name in ipairs(HIDDEN_FLAGS) do flags[index] = { ShowFlagName = name, Enabled = false } end
    end)
    if not ok then
        pcall(function() capture:K2_DestroyComponent(capture) end)
        return nil
    end
    pcall(function() capture:HideActorComponents(pawn, true) end)
    state.capture, state.pawn = capture, pawn:GetAddress()
    return capture
end

local function ceilingHeight(pawn, here)
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    if not valid(kismet) then return SKY_HEIGHT end
    local hit = {}
    local ok = pcall(function()
        kismet:LineTraceSingle(pawn, here, { X = here.X, Y = here.Y, Z = here.Z + CEILING_REACH }, TRACE_CHANNEL, false, {}, 0, hit, true, NO_COLOR, NO_COLOR, 0)
    end)
    if ok and hit.bBlockingHit and type(hit.Distance) == "number" and hit.Distance > CEILING_MIN then return hit.Distance - CEILING_GAP end
    return SKY_HEIGHT
end

function View.captureMap(pawn, here, yaw, rangeMeters, markers, facing)
    local map = state.map
    if not map or not map.size then return end
    local capture = ensureCapture(pawn)
    if not capture then return end
    if map.target ~= state.target then
        map.target = state.target
        pcall(function() map.image:SetBrushResourceObject(state.target) end)
    end
    local width = rangeMeters * 100
    local height = ceilingHeight(pawn, here)
    pcall(function()
        capture.OrthoWidth = width
        capture.MaxViewDistanceOverride = height + width
        capture:K2_SetWorldLocationAndRotation({ X = here.X, Y = here.Y, Z = here.Z + height }, { Pitch = -90, Yaw = yaw, Roll = 0 }, false, {}, false)
        capture:CaptureScene()
    end)
    if map.heading then pcall(function() map.heading:SetRenderTransformAngle(wrap(facing - yaw)) end) end
    local area = map.size - map.inset * 2
    local scale = area / width
    local radians = math.rad(yaw)
    local cosine, sine = math.cos(radians), math.sin(radians)
    local limit = area / 2 - map.dotSize / 2
    local used = {}
    for _, marker in ipairs(markers) do
        local entry = mapDot(map, marker)
        if entry and entry.slot then
            used[marker.key] = true
            local dx, dy = marker.X - here.X, marker.Y - here.Y
            local forward, right = dx * cosine + dy * sine, -dx * sine + dy * cosine
            local x, y = right * scale, -forward * scale
            local edge = math.max(math.abs(x), math.abs(y))
            if edge > limit then x, y = x * limit / edge, y * limit / edge end
            show(entry.image, true)
            pcall(function() entry.slot:SetPosition({ X = map.size / 2 + x, Y = map.size / 2 + y }) end)
        end
    end
    for key, entry in pairs(map.dots) do
        if not used[key] then show(entry.image, false) end
    end
end

function View.step(hud, pawn, options, T)
    if not valid(hud) then return false end
    ensure(hud, options.compass, options.minimap, T)
    local view = screen(pawn)
    if not view then return false end
    local compass, map = state.compass, state.map
    if compass then show(compass.root, options.compass and not options.hidden) end
    if map then show(map.root, options.minimap and not options.hidden) end
    local resized = view.changed or options.resized
    if resized then
        if compass then layoutCompass(compass, view) end
        if map then layoutMap(map, view, options.mapSize) end
        view.changed = false
    end
    return not options.hidden
end

return View
