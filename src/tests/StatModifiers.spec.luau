--!strict
local Balance = require("../shared/Config/Balance")
local StatModifiersModule = require("../shared/Util/StatModifiers")

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
end

local suite = {}

function suite.run()
	local mods = StatModifiersModule.new({
		moveSpeed = {
			min = Balance.Movement.MOVE_SPEED_MIN,
			max = Balance.Movement.MOVE_SPEED_MAX,
		},
		maxHp = { min = 1 },
		maxMp = { min = 1 },
		maxStamina = { min = 1 },
		maxWeight = { min = 1 },
	})

	-- ไม่มี modifier → คืน base ตรง ๆ
	check(mods:Evaluate("moveSpeed", Balance.Movement.WALK_SPEED, 0) == 16)
	check(mods:Evaluate("moveSpeed", Balance.Movement.SPRINT_SPEED, 0) == 24)

	-- สูตร: (base + sum(add)) * product(mul)
	mods:Add({ id = "food_spd", stat = "moveSpeed", kind = "add", value = 2 })
	mods:Add({ id = "potion_spd", stat = "moveSpeed", kind = "mul", value = 1.25 })
	-- (16 + 2) * 1.25 = 22.5
	check(mods:Evaluate("moveSpeed", 16, 0) == 22.5)
	-- (24 + 2) * 1.25 = 32.5 -> clamp ที่ MOVE_SPEED_MAX = 32
	check(mods:Evaluate("moveSpeed", 24, 0) == 32)

	-- เพิ่มซ้ำด้วย id เดิม = แทนที่ของเดิม ไม่ซ้อน
	mods:Add({ id = "potion_spd", stat = "moveSpeed", kind = "mul", value = 1.1 })
	-- (16 + 2) * 1.1 = 19.8
	check(math.abs(mods:Evaluate("moveSpeed", 16, 0) - 19.8) < 1e-9)

	-- ลบ modifier
	local removed, removedStat = mods:Remove("food_spd")
	check(removed and removedStat == "moveSpeed")
	check(not mods:Remove("food_spd"))
	-- 16 * 1.1 = 17.6
	check(math.abs(mods:Evaluate("moveSpeed", 16, 0) - 17.6) < 1e-9)

	-- เพดานต่ำสุด (MOVE_SPEED_MIN = 8)
	mods:Add({ id = "slow", stat = "moveSpeed", kind = "mul", value = 0.2 })
	-- 16 * 1.1 * 0.2 = 3.52 -> clamp ที่ 8
	check(mods:Evaluate("moveSpeed", 16, 0) == 8)

	-- หมดอายุตาม expiresAt (expiresAt <= now = หมดอายุ)
	mods:Clear()
	mods:Add({ id = "temp_buff", stat = "moveSpeed", kind = "mul", value = 1.25, expiresAt = 10 })
	check(mods:Evaluate("moveSpeed", 24, 9.9) == 30)
	check(mods:Evaluate("moveSpeed", 24, 10.0) == 24)

	local expired = mods:PruneExpired(10.0)
	check(#expired == 1 and expired[1] == "moveSpeed")
	check(mods:Get("temp_buff") == nil)
	check(#mods:PruneExpired(11.0) == 0)

	-- รองรับ stat อื่นด้วย: maxHp, maxMp, maxStamina, maxWeight
	mods:Add({ id = "hp_food", stat = "maxHp", kind = "add", value = 200 })
	mods:Add({ id = "hp_aura", stat = "maxHp", kind = "mul", value = 1.1 })
	check(math.abs(mods:Evaluate("maxHp", 1000, 0) - 1320) < 1e-9)

	mods:Add({ id = "mp_buff", stat = "maxMp", kind = "add", value = 100 })
	check(mods:Evaluate("maxMp", 300, 0) == 400)

	mods:Add({ id = "stam_buff", stat = "maxStamina", kind = "add", value = 150 })
	check(mods:Evaluate("maxStamina", 1020, 0) == 1170)

	mods:Add({ id = "weight_buff", stat = "maxWeight", kind = "add", value = 250 })
	check(mods:Evaluate("maxWeight", 515, 0) == 765)

	-- แทนที่ id เดิมข้าม stat → คืน stat เดิมให้ผู้เรียก recalculate ได้ถูก
	local prevStat = mods:Add({ id = "hp_food", stat = "maxMp", kind = "add", value = 50 })
	check(prevStat == "maxHp")
	check(math.abs(mods:Evaluate("maxHp", 1000, 0) - 1100) < 1e-9)
	check(mods:Evaluate("maxMp", 300, 0) == 450)

	-- input ผิดต้อง error
	check(not pcall(function()
		mods:Add({ id = "", stat = "moveSpeed", kind = "add", value = 1 })
	end))
	check(not pcall(function()
		mods:Add({ id = "bad_kind", stat = "moveSpeed", kind = "set" :: any, value = 1 })
	end))
	check(not pcall(function()
		mods:Add({ id = "nan_val", stat = "moveSpeed", kind = "add", value = 0 / 0 })
	end))
end

return suite
