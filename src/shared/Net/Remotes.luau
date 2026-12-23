--!strict
--[[
	Remotes — จุดประกาศ RemoteEvent เดียวของเกม (docs/INTERFACES.md §3.1, AGENT §5)

	- Server เรียก Remotes.CreateAll() ครั้งเดียวตอน boot (RemoteService:Init)
	- Server/Client เรียก Remotes.Get(key) เพื่ออ้างถึง instance เดิมใต้ ReplicatedStorage/Remotes
	- ห้ามสร้าง RemoteEvent/RemoteFunction ที่อื่นนอกไฟล์นี้
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local FOLDER_NAME = "Remotes"

export type RemoteKey =
	"SprintIntent"
	| "CrouchIntent"
	| "DodgeIntent"
	| "DodgeApproved"
	| "BasicAttackIntent"
	| "HitResult"
	| "InventorySnapshot"
	| "InventoryMoveIntent"
	| "InventoryDiscardIntent"
	| "InventorySplitIntent"
	| "InventorySortIntent"
	| "EquipIntent"
	| "UnequipIntent"
	| "InventoryActionResult"
	| "LootNotice"
	| "RespawnOptions"
	| "RespawnChooseIntent"
	| "CloseOnHitIntent"
	| "StatsSnapshot"
export type RemoteMap = { [RemoteKey]: RemoteEvent }

-- ชื่อ Remote ใช้รูปแบบ <Domain>:<Action> (AGENT §4)
local Names: { [RemoteKey]: string } = {
	SprintIntent = "Movement:SprintIntent",
	CrouchIntent = "Movement:CrouchIntent",
	DodgeIntent = "Movement:DodgeIntent",
	DodgeApproved = "Movement:DodgeApproved",
	BasicAttackIntent = "Combat:BasicAttackIntent",
	HitResult = "Combat:HitResult",
	InventorySnapshot = "Inventory:Snapshot",
	InventoryMoveIntent = "Inventory:MoveIntent",
	InventoryDiscardIntent = "Inventory:DiscardIntent",
	InventorySplitIntent = "Inventory:SplitIntent",
	InventorySortIntent = "Inventory:SortIntent",
	EquipIntent = "Equipment:EquipIntent",
	UnequipIntent = "Equipment:UnequipIntent",
	InventoryActionResult = "Inventory:ActionResult",
	LootNotice = "Loot:Notice",
	RespawnOptions = "Respawn:Options",
	RespawnChooseIntent = "Respawn:ChooseIntent",
	CloseOnHitIntent = "Settings:CloseOnHitIntent",
	StatsSnapshot = "Stats:Snapshot",
}

-- ลำดับการสร้าง ( deterministic )
local KEY_ORDER: { RemoteKey } = {
	"SprintIntent",
	"CrouchIntent",
	"DodgeIntent",
	"DodgeApproved",
	"BasicAttackIntent",
	"HitResult",
	"InventorySnapshot",
	"InventoryMoveIntent",
	"InventoryDiscardIntent",
	"InventorySplitIntent",
	"InventorySortIntent",
	"EquipIntent",
	"UnequipIntent",
	"InventoryActionResult",
	"LootNotice",
	"RespawnOptions",
	"RespawnChooseIntent",
	"CloseOnHitIntent",
	"StatsSnapshot",
}

local Remotes = {}

Remotes.Names = Names
Remotes.FOLDER_NAME = FOLDER_NAME

-- Server เท่านั้น: สร้าง folder + RemoteEvent ทุกตัว (idempotent)
function Remotes.CreateAll(): RemoteMap
	assert(RunService:IsServer(), "Remotes.CreateAll: server only")

	local existingFolder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	local folder: Folder
	if existingFolder == nil then
		local created = Instance.new("Folder")
		created.Name = FOLDER_NAME
		created.Parent = ReplicatedStorage
		folder = created
	else
		assert(
			existingFolder:IsA("Folder"),
			"Remotes.CreateAll: ReplicatedStorage." .. FOLDER_NAME .. " must be a Folder"
		)
		folder = existingFolder :: Folder
	end

	local map: RemoteMap = {} :: any
	for _, key in KEY_ORDER do
		local instanceName = Names[key]
		local existing = folder:FindFirstChild(instanceName)
		local remote: RemoteEvent
		if existing ~= nil then
			assert(existing:IsA("RemoteEvent"), "Remotes.CreateAll: " .. instanceName .. " must be a RemoteEvent")
			remote = existing :: RemoteEvent
		else
			remote = Instance.new("RemoteEvent")
			remote.Name = instanceName
			remote.Parent = folder
		end
		(map :: any)[key] = remote
	end

	return map
end

-- รอ instance ที่ Server สร้างไว้ (ใช้ได้ทั้ง Server หลัง CreateAll และ Client)
function Remotes.Get(key: RemoteKey): RemoteEvent
	local folder = ReplicatedStorage:WaitForChild(FOLDER_NAME) :: Folder
	local remote = folder:WaitForChild(Names[key]) :: RemoteEvent
	return remote
end

return Remotes
