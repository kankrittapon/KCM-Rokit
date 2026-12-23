--!strict
--[[
	RemoteService.spec — ทดสอบพฤติกรรม rate limit, CrouchIntent และการเลือกชนิดท่า Dodge ของ RemoteService
	โหลด RemoteService.luau ผ่าน loadstring + setfenv โดย stub Roblox globals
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
	local crouchingState: { [any]: boolean } = {}
	local loadedPlayers: { [any]: boolean } = {}
	local dodgeApprovedCalls: { { player: any, payload: any } } = {}
	local hitResultPayloads: { any } = {}
	local allowConsume = true

	local statsServiceStub = {
		GetState = function(_, player: any)
			if not loadedPlayers[player] then
				return nil
			end
			return {
				sprinting = sprintingState[player] == true,
				crouching = crouchingState[player] == true,
			}
		end,
		SetSprinting = function(_, player: any, sprinting: boolean)
			sprintingState[player] = sprinting
			return true
		end,
		IsCrouching = function(_, player: any)
			return crouchingState[player] == true
		end,
		SetCrouching = function(_, player: any, crouching: boolean)
			crouchingState[player] = crouching
			if crouching then
				sprintingState[player] = false
			end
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
			elseif name == "MonsterService" then
				return {
					HandlePlayerBasicAttack = function(_, _player: any, targetId: string)
						if targetId == "missing" then
							return false, "invalid_target"
						end
						return true, nil
					end,
				}
			elseif name == "RespawnService" then
				return {
					HandleRespawnChoice = function(_, _player: any, _choice: string)
						return true, nil
					end,
				}
			elseif name == "InventoryService" then
				return {
					MoveItem = function(_, _player: any, uid: string, _from: string, _to: string)
						if uid == "missing" then
							return false, "not_found"
						end
						return true, nil
					end,
					DiscardItem = function(_, _player: any, uid: string, _from: string)
						if uid == "missing" then
							return false, "not_found"
						end
						return true, nil
					end,
				}
			end
			error("unknown service: " .. name)
		end,
	}

	local sprintSignal = makeSignal()
	local crouchSignal = makeSignal()
	local dodgeSignal = makeSignal()
	local basicAttackSignal = makeSignal()
	local respawnChooseSignal = makeSignal()
	local inventoryMoveSignal = makeSignal()
	local inventoryDiscardSignal = makeSignal()
	local playerRemovingSignal = makeSignal()

	local remotesStub = {
		Names = {
			SprintIntent = "Movement:SprintIntent",
			CrouchIntent = "Movement:CrouchIntent",
			DodgeIntent = "Movement:DodgeIntent",
			DodgeApproved = "Movement:DodgeApproved",
			BasicAttackIntent = "Combat:BasicAttackIntent",
			HitResult = "Combat:HitResult",
			InventorySnapshot = "Inventory:Snapshot",
			InventoryMoveIntent = "Inventory:MoveIntent",
			InventoryDiscardIntent = "Inventory:DiscardIntent",
			InventoryActionResult = "Inventory:ActionResult",
			LootNotice = "Loot:Notice",
			RespawnOptions = "Respawn:Options",
			RespawnChooseIntent = "Respawn:ChooseIntent",
			StatsSnapshot = "Stats:Snapshot",
		},
		CreateAll = function()
			return {
				SprintIntent = { OnServerEvent = sprintSignal },
				CrouchIntent = { OnServerEvent = crouchSignal },
				DodgeIntent = { OnServerEvent = dodgeSignal },
				BasicAttackIntent = { OnServerEvent = basicAttackSignal },
				RespawnChooseIntent = { OnServerEvent = respawnChooseSignal },
				InventoryMoveIntent = { OnServerEvent = inventoryMoveSignal },
				InventoryDiscardIntent = { OnServerEvent = inventoryDiscardSignal },
				HitResult = {
					FireAllClients = function(_, payload: any)
						table.insert(hitResultPayloads, payload)
					end,
				},
				InventorySnapshot = { FireClient = function() end },
				InventoryActionResult = { FireClient = function() end },
				LootNotice = { FireClient = function() end },
				RespawnOptions = { FireClient = function() end },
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
		crouchSignal = crouchSignal,
		dodgeSignal = dodgeSignal,
		basicAttackSignal = basicAttackSignal,
		respawnChooseSignal = respawnChooseSignal,
		inventoryMoveSignal = inventoryMoveSignal,
		inventoryDiscardSignal = inventoryDiscardSignal,
		dodgeApprovedCalls = dodgeApprovedCalls,
		hitResultPayloads = hitResultPayloads,
		setAllowConsume = function(value: boolean)
			allowConsume = value
		end,
		advanceClock = function(delta: number)
			clockNow += delta
		end,
		warns = warns,
		sprintingState = sprintingState,
		crouchingState = crouchingState,
		loadedPlayers = loadedPlayers,
	}
end

local suite = {}

function suite.run()
	local ctx = loadRemoteService()
	local player = { UserId = 42 }
	ctx.loadedPlayers[player] = true

	local capacity = Balance.Net.RATE_LIMITS.SPRINT_INTENT.capacity

	-- 1) SprintIntent: เกิน capacity ถูก rate limit แต่หยุดวิ่ง (false) ผ่านเสมอ
	for _ = 1, capacity do
		ctx.sprintSignal:Fire(player, RemoteProtocol.BuildSprintIntent(true))
	end
	check(#ctx.warns == 0)
	ctx.sprintSignal:Fire(player, RemoteProtocol.BuildSprintIntent(true))
	check(#ctx.warns == 1 and ctx.warns[1].fields.reason == "rate_limited")
	ctx.sprintSignal:Fire(player, RemoteProtocol.BuildSprintIntent(false))
	check(#ctx.warns == 1 and ctx.sprintingState[player] == false)

	-- 2) CrouchIntent: นั่งย่อถูก rate limit เมื่อเกิน capacity แต่ลุกขึ้น (false) ผ่านเสมอ
	local crouchCap = Balance.Net.RATE_LIMITS.CROUCH_INTENT.capacity
	for _ = 1, crouchCap do
		ctx.crouchSignal:Fire(player, RemoteProtocol.BuildCrouchIntent(true))
	end
	check(#ctx.warns == 1 and ctx.crouchingState[player] == true)
	ctx.crouchSignal:Fire(player, RemoteProtocol.BuildCrouchIntent(true))
	check(#ctx.warns == 2 and ctx.warns[2].fields.reason == "rate_limited")
	ctx.crouchSignal:Fire(player, RemoteProtocol.BuildCrouchIntent(false))
	check(#ctx.warns == 2 and ctx.crouchingState[player] == false)

	-- 3) DodgeIntent ตอนยืน → Server อนุมัติพร้อม style = "Step"
	ctx.setAllowConsume(true)
	ctx.dodgeSignal:Fire(player, RemoteProtocol.BuildDodgeIntent("Forward"))
	check(#ctx.dodgeApprovedCalls == 1)
	local decoded1 = RemoteProtocol.DecodeDodgeApproved(ctx.dodgeApprovedCalls[1].payload)
	check(decoded1 ~= nil and decoded1.direction == "Forward" and decoded1.style == "Step")

	-- 4) DodgeIntent ตอนนั่งย่อ → Server อนุมัติพร้อม style = "Roll"
	ctx.advanceClock(2)
	ctx.crouchSignal:Fire(player, RemoteProtocol.BuildCrouchIntent(true))
	check(ctx.crouchingState[player] == true)
	ctx.dodgeSignal:Fire(player, RemoteProtocol.BuildDodgeIntent("Left"))
	check(#ctx.dodgeApprovedCalls == 2)
	local decoded2 = RemoteProtocol.DecodeDodgeApproved(ctx.dodgeApprovedCalls[2].payload)
	check(decoded2 ~= nil and decoded2.direction == "Left" and decoded2.style == "Roll")

	-- 5) Stamina ไม่พอ → ไม่ส่ง DodgeApproved และไม่ log warn
	ctx.advanceClock(2)
	ctx.setAllowConsume(false)
	ctx.dodgeSignal:Fire(player, RemoteProtocol.BuildDodgeIntent("Back"))
	check(#ctx.dodgeApprovedCalls == 2 and #ctx.warns == 2)

	-- 6) payload ทิศผิด / แอบส่ง style จาก Client → reject + log warn
	ctx.dodgeSignal:Fire(player, { v = RemoteProtocol.PAYLOAD_VERSION, direction = "Forward", style = "Roll" })
	check(#ctx.warns == 3 and ctx.warns[3].fields.reason == "unexpected_field")

	-- 7) BasicAttackIntent: เป้าไม่มีจริง → reject + log warn
	ctx.basicAttackSignal:Fire(player, RemoteProtocol.BuildBasicAttackIntent("missing"))
	check(#ctx.warns == 4 and ctx.warns[4].fields.reason == "invalid_target")

	-- 7b) InventoryMoveIntent / InventoryDiscardIntent: payload แปลกปลอมถูก reject + rate limit ทำงาน
	ctx.inventoryMoveSignal:Fire(player, {
		v = RemoteProtocol.PAYLOAD_VERSION,
		uid = "u1",
		from = "personal",
		to = "family",
		count = 5,
	})
	check(#ctx.warns == 5 and ctx.warns[5].fields.reason == "unexpected_field")

	local moveCap = Balance.Net.RATE_LIMITS.INVENTORY_MOVE_INTENT.capacity
	for _ = 1, moveCap do
		ctx.inventoryMoveSignal:Fire(player, RemoteProtocol.BuildInventoryMoveIntent("u1", "personal", "family"))
	end
	check(#ctx.warns == 5)
	ctx.inventoryMoveSignal:Fire(player, RemoteProtocol.BuildInventoryMoveIntent("u1", "personal", "family"))
	check(#ctx.warns == 6 and ctx.warns[6].fields.reason == "rate_limited")

	ctx.inventoryDiscardSignal:Fire(player, RemoteProtocol.BuildInventoryDiscardIntent("missing", "personal"))
	check(#ctx.warns == 7 and ctx.warns[7].fields.reason == "not_found")

	-- 8) BroadcastHitResult ส่งผ่าน HitResult:FireAllClients
	ctx.service:BroadcastHitResult({
		attackerId = "42",
		targetId = "m1",
		damage = 25,
		crit = false,
		miss = false,
	})
	check(#ctx.hitResultPayloads == 1)
	local decodedHit = RemoteProtocol.DecodeHitResult(ctx.hitResultPayloads[1])
	check(decodedHit ~= nil and decodedHit.targetId == "m1" and decodedHit.damage == 25)

	-- 9) RespawnChooseIntent: แอบส่งพิกัด → reject + log warn
	ctx.respawnChooseSignal:Fire(player, { v = RemoteProtocol.PAYLOAD_VERSION, choice = "Village", x = 10 })
	check(#ctx.warns == 8 and ctx.warns[8].fields.reason == "unexpected_field")
end

return suite
