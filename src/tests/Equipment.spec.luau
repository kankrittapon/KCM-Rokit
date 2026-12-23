--!strict
local Equipment = require("../shared/Config/Equipment")
local Items = require("../shared/Config/Items")
local Model = require("../shared/Util/EquipmentModel")
local Protocol = require("../shared/Net/RemoteProtocol")
local Inventory = require("./Inventory.spec")
local Stats = require("./StatsService.spec")

local function item(uid: string, id: string)
	return { uid = uid, itemId = id, count = 1 }
end

local function testSlots(h: any, stats: any, player: any)
	assert(#Equipment.SLOTS == 32, "slot count")
	local base = stats:GetState(player)
	local groups: { [string]: number } = { Equipment = 0, Artifact = 0, Gem = 0 }
	local maxAccuracy, maxEvasion = 0, 0
	for i, slot in Equipment.SLOTS do
		assert(Equipment.BY_ID[slot.id] == slot and #slot.name > 0, "slot lookup")
		groups[slot.group] += 1
		if i > 16 then
			assert(slot.id == "Gem" .. (i - 16), "gem order")
		end
		local matches, accuracy, evasion = 0, 0, 0
		for id, def in Items.DEFINITIONS do
			if Model.Matches(slot.id, item("u", id)) then
				matches += 1
				if slot.group ~= "Gem" or id == "hawk_gem" then
					table.insert(h.profile.inventory, item(slot.id, id))
				end
				assert(def.maxStack == 1 and def.stats, "invalid wearable")
				for stat in def.stats :: { [string]: number } do
					assert(
						slot.group ~= "Equipment" or stat == "ap" or stat == "dp",
						"equipment grants unsupported stat"
					)
				end
				accuracy = math.max(accuracy, def.stats.accuracy or 0)
				evasion = math.max(evasion, def.stats.evasion or 0)
			end
		end
		assert(matches == (if slot.group == "Gem" then 4 else 1), "missing item for slot")
		assert(h.service:Equip(player, slot.id, slot.id))
		maxAccuracy += accuracy
		maxEvasion += evasion
	end
	assert(groups.Equipment == 14 and groups.Artifact == 2 and groups.Gem == 16, "group counts")
	assert(maxAccuracy > 0 and maxAccuracy < 60 and maxEvasion > 0 and maxEvasion < 60, "accuracy or evasion budget")
	local state = stats:GetState(player)
	assert(state.accuracy == base.accuracy + maxAccuracy and state.evasion == base.evasion + 2, "full set")
	local snapshot = Protocol.EncodeInventorySnapshot(h.syncedViews[32])
	local decoded = Protocol.DecodeInventorySnapshot(snapshot)
	assert(decoded and decoded.personal.usedWeight == 0, "equipped weight")
	for _, slot in Equipment.SLOTS do
		assert(decoded.equipped[slot.id].uid == slot.id, "missing slot in snapshot")
		assert(h.service:Unequip(player, slot.id))
	end
	assert(stats:GetState(player).ap == base.ap and stats:GetState(player).dp == base.dp, "full set stat drift")
	for _, drops in Items.LOOT_TABLES do
		for _, drop in drops do
			assert(Items.DEFINITIONS[drop.itemId].equipType == nil, "wearable in loot")
		end
	end
end

local function testActions(h: any, stats: any, player: any)
	local service, profile = h.service, h.profile
	local base = stats:GetState(player)
	profile.inventory = { item("a", "tide_ring"), item("b", "tide_ring"), item("c", "reef_armor") }
	profile.family = { item("f", "tide_ring") }
	h.setLoaded(false)
	assert(not service:Equip(player, "a", "Ring1") and not service:Unequip(player, "Ring1"), "unloaded profile")
	h.setLoaded(true)
	for _, uid in { "f", "fake", "c" } do
		assert(not service:Equip(player, uid, "Ring1"), "invalid source")
	end
	assert(not service:Equip(player, "a", "Ring3"), "unknown slot")
	profile.inventory[1].count = 2
	assert(not service:Equip(player, "a", "Ring1"), "stacked equipment")
	profile.inventory[1].count = 1
	for _, field in { "family", "enchant", "storage", "equipped" } do
		profile[field].broken = { uid = "a" }
		assert(not service:Equip(player, "a", "Ring1"), "duplicate equip")
		assert(not service:MoveItem(player, "a", "personal", "family"), "duplicate move")
		assert(not service:DiscardItem(player, "a", "personal"), "duplicate discard")
		profile[field].broken = nil
	end
	assert(h.getDirtyCount() == 0 and #h.transactions == 0 and #h.syncedViews == 0, "rejection mutated profile")
	assert(service:Equip(player, "a", "Ring1"))
	for _ = 1, 50 do
		assert(
			not service:Equip(player, "a", "Ring1") and not service:Equip(player, "a", "Ring2"),
			"replay equipped same ring"
		)
	end
	assert(
		h.getDirtyCount() == 1 and #h.transactions == 1 and h.transactions[1].slot == "Ring1",
		"duplicate transaction"
	)
	assert(h.syncedViews[1].personal.usedWeight == 2 and h.syncedViews[1].equipped.Ring1.uid == "a", "equipped weight")
	assert(stats:GetState(player).ap == base.ap + 1, "ring bonus")
	for i = #profile.inventory + 1, Items.CHARACTER_INVENTORY_SLOTS do
		table.insert(profile.inventory, item("fill" .. i, "guardian_core"))
	end
	local ok, reason = service:Unequip(player, "Ring1")
	assert(
		not ok and reason == "inventory_full" and h.actionResults[#h.actionResults].action == "unequip",
		"unequip into full bag"
	)
	assert(service:Equip(player, "b", "Ring1"))
	assert(profile.inventory[1].uid == "a" and profile.equipped.Ring1.uid == "b", "swap position")
	assert(h.transactions[2].type == "Unequip" and h.transactions[2].itemUid == "a", "outgoing log")
	assert(h.transactions[3].type == "Equip" and h.transactions[3].itemUid == "b", "incoming log")
	assert(h.getDirtyCount() == 2 and #h.syncedViews == 2, "swap must sync once")
	assert(service:Equip(player, "c", "Armor"))
	assert(stats:GetState(player).dp == base.dp + 2, "armor bonus")
	profile.inventory[2].count = 100
	assert(service:Unequip(player, "Ring1"))
	assert(service:GetView(player).usedWeight > base.maxWeight, "expected overweight inventory")
	for _ = 1, 50 do
		assert(not service:Unequip(player, "Ring1"), "replayed unequip")
	end
	table.remove(profile.inventory, 2)
	assert(service:Unequip(player, "Armor"))
	for _ = 1, 20 do
		assert(service:Equip(player, "a", "Ring2") and service:Equip(player, "c", "Armor"), "repeat equip")
		assert(service:Unequip(player, "Ring2") and service:Unequip(player, "Armor"), "repeat unequip")
	end
	assert(stats:GetState(player).ap == base.ap and stats:GetState(player).dp == base.dp, "stat drift")
end

local function testInvalidAndRespawn(h: any, stats: any, player: any)
	local profile = h.profile
	local base = stats:GetState(player)
	profile.equipped = {
		Legacy = item("old", "tide_ring"),
		Ring1 = item("unknown", "legacy"),
		Ring2 = false,
		Armor = item("wrong", "tide_ring"),
		Gem1 = item("dup", "ember_gem"),
		Gem2 = item("dup", "ember_gem"),
		Gem3 = item("a", "ember_gem"),
		Gem4 = { uid = "bad", itemId = "ember_gem", count = 2 },
		Gem5 = { uid = "extra", itemId = "ember_gem", count = 1, ap = 100 },
		Artifact1 = item("artifact", "mist_compass"),
		Gem16 = item("gem", "hawk_gem"),
	}
	stats:AttachPlayer(player, profile)
	local state = stats:GetState(player)
	assert(
		state.ap == base.ap and state.dp == base.dp and state.accuracy == base.accuracy + 3,
		"invalid entry granted stats"
	)
	assert(state.evasion == base.evasion + 1, "artifact bonus")
	assert(
		not h.service:Equip(player, "a", "Ring1") and not h.service:Unequip(player, "Gem1"),
		"malformed slot changed"
	)
	assert(profile.equipped.Ring1.uid == "unknown" and profile.equipped.Gem1.uid == "dup", "corrupt entry lost")
	local view = h.service:GetFullView(player)
	assert(not view.equipped.Gem3 and not view.equipped.Legacy and view.equipped.Gem16.uid == "gem", "invalid snapshot")
	assert(Protocol.DecodeInventorySnapshot(Protocol.EncodeInventorySnapshot(view)), "filtered snapshot failed")
	stats:DamagePlayer(player, state.maxHp)
	assert(not h.service:Equip(player, "b", "Ring1") and not h.service:Unequip(player, "Gem16"), "dead player")
	assert(h.actionResults[#h.actionResults].reason == "dead", "death reason")
	profile.equipped.Gem16 = item("new", "breeze_gem")
	player.CharacterAdded:Fire(Stats.makeCharacter(Stats.makeHumanoid(16)))
	state = stats:GetState(player)
	assert(state.accuracy == base.accuracy + 1 and state.evasion == base.evasion + 3, "respawn bonuses")
end

local function testRandom(h: any, player: any)
	local profile, service = h.profile, h.service
	profile.inventory, profile.family, profile.equipped = {}, {}, {}
	local expected = {}
	for i = 1, 24 do
		local id = if i % 2 == 0 then "ember_gem" else "breeze_gem"
		expected["g" .. i] = id
		table.insert(profile.inventory, item("g" .. i, id))
	end
	local seed = 745
	local function pick(n: number)
		seed = seed * 48271 % 2147483647
		return 1 + seed % n
	end
	for _ = 1, 1000 do
		local op, slot = pick(4), "Gem" .. pick(16)
		local personal = pick(2) == 1
		local bag = if personal then profile.inventory else profile.family
		local from = if personal then "personal" else "family"
		if op == 1 and #profile.inventory > 0 then
			assert(service:Equip(player, profile.inventory[pick(#profile.inventory)].uid, slot))
		elseif op == 2 then
			local occupied = profile.equipped[slot] ~= nil
			assert(service:Unequip(player, slot) == occupied, "unequip mismatch")
		elseif op == 3 and #bag > 0 then
			assert(service:MoveItem(player, bag[pick(#bag)].uid, from, if personal then "family" else "personal"))
		else
			assert(service:SortBag(player, from))
		end
		local remaining = table.clone(expected)
		for _, entries in { profile.inventory, profile.family, profile.equipped, profile.storage, profile.enchant } do
			for _, entry in entries do
				assert(remaining[entry.uid] == entry.itemId and entry.count == 1, "UID changed or duplicated")
				remaining[entry.uid] = nil
			end
		end
		assert(next(remaining) == nil, "item lost")
	end
end

local function run()
	local stats = Stats.loadHarness().service
	local player = { UserId = 77, CharacterAdded = Stats.makeSignal() }
	local h = Inventory.loadHarness(0, stats)
	assert(not h.service:Equip(player, "a", "Ring1"), "stats not loaded")
	stats:AttachPlayer(player, h.profile)
	local thread = coroutine.create(testActions)
	assert(coroutine.resume(thread, h, stats, player))
	assert(coroutine.status(thread) == "dead", "changing equipment yielded")
	local full = Inventory.loadHarness(0, stats)
	stats:AttachPlayer(player, full.profile)
	testSlots(full, stats, player)
	stats:AttachPlayer(player, h.profile)
	testInvalidAndRespawn(h, stats, player)
	testRandom(h, player)
end

return { run = run }
