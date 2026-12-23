--!strict
--[[
	EconomyService — บันทึกธุรกรรมไอเทมแบบ append-only (AGENT §7, docs/INTERFACES.md §5)

	- รุ่นเริ่มต้นเฉพาะบันทึกการรับไอเทม (ยังไม่ทำเงิน/gold/Marketplace)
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
	ts: number,
}

local EconomyService = {
	Name = "EconomyService",
}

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
	assert(type(actorId) == "number", "EconomyService.RecordItemGrant: actorId must be a number")
	assert(type(txType) == "string" and #txType > 0, "EconomyService.RecordItemGrant: invalid txType")
	assert(type(itemId) == "string" and #itemId > 0, "EconomyService.RecordItemGrant: invalid itemId")
	assert(type(itemUid) == "string" and #itemUid > 0, "EconomyService.RecordItemGrant: invalid itemUid")
	assert(
		type(amount) == "number" and amount >= 1 and amount % 1 == 0 and amount ~= math.huge,
		"EconomyService.RecordItemGrant: amount must be a positive integer"
	)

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

return EconomyService
