--!strict
--[[
	MonsterStats — คำนวณ stat และขนาดฝูงของมอนสเตอร์จาก Config/Monsters แบบบริสุทธิ์ (pure — test ด้วย Lune)
]]

export type ComputedMonsterStats = {
	level: number,
	archetype: string,
	maxHp: number,
	atk: number,
	def: number,
	expReward: number,
	attackRange: number,
	attackCooldown: number,
	respawnSeconds: number,
}

local MonsterStats = {}

function MonsterStats.Compute(monstersConfig: any, balance: any, archetype: string, level: number): ComputedMonsterStats
	assert(
		type(level) == "number" and level >= 1 and level % 1 == 0 and level <= balance.MAX_LEVEL,
		"MonsterStats.Compute: invalid level"
	)

	local arch = monstersConfig.ARCHETYPES[archetype]
	assert(arch ~= nil, "MonsterStats.Compute: unknown archetype '" .. tostring(archetype) .. "'")

	local curve = monstersConfig.STAT_CURVE
	local steps = level - 1

	local baseHp = curve.HP_BASE + curve.HP_PER_LEVEL * steps
	local baseAtk = curve.ATK_BASE + curve.ATK_PER_LEVEL * steps
	local baseDef = curve.DEF_BASE + curve.DEF_PER_LEVEL * steps

	return {
		level = level,
		archetype = archetype,
		maxHp = math.max(1, math.floor(baseHp * arch.hpMul + 0.5)),
		atk = math.max(1, baseAtk * arch.atkMul),
		def = math.max(0, baseDef * arch.defMul),
		expReward = math.max(1, math.floor(balance.expFromMonster(level) * arch.expMultiplier + 0.5)),
		attackRange = arch.attackRange,
		attackCooldown = arch.attackCooldown,
		respawnSeconds = arch.respawnSeconds,
	}
end

-- สุ่มขนาดฝูงใน [packMin, packMax] (รับ roll01 ใน [0, 1) สำหรับ test แบบ deterministic)
function MonsterStats.PickPackSize(monstersConfig: any, archetype: string, roll01: number?): number
	local arch = monstersConfig.ARCHETYPES[archetype]
	assert(arch ~= nil, "MonsterStats.PickPackSize: unknown archetype '" .. tostring(archetype) .. "'")

	local minSize = arch.packMin
	local maxSize = arch.packMax
	if maxSize <= minSize then
		return minSize
	end

	local r = if roll01 ~= nil then math.clamp(roll01, 0, 0.999999) else math.random()
	return minSize + math.floor(r * (maxSize - minSize + 1))
end

return MonsterStats
