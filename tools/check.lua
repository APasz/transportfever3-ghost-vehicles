local gameRoot, modRoot, temporaryRoot = assert(arg[1]), assert(arg[2]), assert(arg[3])
local compilerPath = temporaryRoot .. "/tl.lua"
local file = assert(io.open(compilerPath, "rb"))
local source = assert(file:read("*a"))
file:close()

local function patchOnce(original, replacement)
    local first, last = source:find(original, 1, true)
    assert(first and not source:find(original, last + 1, true), "Bundled compiler patch point changed")
    source = source:sub(1, first - 1) .. replacement .. source:sub(last + 1)
end

-- The bundled compiler uses the game's resource loader; enable files for offline checks.
patchOnce([[      -- local fd = io.open(tl_filename, "rb")
      -- if fd then
         -- return tl_filename, fd, tried
      -- end]], [[      local fd = io.open(tl_filename, "rb")
      if fd then
         return tl_filename, fd, tried
      end]])
patchOnce([[   if mod then
      return mod, env.module_filenames[module_name]
   else
      return a_type(w, "invalid", {}), false
   end]], [[   if mod then
      return mod, env.module_filenames[module_name]
   end]])

log = { error = function() end }
local teal = assert(load(source, "@" .. compilerPath, "t", _ENV))()
package.path = table.concat({
    gameRoot .. "/api/tealdef/?.lua", gameRoot .. "/base/tealdef/?.lua",
    modRoot .. "/?.lua", package.path,
}, ";")
local environment = teal.init_env(false)
local generated = {}
for _, path in ipairs({
    "all_def.tl", "content/ghost_vehicles/logging_config.tl", "content/ghost_vehicles/logger.tl",
    "content/ghost_vehicles/vehicles.tl", "content/ghost_vehicles/settings.tl", "src/mod.script.tl",
}) do
    local result = teal.process(modRoot .. "/" .. path, environment)
    local count = 0
    for _, diagnostics in ipairs({ result.syntax_errors, result.type_errors, result.warnings }) do
        for _, diagnostic in ipairs(diagnostics) do
            io.stderr:write(string.format("%s:%d:%d: %s\n", diagnostic.filename or path,
                diagnostic.y, diagnostic.x, diagnostic.msg))
            count = count + 1
        end
    end
    assert(count == 0, path .. " failed validation")
    generated[path] = assert(teal.pretty_print_ast(result.ast, "5.3"))
    print(path .. ": OK")
end

local runtimePath = modRoot .. "/content/mod.script.lua"
local runtimeCode = generated["src/mod.script.tl"] .. "\n"
if arg[4] == "build" then
    local output = assert(io.open(runtimePath, "wb"))
    output:write(runtimeCode)
    output:close()
    print("content/mod.script.lua: generated")
end
local runtime = assert(io.open(runtimePath, "rb"), "Run tools/check.py --build to generate the script resource")
local shippedCode = runtime:read("*a")
runtime:close()
assert(shippedCode == runtimeCode, "content/mod.script.lua is stale; run tools/check.py --build")

local catalogEnvironment = setmetatable({}, { __index = _G })
local catalogModules = {}
catalogEnvironment.ug_require = function(path)
    if path == "apasz_ghost_vehicles::/ghost_vehicles/logger.tl" then return { fail = error } end
    if catalogModules[path] then return catalogModules[path] end
    local relative = assert(path:match("^apasz_ghost_vehicles::/(.+)$"))
    local module = assert(load(generated["content/" .. relative], "@" .. path, "t", catalogEnvironment))()
    catalogModules[path] = module
    return module
end
local vehicles = catalogEnvironment.ug_require("apasz_ghost_vehicles::/ghost_vehicles/vehicles.tl")
local settings = catalogEnvironment.ug_require("apasz_ghost_vehicles::/ghost_vehicles/settings.tl")
assert(vehicles.MIN_CAPACITY == 1, "Minimum capacity must remain one")
assert(vehicles.DEFAULT_CAPACITY >= vehicles.MIN_CAPACITY and vehicles.DEFAULT_CAPACITY <= vehicles.MAX_CAPACITY)
local parameters = {}
for _, definition in ipairs(settings.parameters) do
    local labels = {}
    for _, label in ipairs(definition.values) do labels[#labels + 1] = string.format("%q", label) end
    parameters[#parameters + 1] = string.format(
        '{"key":%q,"name":%q,"tooltip":%q,"uiType":%q,"values":[%s],"defaultIndex":%d}',
        definition.key, definition.name, definition.tooltip, definition.uiType,
        table.concat(labels, ","), definition.defaultIndex
    )
end
local parameterFile = assert(io.open(temporaryRoot .. "/mod_params.json", "wb"))
parameterFile:write("[" .. table.concat(parameters, ",") .. "]\n")
parameterFile:close()

assert(loadfile(modRoot .. "/tests/vehicles_check.lua"))(
    modRoot, temporaryRoot, generated
)
