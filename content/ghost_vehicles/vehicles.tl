local logger = ug_require "apasz_ghost_vehicles::/ghost_vehicles/logger.tl" as ModLogging.Logger

local MAX_SPEED_KMH = 999
local TOP_SPEED_MPS = MAX_SPEED_KMH / 3.6
local SHIP_DRAG_AREA_M2 = 0.0001
local TRAIN_BRAKE_DECELERATION_MPS2 = 2.5
local ROAD_TRAM_BRAKE_DECELERATION_MPS2 = 5
local LOCOMOTIVE_ICON_BASE = "/vehicle/train/ghost_locomotive/icons/locomotive"
local WAGON_ICON_BASE = "/vehicle/waggon/ghost_wagon/icons/wagon"
local RAIL_TRANSPORT_MODES: {GhostVehicles.TransportMode} = { "TRAIN", "ELECTRIC_TRAIN" }
local TRAM_TRANSPORT_MODES: {GhostVehicles.TransportMode} = {
    "TRAM", "ELECTRIC_TRAM", "TRAM_TRACK", "ELECTRIC_TRAM_TRACK",
}
local specifications: {GhostVehicles.VehicleSpec} = {
    {
        kind = "locomotive",
        name = "APASZ_GHOST_LOCOMOTIVE_NAME",
        description = "APASZ_GHOST_LOCOMOTIVE_DESCRIPTION",
        modelPath = "/vehicle/train/ghost_locomotive/locomotive.mdl",
        carrier = "RAIL", transportModes = RAIL_TRANSPORT_MODES,
        price = 250000, runningCosts = 12500, power = 500, tractiveEffort = 5,
        iconBase = LOCOMOTIVE_ICON_BASE,
    },
    {
        kind = "locomotive_power",
        name = "APASZ_GHOST_LOCOMOTIVE_POWER_NAME",
        description = "APASZ_GHOST_LOCOMOTIVE_POWER_DESCRIPTION",
        modelPath = "/vehicle/train/ghost_locomotive/power.mdl",
        carrier = "RAIL", transportModes = RAIL_TRANSPORT_MODES,
        price = 250000, runningCosts = 12500, power = 2500, tractiveEffort = 5,
        groupFileName = "locomotive.mdl",
    },
    {
        kind = "locomotive_tractive",
        name = "APASZ_GHOST_LOCOMOTIVE_TRACTIVE_NAME",
        description = "APASZ_GHOST_LOCOMOTIVE_TRACTIVE_DESCRIPTION",
        modelPath = "/vehicle/train/ghost_locomotive/tractive.mdl",
        carrier = "RAIL", transportModes = RAIL_TRANSPORT_MODES,
        price = 250000, runningCosts = 12500, power = 500, tractiveEffort = 250,
        groupFileName = "locomotive.mdl",
    },
    {
        kind = "wagon",
        name = "APASZ_GHOST_WAGON_NAME",
        description = "APASZ_GHOST_WAGON_DESCRIPTION",
        modelPath = "/vehicle/waggon/ghost_wagon/wagon.mdl",
        carrier = "RAIL", transportModes = RAIL_TRANSPORT_MODES,
        price = 200000, runningCosts = 7500, power = 0, tractiveEffort = 0,
        capacityKey = "wagonCapacity",
        iconBase = WAGON_ICON_BASE,
    },
    {
        kind = "bus",
        name = "APASZ_GHOST_BUS_NAME",
        description = "APASZ_GHOST_BUS_DESCRIPTION",
        modelPath = "/vehicle/bus/ghost_bus/bus.mdl",
        carrier = "ROAD", transportModes = { "BUS" },
        price = 25000, runningCosts = 3000, power = 500, tractiveEffort = 150,
        capacityKey = "busCapacity",
    },
    {
        kind = "truck",
        name = "APASZ_GHOST_TRUCK_NAME",
        description = "APASZ_GHOST_TRUCK_DESCRIPTION",
        modelPath = "/vehicle/truck/ghost_truck/truck.mdl",
        carrier = "ROAD", transportModes = { "TRUCK" },
        price = 25000, runningCosts = 3000, power = 500, tractiveEffort = 150,
        capacityKey = "truckCapacity",
    },
    {
        kind = "tram",
        name = "APASZ_GHOST_TRAM_NAME",
        description = "APASZ_GHOST_TRAM_DESCRIPTION",
        modelPath = "/vehicle/tram/ghost_tram/tram.mdl",
        carrier = "TRAM", transportModes = TRAM_TRANSPORT_MODES,
        price = 25000, runningCosts = 5000, power = 500, tractiveEffort = 50,
        capacityKey = "tramCapacity",
    },
    {
        kind = "tram_locomotive",
        name = "APASZ_GHOST_TRAM_LOCOMOTIVE_NAME",
        description = "APASZ_GHOST_TRAM_LOCOMOTIVE_DESCRIPTION",
        modelPath = "/vehicle/tram/ghost_tram/locomotive.mdl",
        carrier = "TRAM", transportModes = TRAM_TRANSPORT_MODES,
        price = 25000, runningCosts = 5000, power = 500, tractiveEffort = 50,
        iconBase = LOCOMOTIVE_ICON_BASE,
    },
    {
        kind = "tram_wagon",
        name = "APASZ_GHOST_TRAM_WAGON_NAME",
        description = "APASZ_GHOST_TRAM_WAGON_DESCRIPTION",
        modelPath = "/vehicle/tram/ghost_tram/wagon.mdl",
        carrier = "TRAM", transportModes = TRAM_TRANSPORT_MODES,
        price = 25000, runningCosts = 5000, power = 0, tractiveEffort = 0,
        capacityKey = "tramWagonCapacity", iconBase = WAGON_ICON_BASE,
    },
    {
        kind = "ship",
        name = "APASZ_GHOST_SHIP_NAME",
        description = "APASZ_GHOST_SHIP_DESCRIPTION",
        modelPath = "/vehicle/ship/ghost_ship/ship.mdl",
        carrier = "WATER", transportModes = { "SMALL_SHIP" },
        price = 250000, runningCosts = 10000, power = 0, tractiveEffort = 0,
        capacityKey = "shipCapacity",
    },
    {
        kind = "plane",
        name = "APASZ_GHOST_PLANE_NAME",
        description = "APASZ_GHOST_PLANE_DESCRIPTION",
        modelPath = "/vehicle/plane/ghost_plane/plane.mdl",
        carrier = "AIR", transportModes = { "SMALL_AIRCRAFT" },
        price = 250000, runningCosts = 10000, power = 0, tractiveEffort = 0,
        capacityKey = "planeCapacity",
    },
    {
        kind = "helicopter",
        name = "APASZ_GHOST_HELICOPTER_NAME",
        description = "APASZ_GHOST_HELICOPTER_DESCRIPTION",
        modelPath = "/vehicle/helicopter/ghost_helicopter/helicopter.mdl",
        carrier = "AIR", transportModes = { "HELICOPTER" },
        price = 250000, runningCosts = 10000, power = 0, tractiveEffort = 0,
        capacityKey = "helicopterCapacity",
    },
}

local byKind: {GhostVehicles.VehicleKind: GhostVehicles.VehicleSpec} = {}
for _, specification in ipairs(specifications) do
    byKind[specification.kind] = specification
end

local vehicles: GhostVehicles = {
    -- TpF3 retains four internal capacity units per displayed item.
    CAPACITY_SCALE = 4,
    MIN_CAPACITY = 1,
    MAX_CAPACITY = 300,
    DEFAULT_CAPACITY = 50,
    MAX_SPEED_KMH = MAX_SPEED_KMH,
    ORIGINAL_UPKEEP_SCALE = 0.1,
    -- Normal matches modern freight wagons; fast makes even full loads negligible.
    NORMAL_LOAD_SPEED = 4,
    FAST_LOAD_SPEED = 1000000,
    catalog = specifications,
}

local function zeroBounds(): GhostVehicles.Bounds
    return { bbMin = { 0, 0, 0 }, bbMax = { 0, 0, 0 } }
end

local function identity(): {number}
    return { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1 }
end

local function vehicleConfig(): GhostVehicles.VehicleConfig
    return {
        axles = {}, fakeBogies = { {} }, wheels = {}, steeringParts = {},
        axleRadii = {}, wheelRadii = {},
    }
end

local function compartments(spec: GhostVehicles.VehicleSpec): {ModelMetadata.TransportVehicle.Compartment}
    if spec.capacityKey == nil then return {} end
    local cargoClasses: {string}
    if spec.kind == "bus" then
        cargoClasses = { "PASSENGERS" }
    elseif spec.kind == "truck" then
        cargoClasses = { "UNIVERSAL" }
    else
        cargoClasses = { "UNIVERSAL", "PASSENGERS" }
    end
    return {
        {
            loadConfigs = {
                {
                    cargoEntry = {
                        -- The load modifier replaces this placeholder before it calculates costs.
                        capacity = vehicles.CAPACITY_SCALE,
                        cargoTypeSet = {
                            cargoClassesIncluded = cargoClasses,
                            cargoClassesExcluded = {}, cargoTypesIncluded = {}, cargoTypesExcluded = {},
                        },
                        loadIndicator = "", seats = {},
                    },
                    toHide = {},
                },
            },
        },
    }
end

local function zeroEmission(): GhostVehicles.Emission
    return { score = 0, idle = 0, power = 0, speed = 0, unmaintained = 0 }
end

local function zeroEmissions(): GhostVehicles.Emissions
    return { noise = zeroEmission(), pollution = zeroEmission() }
end

local function isRailVehicle(spec: GhostVehicles.VehicleSpec): boolean
    return spec.carrier == "RAIL" or spec.carrier == "TRAM"
end

local function isWagon(spec: GhostVehicles.VehicleSpec): boolean
    return isRailVehicle(spec) and spec.power == 0
end

local function make(kind: GhostVehicles.VehicleKind): GhostVehicles.ModelFile
    local spec = byKind[kind]
    if spec == nil then
        return logger.fail("Unknown ghost vehicle kind: " .. tostring(kind))
    end
    local isRail = isRailVehicle(spec)
    local powered = not isWagon(spec)
    -- Native converters can mutate either list. Keep both independent of the catalogue.
    local modes: {GhostVehicles.TransportMode} = {}
    local engineModes: {GhostVehicles.TransportMode} = {}
    for index, mode in ipairs(spec.transportModes) do
        modes[index] = mode
        if powered then engineModes[index] = mode end
    end

    local iconBase = spec.iconBase or "icons/" .. kind
    local metadata: GhostVehicles.Metadata = {
        availability = { yearFrom = 0, yearTo = 0 },
        description = {
            name = _(spec.name), description = _(spec.description),
            iconSmall = iconBase .. "_icon_small.tga",
            iconSmallCblend = iconBase .. "_icon_small_cblend.tga",
            icon20 = iconBase .. "_icon20.tga",
            icon20cblend = iconBase .. "_icon20_cblend.tga",
            icon3d = iconBase .. "_store.tga",
        },
        cost = { price = spec.price },
        emissions = zeroEmissions(),
        extent = zeroBounds(),
        maintenance = {
            -- TpF3 measures lifespan in quarter days rather than days.
            lifespan = 999999 * 4, runningCosts = spec.runningCosts, runningCostScale = vehicles.ORIGINAL_UPKEEP_SCALE,
        },
        soundConfig = { effects = {} },
        transportVehicle = {
            carrier = spec.carrier, compartments = compartments(spec), groupFileName = spec.groupFileName,
            transportModes = modes, engineTransportModes = engineModes,
            filterTags = { "default" }, loadSpeed = vehicles.NORMAL_LOAD_SPEED, reversible = isRail,
            comfortFactor = 1.0, arrivalDelay = 0, departureDelay = 0,
        },
    }
    if isRail then
        table.insert(metadata.transportVehicle.filterTags, "swaying_waying_none")
        metadata.railVehicle = { config = vehicleConfig() }
    elseif spec.carrier == "ROAD" then
        metadata.roadVehicle = { config = vehicleConfig() }
    end
    if isRail or spec.carrier == "ROAD" then
        local engines: {GhostVehicles.Engine} = {}
        if spec.power > 0 then
            engines[1] = { power = spec.power, tractiveEffort = spec.tractiveEffort, type = "DIESEL" }
        end
        metadata.landVehicle = {
            engines = engines, topSpeed = TOP_SPEED_MPS,
            weightEmpty = 1000, weightMaxPayload = 0, friction = 0.02,
            -- Keep stock train braking when ghost vehicles are added to real consists.
            brakeDeceleration = spec.carrier == "RAIL"
                and TRAIN_BRAKE_DECELERATION_MPS2 or ROAD_TRAM_BRAKE_DECELERATION_MPS2,
        }
    elseif spec.carrier == "WATER" then
        metadata.waterVehicle = {
            -- A positive, near-zero hull area gives the 500 kW engine headroom at 999 km/h.
            area = SHIP_DRAG_AREA_M2, availPower = 500000, maxRpm = 20, topSpeed = TOP_SPEED_MPS,
            weightEmpty = 100, weightMaxPayload = 0,
            -- No hull geometry or spume is rendered for a ghost ship.
            waterLine = {},
        }
    elseif spec.carrier == "AIR" then
        local helicopter = kind == "helicopter"
        metadata.airVehicle = {
            config = vehicleConfig(),
            -- Physical contact points remain necessary without visible landing gear.
            axles = { { position = { -2, 0.1 }, radius = 0.1 } },
            wheels = { { position = { 2, 0.1 }, radius = 0.1 } },
            hasFlaps = not helicopter, isHelicopter = helicopter,
            -- Keep stock mass and lift; improve aircraft acceleration through thrust and engine response.
            maxThrust = 30000, timeToFullThrust = 1,
            topSpeed = TOP_SPEED_MPS, weightEmpty = helicopter and 1340 or 5720,
            weightMaxPayload = 0, wingArea = helicopter and 1.01 or 110,
        }
    end

    return {
        boundingInfo = zeroBounds(),
        collider = { type = "BOX", params = { halfExtents = { 0, 0, 0 } }, transf = identity() },
        lods = {
            {
                node = { name = "RootNode", children = {}, transf = identity() },
                static = false, visibleFrom = 0, visibleTo = 0,
            },
        },
        metadata = metadata, version = 2,
    }
end

vehicles.make = make
vehicles.isWagon = isWagon
vehicles.zeroEmissions = zeroEmissions
return vehicles
