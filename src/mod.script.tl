local vehicles = ug_require("apasz_ghost_vehicles::/ghost_vehicles/vehicles.tl") as GhostVehicles
local settings = ug_require "apasz_ghost_vehicles::/ghost_vehicles/settings.tl" as GhostVehicleSettings
local logger = ug_require "apasz_ghost_vehicles::/ghost_vehicles/logger.tl" as ModLogging.Logger
local nativeMetadata = ug_require "::/base/model_metadata_util.lua" as ModelMetadataUtil

local type AllModParams = {string: {string: number}}
local type ScriptHook = function(table, {string: string}, AllModParams)

local record ModScript
    runFn: ScriptHook
    postRunFn: ScriptHook
end

local SPEED_WRITE_TOLERANCE_MPS = 0.00001

local record MovementMetadata
    topSpeed: number
end

local function movement(model: Model): MovementMetadata
    local physical = (model.metadata["landVehicle"] or model.metadata["waterVehicle"]
        or model.metadata["airVehicle"]) as MovementMetadata
    if physical == nil then return logger.fail("Vehicle has no movement metadata") end
    return physical
end

local function configuration(allModParams: AllModParams): GhostVehicleSettings.Config
    local params = allModParams[getCurrentModId()]
    if params == nil then return logger.fail("Missing mod parameters") end
    return settings.parse(params)
end

local function cargoEntry(model: Model, kind: GhostVehicles.VehicleKind): ModelMetadata.TransportVehicle.CargoEntry
    local vehicle = model.metadata["transportVehicle"] as ModelMetadata.TransportVehicle
    if vehicle == nil or vehicle.compartments == nil
        or #vehicle.compartments ~= 1
        or vehicle.compartments[1].loadConfigs == nil
        or #vehicle.compartments[1].loadConfigs ~= 1
        or vehicle.compartments[1].loadConfigs[1].cargoEntry == nil
    then
        return logger.fail("Unexpected " .. kind .. " compartment layout")
    end
    return vehicle.compartments[1].loadConfigs[1].cargoEntry
end

local function costValue(basis: GhostVehicleSettings.CostBasis, original: integer): integer
    if basis == "auto" then return -1 end
    if basis == "free" then return 0 end
    if basis == "original" then return original end
    return logger.fail("Unknown cost basis: " .. tostring(basis))
end

local function configureModel(
    name: string, model: Model, spec: GhostVehicles.VehicleSpec, config: GhostVehicleSettings.Config
)
    movement(model).topSpeed = settings.topSpeed(spec, config.speed)
    if spec.capacityKey ~= nil then
        cargoEntry(model, spec.kind).capacity = config.capacities[spec.capacityKey] * vehicles.CAPACITY_SCALE
    end
    local transport = model.metadata["transportVehicle"] as ModelMetadata.TransportVehicle
    transport.loadSpeed = config.fastLoading and vehicles.FAST_LOAD_SPEED or vehicles.NORMAL_LOAD_SPEED
    local cost = model.metadata["cost"] as ModelMetadata.Cost
    local maintenance = model.metadata["maintenance"] as ModelMetadata.Maintenance
    cost.price = costValue(config.economy.purchase, spec.price)
    cost.priceScale = 1
    maintenance.runningCosts = costValue(config.economy.upkeep, spec.runningCosts)
    maintenance.runningCostScale = config.economy.upkeep == "original" and 0.1 or 1
    -- The base modifier already ran; recalculate its -1 fields using the selected speed and capacity.
    nativeMetadata.addCostMetadata(name, model as table)
end

local function verifyValue(
    kind: GhostVehicles.VehicleKind, field: string, expected: number, actual: number, tolerance: number
)
    if type(actual) ~= "number" or actual ~= actual or math.abs(actual - expected) > tolerance then
        logger.fail(string.format("Failed to apply %s %s: expected %s, read back %s",
            kind, field, tostring(expected), tostring(actual)))
    end
end

local function applyConfiguration(spec: GhostVehicles.VehicleSpec, config: GhostVehicleSettings.Config)
    local name = getCurrentModId() .. "::" .. spec.modelPath
    local id = api.res.modelRep.find(name)
    if id == -1 then logger.fail("Vehicle model was not loaded: " .. name) end
    local model = api.res.modelRep.getAsTable(id)
    configureModel(name, model, spec, config)
    -- Verify the stored model; this setter does not reliably return a success flag.
    api.res.modelRep.setAsTable(id, model)
    local written = api.res.modelRep.getAsTable(id)
    if spec.capacityKey ~= nil then
        verifyValue(spec.kind, "capacity", cargoEntry(model, spec.kind).capacity, cargoEntry(written, spec.kind).capacity, 0)
    end
    verifyValue(spec.kind, "purchase cost", (model.metadata["cost"] as ModelMetadata.Cost).price,
        (written.metadata["cost"] as ModelMetadata.Cost).price, 0)
    verifyValue(spec.kind, "upkeep", (model.metadata["maintenance"] as ModelMetadata.Maintenance).runningCosts,
        (written.metadata["maintenance"] as ModelMetadata.Maintenance).runningCosts, 0)
    verifyValue(spec.kind, "loading speed", (model.metadata["transportVehicle"] as ModelMetadata.TransportVehicle).loadSpeed,
        (written.metadata["transportVehicle"] as ModelMetadata.TransportVehicle).loadSpeed, 0)
    -- Repository speeds use native floats, so non-integer m/s values may round on write.
    verifyValue(spec.kind, "top speed", movement(model).topSpeed, movement(written).topSpeed, SPEED_WRITE_TOLERANCE_MPS)
    logger.debug(string.format("Applied ghost %s settings: economy=%s, speed=%s, fastLoading=%s",
        spec.kind, config.economy.mode, config.speed.mode, tostring(config.fastLoading)))
end

function data(): ModScript
    return {
        runFn = function(_captureParams: table, _configDict: {string: string}, allModParams: AllModParams)
            local config = configuration(allModParams)
            local ownModels: {string: GhostVehicles.VehicleSpec} = {}
            for _, spec in ipairs(vehicles.catalog) do
                ownModels[getCurrentModId() .. "::" .. spec.modelPath] = spec
            end
            addModifier("loadModel", function(name: string, model: Model): Model
                local spec = ownModels[name]
                if spec ~= nil then
                    -- Run after native score conversion to remove aircraft minimums and wear penalties.
                    model.metadata["emissions"] = vehicles.zeroEmissions()
                    configureModel(name, model, spec, config)
                end
                return model
            end)
        end,
        postRunFn = function(
            _captureParams: table,
            _configDict: {string: string},
            allModParams: AllModParams
        )
            local config = configuration(allModParams)
            for _, spec in ipairs(vehicles.catalog) do
                applyConfiguration(spec, config)
            end
        end,
    }
end
