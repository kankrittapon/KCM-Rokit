--!strict
--[[
	RemoteProtocol — envelope, validator และ snapshot codec แบบบริสุทธิ์ (docs/INTERFACES.md §3)

	- ไม่พึ่ง Roblox API — test ได้ด้วย Lune (src/tests/RemoteProtocol.spec.luau)
	- Client ส่งได้แค่ intent: SprintIntent = { v, sprinting: boolean }, DodgeIntent = { v }
	- ทุก payload ต้องมี v = PAYLOAD_VERSION และห้ามมี field เกินจากที่กำหนด
	- Server ส่ง snapshot กลับเป็น { v, ...SNAPSHOT_FIELDS }
]]

local RemoteProtocol = {}

RemoteProtocol.PAYLOAD_VERSION = 1

export type SprintIntentValidation = {
	ok: boolean,
	sprinting: boolean?,
	reason: string?,
}

export type EmptyIntentValidation = {
	ok: boolean,
	reason: string?,
}

export type Snapshot = {
	level: number,
	exp: number,
	maxHp: number,
	maxMp: number,
	maxStamina: number,
	maxWeight: number,
	currentHp: number,
	currentMp: number,
	currentStamina: number,
	exhausted: boolean,
	sprinting: boolean,
	attacking: boolean,
	moveSpeed: number,
	healthLevel: number,
	breathLevel: number,
	strengthLevel: number,
}

-- field ที่อนุญาตใน StatsSnapshot (payload ต้องมีครบทุกตัวและชนิดตรง)
local SNAPSHOT_SCHEMA: { [string]: string } = {
	level = "number",
	exp = "number",
	maxHp = "number",
	maxMp = "number",
	maxStamina = "number",
	maxWeight = "number",
	currentHp = "number",
	currentMp = "number",
	currentStamina = "number",
	exhausted = "boolean",
	sprinting = "boolean",
	attacking = "boolean",
	moveSpeed = "number",
	healthLevel = "number",
	breathLevel = "number",
	strengthLevel = "number",
}

local SPRINT_KEYS = { v = true, sprinting = true }
local EMPTY_KEYS = { v = true }

local function fail(reason: string): SprintIntentValidation
	return { ok = false, reason = reason }
end

local function hasOnlyKeys(payload: { [any]: any }, allowed: { [string]: boolean }): (boolean, string?)
	for key in pairs(payload) do
		if type(key) ~= "string" or allowed[key] ~= true then
			return false, "unexpected_field"
		end
	end
	return true, nil
end

-- SprintIntent: ต้องเป็น { v = 1, sprinting = boolean } เท่านั้น
function RemoteProtocol.ValidateSprintIntent(payload: any): SprintIntentValidation
	if type(payload) ~= "table" then
		return fail("payload_not_table")
	end

	local keysOk, keysReason = hasOnlyKeys(payload, SPRINT_KEYS)
	if not keysOk then
		return fail(keysReason or "unexpected_field")
	end

	if payload.v ~= RemoteProtocol.PAYLOAD_VERSION then
		return fail("unsupported_version")
	end

	if type(payload.sprinting) ~= "boolean" then
		return fail("invalid_sprinting")
	end

	return { ok = true, sprinting = payload.sprinting }
end

-- DodgeIntent: ต้องเป็น { v = 1 } เท่านั้น (ไม่มี field อื่น)
function RemoteProtocol.ValidateEmptyIntent(payload: any): EmptyIntentValidation
	if type(payload) ~= "table" then
		return { ok = false, reason = "payload_not_table" }
	end

	local keysOk, keysReason = hasOnlyKeys(payload, EMPTY_KEYS)
	if not keysOk then
		return { ok = false, reason = keysReason or "unexpected_field" }
	end

	if payload.v ~= RemoteProtocol.PAYLOAD_VERSION then
		return { ok = false, reason = "unsupported_version" }
	end

	return { ok = true }
end

-- Client: สร้าง payload (ใช้ฟังก์ชันนี้แทนการเขียนตารางเอง)
function RemoteProtocol.BuildSprintIntent(sprinting: boolean): { v: number, sprinting: boolean }
	assert(type(sprinting) == "boolean", "RemoteProtocol.BuildSprintIntent: sprinting must be boolean")
	return { v = RemoteProtocol.PAYLOAD_VERSION, sprinting = sprinting }
end

function RemoteProtocol.BuildEmptyIntent(): { v: number }
	return { v = RemoteProtocol.PAYLOAD_VERSION }
end

-- Server: ห่อ snapshot เป็น payload (assert ถ้า snapshot ขาด field/ชนิดผิด = programmer error)
function RemoteProtocol.EncodeSnapshot(snapshot: Snapshot): { [string]: any }
	local payload: { [string]: any } = { v = RemoteProtocol.PAYLOAD_VERSION }
	for field, expectedType in pairs(SNAPSHOT_SCHEMA) do
		local value = (snapshot :: any)[field]
		if type(value) ~= expectedType then
			error(string.format("RemoteProtocol.EncodeSnapshot: invalid field '%s'", field))
		end
		payload[field] = value
	end
	return payload
end

-- Client: ตรวจ payload snapshot ก่อนเก็บ — คืน nil ถ้าไม่ผ่าน (reject เงียบ ๆ)
function RemoteProtocol.DecodeSnapshot(payload: any): Snapshot?
	if type(payload) ~= "table" then
		return nil
	end

	for key in pairs(payload) do
		if key ~= "v" and (type(key) ~= "string" or SNAPSHOT_SCHEMA[key] == nil) then
			return nil
		end
	end

	if payload.v ~= RemoteProtocol.PAYLOAD_VERSION then
		return nil
	end

	local snapshot: { [string]: any } = {}
	for field, expectedType in pairs(SNAPSHOT_SCHEMA) do
		local value = payload[field]
		if type(value) ~= expectedType then
			return nil
		end
		snapshot[field] = value
	end

	return snapshot :: any
end

-- เทียบค่า snapshot ปัจจุบันกับชุดที่ส่งล่าสุด — true = ต้องส่งใหม่
function RemoteProtocol.SnapshotChanged(previous: Snapshot?, current: Snapshot): boolean
	if previous == nil then
		return true
	end

	for field in pairs(SNAPSHOT_SCHEMA) do
		if (previous :: any)[field] ~= (current :: any)[field] then
			return true
		end
	end
	return false
end

return RemoteProtocol
