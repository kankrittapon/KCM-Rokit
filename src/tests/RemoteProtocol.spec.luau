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
		skillPoints = 0,
		maxHp = 1260,
		maxMp = 380,
		maxStamina = 1080,
		maxWeight = 530,
		currentHp = 1200,
		currentMp = 300,
		currentStamina = 1020.5,
		exhausted = false,
		sprinting = true,
		crouching = false,
		attacking = false,
		moveSpeed = 24,
		ap = 25,
		dp = 10,
		accuracy = 60,
		evasion = 0,
		critScore = 25,
		karma = 0,
		healthLevel = 3,
		breathLevel = 4,
		strengthLevel = 2,
	}
end

local suite = {}

function suite.run()
	local v = RemoteProtocol.PAYLOAD_VERSION
	check(v == 9)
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
	validation = RemoteProtocol.ValidateSprintIntent({ v = 2, sprinting = true })
	check(not validation.ok and validation.reason == "unsupported_version")
	validation = RemoteProtocol.ValidateSprintIntent({ sprinting = true })
	check(not validation.ok and validation.reason == "unsupported_version")
	validation = RemoteProtocol.ValidateSprintIntent({ v = "3", sprinting = true })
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

	-- CrouchIntent: { v = 3, crouching = boolean } เท่านั้น
	local crouchVal = RemoteProtocol.ValidateCrouchIntent({ v = v, crouching = true })
	check(crouchVal.ok and crouchVal.crouching == true and crouchVal.reason == nil)
	crouchVal = RemoteProtocol.ValidateCrouchIntent({ v = v, crouching = false })
	check(crouchVal.ok and crouchVal.crouching == false)
	crouchVal = RemoteProtocol.ValidateCrouchIntent({ v = v, crouching = "yes" })
	check(not crouchVal.ok and crouchVal.reason == "invalid_crouching")
	crouchVal = RemoteProtocol.ValidateCrouchIntent({ v = 2, crouching = true })
	check(not crouchVal.ok and crouchVal.reason == "unsupported_version")
	crouchVal = RemoteProtocol.ValidateCrouchIntent({ v = v, crouching = true, speed = 8 })
	check(not crouchVal.ok and crouchVal.reason == "unexpected_field")

	-- DodgeIntent: { v = 3, direction = "Forward" | "Back" | "Left" | "Right" } เท่านั้น (ห้ามส่ง style จาก Client)
	for _, dir in { "Forward", "Back", "Left", "Right" } do
		local dodgeVal = RemoteProtocol.ValidateDodgeIntent({ v = v, direction = dir })
		check(dodgeVal.ok and dodgeVal.direction == dir and dodgeVal.reason == nil)
	end
	local badDodge = RemoteProtocol.ValidateDodgeIntent({ v = v, direction = "Up" })
	check(not badDodge.ok and badDodge.reason == "invalid_direction")
	badDodge = RemoteProtocol.ValidateDodgeIntent({ v = v, direction = "Forward", style = "Roll" })
	check(not badDodge.ok and badDodge.reason == "unexpected_field")
	badDodge = RemoteProtocol.ValidateDodgeIntent({ v = 2, direction = "Back" })
	check(not badDodge.ok and badDodge.reason == "unsupported_version")
	badDodge = RemoteProtocol.ValidateDodgeIntent("dodge")
	check(not badDodge.ok and badDodge.reason == "payload_not_table")

	-- BasicAttackIntent: { v = 3, targetId = non-empty string } เท่านั้น (ห้ามส่ง damage จาก Client)
	local atkVal = RemoteProtocol.ValidateBasicAttackIntent(RemoteProtocol.BuildBasicAttackIntent("zone_Melee_1"))
	check(atkVal.ok and atkVal.targetId == "zone_Melee_1")
	local badAtk = RemoteProtocol.ValidateBasicAttackIntent({ v = v, targetId = "" })
	check(not badAtk.ok and badAtk.reason == "invalid_target_id")
	badAtk = RemoteProtocol.ValidateBasicAttackIntent({ v = v, targetId = "m1", damage = 999 })
	check(not badAtk.ok and badAtk.reason == "unexpected_field")
	badAtk = RemoteProtocol.ValidateBasicAttackIntent({ v = 2, targetId = "m1" })
	check(not badAtk.ok and badAtk.reason == "unsupported_version")

	-- Build / Encode / Decode round-trip
	validation = RemoteProtocol.ValidateSprintIntent(RemoteProtocol.BuildSprintIntent(true))
	check(validation.ok and validation.sprinting == true)
	crouchVal = RemoteProtocol.ValidateCrouchIntent(RemoteProtocol.BuildCrouchIntent(true))
	check(crouchVal.ok and crouchVal.crouching == true)
	local dodgeBuilt = RemoteProtocol.BuildDodgeIntent("Left")
	local dodgeChecked = RemoteProtocol.ValidateDodgeIntent(dodgeBuilt)
	check(dodgeChecked.ok and dodgeChecked.direction == "Left")

	local approvedStep = RemoteProtocol.DecodeDodgeApproved(RemoteProtocol.EncodeDodgeApproved("Right", "Step"))
	check(approvedStep ~= nil and approvedStep.direction == "Right" and approvedStep.style == "Step")
	local approvedRoll = RemoteProtocol.DecodeDodgeApproved(RemoteProtocol.EncodeDodgeApproved("Forward", "Roll"))
	check(approvedRoll ~= nil and approvedRoll.direction == "Forward" and approvedRoll.style == "Roll")
	check(RemoteProtocol.DecodeDodgeApproved({ v = v, direction = "Forward", style = "Fly" }) == nil)
	check(RemoteProtocol.DecodeDodgeApproved({ v = v, direction = "Forward" }) == nil)
	check(RemoteProtocol.DecodeDodgeApproved({ v = 2, direction = "Back", style = "Step" }) == nil)

	check(not pcall(function()
		RemoteProtocol.BuildCrouchIntent("yes" :: any)
	end))
	check(not pcall(function()
		RemoteProtocol.EncodeDodgeApproved("Forward", "Flip" :: any)
	end))

	-- HitResult: Encode / Decode round-trip + reject payload เสีย
	local encodedHit = RemoteProtocol.EncodeHitResult({
		attackerId = "42",
		targetId = "starter_test_zone_Melee_1",
		damage = 32.5,
		crit = true,
		miss = false,
	})
	local decodedHit = RemoteProtocol.DecodeHitResult(encodedHit)
	check(
		decodedHit ~= nil
			and decodedHit.attackerId == "42"
			and decodedHit.damage == 32.5
			and decodedHit.crit
			and not decodedHit.miss
	)
	check(RemoteProtocol.DecodeHitResult({
		v = 3,
		attackerId = "42",
		targetId = "m1",
		damage = 10,
		crit = false,
		miss = false,
	}) == nil)
	check(RemoteProtocol.DecodeHitResult({
		v = v,
		attackerId = "42",
		targetId = "m1",
		damage = -5,
		crit = false,
		miss = false,
	}) == nil)
	check(RemoteProtocol.DecodeHitResult({
		v = v,
		attackerId = "42",
		targetId = "m1",
		damage = 10,
		crit = false,
		miss = false,
		extra = 1,
	}) == nil)

	-- InventorySnapshot (3 กระเป๋า + gold), MoveIntent, DiscardIntent, ActionResult & LootNotice
	local invEnc = RemoteProtocol.EncodeInventorySnapshot({
		equipped = { Ring2 = { uid = "r1", itemId = "tide_ring", count = 1 } },
		personal = {
			items = { { uid = "u1", itemId = "monster_hide", count = 5 } },
			usedSlots = 1,
			maxSlots = 50,
			usedWeight = 5,
			maxWeight = 515,
		},
		enchant = {
			items = { { uid = "e1", itemId = "enchant_stone", count = 2 } },
			usedSlots = 1,
			maxSlots = nil,
			usedWeight = 2,
			maxWeight = nil,
		},
		family = {
			items = {},
			usedSlots = 0,
			maxSlots = 50,
			usedWeight = 0,
			maxWeight = 500,
		},
		gold = 1250,
		travelerCoins = 340,
	})
	local invDec = RemoteProtocol.DecodeInventorySnapshot(invEnc)
	check(invDec ~= nil and invDec.equipped.Ring2.uid == "r1")
	local bad = table.clone(invEnc)
	bad.equipped = nil
	check(RemoteProtocol.DecodeInventorySnapshot(bad) == nil)
	local legacy = table.clone(bad)
	legacy.v = 8
	check(RemoteProtocol.DecodeInventorySnapshot(legacy) == nil)
	legacy.equipped = {}
	check(RemoteProtocol.DecodeInventorySnapshot(legacy) == nil)
	local oldSort = RemoteProtocol.ValidateInventorySortIntent({ v = 8, bag = "personal" })
	check(not oldSort.ok and oldSort.reason == "unsupported_version")
	check(RemoteProtocol.ValidateInventorySortIntent({ v = 8, extra = true }).reason == "unexpected_field")
	check(RemoteProtocol.DecodeInventoryActionResult({ v = 8, ok = false, action = "sort" }) == nil)
	check(RemoteProtocol.DecodeInventoryActionResult({ v = 8, ok = false, action = "equip" }) == nil)
	for _, field in { "maxSlots", "maxWeight" } do
		local invalid = table.clone(invEnc)
		invalid.personal = table.clone(invEnc.personal)
		invalid.personal[field] = 0 / 0
		check(not pcall(RemoteProtocol.EncodeInventorySnapshot, invalid))
	end
	local ring = invEnc.equipped.Ring2
	for _, equipped in
		{
			false,
			{ [1] = ring },
			{ Ring3 = ring },
			{ Gem1 = ring },
			{ Ring1 = ring, Ring2 = ring },
			{ Ring1 = { uid = "u1", itemId = "tide_ring", count = 1 } },
			{ Ring1 = { uid = "", itemId = "tide_ring", count = 1 } },
			{ Ring1 = { uid = "r1", itemId = "tide_ring", count = 2 } },
			{ Ring1 = { uid = "r1", itemId = "legacy", count = 1 } },
			{ Ring1 = { uid = "r1", itemId = "tide_ring", count = 1, ap = 99 } },
		}
	do
		bad.equipped = equipped
		check(RemoteProtocol.DecodeInventorySnapshot(bad) == nil)
	end
	for _, slot in { "Ring", "Gem0", "Gem17", "Artifact3", "", 1, false } do
		check(not RemoteProtocol.ValidateEquipIntent({ v = v, uid = "a", slot = slot }).ok)
		check(not RemoteProtocol.ValidateUnequipIntent({ v = v, slot = slot }).ok)
	end
	for _, uid in { "", 1, false, string.rep("a", 65) } do
		check(not RemoteProtocol.ValidateEquipIntent({ v = v, uid = uid, slot = "Ring1" }).ok)
	end
	check(not RemoteProtocol.ValidateEquipIntent({ v = v, slot = "Ring1" }).ok)
	check(not RemoteProtocol.ValidateEquipIntent({ v = v, uid = "a", slot = "Ring1", ap = 2 }).ok)
	check(not RemoteProtocol.ValidateUnequipIntent({ v = v, slot = "Ring1", uid = "a" }).ok)
	check(not RemoteProtocol.ValidateEquipIntent({ v = 8, uid = "a", slot = "Ring1" }).ok)
	check(not RemoteProtocol.ValidateUnequipIntent({ v = 8, slot = "Ring1" }).ok)
	check(
		invDec ~= nil
			and invDec.personal.usedSlots == 1
			and invDec.enchant.maxSlots == nil
			and invDec.family.maxWeight == 500
			and invDec.gold == 1250
			and invDec.travelerCoins == 340
	)
	check(RemoteProtocol.DecodeInventorySnapshot({ v = v, personal = "bad" }) == nil)
	local badCoins = table.clone(invEnc)
	badCoins.travelerCoins = -1
	check(RemoteProtocol.DecodeInventorySnapshot(badCoins) == nil)

	-- MoveIntent & DiscardIntent: ผ่าน + ปฏิเสธ payload แปลกปลอม
	local moveOk =
		RemoteProtocol.ValidateInventoryMoveIntent(RemoteProtocol.BuildInventoryMoveIntent("u1", "personal", "family"))
	check(moveOk.ok and moveOk.uid == "u1" and moveOk.from == "personal" and moveOk.to == "family")
	check(not RemoteProtocol.ValidateInventoryMoveIntent({ v = v, uid = "u1", from = "personal", to = "town" }).ok)
	check(not RemoteProtocol.ValidateInventoryMoveIntent({
		v = v,
		uid = "u1",
		from = "personal",
		to = "family",
		count = 999,
	}).ok)
	check(not RemoteProtocol.ValidateInventoryMoveIntent({ v = v, uid = "", from = "personal", to = "family" }).ok)
	check(not RemoteProtocol.ValidateInventoryMoveIntent({ v = 1, uid = "u1", from = "personal", to = "family" }).ok)

	local discOk =
		RemoteProtocol.ValidateInventoryDiscardIntent(RemoteProtocol.BuildInventoryDiscardIntent("u1", "personal"))
	check(discOk.ok and discOk.uid == "u1" and discOk.from == "personal")
	check(not RemoteProtocol.ValidateInventoryDiscardIntent({ v = v, uid = "u1", from = "bad" }).ok)
	check(not RemoteProtocol.ValidateInventoryDiscardIntent({ v = v, uid = "u1", from = "personal", extra = 1 }).ok)

	local split = RemoteProtocol.ValidateInventorySplitIntent(RemoteProtocol.BuildInventorySplitIntent("u1", "family"))
	check(split.ok and split.uid == "u1" and split.bag == "family")
	check(not RemoteProtocol.ValidateInventorySplitIntent(nil).ok)
	check(not RemoteProtocol.ValidateInventorySplitIntent({ v = 7, uid = "u1", bag = "personal" }).ok)
	check(not RemoteProtocol.ValidateInventorySplitIntent({ v = v, uid = "u1", bag = "bad" }).ok)
	check(not RemoteProtocol.ValidateInventorySplitIntent({ v = v, uid = "u1", bag = "personal", count = 1 }).ok)
	check(not RemoteProtocol.ValidateInventorySplitIntent({ v = v, bag = "personal" }).ok)
	for _, uid in { "", 1, string.rep("x", 65) } do
		check(not RemoteProtocol.ValidateInventorySplitIntent({ v = v, uid = uid, bag = "personal" }).ok)
	end

	local sort = RemoteProtocol.ValidateInventorySortIntent(RemoteProtocol.BuildInventorySortIntent("enchant"))
	check(sort.ok and sort.bag == "enchant")
	check(not RemoteProtocol.ValidateInventorySortIntent(nil).ok)
	check(not RemoteProtocol.ValidateInventorySortIntent({ v = 7, bag = "personal" }).ok)
	check(not RemoteProtocol.ValidateInventorySortIntent({ v = v }).ok)
	check(not RemoteProtocol.ValidateInventorySortIntent({ v = v, bag = "bad" }).ok)
	check(not RemoteProtocol.ValidateInventorySortIntent({ v = v, bag = "personal", uid = "u1" }).ok)

	local actions: { RemoteProtocol.InventoryActionKind } = { "split", "sort", "equip", "unequip" }
	for _, action in actions do
		local encoded = RemoteProtocol.EncodeInventoryActionResult({ ok = false, action = action, reason = "dead" })
		local decoded = RemoteProtocol.DecodeInventoryActionResult(encoded)
		check(decoded ~= nil and decoded.action == action and not decoded.ok and decoded.reason == "dead")
	end

	local actEnc = RemoteProtocol.EncodeInventoryActionResult({
		ok = false,
		action = "move",
		reason = "overweight",
	})
	local actDec = RemoteProtocol.DecodeInventoryActionResult(actEnc)
	check(actDec ~= nil and not actDec.ok and actDec.action == "move" and actDec.reason == "overweight")
	check(RemoteProtocol.DecodeInventoryActionResult({ v = v, ok = false, action = "sell" }) == nil)

	local lootEnc = RemoteProtocol.EncodeLootNotice({
		granted = { { itemId = "monster_hide", count = 1 } },
		rejected = { { itemId = "sharp_fang", count = 1, reason = "inventory_full" } },
	})
	local lootDec = RemoteProtocol.DecodeLootNotice(lootEnc)
	check(lootDec ~= nil and #lootDec.granted == 1 and #lootDec.rejected == 1)
	check(lootDec.rejected[1].reason == "inventory_full")
	check(RemoteProtocol.DecodeLootNotice({ v = v, granted = {}, rejected = "bad" }) == nil)

	-- Encode / Decode snapshot
	local snapshot = makeSnapshot()
	local encoded = RemoteProtocol.EncodeSnapshot(snapshot)
	check(encoded.v == v and encoded.level == 5 and encoded.sprinting == true and encoded.crouching == false)
	check(encoded.currentStamina == 1020.5 and encoded.healthLevel == 3)

	local decoded = RemoteProtocol.DecodeSnapshot(encoded)
	check(decoded ~= nil)
	check(decoded.level == 5 and decoded.exp == 120 and decoded.sprinting == true and decoded.crouching == false)
	check(decoded.currentStamina == 1020.5 and decoded.exhausted == false)

	-- Decode ต้อง reject payload เสีย
	check(RemoteProtocol.DecodeSnapshot(nil) == nil)
	check(RemoteProtocol.DecodeSnapshot({ v = v }) == nil)
	local extra = RemoteProtocol.EncodeSnapshot(snapshot)
	extra.injected = true
	check(RemoteProtocol.DecodeSnapshot(extra) == nil)
	local wrongType = RemoteProtocol.EncodeSnapshot(snapshot)
	wrongType.crouching = 1
	check(RemoteProtocol.DecodeSnapshot(wrongType) == nil)
	local wrongVersion = RemoteProtocol.EncodeSnapshot(snapshot)
	wrongVersion.v = 8
	check(RemoteProtocol.DecodeSnapshot(wrongVersion) == nil)
	wrongVersion.v = 2
	check(RemoteProtocol.DecodeSnapshot(wrongVersion) == nil)

	-- SnapshotChanged: ครั้งแรก/ค่าเปลี่ยน → true, ค่าเท่าเดิม → false
	check(RemoteProtocol.SnapshotChanged(nil, snapshot) == true)
	check(RemoteProtocol.SnapshotChanged(makeSnapshot(), snapshot) == false)
	local changed = makeSnapshot()
	changed.crouching = true
	check(RemoteProtocol.SnapshotChanged(makeSnapshot(), changed) == true)
	changed = makeSnapshot()
	changed.moveSpeed = 8
	check(RemoteProtocol.SnapshotChanged(makeSnapshot(), changed) == true)
	changed = makeSnapshot()
	changed.ap = 50
	check(RemoteProtocol.SnapshotChanged(makeSnapshot(), changed) == true)
	changed = makeSnapshot()
	changed.skillPoints = 3
	check(RemoteProtocol.SnapshotChanged(makeSnapshot(), changed) == true)

	-- Settings:CloseOnHitIntent
	local closeOn = RemoteProtocol.BuildCloseOnHitIntent(true)
	local closeOff = RemoteProtocol.BuildCloseOnHitIntent(false)
	local valOn = RemoteProtocol.ValidateCloseOnHitIntent(closeOn)
	local valOff = RemoteProtocol.ValidateCloseOnHitIntent(closeOff)
	check(valOn.ok and valOn.enabled == true)
	check(valOff.ok and valOff.enabled == false)
	check(not RemoteProtocol.ValidateCloseOnHitIntent("bad").ok)
	check(not RemoteProtocol.ValidateCloseOnHitIntent({ v = v, enabled = true, extra = 1 }).ok)
	check(not RemoteProtocol.ValidateCloseOnHitIntent({ v = 8, enabled = true }).ok)
	check(not RemoteProtocol.ValidateCloseOnHitIntent({ v = v, enabled = "true" }).ok)
	check(not RemoteProtocol.ValidateCloseOnHitIntent({ v = v, enabled = 1 }).ok)
	check(not RemoteProtocol.ValidateCloseOnHitIntent({ v = v }).ok)
end

return suite
