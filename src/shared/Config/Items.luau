--!strict
--[[
	Items — ค่าชั่วคราว (PLACEHOLDER) สำหรับกระเป๋า ไอเทม และตารางดรอป (docs/BALANCE.md §4, §6)

	- ทุกตัวเลขปรับได้ในไฟล์นี้โดยไม่ต้องแก้โค้ด logic
	- น้ำหนักสูงสุดของกระเป๋าส่วนตัวใช้ maxWeight จาก StatsService:GetDerivedStats
	- กระเป๋าตีบวกไม่จำกัดช่อง/น้ำหนัก (LOCKED ใน AGENT §2.4)
	- ห้ามสลับลำดับรายการเดิมใน LOOT_TABLES (หน้าเว็บอ้างอิงตาม index) — รายการใหม่ให้ต่อท้ายเท่านั้น
]]

export type ItemRarity = "Common" | "Rare" | "MiniBoss"
export type ItemCategory = "Material" | "Enchant"

export type ItemDef = {
	id: string,
	name: string,
	rarity: ItemRarity,
	category: ItemCategory,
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
	{ itemId = "enchant_stone", chance = 0.03, count = 1 },
}

local Items = {
	CHARACTER_INVENTORY_SLOTS = 50,
	FAMILY_INVENTORY_SLOTS = 50, -- PLACEHOLDER
	FAMILY_INVENTORY_MAX_WEIGHT = 500, -- PLACEHOLDER (LT)

	DEFINITIONS = {
		monster_hide = {
			id = "monster_hide",
			name = "หนังมอนสเตอร์",
			rarity = "Common",
			category = "Material",
			weight = 1,
			maxStack = 100,
		},
		sharp_fang = {
			id = "sharp_fang",
			name = "เขี้ยวคม",
			rarity = "Rare",
			category = "Material",
			weight = 2,
			maxStack = 100,
		},
		guardian_core = {
			id = "guardian_core",
			name = "แกนผู้พิทักษ์",
			rarity = "MiniBoss",
			category = "Material",
			weight = 10,
			maxStack = 100,
		},
		enchant_stone = {
			id = "enchant_stone",
			name = "หินตีบวก",
			rarity = "Rare",
			category = "Enchant",
			weight = 1,
			maxStack = 100,
		},
	} :: { [string]: ItemDef },

	-- สุ่มแต่ละรายการแยกกัน ไม่มี pity (ต่อท้ายเท่านั้น ห้ามสลับลำดับเดิม)
	LOOT_TABLES = {
		Melee = NORMAL_DROPS,
		Ranged = NORMAL_DROPS,
		Support = NORMAL_DROPS,
		MiniBoss = {
			{ itemId = "monster_hide", chance = 1.00, count = 5 },
			{ itemId = "sharp_fang", chance = 0.50, count = 1 },
			{ itemId = "guardian_core", chance = 0.30, count = 1 },
			{ itemId = "enchant_stone", chance = 0.50, count = 2 },
		},
	} :: { [string]: { LootEntry } },
}

return Items
