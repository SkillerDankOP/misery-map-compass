local View = {}

local UI = Hub.ui
local Safe = require("safe")
local valid, try, call, get = Safe.valid, UI.try, Safe.call, Safe.get

local function fontSize(block)
    local font = get(block, "Font")
    return font ~= nil and get(font, "Size") or nil
end

local COLORS = {
    player = { R = 0.95, G = 0.93, B = 0.85, A = 1 },
    base = { R = 0.55, G = 0.8, B = 0.45, A = 1 },
    mark = { R = 0.95, G = 0.75, B = 0.3, A = 1 },
    death = { R = 0.9, G = 0.32, B = 0.25, A = 1 },
    tick = { R = 1, G = 1, B = 1, A = 0.4 },
    exit = { R = 0.4, G = 0.82, B = 0.95, A = 1 },
    place = { R = 0.75, G = 0.85, B = 1, A = 0.95 },
    hazard = { R = 0.72, G = 0.45, B = 0.95, A = 0.9 },
    body = { R = 0.35, G = 0.78, B = 0.66, A = 0.9 },
    artifact = { R = 1, G = 0.35, B = 0.75, A = 1 },
    hostile = { R = 1, G = 0.2, B = 0.15, A = 1 },
    person = { R = 0.95, G = 0.55, B = 0.5, A = 0.95 },
    animal = { R = 0.95, G = 0.7, B = 0.3, A = 0.95 },
}
local SMALL_SHARE = 0.6
local COLLAPSED, PASS_THROUGH, CLIP_TO_BOUNDS = 1, 3, 1
local MARGIN_SHARE, INSET_SHARE, DOT_SHARE, HEADING_SHARE = 0.025, 0.035, 0.05, 0.09
local COMPASS_WIDTH_SHARE, COMPASS_HEIGHT_FONTS, COMPASS_SPAN, TICK_STEP, TICK_FONT_SHARE = 0.34, 2.4, 180, 15, 0.7
local STRIP_FROM, STRIP_TO = -90, 450
local PIXEL_SLACK, ANGLE_SLACK = 0.25, 0.1
local TICK_WIDTH_FONTS, TICK_HEIGHT_SHARE, GLYPH_SHARE, LABEL_GAP_FONTS, LINE_FONTS, LABEL_ROWS, MEASURE_TICKS = 0.12, 0.3, 0.9, 0.6, 1.6, 3, 2
local REMEASURE_TICKS = 30
local SCREEN_CHECK_SECONDS, IDLE_SECONDS, TOAST_SECONDS = 1, 10, 0.1
View.NORTH_YAW = 90
local HEADINGS = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }

local state = { hud = nil, compass = nil, map = nil, screen = nil }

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

local templateCache = {}

local function templates(hud)
    local key = hud:GetAddress()
    local found = templateCache[key]
    if found and valid(found.canvas) and valid(found.text) then return found end
    local hudRoot = UI.treeRoot(hud)
    local itemName = try(function() return hud.BP_ItemName end)
    if not valid(itemName) then itemName = hudRoot and UI.find(hudRoot, "BP_ItemName") end
    local root = valid(itemName) and UI.treeRoot(itemName)
    if not root then return nil end
    found = { canvas = hudRoot, text = firstText(root) }
    templateCache = { [key] = found }
    return found
end

local function screen(pawn)
    local now = os.clock()
    if state.screen and now - state.screen.at < SCREEN_CHECK_SECONDS then return state.screen end
    local layout = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
    local size = valid(layout) and try(function() return layout:GetViewportSize(pawn) end)
    local scale = valid(layout) and try(function() return layout:GetViewportScale(pawn) end)
    if not size or type(size.X) ~= "number" or size.X <= 0 or type(scale) ~= "number" or scale <= 0 then return state.screen end
    local width, height = size.X / scale, size.Y / scale
    local changed = not state.screen or state.screen.width ~= width or state.screen.height ~= height or state.screen.changed
    state.screen = { width = width, height = height, at = now, changed = changed }
    return state.screen
end
View.screen = screen
View.templates = templates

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

local function panel(hud, clip)
    local widget = UI.make(hud, "CanvasPanel")
    if not valid(widget) then return nil end
    pcall(function()
        widget:SetVisibility(PASS_THROUGH)
        if clip then widget:SetClipping(CLIP_TO_BOUNDS) end
    end)
    return widget
end

local function label(hud, template, text, color, sizeShare)
    local block = UI.make(hud, "TextBlock")
    if not valid(block) then return nil end
    if valid(template) then UI.copyStyle(block, template) end
    pcall(function() block:SetVisibility(PASS_THROUGH) end)
    local font = sizeShare and UI.structValue(block, "Font", "font")
    if font then
        pcall(function()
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

local function plateOf(hud, root)
    local surface = UI.surface(hud)
    if valid(surface) then fill(root, surface) end
end

local function buildCompass(hud, t, T)
    local root = panel(hud)
    if not root then return nil end
    local slot = try(function() return t.canvas:AddChildToCanvas(root) end)
    if not valid(slot) then return nil end
    anchorTop(slot, 0.5, 0.5)
    plateOf(hud, root)
    local window, strip = panel(hud, true), panel(hud)
    if not (window and strip) then return nil end
    fill(root, window)
    local compass = { root = root, slot = slot, strip = strip, stripSlot = addTo(window, strip, 0, 0, false), marks = {}, markers = {}, hud = hud, t = t }
    compass.placed, compass.rows, compass.round, compass.translation = {}, {}, 0, { X = 0, Y = 0 }
    compass.toast = { at = -100, top = false, bottom = false }
    for angle = STRIP_FROM, STRIP_TO, TICK_STEP do
        local heading = angle % 45 == 0 and HEADINGS[(angle % 360) // 45 + 1]
        local block = heading and label(hud, t.text, T(heading)) or label(hud, t.text, "|", COLORS.tick, TICK_FONT_SHARE)
        if block then compass.marks[#compass.marks + 1] = { block = block, slot = addTo(strip, block, 0.5, 0.5, true), angle = angle } end
    end
    compass.fontSize = try(function() return t.text.Font.Size end) or 16
    return compass
end

local function buildMap(hud, t)
    local root = panel(hud)
    if not root then return nil end
    local slot = try(function() return t.canvas:AddChildToCanvas(root) end)
    if not valid(slot) then return nil end
    anchorTop(slot, 1, 1)
    plateOf(hud, root)
    local area, rotor, pan = panel(hud, true), panel(hud), panel(hud)
    if not (area and rotor and pan) then return nil end
    local map = { root = root, slot = slot, area = area, rotor = rotor, pan = pan, tiles = {}, dots = {}, hud = hud, round = 0, translation = { X = 0, Y = 0 } }
    map.areaSlot = addTo(root, area, 0, 0, false)
    map.rotorSlot = addTo(area, rotor, 0, 0, false)
    addTo(rotor, pan, 0, 0, false)
    pcall(function() rotor:SetRenderTransformPivot({ X = 0, Y = 0 }) end)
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
    state.compass, state.map, state.hud, state.screen = nil, nil, nil, nil
end

function View.forget()
    state.compass, state.map, state.hud, state.screen = nil, nil, nil, nil
    templateCache = {}
end

local function fontKey(block)
    local font = UI.structValue(block, "Font", "font")
    local object = font and try(function() return font.FontObject end)
    return valid(object) and object:GetAddress() or 0, font and font.Size or 0
end

-- WHY: MiseryInterface restyles the game's text when its font setting changes, but labels copied from it keep
-- the old font; the compass and map are rebuilt when their template's font changes.
local function restyled(hud)
    local now = os.clock()
    if not (state.compass or state.map) or now - (state.styleAt or -100) < SCREEN_CHECK_SECONDS then return false end
    state.styleAt = now
    local t = templates(hud)
    local object, size = fontKey(t and t.text)
    return object ~= state.fontObject or size ~= state.fontSize
end

local function ensure(hud, wantCompass, wantMap, T)
    local address = hud:GetAddress()
    if state.hud ~= address or restyled(hud) then
        View.destroy()
        state.hud = address
    end
    local needCompass = wantCompass and not (state.compass and valid(state.compass.root))
    local needMap = wantMap and not (state.map and valid(state.map.root))
    if not needCompass and not needMap then return end
    local t = templates(hud)
    if not t or not valid(t.canvas) then return end
    if not (state.compass or state.map) then state.fontObject, state.fontSize = fontKey(t.text) end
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

local function setPosition(slot, position)
    slot:SetPosition(position)
end

local function moveTo(entry, x, y)
    if entry.x and math.abs(entry.x - x) < PIXEL_SLACK and math.abs(entry.y - y) < PIXEL_SLACK then return end
    entry.x, entry.y = x, y
    entry.position = entry.position or {}
    entry.position.X, entry.position.Y = x, y
    pcall(setPosition, entry.slot, entry.position)
end

local function sizeTick(compass, entry)
    if entry.tickSlot and compass.height then
        pcall(function()
            entry.tickSlot:SetSize({ X = math.max(2, compass.fontSize * TICK_WIDTH_FONTS), Y = compass.height * TICK_HEIGHT_SHARE })
        end)
    end
end

local function layoutCompass(compass, view)
    local width = view.width * COMPASS_WIDTH_SHARE
    local height = compass.fontSize * COMPASS_HEIGHT_FONTS
    local margin = view.height * MARGIN_SHARE
    place(compass.slot, 0, margin, width, height)
    compass.width, compass.height, compass.top = width, height, margin
    compass.perDegree = width * 0.92 / COMPASS_SPAN
    for _, entry in ipairs(compass.marks) do
        if entry.slot then place(entry.slot, (entry.angle - STRIP_FROM) * compass.perDegree, height / 2) end
    end
    for _, entry in pairs(compass.markers) do
        sizeTick(compass, entry)
        entry.tickX, entry.x = nil, nil
    end
    compass.offset = nil
end

local function colorOf(marker)
    return marker.color or COLORS[marker.kind] or COLORS.mark
end
View.colorOf = colorOf

local function markerLabel(compass, marker)
    local entry = compass.markers[marker.key]
    if entry and valid(entry.block) then return entry end
    local block = label(compass.hud, compass.t.text, "", colorOf(marker), TICK_FONT_SHARE)
    if not block then return nil end
    entry = { block = block, slot = addTo(compass.root, block, 0.5, 0, true), text = "", seen = os.clock() }
    entry.tick = dot(compass.hud, colorOf(marker))
    entry.tickSlot = entry.tick and addTo(compass.root, entry.tick, 0.5, 1, false)
    sizeTick(compass, entry)
    compass.markers[marker.key] = entry
    return entry
end

-- WHY: sizes come from the label itself (other mods restyle text), measured every half second while shown, as a
-- collapsed label measures zero and remeasuring it every other tick made garbage; else from its font size.
local function labelSize(compass, entry)
    if entry.measure and shown[entry.block] ~= false then
        entry.measure = entry.measure - 1
        if entry.measure <= 0 then
            local size = call(entry.block, "GetDesiredSize")
            local ok = size and type(size.X) == "number" and size.X > 0 and type(size.Y) == "number" and size.Y > 0
            if not ok or size.Y ~= entry.height then entry.fontSize = fontSize(entry.block) or entry.fontSize end
            if ok then entry.width, entry.height = size.X, size.Y end
            entry.measure = ok and REMEASURE_TICKS or MEASURE_TICKS
        end
    end
    local font = entry.fontSize or compass.fontSize * TICK_FONT_SHARE
    return entry.width or #entry.text * font * GLYPH_SHARE, entry.height or font * LINE_FONTS, font
end

local function byStackX(a, b) return a.stackX < b.stackX end

local function number(value) return type(value) == "number" and value == value end

local function slotSpan(widget, canvas, viewHeight)
    local canvasAddress = canvas:GetAddress()
    for _ = 1, 8 do
        local parent = call(widget, "GetParent")
        if not valid(parent) then return nil end
        if parent:GetAddress() == canvasAddress then break end
        widget = parent
    end
    local slot = get(widget, "Slot")
    if not valid(slot) then return nil end
    local anchors, offsets = call(slot, "GetAnchors"), call(slot, "GetOffsets")
    local alignment, desired = call(slot, "GetAlignment"), call(widget, "GetDesiredSize")
    local low, high = anchors and anchors.Minimum, anchors and anchors.Maximum
    if not (low and high and offsets and alignment and desired) then return nil end
    if not (number(low.Y) and number(high.Y) and number(offsets.Top) and number(offsets.Bottom) and number(alignment.Y) and number(desired.Y)) then
        return nil
    end
    if math.abs(high.Y - low.Y) > 0.0001 then return low.Y * viewHeight + offsets.Top, high.Y * viewHeight - offsets.Bottom end
    local height = call(slot, "GetAutoSize") == true and desired.Y or offsets.Bottom
    local top = low.Y * viewHeight + offsets.Top - alignment.Y * height
    return top, top + height
end

-- WHY: the game's notification toasts can sit right under the compass; label rows a live toast would cover start
-- below it, and hide when its place cannot be read, so they never draw over it at any UI scale.
local function toastSpan(compass)
    local toast = compass.toast
    local now = os.clock()
    if now - toast.at < TOAST_SECONDS then return toast.top, toast.bottom end
    toast.at, toast.top, toast.bottom = now, false, false
    local notes = get(compass.hud, "BP_NotificationPanel")
    local grid = valid(notes) and get(notes, "VerticalGrid")
    local count = valid(grid) and call(grid, "GetChildrenCount")
    if type(count) ~= "number" or count <= 0 then return false, false end
    local top, bottom
    if state.screen and valid(compass.t.canvas) then top, bottom = slotSpan(notes, compass.t.canvas, state.screen.height) end
    toast.top, toast.bottom = top or -math.huge, bottom or math.huge
    return toast.top, toast.bottom
end

local function stack(compass, placed, count)
    for index = #placed, count + 1, -1 do placed[index] = nil end
    table.sort(placed, byStackX)
    local lineHeight, gap = 0, 0
    for index = 1, count do
        local entry = placed[index]
        local height, font
        entry.stackWidth, height, font = labelSize(compass, entry)
        lineHeight, gap = math.max(lineHeight, height), math.max(gap, font * LABEL_GAP_FONTS)
    end
    local rows, rowCount, top = compass.rows, 0, compass.height
    local toastTop, toastBottom = false, false
    if count > 0 then toastTop, toastBottom = toastSpan(compass) end
    if toastBottom and toastTop < compass.top + top + math.min(count, LABEL_ROWS) * lineHeight and toastBottom > compass.top + top then
        top = math.max(top, toastBottom - compass.top + gap)
    end
    compass.labelTop = top
    for index = 1, count do
        local entry = placed[index]
        local x, width = entry.stackX, entry.stackWidth
        local left, row = x - width / 2, nil
        for rowIndex = 1, rowCount do
            if left >= rows[rowIndex] + gap then row = rowIndex break end
        end
        if not row and rowCount < LABEL_ROWS then
            rowCount = rowCount + 1
            row = rowCount
        end
        if top == math.huge then row = nil end
        entry.row = row
        show(entry.block, row ~= nil)
        if row then
            rows[row] = x + width / 2
            moveTo(entry, x, top + (row - 1) * lineHeight)
        end
    end
end

local function setTranslation(widget, value) widget:SetRenderTranslation(value) end
local function setAngle(widget, angle) widget:SetRenderTransformAngle(angle) end

function View.updateCompass(yaw, markers, north)
    local compass = state.compass
    if not compass or not compass.width then return end
    local half = compass.width / 2
    local offset = half - (((yaw - north) % 360) - STRIP_FROM) * compass.perDegree
    if not compass.offset or math.abs(compass.offset - offset) >= PIXEL_SLACK then
        compass.offset = offset
        compass.translation.X = offset
        pcall(setTranslation, compass.strip, compass.translation)
    end
    local reach = half * 0.92
    local placed, count, now = compass.placed, 0, os.clock()
    local round = compass.round + 1
    compass.round = round
    for _, marker in ipairs(markers) do
        local entry = marker.pin and markerLabel(compass, marker)
        if entry and entry.slot then
            entry.round, entry.seen = round, now
            if entry.text ~= marker.text then
                entry.text = marker.text
                UI.setText(entry.block, marker.text)
                entry.measure = MEASURE_TICKS
                entry.fontSize = fontSize(entry.block)
            end
            local diff = math.max(-COMPASS_SPAN / 2, math.min(COMPASS_SPAN / 2, wrap(marker.bearing - yaw)))
            local x = half + diff / (COMPASS_SPAN / 2) * reach
            if entry.tickSlot then
                show(entry.tick, true)
                entry.tickPosition = entry.tickPosition or {}
                if entry.tickX == nil or math.abs(entry.tickX - x) >= PIXEL_SLACK then
                    entry.tickX, entry.tickPosition.X, entry.tickPosition.Y = x, x, compass.height
                    pcall(setPosition, entry.tickSlot, entry.tickPosition)
                end
            end
            count = count + 1
            placed[count], entry.stackX = entry, x
        end
    end
    stack(compass, placed, count)
    for key, entry in pairs(compass.markers) do
        if entry.round ~= round then
            if now - entry.seen >= IDLE_SECONDS then
                remove(entry.block)
                remove(entry.tick)
                compass.markers[key] = nil
            else
                show(entry.block, false)
                show(entry.tick, false)
            end
        end
    end
end

local function layoutMap(map, view, sizeShare)
    local size = view.height * sizeShare
    local margin = view.height * MARGIN_SHARE
    local inset = size * INSET_SHARE
    local area = size - inset * 2
    place(map.slot, -margin, margin, size, size)
    place(map.areaSlot, inset, inset, area, area)
    place(map.rotorSlot, area / 2, area / 2, 0, 0)
    local dotSize = size * DOT_SHARE
    if map.playerSlot then place(map.playerSlot, size / 2, size / 2, dotSize, dotSize) end
    if map.headingSlot then place(map.headingSlot, size / 2, size / 2, dotSize * 0.3, size * HEADING_SHARE) end
    map.size, map.inset, map.area, map.dotSize = size, inset, area, dotSize
    map.layout = nil
    for _, entry in pairs(map.dots) do
        entry.x = nil
        local share = entry.small and SMALL_SHARE or 1
        if entry.slot then place(entry.slot, 0, 0, dotSize * share, dotSize * share) end
    end
end

local function mapDot(map, marker)
    local entry = map.dots[marker.key]
    if entry and valid(entry.image) then return entry end
    local image = dot(map.hud, colorOf(marker), 45)
    if not image then return nil end
    entry = { image = image, slot = addTo(map.root, image, 0.5, 0.5, false), seen = os.clock() }
    if entry.slot and map.dotSize then place(entry.slot, 0, 0, map.dotSize, map.dotSize) end
    entry.small = marker.small
    if entry.slot and map.dotSize and marker.small then place(entry.slot, 0, 0, map.dotSize * SMALL_SHARE, map.dotSize * SMALL_SHARE) end
    map.dots[marker.key] = entry
    return entry
end

local function tileImage(map, tile)
    local entry = map.tiles[tile.key]
    local display = valid(tile.display)
    if display and entry and valid(entry.image) and entry.target == tile.display then return entry end
    if entry then
        remove(entry.image)
        map.tiles[tile.key] = nil
    end
    if not display then return nil end
    local image = UI.make(map.hud, "Image")
    if not valid(image) then return nil end
    pcall(function()
        image:SetVisibility(PASS_THROUGH)
        image:SetBrushResourceObject(tile.display)
    end)
    entry = { image = image, slot = addTo(map.pan, image, 0, 0, false), target = tile.display }
    map.tiles[tile.key] = entry
    return entry
end

local function layoutTiles(map, tiles, anchorX, anchorY, scale, tileSize)
    local wanted = {}
    for _, tile in ipairs(tiles) do
        wanted[tile.key] = true
        local entry = tileImage(map, tile)
        if entry and entry.slot then
            local x = (tile.ty * tileSize - anchorY) * scale
            local y = (anchorX - (tile.tx + 1) * tileSize) * scale
            show(entry.image, true)
            place(entry.slot, x, y, tileSize * scale, tileSize * scale)
        end
    end
    for key, entry in pairs(map.tiles) do
        if not wanted[key] then
            remove(entry.image)
            map.tiles[key] = nil
        end
    end
end

function View.updateMap(here, yaw, rangeMeters, tiles, tileSize, markers, facing)
    local map = state.map
    if not map or not map.area then return end
    local width = rangeMeters * 100
    local scale = map.area / width
    local anchorX, anchorY = math.floor(here.X / tileSize) * tileSize, math.floor(here.Y / tileSize) * tileSize
    local same = map.layout and map.layout.count == #tiles and map.layout.anchorX == anchorX and map.layout.anchorY == anchorY and map.layout.scale == scale
    if same then
        for index, tile in ipairs(tiles) do
            if map.layout.keys[index] ~= tile.key then
                same = false
                break
            end
        end
    end
    if not same then
        local keys = {}
        for index, tile in ipairs(tiles) do keys[index] = tile.key end
        map.layout = { count = #tiles, anchorX = anchorX, anchorY = anchorY, scale = scale, keys = keys }
        layoutTiles(map, tiles, anchorX, anchorY, scale, tileSize)
        map.panX = nil
    end
    local panX, panY = (anchorY - here.Y) * scale, (here.X - anchorX) * scale
    if not map.panX or math.abs(map.panX - panX) >= PIXEL_SLACK or math.abs(map.panY - panY) >= PIXEL_SLACK then
        map.panX, map.panY = panX, panY
        map.translation.X, map.translation.Y = panX, panY
        pcall(setTranslation, map.pan, map.translation)
    end
    if not map.angle or math.abs(wrap(map.angle + yaw)) >= ANGLE_SLACK then
        map.angle = -yaw
        pcall(setAngle, map.rotor, -yaw)
    end
    local headingAngle = wrap(facing - yaw)
    if map.heading and (not map.headingAngle or math.abs(wrap(map.headingAngle - headingAngle)) >= ANGLE_SLACK) then
        map.headingAngle = headingAngle
        pcall(setAngle, map.heading, headingAngle)
    end
    local radians = math.rad(yaw)
    local cosine, sine = math.cos(radians), math.sin(radians)
    local limit = map.area / 2 - map.dotSize / 2
    local now = os.clock()
    local round = map.round + 1
    map.round = round
    for _, marker in ipairs(markers) do
        local dx, dy = marker.X - here.X, marker.Y - here.Y
        local forward, right = dx * cosine + dy * sine, -dx * sine + dy * cosine
        local x, y = right * scale, -forward * scale
        local edge = math.max(math.abs(x), math.abs(y))
        local entry = (marker.pin or edge <= limit) and mapDot(map, marker)
        if entry and entry.slot then
            entry.round, entry.seen = round, now
            if edge > limit then x, y = x * limit / edge, y * limit / edge end
            show(entry.image, true)
            moveTo(entry, map.size / 2 + x, map.size / 2 + y)
        end
    end
    for key, entry in pairs(map.dots) do
        if entry.round ~= round then
            if now - entry.seen >= IDLE_SECONDS then
                remove(entry.image)
                map.dots[key] = nil
            else
                show(entry.image, false)
            end
        end
    end
end

function View.debugCompass(holding)
    local compass = state.compass
    if not compass then return { built = false, holding = holding } end
    local labels, rows = 0, 0
    for _, entry in pairs(compass.markers) do
        if shown[entry.block] then
            labels = labels + 1
            rows = math.max(rows, entry.row or 0)
        end
    end
    local toast = compass.toast
    return {
        built = true, holding = holding, visible = shown[compass.root] == true, labels = labels, rows = rows,
        top = compass.top, height = compass.height, labelTop = compass.labelTop ~= math.huge and compass.labelTop or -1,
        toastTop = toast.top == -math.huge and -1 or toast.top or 0, toastBottom = toast.bottom == math.huge and -1 or toast.bottom or 0,
    }
end

function View.step(hud, pawn, options, T)
    if not valid(hud) then return false end
    ensure(hud, options.compass, options.minimap, T)
    local view = screen(pawn)
    if not view then return false end
    local compass, map = state.compass, state.map
    if compass then show(compass.root, options.compassShown and not options.hidden) end
    if map then show(map.root, options.minimap and not options.hidden) end
    if view.changed or options.resized then
        if compass then layoutCompass(compass, view) end
        if map then layoutMap(map, view, options.mapSize) end
        view.changed = false
    end
    return not options.hidden
end

return View
