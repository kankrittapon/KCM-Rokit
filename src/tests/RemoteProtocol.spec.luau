--!strict
local Balance = require("../shared/Config/Balance")
local RemoteProtocol = require("../shared/Net/RemoteProtocol")

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
end

local function makeSnapshot()
	return {
		level = 5,
		exp = 120,
		maxHp = 1260,
		maxMp = 380,
		maxStamina = 1080,
		maxWeight = 530,
		currentHp = 1200,
		currentMp = 300,
		currentStamina = 1020.5,
		exhausted = false,
		sprinting = true,
		attacking = false,
		moveSpeed = 24,
		healthLevel = 3,
		breathLevel = 4,
		strengthLevel = 2,
	}
end

local suite = {}

function suite.run()
	check(RemoteProtocol.PAYLOAD_VERSION == 1)
	check(Balance.Net.SNAPSHOT_INTERVAL_SECONDS > 0)

	-- SprintIntent: payload ถูกต้อง
	local validation = RemoteProtocol.ValidateSprintIntent({ v = 1, sprinting = true })
	check(validation.ok and validation.sprinting == true and validation.reason == nil)
	validation = RemoteProtocol.ValidateSprintIntent({ v = 1, sprinting = false })
	check(validation.ok and validation.sprinting == false)

	-- SprintIntent: payload ผิดรูปแบบทั้งหมดต้อง reject
	validation = RemoteProtocol.ValidateSprintIntent(nil)
	check(not validation.ok and validation.reason == "payload_not_table")
	validation = RemoteProtocol.ValidateSprintIntent("sprint")
	check(not validation.ok and validation.reason == "payload_not_table")
	validation = RemoteProtocol.ValidateSprintIntent({ v = 2, sprinting = true })
	check(not validation.ok and validation.reason == "unsupported_version")
	validation = RemoteProtocol.ValidateSprintIntent({ sprinting = true })
	check(not validation.ok and validation.reason == "unsupported_version")
	validation = RemoteProtocol.ValidateSprintIntent({ v = "1", sprinting = true })
	check(not validation.ok and validation.reason == "unsupported_version")
	validation = RemoteProtocol.ValidateSprintIntent({ v = 1, sprinting = 1 })
	check(not validation.ok and validation.reason == "invalid_sprinting")
	validation = RemoteProtocol.ValidateSprintIntent({ v = 1, sprinting = "true" })
	check(not validation.ok and validation.reason == "invalid_sprinting")
	validation = RemoteProtocol.ValidateSprintIntent({ v = 1 })
	check(not validation.ok and validation.reason == "invalid_sprinting")
	validation = RemoteProtocol.ValidateSprintIntent({ v = 1, sprinting = true, speed = 99 })
	check(not validation.ok and validation.reason == "unexpected_field")
	validation = RemoteProtocol.ValidateSprintIntent({ v = 1, sprinting = true, [1] = "x" })
	check(not validation.ok and validation.reason == "unexpected_field")

	-- Dodge intent: { v = 1 } เท่านั้น
	local empty = RemoteProtocol.ValidateEmptyIntent({ v = 1 })
	check(empty.ok and empty.reason == nil)
	empty = RemoteProtocol.ValidateEmptyIntent({ v = 1, cost = 0 })
	check(not empty.ok and empty.reason == "unexpected_field")
	empty = RemoteProtocol.ValidateEmptyIntent({})
	check(not empty.ok and empty.reason == "unsupported_version")
	empty = RemoteProtocol.ValidateEmptyIntent("dodge")
	check(not empty.ok and empty.reason == "payload_not_table")

	-- Build → Validate ต้องผ่าน round-trip
	validation = RemoteProtocol.ValidateSprintIntent(RemoteProtocol.BuildSprintIntent(true))
	check(validation.ok and validation.sprinting == true)
	check(RemoteProtocol.ValidateEmptyIntent(RemoteProtocol.BuildEmptyIntent()).ok)
	check(not pcall(function()
		RemoteProtocol.BuildSprintIntent("yes" :: any)
	end))

	-- Encode / Decode snapshot
	local snapshot = makeSnapshot()
	local encoded = RemoteProtocol.EncodeSnapshot(snapshot)
	check(encoded.v == 1 and encoded.level == 5 and encoded.sprinting == true)
	check(encoded.currentStamina == 1020.5 and encoded.healthLevel == 3)

	local decoded = RemoteProtocol.DecodeSnapshot(encoded)
	check(decoded ~= nil)
	check(decoded.level == 5 and decoded.exp == 120 and decoded.sprinting == true)
	check(decoded.currentStamina == 1020.5 and decoded.exhausted == false)

	-- Decode ต้อง reject payload เสีย
	check(RemoteProtocol.DecodeSnapshot(nil) == nil)
	check(RemoteProtocol.DecodeSnapshot({ v = 1 }) == nil)
	local extra = RemoteProtocol.EncodeSnapshot(snapshot)
	extra.injected = true
	check(RemoteProtocol.DecodeSnapshot(extra) == nil)
	local wrongType = RemoteProtocol.EncodeSnapshot(snapshot)
	wrongType.currentStamina = "full"
	check(RemoteProtocol.DecodeSnapshot(wrongType) == nil)
	local wrongVersion = RemoteProtocol.EncodeSnapshot(snapshot)
	wrongVersion.v = 2
	check(RemoteProtocol.DecodeSnapshot(wrongVersion) == nil)

	-- Encode ต้อง error ถ้า snapshot ขาด field (programmer error)
	local broken: any = makeSnapshot()
	broken.currentStamina = nil
	check(not pcall(function()
		RemoteProtocol.EncodeSnapshot(broken)
	end))

	-- SnapshotChanged: ครั้งแรก/ค่าเปลี่ยน → true, ค่าเท่าเดิม → false
	check(RemoteProtocol.SnapshotChanged(nil, snapshot) == true)
	check(RemoteProtocol.SnapshotChanged(makeSnapshot(), snapshot) == false)
	local changed = makeSnapshot()
	changed.currentStamina = 1021
	check(RemoteProtocol.SnapshotChanged(makeSnapshot(), changed) == true)
	changed = makeSnapshot()
	changed.exhausted = true
	check(RemoteProtocol.SnapshotChanged(makeSnapshot(), changed) == true)
	changed = makeSnapshot()
	changed.level = 6
	check(RemoteProtocol.SnapshotChanged(makeSnapshot(), changed) == true)
	changed = makeSnapshot()
	changed.moveSpeed = 30
	check(RemoteProtocol.SnapshotChanged(makeSnapshot(), changed) == true)
end

return suite
