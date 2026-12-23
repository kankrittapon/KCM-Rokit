--!strict
--[[
	Inventory.spec — ทดสอบ InventoryModel (pure) และ InventoryService + EconomyService (all-or-nothing)

	ครอบคลุม:
	1) ซ้อนกอง 99 + 2 → เติมกองเดิมเป็น 100 + เปิดช่องใหม่ 1
	2) กองเต็ม 100 เปิดช่องใหม่
	3) ช่องเต็มพอดี / เกิน 1
	4) น้ำหนักพอดี / เกิน
	5) ไม่พอแล้วต้องไม่เพิ่มบางส่วน และไม่มี transaction / ไม่ MarkDirty
	6) ข้อมูลเสียและไอเทมไม่รู้จักไม่หาย (ไม่ลบเงียบ ๆ)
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

local function loadInventoryServiceHarness(maxWeight: number)
	local source = fs.readFile("src/server/Services/InventoryService.luau")
	local chunk, compileErr = loadstring(source, "=InventoryService")
	check(chunk ~= nil, tostring(compileErr))

	local profile: any = { inventory = {} }
	local dirtyCount = 0
	local transactions: { any } = {}
	local syncedViews: { any } = {}
	local warns: { any } = {}
	local uidGen = makeUidGen()

	local dataServiceStub = {
		GetProfile = function()
			return profile
		end,
		MarkDirty = function()
			dirtyCount += 1
		end,
	}
	local statsServiceStub = {
		GetDerivedStats = function()
			return { maxWeight = maxWeight }
		end,
	}
	local economyServiceStub = {
		RecordItemGrant = function(_, actorId: number, txType: string, itemId: string, itemUid: string, amount: number)
			table.insert(transactions, {
				actorId = actorId,
				type = txType,
				itemId = itemId,
				itemUid = itemUid,
				amount = amount,
			})
		end,
	}
	local remoteServiceStub = {
		SendInventorySnapshot = function(_, _player: any, view: any)
			table.insert(syncedViews, view)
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
				return statsServiceStub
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
		getDirtyCount = function()
			return dirtyCount
		end,
		transactions = transactions,
		syncedViews = syncedViews,
		warns = warns,
	}
end

local suite = {}

function suite.run()
	local uidGen = makeUidGen()

	-- 1) ซ้อนกอง 99 + 2 → เติมกองเดิมเป็น 100 + เปิดช่องใหม่ 1
	local inv1: { any } = { { uid = "s1", itemId = "monster_hide", count = 99 } }
	local r1 = InventoryModel.TryAddItem(inv1, ItemsConfig, "monster_hide", 2, 50, 500, uidGen)
	check(r1.ok and #inv1 == 2)
	check(inv1[1].count == 100 and inv1[2].count == 1 and inv1[2].itemId == "monster_hide")
	check(r1.added ~= nil and #r1.added == 2 and r1.added[1].count == 1 and r1.added[2].count == 1)

	-- 2) กองเต็ม 100 → เปิดช่องใหม่
	local inv2: { any } = { { uid = "s1", itemId = "monster_hide", count = 100 } }
	local r2 = InventoryModel.TryAddItem(inv2, ItemsConfig, "monster_hide", 5, 50, 500, uidGen)
	check(r2.ok and #inv2 == 2 and inv2[2].count == 5)

	-- 3) ช่องเต็มพอดี / เกิน 1 (ไม่เพิ่มบางส่วน)
	local inv3: { any } = { { uid = "s1", itemId = "monster_hide", count = 99 } }
	-- ต้องการ 1 ช่องใหม่ (99+2 -> 100 + 1) และ maxSlots = 2 → พอดี ผ่าน
	check(InventoryModel.TryAddItem(inv3, ItemsConfig, "monster_hide", 2, 2, 500, uidGen).ok)
	check(#inv3 == 2 and inv3[2].count == 1)
	-- เพิ่ม sharp_fang ซึ่งต้องเปิดช่องที่ 3 เกิน maxSlots = 2 → ปฏิเสธและไม่แก้ตาราง
	local r3Fail = InventoryModel.TryAddItem(inv3, ItemsConfig, "sharp_fang", 1, 2, 500, uidGen)
	check(not r3Fail.ok and r3Fail.reason == "inventory_full" and #inv3 == 2)

	-- เคส all-or-nothing: มีกอง 99 แต่เหลือ 0 ช่องว่าง แล้วขอเพิ่ม 2 → ห้ามเติม 1 เข้ากองเดิมแล้วค่อยล้มเหลว
	local inv3Atomic: { any } = { { uid = "s1", itemId = "monster_hide", count = 99 } }
	local r3Atomic = InventoryModel.TryAddItem(inv3Atomic, ItemsConfig, "monster_hide", 2, 1, 500, uidGen)
	check(not r3Atomic.ok and r3Atomic.reason == "inventory_full")
	check(#inv3Atomic == 1 and inv3Atomic[1].count == 99, "must not partially add when slots insufficient")

	-- 4) น้ำหนักพอดี / เกิน (guardian_core = 10 LT)
	local inv4: { any } = {}
	local r4Ok = InventoryModel.TryAddItem(inv4, ItemsConfig, "guardian_core", 5, 50, 50, uidGen)
	check(r4Ok.ok and #inv4 == 1 and inv4[1].count == 5)
	local r4Over = InventoryModel.TryAddItem(inv4, ItemsConfig, "monster_hide", 1, 50, 50, uidGen)
	check(not r4Over.ok and r4Over.reason == "overweight" and #inv4 == 1 and inv4[1].count == 5)

	-- 5) ข้อมูลเสีย + ไอเทมไม่รู้จัก: ห้ามลบทิ้ง, นับช่องถูกต้อง, log และข้ามรายการเสีย
	local inv5: { any } = {
		{ uid = "u1", itemId = "legacy_unknown_item", count = 3 },
		{ uid = "", itemId = "monster_hide", count = 1 }, -- malformed uid
		"broken_entry", -- malformed type
		{ uid = "u2", itemId = "sharp_fang", count = 2 },
	}
	local view5 = InventoryModel.BuildView(inv5, ItemsConfig, 50, 500)
	check(#inv5 == 4, "must never silently delete malformed or unknown entries")
	check(view5.usedSlots == 2, "valid entries (including unknown itemId) count toward slots")
	check(view5.usedWeight == 4, "unknown itemId has 0 weight; sharp_fang x2 = 4 LT")
	check(#view5.malformedIndices == 2 and view5.malformedIndices[1] == 2 and view5.malformedIndices[2] == 3)
	check(#view5.items == 2 and view5.items[1].itemId == "legacy_unknown_item")

	-- 6) InventoryService + EconomyService: ล้มเหลวต้องไม่มี transaction และไม่ MarkDirty; สำเร็จต้องครบ
	local h = loadInventoryServiceHarness(15) -- maxWeight = 15 LT
	local player = { UserId = 99 }

	-- guardian_core x2 = 20 LT > 15 LT → ล้มเหลว, ไม่ MarkDirty, 0 transaction
	local okFail, reasonFail = h.service:AddItem(player, "guardian_core", 2, "MonsterLoot")
	check(not okFail and reasonFail == "overweight")
	check(#h.profile.inventory == 0 and h.getDirtyCount() == 0 and #h.transactions == 0)

	-- guardian_core x1 = 10 LT <= 15 LT → สำเร็จ, MarkDirty, บันทึก transaction และ SyncPlayer
	local okPass, reasonPass = h.service:AddItem(player, "guardian_core", 1, "MonsterLoot")
	check(okPass and reasonPass == nil)
	check(#h.profile.inventory == 1 and h.getDirtyCount() == 1 and #h.transactions == 1)
	check(h.transactions[1].type == "MonsterLoot" and h.transactions[1].itemId == "guardian_core")
	check(h.transactions[1].amount == 1 and h.transactions[1].actorId == 99)
	check(#h.syncedViews == 1 and h.syncedViews[1].usedWeight == 10)
end

return suite
