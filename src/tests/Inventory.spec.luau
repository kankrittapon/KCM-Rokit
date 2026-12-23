--!strict
--[[
	Inventory.spec — ทดสอบ ItemsConfig, InventoryModel (pure) และ InventoryService + EconomyService

	ครอบคลุม:
	1) ตรวจความถูกต้องของทุกไอเทมใน ItemsConfig (weight จำกัด >= 0, category, maxStack)
	2) ซ้อนกอง 99+2, กองเต็มเปิดช่องใหม่, ช่องเต็ม, น้ำหนักเต็ม (all-or-nothing)
	3) ข้อมูลเสียและไอเทมไม่รู้จัก: ห้ามย้าย ห้ามทิ้ง และห้ามลบเงียบ ๆ
	4) ดรอปหมวด Enchant เข้ากระเป๋าตีบวกอัตโนมัติ ไม่จำกัดช่อง/น้ำหนัก และไม่นับรวมน้ำหนักส่วนตัว
	5) ย้ายไป-กลับ ส่วนตัว ↔ แฟมิลี่, รวมกอง 99+2, ปลายทางเต็ม (ช่อง/น้ำหนัก) ของอยู่ครบ,
	   จำนวนรวมก่อน-หลังเท่ากันทุกกรณี, ส่งซ้ำไม่ dupe, from=to, ย้ายกระเป๋าตีบวกไม่ได้, uid คนละกระเป๋า
	6) ตายอยู่ห้ามย้าย/ห้ามทิ้ง · ทิ้งซ้ำถูกปฏิเสธ · economy log บันทึกเฉพาะเมื่อสำเร็จ
	7) FormatGold จัดรูปแบบคอมมาถูกต้อง
	8) แบ่งและจัดเรียงทั้งสามกระเป๋า ตรวจจำนวนรวม, uid, log และการส่งซ้ำ
]]

local fs = require("@lune/fs")
local ItemsConfig = require("../shared/Config/Items")
local InventoryModel = require("../shared/Util/InventoryModel")

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
end

local function makeUidGen()
	local n = 0
	return function(): string
		n += 1
		return "uid-" .. tostring(n)
	end
end

local function makeNode(path: string): any
	local node: any = { path = path }
	function node:WaitForChild(childName: string): any
		return makeNode(self.path .. "/" .. childName)
	end
	return node
end

local function totalCountAcross(profile: any, itemId: string): number
	local total = 0
	for _, bag in { profile.inventory, profile.enchant, profile.family, profile.storage, profile.equipped } do
		for _, entry in bag do
			if type(entry) == "table" and entry.itemId == itemId and type(entry.count) == "number" then
				total += entry.count
			end
		end
	end
	return total
end

local function loadInventoryServiceHarness(maxWeight: number, stats: any?)
	local source = fs.readFile("src/server/Services/InventoryService.luau")
	local chunk, compileErr = loadstring(source, "=InventoryService")
	check(chunk ~= nil, tostring(compileErr))

	local profile: any = require("../shared/Types/PlayerData").CreateDefault(0)
	local loaded = true
	local currentHp = 1000
	local dirtyCount = 0
	local transactions: { any } = {}
	local syncedViews: { any } = {}
	local actionResults: { any } = {}
	local warns: { any } = {}
	local uidGen = makeUidGen()

	local dataServiceStub = {
		GetProfile = function()
			return if loaded then profile else nil
		end,
		MarkDirty = function()
			dirtyCount += 1
		end,
	}
	local statsServiceStub = {
		GetDerivedStats = function()
			return { maxWeight = maxWeight }
		end,
		GetState = function()
			return { currentHp = currentHp }
		end,
	}
	local economyServiceStub = {
		RecordEquipment = function(_, actorId, txType, itemId, itemUid, slot)
			table.insert(
				transactions,
				{ actorId = actorId, type = txType, itemId = itemId, itemUid = itemUid, slot = slot }
			)
		end,
		RecordItemGrant = function(_, actorId: number, txType: string, itemId: string, itemUid: string, amount: number)
			table.insert(transactions, {
				actorId = actorId,
				type = txType,
				itemId = itemId,
				itemUid = itemUid,
				amount = amount,
			})
		end,
		RecordItemMove = function(
			_,
			actorId: number,
			itemId: string,
			itemUid: string,
			amount: number,
			fromBag: string,
			toBag: string,
			destGrants: { { uid: string, count: number } }
		)
			table.insert(transactions, {
				actorId = actorId,
				type = "InventoryMove",
				itemId = itemId,
				itemUid = itemUid,
				amount = amount,
				fromBag = fromBag,
				toBag = toBag,
				destGrants = destGrants,
			})
		end,
		RecordStackTransfer = function(_, actorId, txType, itemId, itemUid, destUid, amount, bag)
			table.insert(transactions, {
				actorId = actorId,
				type = txType,
				itemId = itemId,
				itemUid = itemUid,
				destUid = destUid,
				amount = amount,
				bag = bag,
			})
		end,
		RecordItemDiscard = function(
			_,
			actorId: number,
			itemId: string,
			itemUid: string,
			amount: number,
			fromBag: string
		)
			table.insert(transactions, {
				actorId = actorId,
				type = "InventoryDiscard",
				itemId = itemId,
				itemUid = itemUid,
				amount = amount,
				fromBag = fromBag,
			})
		end,
	}
	local remoteServiceStub = {
		SendInventorySnapshot = function(_, _player: any, view: any)
			table.insert(syncedViews, view)
		end,
		SendInventoryActionResult = function(_, _player: any, res: any)
			table.insert(actionResults, res)
		end,
	}
	local loggerStub = {
		scope = function()
			return {
				info = function() end,
				warn = function(msg: string, fields: any)
					table.insert(warns, { msg = msg, fields = fields })
				end,
				error = function() end,
			}
		end,
	}
	local registryStub = {
		get = function(name: string)
			if name == "DataService" then
				return dataServiceStub
			elseif name == "StatsService" then
				return stats or statsServiceStub
			elseif name == "EconomyService" then
				return economyServiceStub
			elseif name == "RemoteService" then
				return remoteServiceStub
			end
			error("unknown service: " .. name)
		end,
	}

	local moduleMap: { [string]: any } = {
		["Server/Core/Logger"] = loggerStub,
		["Server/Core/ServiceRegistry"] = registryStub,
		["ReplicatedStorage/Shared/Config/Items"] = ItemsConfig,
		["ReplicatedStorage/Shared/Util/InventoryModel"] = InventoryModel,
		["ReplicatedStorage/Shared/Util/EquipmentModel"] = require("../shared/Util/EquipmentModel"),
	}

	local gameStub = {
		GetService = function(_, name: string): any
			if name == "HttpService" then
				return { GenerateGUID = uidGen }
			elseif name == "ReplicatedStorage" then
				return makeNode("ReplicatedStorage")
			end
			error("unexpected service: " .. name)
		end,
	}

	local env = setmetatable({
		game = gameStub,
		script = { Parent = { Parent = makeNode("Server") } },
		require = function(node: any)
			local mod = moduleMap[node.path]
			assert(mod ~= nil, "unregistered module: " .. tostring(node.path))
			return mod
		end,
	}, { __index = getfenv(0) })

	setfenv(chunk :: any, env)
	local service = (chunk :: any)()
	service:Init()
	service:Start()

	return {
		service = service,
		profile = profile,
		setLoaded = function(value: boolean)
			loaded = value
		end,
		setHp = function(hp: number)
			currentHp = hp
		end,
		getDirtyCount = function()
			return dirtyCount
		end,
		transactions = transactions,
		syncedViews = syncedViews,
		actionResults = actionResults,
		warns = warns,
	}
end

local function testSplitAndSort(h: any)
	local player = { UserId = 99 }
	local service, profile = h.service, h.profile

	-- Model ต้องไม่แก้ input แม้สำเร็จ รวมถึงกองเดิมที่ถูกแบ่ง/เติม
	for _, count in { 1, 2, 3, 100 } do
		local source = table.freeze({ uid = "old", itemId = "monster_hide", count = count })
		local original = table.freeze({ source })
		local result, reason = InventoryModel.TrySplitStack(original, ItemsConfig, "old", 2, "new")
		if count == 1 then
			check(result == nil and reason == "invalid_count")
		else
			assert(result ~= nil and reason == nil, "split failed")
			check(#result == 2 and result[1].uid == "old" and result[2].uid == "new")
			check(result[1].count == math.ceil(count / 2) and result[2].count == math.floor(count / 2))
			check(result[1].itemId == source.itemId and result[2].itemId == source.itemId)
			table.freeze(result[1])
			table.freeze(result[2])
			local sorted, transfers = InventoryModel.SortBag(table.freeze(result), ItemsConfig)
			check(#sorted == 1 and sorted[1].uid == "old" and sorted[1].count == count)
			check(#transfers == 1 and transfers[1].count == result[2].count)
		end
	end

	check(service:SortBag(player, "personal"))
	check(not service:SplitItem(player, "missing", "personal"))
	check(not service:SortBag(player, "storage") and not service:SplitItem(player, "a", "storage"))
	profile.inventory = { { uid = "a", itemId = "guardian_core", count = 3 } }
	h.setHp(0)
	check(not service:SplitItem(player, "a", "personal"))
	check(h.actionResults[#h.actionResults].action == "split" and h.actionResults[#h.actionResults].reason == "dead")
	check(not service:SortBag(player, "personal"))
	check(h.actionResults[#h.actionResults].action == "sort" and h.actionResults[#h.actionResults].reason == "dead")
	h.setHp(1000)
	check(not service:SplitItem(player, "a", "family"))
	for i = 1, ItemsConfig.FAMILY_INVENTORY_SLOTS do
		table.insert(profile.family, { uid = "f" .. i, itemId = "sharp_fang", count = 2 })
	end
	check(not service:SplitItem(player, "f1", "family"))
	check(h.actionResults[#h.actionResults].reason == "inventory_full")
	check(#profile.family == ItemsConfig.FAMILY_INVENTORY_SLOTS and profile.family[1].count == 2)
	check(#profile.inventory == 1 and profile.inventory[1].count == 3)
	check(h.getDirtyCount() == 0 and #h.syncedViews == 0 and #h.transactions == 0)

	-- น้ำหนักเกิน แบ่งซ้ำ 3 → 2+1 → 1+1+1 แล้วปฏิเสธ ไม่เพิ่มของ
	check(service:SplitItem(player, "a", "personal"))
	local split = h.transactions[1]
	check(split.type == "InventorySplit" and split.actorId == player.UserId and split.bag == "personal")
	check(split.itemUid == "a" and split.destUid == profile.inventory[2].uid and split.amount == 1)
	check(h.syncedViews[1].personal.usedWeight > h.syncedViews[1].personal.maxWeight)
	check(service:SplitItem(player, "a", "personal"))
	check(not service:SplitItem(player, "a", "personal"))
	check(h.actionResults[#h.actionResults].reason == "invalid_count")
	check(#profile.inventory == 3 and totalCountAcross(profile, "guardian_core") == 3)
	check(h.getDirtyCount() == 2 and #h.syncedViews == 2 and #h.transactions == 2)
	check(service:SortBag(player, "personal"))
	check(#profile.inventory == 1 and profile.inventory[1].count == 3)
	for i = 3, 4 do
		local tx = h.transactions[i]
		check(tx.type == "InventorySort" and tx.itemUid == h.transactions[i - 2].destUid)
		check(tx.destUid == "a" and tx.itemId == "guardian_core" and tx.amount == 1)
	end
	check(service:SortBag(player, "personal"))
	check(h.getDirtyCount() == 3 and #h.syncedViews == 3 and #h.transactions == 4)

	-- กระเป๋าตีบวกห้ามแบ่ง แต่ยังจัดเรียงรวมกองได้
	profile.enchant = {
		{ uid = "stone", itemId = "enchant_stone", count = 50 },
		{ uid = "stone2", itemId = "enchant_stone", count = 50 },
	}
	local ok, reason = service:SplitItem(player, "stone", "enchant")
	check(not ok and reason == "bag_not_allowed")
	local failure = h.actionResults[#h.actionResults]
	check(failure.action == "split" and failure.reason == "bag_not_allowed")
	check(#profile.enchant == 2 and profile.enchant[1].count == 50)
	check(h.getDirtyCount() == 3 and #h.syncedViews == 3 and #h.transactions == 4)
	check(service:SortBag(player, "enchant") and #profile.enchant == 1)
	check(totalCountAcross(profile, "enchant_stone") == 100)

	local broken = {
		{ uid = "legacy", itemId = "legacy", count = 5 },
		"bad",
		{ uid = "bad", itemId = "monster_hide", count = -1 },
		{ uid = "oversize", itemId = "monster_hide", count = 101 },
		{ uid = "dup", itemId = "sharp_fang", count = 3 },
		{ uid = "dup", itemId = "sharp_fang", count = 2 },
	}
	profile.family = table.clone(broken)
	for _, uid in { "legacy", "bad", "oversize", "dup" } do
		check(not service:SplitItem(player, uid, "family"))
	end
	for i, count in { 80, 60, 100, 70 } do
		table.insert(profile.family, { uid = "m" .. i, itemId = "monster_hide", count = count })
	end
	table.insert(profile.family, { uid = "rare", itemId = "sharp_fang", count = 4 })
	table.insert(profile.family, { uid = "boss", itemId = "guardian_core", count = 1 })
	local before: { [string]: number } = {}
	for _, id in { "monster_hide", "sharp_fang", "guardian_core", "legacy", "enchant_stone" } do
		before[id] = totalCountAcross(profile, id)
	end
	local txCount = #h.transactions
	check(service:SortBag(player, "family"))
	local family = profile.family
	check(#family == 6 + #broken and family[1].uid == "boss" and family[2].uid == "rare")
	for i, count in { 100, 100, 100, 10 } do
		check(family[i + 2].count == count and family[i + 2].uid == "m" .. i)
	end
	for i, entry in broken do
		check(family[i + 6] == entry, "unknown and malformed entries must survive in order")
	end
	for id, count in before do
		check(totalCountAcross(profile, id) == count, "count changed for " .. id)
	end
	local first, second = h.transactions[txCount + 1], h.transactions[txCount + 2]
	check(first.itemUid == "m2" and first.destUid == "m1" and first.amount == 20)
	check(second.itemUid == "m4" and second.destUid == "m2" and second.amount == 60)
	check(service:SortBag(player, "family"))
	check(profile.family == family and #h.transactions == txCount + 2)
	check(service:SplitItem(player, "rare", "family"))
	check(totalCountAcross(profile, "sharp_fang") == before.sharp_fang)

	-- เรียงอย่างเดียวต้อง sync โดยไม่มี transaction
	profile.inventory = {
		{ uid = "hide", itemId = "monster_hide", count = 1 },
		{ uid = "core", itemId = "guardian_core", count = 1 },
	}
	txCount = #h.transactions
	local synced = #h.syncedViews
	check(service:SortBag(player, "personal"))
	check(#h.syncedViews == synced + 1 and #h.transactions == txCount and profile.inventory[1].uid == "core")

	-- หมวดมาก่อนความหายาก และ itemId มาก่อนจำนวนเมื่ออยู่หมวดและระดับเดียวกัน
	local defs = table.clone(ItemsConfig.DEFINITIONS)
	defs.another_hide = table.clone(defs.monster_hide)
	local sorted = InventoryModel.SortBag({
		{ uid = "z", itemId = "monster_hide", count = 50 },
		{ uid = "a", itemId = "another_hide", count = 1 },
		{ uid = "b", itemId = "guardian_core", count = 1 },
		{ uid = "c", itemId = "enchant_stone", count = 1 },
	}, { DEFINITIONS = defs })
	check(sorted[1].uid == "c" and sorted[2].uid == "b" and sorted[3].uid == "a" and sorted[4].uid == "z")
end

local suite = {}

function suite.run()
	local uidGen = makeUidGen()

	-- 0) ตรวจทุกไอเทมใน ItemsConfig: weight จำกัด >= 0, category และ maxStack ถูกต้อง
	local validCategories = { Material = true, Enchant = true, Equipment = true, Artifact = true, Gem = true }
	local defCount = 0
	for id, def in pairs(ItemsConfig.DEFINITIONS) do
		defCount += 1
		check(def.id == id, "item def.id must match key")
		check(
			type(def.weight) == "number" and def.weight >= 0 and def.weight == def.weight and def.weight ~= math.huge,
			"item weight must be finite >= 0: " .. id
		)
		check(validCategories[def.category] == true, "invalid category for item: " .. id)
		check(
			type(def.maxStack) == "number" and def.maxStack >= 1 and def.maxStack % 1 == 0 and def.maxStack ~= math.huge,
			"invalid maxStack for item: " .. id
		)
	end
	check(defCount >= 4 and ItemsConfig.DEFINITIONS.enchant_stone ~= nil, "must include enchant_stone")

	-- FormatGold
	check(InventoryModel.FormatGold(0) == "0")
	check(InventoryModel.FormatGold(950) == "950")
	check(InventoryModel.FormatGold(1000) == "1,000")
	check(InventoryModel.FormatGold(1234567) == "1,234,567")

	-- 1) ซ้อนกอง 99 + 2 → เติมกองเดิมเป็น 100 + เปิดช่องใหม่ 1
	local inv1: { any } = { { uid = "s1", itemId = "monster_hide", count = 99 } }
	local r1 = InventoryModel.TryAddItem(inv1, ItemsConfig, "monster_hide", 2, 50, 500, uidGen)
	check(r1.ok and #inv1 == 2)
	check(inv1[1].count == 100 and inv1[2].count == 1 and inv1[2].itemId == "monster_hide")

	-- 2) กองเต็ม 100 → เปิดช่องใหม่
	local inv2: { any } = { { uid = "s1", itemId = "monster_hide", count = 100 } }
	local r2 = InventoryModel.TryAddItem(inv2, ItemsConfig, "monster_hide", 5, 50, 500, uidGen)
	check(r2.ok and #inv2 == 2 and inv2[2].count == 5)

	-- 3) ช่องเต็มพอดี / เกิน 1 (all-or-nothing)
	local inv3Atomic: { any } = { { uid = "s1", itemId = "monster_hide", count = 99 } }
	local r3Atomic = InventoryModel.TryAddItem(inv3Atomic, ItemsConfig, "monster_hide", 2, 1, 500, uidGen)
	check(not r3Atomic.ok and r3Atomic.reason == "inventory_full")
	check(#inv3Atomic == 1 and inv3Atomic[1].count == 99, "must not partially add")

	-- 4) น้ำหนักพอดี / เกิน
	local inv4: { any } = {}
	check(InventoryModel.TryAddItem(inv4, ItemsConfig, "guardian_core", 5, 50, 50, uidGen).ok)
	local r4Over = InventoryModel.TryAddItem(inv4, ItemsConfig, "monster_hide", 1, 50, 50, uidGen)
	check(not r4Over.ok and r4Over.reason == "overweight" and #inv4 == 1 and inv4[1].count == 5)

	-- 5) ข้อมูลเสีย + ไอเทมไม่รู้จัก: ห้ามลบทิ้ง, ห้ามย้าย, ห้ามทิ้ง
	local inv5: { any } = {
		{ uid = "u_unknown", itemId = "legacy_unknown_item", count = 3 },
		{ uid = "", itemId = "monster_hide", count = 1 },
		"broken_entry",
		{ uid = "u_bad_count", itemId = "monster_hide", count = -5 },
		{ uid = "u_ok", itemId = "sharp_fang", count = 2 },
	}
	local view5 = InventoryModel.BuildView(inv5, ItemsConfig, 50, 500)
	check(#inv5 == 5 and view5.usedSlots == 2 and view5.usedWeight == 4 and #view5.malformedIndices == 3)
	local dest5: { any } = {}
	check(InventoryModel.TryMoveStack(inv5, dest5, ItemsConfig, "u_unknown", 50, 500, uidGen).reason == "unknown_item")
	check(
		InventoryModel.TryMoveStack(inv5, dest5, ItemsConfig, "u_bad_count", 50, 500, uidGen).reason
			== "malformed_entry"
	)
	check(InventoryModel.TryDiscardStack(inv5, ItemsConfig, "u_unknown").reason == "unknown_item")
	check(InventoryModel.TryDiscardStack(inv5, ItemsConfig, "u_bad_count").reason == "malformed_entry")
	check(#inv5 == 5 and #dest5 == 0, "unknown/malformed entries must never be deleted or moved")

	-- 6) InventoryService: ดรอป Enchant เข้ากระเป๋าตีบวกอัตโนมัติ ไม่จำกัดช่อง/น้ำหนัก ไม่นับรวมน้ำหนักส่วนตัว
	local h = loadInventoryServiceHarness(15) -- personal maxWeight = 15 LT
	local player = { UserId = 99 }

	-- personal น้ำหนัก 15 LT แต่รับ enchant_stone 200 ชิ้น (200 LT) ได้สบายเพราะเข้ากระเป๋าตีบวก
	local okEnch, errEnch = h.service:AddItem(player, "enchant_stone", 200, "MonsterLoot")
	check(okEnch and errEnch == nil)
	local fullView = h.service:GetFullView(player)
	check(fullView.enchant.usedSlots == 2 and fullView.enchant.maxSlots == nil and fullView.enchant.maxWeight == nil)
	check(fullView.personal.usedSlots == 0 and fullView.personal.usedWeight == 0, "enchant must not count in personal")

	-- ย้ายออกจากกระเป๋าตีบวกไม่ได้
	local enchUid = h.profile.enchant[1].uid
	local okMoveEnch, reasonMoveEnch = h.service:MoveItem(player, enchUid, "enchant", "personal")
	check(not okMoveEnch and reasonMoveEnch == "bag_not_allowed")

	-- 7) ย้ายไป-กลับ ส่วนตัว ↔ แฟมิลี่ + รวมกอง 99+2 + จำนวนรวมก่อน-หลังเท่ากัน
	local h2 = loadInventoryServiceHarness(500)
	check(h2.service:AddItem(player, "monster_hide", 99, "MonsterLoot"))
	check(h2.service:AddItem(player, "monster_hide", 2, "MonsterLoot"))
	-- ตอนนี้ personal มีกอง 100 (ช่อง 1) และกอง 1 (ช่อง 2) → เอาไปใส่ family แล้วเติม 99+2 ใหม่เพื่อทดสอบรวมกอง
	local hMerge = loadInventoryServiceHarness(500)
	hMerge.profile.family = { { uid = "fam-99", itemId = "monster_hide", count = 99 } }
	hMerge.profile.inventory = { { uid = "per-2", itemId = "monster_hide", count = 2 } }
	local beforeTotal = totalCountAcross(hMerge.profile, "monster_hide")
	local okMerge, errMerge = hMerge.service:MoveItem(player, "per-2", "personal", "family")
	check(okMerge and errMerge == nil)
	check(totalCountAcross(hMerge.profile, "monster_hide") == beforeTotal, "total count must be conserved")
	check(#hMerge.profile.inventory == 0 and #hMerge.profile.family == 2)
	check(hMerge.profile.family[1].count == 100 and hMerge.profile.family[2].count == 1)
	local lastTx = hMerge.transactions[#hMerge.transactions]
	check(lastTx.type == "InventoryMove" and lastTx.fromBag == "personal" and lastTx.toBag == "family")
	check(lastTx.itemUid == "per-2" and lastTx.amount == 2)
	-- 99+2 ต้องบันทึกปลายทางจริง 2 กอง (กองเดิม fam-99 +1 และกองใหม่ +1) ผลรวมเท่าจำนวนที่ย้าย
	check(lastTx.destGrants ~= nil and #lastTx.destGrants == 2)
	check(lastTx.destGrants[1].uid == "fam-99" and lastTx.destGrants[1].count == 1)
	check(lastTx.destGrants[2].uid == hMerge.profile.family[2].uid and lastTx.destGrants[2].count == 1)
	check(lastTx.destGrants[1].count + lastTx.destGrants[2].count == lastTx.amount)

	-- ส่งซ้ำ uid เดิม → ปฏิเสธ not_found ไม่ dupe
	local txCountBefore = #hMerge.transactions
	local okDup, reasonDup = hMerge.service:MoveItem(player, "per-2", "personal", "family")
	check(not okDup and reasonDup == "not_found")
	check(totalCountAcross(hMerge.profile, "monster_hide") == beforeTotal)
	check(#hMerge.transactions == txCountBefore, "failed move must not log transaction")

	-- ย้ายกลับ family → personal (เปิดช่องใหม่ 1 กอง: destGrants มี 1 กองพร้อม uid ใหม่ฝั่ง personal)
	local backUid = hMerge.profile.family[2].uid
	local okBack = hMerge.service:MoveItem(player, backUid, "family", "personal")
	check(okBack and totalCountAcross(hMerge.profile, "monster_hide") == beforeTotal)
	check(#hMerge.profile.inventory == 1 and hMerge.profile.inventory[1].count == 1)
	local backTx = hMerge.transactions[#hMerge.transactions]
	check(backTx.type == "InventoryMove" and backTx.itemUid == backUid and backTx.amount == 1)
	check(backTx.destGrants ~= nil and #backTx.destGrants == 1)
	check(backTx.destGrants[1].uid == hMerge.profile.inventory[1].uid and backTx.destGrants[1].count == 1)

	-- 8) ปลายทางเต็ม (น้ำหนักเกิน & ช่องเต็ม) → ของอยู่ครบไม่หายไม่ซ้ำ ไม่มี transaction
	local hFull = loadInventoryServiceHarness(10) -- personal maxWeight = 10 LT
	hFull.profile.family = { { uid = "fam-cores", itemId = "guardian_core", count = 2 } } -- 20 LT > 10 LT
	local txBeforeFull = #hFull.transactions
	local okW, reasonW = hFull.service:MoveItem(player, "fam-cores", "family", "personal")
	check(not okW and reasonW == "overweight")
	check(#hFull.profile.family == 1 and hFull.profile.family[1].count == 2 and #hFull.profile.inventory == 0)
	check(#hFull.transactions == txBeforeFull)

	-- ช่องเต็ม: เติม family ครบ 50 ช่อง (50 * sharp_fang x1 = 100 LT <= 500 LT)
	local hSlotFull = loadInventoryServiceHarness(500)
	for i = 1, 50 do
		table.insert(hSlotFull.profile.family, { uid = "f-" .. tostring(i), itemId = "sharp_fang", count = 1 })
	end
	hSlotFull.profile.inventory = { { uid = "p-hide", itemId = "monster_hide", count = 5 } }
	local okS, reasonS = hSlotFull.service:MoveItem(player, "p-hide", "personal", "family")
	check(not okS and reasonS == "inventory_full")
	check(#hSlotFull.profile.inventory == 1 and hSlotFull.profile.inventory[1].count == 5)
	check(#hSlotFull.profile.family == 50 and #hSlotFull.transactions == 0)

	-- 9) from == to, uid คนละกระเป๋า, ตายอยู่, ทิ้ง + ทิ้งซ้ำ
	local okSame, reasonSame = hSlotFull.service:MoveItem(player, "p-hide", "personal", "personal")
	check(not okSame and reasonSame == "same_bag")

	local okWrongBag, reasonWrongBag = hSlotFull.service:MoveItem(player, "f-1", "personal", "family")
	check(not okWrongBag and reasonWrongBag == "not_found")

	-- ตายอยู่ทำไม่ได้ทั้งย้ายและทิ้ง
	hSlotFull.setHp(0)
	local okDeadMove, reasonDeadMove = hSlotFull.service:MoveItem(player, "f-1", "family", "personal")
	local okDeadDisc, reasonDeadDisc = hSlotFull.service:DiscardItem(player, "p-hide", "personal")
	check(not okDeadMove and reasonDeadMove == "dead")
	check(not okDeadDisc and reasonDeadDisc == "dead")
	check(#hSlotFull.profile.inventory == 1 and #hSlotFull.transactions == 0)

	-- กลับมามีชีวิต → ทิ้งสำเร็จ 1 ครั้ง, ทิ้งซ้ำถูกปฏิเสธ
	hSlotFull.setHp(1000)
	local okDisc1, errDisc1 = hSlotFull.service:DiscardItem(player, "p-hide", "personal")
	check(okDisc1 and errDisc1 == nil and #hSlotFull.profile.inventory == 0)
	check(#hSlotFull.transactions == 1 and hSlotFull.transactions[1].type == "InventoryDiscard")
	check(hSlotFull.transactions[1].fromBag == "personal" and hSlotFull.transactions[1].amount == 5)

	local okDisc2, reasonDisc2 = hSlotFull.service:DiscardItem(player, "p-hide", "personal")
	check(not okDisc2 and reasonDisc2 == "not_found" and #hSlotFull.transactions == 1)

	-- 10) EconomyService:RecordItemMove จริง: ข้อความ log ต้องมี uid:count ครบทั้ง 2 กอง (ไม่เป็น table: 0x...)
	local econSource = fs.readFile("src/server/Services/EconomyService.luau")
	local econChunk, econErr = loadstring(econSource, "=EconomyService")
	check(econChunk ~= nil, tostring(econErr))
	local loggedLines: { string } = {}
	local realLoggerSource = fs.readFile("src/server/Core/Logger.luau")
	local loggerChunk, loggerErr = loadstring(realLoggerSource, "=Logger")
	check(loggerChunk ~= nil, tostring(loggerErr))
	local loggerEnv = setmetatable({
		print = function(line: string)
			table.insert(loggedLines, line)
		end,
		warn = function(line: string)
			table.insert(loggedLines, line)
		end,
	}, { __index = getfenv(0) })
	setfenv(loggerChunk :: any, loggerEnv)
	local realLogger = (loggerChunk :: any)()

	local econEnv = setmetatable({
		game = {
			GetService = function(_, name: string): any
				if name == "HttpService" then
					return { GenerateGUID = makeUidGen() }
				end
				error("unexpected service: " .. name)
			end,
		},
		script = { Parent = { Parent = makeNode("Server") } },
		require = function(node: any)
			if node.path == "Server/Core/Logger" then
				return realLogger
			end
			error("unexpected require: " .. tostring(node.path))
		end,
	}, { __index = getfenv(0) })
	setfenv(econChunk :: any, econEnv)
	local econService = (econChunk :: any)()
	local moveRec = econService:RecordItemMove(99, "monster_hide", "per-2", 2, "personal", "family", {
		{ uid = "fam-99", count = 1 },
		{ uid = "fam-new", count = 1 },
	})
	check(type(moveRec.destGrants) == "table" and #moveRec.destGrants == 2, "returned record keeps destGrants table")
	check(#loggedLines == 1, "must emit 1 transaction log line")
	check(
		string.find(loggedLines[1], "destGrants=fam-99:1,fam-new:1", 1, true) ~= nil,
		"log must list both dest grants"
	)
	check(string.find(loggedLines[1], "table:", 1, true) == nil, "log must not print raw table address")
	for _, kind in { "Equip", "Unequip" } do
		local record = econService:RecordEquipment(99, kind, "tide_ring", "ring-a", "Ring1")
		check(record.type == kind and record.amount == 1 and record.itemUid == "ring-a" and record.slot == "Ring1")
		check(string.find(loggedLines[#loggedLines], "slot=Ring1", 1, true) ~= nil)
	end
	for _, txType in { "InventorySplit", "InventorySort" } do
		econService:RecordStackTransfer(99, txType, "monster_hide", "src", "dst", 2, "family")
		local line = loggedLines[#loggedLines]
		for _, part in { "type=" .. txType, "itemUid=src", "destUid=dst", "amount=2", "fromBag=family", "toBag=family" } do
			check(string.find(line, part, 1, true) ~= nil, "missing log field " .. part)
		end
	end

	-- โหลดไฟล์ของ harness ให้เสร็จก่อนตรวจการ yield ของธุรกรรม
	local thread = coroutine.create(testSplitAndSort)
	assert(coroutine.resume(thread, loadInventoryServiceHarness(1)))
	check(coroutine.status(thread) == "dead", "split and sort must complete without yielding")

	local dup = loadInventoryServiceHarness(500)
	local blocked = { uid = "shared", itemId = "monster_hide", count = 5 }
	dup.profile.inventory = { blocked, { uid = "other", itemId = "monster_hide", count = 1 } }
	dup.profile.equipped.Ring1 = { uid = "shared", itemId = "tide_ring", count = 1 }
	check(not dup.service:SplitItem(player, "shared", "personal"))
	check(dup.service:SortBag(player, "personal"))
	check(dup.profile.inventory[2] == blocked and #dup.transactions == 0)
	check(dup.service:AddItem(player, "monster_hide", 1, "MonsterLoot"))
	check(blocked.count == 5 and dup.profile.inventory[1].count == 2)
end

suite.loadHarness = loadInventoryServiceHarness
return suite
