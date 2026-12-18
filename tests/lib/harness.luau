--!nocheck
-- Lune harness: loads project modules (src/) outside Roblox.
-- A virtual DataModel is built from default.project.json: `script`, `game:GetService(...)`,
-- `ReplicatedStorage.Shared.X`, `script.Parent.Y` resolve to files; `require(node)` runs the file
-- with Roblox datatypes from @lune/roblox. Services absent from the project tree are stubs.
-- Each Harness.new() has its own module cache and mocks.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local task = require("@lune/task")

local Harness = {}
Harness.__index = Harness

-- Universal stub: any index / call / method returns the stub itself; iterates as empty.
local Stub
local stubMeta = {
	__index = function()
		return Stub
	end,
	__call = function()
		return Stub
	end,
	__newindex = function() end,
	__tostring = function()
		return "Stub"
	end,
	__iter = function()
		return next, {}
	end,
}
Stub = setmetatable({}, stubMeta)
Harness.Stub = Stub

local function isFile(path: string): boolean
	return fs.isFile(path)
end

local function isDir(path: string): boolean
	return fs.isDir(path)
end

-- Virtual instance nodes. Node data is kept outside the node so that child names never collide.
local nodeData = setmetatable({}, { __mode = "k" })
local nodeMeta = {}

local function newNode(data)
	local node = setmetatable({}, nodeMeta)
	nodeData[node] = data
	return node
end

local function fullName(node): string
	local d = nodeData[node]
	if d.parent == nil then
		return d.name
	end
	local parentName = fullName(d.parent)
	if parentName == "game" then
		return d.name
	end
	return parentName .. "." .. d.name
end

-- Scans a directory eagerly (fs calls yield in Lune, so metamethods must not touch the filesystem).
-- Mirrors Rojo: X.luau -> ModuleScript X, X/init.luau -> ModuleScript X with children,
-- X.server.luau / X.client.luau -> Script (not requirable), other dirs -> Folder.
local function scanDir(node, dir: string)
	local d = nodeData[node]
	d.dir = dir
	d.children = d.children or {}
	for _, entry in fs.readDir(dir) do
		local path = dir .. "/" .. entry
		if isDir(path) then
			local child = newNode({ name = entry, parent = node })
			if isFile(path .. "/init.luau") then
				nodeData[child].file = path .. "/init.luau"
			end
			scanDir(child, path)
			d.children[entry] = child
		else
			local scriptName = string.match(entry, "^(.-)%.server%.luau$")
				or string.match(entry, "^(.-)%.client%.luau$")
			local moduleName = string.match(entry, "^(.-)%.luau$")
			if scriptName ~= nil then
				d.children[scriptName] = newNode({ name = scriptName, parent = node, script = path })
			elseif moduleName ~= nil and moduleName ~= "init" then
				d.children[moduleName] = newNode({ name = moduleName, parent = node, file = path })
			end
		end
	end
end

local function findChild(node, name: string)
	local d = nodeData[node]
	if d.virtualChildren ~= nil and d.virtualChildren[name] ~= nil then
		return d.virtualChildren[name]
	end
	if d.children ~= nil then
		return d.children[name]
	end
	return nil
end

local methods = {}

function methods.FindFirstChild(self, name: string)
	return findChild(self, name)
end

function methods.WaitForChild(self, name: string)
	local child = findChild(self, name)
	if child == nil then
		error(string.format("[harness] WaitForChild: %s.%s does not exist", fullName(self), name), 2)
	end
	return child
end

function methods.GetFullName(self)
	return fullName(self)
end

function methods.IsA(_self, className: string)
	return className == "Instance" or className == "ModuleScript" or className == "Folder"
end

function methods.GetChildren(self)
	local d = nodeData[self]
	local out = {}
	if d.virtualChildren ~= nil then
		for _, child in d.virtualChildren do
			table.insert(out, child)
		end
	end
	if d.children ~= nil then
		for _, child in d.children do
			table.insert(out, child)
		end
	end
	return out
end

nodeMeta.__index = function(self, key)
	local d = nodeData[self]
	if key == "Name" then
		return d.name
	elseif key == "Parent" then
		return d.parent
	elseif key == "ClassName" then
		return if d.file ~= nil then "ModuleScript" else "Folder"
	end
	if d.service ~= nil and d.service[key] ~= nil then
		return d.service[key]
	end
	if methods[key] ~= nil then
		return methods[key]
	end
	local child = findChild(self, key)
	if child == nil then
		error(string.format("[harness] %s is not a valid member of %s", tostring(key), fullName(self)), 2)
	end
	return child
end
nodeMeta.__tostring = function(self)
	return nodeData[self].name
end

-- Builds the virtual tree for one $path-mapped project node.
local function buildTree(name: string, spec, parent)
	local node = newNode({ name = name, parent = parent, virtualChildren = {} })
	local d = nodeData[node]
	if type(spec["$path"]) == "string" then
		if isFile(spec["$path"] .. "/init.luau") then
			d.file = spec["$path"] .. "/init.luau"
		end
		scanDir(node, spec["$path"])
	end
	for key, value in spec do
		if string.sub(key, 1, 1) ~= "$" and type(value) == "table" then
			d.virtualChildren[key] = buildTree(key, value, node)
		end
	end
	return node
end

local guidCounter = 0
local function makeServices(realWorkspace)
	return {
		HttpService = {
			GenerateGUID = function(_self, wrap: boolean?)
				guidCounter += 1
				local id = string.format("00000000-0000-4000-8000-%012d", guidCounter)
				return if wrap == false then id else "{" .. id .. "}"
			end,
			JSONEncode = function(_self, value)
				return serde.encode("json", value)
			end,
			JSONDecode = function(_self, text)
				return serde.decode("json", text)
			end,
		},
		RunService = setmetatable({
			IsServer = function()
				return true
			end,
			IsClient = function()
				return false
			end,
			IsStudio = function()
				return true
			end,
		}, { __index = Stub }),
		CollectionService = setmetatable({
			HasTag = function(_self, inst, tag)
				return inst:HasTag(tag)
			end,
			AddTag = function(_self, inst, tag)
				inst:AddTag(tag)
			end,
			RemoveTag = function(_self, inst, tag)
				inst:RemoveTag(tag)
			end,
			GetTagged = function()
				return {}
			end,
		}, { __index = Stub }),
		Workspace = realWorkspace,
	}
end

local function makeRandomShim()
	local RandomShim = {}
	function RandomShim.new(seed: number?)
		local state = seed or os.clock() * 1e6
		local function nextUnit()
			state = (state * 1103515245 + 12345) % 2147483648
			return state / 2147483648
		end
		return {
			NextNumber = function(_self, lo: number?, hi: number?)
				local a, b = lo or 0, hi or 1
				return a + (b - a) * nextUnit()
			end,
			NextInteger = function(_self, lo: number, hi: number)
				return lo + math.floor(nextUnit() * (hi - lo + 1))
			end,
		}
	end
	return RandomShim
end

function Harness.new(options)
	local self = setmetatable({}, Harness)
	self.root = (options and options.root) or "."
	self.cache = {}
	self.loading = {}
	self.mocks = {}

	local project = serde.decode("json", fs.readFile(self.root .. "/default.project.json"))
	local dataModel = roblox.Instance.new("DataModel")
	local realWorkspace = dataModel:GetService("Workspace")
	local services = makeServices(realWorkspace)

	local game = newNode({ name = "game", virtualChildren = {} })
	self.game = game
	for serviceName, spec in project.tree do
		if string.sub(serviceName, 1, 1) ~= "$" and type(spec) == "table" then
			nodeData[game].virtualChildren[serviceName] = buildTree(serviceName, spec, game)
		end
	end
	nodeData[game].service = {
		GetService = function(_self, name: string)
			local mapped = nodeData[game].virtualChildren[name]
			if mapped ~= nil then
				return mapped
			end
			return services[name] or Stub
		end,
	}

	local env = {
		game = game,
		workspace = realWorkspace,
		task = task,
		tick = os.clock,
		Random = makeRandomShim(),
		RaycastParams = Stub,
		OverlapParams = Stub,
		TweenInfo = Stub,
		warn = function(...)
			if self.muteWarn then
				self.warnCount += 1
			else
				warn(...)
			end
		end,
	}
	for key, value in roblox do
		if type(key) == "string" and string.match(key, "^%u") and key ~= "Instance" then
			env[key] = value
		end
	end
	env.Instance = roblox.Instance
	self.baseEnv = env
	return self
end

-- Replaces a module (by dotted path, e.g. "ServerScriptService.Server.Services.DataService") with a value.
function Harness:mock(path: string, value)
	self.mocks[path] = value
end

-- Resolves "ReplicatedStorage.Shared.BaseSerializer" to a node.
function Harness:resolve(path: string)
	local node = self.game
	for part in string.gmatch(path, "[^%.]+") do
		local nextNode = findChild(node, part)
		if nextNode == nil then
			error(string.format("[harness] cannot resolve '%s' (missing '%s')", path, part), 2)
		end
		node = nextNode
	end
	return node
end

function Harness:requireNode(node)
	if getmetatable(node) ~= nodeMeta then
		if node == Stub then
			return Stub
		end
		error("[harness] require() expects a module node, got " .. typeof(node), 2)
	end
	local key = fullName(node)
	local mocked = self.mocks[key]
	if mocked ~= nil then
		return mocked
	end
	local d = nodeData[node]
	if d.file == nil then
		error("[harness] " .. key .. " is not a ModuleScript", 2)
	end
	if self.cache[key] ~= nil then
		return self.cache[key]
	end
	if self.loading[key] then
		error("[harness] require cycle at " .. key, 2)
	end
	self.loading[key] = true

	-- Lune copies the environment's own fields (no __index fallback), so build it flat.
	local env = table.clone(self.baseEnv)
	env.script = node
	env.require = function(target)
		return self:requireNode(target)
	end
	local chunk = luau.load(fs.readFile(d.file), {
		debugName = d.file,
		environment = env,
	})
	local result = chunk()
	self.loading[key] = nil
	self.cache[key] = result
	return result
end

-- Calls fn(...) with `warn` in loaded modules silenced (for cases that warn by design).
function Harness:silenceWarn(fn, ...)
	self.warnCount = 0
	self.muteWarn = true
	local results = table.pack(pcall(fn, ...))
	self.muteWarn = false
	if not results[1] then
		error(results[2], 2)
	end
	return table.unpack(results, 2, results.n)
end

-- Loads a module by dotted path.
function Harness:require(path: string)
	return self:requireNode(self:resolve(path))
end

return Harness
