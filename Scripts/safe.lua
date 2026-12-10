local Safe = {}

-- WHY: Hub.ui.valid and try(function() ... end) build a closure per call, about 80 bytes; per-frame loops made
-- MiseryMap the largest source of shared garbage. These pcall fixed functions, which allocates nothing.
local function isValid(object) return object:IsValid() end

function Safe.valid(object)
    if object == nil then return false end
    local ok, result = pcall(isValid, object)
    return ok and result == true
end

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
