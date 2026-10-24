local debugLoggingEnabled = ug_require "apasz_ghost_vehicles::/ghost_vehicles/logging_config.tl" as boolean
local logging = ug_require "apasz_ghost_vehicles::/ghost_vehicles/logging.lua" as ModLogging.Module

return logging.new("Ghost Vehicles", debugLoggingEnabled)
