--!nocheck
-- Test runner (Lune): lune run tests/run.luau [filter]
-- Runs every tests/*.spec.luau. A spec returns function(T) and registers cases with T.test(name, fn).
-- T.h is a Harness (tests/lib/harness.luau) shared by the cases of one spec file.
-- Output ends with "[TESTS] N passed, M failed"; exit code 1 on any failure.
local fs = require("@lune/fs")
local process = require("@lune/process")

local Harness = require("./lib/harness")
local Expect = require("./lib/expect")

local filter = process.args[1]
local specFiles = {}
for _, entry in fs.readDir("tests") do
	if string.match(entry, "%.spec%.luau$") and (filter == nil or string.find(entry, filter, 1, true)) then
		table.insert(specFiles, entry)
	end
end
table.sort(specFiles)

local passed, failed = 0, 0
local failures = {}

for _, file in specFiles do
	local specName = string.gsub(file, "%.spec%.luau$", "")
	local cases = {}
	local T = setmetatable({
		test = function(name: string, fn)
			table.insert(cases, { name = name, fn = fn })
		end,
	}, { __index = Expect })

	local okSetup, setupErr = pcall(function()
		T.h = Harness.new()
		local spec = require("./" .. specName .. ".spec")
		spec(T)
	end)
	if not okSetup then
		failed += 1
		table.insert(failures, string.format("%s (setup): %s", specName, tostring(setupErr)))
		continue
	end

	for _, case in cases do
		local ok, err = pcall(case.fn)
		if ok then
			passed += 1
		else
			failed += 1
			table.insert(failures, string.format("%s > %s: %s", specName, case.name, tostring(err)))
		end
	end
	print(string.format("  %-28s %d cases", specName, #cases))
end

for _, line in failures do
	print("  FAIL " .. line)
end
print(string.format("[TESTS] %d passed, %d failed", passed, failed))
process.exit(if failed > 0 then 1 else 0)
