--!strict
--[[
	Items — ค่าชั่วคราว (PLACEHOLDER) สำหรับกระเป๋าตัวละคร ไอเทม และตารางดรอป (docs/BALANCE.md §4, §6)

	- ทุกตัวเลขปรับได้ในไฟล์นี้โดยไม่ต้องแก้โค้ด logic
	- น้ำหนักสูงสุดใช้ maxWeight จาก StatsService:GetDerivedStats (ไม่สร้างค่าใหม่)
]]

export type ItemRarity = "Common" | "Rare" | "MiniBoss"

export type ItemDef = {
	id: string,
	name: string,
	rarity: ItemRarity,
	weight: number, -- LT ต่อชิ้น
	maxStack: number,
}

export type LootEntry = {
	itemId: string,
	chance: number, -- 0..1 (เช่น 0.60 = 60%)
	count: number,
}

local NORMAL_DROPS: { LootEntry } = {
	{ itemId = "monster_hide", chance = 0.60, count = 1 },
	{ itemId = "sharp_fang", chance = 0.05, count = 1 },
}

local Items = {
	CHARACTER_INVENTORY_SLOTS = 50,

	DEFINITIONS = {
		monster_hide = {
			id = "monster_hide",
			name = "หนังมอนสเตอร์",
			rarity = "Common",
			weight = 1,
			maxStack = 100,
		},
		sharp_fang = {
			id = "sharp_fang",
			name = "เขี้ยวคม",
			rarity = "Rare",
			weight = 2,
			maxStack = 100,
		},
		guardian_core = {
			id = "guardian_core",
			name = "แกนผู้พิทักษ์",
			rarity = "MiniBoss",
			weight = 10,
			maxStack = 100,
		},
	} :: { [string]: ItemDef },

	-- สุ่มแต่ละรายการแยกกัน ไม่มี pity
	LOOT_TABLES = {
		Melee = NORMAL_DROPS,
		Ranged = NORMAL_DROPS,
		Support = NORMAL_DROPS,
		MiniBoss = {
			{ itemId = "monster_hide", chance = 1.00, count = 5 },
			{ itemId = "sharp_fang", chance = 0.50, count = 1 },
			{ itemId = "guardian_core", chance = 0.30, count = 1 },
		},
	} :: { [string]: { LootEntry } },
}

return Items
