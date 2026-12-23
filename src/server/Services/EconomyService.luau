--!strict
--[[
	EconomyService — บันทึกธุรกรรมไอเทมแบบ append-only (AGENT §7, docs/INTERFACES.md §5)

	- บันทึกการรับ / ย้าย / ทิ้ง / แบ่งและรวมกอง (ยังไม่ทำเงิน/gold/Marketplace)
	- ทุก record มี id ที่ Server สร้าง (GUID), type, actorId, itemId, itemUid, amount, ts
]]

local HttpService = game:GetService("HttpService")

local Core = script.Parent.Parent:WaitForChild("Core")
local Logger = require(Core:WaitForChild("Logger") :: ModuleScript)

local log = Logger.scope("EconomyService")

export type DestGrant = {
	uid: string,
	count: number,
}

export type ItemTransaction = {
	id: string,
	type: string,
	actorId: number,
	itemId: string,
	itemUid: string,
	destUid: string?,
	slot: string?,
	amount: number,
	fromBag: string?,
	toBag: string?,
	destGrants: { DestGrant }?,
	ts: number,
}

local EconomyService = {
	Name = "EconomyService",
}

local function validateCommon(actorId: number, txType: string, itemId: string, itemUid: string, amount: number)
	assert(type(actorId) == "number", "EconomyService: actorId must be a number")
	assert(type(txType) == "string" and #txType > 0, "EconomyService: invalid txType")
	assert(type(itemId) == "string" and #itemId > 0, "EconomyService: invalid itemId")
	assert(type(itemUid) == "string" and #itemUid > 0, "EconomyService: invalid itemUid")
	assert(
		type(amount) == "number" and amount >= 1 and amount % 1 == 0 and amount ~= math.huge,
		"EconomyService: amount must be a positive integer"
	)
end

function EconomyService:Init()
	-- ไม่มี state ถาวร — บันทึก append-only ผ่าน structured log
end

function EconomyService:Start()
	-- ไม่มีงานเป็นคาบเวลา
end

function EconomyService:RecordItemGrant(
	actorId: number,
	txType: string,
	itemId: string,
	itemUid: string,
	amount: number
): ItemTransaction
	validateCommon(actorId, txType, itemId, itemUid, amount)

	local record: ItemTransaction = {
		id = HttpService:GenerateGUID(false),
		type = txType,
		actorId = actorId,
		itemId = itemId,
		itemUid = itemUid,
		amount = amount,
		ts = os.time(),
	}

	log.info("transaction", record)
	return record
end

function EconomyService:RecordEquipment(
	actorId: number,
	txType: "Equip" | "Unequip",
	itemId: string,
	itemUid: string,
	slot: string
): ItemTransaction
	validateCommon(actorId, txType, itemId, itemUid, 1)
	assert(type(slot) == "string" and slot ~= "", "EconomyService: invalid slot")
	local record: ItemTransaction = {
		id = HttpService:GenerateGUID(false),
		type = txType,
		actorId = actorId,
		itemId = itemId,
		itemUid = itemUid,
		slot = slot,
		amount = 1,
		ts = os.time(),
	}
	log.info("transaction", record)
	return record
end

function EconomyService:RecordItemMove(
	actorId: number,
	itemId: string,
	itemUid: string,
	amount: number,
	fromBag: string,
	toBag: string,
	destGrants: { DestGrant }
): ItemTransaction
	validateCommon(actorId, "InventoryMove", itemId, itemUid, amount)
	assert(type(fromBag) == "string" and #fromBag > 0, "EconomyService.RecordItemMove: invalid fromBag")
	assert(type(toBag) == "string" and #toBag > 0, "EconomyService.RecordItemMove: invalid toBag")
	assert(type(destGrants) == "table" and #destGrants > 0, "EconomyService.RecordItemMove: invalid destGrants")

	local grantsCopy: { DestGrant } = {}
	local grantParts: { string } = {}
	local totalMoved = 0
	for _, grant in ipairs(destGrants) do
		assert(
			type(grant) == "table" and type(grant.uid) == "string" and #grant.uid > 0,
			"EconomyService.RecordItemMove: invalid grant uid"
		)
		assert(
			type(grant.count) == "number" and grant.count >= 1 and grant.count % 1 == 0 and grant.count ~= math.huge,
			"EconomyService.RecordItemMove: invalid grant count"
		)
		totalMoved += grant.count
		table.insert(grantsCopy, { uid = grant.uid, count = grant.count })
		table.insert(grantParts, string.format("%s:%d", grant.uid, grant.count))
	end
	assert(totalMoved == amount, "EconomyService.RecordItemMove: destGrants sum must equal amount")

	local record: ItemTransaction = {
		id = HttpService:GenerateGUID(false),
		type = "InventoryMove",
		actorId = actorId,
		itemId = itemId,
		itemUid = itemUid,
		amount = amount,
		fromBag = fromBag,
		toBag = toBag,
		destGrants = grantsCopy,
		ts = os.time(),
	}

	-- Logger ใช้ tostring(value) จึงส่ง destGrants เป็นข้อความ 'uid:count,uid:count' เพื่อให้ตามรอยใน log ได้จริง
	local logFields: { [string]: any } = table.clone(record :: any)
	logFields.destGrants = table.concat(grantParts, ",")
	log.info("transaction", logFields)
	return record
end

function EconomyService:RecordStackTransfer(
	actorId: number,
	txType: "InventorySplit" | "InventorySort",
	itemId: string,
	itemUid: string,
	destUid: string,
	amount: number,
	bag: string
): ItemTransaction
	validateCommon(actorId, txType, itemId, itemUid, amount)
	assert(type(destUid) == "string" and #destUid > 0, "EconomyService: invalid destUid")
	assert(type(bag) == "string" and #bag > 0, "EconomyService: invalid bag")

	local record: ItemTransaction = {
		id = HttpService:GenerateGUID(false),
		type = txType,
		actorId = actorId,
		itemId = itemId,
		itemUid = itemUid,
		destUid = destUid,
		amount = amount,
		fromBag = bag,
		toBag = bag,
		ts = os.time(),
	}
	log.info("transaction", record)
	return record
end

function EconomyService:RecordReviveItem(actorId: number, itemId: string, itemUid: string, amount: number)
	validateCommon(actorId, "DeathPointRevive", itemId, itemUid, amount)
	local record: ItemTransaction = {
		id = HttpService:GenerateGUID(false),
		type = "DeathPointRevive",
		actorId = actorId,
		itemId = itemId,
		itemUid = itemUid,
		amount = -amount,
		fromBag = "personal",
		ts = os.time(),
	}
	log.info("transaction", record)
	return record
end

function EconomyService:RecordItemDiscard(
	actorId: number,
	itemId: string,
	itemUid: string,
	amount: number,
	fromBag: string
): ItemTransaction
	validateCommon(actorId, "InventoryDiscard", itemId, itemUid, amount)
	assert(type(fromBag) == "string" and #fromBag > 0, "EconomyService.RecordItemDiscard: invalid fromBag")

	local record: ItemTransaction = {
		id = HttpService:GenerateGUID(false),
		type = "InventoryDiscard",
		actorId = actorId,
		itemId = itemId,
		itemUid = itemUid,
		amount = amount,
		fromBag = fromBag,
		ts = os.time(),
	}

	log.info("transaction", record)
	return record
end

return EconomyService
