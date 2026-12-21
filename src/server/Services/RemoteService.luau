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

type StaminaIntentAction = "Jump" | "Dodge"

local RemoteService = {
	Name = "RemoteService",
}

local statsService: any = nil
local remotes: Remotes.RemoteMap? = nil
local connections: { RBXScriptConnection } = {}
local sprintLimiter: RateLimiterModule.RateLimiter = RateLimiterModule.new()
local jumpLimiter: RateLimiterModule.RateLimiter = RateLimiterModule.new()
local dodgeLimiter: RateLimiterModule.RateLimiter = RateLimiterModule.new()
local lastSnapshots: { [Player]: RemoteProtocol.Snapshot } = {}
local cancelSnapshotTick: (() -> ())? = nil

local function userKey(player: Player): string
	return tostring(player.UserId)
end

function RemoteService:Init()
	statsService = ServiceRegistry.get("StatsService")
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
		map.JumpIntent.OnServerEvent:Connect(function(player: Player, payload: any)
			self:_onStaminaIntent(player, payload, Remotes.Names.JumpIntent, "Jump", jumpLimiter)
		end)
	)
	table.insert(
		connections,
		map.DodgeIntent.OnServerEvent:Connect(function(player: Player, payload: any)
			self:_onStaminaIntent(player, payload, Remotes.Names.DodgeIntent, "Dodge", dodgeLimiter)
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
	jumpLimiter:Clear()
	dodgeLimiter:Clear()
end

function RemoteService:_clearPlayer(player: Player)
	lastSnapshots[player] = nil
	local key = userKey(player)
	sprintLimiter:Remove(key)
	jumpLimiter:Remove(key)
	dodgeLimiter:Remove(key)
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

function RemoteService:_onStaminaIntent(
	player: Player,
	payload: any,
	remoteName: string,
	action: StaminaIntentAction,
	limiter: RateLimiterModule.RateLimiter
)
	local validation = RemoteProtocol.ValidateEmptyIntent(payload)
	if not validation.ok then
		self:_reject(player, remoteName, validation.reason or "invalid_payload")
		return
	end

	if statsService:GetState(player) == nil then
		self:_reject(player, remoteName, "not_loaded")
		return
	end

	local limit = if action == "Jump" then Balance.Net.RATE_LIMITS.JUMP_INTENT else Balance.Net.RATE_LIMITS.DODGE_INTENT
	if not limiter:Check(userKey(player), limit, os.clock()) then
		self:_reject(player, remoteName, "rate_limited")
		return
	end

	-- Stamina ไม่พอ/ติด Exhausted = ผลปกติของเกม (StatsService คืน false) — ไม่ต้อง log ว่า reject
	statsService:ConsumeStamina(player, action)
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
