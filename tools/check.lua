local modRoot, temporaryRoot, modId = assert(arg[1]), assert(arg[2]), assert(arg[3])
local compilerPath = temporaryRoot .. "/base/tl.lua"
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
local config = dofile(modRoot .. "/tlconfig.lua")
package.path = modRoot .. "/?.lua"
for _, directory in ipairs(config.include_dir) do
    package.path = package.path .. ";" .. directory .. "/?.lua"
end
local environment = teal.init_env(false, config.gen_compat, config.gen_target)
local function compile(root, path)
    local result = assert(teal.process(root .. "/" .. path, environment))
    local count = 0
    for _, diagnostics in ipairs({ result.syntax_errors, result.type_errors, result.warnings }) do
        for _, diagnostic in ipairs(diagnostics) do
            io.stderr:write(string.format("%s:%d:%d: %s\n", diagnostic.filename or path,
                diagnostic.y, diagnostic.x, diagnostic.msg))
            count = count + 1
        end
    end
    assert(count == 0, path .. " failed validation")
    print(path .. ": OK")
    return assert(teal.pretty_print_ast(result.ast, config.gen_target))
end

compile(modRoot, config.global_env_def .. ".tl")
local generated = {}
for index = 4, #arg do
    local path = arg[index]
    generated[path] = compile(modRoot, path)
end

local function writeFile(name, contents)
    local output = assert(io.open(temporaryRoot .. "/" .. name, "wb"))
    assert(output:write(contents))
    assert(output:close())
end

-- Remove the blank lines left by the script's type declarations.
local runtime = generated["src/mod.script.tl"]:gsub("^(.-)\n\n\n+", "%1\n\n")
writeFile("mod.script.lua", runtime .. "\n")
local checkVehicles = assert(loadfile(modRoot .. "/tests/vehicles_check.lua"))
local definitions, catalog = checkVehicles(modRoot, temporaryRoot, generated, modId, compile)

local parameters, keys = {}, {}
for _, spec in ipairs(catalog) do
    keys[#keys + 1] = spec.name
    keys[#keys + 1] = spec.description
end
for _, definition in ipairs(definitions) do
    keys[#keys + 1] = definition.name
    keys[#keys + 1] = definition.tooltip
    local labels = {}
    for _, label in ipairs(definition.values) do
        labels[#labels + 1] = string.format("%q", label)
        if definition.uiType ~= "Slider" then keys[#keys + 1] = label end
    end
    parameters[#parameters + 1] = string.format(
        '{"key":%q,"name":%q,"tooltip":%q,"uiType":%q,"values":[%s],"defaultIndex":%d}',
        definition.key, definition.name, definition.tooltip, definition.uiType,
        table.concat(labels, ","), definition.defaultIndex
    )
end
writeFile("ui_keys.txt", table.concat(keys, "\n"))
writeFile("mod_params.json", "[" .. table.concat(parameters, ",") .. "]\n")
