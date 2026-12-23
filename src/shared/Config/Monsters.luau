--!strict
--[[
	Monsters — ค่าชั่วคราว (PLACEHOLDER) สำหรับโครง Monster/Combat 4 Archetype (docs/BALANCE.md §3)

	- ปรับค่ามอนสเตอร์ใน GameConfig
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

local Config = require("./GameConfig")

local Monsters = {
	-- สูตร stat พื้นฐานต่อเลเวล L (ก่อนคูณ archetype): BASE + PER_LEVEL * (L - 1)
	STAT_CURVE = Config.MonsterStats,

	GLOBAL = {
		AGGRO_RANGE = Config.Monster.AGGRO_RANGE,
		LEASH_RANGE = Config.Monster.LEASH_RANGE,
		MAX_MONSTERS_PER_SERVER = Config.Monster.MAX_MONSTERS_PER_SERVER,
		AI_TICK_INTERVAL_SECONDS = 0.2,
		MOVE_SPEED = Config.Monster.MOVE_SPEED,
		RETURN_STOP_DISTANCE = 3,
		DEFAULT_ACCURACY = Config.Monster.DEFAULT_ACCURACY,
		DEFAULT_EVASION = Config.Monster.DEFAULT_EVASION,
		DEFAULT_CRIT_SCORE = Config.Monster.DEFAULT_CRIT_SCORE,
	},

	ARCHETYPES = {
		Melee = {
			hpMul = Config.Melee.hpMul,
			atkMul = Config.Melee.atkMul,
			defMul = Config.Melee.defMul,
			attackRange = Config.Melee.attackRange,
			attackCooldown = Config.Melee.attackCooldown,
			respawnSeconds = Config.Melee.respawnSeconds,
			expMultiplier = Config.Melee.expMultiplier,
			packMin = Config.Melee.packMin,
			packMax = Config.Melee.packMax,
			color = { 210, 65, 65 },
			size = { 4, 6, 4 },
		},
		Ranged = {
			hpMul = Config.Ranged.hpMul,
			atkMul = Config.Ranged.atkMul,
			defMul = Config.Ranged.defMul,
			attackRange = Config.Ranged.attackRange,
			preferredMinRange = Config.Ranged.preferredMinRange,
			attackCooldown = Config.Ranged.attackCooldown,
			respawnSeconds = Config.Ranged.respawnSeconds,
			expMultiplier = Config.Ranged.expMultiplier,
			packMin = Config.Ranged.packMin,
			packMax = Config.Ranged.packMax,
			color = { 65, 135, 225 },
			size = { 3.5, 5.5, 3.5 },
		},
		Support = {
			hpMul = Config.Support.hpMul,
			atkMul = Config.Support.atkMul,
			defMul = Config.Support.defMul,
			attackRange = Config.Support.attackRange,
			buffRadius = Config.Support.buffRadius,
			buffAtkMul = Config.Support.buffAtkMul,
			buffDuration = Config.Support.buffDuration,
			buffCooldown = Config.Support.buffCooldown,
			attackCooldown = Config.Support.attackCooldown,
			respawnSeconds = Config.Support.respawnSeconds,
			expMultiplier = Config.Support.expMultiplier,
			packMin = Config.Support.packMin,
			packMax = Config.Support.packMax,
			color = { 70, 195, 110 },
			size = { 3.5, 5.5, 3.5 },
		},
		MiniBoss = {
			hpMul = Config.MiniBoss.hpMul,
			atkMul = Config.MiniBoss.atkMul,
			defMul = Config.MiniBoss.defMul,
			attackRange = Config.MiniBoss.attackRange,
			attackCooldown = Config.MiniBoss.attackCooldown,
			respawnSeconds = Config.MiniBoss.respawnSeconds,
			expMultiplier = Config.MiniBoss.expMultiplier,
			packMin = Config.MiniBoss.packMin,
			packMax = Config.MiniBoss.packMax,
			maxPerZone = Config.MiniBoss.maxPerZone,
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
