--!strict
--[[
	PlayerService — lifecycle ของผู้เล่น (docs/INTERFACES.md §1.2, AGENT §6)

	- PlayerAdded: โหลด profile ผ่าน DataService -> AttachPlayer กับ StatsService
	- PlayerRemoving: DetachPlayer -> บันทึก + ปล่อย session lock ผ่าน DataService
	- ห้าม Service อื่นแตะ DataStore ตรง ๆ
]]

local Players = game:GetService("Players")

local Core = script.Parent.Parent:WaitForChild("Core")
local Logger = require(Core:WaitForChild("Logger") :: ModuleScript)
local ServiceRegistry = require(Core:WaitForChild("ServiceRegistry") :: ModuleScript)
local PlayerData = require(
	game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Types"):WaitForChild("PlayerData") :: ModuleScript
)

local log = Logger.scope("PlayerService")

local PlayerService = {
	Name = "PlayerService",
}

local dataService: any = nil
local statsService: any = nil
local inventoryService: any = nil
local respawnService: any = nil
local addedConnection: RBXScriptConnection? = nil
local removingConnection: RBXScriptConnection? = nil
local loadedPlayers: { [Player]: boolean } = {}
local loadingPlayers: { [Player]: boolean } = {}
local leavingPlayers: { [Player]: boolean } = {}

function PlayerService:Init()
	dataService = ServiceRegistry.get("DataService")
	statsService = ServiceRegistry.get("StatsService")
	inventoryService = ServiceRegistry.get("InventoryService")
	respawnService = ServiceRegistry.get("RespawnService")
end

function PlayerService:Start()
	if addedConnection == nil then
		addedConnection = Players.PlayerAdded:Connect(function(player: Player)
			self:_onPlayerAdded(player)
		end)
	end
	if removingConnection == nil then
		removingConnection = Players.PlayerRemoving:Connect(function(player: Player)
			self:_onPlayerRemoving(player)
		end)
	end

	-- ผู้เล่นที่อยู่ในเกมก่อน Start (เช่น reload script ใน Studio)
	for _, player in Players:GetPlayers() do
		self:_onPlayerAdded(player)
	end
end

function PlayerService:Stop()
	if addedConnection ~= nil then
		addedConnection:Disconnect()
		addedConnection = nil
	end
	if removingConnection ~= nil then
		removingConnection:Disconnect()
		removingConnection = nil
	end

	for player in pairs(loadedPlayers) do
		respawnService:OnPlayerRemoving(player)
		statsService:DetachPlayer(player)
		dataService:ReleaseProfile(player)
	end
	table.clear(loadedPlayers)
	table.clear(loadingPlayers)
	table.clear(leavingPlayers)
end

function PlayerService:_onPlayerAdded(player: Player)
	if loadedPlayers[player] or loadingPlayers[player] then
		return
	end

	loadingPlayers[player] = true
	leavingPlayers[player] = nil
	local data = dataService:LoadProfile(player)
	if data == nil then
		loadingPlayers[player] = nil
		leavingPlayers[player] = nil
		log.warn("failed to load profile; kicking player", { userId = player.UserId })
		player:Kick(
			"ไม่สามารถโหลดข้อมูลผู้เล่นได้ กรุณาลองเข้าใหม่อีกครั้ง"
		)
		return
	end

	-- ผู้เล่นอาจออกระหว่าง yield ตอนโหลด
	if leavingPlayers[player] or not player:IsDescendantOf(Players) then
		loadingPlayers[player] = nil
		leavingPlayers[player] = nil
		dataService:ReleaseProfile(player)
		return
	end

	loadingPlayers[player] = nil
	statsService:AttachPlayer(player, data)
	loadedPlayers[player] = true
	player:SetAttribute("CloseOnHit", data.closeOnHit ~= false)
	inventoryService:SyncPlayer(player)
	respawnService:OnPlayerLoaded(player)
	log.info("player loaded", { userId = player.UserId, level = data.level })
end

function PlayerService:_onPlayerRemoving(player: Player)
	if not loadedPlayers[player] then
		-- กำลังโหลดค้างอยู่ (yield ใน _onPlayerAdded): ใส่ธงไว้ให้ _onPlayerAdded เห็นแล้วปล่อย lock เอง
		-- ถ้าไม่เคยเริ่มโหลด: ไม่ต้องเก็บธงค้างใน memory
		if loadingPlayers[player] then
			leavingPlayers[player] = true
		else
			leavingPlayers[player] = nil
		end
		return
	end

	leavingPlayers[player] = nil
	loadedPlayers[player] = nil
	respawnService:OnPlayerRemoving(player)
	statsService:DetachPlayer(player)
	dataService:ReleaseProfile(player)
	log.info("player saved and removed", { userId = player.UserId })
end

function PlayerService:GetProfile(player: Player): PlayerData.PlayerData?
	return dataService:GetProfile(player)
end

function PlayerService:SetCloseOnHit(player: Player, enabled: boolean): (boolean, string?)
	local profile = dataService:GetProfile(player)
	if profile == nil then
		return false, "not_loaded"
	end
	profile.closeOnHit = enabled
	dataService:MarkDirty(player)
	player:SetAttribute("CloseOnHit", enabled)
	return true, nil
end

return PlayerService
