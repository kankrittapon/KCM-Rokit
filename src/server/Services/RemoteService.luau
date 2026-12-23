--!strict
--[[
	RemoteService — รับ intent จาก Client + ส่ง StatsSnapshot (docs/INTERFACES.md §3.4)

	- Remote ทุกตัวมาจาก src/shared/Net/Remotes.luau เท่านั้น (สร้างครั้งเดียวใน Init)
	- Server ตรวจ payload → โหลดข้อมูลแล้ว → rate limit → เรียก Service
	- reject เงียบ ๆ + log ผ่าน Logger (AntiCheatService ยังเป็น planned — เมื่อมีแล้วให้ย้าย logging ไปที่นั่น)
	- StatsSnapshot ส่งผ่าน Scheduler.every ตาม BALANCE.Net.SNAPSHOT_INTERVAL_SECONDS
	  เฉพาะเมื่อค่าเปลี่ยน — FireClient เฉพาะเจ้าของข้อมูล
]]

local Players = game:GetService("Players")

local Core = script.Parent.Parent:WaitForChild("Core")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")

local Logger = require(Core:WaitForChild("Logger") :: ModuleScript)
local Scheduler = require(Core:WaitForChild("Scheduler") :: ModuleScript)
local ServiceRegistry = require(Core:WaitForChild("ServiceRegistry") :: ModuleScript)
local Balance = require(Shared:WaitForChild("Config"):WaitForChild("Balance") :: ModuleScript)
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local RateLimiterModule = require(Shared:WaitForChild("Net"):WaitForChild("RateLimiter") :: ModuleScript)
local RemoteProtocol = require(Shared:WaitForChild("Net"):WaitForChild("RemoteProtocol") :: ModuleScript)

local log = Logger.scope("RemoteService")

local RemoteService = {
	Name = "RemoteService",
}

local statsService: any = nil
local monsterService: any = nil
local respawnService: any = nil
local inventoryService: any = nil
local playerService: any = nil
local remotes: Remotes.RemoteMap? = nil
local connections: { RBXScriptConnection } = {}
local limiters: { RateLimiterModule.RateLimiter } = {}
local lastSnapshots: { [Player]: RemoteProtocol.Snapshot } = {}
local cancelSnapshotTick: (() -> ())? = nil

local function reject(player: Player, remoteName: string, reason: string)
	log.warn("remote rejected", { userId = player.UserId, remote = remoteName, reason = reason })
end

local function bind(
	key: Remotes.RemoteKey,
	service: any,
	limit: RateLimiterModule.Limit,
	validate: (any) -> any,
	handle: (Player, any) -> (boolean, string?),
	quiet: { [string]: boolean }?
)
	local limiter = RateLimiterModule.new()
	table.insert(limiters, limiter)
	local remote = (remotes :: Remotes.RemoteMap)[key]
	local name = Remotes.Names[key]
	table.insert(
		connections,
		remote.OnServerEvent:Connect(function(player: Player, payload: any)
			local intent = validate(payload)
			if not intent.ok then
				return reject(player, name, intent.reason or "invalid_payload")
			end
			if statsService:GetState(player) == nil or service == nil then
				return reject(player, name, "not_loaded")
			end
			-- ให้หยุดวิ่งและลุกยืนได้เสมอ แม้ใช้ token หมดแล้ว
			local stopping = intent.sprinting == false or intent.crouching == false
			if not stopping and not limiter:Check(tostring(player.UserId), limit, os.clock()) then
				return reject(player, name, "rate_limited")
			end
			local ok, reason = handle(player, intent)
			if not ok and reason and not (quiet and quiet[reason]) then
				reject(player, name, reason)
			end
		end)
	)
end

function RemoteService:Init()
	statsService = ServiceRegistry.get("StatsService")
	monsterService = ServiceRegistry.get("MonsterService")
	local ok, foundRespawn = pcall(ServiceRegistry.get, "RespawnService")
	if ok then
		respawnService = foundRespawn
	end
	local invOk, foundInventory = pcall(ServiceRegistry.get, "InventoryService")
	if invOk then
		inventoryService = foundInventory
	end
	local playerOk, foundPlayer = pcall(ServiceRegistry.get, "PlayerService")
	if playerOk then
		playerService = foundPlayer
	end
	remotes = Remotes.CreateAll()
end

function RemoteService:Start()
	if cancelSnapshotTick ~= nil then
		return
	end

	local limits = Balance.Net.RATE_LIMITS
	bind(
		"SprintIntent",
		statsService,
		limits.SPRINT_INTENT,
		RemoteProtocol.ValidateSprintIntent,
		function(player, intent)
			return statsService:SetSprinting(player, intent.sprinting), nil
		end
	)
	bind(
		"CrouchIntent",
		statsService,
		limits.CROUCH_INTENT,
		RemoteProtocol.ValidateCrouchIntent,
		function(player, intent)
			return statsService:SetCrouching(player, intent.crouching), nil
		end
	)
	bind("DodgeIntent", statsService, limits.DODGE_INTENT, RemoteProtocol.ValidateDodgeIntent, function(player, intent)
		local approved = statsService:ConsumeStamina(player, "Dodge")
		if approved then
			local style: RemoteProtocol.DodgeStyle = if statsService:IsCrouching(player) then "Roll" else "Step"
			local map = remotes :: Remotes.RemoteMap
			map.DodgeApproved:FireClient(player, RemoteProtocol.EncodeDodgeApproved(intent.direction, style))
		end
		return approved, nil
	end)
	bind(
		"BasicAttackIntent",
		monsterService,
		limits.BASIC_ATTACK_INTENT,
		RemoteProtocol.ValidateBasicAttackIntent,
		function(player, intent)
			return monsterService:HandlePlayerBasicAttack(player, intent.targetId)
		end,
		{ cooldown = true, in_safe_zone = true }
	)
	bind(
		"RespawnChooseIntent",
		respawnService,
		limits.RESPAWN_CHOOSE_INTENT,
		RemoteProtocol.ValidateRespawnChooseIntent,
		function(player, intent)
			return respawnService:HandleRespawnChoice(player, intent.choice)
		end
	)
	bind(
		"InventoryMoveIntent",
		inventoryService,
		limits.INVENTORY_MOVE_INTENT,
		RemoteProtocol.ValidateInventoryMoveIntent,
		function(player, intent)
			return inventoryService:MoveItem(player, intent.uid, intent.from, intent.to)
		end,
		{ inventory_full = true, overweight = true }
	)
	bind(
		"InventoryDiscardIntent",
		inventoryService,
		limits.INVENTORY_DISCARD_INTENT,
		RemoteProtocol.ValidateInventoryDiscardIntent,
		function(player, intent)
			return inventoryService:DiscardItem(player, intent.uid, intent.from)
		end
	)
	bind(
		"InventorySplitIntent",
		inventoryService,
		limits.INVENTORY_SPLIT_INTENT,
		RemoteProtocol.ValidateInventorySplitIntent,
		function(player, intent)
			return inventoryService:SplitItem(player, intent.uid, intent.bag)
		end,
		{ inventory_full = true, invalid_count = true }
	)
	bind(
		"InventorySortIntent",
		inventoryService,
		limits.INVENTORY_SORT_INTENT,
		RemoteProtocol.ValidateInventorySortIntent,
		function(player, intent)
			return inventoryService:SortBag(player, intent.bag)
		end
	)
	bind(
		"EquipIntent",
		inventoryService,
		limits.EQUIP_INTENT,
		RemoteProtocol.ValidateEquipIntent,
		function(player, intent)
			return inventoryService:Equip(player, intent.uid, intent.slot)
		end,
		{ inventory_full = true }
	)
	bind(
		"UnequipIntent",
		inventoryService,
		limits.UNEQUIP_INTENT,
		RemoteProtocol.ValidateUnequipIntent,
		function(player, intent)
			return inventoryService:Unequip(player, intent.slot)
		end,
		{ inventory_full = true }
	)
	bind(
		"CloseOnHitIntent",
		playerService,
		limits.SETTINGS_CLOSE_ON_HIT_INTENT,
		RemoteProtocol.ValidateCloseOnHitIntent,
		function(player, intent)
			return playerService:SetCloseOnHit(player, intent.enabled)
		end
	)
	table.insert(
		connections,
		Players.PlayerRemoving:Connect(function(player: Player)
			self:_clearPlayer(player)
		end)
	)

	cancelSnapshotTick = Scheduler.every(Balance.Net.SNAPSHOT_INTERVAL_SECONDS, function()
		self:_broadcastSnapshots()
	end)
end

function RemoteService:Stop()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)

	if cancelSnapshotTick ~= nil then
		cancelSnapshotTick()
		cancelSnapshotTick = nil
	end

	table.clear(lastSnapshots)
	for _, limiter in limiters do
		limiter:Clear()
	end
	table.clear(limiters)
end

function RemoteService:_clearPlayer(player: Player)
	lastSnapshots[player] = nil
	local key = tostring(player.UserId)
	for _, limiter in limiters do
		limiter:Remove(key)
	end
end

-- ส่งตัวเลือกจุดเกิดใหม่เฉพาะเจ้าของเมื่อตาย
function RemoteService:SendRespawnOptions(player: Player, data: RemoteProtocol.RespawnOptionsData)
	local map = remotes
	if map == nil then
		return
	end
	map.RespawnOptions:FireClient(player, RemoteProtocol.EncodeRespawnOptions(data))
end

-- ส่งผลการโจมตีให้ผู้เล่นทุกคน (core v1) เพื่อแสดงตัวเลขดาเมจลอยฝั่ง Client
function RemoteService:BroadcastHitResult(data: RemoteProtocol.HitResultData)
	local map = remotes
	if map == nil then
		return
	end
	map.HitResult:FireAllClients(RemoteProtocol.EncodeHitResult(data))
end

-- ส่งข้อมูลกระเป๋า 3 ชนิด + เงินเฉพาะเจ้าของ (ตอนโหลดเสร็จและเมื่อเปลี่ยน)
function RemoteService:SendInventorySnapshot(player: Player, data: RemoteProtocol.InventorySnapshotData)
	local map = remotes
	if map == nil then
		return
	end
	map.InventorySnapshot:FireClient(player, RemoteProtocol.EncodeInventorySnapshot(data))
end

-- ส่งผลการจัดการกระเป๋าเฉพาะเจ้าของ (แจ้งเหตุผลเมื่อทำไม่ได้)
function RemoteService:SendInventoryActionResult(player: Player, data: RemoteProtocol.InventoryActionResultData)
	local map = remotes
	if map == nil then
		return
	end
	map.InventoryActionResult:FireClient(player, RemoteProtocol.EncodeInventoryActionResult(data))
end

-- ส่งแจ้งเตือนผลดรอป (ได้ของ / กระเป๋าเต็ม) เฉพาะเจ้าของ
function RemoteService:SendLootNotice(player: Player, data: RemoteProtocol.LootNoticeData)
	local map = remotes
	if map == nil then
		return
	end
	map.LootNotice:FireClient(player, RemoteProtocol.EncodeLootNotice(data))
end

-- ส่ง snapshot เฉพาะเมื่อค่าเปลี่ยน — tick 10 Hz จึงไม่เกิน 10 ครั้ง/วินาที
function RemoteService:_broadcastSnapshots()
	local map = remotes :: Remotes.RemoteMap
	local snapshotRemote = map.StatsSnapshot

	for _, player in Players:GetPlayers() do
		local snapshot = statsService:GetState(player)
		if snapshot ~= nil then
			local previous = lastSnapshots[player]
			if RemoteProtocol.SnapshotChanged(previous, snapshot) then
				lastSnapshots[player] = table.clone(snapshot)
				snapshotRemote:FireClient(player, RemoteProtocol.EncodeSnapshot(snapshot))
			end
		end
	end
end

return RemoteService
