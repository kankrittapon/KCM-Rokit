--!strict
--[[
	EconomyService — บันทึกธุรกรรมไอเทมแบบ append-only (AGENT §7, docs/INTERFACES.md §5)

	- รุ่นเริ่มต้นเฉพาะบันทึกการรับ / ย้าย / ทิ้งไอเทม (ยังไม่ทำเงิน/gold/Marketplace)
	- ทุก record มี id ที่ Server สร้าง (GUID), type, actorId, itemId, itemUid, amount, ts
]]

local HttpService = game:GetService("HttpService")

local Core = script.Parent.Parent:WaitForChild("Core")
local Logger = require(Core:WaitForChild("Logger") :: ModuleScript)

local log = Logger.scope("EconomyService")

export type ItemTransaction = {
	id: string,
	type: string,
	actorId: number,
	itemId: string,
	itemUid: string,
	amount: number,
	fromBag: string?,
	toBag: string?,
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

function EconomyService:RecordItemMove(
	actorId: number,
	itemId: string,
	itemUid: string,
	amount: number,
	fromBag: string,
	toBag: string
): ItemTransaction
	validateCommon(actorId, "InventoryMove", itemId, itemUid, amount)
	assert(type(fromBag) == "string" and #fromBag > 0, "EconomyService.RecordItemMove: invalid fromBag")
	assert(type(toBag) == "string" and #toBag > 0, "EconomyService.RecordItemMove: invalid toBag")

	local record: ItemTransaction = {
		id = HttpService:GenerateGUID(false),
		type = "InventoryMove",
		actorId = actorId,
		itemId = itemId,
		itemUid = itemUid,
		amount = amount,
		fromBag = fromBag,
		toBag = toBag,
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
