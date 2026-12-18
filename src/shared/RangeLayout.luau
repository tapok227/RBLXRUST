--!strict
-- Чистая раскладка полигона (без Instance): дистанции вдоль +Z от линии огня, смещение по X.
local RangeLayout = {}

RangeLayout.LaneDistances = table.freeze({ 10, 25, 50, 100, 200, 300 })
RangeLayout.DummyDistances = table.freeze({ 15, 40, 80, 150 })
RangeLayout.MovingDistance = 50
RangeLayout.MovingHalfTrack = 25
RangeLayout.CoverDistance = 100
RangeLayout.CoverLateral = 30
RangeLayout.CoverDummyBehind = 8
RangeLayout.DummyLateral = -12
RangeLayout.GongLateral = 12
RangeLayout.Width = 140
RangeLayout.Length = 400
RangeLayout.Back = 40

function RangeLayout.LanePosition(origin: Vector3, distance: number, lateral: number?): Vector3
	return origin + Vector3.new(lateral or 0, 0, distance)
end

function RangeLayout.GroundCenter(origin: Vector3): Vector3
	return origin + Vector3.new(0, -1, (RangeLayout.Length - RangeLayout.Back) / 2)
end

function RangeLayout.MovingOffset(alpha: number): number
	return (alpha * 2 - 1) * RangeLayout.MovingHalfTrack
end

function RangeLayout.FormatHit(
	targetName: string,
	zone: string,
	damage: number,
	distance: number,
	clock: string,
	flightTime: number?,
	drop: number?
): string
	local text =
		string.format("%s\nЗона: %s\nУрон: %d\nДистанция: %.1f", targetName, zone, damage, distance)
	if flightTime ~= nil then
		text ..= string.format("\nПолёт: %.3f с, падение %.2f", flightTime, drop or 0)
	end
	return text .. string.format("\nВремя: %s", clock)
end

return RangeLayout
