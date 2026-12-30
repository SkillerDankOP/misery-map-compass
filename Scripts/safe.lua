local Safe = { valid = Hub.ui.valid }

local function invoke(object, name, ...) return object[name](object, ...) end

function Safe.call(object, name, ...)
    local ok, result = pcall(invoke, object, name, ...)
    if ok then return result end
end

local function index(object, key) return object[key] end

function Safe.get(object, key)
    local ok, result = pcall(index, object, key)
    if ok then return result end
end

return Safe
