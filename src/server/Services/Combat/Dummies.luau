--!strict
local Dummies = {}

local boundDummies: { [Model]: boolean } = {}

local function bindDummyHpDisplay(model: Model)
	if boundDummies[model] then
		return
	end

	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end

	boundDummies[model] = true

	local function updateLabel()
		local head = model:FindFirstChild("Head")
		local billboard = if head then head:FindFirstChild("HpBillboard") else nil
		local label = if billboard then billboard:FindFirstChild("HpLabel", true) else nil
		if label and label:IsA("TextLabel") then
			local currentHp = math.max(0, math.ceil(humanoid.Health))
			local maxHp = math.ceil(humanoid.MaxHealth)
			label.Text = string.format("%s: %d / %d", model.Name, currentHp, maxHp)
		end
	end

	local healthConn = humanoid.HealthChanged:Connect(function()
		updateLabel()
	end)

	local ancestryConn: RBXScriptConnection
	ancestryConn = model.AncestryChanged:Connect(function(_, parent)
		if parent == nil then
			boundDummies[model] = nil
			healthConn:Disconnect()
			ancestryConn:Disconnect()
		end
	end)

	updateLabel()
end

local function bindDummiesFolder(folder: Instance)
	for _, child in folder:GetChildren() do
		if child:IsA("Model") then
			bindDummyHpDisplay(child)
		end
	end

	folder.ChildAdded:Connect(function(child: Instance)
		if child:IsA("Model") then
			task.defer(bindDummyHpDisplay, child)
		end
	end)
end

Dummies.BindDummiesFolder = bindDummiesFolder

-- Наблюдатели попаданий (табло полигона); боевая математика не затрагивается.
-- Info: время полёта пули (с) и падение относительно линии выстрела (studs) — только у снарядов.
export type HitInfo = { FlightTime: number?, Drop: number? }
export type HitListener = (
	model: Model,
	hitPart: BasePart,
	damage: number,
	distance: number,
	shooter: Player,
	info: HitInfo?
) -> ()
local hitListeners: { HitListener } = {}

function Dummies.OnHit(listener: HitListener)
	table.insert(hitListeners, listener)
end

function Dummies.ReportHit(
	model: Model,
	hitPart: BasePart,
	damage: number,
	distance: number,
	shooter: Player,
	info: HitInfo?
)
	for _, listener in hitListeners do
		task.spawn(listener, model, hitPart, damage, distance, shooter, info)
	end
end

return Dummies
