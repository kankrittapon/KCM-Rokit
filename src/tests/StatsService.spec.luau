--!strict
--[[
	StatsService.spec — ทดสอบการบังคับใช้ Humanoid.JumpHeight ตาม Stamina ฝั่ง Server
	โหลด StatsService.luau ผ่าน loadstring + setfenv โดย stub Roblox globals
]]

local fs = require("@lune/fs")
local Balance = require("../shared/Config/Balance")
local PlayerData = require("../shared/Types/PlayerData")
local ProgressionModule = require("../shared/Util/Progression")
local StatsCalcModule = require("../shared/Util/StatsCalc")
local StaminaModelModule = require("../shared/Util/StaminaModel")

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
end

local function makeNode(path: string): any
	local node: any = { path = path }
	function node:WaitForChild(childName: string): any
		return makeNode(self.path .. "/" .. childName)
	end
	return node
end

local function makeSignal()
	local listeners: { (...any) -> () } = {}
	return {
		Connect = function(_, fn: (...any) -> ())
			table.insert(listeners, fn)
			local active = true
			return {
				Disconnect = function()
					if not active then
						return
					end
					active = false
					local idx = table.find(listeners, fn)
					if idx ~= nil then
						table.remove(listeners, idx)
					end
				end,
			}
		end,
		Fire = function(_, ...: any)
			for _, fn in table.clone(listeners) do
				fn(...)
			end
		end,
		ListenerCount = function()
			return #listeners
		end,
	}
end

local function makeHumanoid(initialJumpHeight: number)
	local raw = {
		JumpHeight = initialJumpHeight,
		Parent = {} :: any,
		writes = 0,
	}
	local proxy = setmetatable({}, {
		__index = function(_, key: string)
			if key == "IsA" then
				return function(_self: any, className: string)
					return className == "Humanoid"
				end
			end
			return (raw :: any)[key]
		end,
		__newindex = function(_, key: string, value: any)
			if key == "JumpHeight" then
				raw.writes += 1
			end
			(raw :: any)[key] = value
		end,
	})
	return proxy, raw
end

local function makeCharacter(humanoid: any)
	return {
		FindFirstChildOfClass = function(_, className: string)
			if className == "Humanoid" then
				return humanoid
			end
			return nil
		end,
		WaitForChild = function(_, name: string)
			if name == "Humanoid" then
				return humanoid
			end
			return nil
		end,
	}
end

local function loadStatsService()
	local source = fs.readFile("src/server/Services/StatsService.luau")
	local chunk, compileErr = loadstring(source, "=StatsService")
	check(chunk ~= nil, tostring(compileErr))

	local scheduledCallback: (() -> ())? = nil
	local schedulerStub = {
		every = function(_interval: number, callback: () -> ())
			scheduledCallback = callback
			return function()
				scheduledCallback = nil
			end
		end,
	}

	local loggerStub = {
		scope = function(_name: string)
			return {
				info = function() end,
				warn = function() end,
				error = function() end,
			}
		end,
	}

	local serviceRegistryStub = {
		get = function(name: string)
			if name == "DataService" then
				return { MarkDirty = function() end }
			end
			error("unknown service: " .. name)
		end,
	}

	local gameStub = {
		GetService = function(_, serviceName: string)
			if serviceName == "ReplicatedStorage" then
				return makeNode("ReplicatedStorage")
			end
			error("unexpected service: " .. serviceName)
		end,
	}

	local moduleMap: { [string]: any } = {
		["Server/Core/Logger"] = loggerStub,
		["Server/Core/Scheduler"] = schedulerStub,
		["Server/Core/ServiceRegistry"] = serviceRegistryStub,
		["ReplicatedStorage/Shared/Config/Balance"] = Balance,
		["ReplicatedStorage/Shared/Types/PlayerData"] = PlayerData,
		["ReplicatedStorage/Shared/Util/Progression"] = ProgressionModule,
		["ReplicatedStorage/Shared/Util/StatsCalc"] = StatsCalcModule,
		["ReplicatedStorage/Shared/Util/StaminaModel"] = StaminaModelModule,
	}

	local env = setmetatable({
		game = gameStub,
		script = { Parent = { Parent = makeNode("Server") } },
		require = function(node: any)
			local mod = moduleMap[node.path]
			if mod == nil then
				error("unexpected require: " .. tostring(node.path))
			end
			return mod
		end,
	}, { __index = getfenv(0) })

	setfenv(chunk :: any, env)
	local service = (chunk :: any)()
	service:Init()
	service:Start()

	return service,
		function()
			assert(scheduledCallback ~= nil, "scheduler callback not registered")
			scheduledCallback()
		end
end

local suite = {}

function suite.run()
	local statsService, stepTick = loadStatsService()

	local charAddedSignal = makeSignal()
	local hum1, hum1Raw = makeHumanoid(7.2)
	local char1 = makeCharacter(hum1)
	local player = {
		UserId = 42,
		Character = char1,
		CharacterAdded = charAddedSignal,
	}

	local profile = PlayerData.CreateDefault(0)
	statsService:AttachPlayer(player, profile)

	-- 1) เริ่มต้น Stamina เต็ม (1000 >= 50): กระโดดได้และไม่เขียน JumpHeight ซ้ำทุก tick
	check(statsService:CanJump(player))
	check(hum1Raw.JumpHeight == 7.2 and hum1Raw.writes == 0)
	stepTick()
	stepTick()
	check(hum1Raw.JumpHeight == 7.2 and hum1Raw.writes == 0)

	-- 2) ใช้ Stamina จนต่ำกว่า COST_JUMP (50): ตั้ง JumpHeight = 0 เพียงครั้งเดียว
	check(statsService:SetSprinting(player, true))
	-- maxStamina = 1000 + 20 (Breath Lv.1) = 1020; drain 6.5/tick -> 150 ticks = 975 -> เหลือ 45 < 50
	for _ = 1, 150 do
		stepTick()
	end
	check(not statsService:CanJump(player))
	check(hum1Raw.JumpHeight == 0 and hum1Raw.writes == 1)

	-- tick ต่อระหว่าง Stamina ยังไม่พอ: ห้าม set JumpHeight ซ้ำ
	stepTick()
	stepTick()
	check(hum1Raw.JumpHeight == 0 and hum1Raw.writes == 1)

	-- 3) หยุดวิ่งแล้วรอฟื้นเกิน delay (0.8s = 8 ticks) จน Stamina >= 50: คืนค่า 7.2 เพียงครั้งเดียว
	check(statsService:SetSprinting(player, false))
	for _ = 1, 15 do
		stepTick()
	end
	check(statsService:CanJump(player))
	check(hum1Raw.JumpHeight == 7.2 and hum1Raw.writes == 2)
	stepTick()
	stepTick()
	check(hum1Raw.JumpHeight == 7.2 and hum1Raw.writes == 2)

	-- 4) ตัวละครเกิดใหม่ขณะ Stamina ไม่พอ: ต้องตั้ง JumpHeight = 0 ทันที และคืนค่าเดิมของตัวละครใหม่เมื่อฟื้น
	check(statsService:SetSprinting(player, true))
	for _ = 1, 30 do
		stepTick()
	end
	check(not statsService:CanJump(player))

	local hum2, hum2Raw = makeHumanoid(8.5)
	local char2 = makeCharacter(hum2)
	player.Character = char2
	charAddedSignal:Fire(char2)
	check(hum2Raw.JumpHeight == 0 and hum2Raw.writes == 1)

	check(statsService:SetSprinting(player, false))
	for _ = 1, 15 do
		stepTick()
	end
	check(statsService:CanJump(player))
	check(hum2Raw.JumpHeight == 8.5 and hum2Raw.writes == 2)

	-- 5) DetachPlayer ต้อง disconnect CharacterAdded
	check(charAddedSignal:ListenerCount() == 1)
	statsService:DetachPlayer(player)
	check(charAddedSignal:ListenerCount() == 0)

	statsService:Stop()
end

return suite
