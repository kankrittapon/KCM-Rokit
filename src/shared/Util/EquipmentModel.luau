--!strict
local Equipment = require("../Config/Equipment")
local Items = require("../Config/Items")
local Inventory = require("./InventoryModel")

local EquipmentModel = {}
type Entry = Inventory.InventoryStack
type Equipped = { [string]: Entry }

function EquipmentModel.Matches(slot: string, entry: any): boolean
	local target = Equipment.BY_ID[slot]
	if not target or not Inventory.IsValidEntry(entry) or #entry.uid > 64 or entry.count ~= 1 then
		return false
	end
	for key in entry do
		if key ~= "uid" and key ~= "itemId" and key ~= "count" then
			return false
		end
	end
	local def = Items.DEFINITIONS[entry.itemId]
	return def ~= nil and def.category == target.group and def.equipType == target.accepts
end

-- ใช้เกณฑ์เดียวกันตอนคิด stat และส่ง snapshot โดยไม่แตะข้อมูลเสียใน profile
function EquipmentModel.BuildView(profile: any): Equipped
	local result: Equipped = {}
	if type(profile.equipped) ~= "table" or next(profile.equipped) == nil then
		return result
	end
	local counts = Inventory.CountUids(profile)
	for slot, entry in profile.equipped do
		if EquipmentModel.Matches(slot, entry) and counts[entry.uid] == 1 then
			result[slot] = { uid = entry.uid, itemId = entry.itemId, count = 1 }
		end
	end
	return result
end

function EquipmentModel.Stats(profile: any): { [string]: number }
	local totals: { [string]: number } = { ap = 0, dp = 0, accuracy = 0, evasion = 0, critScore = 0 }
	for _, entry in EquipmentModel.BuildView(profile) do
		local stats = Items.DEFINITIONS[entry.itemId].stats
		if stats then
			totals.ap += stats.ap or 0
			totals.dp += stats.dp or 0
			totals.accuracy += stats.accuracy or 0
			totals.evasion += stats.evasion or 0
			totals.critScore += stats.critScore or 0
		end
	end
	return totals
end

-- เตรียมทั้งสองตารางก่อนเขียนครั้งเดียว ถอดใช้ uid = nil และไม่ตรวจน้ำหนัก
function EquipmentModel.TryChange(profile: any, slot: string, uid: string?): string?
	if not Equipment.BY_ID[slot] then
		return "invalid_slot"
	end
	if type(profile.inventory) ~= "table" or type(profile.equipped) ~= "table" then
		return "malformed_entry"
	end
	local counts = Inventory.CountUids(profile)
	local old = profile.equipped[slot]
	if old ~= nil and (not EquipmentModel.Matches(slot, old) or counts[old.uid] ~= 1) then
		return "malformed_entry"
	end
	local bag = table.clone(profile.inventory)
	local equipped = table.clone(profile.equipped)
	if uid == nil then
		if not old then
			return "empty_slot"
		end
		if #bag >= Items.CHARACTER_INVENTORY_SLOTS then
			return "inventory_full"
		end
		table.insert(bag, old)
		equipped[slot] = nil
	else
		local index = nil
		for i, entry in ipairs(bag) do
			if type(entry) == "table" and entry.uid == uid then
				index = i
				break
			end
		end
		if not index then
			return "not_found"
		end
		if counts[uid] ~= 1 or not Inventory.IsValidEntry(bag[index]) or bag[index].count ~= 1 then
			return "malformed_entry"
		end
		if not EquipmentModel.Matches(slot, bag[index]) then
			return "wrong_slot"
		end
		equipped[slot] = bag[index]
		if old then
			bag[index] = old
		else
			table.remove(bag, index)
		end
	end
	profile.inventory, profile.equipped = bag, equipped
	return nil
end

return EquipmentModel
