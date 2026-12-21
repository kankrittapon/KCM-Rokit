--!strict
--[[
	Monsters — ค่าชั่วคราว (PLACEHOLDER) สำหรับโครง Monster/Combat 4 Archetype (docs/BALANCE.md §3)

	- ผู้ใช้สามารถปรับตัวเลขทุกตัวในไฟล์นี้ได้โดยไม่ต้องแก้โค้ด logic
	- ทุกค่าในไฟล์นี้มีสถานะ PLACEHOLDER ใน docs/BALANCE.md §3 (ยังไม่ใช่ค่า final LOCKED)
]]

export type ArchetypeName = "Melee" | "Ranged" | "Support" | "MiniBoss"

export type ArchetypeConfig = {
	hpMul: number,
	atkMul: number,
	defMul: number,
	attackRange: number,
	attackCooldown: number,
	respawnSeconds: number,
	expMultiplier: number,
	packMin: number,
	packMax: number,
	preferredMinRange: number?,
	buffRadius: number?,
	buffAtkMul: number?,
	buffDuration: number?,
	buffCooldown: number?,
	maxPerZone: number?,
	color: { number },
	size: { number },
}

export type SpawnZoneConfig = {
	zoneId: string,
	center: { number },
	radius: number,
	level: number,
	archetypes: { ArchetypeName },
}

local Monsters = {
	-- สูตร stat พื้นฐานต่อเลเวล L (ก่อนคูณ archetype): BASE + PER_LEVEL * (L - 1)
	STAT_CURVE = {
		HP_BASE = 120,
		HP_PER_LEVEL = 30,
		ATK_BASE = 12,
		ATK_PER_LEVEL = 3,
		DEF_BASE = 5,
		DEF_PER_LEVEL = 2,
	},

	GLOBAL = {
		AGGRO_RANGE = 40,
		LEASH_RANGE = 80,
		MAX_MONSTERS_PER_SERVER = 200,
		AI_TICK_INTERVAL_SECONDS = 0.2,
		MOVE_SPEED = 12,
		RETURN_STOP_DISTANCE = 3,
		DEFAULT_ACCURACY = 100,
		DEFAULT_EVASION = 0,
		DEFAULT_CRIT_SCORE = 0,
	},

	-- ค่าชั่วคราวสำหรับผู้เล่นขณะยังไม่มีระบบอุปกรณ์/สกิล (PLACEHOLDER)
	PLAYER_COMBAT = {
		BASIC_ATTACK_RANGE = 10,
		BASIC_ATTACK_COOLDOWN = 0.6,
		BASE_AP = 25,
		BASE_DP = 10,
		BASE_ACCURACY = 100,
		BASE_EVASION = 0,
		BASE_CRIT_SCORE = 25,
	},

	ARCHETYPES = {
		Melee = {
			hpMul = 1.0,
			atkMul = 1.0,
			defMul = 1.0,
			attackRange = 6,
			attackCooldown = 1.5,
			respawnSeconds = 15,
			expMultiplier = 1.0,
			packMin = 3,
			packMax = 5,
			color = { 210, 65, 65 },
			size = { 4, 6, 4 },
		},
		Ranged = {
			hpMul = 0.7,
			atkMul = 1.1,
			defMul = 0.6,
			attackRange = 30,
			preferredMinRange = 15,
			attackCooldown = 1.5,
			respawnSeconds = 15,
			expMultiplier = 1.0,
			packMin = 2,
			packMax = 3,
			color = { 65, 135, 225 },
			size = { 3.5, 5.5, 3.5 },
		},
		Support = {
			hpMul = 0.8,
			atkMul = 0.6,
			defMul = 0.8,
			attackRange = 20,
			buffRadius = 25,
			buffAtkMul = 1.2, -- ATK +20%
			buffDuration = 8,
			buffCooldown = 10,
			attackCooldown = 1.5,
			respawnSeconds = 15,
			expMultiplier = 1.0,
			packMin = 1,
			packMax = 2,
			color = { 70, 195, 110 },
			size = { 3.5, 5.5, 3.5 },
		},
		MiniBoss = {
			hpMul = 8.0,
			atkMul = 2.0,
			defMul = 1.5,
			attackRange = 8,
			attackCooldown = 2.0,
			respawnSeconds = 300,
			expMultiplier = 5.0,
			packMin = 1,
			packMax = 1,
			maxPerZone = 1,
			color = { 160, 60, 215 },
			size = { 6, 9, 6 },
		},
	} :: { [ArchetypeName]: ArchetypeConfig },

	-- โซนทดสอบใกล้จุดเกิดผู้เล่น (ระยะ > AGGRO_RANGE 40 เพื่อให้ผู้เล่นเกิดปลอดภัยก่อนเดินเข้าใกล้)
	SPAWN_ZONES = {
		{
			zoneId = "starter_test_zone",
			center = { 0, 3, -60 },
			radius = 18,
			level = 1,
			archetypes = { "Melee", "Ranged", "Support", "MiniBoss" },
		},
	} :: { SpawnZoneConfig },
}

return Monsters
