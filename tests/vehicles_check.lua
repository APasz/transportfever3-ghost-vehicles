local modRoot, temporaryRoot, generated, modId, compile = ...
local game = setmetatable({}, { __index = _G })
local gameModules = {}
game.require = function(path)
    path = path:gsub("^::/", "/")
    local relative = path:sub(1, 1) == "/" and path:sub(2) or "base/" .. path
    if gameModules[relative] == nil then
        local chunk
        if relative:match("%.tl$") then
            chunk = assert(load(compile(temporaryRoot, relative), "@" .. relative, "t", game))
        else
            chunk = assert(loadfile(temporaryRoot .. "/" .. relative, "t", game))
        end
        gameModules[relative] = chunk()
    end
    return gameModules[relative]
end
game.ug_require = game.require
game.require("/scripts/mathutil.lua")
game.require("/scripts/stringutil.lua")
game.require("mod.lua")
game.require("base_mod.lua")
game.data().runFn({}, {}, { [""] = {} })
local native = game.require("model_metadata_util.lua")
local postRunUtil = game.require("post_run_util.tl")
local nativeCostRequests = {}
local gameMetadata = { addCostMetadata = function(name, model)
    nativeCostRequests[name] = {
        price = model.metadata.cost.price, upkeep = model.metadata.maintenance.runningCosts,
    }
    return native.addCostMetadata(name, model)
end }
local logEntries, nativeLog = {}, {}
for _, level in ipairs({ "verbose", "message", "warning", "error" }) do
    nativeLog[level] = function(message)
        logEntries[#logEntries + 1] = { level = level, message = message }
    end
end
local environment = setmetatable({
    _ = game._,
    getCurrentModId = function() return modId end,
    log = nativeLog,
}, { __index = _G })
local modules = {}
environment.require = function(path)
    assert(path:match("^[^:]*::/"), "Dependencies must specify a resource namespace: " .. path)
    if path == "::/base/model_metadata_util.lua" then return gameMetadata end
    if path:sub(1, 3) == "::/" then return game.require(path) end
    if modules[path] ~= nil then return modules[path] end
    local namespace, relative = path:match("^([^:]+)::/(.+)$")
    assert(namespace == modId, "Unexpected dependency: " .. path)
    local source = generated["content/" .. relative]
    local chunk
    if source ~= nil then
        chunk = assert(load(source, "@" .. path, "t", environment))
    else
        assert(relative == "ghost_vehicles/logging.lua", "Unexpected dependency: " .. path)
        chunk = assert(loadfile(modRoot .. "/content/" .. relative, "t", environment))
    end
    modules[path] = chunk()
    return modules[path]
end
environment.ug_require = environment.require
local vehicles = environment.require(modId .. "::/ghost_vehicles/vehicles.tl")
local settings = environment.require(modId .. "::/ghost_vehicles/settings.tl")
assert(modules[modId .. "::/ghost_vehicles/logging_config.tl"] == false)
-- Replace the mod callback between scenarios without accumulating registrations.
local modifier
environment.addModifier = function(category, callback)
    assert(category == "loadModel" and modifier == nil)
    modifier = callback
end
game.addModifier("loadModel", function(name, model) return modifier(name, model) end)
local function loadScript()
    assert(loadfile(temporaryRoot .. "/mod.script.lua", "t", environment))()
    local script = environment.data()
    assert(type(script.runFn) == "function" and type(script.postRunFn) == "function")
    return script
end
local initialScript = loadScript()
local function registerModifier(params)
    modifier = nil
    initialScript.runFn({}, {}, { [modId] = params })
end
registerModifier({})

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end

local function cargoEntry(model)
    return model.metadata.transportVehicle.compartments[1].loadConfigs[1].cargoEntry
end

local function movement(model)
    return assert(model.metadata.landVehicle or model.metadata.waterVehicle or model.metadata.airVehicle)
end

local function shipThrustMargin(water)
    for _, field in ipairs({ "area", "availPower", "topSpeed" }) do
        assert(type(water[field]) == "number" and water[field] > 0 and water[field] < math.huge,
            "Ship " .. field .. " must be finite and positive")
    end
    -- Installed ModelDataVerify compares min(0.2*P, P/v) against 100*A*v².
    -- TransportFever3 build ID 8c1b3dacfdb1f4c8fa0d0038a47ff83e1ad87eca, 0x19969f9–0x1996a42.
    local thrust = math.min(water.availPower * 0.2, water.availPower / water.topSpeed)
    local drag = 100 * water.area * water.topSpeed ^ 2
    return thrust / drag
end

local expectedCarriers = {
    locomotive = "RAIL", locomotive_power = "RAIL", locomotive_tractive = "RAIL",
    wagon = "RAIL", bus = "ROAD", truck = "ROAD",
    tram = "TRAM", tram_locomotive = "TRAM", tram_wagon = "TRAM",
    ship = "WATER", plane = "AIR", helicopter = "AIR",
}
local expectedModes = {
    bus = "BUS", truck = "TRUCK", tram = "TRAM", ship = "SMALL_SHIP",
    plane = "SMALL_AIRCRAFT", helicopter = "HELICOPTER",
}
local aircraftReferences = {}
local function referenceModel(kind)
    local referenceEnvironment = { _ = environment._ }
    assert(loadfile(temporaryRoot .. "/" .. kind .. "_reference.mdl", "t", referenceEnvironment))()
    local model = game.applyModifiers("loadModel", "::/vehicle/" .. kind .. "_reference.mdl", referenceEnvironment.data())
    assert(model.metadata.cost.price > 0 and model.metadata.emissions.noise.score > 0,
        "The mod must preserve the game's costs and emissions for " .. kind)
    return model
end
for _, kind in ipairs({ "plane", "helicopter" }) do
    aircraftReferences[kind] = referenceModel(kind).metadata.airVehicle
end
local aircraftPerformanceReferences = {
    plane = referenceModel("plane_performance").metadata.airVehicle,
    helicopter = referenceModel("helicopter_performance").metadata.airVehicle,
}
local railReferences = {
    tram = referenceModel("tram"),
    locomotive = referenceModel("locomotive"),
    flatbed = referenceModel("flatbed"),
}
local landReference = railReferences.tram.metadata.landVehicle
assert(shipThrustMargin(referenceModel("ship").metadata.waterVehicle) >= 1,
    "The shipped hovercraft must pass the native ship power comparison")
assert(vehicles.NORMAL_LOAD_SPEED == referenceModel("waggon").metadata.transportVehicle.loadSpeed)
local function assertZeroEmissions(metadata)
    for _, category in ipairs({ "noise", "pollution" }) do
        local emission = assert(metadata.emissions[category])
        assert(emission.score == 0 and emission.idle == 0 and emission.power == 0
            and emission.speed == 0 and emission.unmaintained == 0,
            "Native emission minimums must be cleared after loading")
    end
end

local iconFields = { "iconSmall", "iconSmallCblend", "icon20", "icon20cblend", "icon3d" }
local models, specs, ids, stored = {}, {}, {}, {}
local modelFactories = {}
for id, spec in ipairs(vehicles.catalog) do
    local path = modRoot .. "/content" .. spec.modelPath
    environment.data = nil
    assert(loadfile(path, "t", environment))()
    modelFactories[id] = assert(environment.data)
    local model = modelFactories[id]()
    assert(not specs[spec.kind], "Vehicle kinds must be unique")
    assert(model.metadata.description.name == spec.name and model.metadata.description.description == spec.description)
    assert(model.metadata.transportVehicle.carrier == expectedCarriers[spec.kind])
    if expectedModes[spec.kind] then
        assert(model.metadata.transportVehicle.transportModes[1] == expectedModes[spec.kind])
    end
    local directory = path:match("^(.*)/[^/]+$")
    for _, field in ipairs(iconFields) do
        local reference = assert(model.metadata.description[field], spec.kind .. " is missing " .. field)
        assert(not reference:find("..", 1, true), "Parent-directory resource references are unsupported")
        local iconPath = reference:sub(1, 1) == "/" and modRoot .. "/content" .. reference
            or directory .. "/" .. reference
        if field ~= "icon3d" then iconPath = iconPath:gsub("%.tga$", "@2x.tga") end
        local file = assert(io.open(iconPath, "rb"))
        file:close()
    end
    model = game.applyModifiers("loadModel", modId .. "::" .. spec.modelPath, model)
    assert(model.version == 2 and #model.lods == 1)
    assert(model.lods[1].node.name == "RootNode" and #model.lods[1].node.children == 0)
    for _, bounds in ipairs({ model.boundingInfo, model.metadata.extent }) do
        for axis = 1, 3 do assert(bounds.bbMin[axis] == 0 and bounds.bbMax[axis] == 0) end
    end
    local metadata = model.metadata
    assert(metadata.availability.yearFrom == 0 and metadata.availability.yearTo == 0)
    assert(metadata.maintenance.lifespan == 999999 * 4 and metadata.seatProvider == nil)
    local physical = movement(model)
    assert(physical.weightEmpty > 0 and physical.topSpeed == 277.5)
    assert(physical.weightMaxPayload == 0)
    assertZeroEmissions(metadata)
    local tags = metadata.transportVehicle.filterTags
    assert(#tags == 1 and tags[1] == "default", spec.kind .. " must not restrict replacement options")
    local isRail = spec.carrier == "RAIL" or spec.carrier == "TRAM"
    local sway = metadata.swayingWaying
    if isRail then
        assert(sway.swayEnabled == false and sway.cameraEnabled == false, spec.kind .. " must opt out of sway and cameras")
    else
        assert(sway == nil, spec.kind .. " has no rail settings")
    end
    assert(metadata.transportVehicle.reversible == isRail)
    assert(metadata.transportVehicle.comfortFactor == 1.0, "Ghost vehicles must retain maximum comfort")
    assert((metadata.railVehicle ~= nil) == isRail)
    assert((metadata.roadVehicle ~= nil) == (spec.carrier == "ROAD"))
    assert((metadata.landVehicle ~= nil) == (isRail or spec.carrier == "ROAD"))
    assert((metadata.waterVehicle ~= nil) == (spec.carrier == "WATER"))
    assert((metadata.airVehicle ~= nil) == (spec.carrier == "AIR"))
    assert(metadata.transportVehicle.loadSpeed == vehicles.NORMAL_LOAD_SPEED)
    if metadata.waterVehicle then
        assert(shipThrustMargin(metadata.waterVehicle) >= 2,
            "Ghost ship needs at least twice the thrust required to overcome drag at top speed")
    end
    if metadata.landVehicle then
        local land = metadata.landVehicle
        if spec.carrier == "RAIL" then
            assert(land.brakeDeceleration == landReference.brakeDeceleration,
                "Train braking must retain its stock baseline")
        else
            assert(land.brakeDeceleration > landReference.brakeDeceleration
                and land.brakeDeceleration <= landReference.brakeDeceleration * 2,
                "Road and tram brakes must improve on stock without exceeding twice its deceleration")
        end
    end
    if spec.capacityKey == nil then
        assert(#metadata.transportVehicle.compartments == 0)
        assert(metadata.landVehicle.engines[1].power == spec.power
            and metadata.landVehicle.engines[1].tractiveEffort == spec.tractiveEffort)
        if spec.groupFileName then
            assert(metadata.transportVehicle.groupFileName == "locomotive.mdl")
            local parent = assert(io.open(directory .. "/" .. spec.groupFileName))
            parent:close()
        end
    else
        assert(#metadata.transportVehicle.compartments == 1)
        local entry = cargoEntry(model)
        assert(entry.capacity == vehicles.DEFAULT_CAPACITY * vehicles.CAPACITY_SCALE)
        assert(#entry.seats == 0 and entry.loadIndicator == "")
        local cargoSet = entry.cargoTypeSet
        assert(#cargoSet.cargoTypesIncluded == 0, "Cargo must not depend on a hardcoded roster")
        local classes = {}
        for _, class in ipairs(cargoSet.cargoClassesIncluded) do classes[class] = true end
        assert((classes.PASSENGERS == true) == (spec.kind ~= "truck"), "Trucks must not carry passengers")
        assert((classes.UNIVERSAL == true) == (spec.kind ~= "bus"), "Buses must not carry freight")
    end
    if metadata.airVehicle then
        local air = metadata.airVehicle
        assert(air.isHelicopter == (spec.kind == "helicopter"))
        assert(air.hasFlaps == (spec.kind == "plane"))
        local reference = aircraftReferences[spec.kind]
        for _, field in ipairs({ "weightEmpty", "wingArea" }) do
            assert(air[field] == reference[field], spec.kind .. " must retain stock mass and lift: " .. field)
        end
        local benchmark = aircraftPerformanceReferences[spec.kind]
        assert(air.maxThrust > reference.maxThrust, spec.kind .. " thrust must improve on its stock baseline")
        assert(air.maxThrust / air.weightEmpty <= benchmark.maxThrust / benchmark.weightEmpty,
            spec.kind .. " thrust-to-weight ratio must stay within its shipped performance benchmark")
        assert(air.timeToFullThrust < reference.timeToFullThrust,
            spec.kind .. " engines must respond faster than their stock baseline")
        if air.isHelicopter then
            assert(air.maxThrust > air.weightEmpty * 9.81, "Helicopters need sufficient thrust to hover")
        end
        assert(air.wingArea > 0 and air.timeToFullThrust > 0)
        assert(#air.axles > 0 and #air.wheels > 0)
        assert(air.axles[1].position[1] < air.wheels[1].position[1], "Landing gear needs a nonzero wheelbase")
        assert(air.axles[1].position[2] == air.axles[1].radius)
        assert(air.wheels[1].position[2] == air.wheels[1].radius)
        assert(#air.config.axles == 0 and #air.config.wheels == 0, "Invisible gear must not reference missing nodes")
    end
    models[spec.kind], specs[spec.kind] = model, spec
    ids[modId .. "::" .. spec.modelPath], stored[id] = id, copy(model)
end
assert(#vehicles.catalog == 12)
assert(loadfile(modRoot .. "/tests/vehicle_filters_check.lua"))(temporaryRoot, compile, models, railReferences)
assert(vehicles.MIN_CAPACITY == 1 and vehicles.DEFAULT_CAPACITY == 50 and vehicles.MAX_CAPACITY == 300)
assert(vehicles.CAPACITY_SCALE == 4)
local independentTrain = vehicles.make("locomotive").metadata.transportVehicle
independentTrain.transportModes[1] = "BUS"
assert(independentTrain.engineTransportModes[1] == "TRAIN")
assert(vehicles.make("wagon").metadata.transportVehicle.transportModes[1] == "TRAIN")
for kind in pairs(expectedCarriers) do assert(models[kind], "Missing requested mode: " .. kind) end
for tramKind, trainKind in pairs({ tram_locomotive = "locomotive", tram_wagon = "wagon" }) do
    for _, field in ipairs(iconFields) do
        assert(models[tramKind].metadata.description[field] == models[trainKind].metadata.description[field],
            tramKind .. " must share " .. trainKind .. " icons")
    end
end
for _, kind in ipairs({ "wagon", "tram_wagon" }) do
    assert(#models[kind].metadata.landVehicle.engines == 0, kind .. " must be unpowered")
    assert(#models[kind].metadata.transportVehicle.engineTransportModes == 0,
        kind .. " must not provide powered transport modes")
end
local basicEngine = models.locomotive.metadata.landVehicle.engines[1]
local powerEngine = models.locomotive_power.metadata.landVehicle.engines[1]
local tractionEngine = models.locomotive_tractive.metadata.landVehicle.engines[1]
assert(powerEngine.power == basicEngine.power * 5 and powerEngine.tractiveEffort == basicEngine.tractiveEffort)
assert(tractionEngine.power == basicEngine.power and tractionEngine.tractiveEffort == basicEngine.tractiveEffort * 50)
for _, kind in ipairs({ "tram", "tram_locomotive", "tram_wagon" }) do
    local transport = models[kind].metadata.transportVehicle
    assert(#transport.transportModes == 4)
    for index, mode in ipairs({ "TRAM", "ELECTRIC_TRAM", "TRAM_TRACK", "ELECTRIC_TRAM_TRACK" }) do
        assert(transport.transportModes[index] == mode, kind .. " must roll on all tram infrastructure")
        if kind ~= "tram_wagon" then
            assert(#transport.engineTransportModes == 4 and transport.engineTransportModes[index] == mode)
        end
    end
    if kind ~= "tram_wagon" then
        local engine = models[kind].metadata.landVehicle.engines[1]
        assert(engine.type == "DIESEL" and engine.power == 500 and engine.tractiveEffort == 50)
    end
end
assert(#models.tram_locomotive.metadata.transportVehicle.compartments == 0,
    "Tram locomotive must add power without capacity")
assert(specs.tram_wagon.capacityKey ~= specs.tram.capacityKey,
    "Tram wagon capacity must be independent of the powered tram")
assert(#models.ship.metadata.waterVehicle.waterLine == 0)
local independentPlane = vehicles.make("plane")
independentPlane.metadata.airVehicle.axles[1].position[1] = -99
assert(models.plane.metadata.airVehicle.axles[1].position[1] ~= -99)
local validKind, kindFailure = pcall(vehicles.make, "hovercraft")
assert(not validKind and kindFailure:find("[Ghost Vehicles] ERROR: Unknown ghost vehicle kind", 1, true))

local missingKind, rejectedKind, rejectedSpeedKind, setterResult, invalidSpeedWrite
local mutateBusCapacity = false
local writeCount, readCount = 0, 0
local lastWrite
local function float32(value)
    return (string.unpack("f", string.pack("f", value)))
end

local baseConfig = { costs = {} }
local emptyRep = { getAll = function() return {} end }
game.api = { res = {
    getBaseConfig = function() return baseConfig end,
    streetTemplateRep = emptyRep, bridgeTypeRep = emptyRep, tunnelTypeRep = emptyRep,
    railroadCrossingTypeRep = emptyRep, moduleRep = emptyRep,
    modelRep = {
        getAll = function() return stored end,
        get = function(id) return stored[id] end,
    },
} }
environment.api = { res = { getBaseConfig = game.api.res.getBaseConfig, modelRep = {
    find = function(name)
        local id = assert(ids[name], "Only this mod's vehicles may be changed: " .. name)
        local kind = vehicles.catalog[id].kind
        return missingKind == kind and -1 or id
    end,
    getAsTable = function(id)
        readCount = readCount + 1
        return copy(assert(stored[id]))
    end,
    setAsTable = function(id, model)
        assert(model ~= stored[id], "Repository getters must return detached model data")
        writeCount, lastWrite = writeCount + 1, id
        local kind = vehicles.catalog[id].kind
        if kind ~= rejectedKind then
            if mutateBusCapacity and kind == "bus" then
                local entry = cargoEntry(model)
                entry.capacity = entry.capacity - vehicles.CAPACITY_SCALE
            end
            local updated = copy(model)
            if kind == rejectedSpeedKind then movement(updated).topSpeed = movement(stored[id]).topSpeed end
            movement(updated).topSpeed = float32(movement(updated).topSpeed)
            local maintenance = updated.metadata.maintenance
            maintenance.runningCostScale = float32(maintenance.runningCostScale)
            maintenance.runningCosts = float32(maintenance.runningCosts)
            if invalidSpeedWrite ~= nil and kind == "locomotive" then
                movement(updated).topSpeed = invalidSpeedWrite.value
            end
            stored[id] = updated
        end
        return setterResult
    end,
} } }
local function modelId(kind)
    return ids[modId .. "::" .. specs[kind].modelPath]
end
local function storedCapacity(kind)
    return cargoEntry(stored[modelId(kind)]).capacity
end
local postRun = loadScript().postRunFn
local capacityParameters = {}
local parameterKeys = {}
for _, definition in ipairs(settings.parameters) do
    assert(not parameterKeys[definition.key], "Duplicate setting " .. definition.key)
    parameterKeys[definition.key] = true
    if definition.uiType == "Slider" then
        local key = assert(definition.key:match("^(.+)Step5$"))
        capacityParameters[key] = definition
        assert(#definition.values == 61 and definition.defaultIndex == 10)
        assert(definition.values[1] == "1" and definition.values[2] == "5")
        for index = 2, 61 do
            assert(tonumber(definition.values[index]) == (index - 1) * 5)
        end
    end
end
-- Keep capacity fixtures in displayed units; translate them to native slider positions.
local function nativeParams(params)
    local result = copy(params)
    for key, definition in pairs(capacityParameters) do
        local capacity = result[key]
        if capacity ~= nil then
            assert(capacity == 1 or (capacity >= 5 and capacity <= 300 and capacity % 5 == 0))
            result[definition.key] = capacity == 1 and 1 or capacity // 5 + 1
            result[key] = nil
        end
    end
    return result
end
local function configure(params)
    postRun({}, {}, { [modId] = nativeParams(params) })
end
local function assertCapacities(params)
    for _, spec in ipairs(vehicles.catalog) do
        if spec.capacityKey then
            assert(storedCapacity(spec.kind) == (params[spec.capacityKey] or vehicles.DEFAULT_CAPACITY) * vehicles.CAPACITY_SCALE,
                "Wrong stored capacity for " .. spec.kind)
        end
    end
    for _, model in pairs(stored) do assertZeroEmissions(model.metadata) end
end

local function assertNoChanges(params)
    local reads, writes = readCount, writeCount
    configure(params)
    assert(writeCount == writes, "Do not rewrite unchanged models")
    assert(readCount == reads + #vehicles.catalog, "Inspect each model once")
end
assertNoChanges({})
assertCapacities({})
local busId = modelId("bus")
configure({ busCapacity = 75 })
assert(writeCount == 1 and lastWrite == busId and readCount == 2 * #vehicles.catalog + 1)
assertNoChanges({ busCapacity = 75 })
configure({ speedProfile = 2, economyProfile = 5 })
assertNoChanges({ speedProfile = 2, economyProfile = 5 })
configure({})
local defaults = settings.parse({})
assert(defaults.economy.mode == "auto" and defaults.speed.mode == "original" and defaults.fastLoading == false)

local speedKinds = {
    "locomotive", "bus", "truck", "tram", "ship", "plane", "helicopter", "wagon",
    "tram_locomotive", "tram_wagon",
}
local expectedSpeeds = {
    original = { 999, 999, 999, 999, 999, 999, 999, 999, 999, 999 },
    standard = { 160, 80, 80, 60, 40, 800, 250, 999, 60, 999 },
    slow = { 80, 40, 40, 30, 20, 400, 125, 999, 30, 999 },
    fast = { 320, 160, 160, 120, 80, 999, 500, 999, 120, 999 },
    standard_wagon = { 160, 80, 80, 60, 40, 800, 250, 160, 60, 60 },
}

local function assertEconomyAndLoading(params)
    local profile = settings.economyProfiles[params.economyProfile or 1]
    local speedProfile = settings.speedProfiles[params.speedProfile or 1]
    for index, kind in ipairs(speedKinds) do
        local speed = movement(stored[modelId(kind)]).topSpeed
        assert(math.abs(speed * 3.6 - expectedSpeeds[speedProfile.mode][index]) < 0.00004,
            "Wrong " .. speedProfile.mode .. " speed for " .. kind)
    end
    registerModifier(nativeParams(params))
    local otherBus = vehicles.make("bus")
    otherBus.metadata.emissions.noise.idle = 99
    assert(modifier("other_mod::" .. specs.bus.modelPath, otherBus) == otherBus)
    assert(otherBus.metadata.emissions.noise.idle == 99 and otherBus.metadata.cost.price == specs.bus.price
        and cargoEntry(otherBus).capacity == vehicles.CAPACITY_SCALE, "Model paths must be scoped to this mod")
    for id, spec in ipairs(vehicles.catalog) do
        local model = stored[id]
        local expected = copy(model)
        movement(expected).topSpeed = settings.topSpeed(spec, speedProfile)
        expected.metadata.cost.price = -1
        expected.metadata.maintenance.runningCosts = -1
        expected.metadata.maintenance.runningCostScale = 1
        native.addCostMetadata(modId .. "::" .. spec.modelPath, expected)
        local expectedPrice = profile.purchase == "free" and 0
            or profile.purchase == "original" and spec.price or expected.metadata.cost.price
        local expectedUpkeep = profile.upkeep == "free" and 0
            or profile.upkeep == "original" and spec.runningCosts or expected.metadata.maintenance.runningCosts
        assert(model.metadata.cost.price == expectedPrice, "Wrong purchase cost for " .. spec.kind)
        assert(model.metadata.maintenance.runningCosts == float32(expectedUpkeep), "Wrong upkeep for " .. spec.kind)
        if model.metadata.waterVehicle then
            assert(shipThrustMargin(model.metadata.waterVehicle) >= 2,
                "Ghost ship must retain drag headroom with speed profile " .. speedProfile.mode)
        end
        local name = modId .. "::" .. spec.modelPath
        local requested = nativeCostRequests[name]
        if profile.purchase == "auto" or profile.upkeep == "auto" then
            assert(requested.price == (profile.purchase == "auto" and -1 or 0))
            assert(requested.upkeep == (profile.upkeep == "auto" and -1 or 0))
        else
            assert(requested == nil, "Fixed and free costs need no native calculation")
        end
        local loadSpeed = params.fastLoading == 2 and vehicles.FAST_LOAD_SPEED or vehicles.NORMAL_LOAD_SPEED
        assert(model.metadata.transportVehicle.loadSpeed == loadSpeed)

        -- The load modifier and repository hook must produce the same settings, without leaking between loads.
        local loaded = game.applyModifiers("loadModel", name, modelFactories[id]())
        assertZeroEmissions(loaded.metadata)
        assert(loaded.metadata.cost.price == expectedPrice)
        assert(loaded.metadata.maintenance.runningCosts == expectedUpkeep)
        assert(loaded.metadata.transportVehicle.loadSpeed == loadSpeed)
        assert(movement(loaded).topSpeed == settings.topSpeed(spec, speedProfile))
        assert(movement(model).topSpeed == float32(movement(loaded).topSpeed))
        if spec.kind:match("^locomotive") then
            assert(movement(loaded).topSpeed * 3.6 == expectedSpeeds[speedProfile.mode][1])
        end
        if spec.capacityKey then assert(cargoEntry(loaded).capacity == cargoEntry(model).capacity) end
    end
end

for profileIndex in ipairs(settings.economyProfiles) do
    for speedIndex in ipairs(settings.speedProfiles) do
        for _, fastLoading in ipairs({ 1, 2 }) do
            for _, capacity in ipairs({ vehicles.MIN_CAPACITY, vehicles.DEFAULT_CAPACITY, vehicles.MAX_CAPACITY }) do
                local params = { economyProfile = profileIndex, speedProfile = speedIndex, fastLoading = fastLoading }
                for _, spec in ipairs(vehicles.catalog) do
                    if spec.capacityKey then params[spec.capacityKey] = capacity end
                end
                nativeCostRequests = {}
                configure(params)
                assertCapacities(params)
                assertEconomyAndLoading(params)
            end
        end
    end
end
-- Run the game's post-load scaling before the mod reconciles the repository.
local multipliers = { 0.5, 0.75, 1, 1.25, 1.5 }
for index, profile in ipairs(settings.economyProfiles) do
    local params = { economyProfile = index, speedProfile = 2, busCapacity = 75 }
    registerModifier(nativeParams(params))
    for _, purchase in ipairs(multipliers) do
        for _, upkeep in ipairs(multipliers) do
            baseConfig.costs = { vehiclePurchaseCostScale = purchase, vehicleMaintenanceScale = upkeep }
            for id, spec in ipairs(vehicles.catalog) do
                stored[id] = game.applyModifiers("loadModel", modId .. "::" .. spec.modelPath, modelFactories[id]())
            end
            postRunUtil.applyCostScale()
            if profile.mode == "original" then
                configure(params)
                for id, spec in ipairs(vehicles.catalog) do
                    assert(stored[id].metadata.cost.price == spec.price)
                    assert(stored[id].metadata.maintenance.runningCosts == spec.runningCosts)
                end
            end
            assertNoChanges(params)
            -- Recalculate a stale model and compare it with a fresh game load.
            local expected = stored[busId].metadata
            stored[busId] = copy(models.bus)
            configure(params)
            local actual = stored[busId].metadata
            assert(actual.cost.price == expected.cost.price)
            assert(actual.maintenance.runningCosts == float32(expected.maintenance.runningCosts))
        end
    end
end
baseConfig.costs = {}

-- Exercise both directions of a halfway rounding decision for large native upkeep values.
for _, capacity in ipairs({ 140, 300 }) do
    local params = { shipCapacity = capacity }
    configure(params)
    assertNoChanges(params)
end
local shipMaintenance = stored[modelId("ship")].metadata.maintenance
shipMaintenance.runningCosts = shipMaintenance.runningCosts + 4
rejectedKind = "ship"
local acceptedUpkeep, upkeepError = pcall(configure, { shipCapacity = 300 })
assert(not acceptedUpkeep and upkeepError:find("Failed to apply ship upkeep", 1, true))
rejectedKind = nil
configure({ busCapacity = 10 })
local smallBusPrice = stored[busId].metadata.cost.price
configure({ busCapacity = 100 })
local largeBusPrice = stored[busId].metadata.cost.price
assert(largeBusPrice > smallBusPrice, "Auto pricing must increase with selected capacity")
for _, kind in ipairs({ "wagon", "tram_wagon" }) do
    local wagonId = modelId(kind)
    configure({ speedProfile = 1 })
    local originalWagonPrice = stored[wagonId].metadata.cost.price
    configure({ speedProfile = 2 })
    assert(stored[wagonId].metadata.cost.price == originalWagonPrice,
        "Standard must leave " .. kind .. " speed and pricing unchanged")
    configure({ speedProfile = 5 })
    assert(stored[wagonId].metadata.cost.price < originalWagonPrice,
        "Limiting " .. kind .. " must reduce its automatic price")
end
assert(vehicles.FAST_LOAD_SPEED >= vehicles.NORMAL_LOAD_SPEED * 1000, "Fast loading must make full loads negligible")
local function assertRejected(message, action, ...)
    local writes = writeCount
    local ok, failure = pcall(action, ...)
    assert(not ok and failure:find("[Ghost Vehicles] ERROR: " .. message, 1, true), tostring(failure))
    assert(writeCount == writes, "Reject invalid input before the first write")
end
for _, invalid in ipairs({ -1, math.huge, 0/0, "1", false }) do
    baseConfig.costs = { vehiclePurchaseCostScale = invalid }
    assertRejected("Invalid purchase cost multiplier", configure, { economyProfile = 3 })
    baseConfig.costs = { vehicleMaintenanceScale = invalid }
    assertRejected("Invalid upkeep multiplier", configure, { economyProfile = 4 })
end
baseConfig.costs = {}
for _, parameter in ipairs(settings.parameters) do
    for _, invalid in ipairs({ 0, -1, #parameter.values + 1, 300, 1.5, math.huge, -math.huge, 0/0, "1", true }) do
        assertRejected("Invalid " .. parameter.key, postRun, {}, {}, { [modId] = { [parameter.key] = invalid } })
    end
end
nativeCostRequests = {}
-- Old slider positions must reset rather than silently changing capacity.
postRun({}, {}, { [modId] = { wagonCapacity = 37, busCapacity = 300, economyProfile = 2, speedProfile = 3, fastLoading = 2 } })
assertCapacities({})
assertEconomyAndLoading({ economyProfile = 2, speedProfile = 3, fastLoading = 2 })
local independent = { wagonCapacity = 15, busCapacity = 25, truckCapacity = 30,
    tramCapacity = 45, tramWagonCapacity = 55, shipCapacity = 65, planeCapacity = 90, helicopterCapacity = 115 }
configure(independent)
assertCapacities(independent)
for index = 1, 61 do
    local capacity = index == 1 and 1 or (index - 1) * 5
    for key in pairs(independent) do
        local params = copy(independent)
        params[key] = capacity
        configure(params)
        assertCapacities(params)
    end
end
for _, capacity in ipairs({ vehicles.MIN_CAPACITY, vehicles.DEFAULT_CAPACITY, vehicles.MAX_CAPACITY }) do
    local params = {}
    for _, spec in ipairs(vehicles.catalog) do if spec.capacityKey then params[spec.capacityKey] = capacity end end
    configure(params)
    assertCapacities(params)
end
for index, result in ipairs({ {}, { value = false }, { value = true } }) do
    setterResult = result.value
    local params = { busCapacity = index * 25 }
    configure(params)
    assertCapacities(params)
end
assertRejected("Missing mod parameters", postRun, {}, {}, {})
assertRejected("Missing mod parameters", postRun, {}, {}, { [modId] = false })
missingKind = "plane"
assertRejected("Vehicle model was not loaded", configure, { fastLoading = 2 })
missingKind = nil
local calculateCosts = gameMetadata.addCostMetadata
gameMetadata.addCostMetadata = function() end
assertRejected("Could not calculate locomotive costs", configure, {})
gameMetadata.addCostMetadata = function(_, model)
    model.metadata.cost.price = 1.5
    model.metadata.maintenance.runningCosts = 1
end
assertRejected("Could not calculate locomotive costs", configure, {})
for _, case in ipairs({ {}, { value = 0/0 }, { value = math.huge }, { value = "1" } }) do
    gameMetadata.addCostMetadata = function(_, model)
        model.metadata.cost.price = 0
        model.metadata.maintenance.runningCosts = case.value
    end
    assertRejected("Could not calculate locomotive costs", configure, {})
end
gameMetadata.addCostMetadata = calculateCosts
rejectedKind, setterResult = "bus", true
local applied, failure = pcall(configure, { busCapacity = 10 })
assert(not applied and failure:find("expected 40, read back 300", 1, true))
assert(storedCapacity("bus") == 75 * vehicles.CAPACITY_SCALE)
rejectedKind = nil
mutateBusCapacity = true
local accepted, mutationError = pcall(configure, { busCapacity = 80 })
assert(not accepted and mutationError:find("expected 320, read back 316", 1, true),
    "A setter that changes its argument must not change the expected capacity")
mutateBusCapacity = false
configure({})
rejectedSpeedKind = "locomotive"
local speedApplied, speedFailure = pcall(configure, { speedProfile = 2 })
assert(not speedApplied and speedFailure:find("Failed to apply locomotive top speed", 1, true))
rejectedSpeedKind = nil
for _, case in ipairs({
    { value = "277.5" }, { value = false }, {}, { value = 277.500001 },
    { value = 0/0 }, { value = math.huge }, { value = -math.huge },
}) do
    configure({ speedProfile = 2 })
    invalidSpeedWrite = case
    local success, message = pcall(configure, {})
    assert(not success and message:find("Failed to apply locomotive top speed", 1, true),
        "Invalid repository values must fail with a clear field-specific error")
    invalidSpeedWrite = nil
end
for _, case in ipairs({
    { params = { economyProfile = 2 }, field = "purchase cost" },
    { params = { economyProfile = 3 }, field = "upkeep" },
    { params = { fastLoading = 2 }, field = "loading speed" },
}) do
    configure({})
    rejectedKind = "locomotive"
    local success, message = pcall(configure, case.params)
    assert(not success and message:find("Failed to apply locomotive " .. case.field, 1, true))
    rejectedKind = nil
end
for _, case in ipairs({
    { section = "cost", field = "priceScale", label = "price scale" },
    { section = "maintenance", field = "runningCostScale", label = "upkeep scale" },
}) do
    stored[busId].metadata[case.section][case.field] = 2
    rejectedKind = "bus"
    local ok, message = pcall(configure, {})
    assert(not ok and message:find("Failed to apply bus " .. case.label, 1, true))
    rejectedKind = nil
    configure({})
end
local bus = stored[busId].metadata
local entry = cargoEntry(stored[busId])
entry.cargoTypeSet = nil
assertRejected("Missing bus cargo types", configure, { fastLoading = 2 })
entry.cargoTypeSet = { cargoClassesIncluded = {}, cargoTypesIncluded = {} }
assertRejected("Missing bus cargo types", configure, { economyProfile = 2 })
local configs = bus.transportVehicle.compartments[1].loadConfigs
configs[1].cargoEntry = nil
assertRejected("Missing bus cargo entry", configure, { fastLoading = 2 })
configs[2] = {}
assertRejected("Unexpected bus compartment layout", configure, { fastLoading = 2 })
bus.transportVehicle.compartments = {}
assertRejected("Unexpected bus compartment layout", configure, { fastLoading = 2 })
bus.landVehicle = nil
assertRejected("Missing bus movement metadata", configure, { fastLoading = 2 })
bus.cost = nil
assertRejected("Incomplete bus transport or cost metadata", configure, { fastLoading = 2 })
stored[busId] = copy(models.bus)
assert(#logEntries == 0, "Production startup and capacity updates must be quiet")
for kind, model in pairs(models) do
    if specs[kind].capacityKey then
        assert(cargoEntry(model).capacity == vehicles.DEFAULT_CAPACITY * vehicles.CAPACITY_SCALE)
    end
end

modules[modId .. "::/ghost_vehicles/logging_config.tl"] = true
modules[modId .. "::/ghost_vehicles/logger.tl"] = nil
postRun = loadScript().postRunFn
setterResult = nil
configure({})
assertCapacities({})
assert(#logEntries == 1 and logEntries[1].level == "verbose")
assert(logEntries[1].message:find("[Ghost Vehicles] Updated 0 of 12 vehicles.", 1, true) == 1)
print("12 vehicles passed the model, cargo, physics and icon checks.")
print("All 61 slider values, 5 economy profiles, 5 speed profiles and both loading modes passed.")
print("All 25 difficulty multiplier pairs passed for each economy profile.")
print("Save upgrades, repository updates, invalid inputs and logging passed.")

return settings.parameters, vehicles.catalog
