--!strict
--[[
	InventoryService — กระเป๋าตัวละครฝั่ง Server (Structure.md §5, docs/INTERFACES.md §1.2)

	- เพิ่มไอเทมแบบ all-or-nothing (ช่องหรือน้ำหนักไม่พอ = ไม่เพิ่มอะไรเลย และไม่บันทึกธุรกรรม)
	- เก็บใน PlayerData.inventory และเรียก DataService:MarkDirty + EconomyService:RecordItemGrant
	- น้ำหนักสูงสุดอ่านจาก StatsService:GetDerivedStats(player).maxWeight
]]

local HttpService = game:GetService("HttpService")

local Core = script.Parent.Parent:WaitForChild("Core")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")

local Logger = require(Core:WaitForChild("Logger") :: ModuleScript)
local ServiceRegistry = require(Core:WaitForChild("ServiceRegistry") :: ModuleScript)
local ItemsConfig = require(Shared:WaitForChild("Config"):WaitForChild("Items") :: ModuleScript)
local InventoryModel = require(Shared:WaitForChild("Util"):WaitForChild("InventoryModel") :: ModuleScript)

local log = Logger.scope("InventoryService")

local InventoryService = {
	Name = "InventoryService",
}

local dataService: any = nil
local statsService: any = nil
local economyService: any = nil
local remoteService: any = nil

local function generateUid(): string
	return HttpService:GenerateGUID(false)
end

function InventoryService:Init()
	dataService = ServiceRegistry.get("DataService")
	statsService = ServiceRegistry.get("StatsService")
	economyService = ServiceRegistry.get("EconomyService")
end

function InventoryService:Start()
	remoteService = ServiceRegistry.get("RemoteService")
end

function InventoryService:GetView(player: Player): InventoryModel.InventoryView?
	local profile = dataService:GetProfile(player)
	local derived = statsService:GetDerivedStats(player)
	if profile == nil or derived == nil then
		return nil
	end

	local view = InventoryModel.BuildView(
		profile.inventory,
		ItemsConfig,
		ItemsConfig.CHARACTER_INVENTORY_SLOTS,
		derived.maxWeight
	)
	if #view.malformedIndices > 0 then
		log.warn("malformed inventory entries skipped", {
			userId = player.UserId,
			count = #view.malformedIndices,
		})
	end
	return view
end

function InventoryService:SyncPlayer(player: Player)
	if remoteService == nil then
		return
	end
	local view = self:GetView(player)
	if view == nil then
		return
	end
	remoteService:SendInventorySnapshot(player, {
		items = view.items,
		usedSlots = view.usedSlots,
		maxSlots = view.maxSlots,
		usedWeight = view.usedWeight,
		maxWeight = view.maxWeight,
	})
end

function InventoryService:AddItem(player: Player, itemId: string, count: number, txType: string): (boolean, string?)
	local profile = dataService:GetProfile(player)
	local derived = statsService:GetDerivedStats(player)
	if profile == nil or derived == nil then
		return false, "not_loaded"
	end

	local result = InventoryModel.TryAddItem(
		profile.inventory,
		ItemsConfig,
		itemId,
		count,
		ItemsConfig.CHARACTER_INVENTORY_SLOTS,
		derived.maxWeight,
		generateUid
	)
	if not result.ok then
		return false, result.reason
	end

	dataService:MarkDirty(player)

	for _, grant in result.added :: { InventoryModel.AddedGrant } do
		economyService:RecordItemGrant(player.UserId, txType, grant.itemId, grant.uid, grant.count)
	end

	self:SyncPlayer(player)
	return true, nil
end

return InventoryService
