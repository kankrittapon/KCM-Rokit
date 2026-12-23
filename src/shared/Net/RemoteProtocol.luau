--!strict
--[[
	RemoteProtocol — envelope, validator และ snapshot codec แบบบริสุทธิ์ (docs/INTERFACES.md §3)

	- ไม่พึ่ง Roblox API — test ได้ด้วย Lune (src/tests/RemoteProtocol.spec.luau)
	- Client ส่งได้แค่ intent: SprintIntent = { v, sprinting }, CrouchIntent = { v, crouching }, DodgeIntent = { v, direction }
	- ทุก payload ต้องมี v = PAYLOAD_VERSION และห้ามมี field เกินจากที่กำหนด
	- Server ส่ง DodgeApproved = { v, direction, style } และ StatsSnapshot = { v, ...SNAPSHOT_FIELDS }
]]

local DodgeMath = require("../Util/DodgeMath")

local RemoteProtocol = {}

RemoteProtocol.PAYLOAD_VERSION = 5

export type DodgeDirection = DodgeMath.DodgeDirection
export type DodgeStyle = "Step" | "Roll"

export type SprintIntentValidation = {
	ok: boolean,
	sprinting: boolean?,
	reason: string?,
}

export type CrouchIntentValidation = {
	ok: boolean,
	crouching: boolean?,
	reason: string?,
}

export type DodgeIntentValidation = {
	ok: boolean,
	direction: DodgeDirection?,
	reason: string?,
}

export type BasicAttackIntentValidation = {
	ok: boolean,
	targetId: string?,
	reason: string?,
}

export type DodgeApprovedData = {
	direction: DodgeDirection,
	style: DodgeStyle,
}

export type HitResultData = {
	attackerId: string,
	targetId: string,
	damage: number,
	crit: boolean,
	miss: boolean,
}

export type Snapshot = {
	level: number,
	exp: number,
	skillPoints: number,
	maxHp: number,
	maxMp: number,
	maxStamina: number,
	maxWeight: number,
	currentHp: number,
	currentMp: number,
	currentStamina: number,
	exhausted: boolean,
	sprinting: boolean,
	crouching: boolean,
	attacking: boolean,
	moveSpeed: number,
	ap: number,
	dp: number,
	accuracy: number,
	evasion: number,
	critScore: number,
	karma: number,
	healthLevel: number,
	breathLevel: number,
	strengthLevel: number,
}

-- field ที่อนุญาตใน StatsSnapshot (payload ต้องมีครบทุกตัวและชนิดตรง)
local SNAPSHOT_SCHEMA: { [string]: string } = {
	level = "number",
	exp = "number",
	skillPoints = "number",
	maxHp = "number",
	maxMp = "number",
	maxStamina = "number",
	maxWeight = "number",
	currentHp = "number",
	currentMp = "number",
	currentStamina = "number",
	exhausted = "boolean",
	sprinting = "boolean",
	crouching = "boolean",
	attacking = "boolean",
	moveSpeed = "number",
	ap = "number",
	dp = "number",
	accuracy = "number",
	evasion = "number",
	critScore = "number",
	karma = "number",
	healthLevel = "number",
	breathLevel = "number",
	strengthLevel = "number",
}

local SPRINT_KEYS = { v = true, sprinting = true }
local CROUCH_KEYS = { v = true, crouching = true }
local DODGE_KEYS = { v = true, direction = true }
local BASIC_ATTACK_KEYS = { v = true, targetId = true }
local HIT_RESULT_KEYS = { v = true, attackerId = true, targetId = true, damage = true, crit = true, miss = true }
local MAX_TARGET_ID_LENGTH = 64
local DODGE_APPROVED_KEYS = { v = true, direction = true, style = true }
local DODGE_STYLES: { [string]: boolean } = {
	Step = true,
	Roll = true,
}

local function isDodgeStyle(value: any): boolean
	return type(value) == "string" and DODGE_STYLES[value] == true
end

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

-- SprintIntent: ต้องเป็น { v = PAYLOAD_VERSION, sprinting = boolean } เท่านั้น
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

-- CrouchIntent: ต้องเป็น { v = PAYLOAD_VERSION, crouching = boolean } เท่านั้น
function RemoteProtocol.ValidateCrouchIntent(payload: any): CrouchIntentValidation
	if type(payload) ~= "table" then
		return { ok = false, reason = "payload_not_table" }
	end

	local keysOk, keysReason = hasOnlyKeys(payload, CROUCH_KEYS)
	if not keysOk then
		return { ok = false, reason = keysReason or "unexpected_field" }
	end

	if payload.v ~= RemoteProtocol.PAYLOAD_VERSION then
		return { ok = false, reason = "unsupported_version" }
	end

	if type(payload.crouching) ~= "boolean" then
		return { ok = false, reason = "invalid_crouching" }
	end

	return { ok = true, crouching = payload.crouching }
end

-- DodgeIntent: ต้องเป็น { v = PAYLOAD_VERSION, direction = "Forward" | "Back" | "Left" | "Right" } เท่านั้น
function RemoteProtocol.ValidateDodgeIntent(payload: any): DodgeIntentValidation
	if type(payload) ~= "table" then
		return { ok = false, reason = "payload_not_table" }
	end

	local keysOk, keysReason = hasOnlyKeys(payload, DODGE_KEYS)
	if not keysOk then
		return { ok = false, reason = keysReason or "unexpected_field" }
	end

	if payload.v ~= RemoteProtocol.PAYLOAD_VERSION then
		return { ok = false, reason = "unsupported_version" }
	end

	if not DodgeMath.IsDirection(payload.direction) then
		return { ok = false, reason = "invalid_direction" }
	end

	return { ok = true, direction = payload.direction :: DodgeDirection }
end

-- BasicAttackIntent: ต้องเป็น { v = PAYLOAD_VERSION, targetId = non-empty string } เท่านั้น
function RemoteProtocol.ValidateBasicAttackIntent(payload: any): BasicAttackIntentValidation
	if type(payload) ~= "table" then
		return { ok = false, reason = "payload_not_table" }
	end

	local keysOk, keysReason = hasOnlyKeys(payload, BASIC_ATTACK_KEYS)
	if not keysOk then
		return { ok = false, reason = keysReason or "unexpected_field" }
	end

	if payload.v ~= RemoteProtocol.PAYLOAD_VERSION then
		return { ok = false, reason = "unsupported_version" }
	end

	if type(payload.targetId) ~= "string" or #payload.targetId == 0 or #payload.targetId > MAX_TARGET_ID_LENGTH then
		return { ok = false, reason = "invalid_target_id" }
	end

	return { ok = true, targetId = payload.targetId }
end

-- Client: สร้าง payload (ใช้ฟังก์ชันนี้แทนการเขียนตารางเอง)
function RemoteProtocol.BuildSprintIntent(sprinting: boolean): { v: number, sprinting: boolean }
	assert(type(sprinting) == "boolean", "RemoteProtocol.BuildSprintIntent: sprinting must be boolean")
	return { v = RemoteProtocol.PAYLOAD_VERSION, sprinting = sprinting }
end

function RemoteProtocol.BuildCrouchIntent(crouching: boolean): { v: number, crouching: boolean }
	assert(type(crouching) == "boolean", "RemoteProtocol.BuildCrouchIntent: crouching must be boolean")
	return { v = RemoteProtocol.PAYLOAD_VERSION, crouching = crouching }
end

function RemoteProtocol.BuildDodgeIntent(direction: DodgeDirection): { v: number, direction: DodgeDirection }
	assert(DodgeMath.IsDirection(direction), "RemoteProtocol.BuildDodgeIntent: invalid direction")
	return { v = RemoteProtocol.PAYLOAD_VERSION, direction = direction }
end

function RemoteProtocol.BuildBasicAttackIntent(targetId: string): { v: number, targetId: string }
	assert(
		type(targetId) == "string" and #targetId > 0 and #targetId <= MAX_TARGET_ID_LENGTH,
		"RemoteProtocol.BuildBasicAttackIntent: targetId must be a non-empty string"
	)
	return { v = RemoteProtocol.PAYLOAD_VERSION, targetId = targetId }
end

-- Server: ส่งคำอนุมัติการหลบให้ Client เจ้าของ พร้อมชนิดท่า ("Step" | "Roll") ที่ Server เลือกเอง
function RemoteProtocol.EncodeDodgeApproved(
	direction: DodgeDirection,
	style: DodgeStyle
): { v: number, direction: DodgeDirection, style: DodgeStyle }
	assert(DodgeMath.IsDirection(direction), "RemoteProtocol.EncodeDodgeApproved: invalid direction")
	assert(isDodgeStyle(style), "RemoteProtocol.EncodeDodgeApproved: invalid style")
	return { v = RemoteProtocol.PAYLOAD_VERSION, direction = direction, style = style }
end

-- Client: ตรวจ payload DodgeApproved ก่อนเคลื่อนที่ — คืน nil ถ้าไม่ผ่าน
function RemoteProtocol.DecodeDodgeApproved(payload: any): DodgeApprovedData?
	if type(payload) ~= "table" then
		return nil
	end

	local keysOk = hasOnlyKeys(payload, DODGE_APPROVED_KEYS)
	if not keysOk then
		return nil
	end

	if payload.v ~= RemoteProtocol.PAYLOAD_VERSION then
		return nil
	end

	if not DodgeMath.IsDirection(payload.direction) or not isDodgeStyle(payload.style) then
		return nil
	end

	return {
		direction = payload.direction :: DodgeDirection,
		style = payload.style :: DodgeStyle,
	}
end

-- Server: ห่อผลการโจมตีเป็น payload Combat:HitResult
function RemoteProtocol.EncodeHitResult(data: HitResultData): { [string]: any }
	assert(
		type(data.attackerId) == "string" and #data.attackerId > 0,
		"RemoteProtocol.EncodeHitResult: invalid attackerId"
	)
	assert(type(data.targetId) == "string" and #data.targetId > 0, "RemoteProtocol.EncodeHitResult: invalid targetId")
	assert(
		type(data.damage) == "number" and data.damage >= 0 and data.damage == data.damage and data.damage ~= math.huge,
		"RemoteProtocol.EncodeHitResult: invalid damage"
	)
	assert(type(data.crit) == "boolean", "RemoteProtocol.EncodeHitResult: invalid crit")
	assert(type(data.miss) == "boolean", "RemoteProtocol.EncodeHitResult: invalid miss")
	return {
		v = RemoteProtocol.PAYLOAD_VERSION,
		attackerId = data.attackerId,
		targetId = data.targetId,
		damage = data.damage,
		crit = data.crit,
		miss = data.miss,
	}
end

-- Client: ตรวจ payload Combat:HitResult ก่อนแสดงตัวเลขดาเมจ — คืน nil ถ้าไม่ผ่าน
function RemoteProtocol.DecodeHitResult(payload: any): HitResultData?
	if type(payload) ~= "table" then
		return nil
	end
	if not hasOnlyKeys(payload, HIT_RESULT_KEYS) then
		return nil
	end
	if payload.v ~= RemoteProtocol.PAYLOAD_VERSION then
		return nil
	end
	if type(payload.attackerId) ~= "string" or #payload.attackerId == 0 then
		return nil
	end
	if type(payload.targetId) ~= "string" or #payload.targetId == 0 then
		return nil
	end
	if
		type(payload.damage) ~= "number"
		or payload.damage < 0
		or payload.damage ~= payload.damage
		or payload.damage == math.huge
	then
		return nil
	end
	if type(payload.crit) ~= "boolean" or type(payload.miss) ~= "boolean" then
		return nil
	end
	return {
		attackerId = payload.attackerId,
		targetId = payload.targetId,
		damage = payload.damage,
		crit = payload.crit,
		miss = payload.miss,
	}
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
