--!strict
--[[
	StatsService — ค่าหลัก/ค่าเสริม, Stamina, ความเร็วเดิน/วิ่ง และ Stat Modifiers (docs/BALANCE.md §2.1)

	- Server Authority: เป็นเจ้าของ current HP/MP/Stamina, Stamina regen, Humanoid.WalkSpeed และ modifiers
	- HP/MP ไม่มี passive regen (AGENT §1 ข้อ 4) — Stamina ฟื้นอัตโนมัติเมื่อไม่ได้ใช้
	- ตัวเลขทั้งหมดอ่านจาก Config/Balance
]]

local Core = script.Parent.Parent:WaitForChild("Core")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")

local Logger = require(Core:WaitForChild("Logger") :: ModuleScript)
local Scheduler = require(Core:WaitForChild("Scheduler") :: ModuleScript)
local ServiceRegistry = require(Core:WaitForChild("ServiceRegistry") :: ModuleScript)
local Balance = require(Shared:WaitForChild("Config"):WaitForChild("Balance") :: ModuleScript)
local PlayerData = require(Shared:WaitForChild("Types"):WaitForChild("PlayerData") :: ModuleScript)
local ProgressionModule = require(Shared:WaitForChild("Util"):WaitForChild("Progression") :: ModuleScript)
local StatsCalcModule = require(Shared:WaitForChild("Util"):WaitForChild("StatsCalc") :: ModuleScript)
local StaminaModelModule = require(Shared:WaitForChild("Util"):WaitForChild("StaminaModel") :: ModuleScript)
local StatModifiersModule = require(Shared:WaitForChild("Util"):WaitForChild("StatModifiers") :: ModuleScript)

local Progression = ProgressionModule.new(Balance)
local StatsCalc = StatsCalcModule.new(Balance)
local StaminaModel = StaminaModelModule.new(Balance)

local log = Logger.scope("StatsService")

-- tick ความถี่ 10 Hz — ใช้ fixed dt เพื่อให้ Stamina regen คงที่แม้ Heartbeat ผันผวน
local STAMINA_TICK_INTERVAL_SECONDS = 0.1

local MODIFIER_BOUNDS: { [string]: StatModifiersModule.Bounds } = {
	moveSpeed = {
		min = Balance.Movement.MOVE_SPEED_MIN,
		max = Balance.Movement.MOVE_SPEED_MAX,
	},
	maxHp = { min = 1 },
	maxMp = { min = 1 },
	maxStamina = { min = 1 },
	maxWeight = { min = 1 },
}

local DERIVED_MODIFIER_STATS: { [string]: boolean } = {
	maxHp = true,
	maxMp = true,
	maxStamina = true,
	maxWeight = true,
}

type SecondaryKey = "health" | "breath" | "strength"

type RuntimeState = {
	player: Player,
	data: PlayerData.PlayerData,
	derived: StatsCalcModule.Derived,
	modifiers: StatModifiersModule.StatModifiers,
	currentHp: number,
	currentMp: number,
	stamina: StaminaModelModule.State,
	sprinting: boolean,
	attacking: boolean,
	moveSpeed: number,
	characterConnection: RBXScriptConnection?,
	humanoid: Humanoid?,
	appliedWalkSpeed: number?,
}

export type RuntimeSnapshot = {
	level: number,
	exp: number,
	maxHp: number,
	maxMp: number,
	maxStamina: number,
	maxWeight: number,
	currentHp: number,
	currentMp: number,
	currentStamina: number,
	exhausted: boolean,
	sprinting: boolean,
	attacking: boolean,
	moveSpeed: number,
	healthLevel: number,
	breathLevel: number,
	strengthLevel: number,
}

local SECONDARY_KEYS: { [string]: SecondaryKey } = {
	health = "health",
	breath = "breath",
	strength = "strength",
}

local StatsService = {
	Name = "StatsService",
}

local states: { [Player]: RuntimeState } = {}
local cancelTick: (() -> ())? = nil

function StatsService:Init()
	-- ไม่มี state ถาวรตอน boot — รอผู้เล่น join
end

function StatsService:Start()
	cancelTick = Scheduler.every(STAMINA_TICK_INTERVAL_SECONDS, function()
		self:_tick(STAMINA_TICK_INTERVAL_SECONDS)
	end)
end

function StatsService:Stop()
	if cancelTick ~= nil then
		cancelTick()
		cancelTick = nil
	end
	for _, state in pairs(states) do
		if state.characterConnection ~= nil then
			state.characterConnection:Disconnect()
			state.characterConnection = nil
		end
	end
	table.clear(states)
end

function StatsService:_getState(player: Player): RuntimeState?
	return states[player]
end

function StatsService:_computeDerived(state: RuntimeState, now: number): StatsCalcModule.Derived
	local base = StatsCalc:Compute(state.data.level, state.data.stats)
	return {
		level = base.level,
		healthLevel = base.healthLevel,
		breathLevel = base.breathLevel,
		strengthLevel = base.strengthLevel,
		maxHp = state.modifiers:Evaluate("maxHp", base.maxHp, now),
		maxMp = state.modifiers:Evaluate("maxMp", base.maxMp, now),
		maxStamina = state.modifiers:Evaluate("maxStamina", base.maxStamina, now),
		maxWeight = state.modifiers:Evaluate("maxWeight", base.maxWeight, now),
		bonusMaxHp = base.bonusMaxHp,
		bonusMaxMp = base.bonusMaxMp,
		bonusMaxStamina = base.bonusMaxStamina,
		bonusMaxWeight = base.bonusMaxWeight,
	}
end

function StatsService:_recalculate(state: RuntimeState, now: number?)
	local timestamp = now or os.clock()
	local newDerived = self:_computeDerived(state, timestamp)
	local oldDerived = state.derived

	-- เลเวล/ค่าเสริม/บัฟเปลี่ยน: ปรับ current ตามส่วนต่างของ max (ไม่ฮีลเต็มหลอด)
	local hpDelta = newDerived.maxHp - oldDerived.maxHp
	local mpDelta = newDerived.maxMp - oldDerived.maxMp
	local staminaDelta = newDerived.maxStamina - oldDerived.maxStamina

	state.derived = newDerived
	state.currentHp = math.clamp(state.currentHp + hpDelta, 0, newDerived.maxHp)
	state.currentMp = math.clamp(state.currentMp + mpDelta, 0, newDerived.maxMp)

	state.stamina.max = newDerived.maxStamina
	state.stamina.current = math.clamp(state.stamina.current + staminaDelta, 0, newDerived.maxStamina)
end

function StatsService:_markDirty(player: Player)
	ServiceRegistry.get("DataService"):MarkDirty(player)
end

-- ตั้ง Humanoid.WalkSpeed เฉพาะตอนค่าเปลี่ยน (ไม่ set ซ้ำทุก tick)
function StatsService:_syncWalkSpeed(state: RuntimeState, now: number?)
	local timestamp = now or os.clock()
	local baseSpeed = if state.sprinting then Balance.Movement.SPRINT_SPEED else Balance.Movement.WALK_SPEED
	local targetSpeed = state.modifiers:Evaluate("moveSpeed", baseSpeed, timestamp)
	state.moveSpeed = targetSpeed

	local humanoid = state.humanoid
	if humanoid == nil then
		return
	end

	if humanoid.Parent == nil then
		state.humanoid = nil
		state.appliedWalkSpeed = nil
		return
	end

	if state.appliedWalkSpeed == targetSpeed then
		return
	end

	state.appliedWalkSpeed = targetSpeed
	humanoid.WalkSpeed = targetSpeed
end

function StatsService:_bindHumanoid(state: RuntimeState, humanoid: Humanoid)
	state.humanoid = humanoid
	state.appliedWalkSpeed = nil
	self:_syncWalkSpeed(state)
end

function StatsService:_onCharacterAdded(state: RuntimeState, character: Model)
	state.humanoid = nil
	state.appliedWalkSpeed = nil

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid ~= nil then
		self:_bindHumanoid(state, humanoid)
		return
	end

	task.spawn(function()
		local found = character:WaitForChild("Humanoid", 10)
		if states[state.player] ~= state or state.player.Character ~= character then
			return
		end
		if found ~= nil and found:IsA("Humanoid") then
			self:_bindHumanoid(state, found)
		end
	end)
end

function StatsService:AttachPlayer(player: Player, data: PlayerData.PlayerData)
	local existing = states[player]
	if existing ~= nil and existing.characterConnection ~= nil then
		existing.characterConnection:Disconnect()
	end

	local derived = StatsCalc:Compute(data.level, data.stats)
	local modifiers = StatModifiersModule.new(MODIFIER_BOUNDS)
	local state: RuntimeState = {
		player = player,
		data = data,
		derived = derived,
		modifiers = modifiers,
		currentHp = derived.maxHp,
		currentMp = derived.maxMp,
		stamina = StaminaModel:New(derived.maxStamina),
		sprinting = false,
		attacking = false,
		moveSpeed = Balance.Movement.WALK_SPEED,
		characterConnection = nil,
		humanoid = nil,
		appliedWalkSpeed = nil,
	}
	states[player] = state

	state.characterConnection = player.CharacterAdded:Connect(function(character: Model)
		self:_onCharacterAdded(state, character)
	end)
	if player.Character ~= nil then
		self:_onCharacterAdded(state, player.Character)
	end
end

function StatsService:DetachPlayer(player: Player)
	local state = states[player]
	if state ~= nil then
		if state.characterConnection ~= nil then
			state.characterConnection:Disconnect()
			state.characterConnection = nil
		end
		states[player] = nil
	end
end

function StatsService:GetDerivedStats(player: Player): StatsCalcModule.Derived?
	local state = states[player]
	if state == nil then
		return nil
	end
	return state.derived
end

function StatsService:GetState(player: Player): RuntimeSnapshot?
	local state = states[player]
	if state == nil then
		return nil
	end

	return {
		level = state.data.level,
		exp = state.data.exp,
		maxHp = state.derived.maxHp,
		maxMp = state.derived.maxMp,
		maxStamina = state.derived.maxStamina,
		maxWeight = state.derived.maxWeight,
		currentHp = state.currentHp,
		currentMp = state.currentMp,
		currentStamina = state.stamina.current,
		exhausted = state.stamina.exhausted,
		sprinting = state.sprinting,
		attacking = state.attacking,
		moveSpeed = state.moveSpeed,
		healthLevel = state.derived.healthLevel,
		breathLevel = state.derived.breathLevel,
		strengthLevel = state.derived.strengthLevel,
	}
end

-- เพิ่ม/แทนที่ runtime stat modifier (ไม่บันทึกถาวรลง PlayerData)
function StatsService:AddModifier(player: Player, modifier: StatModifiersModule.Modifier): boolean
	local state = states[player]
	if state == nil then
		return false
	end

	local prevStat = state.modifiers:Add(modifier)
	local now = os.clock()

	if DERIVED_MODIFIER_STATS[modifier.stat] or (prevStat ~= nil and DERIVED_MODIFIER_STATS[prevStat]) then
		self:_recalculate(state, now)
	end
	if modifier.stat == "moveSpeed" or prevStat == "moveSpeed" then
		self:_syncWalkSpeed(state, now)
	end

	return true
end

-- ลบ runtime stat modifier ตาม id
function StatsService:RemoveModifier(player: Player, id: string): boolean
	local state = states[player]
	if state == nil then
		return false
	end

	local removed, prevStat = state.modifiers:Remove(id)
	if not removed then
		return false
	end

	local now = os.clock()
	if prevStat ~= nil and DERIVED_MODIFIER_STATS[prevStat] then
		self:_recalculate(state, now)
	end
	if prevStat == "moveSpeed" then
		self:_syncWalkSpeed(state, now)
	end

	return true
end

-- เพิ่ม EXP (server-only) — คืนผลการเลื่อนเลเวล หรือ nil ถ้าไม่พบผู้เล่น
function StatsService:AddExp(player: Player, amount: number): ProgressionModule.Result?
	assert(
		type(amount) == "number" and amount >= 0 and amount % 1 == 0,
		"StatsService.AddExp: amount must be a non-negative integer"
	)

	local state = states[player]
	if state == nil then
		return nil
	end

	local result = Progression:AddExp(state.data.level, state.data.exp, amount)
	state.data.level = result.level
	state.data.exp = result.exp

	if result.leveledUp then
		self:_recalculate(state)
		log.info("player leveled up", {
			userId = player.UserId,
			level = result.level,
			levelsGained = result.levelsGained,
		})
	end

	if amount > 0 then
		self:_markDirty(player)
	end

	return result
end

function StatsService:SetSecondaryLevel(player: Player, stat: string, level: number): boolean
	local key = SECONDARY_KEYS[stat]
	if key == nil or type(level) ~= "number" or level % 1 ~= 0 then
		return false
	end
	if level < 1 or level > Balance.Stats.SECONDARY.MAX_LEVEL then
		return false
	end

	local state = states[player]
	if state == nil then
		return false
	end

	if state.data.stats[key] == level then
		return true
	end

	state.data.stats[key] = level
	self:_recalculate(state)
	self:_markDirty(player)
	return true
end

-- เพิ่มเลเวลค่าเสริม (คืนเลเวลใหม่ หรือ nil ถ้าตันแล้ว/ค่าไม่ถูกต้อง)
function StatsService:AddSecondaryLevel(player: Player, stat: string, amount: number?): number?
	local key = SECONDARY_KEYS[stat]
	local delta = amount or 1
	if key == nil or type(delta) ~= "number" or delta < 1 or delta % 1 ~= 0 then
		return nil
	end

	local state = states[player]
	if state == nil then
		return nil
	end

	local current = state.data.stats[key]
	local newLevel = math.min(Balance.Stats.SECONDARY.MAX_LEVEL, current + delta)
	if newLevel == current then
		return nil
	end

	state.data.stats[key] = newLevel
	self:_recalculate(state)
	self:_markDirty(player)
	return newLevel
end

function StatsService:CanSprint(player: Player): boolean
	local state = states[player]
	if state == nil then
		return false
	end
	return StaminaModel:CanSprint(state.stamina)
end

-- Client แจ้ง intent วิ่ง/หยุดวิ่ง — Server เป็นผู้ตัดสินและหัก Stamina ใน _tick
function StatsService:SetSprinting(player: Player, sprinting: boolean): boolean
	local state = states[player]
	if state == nil then
		return false
	end

	if sprinting then
		if not StaminaModel:CanSprint(state.stamina) then
			return false
		end
		state.sprinting = true
		state.stamina.regenDelay = 0
		self:_syncWalkSpeed(state)
		return true
	end

	if state.sprinting then
		state.sprinting = false
		StaminaModel:MarkSprintStop(state.stamina)
		self:_syncWalkSpeed(state)
	end
	return true
end

function StatsService:SetAttacking(player: Player, attacking: boolean): boolean
	local state = states[player]
	if state == nil then
		return false
	end
	state.attacking = attacking
	return true
end

-- ใช้ Stamina กับ Dodge / MobilitySkill (Server เรียกหลัง validate การกระทำแล้ว)
function StatsService:ConsumeStamina(
	player: Player,
	action: StaminaModelModule.StaminaAction,
	mobilityCost: number?
): boolean
	local state = states[player]
	if state == nil then
		return false
	end
	return StaminaModel:Consume(state.stamina, action, mobilityCost)
end

function StatsService:_tick(dt: number)
	local now = os.clock()
	for _, state in pairs(states) do
		local expiredStats = state.modifiers:PruneExpired(now)
		local derivedExpired = false
		for _, stat in expiredStats do
			if DERIVED_MODIFIER_STATS[stat] then
				derivedExpired = true
				break
			end
		end
		if derivedExpired then
			self:_recalculate(state, now)
		end

		if state.sprinting then
			StaminaModel:DrainSprint(state.stamina, dt)
			if state.stamina.current <= 0 then
				state.sprinting = false
			end
		else
			StaminaModel:Tick(state.stamina, dt, state.attacking)
		end

		self:_syncWalkSpeed(state, now)
	end
end

return StatsService
