-- Universal refactor smoke test. datamodel_type = "Edit" (no Play needed).
-- require()s every ModuleScript under Server/Services and Shared, reports only failures.
-- Optional: set ONLY to a folder path suffix (e.g. "Services.NPC") to limit the scan.
local ONLY: string? = nil
local roots = {
	game:GetService("ServerScriptService"):FindFirstChild("Server"),
	game:GetService("ReplicatedStorage"):FindFirstChild("Shared"),
}
local total, failed = 0, {}
for _, root in roots do
	if root then
		for _, m in root:GetDescendants() do
			if m:IsA("ModuleScript") and not m:GetFullName():find("Vendor", 1, true) then
				if ONLY == nil or m:GetFullName():find(ONLY, 1, true) then
					total += 1
					local ok, err = pcall(require, m)
					if not ok then
						table.insert(failed, m:GetFullName() .. ": " .. tostring(err):sub(1, 160))
					end
				end
			end
		end
	end
end
return string.format("modules=%d failed=%d%s", total, #failed, #failed > 0 and ("\n" .. table.concat(failed, "\n")) or "")
