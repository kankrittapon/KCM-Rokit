--!strict
--[[
	InventoryModel — ตรรกะกระเป๋าตัวละครแบบบริสุทธิ์ (pure — test ได้ด้วย Lune)

	- เพิ่มไอเทมแบบ all-or-nothing: ช่องหรือน้ำหนักไม่พอ = ไม่แก้ไขตารางเลย
	- เติมกองเดิมก่อนเปิดช่องใหม่
	- ของที่ itemId ไม่รู้จัก: คงไว้ใน profile และนับช่องตามจริง (น้ำหนัก = 0) ห้ามลบทิ้ง
	- รายการที่โครงสร้างเสีย: ข้ามตอนคำนวณ/แสดงผล และคืน index ให้ Server log ห้ามลบเงียบ ๆ
]]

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

export type InventoryView = {
	items: { InventoryStack },
	usedSlots: number,
	maxSlots: number,
	usedWeight: number,
	maxWeight: number,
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

-- เพิ่มไอเทมแบบ all-or-nothing (เติมกองเดิมก่อนเปิดช่องใหม่)
function InventoryModel.TryAddItem(
	entries: { any },
	itemsConfig: any,
	itemId: string,
	count: number,
	maxSlots: number,
	maxWeight: number,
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
	if usage.usedWeight + addedWeight > maxWeight then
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
	if usage.usedSlots + newSlotsNeeded > maxSlots then
		return { ok = false, reason = "inventory_full" }
	end

	-- ผ่านทุกเงื่อนไขแล้วค่อย commit จริง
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

function InventoryModel.BuildView(
	entries: { any },
	itemsConfig: any,
	maxSlots: number,
	maxWeight: number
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
