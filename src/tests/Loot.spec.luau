--!strict
--[[
	Loot.spec — ทดสอบขอบเขตการสุ่มของ LootTable (0%, 100%, เท่ากับอัตราพอดี) และการตีมอนที่ตายแล้วซ้ำไม่ดรอปอีก
]]

local fs = require("@lune/fs")
local Balance = require("../shared/Config/Balance")
local ItemsConfig = require("../shared/Config/Items")
local MonstersConfig = require("../shared/Config/Monsters")
local WorldConfig = require("../shared/Config/World")
local MonsterStats = require("../shared/Util/MonsterStats")
local MonsterAI = require("../shared/Util/MonsterAI")
local WorldNodes = require("../shared/Util/WorldNodes")
local StatModifiersModule = require("../shared/Util/StatModifiers")
local LootTable = require("../shared/Util/LootTable")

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

local function testDoubleKillNoDoubleLoot()
	local source = fs.readFile("src/server/Services/MonsterService.luau")
	local chunk, compileErr = loadstring(source, "=MonsterService")
	check(chunk ~= nil, tostring(compileErr))

	local lootCalls = 0
	local expCalls = 0

	local function makeFakePart()
		local part: any = {
			Name = "HumanoidRootPart",
			Position = { X = 0, Y = 3, Z = 0 },
			Size = { X = 4, Y = 6, Z = 4 },
			CFrame = {},
			AssemblyLinearVelocity = {},
			Parent = nil,
		}
		function part:SetNetworkOwner() end
		function part:FindFirstChild()
			return nil
		end
		function part:IsA(className: string)
			return className == "BasePart"
		end
		function part:Destroy() end
		return part
	end

	local function makeFakeHumanoid()
		local hum: any = { WalkSpeed = 12 }
		function hum:SetStateEnabled() end
		function hum:MoveTo() end
		function hum:IsA(className: string)
			return className == "Humanoid"
		end
		return hum
	end

	local function makeFakeModel()
		local attrs: { [string]: any } = {}
		local rp = makeFakePart()
		local hum = makeFakeHumanoid()
		local model: any = {
			Name = "Monster",
			PrimaryPart = rp,
			Parent = nil,
		}
		function model:SetAttribute(k: string, v: any)
			attrs[k] = v
		end
		function model:FindFirstChildOfClass(className: string)
			if className == "Humanoid" then
				return hum
			end
			return nil
		end
		function model:Clone()
			return makeFakeModel()
		end
		function model:Destroy() end
		return model
	end

	local fakeFolder: any = { Name = "Monsters" }
	function fakeFolder:IsA(c: string)
		return c == "Folder"
	end

	local fakeWorkspace: any = {}
	function fakeWorkspace:FindFirstChild()
		return fakeFolder
	end

	local instanceStub = {
		new = function(className: string)
			if className == "Model" then
				return makeFakeModel()
			elseif className == "Part" then
				return makeFakePart()
			elseif className == "Humanoid" then
				return makeFakeHumanoid()
			end
			local obj: any = { ClassName = className }
			function obj:Destroy() end
			return obj
		end,
	}

	local attacks = 0
	local statsStub = {
		MarkBasicAttack = function()
			attacks += 1
		end,
		GetState = function()
			return { currentHp = 1000 }
		end,
		GetDerivedStats = function()
			return { ap = 999, dp = 10, accuracy = 100, evasion = 0, critScore = 0, critDamageBonus = 0 }
		end,
		AddExp = function()
			expCalls += 1
		end,
		ClearSpawnProtection = function() end,
	}
	local combatStub = {
		ResolveAttack = function()
			return { hit = attacks > 0, crit = false, damage = if attacks > 0 then 9999 else 0 }
		end,
	}
	local lootStub = {
		GrantMonsterLoot = function()
			lootCalls += 1
		end,
	}
	local remoteStub = {
		BroadcastHitResult = function() end,
	}

	local registryStub = {
		get = function(name: string)
			if name == "StatsService" then
				return statsStub
			elseif name == "CombatService" then
				return combatStub
			elseif name == "LootService" then
				return lootStub
			elseif name == "RemoteService" then
				return remoteStub
			end
			error("unknown service: " .. name)
		end,
	}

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
		["Server/Core/ServiceRegistry"] = registryStub,
		["ReplicatedStorage/Shared/Config/Balance"] = Balance,
		["ReplicatedStorage/Shared/Config/Monsters"] = MonstersConfig,
		["ReplicatedStorage/Shared/Config/World"] = WorldConfig,
		["ReplicatedStorage/Shared/Util/MonsterStats"] = MonsterStats,
		["ReplicatedStorage/Shared/Util/MonsterAI"] = MonsterAI,
		["ReplicatedStorage/Shared/Util/WorldNodes"] = WorldNodes,
		["ReplicatedStorage/Shared/Util/StatModifiers"] = StatModifiersModule,
	}

	local gameStub = {
		GetService = function(_, name: string): any
			if name == "Players" then
				return {
					PlayerRemoving = {
						Connect = function()
							return { Disconnect = function() end }
						end,
					},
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

	local env = setmetatable({
		game = gameStub,
		workspace = fakeWorkspace,
		script = { Parent = { Parent = makeNode("Server") } },
		Instance = instanceStub,
		Vector3 = {
			new = function(x, y, z)
				return { X = x, Y = y, Z = z }
			end,
			zero = { X = 0, Y = 0, Z = 0 },
		},
		CFrame = {
			new = function(x, y, z)
				return { X = x, Y = y, Z = z }
			end,
		},
		Color3 = {
			fromRGB = function(r, g, b)
				return { r, g, b }
			end,
		},
		UDim2 = {
			fromOffset = function(x, y)
				return { x, y }
			end,
			fromScale = function(x, y)
				return { x, y }
			end,
		},
		Enum = {
			Material = { SmoothPlastic = "SmoothPlastic" },
			HumanoidDisplayDistanceType = { None = "None" },
			HumanoidStateType = { FallingDown = "FallingDown", Ragdoll = "Ragdoll" },
			Font = { SourceSansBold = "SourceSansBold" },
		},
		require = function(node: any)
			local mod = modules[node.path]
			assert(mod ~= nil, "unregistered module: " .. tostring(node.path))
			return mod
		end,
	}, { __index = getfenv(0) })

	setfenv(chunk :: any, env)
	local monsterService = (chunk :: any)()
	monsterService:Init()
	monsterService:Start()

	-- หา id มอนตัวแรกที่เกิด (starter_test_zone_Melee_1)
	local targetId = "starter_test_zone_Melee_1"
	local root = makeFakePart()
	root.Position.Z = -6 -- พ้นเขตปลอดภัย แต่อยู่ในระยะตีมอนจำลองที่จุดกำเนิด
	local player = { UserId = 7, Character = {
		FindFirstChild = function()
			return root
		end,
	} }

	-- ตีพลาดยังนับเป็นการโจมตี แต่คำสั่งที่ติดคูลดาวน์ไม่ต่อเวลา
	check(monsterService:HandlePlayerBasicAttack(player, targetId) and attacks == 1)
	local accepted, reason = monsterService:HandlePlayerBasicAttack(player, targetId)
	check(not accepted and reason == "cooldown" and attacks == 1)

	-- ตีตายครั้งที่ 1 → ให้ EXP และดรอป 1 ครั้ง
	local ok1 = monsterService:ApplyPlayerAttack(player, targetId)
	check(ok1 and expCalls == 1 and lootCalls == 1)

	-- ตีมอนที่ตายแล้วซ้ำ → ปฏิเสธด้วย target_dead และต้องไม่ดรอป/ไม่ให้ EXP ซ้ำ
	local ok2, reason2 = monsterService:ApplyPlayerAttack(player, targetId)
	check(not ok2 and reason2 == "target_dead")
	check(expCalls == 1 and lootCalls == 1)

	monsterService:Stop()
end

local suite = {}

function suite.run()
	-- 1) ขอบเขต 0% / 100% / เลขสุ่มเท่ากับอัตราพอดี
	local customCfg = {
		LOOT_TABLES = {
			Edge = {
				{ itemId = "never_drop", chance = 0, count = 1 },
				{ itemId = "always_drop", chance = 1, count = 2 },
				{ itemId = "exact_edge", chance = 0.60, count = 1 },
			},
		},
	}

	-- roll = 0.0: 0% ต้องไม่ดรอป, 100% ดรอป, 60% ดรอป
	local d0 = LootTable.Roll(customCfg, "Edge", function()
		return 0.0
	end)
	check(#d0 == 2 and d0[1].itemId == "always_drop" and d0[1].count == 2 and d0[2].itemId == "exact_edge")

	-- roll = 0.60 (เท่ากับอัตราพอดี): exact_edge ต้องดรอป
	local dExact = LootTable.Roll(customCfg, "Edge", function()
		return 0.60
	end)
	check(#dExact == 2 and dExact[2].itemId == "exact_edge")

	-- roll = 0.6001 (เกินอัตรา): exact_edge ไม่ดรอป, 100% ยังดรอป
	local dMiss = LootTable.Roll(customCfg, "Edge", function()
		return 0.6001
	end)
	check(#dMiss == 1 and dMiss[1].itemId == "always_drop")

	-- roll = 1.0: 100% ยังดรอป, 0% และ 60% ไม่ดรอป
	local dOne = LootTable.Roll(customCfg, "Edge", function()
		return 1.0
	end)
	check(#dOne == 1 and dOne[1].itemId == "always_drop")

	-- 2) ตารางจริงของ MiniBoss: hide 100% (5), fang 50% (1), core 30% (1), enchant_stone 50% (2) (ต่อท้าย ห้ามสลับลำดับเดิม)
	local normalTable = ItemsConfig.LOOT_TABLES.Melee
	check(
		normalTable[1].itemId == "monster_hide"
			and normalTable[2].itemId == "sharp_fang"
			and normalTable[3].itemId == "enchant_stone"
			and normalTable[3].chance == 0.03
			and normalTable[3].count == 1
			and normalTable[4].itemId == "revive_stone"
			and normalTable[4].chance == 0.02
			and normalTable[4].count == 1
	)
	local rolls = { 0.50, 0.30, 0.50 }
	local idx = 0
	local bossAll = LootTable.Roll(ItemsConfig, "MiniBoss", function()
		idx += 1
		return rolls[idx]
	end)
	check(#bossAll == 4)
	check(bossAll[1].itemId == "monster_hide" and bossAll[1].count == 5)
	check(bossAll[2].itemId == "sharp_fang" and bossAll[2].count == 1)
	check(bossAll[3].itemId == "guardian_core" and bossAll[3].count == 1)
	check(bossAll[4].itemId == "enchant_stone" and bossAll[4].count == 2)

	-- 3) ตีมอนที่ตายแล้วซ้ำต้องไม่ดรอปอีก
	testDoubleKillNoDoubleLoot()
end

return suite
