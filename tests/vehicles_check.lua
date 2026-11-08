local modRoot, temporaryRoot, generated = ...
local modId = "apasz_ghost_vehicles"
local nativeMath = setmetatable({ round = function(value) return math.floor(value + 0.5) end }, { __index = math })
local nativeEnvironment = setmetatable({ require = function() return {} end, math = nativeMath }, { __index = _G })
local native = assert(loadfile(temporaryRoot .. "/model_metadata_util.lua", "t", nativeEnvironment))()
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
    _ = function(key) return key end,
    getCurrentModId = function() return modId end,
    log = nativeLog,
}, { __index = _G })
local modules = {}
environment.require = function(path)
    assert(path:match("^[^:]*::/"), "Dependencies must specify a resource namespace: " .. path)
    if path == "::/base/model_metadata_util.lua" then return gameMetadata end
    if modules[path] ~= nil then return modules[path] end
    local relative = assert(path:match("^" .. modId .. "::/(.+)$"), "Unexpected dependency: " .. path)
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
local modifiers = {}
environment.addModifier = function(category, callback)
    assert(category == "loadModel")
    modifiers[#modifiers + 1] = callback
end
assert(loadfile(modRoot .. "/content/mod.script.lua", "t", environment))()
local initialScript = environment.data()
assert(type(initialScript) == "table" and type(initialScript.runFn) == "function")
initialScript.runFn({}, {}, { [modId] = {} })
assert(#modifiers == 1)
local unrelated = { metadata = { emissions = { noise = { idle = 99 } } } }
assert(modifiers[1]("other_mod::/vehicle/bus/example.mdl", unrelated) == unrelated)
assert(unrelated.metadata.emissions.noise.idle == 99, "Emission overrides must not affect other mods")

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
local function referenceMetadata(kind)
    local referenceEnvironment = { _ = environment._ }
    assert(loadfile(temporaryRoot .. "/" .. kind .. "_reference.mdl", "t", referenceEnvironment))()
    return referenceEnvironment.data().metadata
end
for _, kind in ipairs({ "plane", "helicopter" }) do
    aircraftReferences[kind] = referenceMetadata(kind).airVehicle
end
local aircraftPerformanceReferences = {
    plane = referenceMetadata("plane_performance").airVehicle,
    helicopter = referenceMetadata("helicopter_performance").airVehicle,
}
local landReference = referenceMetadata("tram").landVehicle
assert(shipThrustMargin(referenceMetadata("ship").waterVehicle) >= 1,
    "The shipped hovercraft must pass the native ship power comparison")
assert(vehicles.NORMAL_LOAD_SPEED == referenceMetadata("waggon").transportVehicle.loadSpeed)
local models, specs, ids, stored = {}, {}, {}, {}
for id, spec in ipairs(vehicles.catalog) do
    local path = modRoot .. "/content" .. spec.modelPath
    assert(loadfile(path, "t", environment))()
    local model = environment.data()
    assert(not specs[spec.kind], "Vehicle kinds must be unique")
    assert(model.metadata.transportVehicle.carrier == expectedCarriers[spec.kind])
    if expectedModes[spec.kind] then
        assert(model.metadata.transportVehicle.transportModes[1] == expectedModes[spec.kind])
    end
    for field, reference in pairs(model.metadata.description) do
        if field:match("^icon") then
            local directory = path:match("^(.*)/[^/]+$")
            assert(not reference:find("..", 1, true), "Parent-directory resource references are unsupported")
            local iconPath = reference:sub(1, 1) == "/" and modRoot .. "/content" .. reference
                or directory .. "/" .. reference
            local file = io.open(iconPath, "rb")
                or io.open(iconPath:gsub("%.tga$", "@2x.tga"), "rb")
            assert(file, "Missing icon: " .. reference)
            file:close()
        end
    end
    -- Run the shipped conversions before configuring the repository, as the game does.
    for _, name in ipairs({
        "addVehicleExtent", "replaceMeshIdWithNodeName", "squeezeConfigsToOneConfigForVehicles",
        "sortLods", "addTextureLods", "makeLoadIndicators", "makeLoadIndicatorFormats",
        "makeCargoEntry", "makeCargoTypeSet", "convertCargoTypes", "addCostMetadata",
        "addIconMetadata", "addTransportVehicleTransportModes", "addMissingVehicleStats",
        "addEmissionMetadata", "addFilterTags", "newLoadSpeedsAndMaintenanceFactor",
        "landVehicleSoundSetToSoundConfig", "convertWeight",
    }) do
        assert(native[name](modId .. "::" .. spec.modelPath, model) == model, name .. " failed for " .. spec.kind)
    end
    for _, modifier in ipairs(modifiers) do
        assert(modifier(modId .. "::" .. spec.modelPath, model) == model)
    end
    assert(model.version == 2 and #model.lods == 1)
    assert(model.lods[1].node.name == "RootNode" and #model.lods[1].node.children == 0)
    for _, bounds in ipairs({ model.boundingInfo, model.metadata.extent }) do
        for axis = 1, 3 do assert(bounds.bbMin[axis] == 0 and bounds.bbMax[axis] == 0) end
    end
    local metadata = model.metadata
    assert(metadata.availability.yearFrom == 0 and metadata.availability.yearTo == 0)
    assert(metadata.maintenance.lifespan == 999999 * 4 and metadata.seatProvider == nil)
    local physical = metadata.landVehicle or metadata.waterVehicle or metadata.airVehicle
    assert(physical and physical.weightEmpty > 0 and physical.topSpeed == 277.5)
    assert(physical.weightMaxPayload == 0)
    for _, emission in pairs(metadata.emissions) do
        assert(emission.score == 0 and emission.idle == 0 and emission.power == 0
            and emission.speed == 0 and emission.unmaintained == 0)
    end
    local tags = {}
    for _, tag in ipairs(metadata.transportVehicle.filterTags) do tags[tag] = true end
    assert(tags.default)
    local isRail = spec.carrier == "RAIL" or spec.carrier == "TRAM"
    assert((tags.swaying_waying_none == true) == isRail, "Only rail vehicles need the sway opt-out")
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
        assert(spec.capacityKey == nil and #metadata.transportVehicle.compartments == 0)
        assert(metadata.landVehicle.engines[1].power == spec.power
            and metadata.landVehicle.engines[1].tractiveEffort == spec.tractiveEffort)
        if spec.groupFileName then
            assert(metadata.transportVehicle.groupFileName == "locomotive.mdl")
            local parent = assert(io.open(path:match("^(.*)/[^/]+$") .. "/" .. spec.groupFileName))
            parent:close()
        end
    else
        assert(spec.capacityKey ~= nil and #metadata.transportVehicle.compartments == 1)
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
for kind in pairs(expectedCarriers) do assert(models[kind], "Missing requested mode: " .. kind) end
for tramKind, trainKind in pairs({ tram_locomotive = "locomotive", tram_wagon = "wagon" }) do
    for field, reference in pairs(models[trainKind].metadata.description) do
        if field:match("^icon") then
            assert(models[tramKind].metadata.description[field] == reference,
                tramKind .. " must share " .. trainKind .. " icons")
        end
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

local missingKind, rejectedKind, rejectedSpeedKind, setterResult = nil, nil, nil, nil
local invalidSpeedWrite = nil
local writes = {}
environment.api = { res = { modelRep = {
    find = function(name)
        local id = assert(ids[name], "Only this mod's vehicles may be changed: " .. name)
        local kind = vehicles.catalog[id].kind
        return missingKind == kind and -1 or id
    end,
    getAsTable = function(id) return copy(assert(stored[id])) end,
    setAsTable = function(id, model)
        assert(model ~= stored[id], "Repository getters must return detached model data")
        writes[#writes + 1] = id
        local kind = vehicles.catalog[id].kind
        if kind ~= rejectedKind then
            local updated = copy(model)
            if kind == rejectedSpeedKind then movement(updated).topSpeed = movement(stored[id]).topSpeed end
            movement(updated).topSpeed = string.unpack("f", string.pack("f", movement(updated).topSpeed))
            if invalidSpeedWrite ~= nil and kind == "locomotive" then
                movement(updated).topSpeed = invalidSpeedWrite.value
            end
            stored[id] = updated
        end
        return setterResult
    end,
} } }
local function storedCapacity(kind)
    return cargoEntry(stored[ids[modId .. "::" .. specs[kind].modelPath]]).capacity
end
local function loadPostRunScript()
    assert(loadfile(modRoot .. "/content/mod.script.lua", "t", environment))()
    local script = environment.data()
    assert(type(script) == "table" and type(script.postRunFn) == "function")
    return script.postRunFn
end
local postRun = loadPostRunScript()
local capacityParameters = {}
for _, definition in ipairs(settings.parameters) do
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
    for _, model in pairs(stored) do
        for _, emission in pairs(model.metadata.emissions) do
            assert(emission.score == 0 and emission.idle == 0 and emission.power == 0
                and emission.speed == 0 and emission.unmaintained == 0,
                "Native emission minimums must be cleared after loading")
        end
    end
end

configure({})
assertCapacities({})
assert(#writes == #vehicles.catalog, "Every model needs economy and loading settings")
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
        local speed = movement(stored[ids[modId .. "::" .. specs[kind].modelPath]]).topSpeed
        assert(math.abs(speed * 3.6 - expectedSpeeds[speedProfile.mode][index]) < 0.00004,
            "Wrong " .. speedProfile.mode .. " speed for " .. kind)
    end
    local modifierCount = #modifiers
    initialScript.runFn({}, {}, { [modId] = nativeParams(params) })
    assert(#modifiers == modifierCount + 1)
    local modifier = modifiers[#modifiers]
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
        assert(model.metadata.maintenance.runningCosts == expectedUpkeep, "Wrong upkeep for " .. spec.kind)
        if model.metadata.waterVehicle then
            assert(shipThrustMargin(model.metadata.waterVehicle) >= 2,
                "Ghost ship must retain drag headroom with speed profile " .. speedProfile.mode)
        end
        local requested = nativeCostRequests[modId .. "::" .. spec.modelPath]
        assert(requested.price == (profile.purchase == "auto" and -1 or profile.purchase == "free" and 0 or spec.price))
        assert(requested.upkeep == (profile.upkeep == "auto" and -1 or profile.upkeep == "free" and 0 or spec.runningCosts))
        local loadSpeed = params.fastLoading == 2 and vehicles.FAST_LOAD_SPEED or vehicles.NORMAL_LOAD_SPEED
        assert(model.metadata.transportVehicle.loadSpeed == loadSpeed)

        -- The load modifier and repository hook must produce the same settings, without leaking between loads.
        local loaded = copy(models[spec.kind])
        modifier(modId .. "::" .. spec.modelPath, loaded)
        assert(loaded.metadata.cost.price == expectedPrice)
        assert(loaded.metadata.maintenance.runningCosts == expectedUpkeep)
        assert(loaded.metadata.transportVehicle.loadSpeed == loadSpeed)
        assert(movement(loaded).topSpeed == settings.topSpeed(spec, speedProfile))
        assert(math.abs(movement(model).topSpeed - movement(loaded).topSpeed) <= 0.00001)
        if spec.kind:match("^locomotive") then
            assert(movement(loaded).topSpeed * 3.6 == expectedSpeeds[speedProfile.mode][1])
        end
        if spec.capacityKey then assert(cargoEntry(loaded).capacity == cargoEntry(model).capacity) end
        local unchanged = { metadata = { cost = { price = 123 }, transportVehicle = { loadSpeed = 456 } } }
        modifier("unrelated_mod::/example.mdl", unchanged)
        assert(unchanged.metadata.cost.price == 123 and unchanged.metadata.transportVehicle.loadSpeed == 456)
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
                configure(params)
                assertCapacities(params)
                assertEconomyAndLoading(params)
            end
        end
    end
end
configure({ busCapacity = 10 })
local smallBusPrice = stored[ids[modId .. "::" .. specs.bus.modelPath]].metadata.cost.price
configure({ busCapacity = 100 })
local largeBusPrice = stored[ids[modId .. "::" .. specs.bus.modelPath]].metadata.cost.price
assert(largeBusPrice > smallBusPrice, "Auto pricing must increase with selected capacity")
for _, kind in ipairs({ "wagon", "tram_wagon" }) do
    local wagonId = ids[modId .. "::" .. specs[kind].modelPath]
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
for _, key in ipairs({ "economyProfile", "speedProfile", "fastLoading" }) do
    local options = key == "economyProfile" and #settings.economyProfiles
        or key == "speedProfile" and #settings.speedProfiles or 2
    for _, invalid in ipairs({ 0, -1, options + 1, 1.5, math.huge, -math.huge, 0/0, "1", true }) do
        local previousWrites = #writes
        local success, message = pcall(configure, { [key] = invalid })
        assert(not success and message:find("Invalid " .. key, 1, true))
        assert(#writes == previousWrites, "Invalid settings must be rejected before modifying any model")
    end
end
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
for _, result in ipairs({ {}, { value = false }, { value = true } }) do
    setterResult = result.value
    configure({ busCapacity = 75 })
    assertCapacities({ busCapacity = 75 })
end
for _, spec in ipairs(vehicles.catalog) do
    if spec.capacityKey then
        local key = assert(capacityParameters[spec.capacityKey]).key
        for _, index in ipairs({ 0, -1, 62, 300, 1.5, math.huge, -math.huge, 0/0, "50", true }) do
            local previousWrites = #writes
            local success, message = pcall(postRun, {}, {}, { [modId] = { [key] = index } })
            assert(not success and message:find("Invalid " .. key, 1, true))
            assert(#writes == previousWrites, "Invalid capacity indices must fail before modifying models")
        end
    end
end
assert(not pcall(postRun, {}, {}, {}))
missingKind = "plane"
assert(not pcall(configure, {}))
missingKind = nil
configure({ busCapacity = 75 })
rejectedKind, setterResult = "bus", true
local applied, failure = pcall(configure, { busCapacity = 10 })
assert(not applied and failure:find("expected 40, read back 300", 1, true))
assert(storedCapacity("bus") == 75 * vehicles.CAPACITY_SCALE)
rejectedKind = nil
configure({})
rejectedSpeedKind = "locomotive"
local speedApplied, speedFailure = pcall(configure, { speedProfile = 2 })
assert(not speedApplied and speedFailure:find("Failed to apply locomotive top speed", 1, true))
rejectedSpeedKind = nil
for _, case in ipairs({
    { value = "277.5" }, { value = false }, {},
    { value = 0/0 }, { value = math.huge }, { value = -math.huge },
}) do
    configure({})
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
local busId = ids[modId .. "::" .. specs.bus.modelPath]
stored[busId] = { metadata = { transportVehicle = { compartments = {} } } }
assert(not pcall(configure, {}))
stored[busId] = copy(models.bus)
assert(#logEntries == 0, "Production startup and capacity updates must be quiet")
for kind, model in pairs(models) do
    if specs[kind].capacityKey then
        assert(cargoEntry(model).capacity == vehicles.DEFAULT_CAPACITY * vehicles.CAPACITY_SCALE)
    end
end

modules[modId .. "::/ghost_vehicles/logging_config.tl"] = true
modules[modId .. "::/ghost_vehicles/logger.tl"] = nil
postRun = loadPostRunScript()
setterResult = nil
configure({})
assertCapacities({})
assert(#logEntries == #vehicles.catalog)
for _, entry in ipairs(logEntries) do
    assert(entry.level == "verbose" and entry.message:find("[Ghost Vehicles] Applied ghost ", 1, true) == 1)
end
print("Twelve vehicle models, locomotive variants, tram locomotive/wagon roles, native metadata conversions, aircraft response and lift, road/tram braking, ship drag headroom, cargo roles, landing gear, and rail sway opt-outs: OK")
print("All 61 choices on eight independent capacity sliders, upgrade resets, write verification, failure handling, and shared logging: OK")
print("Five economy profiles, five speed profiles, both loading modes, native automatic costs, float writes, and invalid options: OK")
