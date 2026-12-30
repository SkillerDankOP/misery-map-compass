local Safe = {}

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
