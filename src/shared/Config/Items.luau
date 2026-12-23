--!strict
--[[
	Items — ค่าชั่วคราว (PLACEHOLDER) สำหรับกระเป๋า ไอเทม และตารางดรอป (docs/BALANCE.md §4, §6)

	- ทุกตัวเลขปรับได้ในไฟล์นี้โดยไม่ต้องแก้โค้ด logic
	- น้ำหนักสูงสุดของกระเป๋าส่วนตัวใช้ maxWeight จาก StatsService:GetDerivedStats
	- กระเป๋าตีบวกไม่จำกัดช่อง/น้ำหนัก (LOCKED ใน AGENT §2.4)
	- ห้ามสลับลำดับรายการเดิมใน LOOT_TABLES (หน้าเว็บอ้างอิงตาม index) — รายการใหม่ให้ต่อท้ายเท่านั้น
]]

export type ItemRarity = "Common" | "Rare" | "MiniBoss"
export type ItemCategory = "Material" | "Enchant" | "Equipment" | "Gem" | "Artifact"
export type ItemStats = { ap: number?, dp: number?, accuracy: number?, evasion: number?, critScore: number? }

export type ItemDef = {
	id: string,
	name: string,
	rarity: ItemRarity,
	category: ItemCategory,
	weight: number, -- LT ต่อชิ้น
	maxStack: number,
	equipType: string?,
	stats: ItemStats?,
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
	{ itemId = "revive_stone", chance = 0.02, count = 1 },
}

local Items = {
	CHARACTER_INVENTORY_SLOTS = 50,
	FAMILY_INVENTORY_SLOTS = 50, -- PLACEHOLDER
	FAMILY_INVENTORY_MAX_WEIGHT = 500, -- PLACEHOLDER (LT)
	REVIVE_ITEM_COUNT = 1, -- PLACEHOLDER ต่อการเกิดจุดที่ตาย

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
		revive_stone = {
			id = "revive_stone",
			name = "หินคืนชีพ",
			rarity = "Rare",
			category = "Material",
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

-- PLACEHOLDER สำหรับทดสอบเท่านั้น ยังไม่กำหนดแหล่งที่มา
local function wearable(id: string, name: string, equipType: string, stats: ItemStats)
	Items.DEFINITIONS[id] = {
		id = id,
		name = name,
		category = if equipType == "Gem" then "Gem" elseif equipType == "Artifact" then "Artifact" else "Equipment",
		equipType = equipType,
		stats = stats,
		rarity = "Common",
		weight = 1,
		maxStack = 1,
	}
end

wearable("tide_blade", "ดาบผ่ากระแส", "MainWeapon", { ap = 2 })
wearable("reef_dagger", "กริชพรายปะการัง", "SubWeapon", { ap = 1 })
wearable("storm_spear", "ทวนปลุกวายุ", "AwakeningWeapon", { ap = 2 })
wearable("shell_helm", "หมวกเปลือกคลื่น", "Helmet", { dp = 1 })
wearable("reef_armor", "เกราะแนวผา", "Armor", { dp = 2 })
wearable("rope_gloves", "ถุงมือปมสมอ", "Gloves", { dp = 1 })
wearable("shore_boots", "รองเท้าย่ำฝั่ง", "Shoes", { dp = 1 })
wearable("pearl_necklace", "สร้อยมุกอรุณ", "Necklace", { ap = 1 })
wearable("sail_belt", "เข็มขัดผ้าใบเรือ", "Belt", { dp = 1 })
wearable("tide_ring", "แหวนเกลียวสมุทร", "Ring", { ap = 1 })
wearable("foam_earring", "ต่างหูฟองคลื่น", "Earring", { dp = 1 })
wearable("anchor_stone", "หินใจสมอ", "StatusStone", { dp = 1 })
wearable("mist_compass", "เข็มทิศฝ่าหมอก", "Artifact", { accuracy = 1, evasion = 1 })
wearable("ember_gem", "เจ็มสะเก็ดเพลิง", "Gem", { ap = 1 })
wearable("cliff_gem", "เจ็มแก่นผา", "Gem", { dp = 1 })
wearable("hawk_gem", "เจ็มตาเหยี่ยว", "Gem", { accuracy = 2 })
wearable("breeze_gem", "เจ็มพลิ้วลม", "Gem", { evasion = 2 })

return Items
