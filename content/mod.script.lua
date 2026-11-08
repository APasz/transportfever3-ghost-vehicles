local ipairs = _tl_compat and _tl_compat.ipairs or ipairs; local math = _tl_compat and _tl_compat.math or math; local string = _tl_compat and _tl_compat.string or string; local vehicles = ug_require("apasz_ghost_vehicles::/ghost_vehicles/vehicles.tl")
local settings = ug_require("apasz_ghost_vehicles::/ghost_vehicles/settings.tl")
local logger = ug_require("apasz_ghost_vehicles::/ghost_vehicles/logger.tl")
local nativeMetadata = ug_require("::/base/model_metadata_util.lua")









local SPEED_WRITE_TOLERANCE_MPS = 0.00001





local function movement(model)
   local physical = (model.metadata["landVehicle"] or model.metadata["waterVehicle"] or
   model.metadata["airVehicle"])
   if physical == nil then return logger.fail("Vehicle has no movement metadata") end
   return physical
end

local function configuration(allModParams)
   local params = allModParams[getCurrentModId()]
   if params == nil then return logger.fail("Missing mod parameters") end
   return settings.parse(params)
end

local function cargoEntry(model, kind)
   local vehicle = model.metadata["transportVehicle"]
   if vehicle == nil or vehicle.compartments == nil or
      #vehicle.compartments ~= 1 or
      vehicle.compartments[1].loadConfigs == nil or
      #vehicle.compartments[1].loadConfigs ~= 1 or
      vehicle.compartments[1].loadConfigs[1].cargoEntry == nil then

      return logger.fail("Unexpected " .. kind .. " compartment layout")
   end
   return vehicle.compartments[1].loadConfigs[1].cargoEntry
end

local function costValue(basis, original)
   if basis == "auto" then return -1 end
   if basis == "free" then return 0 end
   if basis == "original" then return original end
   return logger.fail("Unknown cost basis: " .. tostring(basis))
end

local function configureModel(
   name, model, spec, config)

   movement(model).topSpeed = settings.topSpeed(spec, config.speed)
   if spec.capacityKey ~= nil then
      cargoEntry(model, spec.kind).capacity = config.capacities[spec.capacityKey] * vehicles.CAPACITY_SCALE
   end
   local transport = model.metadata["transportVehicle"]
   transport.loadSpeed = config.fastLoading and vehicles.FAST_LOAD_SPEED or vehicles.NORMAL_LOAD_SPEED
   local cost = model.metadata["cost"]
   local maintenance = model.metadata["maintenance"]
   cost.price = costValue(config.economy.purchase, spec.price)
   cost.priceScale = 1
   maintenance.runningCosts = costValue(config.economy.upkeep, spec.runningCosts)
   maintenance.runningCostScale = config.economy.upkeep == "original" and 0.1 or 1

   nativeMetadata.addCostMetadata(name, model)
end

local function verifyValue(
   kind, field, expected, actual, tolerance)

   if type(actual) ~= "number" or actual ~= actual or math.abs(actual - expected) > tolerance then
      logger.fail(string.format("Failed to apply %s %s: expected %s, read back %s",
      kind, field, tostring(expected), tostring(actual)))
   end
end

local function applyConfiguration(spec, config)
   local name = getCurrentModId() .. "::" .. spec.modelPath
   local id = api.res.modelRep.find(name)
   if id == -1 then logger.fail("Vehicle model was not loaded: " .. name) end
   local model = api.res.modelRep.getAsTable(id)
   configureModel(name, model, spec, config)

   api.res.modelRep.setAsTable(id, model)
   local written = api.res.modelRep.getAsTable(id)
   if spec.capacityKey ~= nil then
      verifyValue(spec.kind, "capacity", cargoEntry(model, spec.kind).capacity, cargoEntry(written, spec.kind).capacity, 0)
   end
   verifyValue(spec.kind, "purchase cost", (model.metadata["cost"]).price,
   (written.metadata["cost"]).price, 0)
   verifyValue(spec.kind, "upkeep", (model.metadata["maintenance"]).runningCosts,
   (written.metadata["maintenance"]).runningCosts, 0)
   verifyValue(spec.kind, "loading speed", (model.metadata["transportVehicle"]).loadSpeed,
   (written.metadata["transportVehicle"]).loadSpeed, 0)

   verifyValue(spec.kind, "top speed", movement(model).topSpeed, movement(written).topSpeed, SPEED_WRITE_TOLERANCE_MPS)
   logger.debug(string.format("Applied ghost %s settings: economy=%s, speed=%s, fastLoading=%s",
   spec.kind, config.economy.mode, config.speed.mode, tostring(config.fastLoading)))
end

function data()
   return {
      runFn = function(_captureParams, _configDict, allModParams)
         local config = configuration(allModParams)
         local ownModels = {}
         for _, spec in ipairs(vehicles.catalog) do
            ownModels[getCurrentModId() .. "::" .. spec.modelPath] = spec
         end
         addModifier("loadModel", function(name, model)
            local spec = ownModels[name]
            if spec ~= nil then

               model.metadata["emissions"] = vehicles.zeroEmissions()
               configureModel(name, model, spec, config)
            end
            return model
         end)
      end,
      postRunFn = function(
         _captureParams,
         _configDict,
         allModParams)

         local config = configuration(allModParams)
         for _, spec in ipairs(vehicles.catalog) do
            applyConfiguration(spec, config)
         end
      end,
   }
end
