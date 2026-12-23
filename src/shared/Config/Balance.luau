--!strict
-- สูตรและ API เดิมของเกม ปรับตัวเลขใน GameConfig (docs/BALANCE.md)
local Config = require("./GameConfig")

local primary = Config.Primary
local secondary = Config.Secondary
local combat = Config.Combat

local function expFromMonster(level: number): number
	return math.floor(Config.EXP_MONSTER_COEFFICIENT * level ^ Config.EXP_MONSTER_EXPONENT + 0.5)
end

local function expToNext(level: number): number
	return Config.KILLS_PER_LEVEL * expFromMonster(level)
end

-- StatsService คูณอัตราแล้วปัดลง เช่น 150 × 0.58 อาจเหลือ 86 แทน 87
-- ตรวจครั้งเดียวตอนโหลด ขยับขึ้นเฉพาะเมื่อการหารก่อนคูณทำให้เสียไปหนึ่งแต้ม
local function deathExpLossRate(percent: number): number
	local rate = percent / 100
	for level = 1, Config.MAX_LEVEL - 1 do
		local exp = expToNext(level)
		if math.floor(exp * rate) < math.floor(exp * percent / 100) then
			return rate * (1 + 2 ^ -52)
		end
	end
	return rate
end

local function primaryStatsAtLevel(level: number)
	local steps = level - 1
	return {
		hp = primary.HP_BASE + primary.HP_GROWTH * steps,
		mp = primary.MP_BASE + primary.MP_GROWTH * steps,
		stamina = primary.STAMINA_BASE + primary.STAMINA_GROWTH * steps,
	}
end

local function bonusMaxHp(healthLevel: number): number
	return healthLevel * secondary.HEALTH_TO_MAX_HP
end

local function bonusMaxMp(healthLevel: number): number
	return healthLevel * secondary.HEALTH_TO_MAX_MP
end

local function bonusMaxStamina(breathLevel: number): number
	return breathLevel * secondary.BREATH_TO_MAX_STAMINA
end

local function bonusMaxWeight(strengthLevel: number): number
	return strengthLevel * secondary.STRENGTH_TO_MAX_WEIGHT
end

local function critRate(critScore: number): number
	return math.min(
		combat.CRIT_RATE_CAP,
		math.max(0, critScore) / (math.max(0, critScore) + combat.CRIT_SCORE_DIVISOR) * 100
	)
end

local function hitChance(accuracy: number, evasion: number): number
	return math.clamp(
		combat.HIT_CHANCE_BASE + (accuracy - evasion) * combat.HIT_CHANCE_PER_DIFF,
		combat.HIT_CHANCE_MIN,
		combat.HIT_CHANCE_MAX
	)
end

local function gearScore(ap: number, dp: number): number
	return ap + dp
end

local function effectiveAp(ap: number, zoneCap: number): number
	if ap <= zoneCap then
		return ap
	end
	return zoneCap + (ap - zoneCap) * combat.DAMAGE_CAP_EXCESS_FACTOR
end

local function baseDamage(effectiveApValue: number, targetDp: number, skillMultiplier: number): number
	return math.max(combat.BASE_DAMAGE_MIN, effectiveApValue - targetDp * combat.TARGET_DP_MITIGATION) * skillMultiplier
end

local function critMultiplier(bonusCritDamage: number): number
	return combat.CRIT_MULTIPLIER_BASE + bonusCritDamage
end

local Balance = {
	MAX_LEVEL = Config.MAX_LEVEL,
	FIRST_CITY_MAX_LEVEL = Config.FIRST_CITY_MAX_LEVEL,
	expFromMonster = expFromMonster,
	expToNext = expToNext,
	DEATH_EXP_LOSS_RATE = deathExpLossRate(Config.DEATH_EXP_LOSS_PERCENT),

	Stats = {
		PRIMARY = primary,
		SECONDARY = secondary,
		primaryStatsAtLevel = primaryStatsAtLevel,
		bonusMaxHp = bonusMaxHp,
		bonusMaxMp = bonusMaxMp,
		bonusMaxStamina = bonusMaxStamina,
		bonusMaxWeight = bonusMaxWeight,
		CRIT_RATE_CAP = combat.CRIT_RATE_CAP,
		CRIT_SCORE_DIVISOR = combat.CRIT_SCORE_DIVISOR,
		HIT_CHANCE_BASE = combat.HIT_CHANCE_BASE,
		HIT_CHANCE_PER_DIFF = combat.HIT_CHANCE_PER_DIFF,
		HIT_CHANCE_MIN = combat.HIT_CHANCE_MIN,
		HIT_CHANCE_MAX = combat.HIT_CHANCE_MAX,
		critRate = critRate,
		hitChance = hitChance,
	},

	Stamina = Config.Stamina,

	Movement = Config.Movement,

	-- ค่าพื้นฐานตัวละครรวมศูนย์ (ค่าต่อสู้เป็น PLACEHOLDER จนกว่าจะมีระบบอุปกรณ์/สกิล)
	Character = {
		BASE_HP = primary.HP_BASE,
		BASE_MP = primary.MP_BASE,
		BASE_STAMINA = primary.STAMINA_BASE,
		BASE_WEIGHT = secondary.BASE_WEIGHT,
		BASE_MOVE_SPEED = Config.Movement.WALK_SPEED,
		BASE_AP = Config.Character.BASE_AP,
		BASE_DP = Config.Character.BASE_DP,
		BASE_ACCURACY = Config.Character.BASE_ACCURACY,
		BASE_EVASION = Config.Character.BASE_EVASION,
		BASE_CRIT_SCORE = Config.Character.BASE_CRIT_SCORE,
		BASE_CRIT_DAMAGE_BONUS = Config.Character.BASE_CRIT_DAMAGE_BONUS,
		BASIC_ATTACK_RANGE = Config.Character.BASIC_ATTACK_RANGE,
		BASIC_ATTACK_COOLDOWN = Config.Character.BASIC_ATTACK_COOLDOWN,
		BASE_KARMA = Config.Character.BASE_KARMA,
		SKILL_POINTS_PER_LEVEL = Config.Character.SKILL_POINTS_PER_LEVEL,
	},

	Combat = {
		TARGET_DP_MITIGATION = combat.TARGET_DP_MITIGATION,
		BASE_DAMAGE_MIN = combat.BASE_DAMAGE_MIN,
		CRIT_MULTIPLIER_BASE = combat.CRIT_MULTIPLIER_BASE,
		DAMAGE_CAP_EXCESS_FACTOR = combat.DAMAGE_CAP_EXCESS_FACTOR,
		BASIC_ATTACK_MULTIPLIER = combat.BASIC_ATTACK_MULTIPLIER,
		COMBAT_EXIT_SECONDS = combat.COMBAT_EXIT_SECONDS,
		gearScore = gearScore,
		effectiveAp = effectiveAp,
		baseDamage = baseDamage,
		critMultiplier = critMultiplier,
	},

	Net = {
		SNAPSHOT_INTERVAL_SECONDS = 0.1,
		RATE_LIMITS = {
			SPRINT_INTENT = { capacity = 10, refillPerSecond = 5 },
			CROUCH_INTENT = { capacity = 10, refillPerSecond = 5 },
			DODGE_INTENT = { capacity = 2, refillPerSecond = 1 },
			BASIC_ATTACK_INTENT = { capacity = 4, refillPerSecond = 2 },
			RESPAWN_CHOOSE_INTENT = { capacity = 4, refillPerSecond = 1 },
			INVENTORY_MOVE_INTENT = { capacity = 6, refillPerSecond = 3 },
			INVENTORY_DISCARD_INTENT = { capacity = 4, refillPerSecond = 2 },
			INVENTORY_SPLIT_INTENT = { capacity = 6, refillPerSecond = 3 },
			INVENTORY_SORT_INTENT = { capacity = 4, refillPerSecond = 2 },
			EQUIP_INTENT = { capacity = 6, refillPerSecond = 3 },
			UNEQUIP_INTENT = { capacity = 6, refillPerSecond = 3 },
			SETTINGS_CLOSE_ON_HIT_INTENT = { capacity = 6, refillPerSecond = 3 },
		},
	},
}

return Balance
