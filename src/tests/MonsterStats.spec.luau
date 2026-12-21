--!strict
local Balance = require("../shared/Config/Balance")
local MonstersConfig = require("../shared/Config/Monsters")
local MonsterStats = require("../shared/Util/MonsterStats")

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
end

local function approx(a: number, b: number): boolean
	return math.abs(a - b) < 1e-6
end

local suite = {}

function suite.run()
	-- Lv.1 Melee: base HP 120, ATK 12, DEF 5, EXP = expFromMonster(1) = 10
	local melee1 = MonsterStats.Compute(MonstersConfig, Balance, "Melee", 1)
	check(melee1.maxHp == 120 and approx(melee1.atk, 12) and approx(melee1.def, 5))
	check(melee1.expReward == 10 and melee1.attackRange == 6 and melee1.respawnSeconds == 15)

	-- Lv.1 Ranged: HP 120*0.7=84, ATK 12*1.1=13.2, DEF 5*0.6=3
	local ranged1 = MonsterStats.Compute(MonstersConfig, Balance, "Ranged", 1)
	check(ranged1.maxHp == 84 and approx(ranged1.atk, 13.2) and approx(ranged1.def, 3))
	check(ranged1.attackRange == 30)

	-- Lv.1 Support: HP 120*0.8=96, ATK 12*0.6=7.2, DEF 5*0.8=4
	local support1 = MonsterStats.Compute(MonstersConfig, Balance, "Support", 1)
	check(support1.maxHp == 96 and approx(support1.atk, 7.2) and approx(support1.def, 4))

	-- Lv.1 MiniBoss: HP 120*8=960, ATK 12*2=24, DEF 5*1.5=7.5, EXP 10*5=50, respawn 300s
	local boss1 = MonsterStats.Compute(MonstersConfig, Balance, "MiniBoss", 1)
	check(boss1.maxHp == 960 and approx(boss1.atk, 24) and approx(boss1.def, 7.5))
	check(boss1.expReward == 50 and boss1.attackRange == 8 and boss1.attackCooldown == 2.0)
	check(boss1.respawnSeconds == 300)

	-- Lv.10 Melee: HP 120+270=390, ATK 12+27=39, DEF 5+18=23
	local melee10 = MonsterStats.Compute(MonstersConfig, Balance, "Melee", 10)
	check(melee10.maxHp == 390 and approx(melee10.atk, 39) and approx(melee10.def, 23))
	check(melee10.expReward == Balance.expFromMonster(10))

	-- Pack sizes อยู่ในช่วง config
	check(MonsterStats.PickPackSize(MonstersConfig, "Melee", 0) == 3)
	check(MonsterStats.PickPackSize(MonstersConfig, "Melee", 0.99) == 5)
	check(MonsterStats.PickPackSize(MonstersConfig, "Ranged", 0) == 2)
	check(MonsterStats.PickPackSize(MonstersConfig, "Ranged", 0.99) == 3)
	check(MonsterStats.PickPackSize(MonstersConfig, "Support", 0) == 1)
	check(MonsterStats.PickPackSize(MonstersConfig, "Support", 0.99) == 2)
	check(MonsterStats.PickPackSize(MonstersConfig, "MiniBoss", 0.5) == 1)

	-- input ผิดต้อง error
	check(not pcall(function()
		MonsterStats.Compute(MonstersConfig, Balance, "Unknown", 1)
	end))
	check(not pcall(function()
		MonsterStats.Compute(MonstersConfig, Balance, "Melee", 0)
	end))
end

return suite
