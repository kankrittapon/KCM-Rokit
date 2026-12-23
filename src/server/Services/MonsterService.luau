--!strict
--[[
	MonsterService — จัดการมอนสเตอร์ 4 archetype ฝั่ง Server (Structure.md §2–§3, docs/BALANCE.md §3)

	- Server Authority: เป็นเจ้าของ HP, ตำแหน่ง, AI state machine, buff modifier, HitResult และการให้ EXP
	- ใช้ Shared Rig template (clone ต่อ archetype) พร้อม Humanoid:MoveTo() + NetworkOwner = Server เพื่อให้เดินสมูท
	- ดาเมจทุกทางผ่าน CombatService โดยอ่านค่าต่อสู้ผู้เล่นจาก StatsService:GetDerivedStats (รองรับ StatModifiers)
	- การให้ EXP: ให้กับผู้เล่นที่ตีครั้งสุดท้าย (killing blow) เพื่อความเรียบง่ายใน core v1 (Party EXP อยู่ใน BACKLOG)
]]

local Players = game:GetService("Players")

local Core = script.Parent.Parent:WaitForChild("Core")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")

local Logger = require(Core:WaitForChild("Logger") :: ModuleScript)
local Scheduler = require(Core:WaitForChild("Scheduler") :: ModuleScript)
local ServiceRegistry = require(Core:WaitForChild("ServiceRegistry") :: ModuleScript)
local Balance = require(Shared:WaitForChild("Config"):WaitForChild("Balance") :: ModuleScript)
local MonstersConfig = require(Shared:WaitForChild("Config"):WaitForChild("Monsters") :: ModuleScript)
local WorldConfig = require(Shared:WaitForChild("Config"):WaitForChild("World") :: ModuleScript)
local MonsterStats = require(Shared:WaitForChild("Util"):WaitForChild("MonsterStats") :: ModuleScript)
local MonsterAI = require(Shared:WaitForChild("Util"):WaitForChild("MonsterAI") :: ModuleScript)
local WorldNodes = require(Shared:WaitForChild("Util"):WaitForChild("WorldNodes") :: ModuleScript)
local StatModifiersModule = require(Shared:WaitForChild("Util"):WaitForChild("StatModifiers") :: ModuleScript)

local log = Logger.scope("MonsterService")

local MONSTERS_FOLDER_NAME = "Monsters"
local SUPPORT_BUFF_ID = "support_atk_buff"
local MONSTER_MODIFIER_BOUNDS: { [string]: StatModifiersModule.Bounds } = {
	atk = { min = 1 },
}

type MonsterRecord = {
	id: string,
	zoneId: string,
	archetype: MonstersConfig.ArchetypeName,
	level: number,
	hp: number,
	maxHp: number,
	baseAtk: number,
	def: number,
	expReward: number,
	attackCooldown: number,
	respawnSeconds: number,
	state: MonsterAI.AIState,
	x: number,
	y: number,
	z: number,
	homeX: number,
	homeY: number,
	homeZ: number,
	targetId: string?,
	nextAttackAt: number,
	nextBuffAt: number,
	respawnAt: number,
	modifiers: StatModifiersModule.StatModifiers,
	model: Model,
	rootPart: BasePart,
	humanoid: Humanoid,
	label: TextLabel?,
	hpBarFill: Frame?,
}

local MonsterService = {
	Name = "MonsterService",
}

local statsService: any = nil
local combatService: any = nil
local lootService: any = nil
local remoteService: any = nil
local monstersFolder: Folder? = nil
local templates: { [string]: Model } = {}
local monstersById: { [string]: MonsterRecord } = {}
local monsterList: { MonsterRecord } = {}
local lastPlayerAttackAt: { [Player]: number } = {}
local cancelTick: (() -> ())? = nil
local removingConn: RBXScriptConnection? = nil
local nextIdCounter = 0
local tickTimeSumMs = 0
local tickSamples = 0

local function buildTemplate(archetype: string, cfg: MonstersConfig.ArchetypeConfig): Model
	local model = Instance.new("Model")
	model.Name = "MonsterTemplate_" .. archetype

	local body = Instance.new("Part")
	body.Name = "HumanoidRootPart"
	body.Anchored = false
	body.CanCollide = true
	body.Size = Vector3.new(cfg.size[1], cfg.size[2], cfg.size[3])
	body.Color = Color3.fromRGB(cfg.color[1], cfg.color[2], cfg.color[3])
	body.Material = Enum.Material.SmoothPlastic
	body.Parent = model

	local humanoid = Instance.new("Humanoid")
	humanoid.Name = "Humanoid"
	humanoid.WalkSpeed = MonstersConfig.GLOBAL.MOVE_SPEED
	humanoid.HipHeight = 0
	humanoid.AutoRotate = true
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.Parent = model

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "StatusGui"
	billboard.Size = UDim2.fromOffset(160, 42)
	billboard.StudsOffset = Vector3.new(0, cfg.size[2] * 0.5 + 2.5, 0)
	billboard.AlwaysOnTop = false
	billboard.MaxDistance = 90
	billboard.Parent = body

	local textLabel = Instance.new("TextLabel")
	textLabel.Name = "InfoLabel"
	textLabel.Size = UDim2.fromScale(1, 0.55)
	textLabel.Position = UDim2.fromScale(0, 0)
	textLabel.BackgroundTransparency = 0.4
	textLabel.BackgroundColor3 = Color3.fromRGB(20, 20, 25)
	textLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	textLabel.TextScaled = true
	textLabel.Font = Enum.Font.SourceSansBold
	textLabel.Text = archetype
	textLabel.Parent = billboard

	local hpBarBg = Instance.new("Frame")
	hpBarBg.Name = "HpBarBg"
	hpBarBg.Size = UDim2.fromScale(1, 0.35)
	hpBarBg.Position = UDim2.fromScale(0, 0.62)
	hpBarBg.BackgroundColor3 = Color3.fromRGB(40, 40, 45)
	hpBarBg.BorderSizePixel = 0
	hpBarBg.Parent = billboard

	local hpBarFill = Instance.new("Frame")
	hpBarFill.Name = "HpBarFill"
	hpBarFill.Size = UDim2.fromScale(1, 1)
	hpBarFill.BackgroundColor3 = Color3.fromRGB(76, 217, 100)
	hpBarFill.BorderSizePixel = 0
	hpBarFill.Parent = hpBarBg

	model.PrimaryPart = body
	return model
end

local function updateMonsterVisual(record: MonsterRecord, now: number)
	local buffed = record.modifiers:Get(SUPPORT_BUFF_ID) ~= nil
	local currentAtk = record.modifiers:Evaluate("atk", record.baseAtk, now)
	record.model:SetAttribute("Hp", record.hp)
	record.model:SetAttribute("MaxHp", record.maxHp)
	record.model:SetAttribute("State", record.state)
	record.model:SetAttribute("Atk", currentAtk)
	record.model:SetAttribute("AtkBuffed", buffed)

	if record.label ~= nil then
		local suffix = if buffed then " [ATK+]" else ""
		record.label.Text = string.format(
			"Lv.%d %s %d/%d%s",
			record.level,
			record.archetype,
			math.ceil(record.hp),
			record.maxHp,
			suffix
		)
	end

	if record.hpBarFill ~= nil then
		local ratio = math.clamp(record.hp / math.max(1, record.maxHp), 0, 1)
		record.hpBarFill.Size = UDim2.fromScale(ratio, 1)
		record.hpBarFill.BackgroundColor3 = if ratio > 0.35
			then Color3.fromRGB(76, 217, 100)
			else Color3.fromRGB(235, 75, 75)
	end
end

local function getPlayerRoot(player: Player): BasePart?
	local char = player.Character
	if char == nil then
		return nil
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	if root ~= nil and root:IsA("BasePart") then
		return root
	end
	return nil
end

local function isPlayerInSafeZone(player: Player): boolean
	local root = getPlayerRoot(player)
	if root == nil then
		return false
	end
	return WorldNodes.IsInAnyNode(WorldConfig.NODES, root.Position.X, root.Position.Z)
end

local function setServerNetworkOwner(part: BasePart)
	pcall(function()
		part:SetNetworkOwner(nil)
	end)
end

function MonsterService:Init()
	statsService = ServiceRegistry.get("StatsService")
	combatService = ServiceRegistry.get("CombatService")

	for archetype, cfg in pairs(MonstersConfig.ARCHETYPES) do
		templates[archetype] = buildTemplate(archetype, cfg)
	end

	local existing = workspace:FindFirstChild(MONSTERS_FOLDER_NAME)
	if existing ~= nil and existing:IsA("Folder") then
		monstersFolder = existing
	else
		local folder = Instance.new("Folder")
		folder.Name = MONSTERS_FOLDER_NAME
		folder.Parent = workspace
		monstersFolder = folder
	end
end

function MonsterService:Start()
	if cancelTick ~= nil then
		return
	end

	remoteService = ServiceRegistry.get("RemoteService")
	lootService = ServiceRegistry.get("LootService")
	self:_spawnConfiguredZones()

	removingConn = Players.PlayerRemoving:Connect(function(player: Player)
		lastPlayerAttackAt[player] = nil
	end)

	local tickInterval = MonstersConfig.GLOBAL.AI_TICK_INTERVAL_SECONDS
	cancelTick = Scheduler.every(tickInterval, function()
		self:_tick(tickInterval)
	end)

	log.info("monsters spawned", { count = #monsterList })
end

function MonsterService:Stop()
	if cancelTick ~= nil then
		cancelTick()
		cancelTick = nil
	end
	if removingConn ~= nil then
		removingConn:Disconnect()
		removingConn = nil
	end

	for _, record in monsterList do
		record.model:Destroy()
	end
	table.clear(monsterList)
	table.clear(monstersById)
	table.clear(lastPlayerAttackAt)

	for _, template in pairs(templates) do
		template:Destroy()
	end
	table.clear(templates)
end

function MonsterService:_spawnConfiguredZones()
	local maxPerServer = MonstersConfig.GLOBAL.MAX_MONSTERS_PER_SERVER

	for _, zone in MonstersConfig.SPAWN_ZONES do
		local bossCount = 0
		for archIndex, archetype in zone.archetypes do
			local cfg = MonstersConfig.ARCHETYPES[archetype]
			if cfg ~= nil then
				local packSize = MonsterStats.PickPackSize(MonstersConfig, archetype)
				if cfg.maxPerZone ~= nil then
					packSize = math.min(packSize, math.max(0, cfg.maxPerZone - bossCount))
				end

				local sectorAngle = ((archIndex - 1) / math.max(1, #zone.archetypes)) * math.pi * 2
				local packCenterX = zone.center[1] + math.cos(sectorAngle) * (zone.radius * 0.55)
				local packCenterZ = zone.center[3] + math.sin(sectorAngle) * (zone.radius * 0.55)

				for memberIndex = 1, packSize do
					if #monsterList >= maxPerServer then
						return
					end
					local offsetAngle = ((memberIndex - 1) / math.max(1, packSize)) * math.pi * 2
					local spread = if packSize > 1 then 4.5 else 0
					local spawnX = packCenterX + math.cos(offsetAngle) * spread
					local spawnY = zone.center[2] + cfg.size[2] * 0.5
					local spawnZ = packCenterZ + math.sin(offsetAngle) * spread

					self:_spawnOne(zone.zoneId, archetype, zone.level, spawnX, spawnY, spawnZ)
					if cfg.maxPerZone ~= nil then
						bossCount += 1
					end
				end
			end
		end
	end
end

function MonsterService:_spawnOne(
	zoneId: string,
	archetype: MonstersConfig.ArchetypeName,
	level: number,
	x: number,
	y: number,
	z: number
): MonsterRecord
	nextIdCounter += 1
	local id = string.format("%s_%s_%d", zoneId, archetype, nextIdCounter)
	local computed = MonsterStats.Compute(MonstersConfig, Balance, archetype, level)

	local template = templates[archetype]
	assert(template ~= nil, "MonsterService._spawnOne: missing template for " .. archetype)
	local model = template:Clone()
	model.Name = id
	local rootPart = model.PrimaryPart :: BasePart
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.WalkSpeed = MonstersConfig.GLOBAL.MOVE_SPEED
	humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
	rootPart.CFrame = CFrame.new(x, y, z)

	model:SetAttribute("MonsterId", id)
	model:SetAttribute("Archetype", archetype)
	model:SetAttribute("Level", level)
	model:SetAttribute("ZoneId", zoneId)

	local gui = rootPart:FindFirstChild("StatusGui")
	local label = if gui ~= nil then gui:FindFirstChild("InfoLabel") :: TextLabel? else nil
	local hpBarBg = if gui ~= nil then gui:FindFirstChild("HpBarBg") else nil
	local hpBarFill = if hpBarBg ~= nil then hpBarBg:FindFirstChild("HpBarFill") :: Frame? else nil

	local record: MonsterRecord = {
		id = id,
		zoneId = zoneId,
		archetype = archetype,
		level = level,
		hp = computed.maxHp,
		maxHp = computed.maxHp,
		baseAtk = computed.atk,
		def = computed.def,
		expReward = computed.expReward,
		attackCooldown = computed.attackCooldown,
		respawnSeconds = computed.respawnSeconds,
		state = "Idle",
		x = x,
		y = y,
		z = z,
		homeX = x,
		homeY = y,
		homeZ = z,
		targetId = nil,
		nextAttackAt = 0,
		nextBuffAt = 0,
		respawnAt = 0,
		modifiers = StatModifiersModule.new(MONSTER_MODIFIER_BOUNDS),
		model = model,
		rootPart = rootPart,
		humanoid = humanoid,
		label = label,
		hpBarFill = hpBarFill,
	}

	updateMonsterVisual(record, os.clock())
	model.Parent = monstersFolder
	setServerNetworkOwner(rootPart)

	monstersById[id] = record
	table.insert(monsterList, record)
	return record
end

function MonsterService:_applySupportBuff(caster: MonsterRecord, now: number)
	local cfg = MonstersConfig.ARCHETYPES[caster.archetype]
	local radius = cfg.buffRadius or 25
	local radiusSq = radius * radius
	local atkMul = cfg.buffAtkMul or 1.2
	local duration = cfg.buffDuration or 8

	caster.nextBuffAt = now + (cfg.buffCooldown or 10)

	for _, ally in monsterList do
		if ally.zoneId == caster.zoneId and ally.state ~= "Dead" then
			local dx = ally.x - caster.x
			local dz = ally.z - caster.z
			if dx * dx + dz * dz <= radiusSq then
				ally.modifiers:Add({
					id = SUPPORT_BUFF_ID,
					stat = "atk",
					kind = "mul",
					value = atkMul,
					expiresAt = now + duration,
				})
				updateMonsterVisual(ally, now)
			end
		end
	end
end

function MonsterService:_hasAllyInBuffRadius(caster: MonsterRecord): boolean
	local cfg = MonstersConfig.ARCHETYPES[caster.archetype]
	if cfg.buffRadius == nil then
		return false
	end
	local radiusSq = cfg.buffRadius * cfg.buffRadius
	for _, ally in monsterList do
		if ally.zoneId == caster.zoneId and ally.state ~= "Dead" then
			local dx = ally.x - caster.x
			local dz = ally.z - caster.z
			if dx * dx + dz * dz <= radiusSq then
				return true
			end
		end
	end
	return false
end

function MonsterService:_faceTarget(record: MonsterRecord, targetX: number, targetZ: number)
	local pos = record.rootPart.Position
	local dx = targetX - pos.X
	local dz = targetZ - pos.Z
	if dx * dx + dz * dz < 1e-4 then
		return
	end
	record.rootPart.CFrame = CFrame.lookAt(pos, Vector3.new(targetX, pos.Y, targetZ))
end

function MonsterService:_attackPlayer(record: MonsterRecord, targetPlayer: Player, now: number)
	local playerState = statsService:GetState(targetPlayer)
	local playerDerived = statsService:GetDerivedStats(targetPlayer)
	if playerState == nil or playerDerived == nil or playerState.currentHp <= 0 then
		return
	end
	if isPlayerInSafeZone(targetPlayer) then
		return
	end

	record.nextAttackAt = now + record.attackCooldown
	local effectiveAtk = record.modifiers:Evaluate("atk", record.baseAtk, now)
	local result = combatService:ResolveBasicAttack({
		ap = effectiveAtk,
		accuracy = MonstersConfig.GLOBAL.DEFAULT_ACCURACY,
		critScore = MonstersConfig.GLOBAL.DEFAULT_CRIT_SCORE,
	}, {
		dp = playerDerived.dp,
		evasion = playerDerived.evasion,
	})

	local appliedDamage = 0
	if result.hit and result.damage > 0 then
		if statsService:DamagePlayer(targetPlayer, result.damage) then
			appliedDamage = result.damage
		end
	end

	if remoteService ~= nil then
		remoteService:BroadcastHitResult({
			attackerId = record.id,
			targetId = tostring(targetPlayer.UserId),
			damage = appliedDamage,
			crit = result.crit and appliedDamage > 0,
			miss = not result.hit,
		})
	end
end

function MonsterService:_respawn(record: MonsterRecord, now: number)
	record.hp = record.maxHp
	record.state = "Idle"
	record.x = record.homeX
	record.y = record.homeY
	record.z = record.homeZ
	record.targetId = nil
	record.nextAttackAt = 0
	record.nextBuffAt = 0
	record.respawnAt = 0
	record.modifiers:Clear()
	record.rootPart.AssemblyLinearVelocity = Vector3.zero
	record.rootPart.CFrame = CFrame.new(record.x, record.y, record.z)
	record.humanoid.WalkSpeed = MonstersConfig.GLOBAL.MOVE_SPEED
	record.humanoid:MoveTo(record.rootPart.Position)
	updateMonsterVisual(record, now)
	record.model.Parent = monstersFolder
	setServerNetworkOwner(record.rootPart)
end

function MonsterService:_tick(_dt: number)
	local t0 = os.clock()
	local now = t0

	-- เก็บตำแหน่งผู้เล่นที่มีชีวิตครั้งเดียวต่อ tick
	local candidates: { MonsterAI.TargetCandidate } = {}
	local playersById: { [string]: Player } = {}
	for _, player in Players:GetPlayers() do
		local pState = statsService:GetState(player)
		local root = getPlayerRoot(player)
		if pState ~= nil and root ~= nil then
			local id = tostring(player.UserId)
			playersById[id] = player
			table.insert(candidates, {
				id = id,
				x = root.Position.X,
				z = root.Position.Z,
				alive = pState.currentHp > 0,
				inSafeZone = WorldNodes.IsInAnyNode(WorldConfig.NODES, root.Position.X, root.Position.Z),
			})
		end
	end

	local globalCfg = MonstersConfig.GLOBAL

	for _, record in monsterList do
		if record.state == "Dead" then
			if now >= record.respawnAt then
				self:_respawn(record, now)
			end
			continue
		end

		-- อ่านตำแหน่งจริงจาก rootPart ที่ฟิสิกส์ Humanoid เคลื่อนที่ให้
		local currentPos = record.rootPart.Position
		record.x = currentPos.X
		record.y = currentPos.Y
		record.z = currentPos.Z

		local expired = record.modifiers:PruneExpired(now)
		local visualDirty = #expired > 0
		local archCfg = MonstersConfig.ARCHETYPES[record.archetype]

		local decision = MonsterAI.Step({
			archetype = record.archetype,
			state = record.state,
			x = record.x,
			z = record.z,
			homeX = record.homeX,
			homeZ = record.homeZ,
			targetId = record.targetId,
			nextAttackAt = record.nextAttackAt,
			nextBuffAt = record.nextBuffAt,
		}, {
			now = now,
			candidates = candidates,
			hasAllyInBuffRadius = archCfg.buffRadius ~= nil and self:_hasAllyInBuffRadius(record),
			aggroRange = globalCfg.AGGRO_RANGE,
			leashRange = globalCfg.LEASH_RANGE,
			returnStopDistance = globalCfg.RETURN_STOP_DISTANCE,
			archetypeConfig = archCfg,
		})

		if decision.nextState ~= record.state then
			record.state = decision.nextState
			visualDirty = true
		end
		record.targetId = decision.targetId

		if decision.resetHp and record.hp < record.maxHp then
			record.hp = record.maxHp
			visualDirty = true
		end

		if decision.moveTarget ~= nil then
			record.humanoid:MoveTo(Vector3.new(decision.moveTarget.x, currentPos.Y, decision.moveTarget.z))
		else
			record.humanoid:MoveTo(currentPos)
			if decision.nextState == "Attack" and decision.targetId ~= nil then
				local targetPlayer = playersById[decision.targetId]
				local targetRoot = if targetPlayer ~= nil then getPlayerRoot(targetPlayer) else nil
				if targetRoot ~= nil then
					self:_faceTarget(record, targetRoot.Position.X, targetRoot.Position.Z)
				end
			end
		end

		if decision.castSupportBuff then
			self:_applySupportBuff(record, now)
		end

		if decision.attackTargetId ~= nil then
			local targetPlayer = playersById[decision.attackTargetId]
			if targetPlayer ~= nil then
				self:_attackPlayer(record, targetPlayer, now)
			end
		end

		if visualDirty then
			updateMonsterVisual(record, now)
		end
	end

	tickTimeSumMs += (os.clock() - t0) * 1000
	tickSamples += 1
end

-- ใช้ร่วมกันทั้ง Basic Attack และสกิลในอนาคต (Server-only) — อ่าน stat ผู้เล่นจาก StatsService:GetDerivedStats
function MonsterService:ApplyPlayerAttack(
	player: Player,
	targetId: string,
	options: { skillMultiplier: number?, zoneCap: number? }?
): (boolean, string?)
	local record = monstersById[targetId]
	if record == nil then
		return false, "invalid_target"
	end
	if record.state == "Dead" or record.hp <= 0 then
		return false, "target_dead"
	end

	local playerState = statsService:GetState(player)
	local playerDerived = statsService:GetDerivedStats(player)
	if playerState == nil or playerDerived == nil or playerState.currentHp <= 0 then
		return false, "player_dead"
	end
	if isPlayerInSafeZone(player) then
		return false, "in_safe_zone"
	end

	-- โจมตีแล้วช่วงไม่โดนดาเมจหลังเกิดใหม่หลุดทันที
	statsService:ClearSpawnProtection(player)

	local now = os.clock()
	local result = combatService:ResolveAttack({
		ap = playerDerived.ap,
		accuracy = playerDerived.accuracy,
		critScore = playerDerived.critScore,
		bonusCritDamage = playerDerived.critDamageBonus,
	}, {
		dp = record.def,
		evasion = MonstersConfig.GLOBAL.DEFAULT_EVASION,
	}, options)

	if remoteService ~= nil then
		remoteService:BroadcastHitResult({
			attackerId = tostring(player.UserId),
			targetId = record.id,
			damage = result.damage,
			crit = result.crit,
			miss = not result.hit,
		})
	end

	-- โดนตีขณะ Idle → aggro ผู้ตีทันทีแม้ผู้ตีอยู่นอก AggroRange
	record.targetId = tostring(player.UserId)
	if record.state == "Idle" then
		record.state = "Chase"
	end

	if result.hit and result.damage > 0 then
		record.hp = math.max(0, record.hp - result.damage)

		if record.hp <= 0 then
			record.state = "Dead"
			record.targetId = nil
			record.respawnAt = now + record.respawnSeconds
			record.modifiers:Clear()
			updateMonsterVisual(record, now)
			record.model.Parent = nil

			-- ให้ EXP แก่ผู้เล่นที่ตีครั้งสุดท้าย (killing blow) — เรียบง่ายและชัดเจนสำหรับ core v1
			statsService:AddExp(player, record.expReward)
			if lootService ~= nil then
				lootService:GrantMonsterLoot(player, record.archetype)
			end
			log.info("monster killed", {
				userId = player.UserId,
				monsterId = record.id,
				archetype = record.archetype,
				exp = record.expReward,
			})
		else
			updateMonsterVisual(record, now)
		end
	else
		updateMonsterVisual(record, now)
	end

	return true, nil
end

-- ผู้เล่นส่ง Combat:BasicAttackIntent — Server ตรวจเป้า ระยะ คูลดาวน์ แล้วส่งต่อ ApplyPlayerAttack
function MonsterService:HandlePlayerBasicAttack(player: Player, targetId: string): (boolean, string?)
	local record = monstersById[targetId]
	if record == nil then
		return false, "invalid_target"
	end
	if record.state == "Dead" or record.hp <= 0 then
		return false, "target_dead"
	end

	local playerState = statsService:GetState(player)
	local playerRoot = getPlayerRoot(player)
	if playerState == nil or playerRoot == nil or playerState.currentHp <= 0 then
		return false, "player_dead"
	end
	if WorldNodes.IsInAnyNode(WorldConfig.NODES, playerRoot.Position.X, playerRoot.Position.Z) then
		return false, "in_safe_zone"
	end

	local now = os.clock()
	local lastAt = lastPlayerAttackAt[player]
	if lastAt ~= nil and (now - lastAt) < Balance.Character.BASIC_ATTACK_COOLDOWN then
		return false, "cooldown"
	end

	local currentPos = record.rootPart.Position
	local dx = currentPos.X - playerRoot.Position.X
	local dz = currentPos.Z - playerRoot.Position.Z
	local maxRange = Balance.Character.BASIC_ATTACK_RANGE
	if dx * dx + dz * dz > maxRange * maxRange then
		return false, "out_of_range"
	end

	lastPlayerAttackAt[player] = now
	return self:ApplyPlayerAttack(player, targetId)
end

function MonsterService:GetMonsterSnapshot(targetId: string): { [string]: any }?
	local record = monstersById[targetId]
	if record == nil then
		return nil
	end
	local now = os.clock()
	local pos = record.rootPart.Position
	return {
		id = record.id,
		zoneId = record.zoneId,
		archetype = record.archetype,
		level = record.level,
		hp = record.hp,
		maxHp = record.maxHp,
		atk = record.modifiers:Evaluate("atk", record.baseAtk, now),
		baseAtk = record.baseAtk,
		def = record.def,
		state = record.state,
		x = pos.X,
		z = pos.Z,
		homeX = record.homeX,
		homeZ = record.homeZ,
		atkBuffed = record.modifiers:Get(SUPPORT_BUFF_ID) ~= nil,
	}
end

function MonsterService:GetMonsterCount(): number
	return #monsterList
end

function MonsterService:GetAverageTickMs(): number
	if tickSamples == 0 then
		return 0
	end
	return tickTimeSumMs / tickSamples
end

return MonsterService
