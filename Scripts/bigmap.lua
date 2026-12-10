local BigMap = {}

local UI = Hub.ui
local Safe = require("safe")
local valid, try = Safe.valid, UI.try

local function fontSize(block)
    local font = Safe.get(block, "Font")
    return font ~= nil and Safe.get(font, "Size") or nil
end

local VISIBLE, COLLAPSED, SELF_ONLY, PASS_THROUGH, CLIP_TO_BOUNDS = 0, 1, 4, 3, 1
local FRAME_SHARE, INSET_SHARE, DOT_SHARE, ARROW_SHARE = 0.86, 0.025, 0.018, 0.035
local MIN_METERS, MAX_METERS, START_METERS, ZOOM_STEP, WHEEL_UNIT = 40, 1600, 240, 1.25, 50
local DRAG_PIXELS, PICK_PIXELS, PIXEL_SLACK = 5, 14, 0.25
local SMALL_METERS, SMALL_SHARE, IDLE_SECONDS = 500, 0.6, 10
local MEASURE_TICKS, REMEASURE_TICKS, FALLBACK_FONT, GLYPH_SHARE, LINE_FONTS = 2, 30, 11, 0.9, 1.6
local LEGEND_ROW_SHARE, LEGEND_WIDTH_SHARE = 0.04, 0.3
local BACKDROP = { R = 0, G = 0, B = 0, A = 0.72 }
local GROUND = { R = 0.035, G = 0.035, B = 0.03, A = 1 }
local PLAYER = { R = 0.95, G = 0.93, B = 0.85, A = 1 }
local CLEAR = { R = 1, G = 1, B = 1, A = 0 }

local state = { open = false, built = nil, hud = nil }

local function panel(hud, visibility, clip)
    local widget = UI.make(hud, "CanvasPanel")
    if not valid(widget) then return nil end
    pcall(function()
        widget:SetVisibility(visibility or SELF_ONLY)
        if clip then widget:SetClipping(CLIP_TO_BOUNDS) end
    end)
    return widget
end

local function add(parent, widget, alignX, alignY)
    local slot = try(function() return parent:AddChildToCanvas(widget) end)
    if not valid(slot) then return nil end
    pcall(function()
        slot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 0, Y = 0 } })
        slot:SetAlignment({ X = alignX or 0, Y = alignY or 0 })
        slot:SetAutoSize(false)
    end)
    return slot
end

local function stretch(parent, widget)
    local slot = try(function() return parent:AddChildToCanvas(widget) end)
    if not valid(slot) then return nil end
    pcall(function()
        slot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } })
        slot:SetOffsets({ Left = 0, Top = 0, Right = 0, Bottom = 0 })
    end)
    return slot
end

local function place(slot, x, y, width, height)
    pcall(function()
        slot:SetPosition({ X = x, Y = y })
        if width then slot:SetSize({ X = width, Y = height }) end
    end)
end

local function text(hud, template, value, color, share)
    local block = UI.make(hud, "TextBlock")
    if not valid(block) then return nil end
    if valid(template) then UI.copyStyle(block, template) end
    local font = share and UI.structValue(block, "Font", "font")
    pcall(function()
        block:SetVisibility(PASS_THROUGH)
        if font then
            font.Size = math.max(1, math.floor(font.Size * share + 0.5))
            block:SetFont(font)
        end
        if color then block:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 }) end
    end)
    UI.setText(block, value)
    return block
end

local function image(hud, color, angle)
    local widget = UI.make(hud, "Image")
    if not valid(widget) then return nil end
    pcall(function()
        widget:SetVisibility(PASS_THROUGH)
        if color then widget:SetColorAndOpacity(color) end
        widget:SetRenderTransformPivot({ X = 0.5, Y = 0.5 })
        if angle then widget:SetRenderTransformAngle(angle) end
    end)
    return widget
end

local function build(hud, templates, T)
    local canvas = UI.treeRoot(hud)
    if not valid(canvas) then return nil end
    local root = panel(hud, SELF_ONLY)
    if not root then return nil end
    local built = { root = root, hud = hud, t = templates, tiles = {}, dots = {} }
    if not stretch(canvas, root) then return nil end
    local backdrop = image(hud, BACKDROP)
    if backdrop then stretch(root, backdrop) end
    local frame = panel(hud, SELF_ONLY)
    built.frame, built.frameSlot = frame, add(root, frame)
    local surface = UI.surface(hud)
    if valid(surface) then stretch(frame, surface) end
    built.area = panel(hud, SELF_ONLY, true)
    built.areaSlot = add(frame, built.area)
    local ground = image(hud, GROUND)
    if ground then stretch(built.area, ground) end
    built.pan = panel(hud, PASS_THROUGH)
    add(built.area, built.pan)
    built.marks = panel(hud, PASS_THROUGH)
    stretch(built.area, built.marks)
    built.heading = image(hud, PLAYER)
    if built.heading then
        built.headingSlot = add(built.area, built.heading, 0.5, 1)
        pcall(function() built.heading:SetRenderTransformPivot({ X = 0.5, Y = 1 }) end)
    end
    built.arrow = image(hud, PLAYER, 45)
    if built.arrow then built.arrowSlot = add(built.area, built.arrow, 0.5, 0.5) end
    local scroll, box, button = UI.make(hud, "ScrollBox"), UI.make(hud, "SizeBox"), UI.make(hud, "Button")
    if not (valid(scroll) and valid(box) and valid(button)) then return nil end
    pcall(function()
        scroll:SetVisibility(VISIBLE)
        scroll:SetScrollBarVisibility(COLLAPSED)
        button:SetVisibility(VISIBLE)
        button:SetBackgroundColor(CLEAR)
        button:SetColorAndOpacity(CLEAR)
        box:SetVisibility(SELF_ONLY)
        box:AddChild(button)
        scroll:AddChild(box)
    end)
    built.scroll, built.box, built.button = scroll, box, button
    stretch(built.area, scroll)
    built.title = text(hud, templates.text, T("Map"))
    if built.title then built.titleSlot = add(frame, built.title, 0.5, 0) end
    pcall(function() built.titleSlot:SetAutoSize(true) end)
    built.hint = text(hud, templates.text, T("Click: set or remove a waypoint   Drag: move   Wheel: zoom   M or Esc: close"), { R = 1, G = 1, B = 1, A = 0.7 }, 0.7)
    if built.hint then
        built.hintSlot = add(frame, built.hint, 0.5, 1)
        pcall(function() built.hintSlot:SetAutoSize(true) end)
    end
    return built
end

local function layout(built, view)
    local size = view.height * FRAME_SHARE
    local inset = size * INSET_SHARE
    local area = size - inset * 2
    local left, top = (view.width - size) / 2, (view.height - size) / 2
    place(built.frameSlot, left, top, size, size)
    place(built.areaSlot, inset, inset, area, area)
    if built.titleSlot then place(built.titleSlot, size / 2, inset * 1.2) end
    if built.hintSlot then place(built.hintSlot, size / 2, size - inset * 1.2) end
    local arrow = area * ARROW_SHARE
    if built.arrowSlot then place(built.arrowSlot, 0, 0, arrow * 0.5, arrow * 0.5) end
    if built.headingSlot then place(built.headingSlot, 0, 0, arrow * 0.12, arrow * 1.4) end
    pcall(function()
        built.box:SetWidthOverride(area)
        built.box:SetHeightOverride(area * 3)
    end)
    built.size, built.area_px, built.left, built.top, built.inset = size, area, left, top, inset
    built.dotSize = size * DOT_SHARE
    built.layout, built.legendLayout = nil, nil
    for _, entry in pairs(built.dots) do entry.x = nil end
end

local function controllerOf(pawn)
    local controller = try(function() return pawn:GetController() end)
    if valid(controller) then return controller end
end

local function inputMode(controller, focus)
    local library = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    if not valid(controller) then
        local player = Hub.player()
        controller = player and try(function() return player:GetOwner() end)
    end
    if not valid(library) or not valid(controller) then return end
    pcall(function()
        if focus then
            library:SetInputMode_UIOnlyEx(controller, focus, 0, false)
        else
            library:SetInputMode_GameOnly(controller, false)
        end
    end)
    pcall(function() controller.bShowMouseCursor = focus ~= nil end)
end

function BigMap.isOpen() return state.open end

function BigMap.open(hud, pawn, view, templates, here, T)
    if state.open then return end
    if state.built and (state.hud ~= hud:GetAddress() or not valid(state.built.root)) then
        BigMap.destroy()
    end
    if not state.built then
        state.built = build(hud, templates, T)
        state.hud = hud:GetAddress()
    end
    local built = state.built
    if not built then return end
    pcall(function() built.root:SetVisibility(SELF_ONLY) end)
    layout(built, view)
    built.centerX, built.centerY, built.meters = here.X, here.Y, built.meters or START_METERS
    built.pressed, built.dragging = false, false
    pcall(function() built.scroll:SetScrollOffset(built.area_px) end)
    state.controller = controllerOf(pawn)
    inputMode(state.controller, built.button)
    state.open = true
end

function BigMap.close()
    if not state.open then return end
    state.open = false
    inputMode(state.controller, nil)
    if state.built and valid(state.built.root) then pcall(function() state.built.root:SetVisibility(COLLAPSED) end) end
end

function BigMap.destroy()
    BigMap.close()
    if state.built and valid(state.built.root) then pcall(function() state.built.root:RemoveFromParent() end) end
    state.built, state.hud = nil, nil
end

function BigMap.reach()
    local built = state.built
    return built and (built.meters * 100 * 0.75 + math.sqrt((built.centerX - (built.playerX or built.centerX)) ^ 2 + (built.centerY - (built.playerY or built.centerY)) ^ 2)) or 0
end

function BigMap.center()
    local built = state.built
    if built then return { X = built.centerX, Y = built.centerY } end
end

local function toWorld(built, x, y)
    local scale = built.area_px / (built.meters * 100)
    return built.centerX - (x - built.area_px / 2) / scale, built.centerY - (y - built.area_px / 2) / scale
end

local function toArea(built, worldX, worldY)
    local scale = built.area_px / (built.meters * 100)
    return built.area_px / 2 - (worldX - built.centerX) * scale, built.area_px / 2 - (worldY - built.centerY) * scale
end

local function mouse(pawn)
    local library = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
    local spot = valid(library) and try(function() return library:GetMousePositionOnViewport(pawn) end)
    if spot and type(spot.X) == "number" then return spot end
end

local function tileImage(built, tile)
    local entry = built.tiles[tile.key]
    local display = valid(tile.display)
    if display and entry and valid(entry.image) and entry.target == tile.display then return entry end
    if entry and valid(entry.image) then pcall(function() entry.image:RemoveFromParent() end) end
    built.tiles[tile.key] = nil
    if not display then return nil end
    local widget = UI.make(built.hud, "Image")
    if not valid(widget) then return nil end
    pcall(function()
        widget:SetVisibility(PASS_THROUGH)
        widget:SetBrushResourceObject(tile.display)
        widget:SetRenderTransformPivot({ X = 0.5, Y = 0.5 })
        widget:SetRenderTransformAngle(-90)
    end)
    entry = { image = widget, slot = add(built.pan, widget), target = tile.display }
    built.tiles[tile.key] = entry
    return entry
end

local function markerEntry(built, marker, color, labelled)
    local entry = built.dots[marker.key]
    if entry and valid(entry.dot) then return entry end
    entry = { dot = image(built.hud, color, 45), label = labelled and text(built.hud, built.t.text, "", color, 0.7) or nil, seen = os.clock() }
    if entry.dot then entry.dotSlot = add(built.marks, entry.dot, 0.5, 0.5) end
    if entry.label then
        entry.labelSlot = add(built.marks, entry.label, 0, 0.5)
        pcall(function() entry.labelSlot:SetAutoSize(true) end)
    end
    built.dots[marker.key] = entry
    return entry
end

local function setShown(widget, visible)
    if valid(widget) then pcall(function() widget:SetVisibility(visible and PASS_THROUGH or COLLAPSED) end) end
end

local function remove(widget)
    if valid(widget) then pcall(function() widget:RemoveFromParent() end) end
end

local function showLabel(entry, visible)
    if entry.labelShown == visible then return end
    entry.labelShown = visible
    setShown(entry.label, visible)
end

local function measureLabel(entry)
    if not entry.measure then return false end
    entry.measure = entry.measure - 1
    if entry.measure > 0 then return false end
    local size = Safe.call(entry.label, "GetDesiredSize")
    local ok = size and type(size.X) == "number" and size.X > 0 and type(size.Y) == "number" and size.Y > 0
    if not ok or size.Y ~= entry.height then entry.fontSize = fontSize(entry.label) or entry.fontSize end
    entry.measure = ok and REMEASURE_TICKS or MEASURE_TICKS
    if not ok or (size.X == entry.width and size.Y == entry.height) then return false end
    entry.width, entry.height = size.X, size.Y
    return true
end

local function labelBox(entry)
    local font = entry.fontSize or FALLBACK_FONT
    return entry.width or #(entry.text or "") * font * GLYPH_SHARE, entry.height or font * LINE_FONTS
end

-- WHY: labels sit right of their dots and markers cluster at bases, so a label that would cover an earlier one
-- in the marker order is hidden and its dot stays; sizes are measured again because other mods restyle text.
local function layoutLabels(built, markers)
    for _, entry in pairs(built.dots) do
        if entry.label and measureLabel(entry) then built.labelsDirty = true end
    end
    if not built.labelsDirty then return end
    built.labelsDirty = false
    local placed, done = {}, {}
    for _, marker in ipairs(markers) do
        local entry = built.dots[marker.key]
        if entry and entry.label and entry.inside and not done[marker.key] then
            done[marker.key] = true
            local width, height = labelBox(entry)
            local left, top = entry.x + built.dotSize, entry.y - height / 2
            local free = true
            for _, box in ipairs(placed) do
                if left < box[3] and box[1] < left + width and top < box[4] and box[2] < top + height then
                    free = false
                    break
                end
            end
            showLabel(entry, free)
            if free then
                placed[#placed + 1] = { left, top, left + width, top + height }
                if entry.labelSlot then place(entry.labelSlot, left, entry.y) end
            end
        end
    end
    for key, entry in pairs(built.dots) do
        if entry.label and not done[key] then showLabel(entry, false) end
    end
end

local function draw(built, tiles, tileSize, markers, colorOf, here, facing)
    local scale = built.area_px / (built.meters * 100)
    local keys = {}
    for _, tile in ipairs(tiles) do keys[#keys + 1] = tile.key end
    local signature = table.concat(keys, ",") .. "|" .. built.meters
    if built.layout ~= signature then
        built.layout = signature
        built.originX, built.originY = built.centerX, built.centerY
        local wanted = {}
        for _, tile in ipairs(tiles) do
            wanted[tile.key] = true
            local entry = tileImage(built, tile)
            if entry and entry.slot then
                setShown(entry.image, true)
                place(entry.slot, (built.originX - (tile.tx + 1) * tileSize) * scale, (built.originY - (tile.ty + 1) * tileSize) * scale, tileSize * scale, tileSize * scale)
            end
        end
        for key, entry in pairs(built.tiles) do
            if not wanted[key] then
                if valid(entry.image) then pcall(function() entry.image:RemoveFromParent() end) end
                built.tiles[key] = nil
            end
        end
        built.panX = nil
    end
    local panX, panY = built.area_px / 2 + (built.centerX - built.originX) * scale, built.area_px / 2 + (built.centerY - built.originY) * scale
    if not built.panX or math.abs(built.panX - panX) >= PIXEL_SLACK or math.abs(built.panY - panY) >= PIXEL_SLACK then
        built.panX, built.panY = panX, panY
        pcall(function() built.pan:SetRenderTranslation({ X = panX, Y = panY }) end)
    end
    local used, now = {}, os.clock()
    for _, marker in ipairs(markers) do
        local x, y = toArea(built, marker.X, marker.Y)
        local inside = x >= 0 and y >= 0 and x <= built.area_px and y <= built.area_px and not (marker.small and built.meters > SMALL_METERS)
        local entry = (inside or built.dots[marker.key]) and markerEntry(built, marker, colorOf(marker), marker.label)
        if entry then
            used[marker.key] = true
            if inside then entry.seen = now end
            local moved = entry.x ~= x or entry.y ~= y or entry.inside ~= inside
            if moved then
                entry.x, entry.y, entry.inside = x, y, inside
                setShown(entry.dot, inside)
                local size = built.dotSize * (marker.small and SMALL_SHARE or 1)
                if inside and entry.dotSlot then place(entry.dotSlot, x, y, size, size) end
                if entry.label then built.labelsDirty = true end
            end
            if inside and entry.label and entry.text ~= marker.name then
                entry.text = marker.name
                UI.setText(entry.label, marker.name)
                entry.measure, entry.fontSize = MEASURE_TICKS, fontSize(entry.label)
                built.labelsDirty = true
            end
        end
    end
    for key, entry in pairs(built.dots) do
        if now - entry.seen >= IDLE_SECONDS then
            remove(entry.dot)
            remove(entry.label)
            built.dots[key] = nil
        elseif not used[key] and entry.inside ~= false then
            entry.inside = false
            setShown(entry.dot, false)
            if entry.label then built.labelsDirty = true end
        end
    end
    layoutLabels(built, markers)
    if built.arrowSlot and built.headingSlot then
        local x, y = toArea(built, here.X, here.Y)
        local inside = x >= 0 and y >= 0 and x <= built.area_px and y <= built.area_px
        setShown(built.arrow, inside)
        setShown(built.heading, inside)
        if inside then
            pcall(function()
                built.arrowSlot:SetPosition({ X = x, Y = y })
                built.headingSlot:SetPosition({ X = x, Y = y })
                built.heading:SetRenderTransformAngle(facing - 90)
            end)
        end
    end
end

local function handleInput(built, pawn, onClick, markers)
    local offset = try(function() return built.scroll:GetScrollOffset() end)
    if type(offset) == "number" and math.abs(offset - built.area_px) > 1 then
        local steps = (offset - built.area_px) / WHEEL_UNIT
        built.meters = math.max(MIN_METERS, math.min(MAX_METERS, built.meters * ZOOM_STEP ^ steps))
        pcall(function() built.scroll:SetScrollOffset(built.area_px) end)
    end
    local pressed = try(function() return built.button:IsPressed() end) == true
    local spot = (pressed or built.pressed) and mouse(pawn)
    if pressed and spot then
        local x, y = spot.X - built.left - built.inset, spot.Y - built.top - built.inset
        if not built.pressed then
            built.pressed, built.dragging = true, false
            built.startX, built.startY, built.lastX, built.lastY = x, y, x, y
            built.startCenterX, built.startCenterY = built.centerX, built.centerY
        else
            built.lastX, built.lastY = x, y
            if math.abs(x - built.startX) + math.abs(y - built.startY) > DRAG_PIXELS then built.dragging = true end
            if built.dragging then
                local scale = built.area_px / (built.meters * 100)
                built.centerX = built.startCenterX + (x - built.startX) / scale
                built.centerY = built.startCenterY + (y - built.startY) / scale
            end
        end
    elseif built.pressed then
        built.pressed = false
        if not built.dragging then
            local x, y = built.lastX, built.lastY
            local hit
            for _, marker in ipairs(markers) do
                if marker.kind == "mark" or marker.kind == "death" then
                    local mx, my = toArea(built, marker.X, marker.Y)
                    if math.abs(mx - x) <= PICK_PIXELS and math.abs(my - y) <= PICK_PIXELS then hit = marker end
                end
            end
            local worldX, worldY = toWorld(built, x, y)
            onClick(worldX, worldY, hit)
        end
    end
end

local function drawLegend(built, entries)
    local keys = {}
    for _, entry in ipairs(entries or {}) do keys[#keys + 1] = entry.key end
    local signature = table.concat(keys, ",")
    if built.legendSignature == signature and built.legendLayout == built.size then return end
    built.legendSignature, built.legendLayout = signature, built.size
    for _, widget in ipairs(built.legendRows or {}) do
        if valid(widget) then pcall(function() widget:RemoveFromParent() end) end
    end
    built.legendRows = {}
    if not valid(built.legend) then
        built.legend = panel(built.hud, PASS_THROUGH)
        built.legendSlot = built.legend and add(built.root, built.legend)
    end
    if not built.legendSlot then return end
    local row = built.size * LEGEND_ROW_SHARE
    local dot = built.dotSize
    place(built.legendSlot, built.left + built.size + built.inset, built.top + built.inset, built.size * LEGEND_WIDTH_SHARE, row * #keys)
    for index, entry in ipairs(entries or {}) do
        local y = (index - 0.5) * row
        local mark = image(built.hud, entry.color, 45)
        local caption = text(built.hud, built.t.text, entry.label, nil, 0.7)
        if mark then
            local slot = add(built.legend, mark, 0.5, 0.5)
            if slot then place(slot, dot, y, dot, dot) end
            built.legendRows[#built.legendRows + 1] = mark
        end
        if caption then
            local slot = add(built.legend, caption, 0, 0.5)
            if slot then
                pcall(function() slot:SetAutoSize(true) end)
                place(slot, dot * 2.2, y)
            end
            built.legendRows[#built.legendRows + 1] = caption
        end
    end
end

function BigMap.step(pawn, here, facing, tiles, tileSize, markers, colorOf, onClick, legend)
    local built = state.built
    if not state.open or not built then return end
    if not valid(built.root) or not valid(built.button) or not valid(built.scroll) then
        print("[MiseryMap] large map closed: its widgets were removed\n")
        BigMap.destroy()
        return
    end
    built.playerX, built.playerY = here.X, here.Y
    handleInput(built, pawn, onClick, markers)
    draw(built, tiles, tileSize, markers, colorOf, here, facing)
    drawLegend(built, legend)
end

return BigMap
