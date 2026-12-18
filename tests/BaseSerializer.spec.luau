--!nocheck
-- BaseSerializer: CRC32, Base64, binary round-trip, quantisation, corrupted payloads.
local roblox = require("@lune/roblox")
local CFrame = roblox.CFrame

local function block(overrides)
	local b = {
		Uid = "x",
		PieceType = "foundation",
		Tier = "stone",
		PosX = 0,
		PosY = 0,
		PosZ = 0,
		RotY = 0,
		Hp = 0,
	}
	for k, v in overrides or {} do
		b[k] = v
	end
	return b
end

return function(T)
	local S = T.h:require("ReplicatedStorage.Shared.BaseSerializer")
	local BuildingConfig = T.h:require("ReplicatedStorage.Shared.configs.BuildingConfig")

	T.test("CRC32 matches the standard check value", function()
		T.eq(S.ComputeCRC32(buffer.fromstring("123456789")), 0xCBF43926)
		T.eq(S.ComputeCRC32(buffer.create(0)), 0)
	end)

	T.test("Base64 encodes RFC 4648 vectors and round-trips all byte values", function()
		T.eq(S.EncodeBase64(buffer.fromstring("Man")), "TWFu")
		T.eq(S.EncodeBase64(buffer.fromstring("Ma")), "TWE=")
		T.eq(S.EncodeBase64(buffer.fromstring("M")), "TQ==")
		local all = buffer.create(256)
		for i = 0, 255 do
			buffer.writeu8(all, i, i)
		end
		local decoded = S.DecodeBase64(S.EncodeBase64(all))
		T.truthy(decoded, "decoded")
		T.eq(buffer.tostring(decoded), buffer.tostring(all))
	end)

	T.test("Base64 rejects malformed input", function()
		T.eq(S.DecodeBase64("@@@@"), nil)
	end)

	T.test("pack/unpack round-trip keeps type, tier, position, rotation, flags", function()
		local blocks = {
			block({ PieceType = "foundation", Tier = "metal", PosX = 12, PosY = 1.5, PosZ = -6, RotY = 90, Hp = 123 }),
			block({
				PieceType = "doorway",
				Tier = "stone",
				PosX = 3.25,
				PosY = 4,
				PosZ = 7.75,
				RotY = 270,
				HasDoor = true,
				HasCodeLock = true,
				IsDoorOpen = true,
			}),
			block({
				PieceType = "auto_turret",
				Tier = "wood",
				PosX = -1,
				PosY = 2,
				PosZ = 3,
				MountSurface = "Wall",
				LinkedHbhfSensor = true,
			}),
		}
		local ok, out = S.DeserializeBase(S.SerializeBase(blocks))
		T.truthy(ok, tostring(out))
		T.eq(#out, 3)

		T.eq(out[1].PieceType, "foundation")
		T.eq(out[1].Tier, "metal")
		T.near(out[1].PosX, 12, 1e-6)
		T.near(out[1].PosY, 1.5, 1e-6)
		T.near(out[1].PosZ, -6, 1e-6)
		T.eq(out[1].RotY, 90)
		T.eq(out[1].Hp, 123)

		T.eq(out[2].PieceType, "doorway")
		T.near(out[2].PosX, 3.25, 1e-6)
		T.near(out[2].PosZ, 7.75, 1e-6)
		T.eq(out[2].RotY, 270)
		T.eq(out[2].HasDoor, true)
		T.eq(out[2].HasCodeLock, true)
		T.eq(out[2].IsDoorOpen, true)
		T.eq(out[2].LinkedHbhfSensor, nil)

		T.eq(out[3].MountSurface, "Wall")
		T.eq(out[3].LinkedHbhfSensor, true)
		T.eq(out[3].HasDoor, nil)
	end)

	T.test("coordinates quantise to 0.25 studs, rotation to 15 degrees", function()
		local ok, out =
			S.DeserializeBase(S.SerializeBase({ block({ PosX = 1.13, PosY = 2.37, PosZ = -0.12, RotY = 37 }) }))
		T.truthy(ok, tostring(out))
		T.near(out[1].PosX, 1.25, 1e-6)
		T.near(out[1].PosY, 2.25, 1e-6)
		T.near(out[1].PosZ, 0, 1e-6)
		T.eq(out[1].RotY, 30)
	end)

	T.test("positions are stored relative to the origin CFrame", function()
		local origin = CFrame.new(100, 0, -50) * CFrame.Angles(0, math.rad(90), 0)
		local blocks = { block({ PosX = 104, PosY = 1, PosZ = -48, RotY = 45 }) }
		local ok, out = S.DeserializeBase(S.SerializeBase(blocks, origin), origin)
		T.truthy(ok, tostring(out))
		T.near(out[1].PosX, 104, 1e-3)
		T.near(out[1].PosZ, -48, 1e-3)
		T.eq(out[1].RotY, 45)
	end)

	T.test("Hp 0 decodes as max Hp; non-upgradeable pieces are forced to wood", function()
		local ok, out = S.DeserializeBase(S.SerializeBase({
			block({ PieceType = "wall", Tier = "stone", Hp = 0 }),
			block({ PieceType = "storage_box", Tier = "metal", Hp = 10 }),
		}))
		T.truthy(ok, tostring(out))
		local wallCfg = BuildingConfig.Pieces.wall
		T.eq(out[1].Hp, math.floor(wallCfg.BaseHp * BuildingConfig.Tiers.stone.HpMultiplier + 0.5))
		T.eq(out[2].Tier, "wood")
		T.truthy(type(out[2].Storage) == "table", "storage table for container")
	end)

	T.test("legacy aliases and invalid blocks", function()
		local ok, out = S.DeserializeBase(S.SerializeBase({
			block({ PieceType = "TriangleFoundation" }),
			block({ PieceType = "no_such_piece" }),
			block({ PosX = 0 / 0 }),
			"garbage",
		}))
		T.truthy(ok, tostring(out))
		T.eq(#out, 1)
		T.eq(out[1].PieceType, "triangle_foundation")
	end)

	T.test("corrupted buffers are rejected", function()
		local buf = S.PackBuffer({ block({}) })
		local flipped = buffer.create(buffer.len(buf))
		buffer.copy(flipped, 0, buf)
		buffer.writeu8(flipped, S.HEADER_SIZE, bit32.bxor(buffer.readu8(flipped, S.HEADER_SIZE), 0xFF))
		local ok, err = S.UnpackBuffer(flipped)
		T.falsy(ok)
		T.truthy(string.find(err, "CRC32", 1, true), err)

		local badVersion = buffer.create(buffer.len(buf))
		buffer.copy(badVersion, 0, buf)
		buffer.writeu8(badVersion, 0, 99)
		T.falsy((S.UnpackBuffer(badVersion)))

		T.falsy((S.UnpackBuffer(buffer.create(3))))
		T.falsy((S.DeserializeBase("")))
	end)

	T.test("block count is capped at MaxPiecesPerBase", function()
		local many = {}
		for i = 1, S.MAX_BLOCKS + 5 do
			many[i] = block({ PosX = i })
		end
		local buf = S.PackBuffer(many)
		T.eq(buffer.readu16(buf, 1), S.MAX_BLOCKS)
		T.eq(buffer.len(buf), S.HEADER_SIZE + S.MAX_BLOCKS * S.BLOCK_STRIDE)
	end)
end
