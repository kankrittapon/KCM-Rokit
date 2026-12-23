--!strict
--[[
	Respawn.spec — ทดสอบโหนดเขตปลอดภัย/หมู่บ้าน, RespawnService, Spawn Protection และ MonsterAI ในโหนด
	รันผ่าน: lune run src/tests/run_all.luau
]]

local fs = require("@lune/fs")
local WorldConfig = require("../shared/Config/World")
local MonstersConfig = require("../shared/Config/Monsters")
local WorldNodes = require("../shared/Util/WorldNodes")
local MonsterAI = require("../shared/Util/MonsterAI")
local RemoteProtocol = require("../shared/Net/RemoteProtocol")
local Balance = require("../shared/Config/Balance")
local PlayerData = require("../shared/Types/PlayerData")
local ProgressionModule = require("../shared/Util/Progression")
local StatsCalcModule = require("../shared/Util/StatsCalc")
local StaminaModelModule = require("../shared/Util/StaminaModel")
local StatModifiersModule = require("../shared/Util/StatModifiers")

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

local function makeVector3(x: number, y: number, z: number)
	return { X = x, Y = y, Z = z }
end

local function makeCFrame(x: number, y: number, z: number)
	return { X = x, Y = y, Z = z, Position = makeVector3(x, y, z) }
end

local function makeCharacter(x: number, y: number, z: number, floorMaterial: string)
	local died = makeSignal()
	local humanoid: any = {
		Health = 1000,
		MaxHealth = 1000,
		WalkSpeed = 16,
		FloorMaterial = floorMaterial,
		Parent = {},
		Died = died,
		IsA = function(_, className: string)
			return className == "Humanoid"
		end,
	}
	local root: any = {
		Position = makeVector3(x, y, z),
		CFrame = makeCFrame(x, y, z),
		AssemblyLinearVelocity = makeVector3(0, 0, 0),
		Parent = {},
		IsA = function(_, className: string)
			return className == "BasePart"
		end,
	}
	local rootProxy = setmetatable({}, {
		__index = root,
		__newindex = function(_, key: string, value: any)
			root[key] = value
			if key == "CFrame" and type(value) == "table" and value.Position ~= nil then
				root.Position = value.Position
			end
		end,
	})
	local character: any = {
		Parent = {},
		PivotTo = function(_, cf: any)
			rootProxy.CFrame = cf
		end,
		FindFirstChildOfClass = function(_, className: string)
			if className == "Humanoid" then
				return humanoid
			end
			return nil
		end,
		FindFirstChild = function(_, name: string)
			if name == "HumanoidRootPart" then
				return rootProxy
			end
			return nil
		end,
		WaitForChild = function(_, name: string)
			if name == "Humanoid" then
				return humanoid
			elseif name == "HumanoidRootPart" then
				return rootProxy
			end
			return nil
		end,
	}
	return character, humanoid, root
end

local function loadRespawnService()
	local source = fs.readFile("src/server/Services/RespawnService.luau")
	local chunk, compileErr = loadstring(source, "=RespawnService")
	check(chunk ~= nil, tostring(compileErr))

	local now = 100
	local scheduledCallback: (() -> ())? = nil
	local playersStub = {
		CharacterAutoLoads = true,
	}
	local sentOptions: { { player: any, data: RemoteProtocol.RespawnOptionsData } } = {}
	local grantedProtections: { { player: any, duration: number } } = {}

	local statsServiceStub = {
		GrantSpawnProtection = function(_, player: any, duration: number)
			table.insert(grantedProtections, { player = player, duration = duration })
			return true
		end,
	}
	local remoteServiceStub = {
		SendRespawnOptions = function(_, player: any, data: RemoteProtocol.RespawnOptionsData)
			table.insert(sentOptions, { player = player, data = data })
		end,
	}
	local serviceRegistryStub = {
		get = function(name: string)
			if name == "StatsService" then
				return statsServiceStub
			elseif name == "RemoteService" then
				return remoteServiceStub
			end
			error("unknown service: " .. name)
		end,
	}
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
			return { info = function() end, warn = function() end, error = function() end }
		end,
	}

	local modules: { [string]: any } = {
		["Server/Core/Logger"] = loggerStub,
		["Server/Core/Scheduler"] = schedulerStub,
		["Server/Core/ServiceRegistry"] = serviceRegistryStub,
		["ReplicatedStorage/Shared/Config/World"] = WorldConfig,
		["ReplicatedStorage/Shared/Util/WorldNodes"] = WorldNodes,
		["ReplicatedStorage/Shared/Net/RemoteProtocol"] = RemoteProtocol,
	}

	local env = setmetatable({
		game = {
			GetService = function(_, serviceName: string)
				if serviceName == "Players" then
					return playersStub
				elseif serviceName == "ReplicatedStorage" then
					return makeNode("ReplicatedStorage")
				end
				error("unexpected service: " .. serviceName)
			end,
		},
		workspace = { FallenPartsDestroyHeight = -500 },
		script = { Parent = { Parent = makeNode("Server") } },
		Enum = { Material = { Air = "Air", Plastic = "Plastic" } },
		CFrame = { new = makeCFrame },
		Vector3 = { zero = makeVector3(0, 0, 0) },
		task = {
			spawn = function(fn: () -> ())
				fn()
			end,
		},
		os = setmetatable({
			clock = function(): number
				return now
			end,
		}, { __index = os }),
		require = function(node: any)
			local mod = modules[node.path]
			assert(mod ~= nil, "unexpected require: " .. tostring(node.path))
			return mod
		end,
	}, { __index = getfenv(0) })

	setfenv(chunk :: any, env)
	local service = (chunk :: any)()
	service:Init()
	service:Start()

	return {
		service = service,
		playersStub = playersStub,
		sentOptions = sentOptions,
		grantedProtections = grantedProtections,
		tick = function()
			assert(scheduledCallback ~= nil, "scheduler callback not registered")
			scheduledCallback()
		end,
		advance = function(dt: number)
			now += dt
		end,
	}
end

local function loadStatsServiceForProtection()
	local source = fs.readFile("src/server/Services/StatsService.luau")
	local chunk, compileErr = loadstring(source, "=StatsService")
	check(chunk ~= nil, tostring(compileErr))

	local now = 100
	local modules: { [string]: any } = {
		["Server/Core/Logger"] = {
			scope = function()
				return { info = function() end, warn = function() end, error = function() end }
			end,
		},
		["Server/Core/Scheduler"] = {
			every = function()
				return function() end
			end,
		},
		["Server/Core/ServiceRegistry"] = {
			get = function(name: string)
				if name == "DataService" then
					return { MarkDirty = function() end }
				end
				error("unknown service: " .. name)
			end,
		},
		["ReplicatedStorage/Shared/Config/Balance"] = Balance,
		["ReplicatedStorage/Shared/Types/PlayerData"] = PlayerData,
		["ReplicatedStorage/Shared/Util/Progression"] = ProgressionModule,
		["ReplicatedStorage/Shared/Util/StatsCalc"] = StatsCalcModule,
		["ReplicatedStorage/Shared/Util/StaminaModel"] = StaminaModelModule,
		["ReplicatedStorage/Shared/Util/StatModifiers"] = StatModifiersModule,
		["ReplicatedStorage/Shared/Util/EquipmentModel"] = require("../shared/Util/EquipmentModel"),
	}

	local env = setmetatable({
		game = {
			GetService = function(_, serviceName: string)
				if serviceName == "ReplicatedStorage" then
					return makeNode("ReplicatedStorage")
				end
				error("unexpected service: " .. serviceName)
			end,
		},
		script = { Parent = { Parent = makeNode("Server") } },
		os = setmetatable({
			clock = function(): number
				return now
			end,
		}, { __index = os }),
		require = function(node: any)
			return assert(modules[node.path], "unexpected require: " .. tostring(node.path))
		end,
	}, { __index = getfenv(0) })

	setfenv(chunk :: any, env)
	local service = (chunk :: any)()
	service:Init()
	service:Start()

	return {
		service = service,
		advance = function(dt: number)
			now += dt
		end,
	}
end

local function makeTestPlayer(userId: number, onAfterCharAdded: ((hum: any, root: any) -> ())?)
	local charAdded = makeSignal()
	local loadCount = 0
	local failRemaining = 0
	local lastRoot: any = nil
	local lastHumanoid: any = nil
	local player: any = {
		UserId = userId,
		Character = nil,
		CharacterAdded = charAdded,
	}
	function player:LoadCharacter()
		if failRemaining > 0 then
			failRemaining -= 1
			error("simulated LoadCharacter failure")
		end
		loadCount += 1
		local char, hum, root = makeCharacter(0, 100, 0, "Air")
		player.Character = char
		lastHumanoid = hum
		lastRoot = root
		charAdded:Fire(char)
		-- เลียนแบบ Roblox จริง: engine เขียนทับตำแหน่งกลับไป (0, 103, 0) หลัง CharacterAdded และก่อน LoadCharacter return
		root.CFrame = makeCFrame(0, 103, 0)
		root.Position = makeVector3(0, 103, 0)
		if onAfterCharAdded ~= nil then
			onAfterCharAdded(hum, root)
		end
	end
	return {
		player = player,
		failNextLoads = function(count: number)
			failRemaining = count
		end,
		getLoadCount = function()
			return loadCount
		end,
		getRoot = function()
			return lastRoot
		end,
		getHumanoid = function()
			return lastHumanoid
		end,
		charAdded = charAdded,
	}
end

local suite = {}

function suite.run()
	-- 1) Config: START_NODE_ID มีจริงเป็น Village, มีอย่างน้อย 2 หมู่บ้าน 2 เขตปลอดภัย, ไม่ทับโซนมอน (>= 10 studs)
	local startNode = WorldNodes.GetNodeById(WorldConfig.NODES, WorldConfig.START_NODE_ID)
	check(startNode ~= nil and startNode.kind == "Village", "START_NODE_ID must reference an existing Village node")

	local villageCount = 0
	local safeZoneCount = 0
	for _, node in WorldConfig.NODES do
		if node.kind == "Village" then
			villageCount += 1
		elseif node.kind == "SafeZone" then
			safeZoneCount += 1
		end
		for _, zone in MonstersConfig.SPAWN_ZONES do
			local clearance = WorldNodes.ZoneClearanceXZ(node, zone.center, zone.radius)
			check(
				clearance >= WorldConfig.MIN_MONSTER_ZONE_CLEARANCE,
				string.format("node %s too close to zone %s (clearance=%.2f)", node.id, zone.zoneId, clearance)
			)
		end
	end
	check(villageCount >= 2 and safeZoneCount >= 2, "must have at least 2 villages and 2 safe zones")

	-- 2) WorldNodes: โหนดใกล้สุดต่อชนิด + ขอบรัศมีพอดี/เกิน (แนวราบ XZ)
	local nearestEastSafe = WorldNodes.FindNearestByKind(WorldConfig.NODES, "SafeZone", 50, -60)
	check(nearestEastSafe ~= nil and nearestEastSafe.id == "east_outpost")
	local nearestWestSafe = WorldNodes.FindNearestByKind(WorldConfig.NODES, "SafeZone", -40, -60)
	check(nearestWestSafe ~= nil and nearestWestSafe.id == "west_outpost")
	local nearestNorthVillage = WorldNodes.FindNearestByKind(WorldConfig.NODES, "Village", 0, -100)
	check(nearestNorthVillage ~= nil and nearestNorthVillage.id == "north_fishing_village")
	local nearestStartVillage = WorldNodes.FindNearestByKind(WorldConfig.NODES, "Village", 0, 0)
	check(nearestStartVillage ~= nil and nearestStartVillage.id == "coastal_capital")

	local cap = startNode :: WorldConfig.WorldNode
	check(WorldNodes.IsInsideNode(cap.center[1] + cap.radius, cap.center[3], cap), "exact radius edge must be inside")
	check(
		not WorldNodes.IsInsideNode(cap.center[1] + cap.radius + 0.01, cap.center[3], cap),
		"outside radius must be false"
	)

	-- 3) RemoteProtocol: RespawnChooseIntent & RespawnOptions
	local v = RemoteProtocol.PAYLOAD_VERSION
	for _, choice in { "DeathPoint", "SafeZone", "Village" } do
		local res = RemoteProtocol.ValidateRespawnChooseIntent(
			RemoteProtocol.BuildRespawnChooseIntent(choice :: RemoteProtocol.RespawnChoice)
		)
		check(res.ok and res.choice == choice)
	end
	check(not RemoteProtocol.ValidateRespawnChooseIntent({ v = v, choice = "BossRoom" }).ok)
	check(not RemoteProtocol.ValidateRespawnChooseIntent({ v = v, choice = "Village", x = 0, y = 3, z = 0 }).ok)
	check(not RemoteProtocol.ValidateRespawnChooseIntent({ v = 1, choice = "Village" }).ok)

	-- 4) RespawnService: ปิด CharacterAutoLoads, เข้าเกมเกิดที่ START_NODE_ID และได้ spawn protection
	local ctx = loadRespawnService()
	check(ctx.playersStub.CharacterAutoLoads == false)

	local p1 = makeTestPlayer(101)
	ctx.service:OnPlayerLoaded(p1.player)
	check(p1.getLoadCount() == 1)
	check(p1.getRoot().Position.X == cap.center[1] and p1.getRoot().Position.Z == cap.center[3])
	check(
		#ctx.grantedProtections >= 1
			and ctx.grantedProtections[#ctx.grantedProtections].duration == WorldConfig.SPAWN_INVULNERABLE_SECONDS
	)

	-- ส่ง choice ตอนยังไม่ตาย → ปฏิเสธ
	local okAlive, reasonAlive = ctx.service:HandleRespawnChoice(p1.player, "Village")
	check(not okAlive and reasonAlive == "not_dead")

	-- 5) ตายโดยไม่มีตำแหน่งยืนบนพื้น (FloorMaterial ยังเป็น Air) → ปิด DeathPoint และปฏิเสธ
	p1.getHumanoid().Died:Fire()
	check(#ctx.sentOptions == 1)
	check(ctx.sentOptions[1].data.deathPointAvailable == false)
	check(ctx.sentOptions[1].data.deathPointReason == "no_ground_position")

	ctx.advance(WorldConfig.RESPAWN_WAIT_DEATH_POINT)
	local okNoGround, reasonNoGround = ctx.service:HandleRespawnChoice(p1.player, "DeathPoint")
	check(not okNoGround and reasonNoGround == "death_point_unavailable")

	-- เลือก SafeZone ได้ 1 ครั้ง (ตรวจพิกัดปลายทางจริง) และส่งซ้ำต้องไม่เกิดซ้ำ
	local expectedSafe =
		WorldNodes.FindNearestByKind(WorldConfig.NODES, "SafeZone", cap.center[1], cap.center[3]) :: WorldConfig.WorldNode
	local okSafe, errSafe = ctx.service:HandleRespawnChoice(p1.player, "SafeZone")
	check(okSafe and errSafe == nil and p1.getLoadCount() == 2)
	check(p1.getRoot().Position.X == expectedSafe.center[1] and p1.getRoot().Position.Z == expectedSafe.center[3])
	local okDup, reasonDup = ctx.service:HandleRespawnChoice(p1.player, "Village")
	check(not okDup and reasonDup == "not_dead" and p1.getLoadCount() == 2)

	-- 5b) เลือก Village → เกิดที่หมู่บ้านใกล้สุดจริง
	p1.getHumanoid().FloorMaterial = "Plastic"
	p1.getRoot().Position = makeVector3(0, 3, -110) -- ใกล้ north_fishing_village
	ctx.tick()
	p1.getHumanoid().Died:Fire()
	ctx.advance(WorldConfig.RESPAWN_WAIT_VILLAGE)
	local okVil, errVil = ctx.service:HandleRespawnChoice(p1.player, "Village")
	check(okVil and errVil == nil and p1.getLoadCount() == 3)
	check(p1.getRoot().Position.X == 0 and p1.getRoot().Position.Z == -140)

	-- 6) บันทึกตำแหน่งบนพื้นแล้วตาย → ก่อนครบเวลาต้องถูกปฏิเสธ, ครบ 10 วิเกิดที่จุดยืนบนพื้นล่าสุด
	p1.getHumanoid().FloorMaterial = "Plastic"
	p1.getRoot().Position = makeVector3(12, 3, -55)
	ctx.tick()
	p1.getHumanoid().Died:Fire()
	check(#ctx.sentOptions == 3 and ctx.sentOptions[3].data.deathPointAvailable == true)

	ctx.advance(WorldConfig.RESPAWN_WAIT_DEATH_POINT - 1)
	local okEarly, reasonEarly = ctx.service:HandleRespawnChoice(p1.player, "DeathPoint")
	check(not okEarly and reasonEarly == "wait_not_elapsed")

	ctx.advance(1)
	local okDeath, errDeath = ctx.service:HandleRespawnChoice(p1.player, "DeathPoint")
	check(okDeath and errDeath == nil and p1.getLoadCount() == 4)
	check(p1.getRoot().Position.X == 12 and p1.getRoot().Position.Z == -55)

	-- 7) หมดเวลา 60 วิ → เกิดอัตโนมัติที่หมู่บ้านใกล้สุด
	p1.getHumanoid().FloorMaterial = "Plastic"
	p1.getRoot().Position = makeVector3(0, 3, -110) -- ใกล้ north_fishing_village
	ctx.tick()
	p1.getHumanoid().Died:Fire()
	ctx.advance(WorldConfig.RESPAWN_AUTO_TIMEOUT - 1)
	ctx.tick()
	check(p1.getLoadCount() == 4)
	ctx.advance(1)
	ctx.tick()
	check(p1.getLoadCount() == 5)
	check(p1.getRoot().Position.X == 0 and p1.getRoot().Position.Z == -140)

	-- 8) ออกเกมระหว่างรอ → ล้าง state และ connection, ครบเวลาแล้วไม่เกิดใหม่
	p1.getHumanoid().Died:Fire()
	check(ctx.service:IsPlayerDead(p1.player))
	ctx.service:OnPlayerRemoving(p1.player)
	check(not ctx.service:IsPlayerDead(p1.player))
	check(p1.charAdded:ListenerCount() == 0)
	ctx.advance(WorldConfig.RESPAWN_AUTO_TIMEOUT + 5)
	ctx.tick()
	check(p1.getLoadCount() == 5)

	-- 8b) LoadCharacter error ครั้งแรก → ไม่ค้าง, เว้นช่วงก่อนลองใหม่ และครั้งถัดไปสำเร็จ (ทั้งเข้าเกมครั้งแรกและเกิดหลังตาย)
	local p2 = makeTestPlayer(102)
	p2.failNextLoads(1)
	ctx.service:OnPlayerLoaded(p2.player)
	check(p2.getLoadCount() == 0)
	ctx.advance(0.5)
	ctx.tick()
	check(p2.getLoadCount() == 0, "must wait retry interval before retrying LoadCharacter")
	ctx.advance(0.6)
	ctx.tick()
	check(p2.getLoadCount() == 1)
	check(p2.getRoot().Position.X == cap.center[1] and p2.getRoot().Position.Z == cap.center[3])

	-- เกิดหลังตาย error ครั้งแรก → กันส่ง choice ซ้ำ แล้วลองใหม่สำเร็จในรอบถัดไป
	p2.getHumanoid().Died:Fire()
	ctx.advance(WorldConfig.RESPAWN_WAIT_SAFE_ZONE)
	p2.failNextLoads(1)
	local okRetryChoice = ctx.service:HandleRespawnChoice(p2.player, "SafeZone")
	check(okRetryChoice and p2.getLoadCount() == 1)
	local okDupDuringRetry = ctx.service:HandleRespawnChoice(p2.player, "Village")
	check(not okDupDuringRetry, "must not allow second choice while retry is pending")
	ctx.advance(1.0)
	ctx.tick()
	check(p2.getLoadCount() == 2)

	-- ออกเกมระหว่างรอ retry → ไม่เรียก LoadCharacter อีก
	p2.getHumanoid().Died:Fire()
	ctx.advance(WorldConfig.RESPAWN_WAIT_VILLAGE)
	p2.failNextLoads(1)
	check(ctx.service:HandleRespawnChoice(p2.player, "Village"))
	ctx.service:OnPlayerRemoving(p2.player)
	ctx.advance(2.0)
	ctx.tick()
	check(p2.getLoadCount() == 2)

	-- 8c) ระหว่างยังไม่วางที่จุดหมาย: ห้ามบันทึกตำแหน่งพื้น และต้องมีช่วงกันดาเมจก่อนวาง + รีเซ็ต 3 วิหลังวางเสร็จ
	local protCountBeforeP3 = #ctx.grantedProtections
	local protCountMidLoad = 0
	local p3 = makeTestPlayer(103, function(hum: any, root: any)
		protCountMidLoad = #ctx.grantedProtections
		-- จำลองว่าพื้นแตะตอนยังอยู่ที่ (0, 103, 0) ระหว่าง LoadCharacter ยังไม่ return
		hum.FloorMaterial = "Plastic"
		root.Position = makeVector3(0, 4, 0)
		ctx.tick()
	end)
	ctx.service:OnPlayerLoaded(p3.player)
	check(protCountMidLoad > protCountBeforeP3, "spawn protection must be active before placement completes")
	check(#ctx.grantedProtections > protCountMidLoad, "spawn protection must be reset after placement completes")
	check(ctx.grantedProtections[#ctx.grantedProtections].duration == WorldConfig.SPAWN_INVULNERABLE_SECONDS)
	check(p3.getRoot().Position.X == cap.center[1] and p3.getRoot().Position.Z == cap.center[3])
	-- ตายทันทีหลังวางเสร็จโดยยังไม่ได้ tick บนพื้น → ต้องไม่มีตำแหน่งพื้น (ไม่แอบจำ (0,4,0) ระหว่างทาง)
	p3.getHumanoid().Died:Fire()
	check(ctx.sentOptions[#ctx.sentOptions].data.deathPointAvailable == false)

	-- 8d) LoadCharacter สำเร็จแต่ตัวละครไม่มี Humanoid/HumanoidRootPart → ตั้ง retry และลองใหม่จนสำเร็จ
	local p4CharAdded = makeSignal()
	local p4Loads = 0
	local p4Root: any = nil
	local p4: any = { UserId = 104, Character = nil, CharacterAdded = p4CharAdded }
	function p4:LoadCharacter()
		p4Loads += 1
		if p4Loads == 1 then
			local brokenChar = {
				Parent = {},
				FindFirstChildOfClass = function()
					return nil
				end,
				FindFirstChild = function()
					return nil
				end,
				WaitForChild = function()
					return nil
				end,
			}
			p4.Character = brokenChar
			p4CharAdded:Fire(brokenChar)
			return
		end
		local char, _hum, root = makeCharacter(0, 100, 0, "Air")
		p4.Character = char
		p4Root = root
		p4CharAdded:Fire(char)
		root.CFrame = makeCFrame(0, 103, 0)
		root.Position = makeVector3(0, 103, 0)
	end
	ctx.service:OnPlayerLoaded(p4)
	check(p4Loads == 1 and p4Root == nil)
	ctx.advance(1.0)
	ctx.tick()
	check(p4Loads == 2 and p4Root ~= nil)
	check(p4Root.Position.X == cap.center[1] and p4Root.Position.Z == cap.center[3])

	ctx.service:Stop()

	-- 9) StatsService: ช่วงไม่โดนดาเมจ 3 วิ, หลุดทันทีเมื่อโจมตี (ClearSpawnProtection), และหมดอายุเองเมื่อครบเวลา
	local statsCtx = loadStatsServiceForProtection()
	local statsPlayer: any = { UserId = 202, Character = nil, CharacterAdded = makeSignal() }
	statsCtx.service:AttachPlayer(statsPlayer, PlayerData.CreateDefault(0))
	local initialHp = statsCtx.service:GetState(statsPlayer).currentHp

	check(statsCtx.service:GrantSpawnProtection(statsPlayer, WorldConfig.SPAWN_INVULNERABLE_SECONDS))
	check(statsCtx.service:IsSpawnProtected(statsPlayer))
	check(not statsCtx.service:DamagePlayer(statsPlayer, 100), "damage must be blocked during spawn protection")
	check(statsCtx.service:GetState(statsPlayer).currentHp == initialHp)

	-- หลุดทันทีเมื่อโจมตี
	statsCtx.service:ClearSpawnProtection(statsPlayer)
	check(not statsCtx.service:IsSpawnProtected(statsPlayer))
	check(statsCtx.service:DamagePlayer(statsPlayer, 100))
	check(statsCtx.service:GetState(statsPlayer).currentHp == initialHp - 100)

	-- หมดอายุเองหลังครบ 3 วิ
	check(statsCtx.service:GrantSpawnProtection(statsPlayer, WorldConfig.SPAWN_INVULNERABLE_SECONDS))
	statsCtx.advance(WorldConfig.SPAWN_INVULNERABLE_SECONDS - 0.1)
	check(not statsCtx.service:DamagePlayer(statsPlayer, 50))
	statsCtx.advance(0.2)
	check(statsCtx.service:DamagePlayer(statsPlayer, 50))
	check(statsCtx.service:GetState(statsPlayer).currentHp == initialHp - 150)

	statsCtx.service:Stop()

	-- 10) MonsterAI: มอนไม่เล็งผู้เล่นในโหนด และถ้ากำลังไล่อยู่แล้วผู้เล่นเข้าโหนดต้องปล่อยเป้ากลับบ้าน
	local meleeCfg = MonstersConfig.ARCHETYPES.Melee
	local safeCandidate: MonsterAI.TargetCandidate = {
		id = "p1",
		x = 10,
		z = 0,
		alive = true,
		inSafeZone = true,
	}
	check(MonsterAI.FindNearestTarget(0, 0, { safeCandidate }, 40) == nil, "monster must ignore target in safe zone")

	local chasingMonster: MonsterAI.MonsterSnapshot = {
		archetype = "Melee",
		state = "Chase",
		x = 15,
		z = 0,
		homeX = 0,
		homeZ = 0,
		targetId = "p1",
		nextAttackAt = 0,
		nextBuffAt = 0,
	}
	local decision = MonsterAI.Step(chasingMonster, {
		now = 10,
		candidates = { safeCandidate },
		hasAllyInBuffRadius = false,
		aggroRange = 40,
		leashRange = 80,
		returnStopDistance = 3,
		archetypeConfig = meleeCfg,
	})
	check(decision.nextState == "Return" and decision.targetId == nil and decision.resetHp)
end

return suite
