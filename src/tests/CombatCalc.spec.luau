--!strict
local Balance = require("../shared/Config/Balance")
local CombatCalc = require("../shared/Util/CombatCalc").new(Balance)

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
end

local suite = {}

function suite.run()
	-- Gear Score
	check(CombatCalc:GearScore(100, 50) == 150)

	-- Base Damage: max(1, AP - DP×0.65) × SkillMultiplier
	local result = CombatCalc:ComputeDamage(300, 100, 1.5)
	check(result.effectiveAp == 300 and result.damage == 352.5)

	-- Damage Cap (ZoneCap): AP 300, Cap 200 → EffectiveAP 230
	result = CombatCalc:ComputeDamage(300, 100, 1.5, 200)
	check(result.effectiveAp == 230 and result.damage == 247.5)

	-- AP <= ZoneCap ไม่ถูกหัก
	result = CombatCalc:ComputeDamage(150, 100, 1.0, 200)
	check(result.effectiveAp == 150 and result.damage == 85)

	-- ดาเมจขั้นต่ำ = 1 × SkillMultiplier
	result = CombatCalc:ComputeDamage(10, 100, 2)
	check(result.damage == 2)

	-- Crit Rate: CritScore 250 → 50%, 1000 → cap 80%
	check(Balance.Stats.critRate(250) == 50)
	check(Balance.Stats.critRate(1000) == 80)

	-- Hit Chance: base 85, clamp 50–100
	check(Balance.Stats.hitChance(100, 100) == 85)
	check(Balance.Stats.hitChance(200, 100) == 100)
	check(Balance.Stats.hitChance(0, 1000) == 50)
	-- Accuracy พื้นฐาน 60: EVA 0 = 100%, EVA 20 = 95%
	check(Balance.Character.BASE_ACCURACY == 60)
	check(Balance.Stats.hitChance(60, 0) == 100)
	check(Balance.Stats.hitChance(60, 20) == 95)

	local attacker = {
		ap = 300,
		accuracy = 100,
		critScore = 250,
		bonusCritDamage = 0.25,
	}
	local target = { dp = 100, evasion = 100 }

	-- ตีโดน + ติดคริ: 247.5 × (1.5 + 0.25) = 433.125
	local attack = CombatCalc:ResolveAttack(attacker, target, {
		skillMultiplier = 1.5,
		zoneCap = 200,
		hitRoll = 85,
		critRoll = 50,
	})
	check(attack.hit and attack.crit)
	check(attack.effectiveAp == 230 and attack.hitChance == 85 and attack.critRate == 50)
	check(attack.damage == 433.125)

	-- ตีโดนไม่คริ
	attack = CombatCalc:ResolveAttack(attacker, target, {
		skillMultiplier = 1.5,
		zoneCap = 200,
		hitRoll = 0,
		critRoll = 51,
	})
	check(attack.hit and not attack.crit and attack.damage == 247.5)

	-- ตีพลาด → ดาเมจ 0
	attack = CombatCalc:ResolveAttack(attacker, target, {
		hitRoll = 86,
		critRoll = 0,
	})
	check(not attack.hit and not attack.crit and attack.damage == 0)

	-- CritScore 0 → ไม่ติดคริแม้ roll 0
	attacker.critScore = 0
	attack = CombatCalc:ResolveAttack(attacker, target, { hitRoll = 0, critRoll = 0 })
	check(attack.hit and not attack.crit)

	-- input ผิดต้อง error
	check(not pcall(function()
		CombatCalc:ComputeDamage(-1, 100, 1)
	end))
	check(not pcall(function()
		CombatCalc:ResolveAttack(attacker, target, { hitRoll = 101 })
	end))
end

return suite
