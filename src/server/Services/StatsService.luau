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
local EquipmentModel = require(Shared:WaitForChild("Util"):WaitForChild("EquipmentModel") :: ModuleScript)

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
	ap = { min = 0 },
	dp = { min = 0 },
	accuracy = { min = 0 },
	evasion = { min = 0 },
	critScore = { min = 0 },
	critDamageBonus = { min = 0 },
}

local DERIVED_MODIFIER_STATS: { [string]: boolean } = {
	maxHp = true,
	maxMp = true,
	maxStamina = true,
	maxWeight = true,
	ap = true,
	dp = true,
	accuracy = true,
	evasion = true,
	critScore = true,
	critDamageBonus = true,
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
	crouching: boolean,
	attackingUntil: number,
	moveSpeed: number,
	invulnerableUntil: number,
	characterConnection: RBXScriptConnection?,
	diedConnection: RBXScriptConnection?,
	humanoid: Humanoid?,
	appliedWalkSpeed: number?,
}

export type RuntimeSnapshot = {
	level: number,
	exp: number,
	skillPoints: number,
	maxHp: number,
	maxMp: number,
	maxStamina: number,
	maxWeight: number,
	currentHp: number,
	currentMp: number,
	currentStamina: number,
	exhausted: boolean,
	sprinting: boolean,
	crouching: boolean,
	attacking: boolean,
	moveSpeed: number,
	ap: number,
	dp: number,
	accuracy: number,
	evasion: number,
	critScore: number,
	karma: number,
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
		if state.diedConnection ~= nil then
			state.diedConnection:Disconnect()
			state.diedConnection = nil
		end
	end
	table.clear(states)
end

function StatsService:_getState(player: Player): RuntimeState?
	return states[player]
end

function StatsService:RefreshEquipment(player: Player)
	local state = states[player]
	if state then
		-- แทนที่ยอดรวมทุกค่า รวมถึงศูนย์เมื่อถอดชิ้นสุดท้าย แล้วคำนวณเพียงรอบเดียว
		for stat, value in EquipmentModel.Stats(state.data) do
			state.modifiers:Add({ id = "equipment:" .. stat, stat = stat, kind = "add", value = value })
		end
		self:_recalculate(state)
	end
end

function StatsService:_computeDerived(state: RuntimeState, now: number): StatsCalcModule.Derived
	local base = StatsCalc:Compute(state.data.level, state.data.stats)
	local derived = table.clone(base)
	derived.maxHp = state.modifiers:Evaluate("maxHp", base.maxHp, now)
	derived.maxMp = state.modifiers:Evaluate("maxMp", base.maxMp, now)
	derived.maxStamina = state.modifiers:Evaluate("maxStamina", base.maxStamina, now)
	derived.maxWeight = state.modifiers:Evaluate("maxWeight", base.maxWeight, now)
	derived.ap = state.modifiers:Evaluate("ap", base.ap, now)
	derived.dp = state.modifiers:Evaluate("dp", base.dp, now)
	derived.accuracy = state.modifiers:Evaluate("accuracy", base.accuracy, now)
	derived.evasion = state.modifiers:Evaluate("evasion", base.evasion, now)
	derived.critScore = state.modifiers:Evaluate("critScore", base.critScore, now)
	derived.critDamageBonus = state.modifiers:Evaluate("critDamageBonus", base.critDamageBonus, now)
	return derived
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
	self:_syncHealth(state)

	if newDerived.maxWeight ~= oldDerived.maxWeight then
		local ok, invService = pcall(ServiceRegistry.get, "InventoryService")
		if ok and invService ~= nil then
			invService:SyncPlayer(state.player)
		end
	end
end

function StatsService:_syncHealth(state: RuntimeState)
	local humanoid = state.humanoid
	if humanoid == nil or humanoid.Parent == nil then
		return
	end
	if humanoid.MaxHealth ~= state.derived.maxHp then
		humanoid.MaxHealth = state.derived.maxHp
	end
	if humanoid.Health ~= state.currentHp then
		humanoid.Health = state.currentHp
	end
end

function StatsService:_markDirty(player: Player)
	ServiceRegistry.get("DataService"):MarkDirty(player)
end

-- ตั้ง Humanoid.WalkSpeed เฉพาะตอนค่าเปลี่ยน (ไม่ set ซ้ำทุก tick)
function StatsService:_syncWalkSpeed(state: RuntimeState, now: number?)
	local timestamp = now or os.clock()
	local baseSpeed = if state.crouching
		then Balance.Movement.CROUCH_SPEED
		elseif state.sprinting then Balance.Movement.SPRINT_SPEED
		else Balance.Movement.WALK_SPEED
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
	if state.diedConnection ~= nil then
		state.diedConnection:Disconnect()
		state.diedConnection = nil
	end
	state.humanoid = humanoid
	state.appliedWalkSpeed = nil
	state.diedConnection = humanoid.Died:Connect(function()
		if states[state.player] ~= state then
			return
		end
		state.currentHp = 0
		state.attackingUntil = 0
		state.invulnerableUntil = 0
		state.crouching = false
		if state.sprinting then
			state.sprinting = false
			StaminaModel:MarkSprintStop(state.stamina)
		end
		self:_syncWalkSpeed(state)
	end)
	self:_syncHealth(state)
	self:_syncWalkSpeed(state)
end

function StatsService:_onCharacterAdded(state: RuntimeState, character: Model)
	if state.diedConnection ~= nil then
		state.diedConnection:Disconnect()
		state.diedConnection = nil
	end
	state.humanoid = nil
	state.appliedWalkSpeed = nil
	self:RefreshEquipment(state.player)
	-- ตาย/เกิดใหม่ → กลับเป็นยืนและฟื้น HP/MP เต็ม (ไม่มี passive regen ระหว่างเล่น — AGENT §1 ข้อ 4)
	state.crouching = false
	state.sprinting = false
	state.attackingUntil = 0
	state.currentHp = state.derived.maxHp
	state.currentMp = state.derived.maxMp

	-- ลบสคริปต์ Health regen พื้นฐานของ Roblox เพื่อยึดกฎห้าม passive HP regen
	local findChild = (character :: any).FindFirstChild
	if type(findChild) == "function" then
		local defaultHealthScript = character:FindFirstChild("Health")
		if defaultHealthScript ~= nil and defaultHealthScript:IsA("Script") then
			defaultHealthScript:Destroy()
		end
	end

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
	if existing ~= nil then
		if existing.characterConnection ~= nil then
			existing.characterConnection:Disconnect()
		end
		if existing.diedConnection ~= nil then
			existing.diedConnection:Disconnect()
		end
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
		crouching = false,
		attackingUntil = 0,
		moveSpeed = Balance.Movement.WALK_SPEED,
		invulnerableUntil = 0,
		characterConnection = nil,
		diedConnection = nil,
		humanoid = nil,
		appliedWalkSpeed = nil,
	}
	states[player] = state

	state.characterConnection = player.CharacterAdded:Connect(function(character: Model)
		self:_onCharacterAdded(state, character)
	end)
	if player.Character ~= nil then
		self:_onCharacterAdded(state, player.Character)
	else
		self:RefreshEquipment(player)
	end
end

function StatsService:DetachPlayer(player: Player)
	local state = states[player]
	if state ~= nil then
		if state.characterConnection ~= nil then
			state.characterConnection:Disconnect()
			state.characterConnection = nil
		end
		if state.diedConnection ~= nil then
			state.diedConnection:Disconnect()
			state.diedConnection = nil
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

	local availableSkillPoints =
		math.max(0, (state.data.level - 1) * Balance.Character.SKILL_POINTS_PER_LEVEL - state.data.skillPointsSpent)

	return {
		level = state.data.level,
		exp = state.data.exp,
		skillPoints = availableSkillPoints,
		maxHp = state.derived.maxHp,
		maxMp = state.derived.maxMp,
		maxStamina = state.derived.maxStamina,
		maxWeight = state.derived.maxWeight,
		currentHp = state.currentHp,
		currentMp = state.currentMp,
		currentStamina = state.stamina.current,
		exhausted = state.stamina.exhausted,
		sprinting = state.sprinting,
		crouching = state.crouching,
		attacking = os.clock() < state.attackingUntil,
		moveSpeed = state.moveSpeed,
		ap = state.derived.ap,
		dp = state.derived.dp,
		accuracy = state.derived.accuracy,
		evasion = state.derived.evasion,
		critScore = state.derived.critScore,
		karma = state.data.karma,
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

function StatsService:ApplyDeathPenalty(player: Player): number
	local state = states[player]
	if state == nil or state.data.level >= Balance.MAX_LEVEL then
		return 0
	end
	local data = state.data
	local lost = math.min(data.exp, math.floor(Balance.expToNext(data.level) * Balance.DEATH_EXP_LOSS_RATE))
	if lost > 0 then
		data.exp -= lost
		self:_markDirty(player)
	end
	return lost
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
	return not state.crouching and StaminaModel:CanSprint(state.stamina)
end

function StatsService:IsCrouching(player: Player): boolean
	local state = states[player]
	if state == nil then
		return false
	end
	return state.crouching
end

-- Client แจ้ง intent นั่งย่อ/ลุก — Server คุม WalkSpeed และหยุดวิ่งทันทีเมื่อนั่งย่อ
function StatsService:SetCrouching(player: Player, crouching: boolean): boolean
	local state = states[player]
	if state == nil then
		return false
	end

	if state.crouching == crouching then
		return true
	end

	state.crouching = crouching
	if crouching and state.sprinting then
		state.sprinting = false
		StaminaModel:MarkSprintStop(state.stamina)
	end
	self:_syncWalkSpeed(state)
	return true
end

-- Client แจ้ง intent วิ่ง/หยุดวิ่ง — Server เป็นผู้ตัดสินและหัก Stamina ใน _tick (ห้ามวิ่งขณะนั่งย่อ)
function StatsService:SetSprinting(player: Player, sprinting: boolean): boolean
	local state = states[player]
	if state == nil then
		return false
	end

	if sprinting then
		if state.crouching or not StaminaModel:CanSprint(state.stamina) then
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

function StatsService:MarkBasicAttack(player: Player)
	local state = states[player]
	if state and state.currentHp > 0 then
		state.attackingUntil = os.clock() + Balance.Stamina.ATTACK_WINDOW_SECONDS
	end
end

-- ให้ช่วงไม่โดนดาเมจหลังเกิดใหม่ (หลุดทันทีเมื่อโจมตีหรือครบเวลา)
function StatsService:GrantSpawnProtection(player: Player, durationSeconds: number): boolean
	assert(
		type(durationSeconds) == "number" and durationSeconds >= 0 and durationSeconds == durationSeconds,
		"StatsService.GrantSpawnProtection: durationSeconds must be >= 0"
	)
	local state = states[player]
	if state == nil then
		return false
	end
	state.invulnerableUntil = os.clock() + durationSeconds
	return true
end

function StatsService:ClearSpawnProtection(player: Player)
	local state = states[player]
	if state ~= nil then
		state.invulnerableUntil = 0
	end
end

function StatsService:IsSpawnProtected(player: Player): boolean
	local state = states[player]
	if state == nil then
		return false
	end
	return state.invulnerableUntil > os.clock()
end

-- หัก HP ผู้เล่นฝั่ง Server (ไม่มี passive regen — ตายเมื่อเหลือ 0 และฟื้นเต็มตอนเกิดใหม่)
function StatsService:DamagePlayer(player: Player, amount: number): boolean
	assert(
		type(amount) == "number" and amount >= 0 and amount == amount and amount ~= math.huge,
		"StatsService.DamagePlayer: amount must be a finite number >= 0"
	)

	local state = states[player]
	if state == nil or state.currentHp <= 0 then
		return false
	end

	-- บังคับช่วงไม่โดนดาเมจหลังเกิดใหม่ที่จุดรับดาเมจจุดเดียว
	if state.invulnerableUntil > os.clock() then
		return false
	end

	state.currentHp = math.max(0, state.currentHp - amount)
	if state.currentHp == 0 then
		state.attackingUntil = 0
	end
	self:_syncHealth(state)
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
			StaminaModel:Tick(state.stamina, dt, now < state.attackingUntil)
		end

		self:_syncWalkSpeed(state, now)
	end
end

return StatsService
