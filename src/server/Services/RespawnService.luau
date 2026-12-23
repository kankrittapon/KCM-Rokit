--!strict
--[[
	RespawnService — ควบคุมการเกิดและเลือกจุดเกิดใหม่ 3 แบบฝั่ง Server (docs/INTERFACES.md §1.3)

	- ปิด Players.CharacterAutoLoads เพื่อบังคับให้ทุกการเกิดผ่าน Service นี้เท่านั้น
	- เข้าเกม: เกิดที่หมู่บ้านเริ่มต้น (World.START_NODE_ID) หลัง PlayerService โหลดข้อมูลเสร็จ
	- ตาย: ส่งตัวเลือก 3 แบบ (จุดที่ตาย / เขตปลอดภัยใกล้สุด / หมู่บ้านใกล้สุด) ให้เจ้าของ
	  Client ส่งได้แค่ choice ห้ามส่งพิกัด · ใช้ได้ครั้งเดียวต่อการตาย · หมดเวลา 60 วิเกิดที่หมู่บ้านใกล้สุด
	- จุดที่ตายใช้ตำแหน่งที่ยืนบนพื้นล่าสุดที่ Server บันทึกไว้ ถ้าไม่มีให้ปิดตัวเลือกนี้
]]

local Players = game:GetService("Players")

local Core = script.Parent.Parent:WaitForChild("Core")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")

local Logger = require(Core:WaitForChild("Logger") :: ModuleScript)
local Scheduler = require(Core:WaitForChild("Scheduler") :: ModuleScript)
local ServiceRegistry = require(Core:WaitForChild("ServiceRegistry") :: ModuleScript)
local WorldConfig = require(Shared:WaitForChild("Config"):WaitForChild("World") :: ModuleScript)
local Items = require(Shared:WaitForChild("Config"):WaitForChild("Items") :: ModuleScript)
local WorldNodes = require(Shared:WaitForChild("Util"):WaitForChild("WorldNodes") :: ModuleScript)
local RemoteProtocol = require(Shared:WaitForChild("Net"):WaitForChild("RemoteProtocol") :: ModuleScript)

local log = Logger.scope("RespawnService")

local VOID_MARGIN_STUDS = 5
local SPAWN_RETRY_INTERVAL_SECONDS = 1
local PRE_PLACEMENT_PROTECTION_SECONDS = 10

type RespawnState = {
	player: Player,
	dead: boolean,
	expLost: number,
	revivePayment: { paid: boolean },
	respawning: boolean,
	retrySpawnAt: number?,
	diedAt: number,
	autoRespawnAt: number,
	lastGroundedPos: { number }?,
	pendingSpawnPos: { number }?,
	pendingDeathPos: { number }?,
	pendingSafeZone: WorldConfig.WorldNode?,
	pendingVillage: WorldConfig.WorldNode?,
	humanoid: Humanoid?,
	rootPart: BasePart?,
	characterConnection: RBXScriptConnection?,
	diedConnection: RBXScriptConnection?,
}

local RespawnService = {
	Name = "RespawnService",
}

local statsService: any = nil
local inventoryService: any = nil
local remoteService: any = nil
local startNode: WorldConfig.WorldNode = nil :: any
local states: { [Player]: RespawnState } = {}
local cancelTick: (() -> ())? = nil

local function getCharacterParts(character: Model): (Humanoid?, BasePart?)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	local rootPart = if root ~= nil and root:IsA("BasePart") then root :: BasePart else nil
	return humanoid, rootPart
end

local function positionCharacter(character: Model, rootPart: BasePart?, pos: { number })
	local targetCFrame = CFrame.new(pos[1], pos[2], pos[3])
	if rootPart ~= nil and rootPart.Parent ~= nil then
		rootPart.AssemblyLinearVelocity = Vector3.zero
	end
	if type((character :: any).PivotTo) == "function" then
		character:PivotTo(targetCFrame)
		return
	end
	if rootPart ~= nil and rootPart.Parent ~= nil then
		rootPart.CFrame = targetCFrame
	end
end

local function getRequiredWait(choice: RemoteProtocol.RespawnChoice): number
	if choice == "DeathPoint" then
		return WorldConfig.RESPAWN_WAIT_DEATH_POINT
	elseif choice == "SafeZone" then
		return WorldConfig.RESPAWN_WAIT_SAFE_ZONE
	end
	return WorldConfig.RESPAWN_WAIT_VILLAGE
end

function RespawnService:Init()
	Players.CharacterAutoLoads = false
	statsService = ServiceRegistry.get("StatsService")
	inventoryService = ServiceRegistry.get("InventoryService")

	local foundStart = WorldNodes.GetNodeById(WorldConfig.NODES, WorldConfig.START_NODE_ID)
	assert(foundStart ~= nil, "RespawnService.Init: World.START_NODE_ID not found in World.NODES")
	startNode = foundStart
end

function RespawnService:Start()
	if cancelTick ~= nil then
		return
	end

	remoteService = ServiceRegistry.get("RemoteService")
	local interval = WorldConfig.GROUND_TRACK_INTERVAL_SECONDS
	cancelTick = Scheduler.every(interval, function()
		self:_tick()
	end)
end

function RespawnService:Stop()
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

function RespawnService:OnPlayerLoaded(player: Player)
	if states[player] ~= nil then
		return
	end

	local state: RespawnState = {
		player = player,
		dead = false,
		expLost = 0,
		revivePayment = { paid = false },
		respawning = false,
		retrySpawnAt = nil,
		diedAt = 0,
		autoRespawnAt = 0,
		lastGroundedPos = nil,
		pendingSpawnPos = nil,
		pendingDeathPos = nil,
		pendingSafeZone = nil,
		pendingVillage = nil,
		humanoid = nil,
		rootPart = nil,
		characterConnection = nil,
		diedConnection = nil,
	}
	states[player] = state

	state.characterConnection = player.CharacterAdded:Connect(function(character: Model)
		self:_onCharacterAdded(state, character)
	end)

	self:_spawnAt(player, state, startNode.center)
end

function RespawnService:OnPlayerRemoving(player: Player)
	local state = states[player]
	if state == nil then
		return
	end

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

function RespawnService:_bindHumanoid(state: RespawnState, humanoid: Humanoid)
	if state.diedConnection ~= nil then
		state.diedConnection:Disconnect()
		state.diedConnection = nil
	end
	state.humanoid = humanoid
	state.diedConnection = humanoid.Died:Connect(function()
		self:_onPlayerDied(state)
	end)
end

function RespawnService:_onCharacterAdded(state: RespawnState, character: Model)
	if states[state.player] ~= state then
		return
	end

	if state.diedConnection ~= nil then
		state.diedConnection:Disconnect()
		state.diedConnection = nil
	end
	state.humanoid = nil
	state.rootPart = nil
	state.dead = false
	state.lastGroundedPos = nil
	state.pendingDeathPos = nil
	state.pendingSafeZone = nil
	state.pendingVillage = nil

	-- ไม่ย้ายตำแหน่งใน CharacterAdded เพราะ Roblox จะเขียนทับกลับไปที่ (0, ~103, 0) ก่อน LoadCharacter return
	-- และคง respawning = true ไว้จนกว่าจะวางที่จุดหมายเสร็จ เพื่อไม่ให้บันทึกตำแหน่งยืนบนพื้นระหว่างทาง
	local humanoid, rootPart = getCharacterParts(character)
	state.rootPart = rootPart
	if humanoid ~= nil then
		self:_bindHumanoid(state, humanoid)
	else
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
end

function RespawnService:_spawnAt(player: Player, state: RespawnState, pos: { number })
	state.dead = false
	state.respawning = true
	state.retrySpawnAt = nil
	state.lastGroundedPos = nil
	state.pendingSpawnPos = { pos[1], pos[2], pos[3] }
	-- กันดาเมจระหว่างรอ LoadCharacter จนกว่าจะวางตัวละครที่จุดหมายเสร็จ
	statsService:GrantSpawnProtection(
		player,
		math.max(WorldConfig.SPAWN_INVULNERABLE_SECONDS, PRE_PLACEMENT_PROTECTION_SECONDS)
	)

	task.spawn(function()
		if states[player] ~= state then
			return
		end
		local ok, err = pcall(function()
			player:LoadCharacter()
		end)
		if not ok then
			if states[player] ~= state then
				return
			end
			log.error("LoadCharacter failed; scheduling retry", {
				userId = player.UserId,
				err = tostring(err),
			})
			state.retrySpawnAt = os.clock() + SPAWN_RETRY_INTERVAL_SECONDS
			return
		end

		if states[player] ~= state then
			return
		end

		local character = player.Character
		if character == nil or character.Parent == nil then
			state.retrySpawnAt = os.clock() + SPAWN_RETRY_INTERVAL_SECONDS
			return
		end

		local humanoid, rootPart = getCharacterParts(character)
		if rootPart == nil then
			local foundRoot = character:WaitForChild("HumanoidRootPart", 5)
			if foundRoot ~= nil and foundRoot:IsA("BasePart") then
				rootPart = foundRoot :: BasePart
			end
		end
		if humanoid == nil then
			local foundHum = character:WaitForChild("Humanoid", 5)
			if foundHum ~= nil and foundHum:IsA("Humanoid") then
				humanoid = foundHum :: Humanoid
			end
		end

		if states[player] ~= state or player.Character ~= character then
			return
		end
		if humanoid == nil or rootPart == nil then
			log.error("character missing Humanoid or HumanoidRootPart; scheduling retry", {
				userId = player.UserId,
				hasHumanoid = humanoid ~= nil,
				hasRootPart = rootPart ~= nil,
			})
			state.retrySpawnAt = os.clock() + SPAWN_RETRY_INTERVAL_SECONDS
			return
		end
		if humanoid.Health <= 0 then
			state.respawning = false
			self:_onPlayerDied(state)
			return
		end

		local targetPos = state.pendingSpawnPos or startNode.center
		state.pendingSpawnPos = nil
		state.rootPart = rootPart
		positionCharacter(character, rootPart, targetPos)
		state.respawning = false
		state.retrySpawnAt = nil
		-- เริ่มนับช่วงไม่โดนดาเมจ 3 วิใหม่หลังวางตัวละครที่จุดหมายเสร็จ
		statsService:GrantSpawnProtection(player, WorldConfig.SPAWN_INVULNERABLE_SECONDS)
	end)
end

local function sendOptions(state: RespawnState, elapsed: number)
	local owned = inventoryService:CountReviveItems(state.player)
	local reason = if state.pendingDeathPos == nil
		then "no_ground_position"
		elseif owned < Items.REVIVE_ITEM_COUNT then "no_revive_item"
		else ""
	remoteService:SendRespawnOptions(state.player, {
		deathPointAvailable = reason == "",
		deathPointReason = reason,
		deathPointWait = math.max(0, WorldConfig.RESPAWN_WAIT_DEATH_POINT - elapsed),
		reviveItemName = Items.DEFINITIONS.revive_stone.name,
		reviveItemRequired = Items.REVIVE_ITEM_COUNT,
		reviveItemOwned = owned,
		expLost = state.expLost,
		safeZoneName = (state.pendingSafeZone or startNode).name,
		safeZoneWait = math.max(0, WorldConfig.RESPAWN_WAIT_SAFE_ZONE - elapsed),
		villageName = (state.pendingVillage or startNode).name,
		villageWait = math.max(0, WorldConfig.RESPAWN_WAIT_VILLAGE - elapsed),
		autoTimeout = WorldConfig.RESPAWN_AUTO_TIMEOUT - elapsed,
	})
end

function RespawnService:_onPlayerDied(state: RespawnState)
	if states[state.player] ~= state or state.dead or state.respawning then
		return
	end

	local now = os.clock()
	state.dead = true
	-- หักก่อนรอคำตอบเพื่อให้การออกเกมบันทึกยอดหลังหัก เก็บเฉพาะยอดที่คืนได้ในรอบนี้
	state.expLost = statsService:ApplyDeathPenalty(state.player)
	state.revivePayment = { paid = false }
	state.diedAt = now
	state.autoRespawnAt = now + WorldConfig.RESPAWN_AUTO_TIMEOUT
	state.pendingDeathPos = if state.lastGroundedPos ~= nil then table.clone(state.lastGroundedPos) else nil

	local refX = startNode.center[1]
	local refZ = startNode.center[3]
	if state.pendingDeathPos ~= nil then
		refX = state.pendingDeathPos[1]
		refZ = state.pendingDeathPos[3]
	elseif state.rootPart ~= nil and state.rootPart.Parent ~= nil then
		local pos = state.rootPart.Position
		refX = pos.X
		refZ = pos.Z
	end

	local nearestSafe = WorldNodes.FindNearestByKind(WorldConfig.NODES, "SafeZone", refX, refZ) or startNode
	local nearestVillage = WorldNodes.FindNearestByKind(WorldConfig.NODES, "Village", refX, refZ) or startNode
	state.pendingSafeZone = nearestSafe
	state.pendingVillage = nearestVillage

	if remoteService ~= nil then
		sendOptions(state, 0)
	end

	log.info("player died; respawn options sent", {
		userId = state.player.UserId,
		expLost = state.expLost,
		safeZone = nearestSafe.id,
		village = nearestVillage.id,
	})
end

function RespawnService:HandleRespawnChoice(player: Player, choice: RemoteProtocol.RespawnChoice): (boolean, string?)
	local state = states[player]
	if state == nil then
		return false, "not_loaded"
	end
	if not state.dead or state.respawning then
		return false, "not_dead"
	end

	local targetPos: { number }? = nil
	if choice == "DeathPoint" then
		if state.pendingDeathPos == nil then
			return false, "death_point_unavailable"
		end
		targetPos = state.pendingDeathPos
	elseif choice == "SafeZone" then
		local node = state.pendingSafeZone or startNode
		targetPos = node.center
	elseif choice == "Village" then
		local node = state.pendingVillage or startNode
		targetPos = node.center
	else
		return false, "invalid_choice"
	end

	local elapsed = os.clock() - state.diedAt
	if elapsed >= WorldConfig.RESPAWN_AUTO_TIMEOUT then
		return false, "timeout"
	end
	if elapsed < getRequiredWait(choice) then
		return false, "wait_not_elapsed"
	end

	-- จ่ายและคืน EXP โดยไม่ yield ก่อนล็อกใน _spawnAt ซึ่งเป็นทาง retry โดยไม่จ่ายซ้ำ
	if choice == "DeathPoint" then
		if not inventoryService:ConsumeReviveItem(player, state.revivePayment) then
			sendOptions(state, elapsed)
			return false, "no_revive_item"
		end
		if state.expLost > 0 then
			statsService:AddExp(player, state.expLost)
		end
	end

	-- ล็อกทันทีก่อน LoadCharacter เพื่อให้การตาย 1 ครั้งเกิดได้ครั้งเดียวเท่านั้น
	self:_spawnAt(player, state, targetPos :: { number })
	return true, nil
end

function RespawnService:_tick()
	local now = os.clock()
	local minSafeY = workspace.FallenPartsDestroyHeight + VOID_MARGIN_STUDS

	for player, state in pairs(states) do
		if state.respawning then
			if state.retrySpawnAt ~= nil and now >= state.retrySpawnAt then
				local pos = state.pendingSpawnPos or startNode.center
				self:_spawnAt(player, state, pos)
			end
		elseif state.dead then
			if now >= state.autoRespawnAt then
				local village = state.pendingVillage or startNode
				log.info("respawn timeout; spawning at nearest village", {
					userId = player.UserId,
					village = village.id,
				})
				self:_spawnAt(player, state, village.center)
			end
		else
			local humanoid = state.humanoid
			local rootPart = state.rootPart
			if
				humanoid ~= nil
				and humanoid.Parent ~= nil
				and humanoid.Health > 0
				and humanoid.FloorMaterial ~= Enum.Material.Air
				and rootPart ~= nil
				and rootPart.Parent ~= nil
			then
				local pos = rootPart.Position
				if pos.Y > minSafeY then
					state.lastGroundedPos = { pos.X, pos.Y, pos.Z }
				end
			end
		end
	end
end

function RespawnService:IsPlayerDead(player: Player): boolean
	local state = states[player]
	return state ~= nil and state.dead
end

return RespawnService
