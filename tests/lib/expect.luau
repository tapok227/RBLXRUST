--!nocheck
-- Assertions for tests/*.spec.luau (available as T.eq, T.near, ...).
local Expect = {}

local function fmt(value): string
	if type(value) == "string" then
		return string.format("%q", value)
	end
	return tostring(value)
end

function Expect.eq(actual, expected, label: string?)
	if actual ~= expected then
		error(
			string.format("%sexpected %s, got %s", if label then label .. ": " else "", fmt(expected), fmt(actual)),
			2
		)
	end
end

function Expect.near(actual: number, expected: number, eps: number?, label: string?)
	local tolerance = eps or 1e-6
	if type(actual) ~= "number" or math.abs(actual - expected) > tolerance then
		error(
			string.format(
				"%sexpected %s +- %s, got %s",
				if label then label .. ": " else "",
				fmt(expected),
				fmt(tolerance),
				fmt(actual)
			),
			2
		)
	end
end

function Expect.truthy(value, label: string?)
	if not value then
		error(string.format("%sexpected truthy, got %s", if label then label .. ": " else "", fmt(value)), 2)
	end
end

function Expect.falsy(value, label: string?)
	if value then
		error(string.format("%sexpected falsy, got %s", if label then label .. ": " else "", fmt(value)), 2)
	end
end

-- Deep equality for plain tables (keys and values), numbers compared exactly.
local function deepEqual(a, b): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for key, value in a do
		if not deepEqual(value, b[key]) then
			return false
		end
	end
	for key in b do
		if a[key] == nil then
			return false
		end
	end
	return true
end

function Expect.deepEq(actual, expected, label: string?)
	if not deepEqual(actual, expected) then
		error(string.format("%stables differ", if label then label .. ": " else ""), 2)
	end
end

return Expect
