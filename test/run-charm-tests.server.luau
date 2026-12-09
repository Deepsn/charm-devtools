-- Runs Charm's own test suite with charm-devtools installed
-- Build with `bun run test:charm`, open test/charm-tests.rbxl in Studio and press Play

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local include = ReplicatedStorage.rbxts_include
local packages = include.node_modules["@rbxts"]
local TS = require(include.RuntimeLib)

local devtools = TS.import(script, packages["charm-devtools"].out)
devtools.install()
print(`[charm-tests] charm-devtools installed: {devtools.isCharmHooked()}`)

local Charm = require(packages.charm.src)
local test = require(include.node_modules.tests.test)

Charm.flags.strict = true
Charm.flags.frozen = true

test.describe("charm", function()
	require(packages.charm.test)
end)

test.finish()
