--[[
	Helpers written in Luau so the hooked Charm API behaves exactly like the
	original: function debug names, argument counts, multiple return values and
	error levels are all observable by Charm or by user code
]]

local function trampoline(fn, ...)
	local results = table.pack(fn(...))
	return table.unpack(results, 1, results.n)
end

local TRAMPOLINE_WHERE = (function()
	local _, err = pcall(trampoline, function()
		error("", 2)
	end)
	return if type(err) == "string" then err else ""
end)()

local CallerError = {}

local function callerErrorMessage(err): string?
	if
		TRAMPOLINE_WHERE ~= ""
		and type(err) == "string"
		and string.sub(err, 1, #TRAMPOLINE_WHERE) == TRAMPOLINE_WHERE
	then
		return string.sub(err, #TRAMPOLINE_WHERE + 1)
	end
	return nil
end

local function invoke(fn, ...)
	local results = table.pack(pcall(trampoline, fn, ...))
	if results[1] then
		return table.unpack(results, 2, results.n)
	end

	local err = results[2]
	if type(err) == "table" and getmetatable(err) == CallerError then
		error(err.message, 3)
	end

	local message = callerErrorMessage(err)
	if message ~= nil then
		error(message, 3)
	end
	error(err, 0)
end

local function invokeNested(fn, ...)
	local results = table.pack(pcall(trampoline, fn, ...))
	if results[1] then
		return table.unpack(results, 2, results.n)
	end

	local err = results[2]
	local message = callerErrorMessage(err)
	if message ~= nil then
		error(setmetatable({ message = message }, CallerError), 0)
	end
	error(err, 0)
end

local shouldTraceErrors: () -> boolean = function()
	return false
end

local function setErrorTracing(predicate: () -> boolean)
	shouldTraceErrors = predicate
end

local function resumeTraced(thread: thread, ok: boolean, ...)
	if not ok then
		local err = (...)
		return false, if type(err) == "string" then debug.traceback(thread, err) else err
	elseif coroutine.status(thread) == "dead" then
		return true, ...
	end
	return resumeTraced(thread, coroutine.resume(thread, coroutine.yield(...)))
end

local function tracedPcall(fn, ...)
	if not shouldTraceErrors() then
		return pcall(fn, ...)
	end
	local thread = coroutine.create(fn)
	return resumeTraced(thread, coroutine.resume(thread, ...))
end

local function protect(fn, onFinally)
	local results = table.pack(tracedPcall(fn))
	onFinally()
	if not results[1] then
		error(results[2], 0)
	end
	return table.unpack(results, 2, results.n)
end

local function forward(fn, around)
	return function(...)
		local args = table.pack(...)
		return around(function()
			return fn(table.unpack(args, 1, args.n))
		end)
	end
end

local function isSignal(fn): boolean
	local name = debug.info(fn, "n")
	return name == "signalGetter" or name == "computedOper" or name == "atomOper"
end

local function wrapAtom(read, write)
	local function atomOper(...)
		return if select("#", ...) == 0 then read() else write((...))
	end

	return atomOper
end

local function wrapComputed(read, onRead)
	local function computedOper()
		onRead()
		return invoke(read)
	end

	return computedOper
end

local function createUntracked(untracked, suspendTracking, resumeTracking)
	local function call(callback, ...)
		local previous = suspendTracking()
		local results = table.pack(tracedPcall(callback, ...))
		resumeTracking(previous)
		if not results[1] then
			error(results[2], 0)
		end
		return table.unpack(results, 2, results.n)
	end

	return function(callback, ...)
		return invoke(untracked, function(...)
			return call(callback, ...)
		end, ...)
	end
end

return {
	invoke = invoke,
	invokeNested = invokeNested,
	protect = protect,
	setErrorTracing = setErrorTracing,
	forward = forward,
	isSignal = isSignal,
	wrapAtom = wrapAtom,
	wrapComputed = wrapComputed,
	createUntracked = createUntracked,
}
