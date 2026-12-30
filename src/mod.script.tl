local vehicles = ug_require "apasz_ghost_vehicles::/ghost_vehicles/vehicles.tl" as GhostVehicles
local settings = ug_require "apasz_ghost_vehicles::/ghost_vehicles/settings.tl" as GhostVehicleSettings
local logger = ug_require "apasz_ghost_vehicles::/ghost_vehicles/logger.tl" as ModLogging.Logger
local nativeMetadata = ug_require "::/base/model_metadata_util.lua" as ModelMetadataUtil
local mathUtil = ug_require "::/scripts/mathutil.lua" as MathUtil

local type AllModParams = {string: {string: number}}
local type ScriptHook = function(table, {string: string}, AllModParams)

local record ModScript
    runFn: ScriptHook
    postRunFn: ScriptHook
end

local record MovementMetadata
    topSpeed: number
end

local record Update
    id: integer
    model: Model
    spec: GhostVehicles.VehicleSpec
end

local FLOAT_SIGNIFICAND_BITS = 24

local function configuration(allModParams: AllModParams, modId: string): GhostVehicleSettings.Config
    if type(allModParams) ~= "table" or type(allModParams[modId]) ~= "table" then
        return logger.fail("Missing mod parameters")
    end
    return settings.parse(allModParams[modId])
end

local function metadataFor(model: Model, kind: GhostVehicles.VehicleKind): GhostVehicles.Metadata
    if type(model) ~= "table" or type(model.metadata) ~= "table" then
        return logger.fail("Missing " .. kind .. " metadata")
    end
    local metadata = model.metadata as GhostVehicles.Metadata
    if type(metadata.transportVehicle) ~= "table" or type(metadata.cost) ~= "table"
        or type(metadata.maintenance) ~= "table" then
        return logger.fail("Incomplete " .. kind .. " transport or cost metadata")
    end
    return metadata
end

local function movement(metadata: GhostVehicles.Metadata, spec: GhostVehicles.VehicleSpec): MovementMetadata
    local physical = metadata.landVehicle as MovementMetadata
    if spec.carrier == "WATER" then
        physical = metadata.waterVehicle as MovementMetadata
    elseif spec.carrier == "AIR" then
        physical = metadata.airVehicle as MovementMetadata
    end
    if type(physical) ~= "table" then return logger.fail("Missing " .. spec.kind .. " movement metadata") end
    return physical
end

local function singleRecord<T>(records: {T}, kind: GhostVehicles.VehicleKind): T
    if type(records) ~= "table" or #records ~= 1 or type(records[1]) ~= "table" then
        return logger.fail("Unexpected " .. kind .. " compartment layout")
    end
    return records[1]
end

local function cargoEntry(
    metadata: GhostVehicles.Metadata, kind: GhostVehicles.VehicleKind
): ModelMetadata.TransportVehicle.CargoEntry
    local compartment = singleRecord(metadata.transportVehicle.compartments, kind)
    local entry = singleRecord(compartment.loadConfigs, kind).cargoEntry
    if type(entry) ~= "table" then return logger.fail("Missing " .. kind .. " cargo entry") end
    -- The game counts capacity only for entries with a cargo class or type.
    local cargo = entry.cargoTypeSet
    if type(cargo) == "table" and (
        (type(cargo.cargoClassesIncluded) == "table" and #cargo.cargoClassesIncluded > 0)
        or (type(cargo.cargoTypesIncluded) == "table" and #cargo.cargoTypesIncluded > 0)
    ) then
        return entry
    end
    return logger.fail("Missing " .. kind .. " cargo types")
end

local function costValue(basis: GhostVehicleSettings.CostBasis, original: integer): integer
    if basis == "auto" then return -1 end
    if basis == "free" then return 0 end
    if basis == "original" then return original end
    return logger.fail("Unknown cost basis: " .. tostring(basis))
end

local function matchesFloat(actual: number, expected: number): boolean
    if actual == expected then return true end
    if type(actual) ~= "number" then return false end
    -- Lua 5.2 has no string.pack. Accept only the nearest native float, with ties to even.
    local fraction, exponent = math.frexp(expected)
    local units = fraction * 2 ^ FLOAT_SIGNIFICAND_BITS
    local rounded = math.floor(units)
    local remainder = units - rounded
    if remainder > 0.5 or (remainder == 0.5 and rounded % 2 == 1) then
        rounded = rounded + 1
    end
    return actual == math.ldexp(rounded, exponent - FLOAT_SIGNIFICAND_BITS)
end

local function finiteNonnegative(value: number): boolean
    return type(value) == "number" and value >= 0 and value < math.huge
end

local function difficultyMultiplier(value: number | nil, field: string): number
    if value == nil then return 1 end
    if not finiteNonnegative(value) then return logger.fail("Invalid " .. field .. " multiplier") end
    return value
end

local function applyCosts(
    name: string, model: Model, spec: GhostVehicles.VehicleSpec, config: GhostVehicleSettings.Config
): boolean
    local economy = config.economy
    local metadata = model.metadata as GhostVehicles.Metadata
    local cost, maintenance = metadata.cost, metadata.maintenance
    local price, upkeep = cost.price, maintenance.runningCosts
    local scale = economy.upkeep == "original" and vehicles.ORIGINAL_UPKEEP_SCALE or 1
    local changed = cost.priceScale ~= 1 or not matchesFloat(maintenance.runningCostScale, scale)
    cost.priceScale = 1
    maintenance.runningCostScale = scale
    cost.price = costValue(economy.purchase, spec.price)
    maintenance.runningCosts = costValue(economy.upkeep, spec.runningCosts)
    if cost.price < 0 or maintenance.runningCosts < 0 then
        -- The base modifier ran before the selected speed and capacity were available.
        nativeMetadata.addCostMetadata(name, model as table)
        if not finiteNonnegative(cost.price) or cost.price % 1 ~= 0 or not finiteNonnegative(maintenance.runningCosts) then
            return logger.fail("Could not calculate " .. spec.kind .. " costs")
        end
        -- Match the game's post-load rounding after it calculates the base costs.
        if config.purchaseMultiplier ~= 1 then
            cost.price = mathUtil.round(cost.price * config.purchaseMultiplier)
        end
        if config.upkeepMultiplier ~= 1 then
            maintenance.runningCosts = mathUtil.round(maintenance.runningCosts * config.upkeepMultiplier)
        end
    end
    return changed or price ~= cost.price or not matchesFloat(upkeep, maintenance.runningCosts)
end

local function configureModel(
    name: string, model: Model, spec: GhostVehicles.VehicleSpec, config: GhostVehicleSettings.Config
): boolean
    local metadata = metadataFor(model, spec.kind)
    local physical = movement(metadata, spec)
    local speed = settings.topSpeed(spec, config.speed)
    local loadSpeed = config.fastLoading and vehicles.FAST_LOAD_SPEED or vehicles.NORMAL_LOAD_SPEED
    local changed = not matchesFloat(physical.topSpeed, speed)
        or metadata.transportVehicle.loadSpeed ~= loadSpeed
    physical.topSpeed = speed
    metadata.transportVehicle.loadSpeed = loadSpeed
    if spec.capacityKey ~= nil then
        local entry = cargoEntry(metadata, spec.kind)
        local capacity = config.capacities[spec.capacityKey] * vehicles.CAPACITY_SCALE
        changed = changed or entry.capacity ~= capacity
        entry.capacity = capacity
    end

    local costsChanged = applyCosts(name, model, spec, config)
    return changed or costsChanged
end

local function verifyValue(
    kind: GhostVehicles.VehicleKind, field: string, expected: number, actual: number, allowFloat: boolean
)
    if actual ~= expected and not (allowFloat and matchesFloat(actual, expected)) then
        logger.fail(string.format("Failed to apply %s %s: expected %s, read back %s",
            kind, field, tostring(expected), tostring(actual)))
    end
end

local function writeUpdate(update: Update)
    local spec = update.spec
    local kind = spec.kind
    -- Snapshot scalars before the setter can normalize its input in place.
    local metadata = update.model.metadata as GhostVehicles.Metadata
    local capacity = spec.capacityKey ~= nil and cargoEntry(metadata, kind).capacity or nil
    local price, priceScale = metadata.cost.price, metadata.cost.priceScale
    local upkeep, upkeepScale = metadata.maintenance.runningCosts, metadata.maintenance.runningCostScale
    local loadSpeed, speed = metadata.transportVehicle.loadSpeed, movement(metadata, spec).topSpeed

    -- The setter does not reliably return a success flag.
    api.res.modelRep.setAsTable(update.id, update.model)
    local actual = metadataFor(api.res.modelRep.getAsTable(update.id), kind)
    if capacity ~= nil then
        verifyValue(kind, "capacity", capacity, cargoEntry(actual, kind).capacity, false)
    end
    verifyValue(kind, "purchase cost", price, actual.cost.price, false)
    verifyValue(kind, "upkeep", upkeep, actual.maintenance.runningCosts, true)
    verifyValue(kind, "loading speed", loadSpeed, actual.transportVehicle.loadSpeed, false)
    verifyValue(kind, "top speed", speed, movement(actual, spec).topSpeed, true)
    verifyValue(kind, "price scale", priceScale, actual.cost.priceScale, false)
    verifyValue(kind, "upkeep scale", upkeepScale, actual.maintenance.runningCostScale, true)
end

local function applyConfiguration(prefix: string, config: GhostVehicleSettings.Config)
    -- The game scales loaded models. Only reapply difficulty when recalculating automatic costs here.
    local economy = config.economy
    if economy.purchase == "auto" or economy.upkeep == "auto" then
        local costs = api.res.getBaseConfig().costs
        if economy.purchase == "auto" then
            config.purchaseMultiplier = difficultyMultiplier(costs.vehiclePurchaseCostScale, "purchase cost")
        end
        if economy.upkeep == "auto" then
            config.upkeepMultiplier = difficultyMultiplier(costs.vehicleMaintenanceScale, "upkeep")
        end
    end

    -- Validate all detached models before changing the repository.
    local updates: {Update} = {}
    for _, spec in ipairs(vehicles.catalog) do
        local name = prefix .. spec.modelPath
        local id = api.res.modelRep.find(name)
        if id == -1 then logger.fail("Vehicle model was not loaded: " .. name) end
        local model = api.res.modelRep.getAsTable(id)
        if configureModel(name, model, spec, config) then
            table.insert(updates, { id = id, model = model, spec = spec })
        end
    end
    for _, update in ipairs(updates) do writeUpdate(update) end
    logger.debug(string.format("Updated %d of %d vehicles. Economy=%s, speed=%s, fastLoading=%s",
        #updates, #vehicles.catalog, config.economy.mode, config.speed.mode, tostring(config.fastLoading)))
end

function data(): ModScript
    return {
        runFn = function(_captureParams: table, _configDict: {string: string}, allModParams: AllModParams)
            local modId = getCurrentModId()
            local config = configuration(allModParams, modId)
            local prefix = modId .. "::"
            local ownModels: {string: GhostVehicles.VehicleSpec} = {}
            for _, spec in ipairs(vehicles.catalog) do
                ownModels[prefix .. spec.modelPath] = spec
            end
            addModifier("loadModel", function(name: string, model: Model): Model
                local spec = ownModels[name]
                if spec ~= nil then
                    configureModel(name, model, spec, config)
                    -- Remove native emission minimums and wear penalties after score conversion.
                    model.metadata["emissions"] = vehicles.zeroEmissions()
                end
                return model
            end)
        end,
        postRunFn = function(_captureParams: table, _configDict: {string: string}, allModParams: AllModParams)
            local modId = getCurrentModId()
            applyConfiguration(modId .. "::", configuration(allModParams, modId))
        end,
    }
end
