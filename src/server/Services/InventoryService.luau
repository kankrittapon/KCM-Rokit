--!strict
--[[
	InventoryService — กระเป๋า 3 ชนิดฝั่ง Server (Structure.md §5, docs/INTERFACES.md §1.2)

	- ส่วนตัว (profile.inventory): 50 ช่อง, น้ำหนักจาก StatsService:GetDerivedStats.maxWeight
	- ตีบวก (profile.enchant): เฉพาะ category "Enchant", ไม่จำกัดช่อง/น้ำหนัก และไม่นับรวมน้ำหนักตัวละคร
	- แฟมิลี่ (profile.family): 50 ช่อง, น้ำหนักสูงสุด 500 LT (PLACEHOLDER)
	- ย้าย/ทิ้งทั้งกองแบบ all-or-nothing ไม่มีจุด yield ระหว่างตัดกับเพิ่ม และบันทึก economy log เฉพาะเมื่อสำเร็จ
]]

local HttpService = game:GetService("HttpService")

local Core = script.Parent.Parent:WaitForChild("Core")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")

local Logger = require(Core:WaitForChild("Logger") :: ModuleScript)
local ServiceRegistry = require(Core:WaitForChild("ServiceRegistry") :: ModuleScript)
local ItemsConfig = require(Shared:WaitForChild("Config"):WaitForChild("Items") :: ModuleScript)
local InventoryModel = require(Shared:WaitForChild("Util"):WaitForChild("InventoryModel") :: ModuleScript)
local EquipmentModel = require(Shared:WaitForChild("Util"):WaitForChild("EquipmentModel") :: ModuleScript)

local log = Logger.scope("InventoryService")

export type FullInventoryView = {
	personal: InventoryModel.InventoryView,
	enchant: InventoryModel.InventoryView,
	family: InventoryModel.InventoryView,
	equipped: { [string]: InventoryModel.InventoryStack },
	gold: number,
	travelerCoins: number,
}

local InventoryService = {
	Name = "InventoryService",
}

local dataService: any = nil
local statsService: any = nil
local economyService: any = nil
local remoteService: any = nil

local function uidGenerator(counts: { [string]: number }): () -> string
	return function()
		local uid = HttpService:GenerateGUID(false)
		while counts[uid] do
			uid = HttpService:GenerateGUID(false)
		end
		counts[uid] = 1
		return uid
	end
end

local BAG_FIELDS: { [string]: string } = { personal = "inventory", enchant = "enchant", family = "family" }

local function ensureBagTable(profile: any, bag: InventoryModel.BagName): { any }?
	local field = BAG_FIELDS[bag]
	if field == nil then
		return nil
	end
	if type(profile[field]) ~= "table" then
		profile[field] = {}
	end
	return profile[field]
end

local function bagLimits(bag: InventoryModel.BagName, derived: any): (number?, number?)
	if bag == "personal" then
		return ItemsConfig.CHARACTER_INVENTORY_SLOTS, derived.maxWeight
	elseif bag == "family" then
		return ItemsConfig.FAMILY_INVENTORY_SLOTS, ItemsConfig.FAMILY_INVENTORY_MAX_WEIGHT
	elseif bag == "enchant" then
		return nil, nil
	end
	return nil, nil
end

local function toBagPayload(view: InventoryModel.InventoryView)
	return {
		items = view.items,
		usedSlots = view.usedSlots,
		maxSlots = view.maxSlots,
		usedWeight = view.usedWeight,
		maxWeight = view.maxWeight,
	}
end

local function notifyFailure(
	player: Player,
	action: "move" | "discard" | "split" | "sort" | "equip" | "unequip",
	reason: string
)
	if remoteService ~= nil then
		remoteService:SendInventoryActionResult(player, {
			ok = false,
			action = action,
			reason = reason,
		})
	end
end

local function isPlayerAlive(player: Player): boolean
	if statsService.GetState == nil then
		return true
	end
	local state = statsService:GetState(player)
	if state == nil then
		return false
	end
	if state.currentHp == nil then
		return true
	end
	return state.currentHp > 0
end

function InventoryService:Init()
	dataService = ServiceRegistry.get("DataService")
	statsService = ServiceRegistry.get("StatsService")
	economyService = ServiceRegistry.get("EconomyService")
end

function InventoryService:Start()
	remoteService = ServiceRegistry.get("RemoteService")
end

function InventoryService:GetFullView(player: Player): FullInventoryView?
	local profile = dataService:GetProfile(player)
	local derived = statsService:GetDerivedStats(player)
	if profile == nil or derived == nil then
		return nil
	end

	local personalEntries = ensureBagTable(profile, "personal") :: { any }
	local enchantEntries = ensureBagTable(profile, "enchant") :: { any }
	local familyEntries = ensureBagTable(profile, "family") :: { any }

	local personal =
		InventoryModel.BuildView(personalEntries, ItemsConfig, ItemsConfig.CHARACTER_INVENTORY_SLOTS, derived.maxWeight)
	local enchant = InventoryModel.BuildView(enchantEntries, ItemsConfig, nil, nil)
	local family = InventoryModel.BuildView(
		familyEntries,
		ItemsConfig,
		ItemsConfig.FAMILY_INVENTORY_SLOTS,
		ItemsConfig.FAMILY_INVENTORY_MAX_WEIGHT
	)

	local totalMalformed = #personal.malformedIndices + #enchant.malformedIndices + #family.malformedIndices
	if totalMalformed > 0 then
		log.warn("malformed inventory entries skipped", {
			userId = player.UserId,
			count = totalMalformed,
		})
	end

	local gold = if type(profile.gold) == "number" and profile.gold >= 0 then math.floor(profile.gold) else 0
	local travelerCoins = if type(profile.travelerCoins) == "number" and profile.travelerCoins >= 0
		then math.floor(profile.travelerCoins)
		else 0
	return {
		personal = personal,
		enchant = enchant,
		family = family,
		equipped = EquipmentModel.BuildView(profile),
		gold = gold,
		travelerCoins = travelerCoins,
	}
end

function InventoryService:GetView(player: Player): InventoryModel.InventoryView?
	local full = self:GetFullView(player)
	if full == nil then
		return nil
	end
	return full.personal
end

function InventoryService:SyncPlayer(player: Player)
	if remoteService == nil then
		return
	end
	local full = self:GetFullView(player)
	if full == nil then
		return
	end
	remoteService:SendInventorySnapshot(player, {
		personal = toBagPayload(full.personal),
		enchant = toBagPayload(full.enchant),
		family = toBagPayload(full.family),
		equipped = full.equipped,
		gold = full.gold,
		travelerCoins = full.travelerCoins,
	})
end

function InventoryService:AddItem(player: Player, itemId: string, count: number, txType: string): (boolean, string?)
	local profile = dataService:GetProfile(player)
	local derived = statsService:GetDerivedStats(player)
	if profile == nil or derived == nil then
		return false, "not_loaded"
	end

	local targetBag = InventoryModel.TargetBagForItem(ItemsConfig, itemId)
	if targetBag == nil then
		return false, "unknown_item"
	end

	local entries = ensureBagTable(profile, targetBag) :: { any }
	local maxSlots, maxWeight = bagLimits(targetBag, derived)

	local counts = InventoryModel.CountUids(profile)
	local result = InventoryModel.TryAddItem(
		entries,
		ItemsConfig,
		itemId,
		count,
		maxSlots,
		maxWeight,
		uidGenerator(counts),
		counts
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

local function reviveStacks(profile: any): (number, { number })
	local indices = {}
	local total = 0
	if profile ~= nil and type(profile.inventory) == "table" then
		local counts = InventoryModel.CountUids(profile)
		local stone = ItemsConfig.DEFINITIONS.revive_stone
		for index, entry in ipairs(profile.inventory :: { any }) do
			if
				InventoryModel.IsValidEntry(entry)
				and entry.itemId == stone.id
				and #entry.uid <= 64
				and entry.count <= stone.maxStack
				and counts[entry.uid] == 1
			then
				total += entry.count
				table.insert(indices, index)
			end
		end
	end
	return total, indices
end

function InventoryService:CountReviveItems(player: Player): number
	local total = reviveStacks(dataService:GetProfile(player))
	return total
end

-- เฉพาะ RespawnService หลังตรวจการตาย ใช้ payment เดิมต่อการตายหนึ่งครั้ง ไม่มี Remote ให้เรียกตรง
function InventoryService:ConsumeReviveItem(player: Player, payment: { paid: boolean }): boolean
	if payment.paid then
		return false
	end
	local profile = dataService:GetProfile(player)
	local total, indices = reviveStacks(profile)
	local remaining = ItemsConfig.REVIVE_ITEM_COUNT
	if total < remaining then
		return false
	end

	payment.paid = true
	for i = #indices, 1, -1 do
		local index = indices[i]
		local entry = profile.inventory[index]
		local used = math.min(remaining, entry.count)
		entry.count -= used
		if entry.count == 0 then
			table.remove(profile.inventory, index)
		end
		economyService:RecordReviveItem(player.UserId, entry.itemId, entry.uid, used)
		remaining -= used
		if remaining == 0 then
			break
		end
	end
	dataService:MarkDirty(player)
	self:SyncPlayer(player)
	return true
end

function InventoryService:MoveItem(
	player: Player,
	uid: string,
	fromBag: InventoryModel.BagName,
	toBag: InventoryModel.BagName
): (boolean, string?)
	local profile = dataService:GetProfile(player)
	local derived = statsService:GetDerivedStats(player)
	if profile == nil or derived == nil then
		return false, "not_loaded"
	end

	if not isPlayerAlive(player) then
		notifyFailure(player, "move", "dead")
		return false, "dead"
	end

	if fromBag == toBag then
		notifyFailure(player, "move", "same_bag")
		return false, "same_bag"
	end

	local allowedPair = (fromBag == "personal" and toBag == "family") or (fromBag == "family" and toBag == "personal")
	if not allowedPair then
		notifyFailure(player, "move", "bag_not_allowed")
		return false, "bag_not_allowed"
	end

	local sourceEntries = ensureBagTable(profile, fromBag) :: { any }
	local destEntries = ensureBagTable(profile, toBag) :: { any }

	-- กันไอเทมหมวด Enchant ไม่ให้ย้ายเข้ากระเป๋าอื่นแม้จะมีข้อมูลตกค้าง
	for _, entry in ipairs(sourceEntries) do
		if type(entry) == "table" and entry.uid == uid and InventoryModel.IsValidEntry(entry) then
			local def = ItemsConfig.DEFINITIONS[entry.itemId]
			if def ~= nil and def.category == "Enchant" then
				notifyFailure(player, "move", "bag_not_allowed")
				return false, "bag_not_allowed"
			end
			break
		end
	end

	local destMaxSlots, destMaxWeight = bagLimits(toBag, derived)
	local counts = InventoryModel.CountUids(profile)
	local result = InventoryModel.TryMoveStack(
		sourceEntries,
		destEntries,
		ItemsConfig,
		uid,
		destMaxSlots,
		destMaxWeight,
		uidGenerator(counts),
		counts
	)
	if not result.ok then
		local reason = result.reason or "move_failed"
		notifyFailure(player, "move", reason)
		return false, reason
	end

	dataService:MarkDirty(player)
	local destGrants: { { uid: string, count: number } } = {}
	for _, grant in result.added :: { InventoryModel.AddedGrant } do
		table.insert(destGrants, { uid = grant.uid, count = grant.count })
	end
	economyService:RecordItemMove(
		player.UserId,
		result.itemId :: string,
		result.sourceUid :: string,
		result.count :: number,
		fromBag,
		toBag,
		destGrants
	)
	self:SyncPlayer(player)
	return true, nil
end

function InventoryService:DiscardItem(player: Player, uid: string, fromBag: InventoryModel.BagName): (boolean, string?)
	local profile = dataService:GetProfile(player)
	local derived = statsService:GetDerivedStats(player)
	if profile == nil or derived == nil then
		return false, "not_loaded"
	end

	if not isPlayerAlive(player) then
		notifyFailure(player, "discard", "dead")
		return false, "dead"
	end

	local entries = ensureBagTable(profile, fromBag)
	if entries == nil then
		notifyFailure(player, "discard", "invalid_bag")
		return false, "invalid_bag"
	end

	if (InventoryModel.CountUids(profile)[uid] or 0) > 1 then
		notifyFailure(player, "discard", "malformed_entry")
		return false, "malformed_entry"
	end
	local result = InventoryModel.TryDiscardStack(entries, ItemsConfig, uid)
	if not result.ok then
		local reason = result.reason or "discard_failed"
		notifyFailure(player, "discard", reason)
		return false, reason
	end

	dataService:MarkDirty(player)
	economyService:RecordItemDiscard(
		player.UserId,
		result.itemId :: string,
		result.uid :: string,
		result.count :: number,
		fromBag
	)
	self:SyncPlayer(player)
	return true, nil
end

function InventoryService:SplitItem(player: Player, uid: string, bag: InventoryModel.BagName): (boolean, string?)
	local profile = dataService:GetProfile(player)
	local derived = statsService:GetDerivedStats(player)
	if profile == nil or derived == nil then
		return false, "not_loaded"
	end
	if not isPlayerAlive(player) then
		notifyFailure(player, "split", "dead")
		return false, "dead"
	end
	if bag == "enchant" then
		notifyFailure(player, "split", "bag_not_allowed")
		return false, "bag_not_allowed"
	end
	local field = BAG_FIELDS[bag]
	if field == nil or type(profile[field]) ~= "table" then
		notifyFailure(player, "split", "invalid_bag")
		return false, "invalid_bag"
	end

	local maxSlots = bagLimits(bag, derived)
	local counts = InventoryModel.CountUids(profile)
	if (counts[uid] or 0) > 1 then
		notifyFailure(player, "split", "malformed_entry")
		return false, "malformed_entry"
	end
	local entries, reason =
		InventoryModel.TrySplitStack(profile[field], ItemsConfig, uid, maxSlots, uidGenerator(counts)())
	if entries == nil then
		notifyFailure(player, "split", reason :: string)
		return false, reason
	end

	profile[field] = entries
	dataService:MarkDirty(player)
	local added = entries[#entries]
	economyService:RecordStackTransfer(player.UserId, "InventorySplit", added.itemId, uid, added.uid, added.count, bag)
	self:SyncPlayer(player)
	return true, nil
end

function InventoryService:SortBag(player: Player, bag: InventoryModel.BagName): (boolean, string?)
	local profile = dataService:GetProfile(player)
	if profile == nil or statsService:GetDerivedStats(player) == nil then
		return false, "not_loaded"
	end
	if not isPlayerAlive(player) then
		notifyFailure(player, "sort", "dead")
		return false, "dead"
	end
	local field = BAG_FIELDS[bag]
	if field == nil or type(profile[field]) ~= "table" then
		notifyFailure(player, "sort", "invalid_bag")
		return false, "invalid_bag"
	end

	local sorted, transfers = InventoryModel.SortBag(profile[field], ItemsConfig, InventoryModel.CountUids(profile))
	if sorted == profile[field] then
		return true, nil
	end
	profile[field] = sorted
	dataService:MarkDirty(player)
	for _, transfer in transfers do
		economyService:RecordStackTransfer(
			player.UserId,
			"InventorySort",
			transfer.itemId,
			transfer.sourceUid,
			transfer.destUid,
			transfer.count,
			bag
		)
	end
	self:SyncPlayer(player)
	return true, nil
end

local function changeEquipment(
	player: Player,
	action: "equip" | "unequip",
	slot: string,
	uid: string?
): (boolean, string?)
	local profile = dataService:GetProfile(player)
	local state = statsService:GetState(player)
	local reason: string? = nil
	local old = nil
	if profile == nil or state == nil then
		reason = "not_loaded"
	elseif type(state.currentHp) ~= "number" or not (state.currentHp > 0) then
		reason = "dead"
	elseif action == "equip" and type(uid) ~= "string" then
		reason = "invalid_uid"
	else
		old = type(profile.equipped) == "table" and profile.equipped[slot]
		reason = EquipmentModel.TryChange(profile, slot, uid)
	end
	if reason then
		notifyFailure(player, action, reason)
		return false, reason
	end

	dataService:MarkDirty(player)
	if old then
		economyService:RecordEquipment(player.UserId, "Unequip", old.itemId, old.uid, slot)
	end
	local current = profile.equipped[slot]
	if current then
		economyService:RecordEquipment(player.UserId, "Equip", current.itemId, current.uid, slot)
	end
	statsService:RefreshEquipment(player)
	InventoryService:SyncPlayer(player)
	return true, nil
end

function InventoryService:Equip(player: Player, uid: string, slot: string): (boolean, string?)
	return changeEquipment(player, "equip", slot, uid)
end

function InventoryService:Unequip(player: Player, slot: string): (boolean, string?)
	return changeEquipment(player, "unequip", slot, nil)
end

return InventoryService
