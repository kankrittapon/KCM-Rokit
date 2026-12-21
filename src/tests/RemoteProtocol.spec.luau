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
	local v = RemoteProtocol.PAYLOAD_VERSION
	check(v == 2)
	check(Balance.Net.SNAPSHOT_INTERVAL_SECONDS > 0)

	-- SprintIntent: payload ถูกต้อง
	local validation = RemoteProtocol.ValidateSprintIntent({ v = v, sprinting = true })
	check(validation.ok and validation.sprinting == true and validation.reason == nil)
	validation = RemoteProtocol.ValidateSprintIntent({ v = v, sprinting = false })
	check(validation.ok and validation.sprinting == false)

	-- SprintIntent: payload ผิดรูปแบบทั้งหมดต้อง reject
	validation = RemoteProtocol.ValidateSprintIntent(nil)
	check(not validation.ok and validation.reason == "payload_not_table")
	validation = RemoteProtocol.ValidateSprintIntent("sprint")
	check(not validation.ok and validation.reason == "payload_not_table")
	validation = RemoteProtocol.ValidateSprintIntent({ v = 1, sprinting = true })
	check(not validation.ok and validation.reason == "unsupported_version")
	validation = RemoteProtocol.ValidateSprintIntent({ sprinting = true })
	check(not validation.ok and validation.reason == "unsupported_version")
	validation = RemoteProtocol.ValidateSprintIntent({ v = "2", sprinting = true })
	check(not validation.ok and validation.reason == "unsupported_version")
	validation = RemoteProtocol.ValidateSprintIntent({ v = v, sprinting = 1 })
	check(not validation.ok and validation.reason == "invalid_sprinting")
	validation = RemoteProtocol.ValidateSprintIntent({ v = v, sprinting = "true" })
	check(not validation.ok and validation.reason == "invalid_sprinting")
	validation = RemoteProtocol.ValidateSprintIntent({ v = v })
	check(not validation.ok and validation.reason == "invalid_sprinting")
	validation = RemoteProtocol.ValidateSprintIntent({ v = v, sprinting = true, speed = 99 })
	check(not validation.ok and validation.reason == "unexpected_field")
	validation = RemoteProtocol.ValidateSprintIntent({ v = v, sprinting = true, [1] = "x" })
	check(not validation.ok and validation.reason == "unexpected_field")

	-- DodgeIntent: { v = 2, direction = "Forward" | "Back" | "Left" | "Right" } เท่านั้น
	for _, dir in { "Forward", "Back", "Left", "Right" } do
		local dodgeVal = RemoteProtocol.ValidateDodgeIntent({ v = v, direction = dir })
		check(dodgeVal.ok and dodgeVal.direction == dir and dodgeVal.reason == nil)
	end
	local badDodge = RemoteProtocol.ValidateDodgeIntent({ v = v, direction = "Up" })
	check(not badDodge.ok and badDodge.reason == "invalid_direction")
	badDodge = RemoteProtocol.ValidateDodgeIntent({ v = v, direction = 123 })
	check(not badDodge.ok and badDodge.reason == "invalid_direction")
	badDodge = RemoteProtocol.ValidateDodgeIntent({ v = v })
	check(not badDodge.ok and badDodge.reason == "invalid_direction")
	badDodge = RemoteProtocol.ValidateDodgeIntent({ v = 1, direction = "Back" })
	check(not badDodge.ok and badDodge.reason == "unsupported_version")
	badDodge = RemoteProtocol.ValidateDodgeIntent({ v = v, direction = "Back", distance = 50 })
	check(not badDodge.ok and badDodge.reason == "unexpected_field")
	badDodge = RemoteProtocol.ValidateDodgeIntent("dodge")
	check(not badDodge.ok and badDodge.reason == "payload_not_table")

	-- Build / Encode / Decode round-trip
	validation = RemoteProtocol.ValidateSprintIntent(RemoteProtocol.BuildSprintIntent(true))
	check(validation.ok and validation.sprinting == true)
	local dodgeBuilt = RemoteProtocol.BuildDodgeIntent("Left")
	local dodgeChecked = RemoteProtocol.ValidateDodgeIntent(dodgeBuilt)
	check(dodgeChecked.ok and dodgeChecked.direction == "Left")
	check(RemoteProtocol.DecodeDodgeApproved(RemoteProtocol.EncodeDodgeApproved("Right")) == "Right")
	check(RemoteProtocol.DecodeDodgeApproved({ v = v, direction = "Diagonal" }) == nil)
	check(RemoteProtocol.DecodeDodgeApproved({ v = 1, direction = "Back" }) == nil)
	check(not pcall(function()
		RemoteProtocol.BuildSprintIntent("yes" :: any)
	end))
	check(not pcall(function()
		RemoteProtocol.BuildDodgeIntent("Up" :: any)
	end))

	-- Encode / Decode snapshot
	local snapshot = makeSnapshot()
	local encoded = RemoteProtocol.EncodeSnapshot(snapshot)
	check(encoded.v == v and encoded.level == 5 and encoded.sprinting == true)
	check(encoded.currentStamina == 1020.5 and encoded.healthLevel == 3)

	local decoded = RemoteProtocol.DecodeSnapshot(encoded)
	check(decoded ~= nil)
	check(decoded.level == 5 and decoded.exp == 120 and decoded.sprinting == true)
	check(decoded.currentStamina == 1020.5 and decoded.exhausted == false)

	-- Decode ต้อง reject payload เสีย
	check(RemoteProtocol.DecodeSnapshot(nil) == nil)
	check(RemoteProtocol.DecodeSnapshot({ v = v }) == nil)
	local extra = RemoteProtocol.EncodeSnapshot(snapshot)
	extra.injected = true
	check(RemoteProtocol.DecodeSnapshot(extra) == nil)
	local wrongType = RemoteProtocol.EncodeSnapshot(snapshot)
	wrongType.currentStamina = "full"
	check(RemoteProtocol.DecodeSnapshot(wrongType) == nil)
	local wrongVersion = RemoteProtocol.EncodeSnapshot(snapshot)
	wrongVersion.v = 1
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
