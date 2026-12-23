--!strict
--[[
	LootService — สุ่มไอเทมดรอปจากมอนสเตอร์ฝั่ง Server และส่งเข้ากระเป๋าตัวละครทันที (docs/BALANCE.md §4)

	- สุ่มผ่าน LootTable (pure) และเพิ่มผ่าน InventoryService (all-or-nothing)
	- ส่ง Loot:Notice เฉพาะเจ้าของเพื่อแจ้งผลดรอปหรือกระเป๋าเต็ม
]]

local Core = script.Parent.Parent:WaitForChild("Core")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")

local ServiceRegistry = require(Core:WaitForChild("ServiceRegistry") :: ModuleScript)
local ItemsConfig = require(Shared:WaitForChild("Config"):WaitForChild("Items") :: ModuleScript)
local LootTable = require(Shared:WaitForChild("Util"):WaitForChild("LootTable") :: ModuleScript)

export type GrantedItem = {
	itemId: string,
	count: number,
}

export type RejectedItem = {
	itemId: string,
	count: number,
	reason: string,
}

export type LootOutcome = {
	granted: { GrantedItem },
	rejected: { RejectedItem },
}

local LootService = {
	Name = "LootService",
}

local inventoryService: any = nil
local remoteService: any = nil

function LootService:Init()
	inventoryService = ServiceRegistry.get("InventoryService")
end

function LootService:Start()
	remoteService = ServiceRegistry.get("RemoteService")
end

function LootService:GrantMonsterLoot(player: Player, archetype: string, nextRoll: (() -> number)?): LootOutcome
	local drops = LootTable.Roll(ItemsConfig, archetype, nextRoll)
	local granted: { GrantedItem } = {}
	local rejected: { RejectedItem } = {}

	for _, drop in drops do
		local ok, reason = inventoryService:AddItem(player, drop.itemId, drop.count, "MonsterLoot")
		if ok then
			table.insert(granted, { itemId = drop.itemId, count = drop.count })
		else
			table.insert(rejected, {
				itemId = drop.itemId,
				count = drop.count,
				reason = reason or "inventory_full",
			})
		end
	end

	if remoteService ~= nil and (#granted > 0 or #rejected > 0) then
		remoteService:SendLootNotice(player, {
			granted = granted,
			rejected = rejected,
		})
	end

	return {
		granted = granted,
		rejected = rejected,
	}
end

return LootService
