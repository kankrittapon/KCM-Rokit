--!strict
--[[
	World — ค่าชั่วคราว (PLACEHOLDER) สำหรับโหนดเขตปลอดภัย หมู่บ้าน และเวลารอเกิดใหม่ (docs/BALANCE.md)

	- โหนดเขตปลอดภัยไม่ใช่จุดเซฟ (ไม่ต้องปลดล็อก ไม่บันทึกใน PlayerData)
	- ทุกโหนดต้องห่างจากขอบโซนเกิดมอนสเตอร์ (Monsters.SPAWN_ZONES) อย่างน้อย MIN_MONSTER_ZONE_CLEARANCE studs
]]

export type NodeKind = "SafeZone" | "Village"

export type WorldNode = {
	id: string,
	name: string,
	kind: NodeKind,
	center: { number },
	radius: number,
}

local Config = require("./GameConfig")

local World = {
	START_NODE_ID = "coastal_capital",

	-- เวลารอเกิดใหม่และช่วงไม่โดนดาเมจ (PLACEHOLDER — ปรับได้โดยไม่แก้โค้ด)
	RESPAWN_WAIT_DEATH_POINT = Config.RESPAWN_WAIT_DEATH_POINT,
	RESPAWN_WAIT_SAFE_ZONE = Config.RESPAWN_WAIT_SAFE_ZONE,
	RESPAWN_WAIT_VILLAGE = Config.RESPAWN_WAIT_VILLAGE,
	RESPAWN_AUTO_TIMEOUT = Config.RESPAWN_AUTO_TIMEOUT,
	SPAWN_INVULNERABLE_SECONDS = Config.SPAWN_INVULNERABLE_SECONDS,

	-- ความถี่บันทึกตำแหน่งยืนบนพื้นล่าสุดฝั่ง Server และระยะห่างขั้นต่ำจากโซนมอน
	GROUND_TRACK_INTERVAL_SECONDS = 0.25,
	MIN_MONSTER_ZONE_CLEARANCE = 10,

	-- วางรอบโซนมอนทดสอบ starter_test_zone ({ 0, 3, -60 }, radius 18) โดยห่างขอบโซนมอน ≥ 10 studs
	NODES = {
		{
			id = "coastal_capital",
			name = "เมืองหลวงริมทะเล",
			kind = "Village",
			center = { 0, 3, 20 },
			radius = 24,
		},
		{
			id = "north_fishing_village",
			name = "หมู่บ้านชาวประมงเหนือ",
			kind = "Village",
			center = { 0, 3, -140 },
			radius = 22,
		},
		{
			id = "east_outpost",
			name = "เขตปลอดภัยตะวันออก",
			kind = "SafeZone",
			center = { 65, 3, -60 },
			radius = 16,
		},
		{
			id = "west_outpost",
			name = "เขตปลอดภัยตะวันตก",
			kind = "SafeZone",
			center = { -65, 3, -60 },
			radius = 16,
		},
	} :: { WorldNode },
}

return World
