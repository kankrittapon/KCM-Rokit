--!strict
--[[
	InventoryModel — ตรรกะกระเป๋า 3 ชนิดแบบบริสุทธิ์ (pure — test ได้ด้วย Lune)

	- เพิ่ม/ย้ายไอเทมแบบ all-or-nothing: ช่องหรือน้ำหนักไม่พอ = ไม่แก้ไขตารางเลย
	- เติมกองเดิมก่อนเปิดช่องใหม่ · รองรับ maxSlots/maxWeight = nil สำหรับกระเป๋าตีบวก (ไม่จำกัด)
	- ของที่ itemId ไม่รู้จักหรือโครงสร้างเสีย: ห้ามย้าย ห้ามทิ้ง และห้ามลบเงียบ ๆ
]]

export type BagName = "personal" | "enchant" | "family"

export type InventoryStack = {
	uid: string,
	itemId: string,
	count: number,
}

export type UsageSummary = {
	usedSlots: number,
	usedWeight: number,
	malformedIndices: { number },
}

export type AddedGrant = {
	uid: string,
	itemId: string,
	count: number,
}

export type AddResult = {
	ok: boolean,
	reason: ("unknown_item" | "invalid_count" | "overweight" | "inventory_full")?,
	added: { AddedGrant }?,
}

export type MoveResult = {
	ok: boolean,
	reason: ("not_found" | "malformed_entry" | "unknown_item" | "invalid_count" | "overweight" | "inventory_full")?,
	itemId: string?,
	count: number?,
	sourceUid: string?,
	added: { AddedGrant }?,
}

export type DiscardResult = {
	ok: boolean,
	reason: ("not_found" | "malformed_entry" | "unknown_item")?,
	itemId: string?,
	count: number?,
	uid: string?,
}

export type InventoryView = {
	items: { InventoryStack },
	usedSlots: number,
	maxSlots: number?,
	usedWeight: number,
	maxWeight: number?,
	malformedIndices: { number },
}

local InventoryModel = {}

function InventoryModel.IsValidEntry(entry: any): boolean
	if type(entry) ~= "table" then
		return false
	end
	if type(entry.uid) ~= "string" or #entry.uid == 0 then
		return false
	end
	if type(entry.itemId) ~= "string" or #entry.itemId == 0 then
		return false
	end
	local count = entry.count
	if type(count) ~= "number" or count < 1 or count % 1 ~= 0 or count == math.huge then
		return false
	end
	return true
end

function InventoryModel.TargetBagForItem(itemsConfig: any, itemId: string): BagName?
	local def = itemsConfig.DEFINITIONS[itemId]
	if def == nil then
		return nil
	end
	if def.category == "Enchant" then
		return "enchant"
	end
	return "personal"
end

function InventoryModel.FormatGold(amount: number): string
	if type(amount) ~= "number" or amount ~= amount or amount == math.huge or amount == -math.huge then
		return "0"
	end
	local rounded = math.floor(amount)
	local sign = if rounded < 0 then "-" else ""
	local digits = tostring(math.abs(rounded))
	local formatted = digits
	while true do
		local nextStr, replaced = string.gsub(formatted, "^(%d+)(%d%d%d)", "%1,%2")
		formatted = nextStr
		if replaced == 0 then
			break
		end
	end
	return sign .. formatted
end

function InventoryModel.ComputeUsage(entries: { any }, itemsConfig: any): UsageSummary
	local usedSlots = 0
	local usedWeight = 0
	local malformedIndices: { number } = {}
	local defs = itemsConfig.DEFINITIONS

	for index, entry in ipairs(entries) do
		if InventoryModel.IsValidEntry(entry) then
			usedSlots += 1
			local def = defs[entry.itemId]
			if def ~= nil then
				usedWeight += def.weight * entry.count
			end
		else
			table.insert(malformedIndices, index)
		end
	end

	return {
		usedSlots = usedSlots,
		usedWeight = usedWeight,
		malformedIndices = malformedIndices,
	}
end

-- เพิ่มไอเทมแบบ all-or-nothing (เติมกองเดิมก่อนเปิดช่องใหม่; maxSlots/maxWeight = nil คือไม่จำกัด)
function InventoryModel.TryAddItem(
	entries: { any },
	itemsConfig: any,
	itemId: string,
	count: number,
	maxSlots: number?,
	maxWeight: number?,
	generateUid: () -> string
): AddResult
	local def = itemsConfig.DEFINITIONS[itemId]
	if def == nil then
		return { ok = false, reason = "unknown_item" }
	end
	if type(count) ~= "number" or count < 1 or count % 1 ~= 0 or count == math.huge then
		return { ok = false, reason = "invalid_count" }
	end

	local usage = InventoryModel.ComputeUsage(entries, itemsConfig)
	local addedWeight = def.weight * count
	if maxWeight ~= nil and usage.usedWeight + addedWeight > maxWeight then
		return { ok = false, reason = "overweight" }
	end

	-- ตรวจพื้นที่ในกองเดิมก่อนโดยยังไม่แก้ไขตารางจริง
	local remaining = count
	local fillPlan: { { entry: InventoryStack, add: number } } = {}
	for _, entry in ipairs(entries) do
		if remaining <= 0 then
			break
		end
		if InventoryModel.IsValidEntry(entry) and entry.itemId == itemId and entry.count < def.maxStack then
			local space = def.maxStack - entry.count
			local toAdd = math.min(space, remaining)
			table.insert(fillPlan, { entry = entry, add = toAdd })
			remaining -= toAdd
		end
	end

	local newSlotsNeeded = if remaining > 0 then math.ceil(remaining / def.maxStack) else 0
	if maxSlots ~= nil and usage.usedSlots + newSlotsNeeded > maxSlots then
		return { ok = false, reason = "inventory_full" }
	end

	-- ผ่านทุกเงื่อนไขแล้วค่อย commit จริง (ไม่มี yield)
	local added: { AddedGrant } = {}
	for _, step in fillPlan do
		step.entry.count += step.add
		table.insert(added, {
			uid = step.entry.uid,
			itemId = itemId,
			count = step.add,
		})
	end

	while remaining > 0 do
		local chunk = math.min(def.maxStack, remaining)
		local uid = generateUid()
		table.insert(entries, {
			uid = uid,
			itemId = itemId,
			count = chunk,
		})
		table.insert(added, {
			uid = uid,
			itemId = itemId,
			count = chunk,
		})
		remaining -= chunk
	end

	return { ok = true, added = added }
end

local function findStackByUid(entries: { any }, uid: string): (number?, any)
	for index, entry in ipairs(entries) do
		if type(entry) == "table" and entry.uid == uid then
			return index, entry
		end
	end
	return nil, nil
end

-- ย้ายทั้งกองแบบ all-or-nothing (ใช้ TryAddItem เดิม ไม่มียield ระหว่างเพิ่มกับตัด)
function InventoryModel.TryMoveStack(
	sourceEntries: { any },
	destEntries: { any },
	itemsConfig: any,
	uid: string,
	destMaxSlots: number?,
	destMaxWeight: number?,
	generateUid: () -> string
): MoveResult
	if type(uid) ~= "string" or #uid == 0 then
		return { ok = false, reason = "not_found" }
	end

	local sourceIndex, entry = findStackByUid(sourceEntries, uid)
	if sourceIndex == nil or entry == nil then
		return { ok = false, reason = "not_found" }
	end
	if not InventoryModel.IsValidEntry(entry) then
		return { ok = false, reason = "malformed_entry" }
	end
	if itemsConfig.DEFINITIONS[entry.itemId] == nil then
		return { ok = false, reason = "unknown_item" }
	end

	local addResult = InventoryModel.TryAddItem(
		destEntries,
		itemsConfig,
		entry.itemId,
		entry.count,
		destMaxSlots,
		destMaxWeight,
		generateUid
	)
	if not addResult.ok then
		return { ok = false, reason = addResult.reason }
	end

	table.remove(sourceEntries, sourceIndex)
	return {
		ok = true,
		itemId = entry.itemId,
		count = entry.count,
		sourceUid = entry.uid,
		added = addResult.added,
	}
end

-- ทิ้งทั้งกอง (ของไม่รู้จักหรือข้อมูลเสีย: ปฏิเสธและห้ามลบ)
function InventoryModel.TryDiscardStack(entries: { any }, itemsConfig: any, uid: string): DiscardResult
	if type(uid) ~= "string" or #uid == 0 then
		return { ok = false, reason = "not_found" }
	end

	local sourceIndex, entry = findStackByUid(entries, uid)
	if sourceIndex == nil or entry == nil then
		return { ok = false, reason = "not_found" }
	end
	if not InventoryModel.IsValidEntry(entry) then
		return { ok = false, reason = "malformed_entry" }
	end
	if itemsConfig.DEFINITIONS[entry.itemId] == nil then
		return { ok = false, reason = "unknown_item" }
	end

	table.remove(entries, sourceIndex)
	return {
		ok = true,
		itemId = entry.itemId,
		count = entry.count,
		uid = entry.uid,
	}
end

function InventoryModel.BuildView(
	entries: { any },
	itemsConfig: any,
	maxSlots: number?,
	maxWeight: number?
): InventoryView
	local items: { InventoryStack } = {}
	local usedSlots = 0
	local usedWeight = 0
	local malformedIndices: { number } = {}
	local defs = itemsConfig.DEFINITIONS

	for index, entry in ipairs(entries) do
		if InventoryModel.IsValidEntry(entry) then
			usedSlots += 1
			local def = defs[entry.itemId]
			if def ~= nil then
				usedWeight += def.weight * entry.count
			end
			table.insert(items, {
				uid = entry.uid,
				itemId = entry.itemId,
				count = entry.count,
			})
		else
			table.insert(malformedIndices, index)
		end
	end

	return {
		items = items,
		usedSlots = usedSlots,
		maxSlots = maxSlots,
		usedWeight = usedWeight,
		maxWeight = maxWeight,
		malformedIndices = malformedIndices,
	}
end

return InventoryModel
