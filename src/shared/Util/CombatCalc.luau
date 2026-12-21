--!strict
--[[
	CombatCalc — สูตรต่อสู้แบบบริสุทธิ์ (docs/BALANCE.md §2.2)

	รับ Balance เป็น dependency เพื่อ test ด้วย Lune
	ทุกการคำนวณจริงต้องเกิดฝั่ง Server เท่านั้น (AGENT §1 ข้อ 1)
]]

export type AttackerStats = {
	ap: number,
	accuracy: number,
	critScore: number,
	bonusCritDamage: number?,
}

export type TargetStats = {
	dp: number,
	evasion: number,
}

export type AttackOptions = {
	skillMultiplier: number?,
	zoneCap: number?,
	hitRoll: number?, -- 0..100 (optional สำหรับ test)
	critRoll: number?, -- 0..100 (optional สำหรับ test)
}

export type DamageResult = {
	effectiveAp: number,
	damage: number,
}

export type AttackResult = {
	hit: boolean,
	crit: boolean,
	damage: number,
	effectiveAp: number,
	hitChance: number,
	critRate: number,
}

export type CombatCalc = {
	GearScore: (self: CombatCalc, ap: number, dp: number) -> number,
	ComputeDamage: (
		self: CombatCalc,
		ap: number,
		targetDp: number,
		skillMultiplier: number,
		zoneCap: number?
	) -> DamageResult,
	ResolveAttack: (
		self: CombatCalc,
		attacker: AttackerStats,
		target: TargetStats,
		options: AttackOptions?
	) -> AttackResult,
}

local CombatCalc = {}
CombatCalc.__index = CombatCalc

local function assertNonNegative(value: number, name: string)
	assert(type(value) == "number" and value >= 0, string.format("CombatCalc: %s must be >= 0", name))
end

local function assertRoll(value: number, name: string)
	assert(
		type(value) == "number" and value >= 0 and value <= 100,
		string.format("CombatCalc: %s must be within 0..100", name)
	)
end

function CombatCalc.new(balance: any): CombatCalc
	local instance = setmetatable({}, CombatCalc)

	function instance:GearScore(ap: number, dp: number): number
		assertNonNegative(ap, "ap")
		assertNonNegative(dp, "dp")
		return balance.Combat.gearScore(ap, dp)
	end

	function instance:ComputeDamage(
		ap: number,
		targetDp: number,
		skillMultiplier: number,
		zoneCap: number?
	): DamageResult
		assertNonNegative(ap, "ap")
		assertNonNegative(targetDp, "targetDp")
		assertNonNegative(skillMultiplier, "skillMultiplier")

		if zoneCap ~= nil then
			assertNonNegative(zoneCap, "zoneCap")
		end

		local effectiveAp = if zoneCap ~= nil then balance.Combat.effectiveAp(ap, zoneCap) else ap
		return {
			effectiveAp = effectiveAp,
			damage = balance.Combat.baseDamage(effectiveAp, targetDp, skillMultiplier),
		}
	end

	function instance:ResolveAttack(attacker: AttackerStats, target: TargetStats, options: AttackOptions?): AttackResult
		assertNonNegative(attacker.ap, "attacker.ap")
		assertNonNegative(attacker.accuracy, "attacker.accuracy")
		assertNonNegative(attacker.critScore, "attacker.critScore")
		assertNonNegative(attacker.bonusCritDamage or 0, "attacker.bonusCritDamage")
		assertNonNegative(target.dp, "target.dp")
		assertNonNegative(target.evasion, "target.evasion")

		local resolvedOptions = options or {}
		local hitChance = balance.Stats.hitChance(attacker.accuracy, target.evasion)
		local critRate = balance.Stats.critRate(attacker.critScore)

		local hitRoll = resolvedOptions.hitRoll or (math.random() * 100)
		assertRoll(hitRoll, "hitRoll")

		local hit = hitRoll <= hitChance
		if not hit then
			return {
				hit = false,
				crit = false,
				damage = 0,
				effectiveAp = attacker.ap,
				hitChance = hitChance,
				critRate = critRate,
			}
		end

		local critRoll = resolvedOptions.critRoll or (math.random() * 100)
		assertRoll(critRoll, "critRoll")

		local crit = critRate > 0 and critRoll <= critRate
		local skillMultiplier = resolvedOptions.skillMultiplier or balance.Combat.BASIC_ATTACK_MULTIPLIER
		local damageResult = self:ComputeDamage(attacker.ap, target.dp, skillMultiplier, resolvedOptions.zoneCap)
		local damage = damageResult.damage

		if crit then
			damage *= balance.Combat.critMultiplier(attacker.bonusCritDamage or 0)
		end

		return {
			hit = true,
			crit = crit,
			damage = damage,
			effectiveAp = damageResult.effectiveAp,
			hitChance = hitChance,
			critRate = critRate,
		}
	end

	return instance
end

return CombatCalc
