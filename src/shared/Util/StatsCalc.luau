--!strict
--[[
	StatsCalc — รวมค่าสถานะจากเลเวลหลัก + ค่าเสริม (docs/BALANCE.md §2.1)

	Pure logic: รับ Balance เป็น dependency, ไม่พึ่ง Roblox API
	ค่าสุดท้าย = primary ตามเลเวล + โบนัสจาก secondary level
]]

export type Secondary = {
	health: number,
	breath: number,
	strength: number,
}

export type Derived = {
	level: number,
	healthLevel: number,
	breathLevel: number,
	strengthLevel: number,
	hpBase: number,
	mpBase: number,
	staminaBase: number,
	bonusHp: number,
	bonusMp: number,
	bonusStamina: number,
	bonusWeight: number,
	maxHp: number,
	maxMp: number,
	maxStamina: number,
	maxWeight: number,
	ap: number,
	dp: number,
	accuracy: number,
	evasion: number,
	critScore: number,
	critDamageBonus: number,
}

export type StatsCalc = {
	Compute: (self: StatsCalc, level: number, secondary: Secondary) -> Derived,
}

local StatsCalc = {}
StatsCalc.__index = StatsCalc

local function isInteger(value: any): boolean
	return type(value) == "number" and value % 1 == 0
end

function StatsCalc.new(balance: any): StatsCalc
	local instance = setmetatable({}, StatsCalc)

	function instance:Compute(level: number, secondary: Secondary): Derived
		assert(isInteger(level) and level >= 1 and level <= balance.MAX_LEVEL, "StatsCalc.Compute: invalid level")

		local maxLevel = balance.Stats.SECONDARY.MAX_LEVEL
		for _, value in { secondary.health, secondary.breath, secondary.strength } do
			assert(
				isInteger(value) and value >= 1 and value <= maxLevel,
				"StatsCalc.Compute: secondary levels must be integers within 1..MAX_LEVEL"
			)
		end

		local primary = balance.Stats.primaryStatsAtLevel(level)
		local bonusHp = balance.Stats.bonusMaxHp(secondary.health)
		local bonusMp = balance.Stats.bonusMaxMp(secondary.health)
		local bonusStamina = balance.Stats.bonusMaxStamina(secondary.breath)
		local bonusWeight = balance.Stats.bonusMaxWeight(secondary.strength)

		return {
			level = level,
			healthLevel = secondary.health,
			breathLevel = secondary.breath,
			strengthLevel = secondary.strength,
			hpBase = primary.hp,
			mpBase = primary.mp,
			staminaBase = primary.stamina,
			bonusHp = bonusHp,
			bonusMp = bonusMp,
			bonusStamina = bonusStamina,
			bonusWeight = bonusWeight,
			maxHp = primary.hp + bonusHp,
			maxMp = primary.mp + bonusMp,
			maxStamina = primary.stamina + bonusStamina,
			maxWeight = balance.Stats.SECONDARY.BASE_WEIGHT + bonusWeight,
			ap = balance.Character.BASE_AP,
			dp = balance.Character.BASE_DP,
			accuracy = balance.Character.BASE_ACCURACY,
			evasion = balance.Character.BASE_EVASION,
			critScore = balance.Character.BASE_CRIT_SCORE,
			critDamageBonus = balance.Character.BASE_CRIT_DAMAGE_BONUS,
		}
	end

	return instance
end

return StatsCalc
