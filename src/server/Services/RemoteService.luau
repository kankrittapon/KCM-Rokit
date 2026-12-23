--!strict
--[[
	RemoteService — รับ intent จาก Client + ส่ง StatsSnapshot (docs/INTERFACES.md §3.4)

	- Remote ทุกตัวมาจาก src/shared/Net/Remotes.luau เท่านั้น (สร้างครั้งเดียวใน Init)
	- Client ส่งได้แค่ intent (boolean / intent ว่าง) — Server ตรวจตามลำดับ:
	  type ของ argument -> ผู้เล่น loaded แล้ว -> rate limit -> เรียก StatsService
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
local sprintLimiter: RateLimiterModule.RateLimiter = RateLimiterModule.new()
local crouchLimiter: RateLimiterModule.RateLimiter = RateLimiterModule.new()
local dodgeLimiter: RateLimiterModule.RateLimiter = RateLimiterModule.new()
local basicAttackLimiter: RateLimiterModule.RateLimiter = RateLimiterModule.new()
local respawnChooseLimiter: RateLimiterModule.RateLimiter = RateLimiterModule.new()
local inventoryMoveLimiter: RateLimiterModule.RateLimiter = RateLimiterModule.new()
local inventoryDiscardLimiter: RateLimiterModule.RateLimiter = RateLimiterModule.new()
local inventorySplitLimiter: RateLimiterModule.RateLimiter = RateLimiterModule.new()
local inventorySortLimiter: RateLimiterModule.RateLimiter = RateLimiterModule.new()
local equipLimiter = RateLimiterModule.new()
local unequipLimiter = RateLimiterModule.new()
local closeOnHitLimiter = RateLimiterModule.new()
local lastSnapshots: { [Player]: RemoteProtocol.Snapshot } = {}
local cancelSnapshotTick: (() -> ())? = nil

local function userKey(player: Player): string
	return tostring(player.UserId)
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

	local map = remotes :: Remotes.RemoteMap

	table.insert(
		connections,
		map.SprintIntent.OnServerEvent:Connect(function(player: Player, payload: any)
			self:_onSprintIntent(player, payload)
		end)
	)
	table.insert(
		connections,
		map.CrouchIntent.OnServerEvent:Connect(function(player: Player, payload: any)
			self:_onCrouchIntent(player, payload)
		end)
	)
	table.insert(
		connections,
		map.DodgeIntent.OnServerEvent:Connect(function(player: Player, payload: any)
			self:_onDodgeIntent(player, payload)
		end)
	)
	table.insert(
		connections,
		map.BasicAttackIntent.OnServerEvent:Connect(function(player: Player, payload: any)
			self:_onBasicAttackIntent(player, payload)
		end)
	)
	table.insert(
		connections,
		map.RespawnChooseIntent.OnServerEvent:Connect(function(player: Player, payload: any)
			self:_onRespawnChooseIntent(player, payload)
		end)
	)
	table.insert(
		connections,
		map.InventoryMoveIntent.OnServerEvent:Connect(function(player: Player, payload: any)
			self:_onInventoryMoveIntent(player, payload)
		end)
	)
	table.insert(
		connections,
		map.InventoryDiscardIntent.OnServerEvent:Connect(function(player: Player, payload: any)
			self:_onInventoryDiscardIntent(player, payload)
		end)
	)
	table.insert(
		connections,
		map.InventorySplitIntent.OnServerEvent:Connect(function(player: Player, payload: any)
			self:_onInventorySplitIntent(player, payload)
		end)
	)
	table.insert(
		connections,
		map.InventorySortIntent.OnServerEvent:Connect(function(player: Player, payload: any)
			self:_onInventorySortIntent(player, payload)
		end)
	)
	table.insert(
		connections,
		map.EquipIntent.OnServerEvent:Connect(function(player: Player, payload: any)
			self:_onEquipmentIntent(player, RemoteProtocol.ValidateEquipIntent(payload), true)
		end)
	)
	table.insert(
		connections,
		map.UnequipIntent.OnServerEvent:Connect(function(player: Player, payload: any)
			self:_onEquipmentIntent(player, RemoteProtocol.ValidateUnequipIntent(payload), false)
		end)
	)
	table.insert(
		connections,
		map.CloseOnHitIntent.OnServerEvent:Connect(function(player: Player, payload: any)
			self:_onCloseOnHitIntent(player, payload)
		end)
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
	sprintLimiter:Clear()
	crouchLimiter:Clear()
	dodgeLimiter:Clear()
	basicAttackLimiter:Clear()
	respawnChooseLimiter:Clear()
	inventoryMoveLimiter:Clear()
	inventoryDiscardLimiter:Clear()
	inventorySplitLimiter:Clear()
	inventorySortLimiter:Clear()
	equipLimiter:Clear()
	unequipLimiter:Clear()
	closeOnHitLimiter:Clear()
end

function RemoteService:_clearPlayer(player: Player)
	lastSnapshots[player] = nil
	local key = userKey(player)
	sprintLimiter:Remove(key)
	crouchLimiter:Remove(key)
	dodgeLimiter:Remove(key)
	basicAttackLimiter:Remove(key)
	respawnChooseLimiter:Remove(key)
	inventoryMoveLimiter:Remove(key)
	inventoryDiscardLimiter:Remove(key)
	inventorySplitLimiter:Remove(key)
	inventorySortLimiter:Remove(key)
	equipLimiter:Remove(key)
	unequipLimiter:Remove(key)
	closeOnHitLimiter:Remove(key)
end

-- reject เงียบ ๆ ต่อ Client + log ฝั่ง Server เท่านั้น (ไม่ error กลับไปหา Client)
function RemoteService:_reject(player: Player, remoteName: string, reason: string)
	log.warn("remote rejected", { userId = player.UserId, remote = remoteName, reason = reason })
end

-- ลำดับตรวจตาม INTERFACES §3.3: type -> loaded -> rate limit -> StatsService
function RemoteService:_onSprintIntent(player: Player, payload: any)
	local remoteName = Remotes.Names.SprintIntent

	local validation = RemoteProtocol.ValidateSprintIntent(payload)
	if not validation.ok then
		self:_reject(player, remoteName, validation.reason or "invalid_payload")
		return
	end

	if statsService:GetState(player) == nil then
		self:_reject(player, remoteName, "not_loaded")
		return
	end

	local limit = Balance.Net.RATE_LIMITS.SPRINT_INTENT
	-- ข้าม rate limit ตอนหยุดวิ่ง (sprinting == false) กันผู้เล่นค้างสถานะวิ่งจน Stamina หมด
	if validation.sprinting and not sprintLimiter:Check(userKey(player), limit, os.clock()) then
		self:_reject(player, remoteName, "rate_limited")
		return
	end

	statsService:SetSprinting(player, validation.sprinting :: boolean)
end

function RemoteService:_onCrouchIntent(player: Player, payload: any)
	local remoteName = Remotes.Names.CrouchIntent

	local validation = RemoteProtocol.ValidateCrouchIntent(payload)
	if not validation.ok then
		self:_reject(player, remoteName, validation.reason or "invalid_payload")
		return
	end

	if statsService:GetState(player) == nil then
		self:_reject(player, remoteName, "not_loaded")
		return
	end

	local limit = Balance.Net.RATE_LIMITS.CROUCH_INTENT
	-- ข้าม rate limit ตอนลุกขึ้น (crouching == false) กันผู้เล่นค้างสถานะนั่งย่อ
	if validation.crouching and not crouchLimiter:Check(userKey(player), limit, os.clock()) then
		self:_reject(player, remoteName, "rate_limited")
		return
	end

	statsService:SetCrouching(player, validation.crouching :: boolean)
end

function RemoteService:_onDodgeIntent(player: Player, payload: any)
	local remoteName = Remotes.Names.DodgeIntent

	local validation = RemoteProtocol.ValidateDodgeIntent(payload)
	if not validation.ok then
		self:_reject(player, remoteName, validation.reason or "invalid_payload")
		return
	end

	if statsService:GetState(player) == nil then
		self:_reject(player, remoteName, "not_loaded")
		return
	end

	local limit = Balance.Net.RATE_LIMITS.DODGE_INTENT
	if not dodgeLimiter:Check(userKey(player), limit, os.clock()) then
		self:_reject(player, remoteName, "rate_limited")
		return
	end

	-- Stamina ไม่พอ/ติด Exhausted = ผลปกติของเกม (StatsService คืน false) — ไม่ต้องส่งกลับและไม่ต้อง log ว่า reject
	local approved = statsService:ConsumeStamina(player, "Dodge")
	if approved then
		local map = remotes :: Remotes.RemoteMap
		-- Server เลือกชนิดท่าเองจากสถานะนั่งย่อ (Client ห้ามส่งชนิดท่า)
		local style: RemoteProtocol.DodgeStyle = if statsService:IsCrouching(player) then "Roll" else "Step"
		map.DodgeApproved:FireClient(
			player,
			RemoteProtocol.EncodeDodgeApproved(validation.direction :: RemoteProtocol.DodgeDirection, style)
		)
	end
end

function RemoteService:_onBasicAttackIntent(player: Player, payload: any)
	local remoteName = Remotes.Names.BasicAttackIntent

	local validation = RemoteProtocol.ValidateBasicAttackIntent(payload)
	if not validation.ok then
		self:_reject(player, remoteName, validation.reason or "invalid_payload")
		return
	end

	if statsService:GetState(player) == nil then
		self:_reject(player, remoteName, "not_loaded")
		return
	end

	local limit = Balance.Net.RATE_LIMITS.BASIC_ATTACK_INTENT
	if not basicAttackLimiter:Check(userKey(player), limit, os.clock()) then
		self:_reject(player, remoteName, "rate_limited")
		return
	end

	local ok, reason = monsterService:HandlePlayerBasicAttack(player, validation.targetId :: string)
	if not ok and reason ~= nil and reason ~= "cooldown" and reason ~= "in_safe_zone" then
		self:_reject(player, remoteName, reason)
	end
end

function RemoteService:_onRespawnChooseIntent(player: Player, payload: any)
	local remoteName = Remotes.Names.RespawnChooseIntent

	local validation = RemoteProtocol.ValidateRespawnChooseIntent(payload)
	if not validation.ok then
		self:_reject(player, remoteName, validation.reason or "invalid_payload")
		return
	end

	if statsService:GetState(player) == nil or respawnService == nil then
		self:_reject(player, remoteName, "not_loaded")
		return
	end

	local limit = Balance.Net.RATE_LIMITS.RESPAWN_CHOOSE_INTENT
	if not respawnChooseLimiter:Check(userKey(player), limit, os.clock()) then
		self:_reject(player, remoteName, "rate_limited")
		return
	end

	local ok, reason = respawnService:HandleRespawnChoice(player, validation.choice :: RemoteProtocol.RespawnChoice)
	if not ok and reason ~= nil then
		self:_reject(player, remoteName, reason)
	end
end

function RemoteService:_onInventoryMoveIntent(player: Player, payload: any)
	local remoteName = Remotes.Names.InventoryMoveIntent

	local validation = RemoteProtocol.ValidateInventoryMoveIntent(payload)
	if not validation.ok then
		self:_reject(player, remoteName, validation.reason or "invalid_payload")
		return
	end

	if statsService:GetState(player) == nil or inventoryService == nil then
		self:_reject(player, remoteName, "not_loaded")
		return
	end

	local limit = Balance.Net.RATE_LIMITS.INVENTORY_MOVE_INTENT
	if not inventoryMoveLimiter:Check(userKey(player), limit, os.clock()) then
		self:_reject(player, remoteName, "rate_limited")
		return
	end

	local ok, reason = inventoryService:MoveItem(
		player,
		validation.uid :: string,
		validation.from :: RemoteProtocol.BagName,
		validation.to :: RemoteProtocol.BagName
	)
	if not ok and reason ~= nil and reason ~= "inventory_full" and reason ~= "overweight" then
		self:_reject(player, remoteName, reason)
	end
end

function RemoteService:_onInventoryDiscardIntent(player: Player, payload: any)
	local remoteName = Remotes.Names.InventoryDiscardIntent

	local validation = RemoteProtocol.ValidateInventoryDiscardIntent(payload)
	if not validation.ok then
		self:_reject(player, remoteName, validation.reason or "invalid_payload")
		return
	end

	if statsService:GetState(player) == nil or inventoryService == nil then
		self:_reject(player, remoteName, "not_loaded")
		return
	end

	local limit = Balance.Net.RATE_LIMITS.INVENTORY_DISCARD_INTENT
	if not inventoryDiscardLimiter:Check(userKey(player), limit, os.clock()) then
		self:_reject(player, remoteName, "rate_limited")
		return
	end

	local ok, reason =
		inventoryService:DiscardItem(player, validation.uid :: string, validation.from :: RemoteProtocol.BagName)
	if not ok and reason ~= nil then
		self:_reject(player, remoteName, reason)
	end
end

function RemoteService:_onInventorySplitIntent(player: Player, payload: any)
	local remoteName = Remotes.Names.InventorySplitIntent
	local validation = RemoteProtocol.ValidateInventorySplitIntent(payload)
	if not validation.ok then
		self:_reject(player, remoteName, validation.reason or "invalid_payload")
		return
	end
	if statsService:GetState(player) == nil or inventoryService == nil then
		self:_reject(player, remoteName, "not_loaded")
		return
	end

	local limit = Balance.Net.RATE_LIMITS.INVENTORY_SPLIT_INTENT
	if not inventorySplitLimiter:Check(userKey(player), limit, os.clock()) then
		self:_reject(player, remoteName, "rate_limited")
		return
	end

	local ok, reason =
		inventoryService:SplitItem(player, validation.uid :: string, validation.bag :: RemoteProtocol.BagName)
	if not ok and reason ~= nil and reason ~= "inventory_full" and reason ~= "invalid_count" then
		self:_reject(player, remoteName, reason)
	end
end

function RemoteService:_onEquipmentIntent(
	player: Player,
	validation: RemoteProtocol.EquipmentIntentValidation,
	equip: boolean
)
	local name = if equip then Remotes.Names.EquipIntent else Remotes.Names.UnequipIntent
	if not validation.ok then
		self:_reject(player, name, validation.reason or "invalid_payload")
		return
	end
	if statsService:GetState(player) == nil or inventoryService == nil then
		self:_reject(player, name, "not_loaded")
		return
	end
	local limiter = if equip then equipLimiter else unequipLimiter
	local limit = if equip then Balance.Net.RATE_LIMITS.EQUIP_INTENT else Balance.Net.RATE_LIMITS.UNEQUIP_INTENT
	if not limiter:Check(userKey(player), limit, os.clock()) then
		self:_reject(player, name, "rate_limited")
		return
	end
	local ok, reason
	if equip then
		ok, reason = inventoryService:Equip(player, validation.uid, validation.slot)
	else
		ok, reason = inventoryService:Unequip(player, validation.slot)
	end
	if not ok and reason and reason ~= "inventory_full" then
		self:_reject(player, name, reason)
	end
end

function RemoteService:_onInventorySortIntent(player: Player, payload: any)
	local remoteName = Remotes.Names.InventorySortIntent
	local validation = RemoteProtocol.ValidateInventorySortIntent(payload)
	if not validation.ok then
		self:_reject(player, remoteName, validation.reason or "invalid_payload")
		return
	end
	if statsService:GetState(player) == nil or inventoryService == nil then
		self:_reject(player, remoteName, "not_loaded")
		return
	end

	local limit = Balance.Net.RATE_LIMITS.INVENTORY_SORT_INTENT
	if not inventorySortLimiter:Check(userKey(player), limit, os.clock()) then
		self:_reject(player, remoteName, "rate_limited")
		return
	end

	local ok, reason = inventoryService:SortBag(player, validation.bag :: RemoteProtocol.BagName)
	if not ok and reason ~= nil then
		self:_reject(player, remoteName, reason)
	end
end

function RemoteService:_onCloseOnHitIntent(player: Player, payload: any)
	local remoteName = Remotes.Names.CloseOnHitIntent
	local validation = RemoteProtocol.ValidateCloseOnHitIntent(payload)
	if not validation.ok then
		self:_reject(player, remoteName, validation.reason or "invalid_payload")
		return
	end
	if statsService:GetState(player) == nil or playerService == nil then
		self:_reject(player, remoteName, "not_loaded")
		return
	end
	local limit = Balance.Net.RATE_LIMITS.SETTINGS_CLOSE_ON_HIT_INTENT
	if not closeOnHitLimiter:Check(userKey(player), limit, os.clock()) then
		self:_reject(player, remoteName, "rate_limited")
		return
	end
	local ok, reason = playerService:SetCloseOnHit(player, validation.enabled :: boolean)
	if not ok and reason ~= nil then
		self:_reject(player, remoteName, reason)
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
