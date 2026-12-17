-- DataService API + migration smoke (verified 2026-12-17, phase 2). datamodel_type = "Edit".
-- Expected: ok=true, all API = function, mig=true:<CURRENT_DATA_VERSION>.
local S = game:GetService("ServerScriptService").Server.Services
local ok, DS = pcall(require, S.DataService)
local r = { "ok=" .. tostring(ok) }
if ok then
	for _, n in { "GetData", "LoadProfileForPlayer", "MigrateProfileData", "GetRaidTargets", "LoadBaseSnapshot", "ComputeInventoryHash", "ReleaseForTeleport" } do
		table.insert(r, n .. "=" .. typeof(DS[n]))
	end
	local ok2, m = pcall(DS.MigrateProfileData, {})
	table.insert(r, "mig=" .. tostring(ok2) .. ":" .. (ok2 and tostring(type(m) == "table" and m.SchemaVersion) or tostring(m)))
else
	table.insert(r, "err=" .. tostring(DS))
end
return table.concat(r, " | ")
