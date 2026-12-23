--!strict
--[[
	RemoteProtocol — envelope, validator และ snapshot codec แบบบริสุทธิ์ (docs/INTERFACES.md §3)

	- ไม่พึ่ง Roblox API — test ได้ด้วย Lune (src/tests/RemoteProtocol.spec.luau)
	- Client ส่งได้แค่ intent: SprintIntent = { v, sprinting }, CrouchIntent = { v, crouching }, DodgeIntent = { v, direction }
	- ทุก payload ต้องมี v = PAYLOAD_VERSION และห้ามมี field เกินจากที่กำหนด
	- Server ส่ง DodgeApproved = { v, direction, style } และ StatsSnapshot = { v, ...SNAPSHOT_FIELDS }
]]

local DodgeMath = require("../Util/DodgeMath")
local Equipment = require("../Config/Equipment")
local EquipmentModel = require("../Util/EquipmentModel")

local RemoteProtocol = {}

RemoteProtocol.PAYLOAD_VERSION = 9

-- อ่านรูปแบบเดิมได้อีกหนึ่งรุ่น (INTERFACES §7) ส่วนคำสั่งสวมใส่เริ่มที่ v9
local function supportedVersion(v: any): boolean
	return v == RemoteProtocol.PAYLOAD_VERSION or v == 8
end

export type DodgeDirection = DodgeMath.DodgeDirection
export type DodgeStyle = "Step" | "Roll"
export type RespawnChoice = "DeathPoint" | "SafeZone" | "Village"
export type BagName = "personal" | "enchant" | "family"
export type InventoryActionKind = "move" | "discard" | "split" | "sort" | "equip" | "unequip"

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

export type RespawnChooseIntentValidation = {
	ok: boolean,
	choice: RespawnChoice?,
	reason: string?,
}

export type RespawnOptionsData = {
	deathPointAvailable: boolean,
	deathPointReason: string,
	deathPointWait: number,
	reviveItemName: string,
	reviveItemRequired: number,
	reviveItemOwned: number,
	expLost: number,
	safeZoneName: string,
	safeZoneWait: number,
	villageName: string,
	villageWait: number,
	autoTimeout: number,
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

export type InventoryItemPayload = {
	uid: string,
	itemId: string,
	count: number,
}

export type BagSnapshotPayload = {
	items: { InventoryItemPayload },
	usedSlots: number,
	maxSlots: number?,
	usedWeight: number,
	maxWeight: number?,
}

export type InventorySnapshotData = {
	personal: BagSnapshotPayload,
	enchant: BagSnapshotPayload,
	family: BagSnapshotPayload,
	equipped: { [string]: InventoryItemPayload },
	gold: number,
	travelerCoins: number,
}

export type InventoryMoveIntentValidation = {
	ok: boolean,
	uid: string?,
	from: BagName?,
	to: BagName?,
	reason: string?,
}

export type InventoryDiscardIntentValidation = {
	ok: boolean,
	uid: string?,
	from: BagName?,
	reason: string?,
}

export type InventorySplitIntentValidation = {
	ok: boolean,
	uid: string?,
	bag: BagName?,
	reason: string?,
}

export type InventorySortIntentValidation = {
	ok: boolean,
	bag: BagName?,
	reason: string?,
}

export type EquipmentIntentValidation = { ok: boolean, reason: string?, uid: string?, slot: string? }
export type CloseOnHitIntentValidation = { ok: boolean, enabled: boolean?, reason: string? }

export type InventoryActionResultData = {
	ok: boolean,
	action: InventoryActionKind,
	reason: string?,
}

export type LootGrantedPayload = {
	itemId: string,
	count: number,
}

export type LootRejectedPayload = {
	itemId: string,
	count: number,
	reason: string,
}

export type LootNoticeData = {
	granted: { LootGrantedPayload },
	rejected: { LootRejectedPayload },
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
local INVENTORY_SNAPSHOT_KEYS = {
	v = true,
	personal = true,
	enchant = true,
	family = true,
	equipped = true,
	gold = true,
	travelerCoins = true,
}
local BAG_SNAPSHOT_KEYS = {
	items = true,
	usedSlots = true,
	maxSlots = true,
	usedWeight = true,
	maxWeight = true,
}
local INVENTORY_MOVE_KEYS = { v = true, uid = true, from = true, to = true }
local INVENTORY_DISCARD_KEYS = { v = true, uid = true, from = true }
local INVENTORY_SPLIT_KEYS = { v = true, uid = true, bag = true }
local INVENTORY_SORT_KEYS = { v = true, bag = true }
local EQUIP_KEYS = { v = true, uid = true, slot = true }
local UNEQUIP_KEYS = { v = true, slot = true }
local CLOSE_ON_HIT_KEYS = { v = true, enabled = true }
local ITEM_KEYS = { uid = true, itemId = true, count = true }
local INVENTORY_ACTION_RESULT_KEYS = { v = true, ok = true, action = true, reason = true }
local BAG_NAMES: { [string]: boolean } = {
	personal = true,
	enchant = true,
	family = true,
}
local INVENTORY_ACTION_KINDS: { [string]: boolean } = {
	move = true,
	discard = true,
	split = true,
	sort = true,
	equip = true,
	unequip = true,
}
local LOOT_NOTICE_KEYS = { v = true, granted = true, rejected = true }
local RESPAWN_CHOOSE_KEYS = { v = true, choice = true }
local RESPAWN_OPTIONS_KEYS = {
	v = true,
	deathPointAvailable = true,
	deathPointReason = true,
	deathPointWait = true,
	reviveItemName = true,
	reviveItemRequired = true,
	reviveItemOwned = true,
	expLost = true,
	safeZoneName = true,
	safeZoneWait = true,
	villageName = true,
	villageWait = true,
	autoTimeout = true,
}
local RESPAWN_CHOICES: { [string]: boolean } = {
	DeathPoint = true,
	SafeZone = true,
	Village = true,
}
local MAX_TARGET_ID_LENGTH = 64
local DODGE_APPROVED_KEYS = { v = true, direction = true, style = true }
local DODGE_STYLES: { [string]: boolean } = {
	Step = true,
	Roll = true,
}

local function isDodgeStyle(value: any): boolean
	return type(value) == "string" and DODGE_STYLES[value] == true
end

local function isRespawnChoice(value: any): boolean
	return type(value) == "string" and RESPAWN_CHOICES[value] == true
end

local function isBagName(value: any): boolean
	return type(value) == "string" and BAG_NAMES[value] == true
end

local function isInventoryActionKind(value: any): boolean
	return type(value) == "string" and INVENTORY_ACTION_KINDS[value] == true
end

local function isFiniteNonNegative(value: any): boolean
	return type(value) == "number" and value >= 0 and value == value and value ~= math.huge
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

	if not supportedVersion(payload.v) then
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

	if not supportedVersion(payload.v) then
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

	if not supportedVersion(payload.v) then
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

	if not supportedVersion(payload.v) then
		return { ok = false, reason = "unsupported_version" }
	end

	if type(payload.targetId) ~= "string" or #payload.targetId == 0 or #payload.targetId > MAX_TARGET_ID_LENGTH then
		return { ok = false, reason = "invalid_target_id" }
	end

	return { ok = true, targetId = payload.targetId }
end

-- RespawnChooseIntent: ต้องเป็น { v = PAYLOAD_VERSION, choice = "DeathPoint" | "SafeZone" | "Village" } เท่านั้น (ห้ามส่งพิกัด)
function RemoteProtocol.ValidateRespawnChooseIntent(payload: any): RespawnChooseIntentValidation
	if type(payload) ~= "table" then
		return { ok = false, reason = "payload_not_table" }
	end

	local keysOk, keysReason = hasOnlyKeys(payload, RESPAWN_CHOOSE_KEYS)
	if not keysOk then
		return { ok = false, reason = keysReason or "unexpected_field" }
	end

	if not supportedVersion(payload.v) then
		return { ok = false, reason = "unsupported_version" }
	end

	if not isRespawnChoice(payload.choice) then
		return { ok = false, reason = "invalid_choice" }
	end

	return { ok = true, choice = payload.choice :: RespawnChoice }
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

function RemoteProtocol.BuildRespawnChooseIntent(choice: RespawnChoice): { v: number, choice: RespawnChoice }
	assert(isRespawnChoice(choice), "RemoteProtocol.BuildRespawnChooseIntent: invalid choice")
	return { v = RemoteProtocol.PAYLOAD_VERSION, choice = choice }
end

local function validReviveCost(data: any): boolean
	return type(data.reviveItemName) == "string"
		and #data.reviveItemName > 0
		and #data.reviveItemName <= 64
		and isFiniteNonNegative(data.reviveItemRequired)
		and data.reviveItemRequired > 0
		and data.reviveItemRequired % 1 == 0
		and isFiniteNonNegative(data.reviveItemOwned)
		and data.reviveItemOwned % 1 == 0
		and isFiniteNonNegative(data.expLost)
		and data.expLost % 1 == 0
		and (not data.deathPointAvailable or data.reviveItemOwned >= data.reviveItemRequired)
end

-- Server: ห่อตัวเลือกจุดเกิดใหม่เป็น payload Respawn:Options
function RemoteProtocol.EncodeRespawnOptions(data: RespawnOptionsData): { [string]: any }
	assert(validReviveCost(data), "RemoteProtocol.EncodeRespawnOptions: invalid revive cost")
	assert(
		type(data.deathPointAvailable) == "boolean",
		"RemoteProtocol.EncodeRespawnOptions: invalid deathPointAvailable"
	)
	assert(type(data.deathPointReason) == "string", "RemoteProtocol.EncodeRespawnOptions: invalid deathPointReason")
	assert(
		type(data.deathPointWait) == "number" and data.deathPointWait >= 0,
		"RemoteProtocol.EncodeRespawnOptions: invalid deathPointWait"
	)
	assert(type(data.safeZoneName) == "string", "RemoteProtocol.EncodeRespawnOptions: invalid safeZoneName")
	assert(
		type(data.safeZoneWait) == "number" and data.safeZoneWait >= 0,
		"RemoteProtocol.EncodeRespawnOptions: invalid safeZoneWait"
	)
	assert(type(data.villageName) == "string", "RemoteProtocol.EncodeRespawnOptions: invalid villageName")
	assert(
		type(data.villageWait) == "number" and data.villageWait >= 0,
		"RemoteProtocol.EncodeRespawnOptions: invalid villageWait"
	)
	assert(
		type(data.autoTimeout) == "number" and data.autoTimeout > 0,
		"RemoteProtocol.EncodeRespawnOptions: invalid autoTimeout"
	)
	return {
		v = RemoteProtocol.PAYLOAD_VERSION,
		deathPointAvailable = data.deathPointAvailable,
		deathPointReason = data.deathPointReason,
		deathPointWait = data.deathPointWait,
		reviveItemName = data.reviveItemName,
		reviveItemRequired = data.reviveItemRequired,
		reviveItemOwned = data.reviveItemOwned,
		expLost = data.expLost,
		safeZoneName = data.safeZoneName,
		safeZoneWait = data.safeZoneWait,
		villageName = data.villageName,
		villageWait = data.villageWait,
		autoTimeout = data.autoTimeout,
	}
end

-- Client: ตรวจ payload Respawn:Options — คืน nil ถ้าไม่ผ่าน
function RemoteProtocol.DecodeRespawnOptions(payload: any): RespawnOptionsData?
	if type(payload) ~= "table" or not hasOnlyKeys(payload, RESPAWN_OPTIONS_KEYS) then
		return nil
	end
	if not supportedVersion(payload.v) then
		return nil
	end
	local legacy = payload.v == 8
	if legacy then
		if
			payload.reviveItemName ~= nil
			or payload.reviveItemRequired ~= nil
			or payload.reviveItemOwned ~= nil
			or payload.expLost ~= nil
		then
			return nil
		end
	elseif not validReviveCost(payload) then
		return nil
	end
	if
		type(payload.deathPointAvailable) ~= "boolean"
		or type(payload.deathPointReason) ~= "string"
		or not isFiniteNonNegative(payload.deathPointWait)
		or type(payload.safeZoneName) ~= "string"
		or not isFiniteNonNegative(payload.safeZoneWait)
		or type(payload.villageName) ~= "string"
		or not isFiniteNonNegative(payload.villageWait)
		or not isFiniteNonNegative(payload.autoTimeout)
		or payload.autoTimeout <= 0
	then
		return nil
	end
	return {
		deathPointAvailable = payload.deathPointAvailable,
		deathPointReason = payload.deathPointReason,
		deathPointWait = payload.deathPointWait,
		reviveItemName = if legacy then "" else payload.reviveItemName,
		reviveItemRequired = if legacy then 0 else payload.reviveItemRequired,
		reviveItemOwned = if legacy then 0 else payload.reviveItemOwned,
		expLost = if legacy then 0 else payload.expLost,
		safeZoneName = payload.safeZoneName,
		safeZoneWait = payload.safeZoneWait,
		villageName = payload.villageName,
		villageWait = payload.villageWait,
		autoTimeout = payload.autoTimeout,
	}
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

	if not supportedVersion(payload.v) then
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
	if not supportedVersion(payload.v) then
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

local function encodeBagSnapshot(bag: BagSnapshotPayload, bagLabel: string): BagSnapshotPayload
	assert(type(bag) == "table", "RemoteProtocol.EncodeInventorySnapshot: invalid " .. bagLabel)
	assert(type(bag.items) == "table", "RemoteProtocol.EncodeInventorySnapshot: invalid items in " .. bagLabel)
	assert(
		isFiniteNonNegative(bag.usedSlots),
		"RemoteProtocol.EncodeInventorySnapshot: invalid usedSlots in " .. bagLabel
	)
	assert(
		bag.maxSlots == nil or (type(bag.maxSlots) == "number" and bag.maxSlots >= 1),
		"RemoteProtocol.EncodeInventorySnapshot: invalid maxSlots in " .. bagLabel
	)
	assert(
		isFiniteNonNegative(bag.usedWeight),
		"RemoteProtocol.EncodeInventorySnapshot: invalid usedWeight in " .. bagLabel
	)
	assert(
		bag.maxWeight == nil or (type(bag.maxWeight) == "number" and bag.maxWeight >= 1),
		"RemoteProtocol.EncodeInventorySnapshot: invalid maxWeight in " .. bagLabel
	)

	local itemsCopy: { InventoryItemPayload } = {}
	for _, item in bag.items do
		table.insert(itemsCopy, {
			uid = item.uid,
			itemId = item.itemId,
			count = item.count,
		})
	end

	return {
		items = itemsCopy,
		usedSlots = bag.usedSlots,
		maxSlots = bag.maxSlots,
		usedWeight = bag.usedWeight,
		maxWeight = bag.maxWeight,
	}
end

local function decodeBagSnapshot(raw: any): BagSnapshotPayload?
	if type(raw) ~= "table" or not hasOnlyKeys(raw, BAG_SNAPSHOT_KEYS) then
		return nil
	end
	if
		type(raw.items) ~= "table"
		or not isFiniteNonNegative(raw.usedSlots)
		or not isFiniteNonNegative(raw.usedWeight)
	then
		return nil
	end
	if raw.maxSlots ~= nil and (type(raw.maxSlots) ~= "number" or raw.maxSlots < 1 or raw.maxSlots == math.huge) then
		return nil
	end
	if
		raw.maxWeight ~= nil and (type(raw.maxWeight) ~= "number" or raw.maxWeight < 1 or raw.maxWeight == math.huge)
	then
		return nil
	end

	local items: { InventoryItemPayload } = {}
	for index, entry in raw.items do
		if
			index ~= #items + 1
			or type(entry) ~= "table"
			or not hasOnlyKeys(entry, ITEM_KEYS)
			or type(entry.uid) ~= "string"
			or #entry.uid == 0
			or type(entry.itemId) ~= "string"
			or #entry.itemId == 0
			or type(entry.count) ~= "number"
			or entry.count < 1
			or entry.count % 1 ~= 0
			or entry.count == math.huge
		then
			return nil
		end
		table.insert(items, {
			uid = entry.uid,
			itemId = entry.itemId,
			count = entry.count,
		})
	end

	return {
		items = items,
		usedSlots = raw.usedSlots,
		maxSlots = raw.maxSlots,
		usedWeight = raw.usedWeight,
		maxWeight = raw.maxWeight,
	}
end

-- Server: ตรวจ payload Inventory:MoveIntent จาก Client
function RemoteProtocol.ValidateInventoryMoveIntent(payload: any): InventoryMoveIntentValidation
	if type(payload) ~= "table" then
		return { ok = false, reason = "payload_not_table" }
	end
	local keysOk, keysReason = hasOnlyKeys(payload, INVENTORY_MOVE_KEYS)
	if not keysOk then
		return { ok = false, reason = keysReason }
	end
	if not supportedVersion(payload.v) then
		return { ok = false, reason = "invalid_version" }
	end
	if type(payload.uid) ~= "string" or #payload.uid == 0 or #payload.uid > MAX_TARGET_ID_LENGTH then
		return { ok = false, reason = "invalid_uid" }
	end
	if not isBagName(payload.from) or not isBagName(payload.to) then
		return { ok = false, reason = "invalid_bag" }
	end
	return {
		ok = true,
		uid = payload.uid,
		from = payload.from :: BagName,
		to = payload.to :: BagName,
	}
end

function RemoteProtocol.BuildInventoryMoveIntent(
	uid: string,
	from: BagName,
	to: BagName
): { v: number, uid: string, from: BagName, to: BagName }
	assert(type(uid) == "string" and #uid > 0 and #uid <= MAX_TARGET_ID_LENGTH, "invalid uid")
	assert(isBagName(from) and isBagName(to), "invalid bag")
	return { v = RemoteProtocol.PAYLOAD_VERSION, uid = uid, from = from, to = to }
end

-- Server: ตรวจ payload Inventory:DiscardIntent จาก Client
function RemoteProtocol.ValidateInventoryDiscardIntent(payload: any): InventoryDiscardIntentValidation
	if type(payload) ~= "table" then
		return { ok = false, reason = "payload_not_table" }
	end
	local keysOk, keysReason = hasOnlyKeys(payload, INVENTORY_DISCARD_KEYS)
	if not keysOk then
		return { ok = false, reason = keysReason }
	end
	if not supportedVersion(payload.v) then
		return { ok = false, reason = "invalid_version" }
	end
	if type(payload.uid) ~= "string" or #payload.uid == 0 or #payload.uid > MAX_TARGET_ID_LENGTH then
		return { ok = false, reason = "invalid_uid" }
	end
	if not isBagName(payload.from) then
		return { ok = false, reason = "invalid_bag" }
	end
	return {
		ok = true,
		uid = payload.uid,
		from = payload.from :: BagName,
	}
end

function RemoteProtocol.BuildInventoryDiscardIntent(
	uid: string,
	from: BagName
): { v: number, uid: string, from: BagName }
	assert(type(uid) == "string" and #uid > 0 and #uid <= MAX_TARGET_ID_LENGTH, "invalid uid")
	assert(isBagName(from), "invalid bag")
	return { v = RemoteProtocol.PAYLOAD_VERSION, uid = uid, from = from }
end

-- Server: ตรวจ payload Inventory:SplitIntent จาก Client
function RemoteProtocol.ValidateInventorySplitIntent(payload: any): InventorySplitIntentValidation
	if type(payload) ~= "table" then
		return { ok = false, reason = "payload_not_table" }
	end
	local keysOk, keysReason = hasOnlyKeys(payload, INVENTORY_SPLIT_KEYS)
	if not keysOk then
		return { ok = false, reason = keysReason }
	end
	if not supportedVersion(payload.v) then
		return { ok = false, reason = "invalid_version" }
	end
	if type(payload.uid) ~= "string" or #payload.uid == 0 or #payload.uid > MAX_TARGET_ID_LENGTH then
		return { ok = false, reason = "invalid_uid" }
	end
	if not isBagName(payload.bag) then
		return { ok = false, reason = "invalid_bag" }
	end
	return {
		ok = true,
		uid = payload.uid,
		bag = payload.bag :: BagName,
	}
end

function RemoteProtocol.BuildInventorySplitIntent(uid: string, bag: BagName): { v: number, uid: string, bag: BagName }
	assert(type(uid) == "string" and #uid > 0 and #uid <= MAX_TARGET_ID_LENGTH, "invalid uid")
	assert(isBagName(bag), "invalid bag")
	return { v = RemoteProtocol.PAYLOAD_VERSION, uid = uid, bag = bag }
end

-- Server: ตรวจ payload Inventory:SortIntent จาก Client
function RemoteProtocol.ValidateInventorySortIntent(payload: any): InventorySortIntentValidation
	if type(payload) ~= "table" then
		return { ok = false, reason = "payload_not_table" }
	end
	local keysOk, keysReason = hasOnlyKeys(payload, INVENTORY_SORT_KEYS)
	if not keysOk then
		return { ok = false, reason = keysReason }
	end
	if not supportedVersion(payload.v) then
		return { ok = false, reason = "invalid_version" }
	end
	if not isBagName(payload.bag) then
		return { ok = false, reason = "invalid_bag" }
	end
	return {
		ok = true,
		bag = payload.bag :: BagName,
	}
end

function RemoteProtocol.BuildInventorySortIntent(bag: BagName): { v: number, bag: BagName }
	assert(isBagName(bag), "invalid bag")
	return { v = RemoteProtocol.PAYLOAD_VERSION, bag = bag }
end

local function validateEquipment(payload: any, equip: boolean): EquipmentIntentValidation
	if type(payload) ~= "table" then
		return { ok = false, reason = "payload_not_table" }
	end
	if not hasOnlyKeys(payload, if equip then EQUIP_KEYS else UNEQUIP_KEYS) then
		return { ok = false, reason = "unexpected_field" }
	end
	if payload.v ~= RemoteProtocol.PAYLOAD_VERSION then
		return { ok = false, reason = "invalid_version" }
	end
	if type(payload.slot) ~= "string" or not Equipment.BY_ID[payload.slot] then
		return { ok = false, reason = "invalid_slot" }
	end
	if equip and (type(payload.uid) ~= "string" or #payload.uid == 0 or #payload.uid > MAX_TARGET_ID_LENGTH) then
		return { ok = false, reason = "invalid_uid" }
	end
	return { ok = true, uid = payload.uid, slot = payload.slot }
end

function RemoteProtocol.ValidateEquipIntent(payload: any): EquipmentIntentValidation
	return validateEquipment(payload, true)
end

function RemoteProtocol.ValidateUnequipIntent(payload: any): EquipmentIntentValidation
	return validateEquipment(payload, false)
end

function RemoteProtocol.BuildEquipIntent(uid: string, slot: string)
	local payload = { v = RemoteProtocol.PAYLOAD_VERSION, uid = uid, slot = slot }
	assert(RemoteProtocol.ValidateEquipIntent(payload).ok, "invalid equip intent")
	return payload
end

function RemoteProtocol.BuildUnequipIntent(slot: string)
	local payload = { v = RemoteProtocol.PAYLOAD_VERSION, slot = slot }
	assert(RemoteProtocol.ValidateUnequipIntent(payload).ok, "invalid unequip intent")
	return payload
end

function RemoteProtocol.ValidateCloseOnHitIntent(payload: any): CloseOnHitIntentValidation
	if type(payload) ~= "table" then
		return { ok = false, reason = "payload_not_table" }
	end
	if not hasOnlyKeys(payload, CLOSE_ON_HIT_KEYS) then
		return { ok = false, reason = "unexpected_field" }
	end
	if payload.v ~= RemoteProtocol.PAYLOAD_VERSION then
		return { ok = false, reason = "invalid_version" }
	end
	if type(payload.enabled) ~= "boolean" then
		return { ok = false, reason = "invalid_enabled" }
	end
	return { ok = true, enabled = payload.enabled }
end

function RemoteProtocol.BuildCloseOnHitIntent(enabled: boolean): { v: number, enabled: boolean }
	local payload = { v = RemoteProtocol.PAYLOAD_VERSION, enabled = enabled }
	assert(RemoteProtocol.ValidateCloseOnHitIntent(payload).ok, "invalid closeOnHit intent")
	return payload
end

-- Server: ห่อผลการจัดการไอเทมเป็น payload Inventory:ActionResult
function RemoteProtocol.EncodeInventoryActionResult(data: InventoryActionResultData): { [string]: any }
	assert(type(data.ok) == "boolean", "RemoteProtocol.EncodeInventoryActionResult: invalid ok")
	assert(isInventoryActionKind(data.action), "RemoteProtocol.EncodeInventoryActionResult: invalid action")
	assert(
		data.reason == nil or (type(data.reason) == "string" and #data.reason > 0),
		"RemoteProtocol.EncodeInventoryActionResult: invalid reason"
	)
	return {
		v = RemoteProtocol.PAYLOAD_VERSION,
		ok = data.ok,
		action = data.action,
		reason = data.reason,
	}
end

-- Client: ตรวจ payload Inventory:ActionResult — คืน nil ถ้าไม่ผ่าน
function RemoteProtocol.DecodeInventoryActionResult(payload: any): InventoryActionResultData?
	if type(payload) ~= "table" or not hasOnlyKeys(payload, INVENTORY_ACTION_RESULT_KEYS) then
		return nil
	end
	if payload.v == 8 and (payload.action == "equip" or payload.action == "unequip") then
		return nil
	end
	if not supportedVersion(payload.v) then
		return nil
	end
	if type(payload.ok) ~= "boolean" or not isInventoryActionKind(payload.action) then
		return nil
	end
	if payload.reason ~= nil and (type(payload.reason) ~= "string" or #payload.reason == 0) then
		return nil
	end
	return {
		ok = payload.ok,
		action = payload.action :: InventoryActionKind,
		reason = payload.reason,
	}
end

local function copyEquipped(
	raw: any,
	personal: BagSnapshotPayload,
	enchant: BagSnapshotPayload,
	family: BagSnapshotPayload
): { [string]: InventoryItemPayload }?
	if type(raw) ~= "table" then
		return nil
	end
	local result: { [string]: InventoryItemPayload } = {}
	local seen: { [string]: boolean } = {}
	for slot, entry in raw do
		if not EquipmentModel.Matches(slot, entry) or seen[entry.uid] then
			return nil
		end
		seen[entry.uid] = true
		result[slot] = table.clone(entry)
	end
	for _, entries in { personal.items, enchant.items, family.items } do
		for _, entry in entries do
			if seen[entry.uid] then
				return nil
			end
		end
	end
	return result
end

-- Server: ห่อข้อมูลกระเป๋า 3 ชนิด + อุปกรณ์ + เงิน เป็น payload Inventory:Snapshot
function RemoteProtocol.EncodeInventorySnapshot(data: InventorySnapshotData): { [string]: any }
	assert(
		isFiniteNonNegative(data.gold) and data.gold % 1 == 0,
		"RemoteProtocol.EncodeInventorySnapshot: invalid gold"
	)
	assert(
		isFiniteNonNegative(data.travelerCoins) and data.travelerCoins % 1 == 0,
		"RemoteProtocol.EncodeInventorySnapshot: invalid travelerCoins"
	)

	return {
		v = RemoteProtocol.PAYLOAD_VERSION,
		personal = encodeBagSnapshot(data.personal, "personal"),
		enchant = encodeBagSnapshot(data.enchant, "enchant"),
		family = encodeBagSnapshot(data.family, "family"),
		equipped = assert(copyEquipped(data.equipped, data.personal, data.enchant, data.family), "invalid equipment"),
		gold = data.gold,
		travelerCoins = data.travelerCoins,
	}
end

-- Client: ตรวจ payload Inventory:Snapshot — คืน nil ถ้าไม่ผ่าน
function RemoteProtocol.DecodeInventorySnapshot(payload: any): InventorySnapshotData?
	if type(payload) ~= "table" or not hasOnlyKeys(payload, INVENTORY_SNAPSHOT_KEYS) then
		return nil
	end
	if not supportedVersion(payload.v) then
		return nil
	end
	if not isFiniteNonNegative(payload.gold) or payload.gold % 1 ~= 0 then
		return nil
	end
	if not isFiniteNonNegative(payload.travelerCoins) or payload.travelerCoins % 1 ~= 0 then
		return nil
	end

	local personal = decodeBagSnapshot(payload.personal)
	local enchant = decodeBagSnapshot(payload.enchant)
	local family = decodeBagSnapshot(payload.family)
	if personal == nil or enchant == nil or family == nil then
		return nil
	end
	if payload.v == 8 and payload.equipped ~= nil then
		return nil
	end
	local equipped = if payload.v == 8 then {} else copyEquipped(payload.equipped, personal, enchant, family)
	if not equipped then
		return nil
	end

	return {
		personal = personal,
		enchant = enchant,
		family = family,
		equipped = equipped,
		gold = payload.gold,
		travelerCoins = payload.travelerCoins,
	}
end

-- Server: ห่อแจ้งเตือนผลดรอปเป็น payload Loot:Notice
function RemoteProtocol.EncodeLootNotice(data: LootNoticeData): { [string]: any }
	assert(type(data.granted) == "table", "RemoteProtocol.EncodeLootNotice: invalid granted")
	assert(type(data.rejected) == "table", "RemoteProtocol.EncodeLootNotice: invalid rejected")

	local grantedCopy: { LootGrantedPayload } = {}
	for _, entry in data.granted do
		table.insert(grantedCopy, { itemId = entry.itemId, count = entry.count })
	end
	local rejectedCopy: { LootRejectedPayload } = {}
	for _, entry in data.rejected do
		table.insert(rejectedCopy, { itemId = entry.itemId, count = entry.count, reason = entry.reason })
	end

	return {
		v = RemoteProtocol.PAYLOAD_VERSION,
		granted = grantedCopy,
		rejected = rejectedCopy,
	}
end

-- Client: ตรวจ payload Loot:Notice — คืน nil ถ้าไม่ผ่าน
function RemoteProtocol.DecodeLootNotice(payload: any): LootNoticeData?
	if type(payload) ~= "table" or not hasOnlyKeys(payload, LOOT_NOTICE_KEYS) then
		return nil
	end
	if not supportedVersion(payload.v) then
		return nil
	end
	if type(payload.granted) ~= "table" or type(payload.rejected) ~= "table" then
		return nil
	end

	local granted: { LootGrantedPayload } = {}
	for _, entry: any in ipairs(payload.granted) do
		if type(entry) ~= "table" or type(entry.itemId) ~= "string" or type(entry.count) ~= "number" then
			return nil
		end
		table.insert(granted, { itemId = entry.itemId, count = entry.count })
	end

	local rejected: { LootRejectedPayload } = {}
	for _, entry: any in ipairs(payload.rejected) do
		if
			type(entry) ~= "table"
			or type(entry.itemId) ~= "string"
			or type(entry.count) ~= "number"
			or type(entry.reason) ~= "string"
		then
			return nil
		end
		table.insert(rejected, { itemId = entry.itemId, count = entry.count, reason = entry.reason })
	end

	return {
		granted = granted,
		rejected = rejected,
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

	if not supportedVersion(payload.v) then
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
