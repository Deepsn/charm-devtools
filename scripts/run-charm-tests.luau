--[[
	Runs test/charm-tests.rbxl in the terminal with Lune, without Roblox Studio.

	Lune can read the place's DataModel but does not run scripts, so this file
	provides a Roblox-style `require` for ModuleScripts and the few engine APIs
	that charm, charm-devtools and the roblox-ts runtime use.

	Usage: lune run scripts/run-charm-tests.luau [path/to/place.rbxl]
]]

local datetime = require("@lune/datetime")
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local stdio = require("@lune/stdio")
local task = require("@lune/task")

local Instance = roblox.Instance

local placePath = process.args[1] or "test/charm-tests.rbxl"
local game = roblox.deserializePlace(fs.readFile(placePath))

local function createSignal()
	local callbacks = {}
	local signal = {}

	function signal:Connect(callback)
		callbacks[callback] = true
		return {
			Connected = true,
			Disconnect = function(connection)
				connection.Connected = false
				callbacks[callback] = nil
			end,
		}
	end

	function signal:Once(callback)
		local connection
		connection = signal:Connect(function(...)
			connection:Disconnect()
			callback(...)
		end)
		return connection
	end

	function signal:Wait()
		local thread = coroutine.running()
		signal:Once(function(...)
			task.spawn(thread, ...)
		end)
		return coroutine.yield()
	end

	function signal:Fire(...)
		for callback in table.clone(callbacks) do
			task.spawn(callback, ...)
		end
	end

	return signal
end

-- Behave like a headless server that is not Studio, so install() is a no-op and
-- the devtools bridge never waits for the plugin.
roblox.implementMethod("RunService", "IsServer", function()
	return true
end)
roblox.implementMethod("RunService", "IsClient", function()
	return false
end)
roblox.implementMethod("RunService", "IsStudio", function()
	return false
end)
roblox.implementMethod("RunService", "IsRunning", function()
	return true
end)

local heartbeat = createSignal()
roblox.implementProperty("RunService", "Heartbeat", function()
	return heartbeat
end)

roblox.implementMethod("HttpService", "GenerateGUID", function(_, wrapInCurlyBraces: boolean?)
	local guid = string.gsub("xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx", "[xy]", function(char)
		local value = if char == "x" then math.random(0, 15) else math.random(8, 11)
		return string.format("%X", value)
	end)
	return if wrapInCurlyBraces == false then guid else `\{{guid}\}`
end)

roblox.implementMethod("LogService", "Output", function(_, message)
	print(message)
end)
roblox.implementMethod("LogService", "Warn", function(_, message)
	warn(message)
end)
roblox.implementMethod("LogService", "Error", function(_, message)
	warn(message)
end)

roblox.implementMethod("DataModel", "IsLoaded", function()
	return true
end)

roblox.implementMethod("Instance", "WaitForChild", function(instance, name)
	local child = instance:FindFirstChild(name)
	if not child then
		error(`Infinite yield: {name} is not a child of {instance:GetFullName()}`, 2)
	end
	return child
end)

-- Lune creates a new userdata every time an Instance is accessed, so Instances
-- can't be used as table keys directly. Key them by their full path instead.
local function keyOf(value: any): any
	return if typeof(value) == "Instance" then `instance:{value:GetFullName()}` else value
end

local function createInstanceMap()
	local storage = {}
	return setmetatable({}, {
		__index = function(_, key)
			return storage[keyOf(key)]
		end,
		__newindex = function(_, key, value)
			storage[keyOf(key)] = value
		end,
	})
end

-- roblox-ts stores its runtime in _G[script]
local sharedG = createInstanceMap()
local loaded: { [string]: { value: any } } = {}

-- The roblox-ts runtime tracks modules in Instance-keyed tables
local SOURCE_PATCHES = {
	RuntimeLib = {
		["local currentlyLoading = {}"] = "local currentlyLoading = __createInstanceMap()",
		["local registeredLibraries = {}"] = "local registeredLibraries = __createInstanceMap()",
	},
}

local function getSource(module): string
	local source = module.Source
	for pattern, replacement in SOURCE_PATCHES[module.Name] or {} do
		local start, finish = string.find(source, pattern, 1, true)
		assert(start, `could not patch {module:GetFullName()}: "{pattern}" not found`)
		source = string.sub(source, 1, start - 1) .. replacement .. string.sub(source, finish + 1)
	end
	return source
end
local robloxGlobals = {
	game = game,
	workspace = game:GetService("Workspace"),
	Instance = Instance,
	task = task,
	tick = os.clock,
	DateTime = {
		now = function()
			local now = datetime.now()
			return { UnixTimestamp = now.unixTimestamp, UnixTimestampMillis = now.unixTimestampMillis }
		end,
	},
	_G = sharedG,
	shared = {},
	__createInstanceMap = createInstanceMap,
}

local requireModule

local function resolvePath(from, path: string)
	local segments = string.split(path, "/")
	local current

	local first = table.remove(segments, 1)
	if first == "@self" then
		current = from
	elseif first == "." then
		current = from.Parent
	elseif first == ".." then
		current = from.Parent and from.Parent.Parent
	else
		error(`unsupported require path "{path}"`, 3)
	end

	for _, segment in segments do
		if not current then
			break
		end
		if segment == ".." then
			current = current.Parent
		elseif segment ~= "." then
			current = current:FindFirstChild(segment)
		end
	end

	if not current then
		error(`could not resolve require("{path}") from {from:GetFullName()}`, 3)
	end
	return current
end

local function createRequire(script)
	return function(target)
		if type(target) == "string" then
			target = resolvePath(script, target)
		end
		return requireModule(target)
	end
end

function requireModule(module)
	assert(typeof(module) == "Instance" and module:IsA("ModuleScript"), `attempt to require a non-ModuleScript`)

	local key = keyOf(module)
	local cached = loaded[key]
	if cached then
		return cached.value
	end

	local environment = table.clone(robloxGlobals)
	environment.script = module
	environment.require = createRequire(module)

	local chunk = luau.load(getSource(module), {
		debugName = module:GetFullName(),
		environment = environment,
		injectGlobals = true,
	})

	local value = chunk()
	loaded[key] = { value = value }
	return value
end

local runner = game:GetService("ServerScriptService"):FindFirstChild("CharmTests")
assert(runner, `ServerScriptService.CharmTests not found in {placePath}`)

local success, err = xpcall(requireModule, debug.traceback, runner)

-- Let deferred devtools work (task.defer) run before exiting
task.wait()

if not success then
	stdio.ewrite(`\n{err}\n`)
	process.exit(1)
end

process.exit(0)
