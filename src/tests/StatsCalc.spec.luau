--!strict
local Balance = require("../shared/Config/Balance")
local StatsCalc = require("../shared/Util/StatsCalc").new(Balance)

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
end

local suite = {}

function suite.run()
	-- Lv.1 + secondary Lv.1 ทุกตัว: primary + bonus ของ Lv.1
	local derived = StatsCalc:Compute(1, { health = 1, breath = 1, strength = 1 })
	check(derived.hpBase == 1000 and derived.bonusHp == 35 and derived.maxHp == 1035)
	check(derived.mpBase == 300 and derived.bonusMp == 10 and derived.maxMp == 310)
	check(derived.staminaBase == 1000 and derived.bonusStamina == 20 and derived.maxStamina == 1020)
	check(derived.bonusWeight == 15 and derived.maxWeight == 515)

	-- Lv.70 ไม่มีค่าเสริมเพิ่ม (secondary Lv.1)
	derived = StatsCalc:Compute(70, { health = 1, breath = 1, strength = 1 })
	check(derived.hpBase == 5485 and derived.mpBase == 1680 and derived.staminaBase == 1690)

	-- Lv.70 + secondary Lv.50: HP 7,235 / MP 2,180 / Stamina 2,690 / Weight 1,250 LT
	derived = StatsCalc:Compute(70, { health = 50, breath = 50, strength = 50 })
	check(derived.bonusHp == 1750 and derived.maxHp == 7235)
	check(derived.bonusMp == 500 and derived.maxMp == 2180)
	check(derived.bonusStamina == 1000 and derived.maxStamina == 2690)
	check(derived.bonusWeight == 750 and derived.maxWeight == 1250)

	-- Health Lv.30 → +1,050 HP / +300 MP (35/10 ต่อเลเวล)
	derived = StatsCalc:Compute(1, { health = 30, breath = 30, strength = 30 })
	check(derived.bonusHp == 1050 and derived.bonusMp == 300)
	check(derived.bonusStamina == 600 and derived.bonusWeight == 450)

	-- input ผิดต้อง error
	check(not pcall(function()
		StatsCalc:Compute(0, { health = 1, breath = 1, strength = 1 })
	end))
	check(not pcall(function()
		StatsCalc:Compute(1, { health = 51, breath = 1, strength = 1 })
	end))
end

return suite
