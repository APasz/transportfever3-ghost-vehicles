local vehicles = ug_require "apasz_ghost_vehicles::/ghost_vehicles/vehicles.tl" as GhostVehicles
local logger = ug_require "apasz_ghost_vehicles::/ghost_vehicles/logger.tl" as ModLogging.Logger

local economyProfiles: {GhostVehicleSettings.EconomyProfile} = {
    { mode = "auto", name = "APASZ_GHOST_ECONOMY_AUTO", purchase = "auto", upkeep = "auto" },
    { mode = "free", name = "APASZ_GHOST_ECONOMY_FREE", purchase = "free", upkeep = "free" },
    { mode = "free_upkeep", name = "APASZ_GHOST_ECONOMY_FREE_UPKEEP", purchase = "auto", upkeep = "free" },
    { mode = "free_purchase", name = "APASZ_GHOST_ECONOMY_FREE_PURCHASE", purchase = "free", upkeep = "auto" },
    { mode = "original", name = "APASZ_GHOST_ECONOMY_ORIGINAL", purchase = "original", upkeep = "original" },
}

local economy: GhostVehicleSettings.Parameter = {
    key = "economyProfile", name = "APASZ_GHOST_ECONOMY", tooltip = "APASZ_GHOST_ECONOMY_TOOLTIP",
    uiType = "ComboBox", values = {}, defaultIndex = 0,
}
for _, profile in ipairs(economyProfiles) do table.insert(economy.values, profile.name) end

local speedProfiles: {GhostVehicleSettings.SpeedProfile} = {
    { mode = "original", name = "APASZ_GHOST_SPEED_ORIGINAL", multiplier = 1, limitWagon = false },
    { mode = "standard", name = "APASZ_GHOST_SPEED_STANDARD", multiplier = 1, limitWagon = false },
    { mode = "slow", name = "APASZ_GHOST_SPEED_SLOW", multiplier = 0.5, limitWagon = false },
    { mode = "fast", name = "APASZ_GHOST_SPEED_FAST", multiplier = 2, limitWagon = false },
    { mode = "standard_wagon", name = "APASZ_GHOST_SPEED_STANDARD_WAGON", multiplier = 1, limitWagon = true },
}

local speed: GhostVehicleSettings.Parameter = {
    key = "speedProfile", name = "APASZ_GHOST_SPEED", tooltip = "APASZ_GHOST_SPEED_TOOLTIP",
    uiType = "ComboBox", values = {}, defaultIndex = 0,
}
for _, profile in ipairs(speedProfiles) do table.insert(speed.values, profile.name) end

local standardLimits: {GhostVehicles.Carrier: number} = { RAIL = 160, ROAD = 80, TRAM = 60, WATER = 40 }
local function topSpeed(spec: GhostVehicles.VehicleSpec, profile: GhostVehicleSettings.SpeedProfile): number
    -- A capacity-only wagon must not impose a lower speed on an otherwise real train/tram.
    if profile.mode == "original" or (vehicles.isWagon(spec) and not profile.limitWagon) then
        return vehicles.MAX_SPEED_KMH / 3.6
    end
    local limit: number
    if spec.carrier == "AIR" then
        limit = spec.kind == "helicopter" and 250 or 800
    else
        limit = standardLimits[spec.carrier]
        if limit == nil then return logger.fail("Missing speed limit for " .. spec.carrier) end
    end
    return math.min(limit * profile.multiplier, vehicles.MAX_SPEED_KMH) / 3.6
end

local loading: GhostVehicleSettings.Parameter = {
    key = "fastLoading", name = "APASZ_GHOST_FAST_LOADING", tooltip = "APASZ_GHOST_FAST_LOADING_TOOLTIP",
    uiType = "CheckBox", values = { "APASZ_GHOST_OFF", "APASZ_GHOST_ON" }, defaultIndex = 0,
}
local definitions: {GhostVehicleSettings.Parameter} = { economy, speed, loading }
local capacities: {GhostVehicles.CapacityKey: GhostVehicleSettings.Parameter} = {}

local CAPACITY_STEP = 5
local capacityValues: {integer} = { vehicles.MIN_CAPACITY }
for capacity = CAPACITY_STEP, vehicles.MAX_CAPACITY, CAPACITY_STEP do
    table.insert(capacityValues, capacity)
end
local capacityLabels: {string} = {}
local defaultCapacityIndex = -1
for index, capacity in ipairs(capacityValues) do
    table.insert(capacityLabels, tostring(capacity))
    if capacity == vehicles.DEFAULT_CAPACITY then defaultCapacityIndex = index - 1 end
end
assert(defaultCapacityIndex >= 0, "Default capacity must be a selectable value")
for _, spec in ipairs(vehicles.catalog) do
    local capacityKey = spec.capacityKey
    if capacityKey ~= nil then
        local key = spec.name:gsub("_NAME$", "_CAPACITY")
        -- New keys prevent saved one-unit slider indices from selecting different capacities.
        local parameterKey = (capacityKey as GhostVehicles.CapacityKey) .. "Step" .. tostring(CAPACITY_STEP)
        local definition: GhostVehicleSettings.Parameter = {
            key = parameterKey, name = key, tooltip = key .. "_TOOLTIP", uiType = "Slider",
            values = capacityLabels, defaultIndex = defaultCapacityIndex,
        }
        table.insert(definitions, definition)
        capacities[capacityKey] = definition
    end
end

local function selectedIndex(params: {string: number}, definition: GhostVehicleSettings.Parameter): integer
    local value = params[definition.key]
    if value == nil then return definition.defaultIndex + 1 end
    if type(value) == "number" and value >= 1 and value <= #definition.values then
        local index = math.floor(value)
        if index == value then return index end
    end
    return logger.fail(string.format("Invalid %s. Select an integer from 1 to %d. Received %s.",
        definition.key, #definition.values, tostring(value)))
end

local function parse(params: {string: number}): GhostVehicleSettings.Config
    local config: GhostVehicleSettings.Config = {
        economy = economyProfiles[selectedIndex(params, economy)],
        purchaseMultiplier = 1, upkeepMultiplier = 1,
        speed = speedProfiles[selectedIndex(params, speed)],
        fastLoading = selectedIndex(params, loading) == 2,
        capacities = {},
    }
    for key, definition in pairs(capacities) do
        config.capacities[key] = capacityValues[selectedIndex(params, definition)]
    end
    return config
end

return {
    economyProfiles = economyProfiles,
    speedProfiles = speedProfiles,
    parameters = definitions,
    parse = parse,
    topSpeed = topSpeed,
} as GhostVehicleSettings
