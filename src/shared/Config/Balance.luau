--!strict
--[[
	Balance — ตำแหน่งเดียวสำหรับตัวเลขสมดุลเกมฝั่ง Shared (AGENT.md §1 ข้อ 6)

	ทุกค่าที่ใส่ที่นี่ต้องตรงกับ docs/BALANCE.md ใน commit เดียวกัน
	ค่า TBD ห้ามเดาเอง — ให้ถามก่อนแล้วค่อยเติมพร้อมอัปเดต BALANCE.md
]]

-- Progression (docs/BALANCE.md §1)
local MAX_LEVEL = 70 -- เมืองแรก 1–20, เมืองที่ 2–6 เมืองละ 10 เลเวล (21–70)
local FIRST_CITY_MAX_LEVEL = 20

-- EXP (docs/BALANCE.md §1.2)
local EXP_MONSTER_COEFFICIENT = 10
local EXP_MONSTER_EXPONENT = 1.2
local KILLS_PER_LEVEL = 15

-- EXP ที่มอนสเตอร์เลเวล `level` (มอนสเตอร์ปกติ) ให้เมื่อฆ่า 1 ตัว
local function expFromMonster(level: number): number
	return math.floor(EXP_MONSTER_COEFFICIENT * level ^ EXP_MONSTER_EXPONENT + 0.5)
end

-- EXP ที่ต้องใช้เลื่อนจากเลเวล `level` ไปเลเวลถัดไป
local function expToNext(level: number): number
	return KILLS_PER_LEVEL * expFromMonster(level)
end

-- Primary Stats (docs/BALANCE.md §2.1.1)
local HP_BASE = 1000
local HP_GROWTH = 65
local MP_BASE = 300
local MP_GROWTH = 20
local STAMINA_BASE = 1000
local STAMINA_GROWTH = 10

-- ค่าที่เลเวล `level` (Lv.1 = base) — ยังไม่รวมโบนัสจาก secondary stats
local function primaryStatsAtLevel(level: number)
	local steps = level - 1
	return {
		hp = HP_BASE + HP_GROWTH * steps,
		mp = MP_BASE + MP_GROWTH * steps,
		stamina = STAMINA_BASE + STAMINA_GROWTH * steps,
	}
end

-- Secondary Stats (docs/BALANCE.md §2.1.2–§2.1.3) — อัปจากกิจกรรม ไม่ได้มาจากเลเวลอัป
local SECONDARY_STAT_BASE = 1
local SECONDARY_STAT_MAX_LEVEL = 50
local HEALTH_TO_MAX_HP = 35
local HEALTH_TO_MAX_MP = 10
local BREATH_TO_MAX_STAMINA = 20
local STRENGTH_TO_MAX_WEIGHT = 15
local BASE_WEIGHT = 500 -- LT — น้ำหนักเริ่มต้นก่อนบวก Strength และของจาก Dev Shop

local function bonusMaxHp(healthLevel: number): number
	return healthLevel * HEALTH_TO_MAX_HP
end

local function bonusMaxMp(healthLevel: number): number
	return healthLevel * HEALTH_TO_MAX_MP
end

local function bonusMaxStamina(breathLevel: number): number
	return breathLevel * BREATH_TO_MAX_STAMINA
end

local function bonusMaxWeight(strengthLevel: number): number
	return strengthLevel * STRENGTH_TO_MAX_WEIGHT
end

-- Combat Stat Conversion (docs/BALANCE.md §2.1.3)
local CRIT_RATE_CAP = 80
local CRIT_SCORE_DIVISOR = 250
local HIT_CHANCE_BASE = 85
local HIT_CHANCE_PER_DIFF = 0.25
local HIT_CHANCE_MIN = 50
local HIT_CHANCE_MAX = 100

local function critRate(critScore: number): number
	return math.min(CRIT_RATE_CAP, math.max(0, critScore) / (math.max(0, critScore) + CRIT_SCORE_DIVISOR) * 100)
end

local function hitChance(accuracy: number, evasion: number): number
	return math.clamp(HIT_CHANCE_BASE + (accuracy - evasion) * HIT_CHANCE_PER_DIFF, HIT_CHANCE_MIN, HIT_CHANCE_MAX)
end

-- Stamina System (docs/BALANCE.md §2.1.4)
local STAMINA_REGEN_IDLE_PER_SECOND = 120 -- ยืนนิ่ง / เดินปกติ
local STAMINA_REGEN_ATTACKING_PER_SECOND = 40 -- ขณะออกท่าโจมตีปกติ
local STAMINA_REGEN_DELAY_SECONDS = 0.8 -- หลังหยุดวิ่ง / หยุดใช้สกิลเคลื่อนที่
local EXHAUSTED_RECOVERY_THRESHOLD_PCT = 20 -- ต้องฟื้นเกิน % ของ Max Stamina ก่อนวิ่ง/แดชได้อีก
local STAMINA_COST_SPRINT_PER_SECOND = 65
local STAMINA_COST_DODGE = 150
local STAMINA_COST_MOBILITY_SKILL_MIN = 100
local STAMINA_COST_MOBILITY_SKILL_MAX = 250

-- Movement (docs/BALANCE.md §2.1.5) — ค่าเริ่มต้นที่ผู้ใช้อนุมัติ ปรับได้
local WALK_SPEED = 16 -- ค่ามาตรฐาน Roblox
local SPRINT_SPEED = 24 -- ×1.5
local CROUCH_SPEED = 8 -- ความเร็วนั่งย่อ (ผ่านระบบ modifier/เพดานเดิม)
local MOVE_SPEED_MIN = 8
local MOVE_SPEED_MAX = 32 -- เพดานหลังบัฟ (กันบัฟซ้อนจนเร็วกว่าม้า)
local DODGE_DISTANCE = 5 -- studs (~1 ช่วงลำตัวคน)
local DODGE_DURATION = 0.25 -- วินาที

-- Base Character Stats (docs/BALANCE.md §2.1.6) — ค่าต่อสู้พื้นฐานเป็น PLACEHOLDER ปรับได้
local BASE_AP = 25
local BASE_DP = 10
local BASE_ACCURACY = 60
local BASE_EVASION = 0
local BASE_CRIT_SCORE = 25
local BASE_CRIT_DAMAGE_BONUS = 0
local BASIC_ATTACK_RANGE = 10
local BASIC_ATTACK_COOLDOWN = 0.6
local BASE_KARMA = 0
local SKILL_POINTS_PER_LEVEL = 0 -- PLACEHOLDER ผู้ใช้จะกำหนดเลขเองภายหลัง

-- Combat (docs/BALANCE.md §2.2)
local TARGET_DP_MITIGATION = 0.65
local BASE_DAMAGE_MIN = 1
local CRIT_MULTIPLIER_BASE = 1.5
local DAMAGE_CAP_EXCESS_FACTOR = 0.3
local BASIC_ATTACK_MULTIPLIER = 1.0
local COMBAT_EXIT_SECONDS = 8

local function gearScore(ap: number, dp: number): number
	return ap + dp
end

-- Effective AP หลังหัก Damage Cap (ZoneCap) แบบ diminishing returns
local function effectiveAp(ap: number, zoneCap: number): number
	if ap <= zoneCap then
		return ap
	end
	return zoneCap + (ap - zoneCap) * DAMAGE_CAP_EXCESS_FACTOR
end

-- Base Damage: ใช้ effectiveAp (ผ่าน Damage Cap แล้ว) เป็น AP
local function baseDamage(effectiveApValue: number, targetDp: number, skillMultiplier: number): number
	return math.max(BASE_DAMAGE_MIN, effectiveApValue - targetDp * TARGET_DP_MITIGATION) * skillMultiplier
end

local function critMultiplier(bonusCritDamage: number): number
	return CRIT_MULTIPLIER_BASE + bonusCritDamage
end

-- Networking / Remote (docs/BALANCE.md §12) — ค่า operational ของ core v1 (คำนวณโดย Agent — ปรับได้)
-- Rate limit เป็น token bucket ต่อผู้เล่นต่อ remote: capacity = จำนวน token สูงสุด, refillPerSecond = เติมต่อวินาที
local NET_SNAPSHOT_INTERVAL_SECONDS = 0.1 -- StatsSnapshot สูงสุด 10 ครั้ง/วินาที และส่งเฉพาะเมื่อค่าเปลี่ยน
local RATE_LIMIT_SPRINT_INTENT = { capacity = 10, refillPerSecond = 5 }
local RATE_LIMIT_CROUCH_INTENT = { capacity = 10, refillPerSecond = 5 }
local RATE_LIMIT_DODGE_INTENT = { capacity = 2, refillPerSecond = 1 }
local RATE_LIMIT_BASIC_ATTACK_INTENT = { capacity = 4, refillPerSecond = 2 }
local RATE_LIMIT_RESPAWN_CHOOSE_INTENT = { capacity = 4, refillPerSecond = 1 }
local RATE_LIMIT_INVENTORY_MOVE_INTENT = { capacity = 6, refillPerSecond = 3 }
local RATE_LIMIT_INVENTORY_DISCARD_INTENT = { capacity = 4, refillPerSecond = 2 }
local RATE_LIMIT_INVENTORY_SPLIT_INTENT = { capacity = 6, refillPerSecond = 3 }
local RATE_LIMIT_INVENTORY_SORT_INTENT = { capacity = 4, refillPerSecond = 2 }

local Balance = {
	MAX_LEVEL = MAX_LEVEL,
	FIRST_CITY_MAX_LEVEL = FIRST_CITY_MAX_LEVEL,
	expFromMonster = expFromMonster,
	expToNext = expToNext,
	DEATH_EXP_LOSS_RATE = 0.01, -- PLACEHOLDER (docs/BALANCE.md §10)

	Stats = {
		PRIMARY = {
			HP_BASE = HP_BASE,
			HP_GROWTH = HP_GROWTH,
			MP_BASE = MP_BASE,
			MP_GROWTH = MP_GROWTH,
			STAMINA_BASE = STAMINA_BASE,
			STAMINA_GROWTH = STAMINA_GROWTH,
		},
		SECONDARY = {
			BASE = SECONDARY_STAT_BASE,
			MAX_LEVEL = SECONDARY_STAT_MAX_LEVEL,
			HEALTH_TO_MAX_HP = HEALTH_TO_MAX_HP,
			HEALTH_TO_MAX_MP = HEALTH_TO_MAX_MP,
			BREATH_TO_MAX_STAMINA = BREATH_TO_MAX_STAMINA,
			STRENGTH_TO_MAX_WEIGHT = STRENGTH_TO_MAX_WEIGHT,
			BASE_WEIGHT = BASE_WEIGHT,
		},
		primaryStatsAtLevel = primaryStatsAtLevel,
		bonusMaxHp = bonusMaxHp,
		bonusMaxMp = bonusMaxMp,
		bonusMaxStamina = bonusMaxStamina,
		bonusMaxWeight = bonusMaxWeight,
		CRIT_RATE_CAP = CRIT_RATE_CAP,
		CRIT_SCORE_DIVISOR = CRIT_SCORE_DIVISOR,
		HIT_CHANCE_BASE = HIT_CHANCE_BASE,
		HIT_CHANCE_PER_DIFF = HIT_CHANCE_PER_DIFF,
		HIT_CHANCE_MIN = HIT_CHANCE_MIN,
		HIT_CHANCE_MAX = HIT_CHANCE_MAX,
		critRate = critRate,
		hitChance = hitChance,
	},

	Stamina = {
		REGEN_IDLE_PER_SECOND = STAMINA_REGEN_IDLE_PER_SECOND,
		REGEN_ATTACKING_PER_SECOND = STAMINA_REGEN_ATTACKING_PER_SECOND,
		REGEN_DELAY_SECONDS = STAMINA_REGEN_DELAY_SECONDS,
		EXHAUSTED_RECOVERY_THRESHOLD_PCT = EXHAUSTED_RECOVERY_THRESHOLD_PCT,
		COST_SPRINT_PER_SECOND = STAMINA_COST_SPRINT_PER_SECOND,
		COST_DODGE = STAMINA_COST_DODGE,
		COST_MOBILITY_SKILL_MIN = STAMINA_COST_MOBILITY_SKILL_MIN,
		COST_MOBILITY_SKILL_MAX = STAMINA_COST_MOBILITY_SKILL_MAX,
	},

	Movement = {
		WALK_SPEED = WALK_SPEED,
		SPRINT_SPEED = SPRINT_SPEED,
		CROUCH_SPEED = CROUCH_SPEED,
		MOVE_SPEED_MIN = MOVE_SPEED_MIN,
		MOVE_SPEED_MAX = MOVE_SPEED_MAX,
		DODGE_DISTANCE = DODGE_DISTANCE,
		DODGE_DURATION = DODGE_DURATION,
	},

	-- ค่าพื้นฐานตัวละครรวมศูนย์ (ค่าต่อสู้เป็น PLACEHOLDER จนกว่าจะมีระบบอุปกรณ์/สกิล)
	Character = {
		BASE_HP = HP_BASE,
		BASE_MP = MP_BASE,
		BASE_STAMINA = STAMINA_BASE,
		BASE_WEIGHT = BASE_WEIGHT,
		BASE_MOVE_SPEED = WALK_SPEED,
		BASE_AP = BASE_AP,
		BASE_DP = BASE_DP,
		BASE_ACCURACY = BASE_ACCURACY,
		BASE_EVASION = BASE_EVASION,
		BASE_CRIT_SCORE = BASE_CRIT_SCORE,
		BASE_CRIT_DAMAGE_BONUS = BASE_CRIT_DAMAGE_BONUS,
		BASIC_ATTACK_RANGE = BASIC_ATTACK_RANGE,
		BASIC_ATTACK_COOLDOWN = BASIC_ATTACK_COOLDOWN,
		BASE_KARMA = BASE_KARMA,
		SKILL_POINTS_PER_LEVEL = SKILL_POINTS_PER_LEVEL,
	},

	Combat = {
		TARGET_DP_MITIGATION = TARGET_DP_MITIGATION,
		BASE_DAMAGE_MIN = BASE_DAMAGE_MIN,
		CRIT_MULTIPLIER_BASE = CRIT_MULTIPLIER_BASE,
		DAMAGE_CAP_EXCESS_FACTOR = DAMAGE_CAP_EXCESS_FACTOR,
		BASIC_ATTACK_MULTIPLIER = BASIC_ATTACK_MULTIPLIER,
		COMBAT_EXIT_SECONDS = COMBAT_EXIT_SECONDS,
		gearScore = gearScore,
		effectiveAp = effectiveAp,
		baseDamage = baseDamage,
		critMultiplier = critMultiplier,
	},

	Net = {
		SNAPSHOT_INTERVAL_SECONDS = NET_SNAPSHOT_INTERVAL_SECONDS,
		RATE_LIMITS = {
			SPRINT_INTENT = RATE_LIMIT_SPRINT_INTENT,
			CROUCH_INTENT = RATE_LIMIT_CROUCH_INTENT,
			DODGE_INTENT = RATE_LIMIT_DODGE_INTENT,
			BASIC_ATTACK_INTENT = RATE_LIMIT_BASIC_ATTACK_INTENT,
			RESPAWN_CHOOSE_INTENT = RATE_LIMIT_RESPAWN_CHOOSE_INTENT,
			INVENTORY_MOVE_INTENT = RATE_LIMIT_INVENTORY_MOVE_INTENT,
			INVENTORY_DISCARD_INTENT = RATE_LIMIT_INVENTORY_DISCARD_INTENT,
			INVENTORY_SPLIT_INTENT = RATE_LIMIT_INVENTORY_SPLIT_INTENT,
			INVENTORY_SORT_INTENT = RATE_LIMIT_INVENTORY_SORT_INTENT,
			EQUIP_INTENT = { capacity = 6, refillPerSecond = 3 },
			UNEQUIP_INTENT = { capacity = 6, refillPerSecond = 3 },
			SETTINGS_CLOSE_ON_HIT_INTENT = { capacity = 6, refillPerSecond = 3 },
		},
	},

	-- TBD: progression.expFalloffWhenMonsterLowerLevel
	-- TBD: stats.secondaryProgressRates (Health จากอาหาร / Breath จากระยะทาง / Strength จากน้ำหนัก×ระยะทาง)
	-- TBD: combat.zoneCapByZone (ZoneCap/AP ขั้นต่ำต่อโซน — ผู้ใช้จะกำหนดภายหลัง)
	-- TBD: combat.apBracketBonus
	-- TBD: combat.skillMultiplierBySkill
	-- TBD: combat.damageRounding
	-- TBD: stamina.mobilitySkillCostBySkill (ช่วง 100–250 ตามระยะทาง)
	-- TBD: economy.marketplaceFeePct
	-- TBD: inventory.characterSlots
	-- TBD: pets.tierRates
}

return Balance
