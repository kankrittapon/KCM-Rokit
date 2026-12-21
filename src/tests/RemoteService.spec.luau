--!strict
--[[
	RemoteService.spec — ทดสอบพฤติกรรม rate limit และการอนุมัติ Dodge ของ RemoteService
	โหลด RemoteService.luau ผ่าน loadstring + setfenv โดย stub Roblox globals

	ทดสอบ:
	1) SprintIntent (sprinting = true) ถูก rate limit เมื่อใช้เกิน capacity
	2) SprintIntent (sprinting = false) ข้าม rate limit เสมอ แม้ bucket ว่าง — กันผู้เล่นค้างสถานะวิ่ง
	3) DodgeIntent ถูกต้อง + Stamina พอ → ยิง DodgeApproved กลับให้เจ้าของพร้อมทิศ
	4) DodgeIntent แต่ Stamina ไม่พอ → ไม่ยิง DodgeApproved และไม่ log reject
	5) payload ผิดรูปแบบ / ทิศผิด → reject + log warn
]]

local fs = require("@lune/fs")
local Balance = require("../shared/Config/Balance")
local RateLimiterModule = require("../shared/Net/RateLimiter")
local RemoteProtocol = require("../shared/Net/RemoteProtocol")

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
			return {
				Disconnect = function() end,
			}
		end,
		Fire = function(_, ...: any)
			for _, fn in listeners do
				fn(...)
			end
		end,
	}
end

local function loadRemoteService()
	local source = fs.readFile("src/server/Services/RemoteService.luau")
	local chunk, compileErr = loadstring(source, "=RemoteService")
	check(chunk ~= nil, tostring(compileErr))

	local warns: { { msg: string, fields: any } } = {}
	local sprintingState: { [any]: boolean } = {}
	local setSprintingCalls: { { player: any, sprinting: boolean } } = {}
	local loadedPlayers: { [any]: boolean } = {}
	local dodgeApprovedCalls: { { player: any, payload: any } } = {}
	local allowConsume = true

	local statsServiceStub = {
		GetState = function(_, player: any)
			if not loadedPlayers[player] then
				return nil
			end
			return { sprinting = sprintingState[player] == true }
		end,
		SetSprinting = function(_, player: any, sprinting: boolean)
			sprintingState[player] = sprinting
			table.insert(setSprintingCalls, { player = player, sprinting = sprinting })
			return true
		end,
		ConsumeStamina = function()
			return allowConsume
		end,
	}

	local loggerStub = {
		scope = function(_name: string)
			return {
				info = function() end,
				warn = function(msg: string, fields: any)
					table.insert(warns, { msg = msg, fields = fields })
				end,
				error = function() end,
			}
		end,
	}

	local schedulerStub = {
		every = function(_interval: number, _callback: any)
			return function() end
		end,
	}

	local serviceRegistryStub = {
		get = function(name: string)
			if name == "StatsService" then
				return statsServiceStub
			end
			error("unknown service: " .. name)
		end,
	}

	local sprintSignal = makeSignal()
	local dodgeSignal = makeSignal()
	local playerRemovingSignal = makeSignal()

	local remotesStub = {
		Names = {
			SprintIntent = "Movement:SprintIntent",
			DodgeIntent = "Movement:DodgeIntent",
			DodgeApproved = "Movement:DodgeApproved",
			StatsSnapshot = "Stats:Snapshot",
		},
		CreateAll = function()
			return {
				SprintIntent = { OnServerEvent = sprintSignal },
				DodgeIntent = { OnServerEvent = dodgeSignal },
				DodgeApproved = {
					FireClient = function(_, player: any, payload: any)
						table.insert(dodgeApprovedCalls, { player = player, payload = payload })
					end,
				},
				StatsSnapshot = { FireClient = function() end },
			}
		end,
	}

	local modules: { [string]: any } = {
		["Server/Core/Logger"] = loggerStub,
		["Server/Core/Scheduler"] = schedulerStub,
		["Server/Core/ServiceRegistry"] = serviceRegistryStub,
		["ReplicatedStorage/Shared/Config/Balance"] = Balance,
		["ReplicatedStorage/Shared/Net/Remotes"] = remotesStub,
		["ReplicatedStorage/Shared/Net/RateLimiter"] = RateLimiterModule,
		["ReplicatedStorage/Shared/Net/RemoteProtocol"] = RemoteProtocol,
	}

	local gameStub = {
		GetService = function(_, name: string): any
			if name == "Players" then
				return {
					PlayerRemoving = playerRemovingSignal,
					GetPlayers = function()
						return {}
					end,
				}
			elseif name == "ReplicatedStorage" then
				return makeNode("ReplicatedStorage")
			end
			error("unexpected service: " .. name)
		end,
	}

	local scriptStub = {
		Parent = {
			Parent = makeNode("Server"),
		},
	}

	local clockNow = 100
	local osProxy = setmetatable({
		clock = function(): number
			return clockNow
		end,
	}, { __index = os })

	local env = setmetatable({
		game = gameStub,
		script = scriptStub,
		os = osProxy,
		require = function(target: any): any
			local mod = modules[target.path]
			assert(mod ~= nil, "unregistered module stub: " .. tostring(target.path))
			return mod
		end,
	}, { __index = getfenv() })

	setfenv(chunk :: any, env)
	local service = (chunk :: any)()
	service:Init()
	service:Start()

	return {
		service = service,
		sprintSignal = sprintSignal,
		dodgeSignal = dodgeSignal,
		dodgeApprovedCalls = dodgeApprovedCalls,
		setAllowConsume = function(value: boolean)
			allowConsume = value
		end,
		warns = warns,
		sprintingState = sprintingState,
		setSprintingCalls = setSprintingCalls,
		loadedPlayers = loadedPlayers,
	}
end

local suite = {}

function suite.run()
	local ctx = loadRemoteService()
	local player = { UserId = 42 }
	ctx.loadedPlayers[player] = true

	local capacity = Balance.Net.RATE_LIMITS.SPRINT_INTENT.capacity

	-- ใช้โควตา SprintIntent (true) จนหมดถัง
	for _ = 1, capacity do
		ctx.sprintSignal:Fire(player, RemoteProtocol.BuildSprintIntent(true))
	end
	check(#ctx.warns == 0, "requests within capacity should not be rejected")
	check(ctx.sprintingState[player] == true, "player should be sprinting")

	-- ครั้งถัดไปที่เป็น sprinting = true ต้องถูก rate limit
	ctx.sprintSignal:Fire(player, RemoteProtocol.BuildSprintIntent(true))
	check(#ctx.warns == 1, "excess sprint-start must be rate limited")
	check(ctx.warns[1].fields.reason == "rate_limited", "expected rate_limited reason")

	-- หยุดวิ่ง (sprinting = false) ต้องผ่านเสมอแม้ bucket ว่าง
	ctx.sprintSignal:Fire(player, RemoteProtocol.BuildSprintIntent(false))
	check(#ctx.warns == 1, "sprint-stop must not be rate limited")
	check(ctx.sprintingState[player] == false, "player must stop sprinting immediately")

	-- ส่งหยุดวิ่งซ้ำหลายครั้งก็ต้องไม่ติด rate limit
	for _ = 1, 5 do
		ctx.sprintSignal:Fire(player, RemoteProtocol.BuildSprintIntent(false))
	end
	check(#ctx.warns == 1, "repeated sprint-stop must never be rate limited")

	-- payload ผิดรูปยังคงถูก reject
	ctx.sprintSignal:Fire(player, { v = RemoteProtocol.PAYLOAD_VERSION, sprinting = "false" })
	check(#ctx.warns == 2, "invalid payload must still be rejected")
	check(ctx.warns[2].fields.reason == "invalid_sprinting", "expected invalid_sprinting reason")

	-- DodgeIntent ถูกต้อง + Stamina พอ → ส่ง DodgeApproved กลับให้เจ้าของพร้อมทิศ
	ctx.setAllowConsume(true)
	ctx.dodgeSignal:Fire(player, RemoteProtocol.BuildDodgeIntent("Forward"))
	check(#ctx.dodgeApprovedCalls == 1)
	check(ctx.dodgeApprovedCalls[1].player == player)
	check(RemoteProtocol.DecodeDodgeApproved(ctx.dodgeApprovedCalls[1].payload) == "Forward")
	check(#ctx.warns == 2)

	-- DodgeIntent แต่ Stamina ไม่พอ → ไม่ส่ง DodgeApproved และไม่ log warn
	ctx.setAllowConsume(false)
	ctx.dodgeSignal:Fire(player, RemoteProtocol.BuildDodgeIntent("Back"))
	check(#ctx.dodgeApprovedCalls == 1)
	check(#ctx.warns == 2)

	-- DodgeIntent ทิศผิด → reject + log warn
	ctx.dodgeSignal:Fire(player, { v = RemoteProtocol.PAYLOAD_VERSION, direction = "Up" })
	check(#ctx.dodgeApprovedCalls == 1)
	check(#ctx.warns == 3 and ctx.warns[3].fields.reason == "invalid_direction")
end

return suite
