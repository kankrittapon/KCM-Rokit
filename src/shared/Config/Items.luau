--!strict
--[[
	Items — ค่าชั่วคราว (PLACEHOLDER) สำหรับกระเป๋า ไอเทม และตารางดรอป (docs/BALANCE.md §4, §6)

	- ปรับน้ำหนัก โบนัส และโอกาสดรอปใน GameConfig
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

local Config = require("./GameConfig")

local NORMAL_DROPS: { LootEntry } = {
	{ itemId = "monster_hide", chance = Config.NormalDrop.monster_hide, count = 1 },
	{ itemId = "sharp_fang", chance = Config.NormalDrop.sharp_fang, count = 1 },
	{ itemId = "enchant_stone", chance = Config.NormalDrop.enchant_stone, count = 1 },
	{ itemId = "revive_stone", chance = Config.NormalDrop.revive_stone, count = 1 },
}

local Items = {
	CHARACTER_INVENTORY_SLOTS = Config.CHARACTER_INVENTORY_SLOTS,
	FAMILY_INVENTORY_SLOTS = Config.FAMILY_INVENTORY_SLOTS,
	FAMILY_INVENTORY_MAX_WEIGHT = Config.FAMILY_INVENTORY_MAX_WEIGHT,
	REVIVE_ITEM_COUNT = Config.REVIVE_ITEM_COUNT,

	DEFINITIONS = {
		monster_hide = {
			id = "monster_hide",
			name = "หนังมอนสเตอร์",
			rarity = "Common",
			category = "Material",
			weight = Config.Weight.monster_hide,
			maxStack = 100,
		},
		sharp_fang = {
			id = "sharp_fang",
			name = "เขี้ยวคม",
			rarity = "Rare",
			category = "Material",
			weight = Config.Weight.sharp_fang,
			maxStack = 100,
		},
		guardian_core = {
			id = "guardian_core",
			name = "แกนผู้พิทักษ์",
			rarity = "MiniBoss",
			category = "Material",
			weight = Config.Weight.guardian_core,
			maxStack = 100,
		},
		enchant_stone = {
			id = "enchant_stone",
			name = "หินตีบวก",
			rarity = "Rare",
			category = "Enchant",
			weight = Config.Weight.enchant_stone,
			maxStack = 100,
		},
		revive_stone = {
			id = "revive_stone",
			name = "หินคืนชีพ",
			rarity = "Rare",
			category = "Material",
			weight = Config.Weight.revive_stone,
			maxStack = 100,
		},
	} :: { [string]: ItemDef },

	-- สุ่มแต่ละรายการแยกกัน ไม่มี pity (ต่อท้ายเท่านั้น ห้ามสลับลำดับเดิม)
	LOOT_TABLES = {
		Melee = NORMAL_DROPS,
		Ranged = NORMAL_DROPS,
		Support = NORMAL_DROPS,
		MiniBoss = {
			{ itemId = "monster_hide", chance = Config.BossDrop.monster_hide, count = 5 },
			{ itemId = "sharp_fang", chance = Config.BossDrop.sharp_fang, count = 1 },
			{ itemId = "guardian_core", chance = Config.BossDrop.guardian_core, count = 1 },
			{ itemId = "enchant_stone", chance = Config.BossDrop.enchant_stone, count = 2 },
		},
	} :: { [string]: { LootEntry } },
}

-- PLACEHOLDER สำหรับทดสอบเท่านั้น ยังไม่กำหนดแหล่งที่มา
local weights = Config.Weight :: { [string]: number }
local bonuses = Config.Bonus :: { [string]: ItemStats }
local function wearable(id: string, name: string, equipType: string)
	Items.DEFINITIONS[id] = {
		id = id,
		name = name,
		category = if equipType == "Gem" then "Gem" elseif equipType == "Artifact" then "Artifact" else "Equipment",
		equipType = equipType,
		stats = bonuses[id],
		rarity = "Common",
		weight = weights[id],
		maxStack = 1,
	}
end

wearable("tide_blade", "ดาบผ่ากระแส", "MainWeapon")
wearable("reef_dagger", "กริชพรายปะการัง", "SubWeapon")
wearable("storm_spear", "ทวนปลุกวายุ", "AwakeningWeapon")
wearable("shell_helm", "หมวกเปลือกคลื่น", "Helmet")
wearable("reef_armor", "เกราะแนวผา", "Armor")
wearable("rope_gloves", "ถุงมือปมสมอ", "Gloves")
wearable("shore_boots", "รองเท้าย่ำฝั่ง", "Shoes")
wearable("pearl_necklace", "สร้อยมุกอรุณ", "Necklace")
wearable("sail_belt", "เข็มขัดผ้าใบเรือ", "Belt")
wearable("tide_ring", "แหวนเกลียวสมุทร", "Ring")
wearable("foam_earring", "ต่างหูฟองคลื่น", "Earring")
wearable("anchor_stone", "หินใจสมอ", "StatusStone")
wearable("mist_compass", "เข็มทิศฝ่าหมอก", "Artifact")
wearable("ember_gem", "เจ็มสะเก็ดเพลิง", "Gem")
wearable("cliff_gem", "เจ็มแก่นผา", "Gem")
wearable("hawk_gem", "เจ็มตาเหยี่ยว", "Gem")
wearable("breeze_gem", "เจ็มพลิ้วลม", "Gem")

return Items
