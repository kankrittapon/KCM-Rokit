--!strict
--[[
	DataService.spec — ทดสอบ save/session lock race ด้วย store ปลอม (ตาราง + UpdateAsync ที่ yield)
	โหลด DataService.luau ผ่าน loadstring + setfenv โดย stub Roblox globals (game/script/task/require)
	รันจาก repo root: lune run src/tests/run_all.luau

	ทดสอบ 2 กรณี:
	1) ผู้เล่นออกระหว่าง autosave กำลังเขียนอยู่ → ReleaseProfile ต้องรอ write เดิมจบแล้วปล่อย lock
	2) rejoin หลังปล่อย lock ล้มเหลว → autosave รอบถัดไปต้องไม่ปล่อย lock/ลบ session ทิ้ง
]]

local fs = require("@lune/fs")
local taskLib = require("@lune/task")
local Balance = require("../shared/Config/Balance")
local PlayerData = require("../shared/Types/PlayerData")
local ProfileMigrateModule = require("../shared/Util/ProfileMigrate")

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
end

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, item in pairs(value) do
		copy[key] = deepCopy(item)
	end
	return copy
end

local function makeNode(path: string): any
	local node: any = { path = path }
	function node:WaitForChild(childName: string): any
		return makeNode(self.path .. "/" .. childName)
	end
	return node
end

local function makeStore(): any
	local store: any = {
		records = {},
		failWrites = false,
		holdWrites = false,
		writeEntered = false,
		writeCount = 0,
	}

	function store:UpdateAsync(key: string, transform: (any) -> any): any
		if self.failWrites then
			error("datastore unavailable")
		end
		self.writeCount += 1
		self.writeEntered = true
		while self.holdWrites do
			taskLib.wait(0.005)
		end

		local current = nil
		if self.records[key] ~= nil then
			current = deepCopy(self.records[key])
		end
		local updated = transform(current)
		if updated == nil then
			return nil
		end
		self.records[key] = deepCopy(updated)
		return deepCopy(updated)
	end

	return store
end

local function loadDataService(store: any): any
	local source = fs.readFile("src/server/Services/DataService.luau")
	local chunk, compileErr = loadstring(source, "=DataService")
	check(chunk ~= nil, tostring(compileErr))

	local noop = function() end
	local loggerStub = {
		scope = function(_name: string)
			return { info = noop, warn = noop, error = noop }
		end,
	}
	local schedulerStub = {
		every = function(_interval: number, _callback: any)
			return noop
		end,
	}

	local modules: { [string]: any } = {
		["Server/Core/Logger"] = loggerStub,
		["Server/Core/Scheduler"] = schedulerStub,
		["ReplicatedStorage/Shared/Config/Balance"] = Balance,
		["ReplicatedStorage/Shared/Types/PlayerData"] = PlayerData,
		["ReplicatedStorage/Shared/Util/ProfileMigrate"] = ProfileMigrateModule,
	}

	local tokenCounter = 0
	local gameStub = {
		GetService = function(_, name: string): any
			if name == "DataStoreService" then
				return {
					GetDataStore = function(_, _storeName: string): any
						return store
					end,
				}
			elseif name == "HttpService" then
				return {
					GenerateGUID = function(_): string
						tokenCounter += 1
						return "token-" .. tostring(tokenCounter)
					end,
				}
			elseif name == "RunService" then
				return {
					IsStudio = function(): boolean
						return false
					end,
				}
			elseif name == "ReplicatedStorage" then
				return makeNode("ReplicatedStorage")
			end
			error("DataService.spec: unexpected service " .. name)
		end,
	}

	local fakeTask = {
		spawn = function(fn: () -> ()): any
			return taskLib.spawn(fn)
		end,
		wait = function(seconds: number?): any
			-- clamp เพื่อให้ retry test เร็ว แต่ยัง yield จริง
			return taskLib.wait(math.min(seconds or 0.005, 0.01))
		end,
	}

	local builtins: { [string]: any } = {
		assert = assert,
		error = error,
		ipairs = ipairs,
		pairs = pairs,
		next = next,
		pcall = pcall,
		select = select,
		tonumber = tonumber,
		tostring = tostring,
		type = type,
		setmetatable = setmetatable,
		math = math,
		os = os,
		string = string,
		table = table,
		coroutine = coroutine,
		print = function() end,
		warn = function() end,
	}

	local env = setmetatable({
		game = gameStub,
		script = { Parent = { Parent = makeNode("Server") } },
		task = fakeTask,
		require = function(token: any): any
			local mod = modules[tostring(token.path)]
			check(mod ~= nil, "DataService.spec: unmapped require " .. tostring(token.path))
			return mod
		end,
	}, { __index = builtins })

	setfenv(chunk, env)
	local service = chunk()
	service:Init()
	return service
end

local function waitUntil(predicate: () -> boolean, timeoutSeconds: number?): boolean
	local deadline = os.clock() + (timeoutSeconds or 2)
	while not predicate() do
		if os.clock() > deadline then
			return false
		end
		taskLib.wait(0.005)
	end
	return true
end

local suite = {}

function suite.run()
	do
		local store = makeStore()
		local service = loadDataService(store)
		local player = { UserId = 55 }
		store.records.Player_55 = {
			data = {
				schemaVersion = 3,
				level = 7,
				gold = 123,
				travelerCoins = 4,
				inventory = { { uid = "ring", itemId = "tide_ring", count = 1 } },
				storage = { "legacy" },
				family = { "old" },
				enchant = { "stone" },
			},
		}
		local profile = service:LoadProfile(player)
		check(profile.schemaVersion == 4 and next(profile.equipped) == nil)
		check(require("../shared/Util/EquipmentModel").TryChange(profile, "Ring2", "ring") == nil)
		profile.equipped.Legacy = { uid = "old", itemId = "unknown", count = -1 }
		profile.equipped.Gem1 = false
		check(service:ReleaseProfile(player))
		check(store.records.Player_55.backup.schemaVersion == 3)
		local loaded = service:LoadProfile(player)
		check(loaded.level == 7 and loaded.gold == 123 and loaded.travelerCoins == 4)
		check(loaded.storage[1] == "legacy" and loaded.family[1] == "old" and loaded.enchant[1] == "stone")
		check(#loaded.inventory == 0 and loaded.equipped.Ring2.uid == "ring")
		check(loaded.equipped.Legacy.count == -1 and loaded.equipped.Gem1 == false)
		loaded.equipped.Ring2 = nil
		check(service:ReleaseProfile(player))
		check(store.records.Player_55.backup.equipped.Ring2.uid == "ring")
	end
	-- 1) ผู้เล่นออกระหว่าง autosave กำลังเขียนอยู่ → ต้องปล่อย lock ทันที ไม่ค้างรอ autosave รอบถัดไป (60 วิ)
	do
		local store = makeStore()
		local dataService = loadDataService(store)
		check(dataService.SaveProfile == nil, "SaveProfile must be removed (use _flush path)")

		local player = { UserId = 1001 }
		local data = dataService:LoadProfile(player)
		check(data ~= nil, "LoadProfile should acquire lock and return data")
		local key = "Player_1001"
		check(store.records[key] ~= nil and store.records[key].lock ~= nil, "lock must be stored")

		store.holdWrites = true
		store.writeEntered = false
		local autosaveDone = false
		taskLib.spawn(function()
			dataService:SaveAll(false)
			autosaveDone = true
		end)
		check(
			waitUntil(function()
				return store.writeEntered
			end),
			"autosave write should start"
		)

		-- ระหว่างที่ ReleaseProfile รอ write เดิม ให้ autosave เดินต่อ
		taskLib.spawn(function()
			taskLib.wait(0.03)
			store.holdWrites = false
		end)

		local released = dataService:ReleaseProfile(player)
		check(released == true, "ReleaseProfile must wait for in-flight write then release lock")
		check(store.records[key].lock == nil, "lock must be released immediately after leave")
		check(store.records[key].data ~= nil, "final data must be saved")
		check(dataService:GetProfile(player) == nil, "session must be removed after successful release")
		check(
			waitUntil(function()
				return autosaveDone
			end, 1),
			"autosave should finish"
		)
	end

	-- 2) rejoin หลังปล่อย lock ล้มเหลว → autosave ต้องไม่ปล่อย lock/ลบ session ของคนที่กลับมาเล่นแล้ว
	do
		local store = makeStore()
		local dataService = loadDataService(store)
		local player = { UserId = 2002 }
		local key = "Player_2002"
		local data = dataService:LoadProfile(player)
		check(data ~= nil and store.records[key].lock ~= nil, "initial load should hold lock")

		-- DataStore ล่มตอนผู้เล่นออก → ปล่อย lock ไม่สำเร็จ session ยังอยู่ (releasing = true)
		store.failWrites = true
		check(dataService:ReleaseProfile(player) == false, "release should fail while DataStore errors")
		check(dataService:GetProfile(player) ~= nil, "session must remain for autosave retry")
		check(store.records[key].lock ~= nil, "lock must still be held in store")

		-- ผู้เล่น rejoin เซิร์ฟเวอร์เดิมหลัง DataStore กลับมา → ต้องยกเลิก releasing
		store.failWrites = false
		local rejoined = dataService:LoadProfile(player)
		check(rejoined == data, "rejoin must reuse existing session data")

		-- autosave รอบถัดไปต้องไม่ปล่อย lock/ลบ session
		dataService:SaveAll(false)
		check(dataService:GetProfile(player) ~= nil, "autosave must not delete rejoined player session")
		check(store.records[key].lock ~= nil, "autosave must keep lock for rejoined player")
		check(store.records[key].data ~= nil, "autosave must persist data for rejoined player")

		-- ออกตามปกติภายหลัง → ปล่อย lock และลบ session ได้
		check(dataService:ReleaseProfile(player) == true, "later release should succeed")
		check(store.records[key].lock == nil, "lock must be released on later leave")
		check(dataService:GetProfile(player) == nil, "session must be removed on later leave")
	end

	-- 3) rejoin ระหว่างที่ release write ยังเขียนค้างอยู่ → ต้องไม่หลุด session/lock
	do
		local store = makeStore()
		local dataService = loadDataService(store)
		local player = { UserId = 3003 }
		local key = "Player_3003"
		check(dataService:LoadProfile(player) ~= nil, "initial load should hold lock")
		local oldToken = store.records[key].lock.token

		store.holdWrites = true
		store.writeEntered = false
		local releaseDone = false
		local releaseOk: boolean? = nil
		taskLib.spawn(function()
			releaseOk = dataService:ReleaseProfile(player)
			releaseDone = true
		end)
		check(
			waitUntil(function()
				return store.writeEntered
			end),
			"release write should start"
		)

		taskLib.spawn(function()
			taskLib.wait(0.03)
			store.holdWrites = false
		end)

		local rejoined = dataService:LoadProfile(player)
		check(
			waitUntil(function()
				return releaseDone
			end, 1),
			"release write should finish"
		)
		check(releaseOk == true, "release write should succeed")
		check(rejoined ~= nil, "rejoin during release write must return a profile")
		check(dataService:GetProfile(player) ~= nil, "rejoin must end with a live session")
		check(store.records[key].lock ~= nil, "rejoin must re-acquire the lock")
		check(store.records[key].lock.token ~= oldToken, "rejoin must use a new lock token")

		-- session ใหม่ต้อง save/ปล่อย lock ได้ตามปกติ
		check(dataService:ReleaseProfile(player) == true, "later release should save rejoined session")
		check(store.records[key].lock == nil, "lock must be released on later leave")
		check(dataService:GetProfile(player) == nil, "session must be removed on later leave")
	end

	-- 4) autosave ที่รอ release write อยู่ ต้องไม่เขียนซ้ำหลัง session ถูกลบไปแล้ว
	do
		local store = makeStore()
		local dataService = loadDataService(store)
		local player = { UserId = 4004 }
		local key = "Player_4004"
		check(dataService:LoadProfile(player) ~= nil, "initial load should hold lock")
		check(store.writeCount == 1, "initial load should do one write")

		store.holdWrites = true
		store.writeEntered = false
		local releaseDone = false
		taskLib.spawn(function()
			dataService:ReleaseProfile(player)
			releaseDone = true
		end)
		check(
			waitUntil(function()
				return store.writeEntered
			end),
			"release write should start"
		)

		-- autosave เริ่มระหว่าง release ยังเขียนอยู่ (session ยังอยู่ใน sessions) → flush ต้องรอแล้วหยุด
		taskLib.spawn(function()
			taskLib.wait(0.03)
			store.holdWrites = false
		end)
		dataService:SaveAll(false)
		check(
			waitUntil(function()
				return releaseDone
			end, 1),
			"release write should finish"
		)
		check(
			store.writeCount == 2,
			"waiting autosave must not write again after release (writes=" .. tostring(store.writeCount) .. ")"
		)
		check(store.records[key].lock == nil, "lock must stay released")
		check(dataService:GetProfile(player) == nil, "session must stay removed")
	end
end

return suite
