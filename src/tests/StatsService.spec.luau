--!strict
--[[
	StatsService.spec — ทดสอบ WalkSpeed (เดิน/วิ่ง/หมด Stamina/เกิดใหม่) และ Stat Modifiers ฝั่ง Server
	โหลด StatsService.luau ผ่าน loadstring + setfenv โดย stub Roblox globals
]]

local fs = require("@lune/fs")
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

local function makeHumanoid(initialWalkSpeed: number)
	local died = makeSignal()
	local raw = {
		WalkSpeed = initialWalkSpeed,
		MaxHealth = 100,
		Health = 100,
		Parent = {} :: any,
		Died = died,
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
			if key == "WalkSpeed" then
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

	local now = 100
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
		["ReplicatedStorage/Shared/Util/StatModifiers"] = StatModifiersModule,
		["ReplicatedStorage/Shared/Util/EquipmentModel"] = require("../shared/Util/EquipmentModel"),
	}

	local osProxy = setmetatable({
		clock = function(): number
			return now
		end,
	}, { __index = os })

	local env = setmetatable({
		game = gameStub,
		script = { Parent = { Parent = makeNode("Server") } },
		os = osProxy,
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

	return {
		service = service,
		stepTick = function()
			assert(scheduledCallback ~= nil, "scheduler callback not registered")
			now += 0.1
			scheduledCallback()
		end,
		setNow = function(value: number)
			now = value
		end,
		getNow = function(): number
			return now
		end,
	}
end

local suite = {}

function suite.run()
	local ctx = loadStatsService()
	local statsService = ctx.service

	local charAddedSignal = makeSignal()
	local hum1, hum1Raw = makeHumanoid(16)
	local char1 = makeCharacter(hum1)
	local player = {
		UserId = 42,
		Character = char1,
		CharacterAdded = charAddedSignal,
	}

	local profile = PlayerData.CreateDefault(0)
	statsService:AttachPlayer(player, profile)

	-- 1) เดินปกติ = 16 และไม่เขียน WalkSpeed ซ้ำทุก tick
	check(hum1Raw.WalkSpeed == 16 and hum1Raw.writes == 1)
	check(statsService:GetState(player).moveSpeed == 16)
	ctx.stepTick()
	ctx.stepTick()
	check(hum1Raw.WalkSpeed == 16 and hum1Raw.writes == 1)

	-- 2) เริ่มวิ่ง = 24, หยุดวิ่ง = 16
	check(statsService:SetSprinting(player, true))
	check(hum1Raw.WalkSpeed == 24 and hum1Raw.writes == 2)
	check(statsService:GetState(player).moveSpeed == 24)
	ctx.stepTick()
	check(hum1Raw.writes == 2)

	check(statsService:SetSprinting(player, false))
	check(hum1Raw.WalkSpeed == 16 and hum1Raw.writes == 3)
	check(statsService:GetState(player).moveSpeed == 16)

	-- 3) บัฟความเร็ว ×1.25 → วิ่ง = 30, บัฟซ้อนติดเพดาน 32, ลบบัฟกลับค่าเดิม
	check(statsService:AddModifier(player, { id = "haste", stat = "moveSpeed", kind = "mul", value = 1.25 }))
	check(hum1Raw.WalkSpeed == 20) -- 16 * 1.25
	check(statsService:SetSprinting(player, true))
	check(hum1Raw.WalkSpeed == 30) -- 24 * 1.25

	check(statsService:AddModifier(player, { id = "overclock", stat = "moveSpeed", kind = "mul", value = 1.5 }))
	check(hum1Raw.WalkSpeed == 32) -- 24 * 1.25 * 1.5 = 45 -> clamp 32

	check(statsService:RemoveModifier(player, "overclock"))
	check(hum1Raw.WalkSpeed == 30)
	check(statsService:RemoveModifier(player, "haste"))
	check(hum1Raw.WalkSpeed == 24)

	-- 4) วิ่งจนหมด Stamina (Exhausted) → กลับเป็นความเร็วเดิน 16 อัตโนมัติ
	-- 1020 / 6.5 = 157 ticks → หยุดที่ tick 160 (ยังอยู่ใน delay 0.8s จึงยัง exhausted)
	for _ = 1, 160 do
		ctx.stepTick()
	end
	local exhaustedState = statsService:GetState(player)
	check(exhaustedState.exhausted and not exhaustedState.sprinting)
	check(hum1Raw.WalkSpeed == 16 and exhaustedState.moveSpeed == 16)

	-- 5) บัฟหมดอายุตาม expiresAt ใน tick
	local expiresAt = ctx.getNow() + 0.25
	check(
		statsService:AddModifier(
			player,
			{ id = "short_buff", stat = "moveSpeed", kind = "add", value = 4, expiresAt = expiresAt }
		)
	)
	check(hum1Raw.WalkSpeed == 20)
	ctx.stepTick()
	check(hum1Raw.WalkSpeed == 20)
	ctx.stepTick()
	ctx.stepTick()
	check(hum1Raw.WalkSpeed == 16)

	-- 6) บัฟ maxHp / maxStamina ผ่าน _recalculate (เพิ่ม/ลด current ตามส่วนต่าง และคง field ใน Derived ครบ)
	local beforeHp = statsService:GetState(player)
	check(statsService:AddModifier(player, { id = "hp_food", stat = "maxHp", kind = "add", value = 200 }))
	local afterHp = statsService:GetState(player)
	check(afterHp.maxHp == beforeHp.maxHp + 200 and afterHp.currentHp == beforeHp.currentHp + 200)
	local derivedAfterBuff = statsService:GetDerivedStats(player)
	check(derivedAfterBuff ~= nil)
	check(derivedAfterBuff.hpBase == Balance.Stats.PRIMARY.HP_BASE)
	check(derivedAfterBuff.bonusHp == Balance.Stats.bonusMaxHp(profile.stats.health))
	check(derivedAfterBuff.mpBase == Balance.Stats.PRIMARY.MP_BASE)
	check(derivedAfterBuff.bonusMp == Balance.Stats.bonusMaxMp(profile.stats.health))
	check(derivedAfterBuff.staminaBase == Balance.Stats.PRIMARY.STAMINA_BASE)
	check(derivedAfterBuff.bonusStamina == Balance.Stats.bonusMaxStamina(profile.stats.breath))
	check(derivedAfterBuff.bonusWeight == Balance.Stats.bonusMaxWeight(profile.stats.strength))
	check(derivedAfterBuff.maxHp == beforeHp.maxHp + 200)
	check(statsService:RemoveModifier(player, "hp_food"))
	local revertedHp = statsService:GetState(player)
	check(revertedHp.maxHp == beforeHp.maxHp and revertedHp.currentHp == beforeHp.currentHp)

	-- 6b) บัฟ AP +100% ผ่าน StatModifiers → Derived และ Snapshot สะท้อนค่าต่อสู้ + karma + skillPoints ครบ
	local baseSnap = statsService:GetState(player)
	check(
		baseSnap.ap == Balance.Character.BASE_AP
			and baseSnap.dp == Balance.Character.BASE_DP
			and baseSnap.accuracy == 60
			and baseSnap.evasion == Balance.Character.BASE_EVASION
			and baseSnap.critScore == Balance.Character.BASE_CRIT_SCORE
			and baseSnap.karma == Balance.Character.BASE_KARMA
			and baseSnap.skillPoints == 0
	)
	-- skillPoints คำนวณไม่ติดลบแม้ skillPointsSpent เกินแต้มที่ได้รับ
	profile.skillPointsSpent = 5
	check(statsService:GetState(player).skillPoints == 0)
	profile.skillPointsSpent = 0
	check(statsService:AddModifier(player, { id = "ap_double", stat = "ap", kind = "mul", value = 2.0 }))
	check(statsService:GetDerivedStats(player).ap == Balance.Character.BASE_AP * 2)
	check(statsService:GetState(player).ap == Balance.Character.BASE_AP * 2)
	check(statsService:RemoveModifier(player, "ap_double"))
	check(statsService:GetDerivedStats(player).ap == Balance.Character.BASE_AP)

	-- 7) นั่งย่อ (crouching): WalkSpeed = 8, หยุดวิ่งทันที, วิ่งไม่ได้ขณะนั่ง, ลุกกลับเป็น 16, ตาย/เกิดใหม่กลับเป็นยืน
	check(statsService:SetSprinting(player, false))
	check(statsService:SetCrouching(player, true))
	check(statsService:IsCrouching(player) and statsService:GetState(player).crouching == true)
	check(hum1Raw.WalkSpeed == Balance.Movement.CROUCH_SPEED)
	check(not statsService:SetSprinting(player, true))
	check(not statsService:CanSprint(player))
	check(hum1Raw.WalkSpeed == Balance.Movement.CROUCH_SPEED)

	check(statsService:SetCrouching(player, false))
	check(not statsService:IsCrouching(player) and hum1Raw.WalkSpeed == Balance.Movement.WALK_SPEED)

	-- วิ่งอยู่แล้วกดนั่ง → หยุดวิ่งทันทีและ WalkSpeed = 8
	for _ = 1, 30 do
		ctx.stepTick() -- ฟื้น Stamina ให้พ้น exhausted
	end
	-- ตีต่อเนื่องข้ามเวลาหมดของครั้งแรก ฟื้น 40/s จนครบเวลาครั้งล่าสุด แล้วกลับเป็น 120/s
	local beforeAttack = statsService:GetState(player).currentStamina
	statsService:MarkBasicAttack(player)
	ctx.stepTick()
	check(statsService:GetState(player).currentStamina == beforeAttack + 40 * 0.1)
	local secondAttack = ctx.getNow() + Balance.Character.BASIC_ATTACK_COOLDOWN
	ctx.setNow(secondAttack)
	check(statsService:GetState(player).attacking)
	statsService:MarkBasicAttack(player)
	ctx.setNow(secondAttack + 0.5)
	check(statsService:GetState(player).attacking)
	ctx.setNow(secondAttack + Balance.Stamina.ATTACK_WINDOW_SECONDS)
	check(not statsService:GetState(player).attacking)
	ctx.stepTick()
	check(statsService:GetState(player).currentStamina == beforeAttack + 40 * 0.1 + 120 * 0.1)

	check(statsService:SetSprinting(player, true))
	check(hum1Raw.WalkSpeed == Balance.Movement.SPRINT_SPEED)
	check(statsService:SetCrouching(player, true))
	check(not statsService:GetState(player).sprinting and statsService:IsCrouching(player))
	check(hum1Raw.WalkSpeed == Balance.Movement.CROUCH_SPEED)

	-- ตายตอนนั่ง → กลับเป็นยืน, เกิดใหม่ได้ WalkSpeed ที่ถูกต้อง (รวมบัฟที่ยังค้างอยู่) และ HP ฟื้นเต็ม
	check(statsService:DamagePlayer(player, 200))
	check(statsService:GetState(player).currentHp == hum1Raw.Health)
	check(hum1Raw.Health == statsService:GetState(player).maxHp - 200)

	statsService:MarkBasicAttack(player)
	hum1Raw.Died:Fire()
	check(not statsService:GetState(player).attacking)
	check(not statsService:IsCrouching(player))
	check(statsService:GetState(player).currentHp == 0)
	check(statsService:AddModifier(player, { id = "respawn_buff", stat = "moveSpeed", kind = "mul", value = 1.25 }))
	local hum2, hum2Raw = makeHumanoid(16)
	local char2 = makeCharacter(hum2)
	player.Character = char2
	charAddedSignal:Fire(char2)
	check(not statsService:GetState(player).attacking)
	check(not statsService:IsCrouching(player))
	check(hum2Raw.WalkSpeed == 20 and hum2Raw.writes == 1)
	check(hum2Raw.Health == statsService:GetState(player).maxHp)

	-- 8) DetachPlayer ต้อง disconnect CharacterAdded และ Died
	check(charAddedSignal:ListenerCount() == 1)
	check(hum2Raw.Died:ListenerCount() == 1)
	statsService:DetachPlayer(player)
	check(charAddedSignal:ListenerCount() == 0)
	check(hum2Raw.Died:ListenerCount() == 0)

	statsService:Stop()
end

suite.loadHarness = loadStatsService
suite.makeSignal = makeSignal
suite.makeCharacter = makeCharacter
suite.makeHumanoid = makeHumanoid
return suite
