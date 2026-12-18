--!nocheck
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3

return function(T)
	local L = T.h:require("ReplicatedStorage.Shared.RangeLayout")
	T.test("lane position along +Z with lateral offset", function()
		local p = L.LanePosition(Vector3.new(10, 5, 20), 50, -12)
		T.eq(p.X, -2, "x")
		T.eq(p.Y, 5, "y")
		T.eq(p.Z, 70, "z")
	end)
	T.test("moving offset spans track", function()
		T.eq(L.MovingOffset(0), -L.MovingHalfTrack, "start")
		T.eq(L.MovingOffset(1), L.MovingHalfTrack, "end")
		T.eq(L.MovingOffset(0.5), 0, "mid")
	end)
	T.test("farthest lane fits in ground", function()
		local far = L.LaneDistances[#L.LaneDistances]
		T.truthy(far <= L.Length - L.Back, "300 inside plate")
	end)
	T.test("format hit", function()
		local s = L.FormatHit("Dummy_15", "Head", 54, 15.04, "12:00:00")
		T.truthy(string.find(s, "Dummy_15", 1, true) ~= nil, "name")
		T.truthy(string.find(s, "15.0", 1, true) ~= nil, "dist")
	end)
end
