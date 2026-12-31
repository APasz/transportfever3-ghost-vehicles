local root, compile, ghosts, stock = ...

-- Both Modify and Replace get their required tags from the selected consists.
local function consist(...)
    local parts = {}
    for index, model in ipairs({ ... }) do parts[index] = { part = { modelId = model } } end
    return { transportVehicleConfig = { vehicles = parts, muFileNames = {} } }
end

local gui = setmetatable({
    orderedPairs = pairs,
    api = {
        type = { ComponentType = { TRANSPORT_VEHICLE = 1, VEHICLE_DEPOT = 2 } },
        engine = { getComponent = function(entity) return entity end },
        res = {
            modelRep = { get = function(model) return model end },
            multipleUnitRep = { getAll = function() return {} end },
        },
    },
}, { __index = _G })
local function arrayContains(list, value)
    for _, item in ipairs(list) do
        if item == value then return true end
    end
    return false
end
gui.ug_require = function(path)
    if path == "::/scripts/table_util.tl" then return { arrayContains = arrayContains } end
    if path == "/gui/main/react.lua" then return { RegisterRecipe = function() end } end
end
local path = "gui/line_vehicle_mgmt/vehicle_store_util.tl"
local store = assert(load(compile(root, path), "@" .. path, "t", gui))()
local depot = store.getDepotFilterTags({ filterTags = { "default" } })
local filterParams = { year = 2083 } -- Year of the reported replacement failure.

local function available(model, carrier, tags)
    local vehicle = model.metadata.transportVehicle
    local entry = {
        filterTags = vehicle.filterTags,
        carriersMap = { [vehicle.carrier] = true },
        vehicleData = model.metadata.availability,
        multipleUnit = false,
    }
    local filter = { carrier = carrier, filterTags = tags, singleVehicles = true, text = "", engines = {} }
    return store.vehicleFilter(entry, filterParams, filter)
end

local function checkSelection(carrier, selection, ...)
    local required = store.getVehicleFilterTags(selection)
    assert(#required == 1 and required[1] == "default", "Unexpected replacement filter")
    for _, model in ipairs({ ... }) do
        local name = model.metadata.description.name
        assert(available(model, carrier, depot), "Missing from depot: " .. name)
        assert(available(model, carrier, required), "Missing from mixed consist replacements: " .. name)
    end
end

local train = consist(ghosts.locomotive, ghosts.locomotive_power, stock.flatbed)
local tram = consist(stock.tram, ghosts.tram_locomotive, ghosts.tram_wagon)
checkSelection("RAIL", { train }, stock.locomotive, stock.flatbed, ghosts.locomotive, ghosts.wagon)
checkSelection("RAIL", { train, consist(stock.locomotive, ghosts.wagon) }, stock.locomotive, stock.flatbed, ghosts.wagon)
checkSelection("TRAM", { tram }, stock.tram, ghosts.tram, ghosts.tram_locomotive, ghosts.tram_wagon)

-- One restricted part affects the whole selection, even on a different train.
local restricted = { metadata = { transportVehicle = { filterTags = { "express" } } } }
local required = store.getVehicleFilterTags({ train, consist(stock.locomotive, restricted) })
assert(not available(stock.flatbed, "RAIL", required), "Respect additional depot restrictions")
assert(store.depotMatchesVehicleFilterTags({ "default", "express" }, required))
assert(not store.depotMatchesVehicleFilterTags({}, depot), "Hidden parts must stay hidden")
print("Depot and replacement filters passed for mixed trains, multiple selections and trams.")
