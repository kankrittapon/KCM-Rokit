--!strict
--[[
	CombatController — รับคลิกซ้ายฝั่ง Client เพื่อส่ง Combat:BasicAttackIntent (docs/INTERFACES.md §2, §3.4)

	- Client ส่งได้แค่ { v, targetId } — ห้ามส่งดาเมจ ระยะ หรือผลคริ
	- คลิกซ้ายที่มอนสเตอร์โดยตรง หรือถ้าไม่โดนให้เลือกมอนที่ใกล้ที่สุดในระยะโจมตีพื้นฐาน
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MonstersConfig = require(Shared:WaitForChild("Config"):WaitForChild("Monsters") :: ModuleScript)
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local RemoteProtocol = require(Shared:WaitForChild("Net"):WaitForChild("RemoteProtocol") :: ModuleScript)

local MONSTERS_FOLDER_NAME = "Monsters"
local RAYCAST_DISTANCE = 200

local CombatController = {
	Name = "CombatController",
}

local started = false
local attackRemote: RemoteEvent? = nil
local inputConn: RBXScriptConnection? = nil

local function getMonsterIdFromInstance(inst: Instance?): string?
	local current: Instance? = inst
	while current ~= nil and current ~= workspace do
		local id = current:GetAttribute("MonsterId")
		if type(id) == "string" and id ~= "" then
			local hp = current:GetAttribute("Hp")
			if hp == nil or (type(hp) == "number" and hp > 0) then
				return id
			end
			return nil
		end
		current = current.Parent
	end
	return nil
end

local function findClickedMonsterId(): string?
	local camera = workspace.CurrentCamera
	local monstersFolder = workspace:FindFirstChild(MONSTERS_FOLDER_NAME)
	if camera == nil or monstersFolder == nil then
		return nil
	end

	local mousePos = UserInputService:GetMouseLocation()
	local ray = camera:ViewportPointToRay(mousePos.X, mousePos.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { monstersFolder }

	local result = workspace:Raycast(ray.Origin, ray.Direction * RAYCAST_DISTANCE, params)
	if result == nil then
		return nil
	end
	return getMonsterIdFromInstance(result.Instance)
end

function CombatController:FindNearestMonsterId(): string?
	local localPlayer = Players.LocalPlayer
	local char = if localPlayer ~= nil then localPlayer.Character else nil
	local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
	local monstersFolder = workspace:FindFirstChild(MONSTERS_FOLDER_NAME)
	if root == nil or not root:IsA("BasePart") or monstersFolder == nil then
		return nil
	end

	local maxRange = MonstersConfig.PLAYER_COMBAT.BASIC_ATTACK_RANGE
	local bestId: string? = nil
	local bestDistSq = maxRange * maxRange
	local pPos = root.Position

	for _, child in monstersFolder:GetChildren() do
		if child:IsA("Model") then
			local id = child:GetAttribute("MonsterId")
			local hp = child:GetAttribute("Hp")
			local primary = child.PrimaryPart
			if type(id) == "string" and id ~= "" and (type(hp) ~= "number" or hp > 0) and primary ~= nil then
				local dx = primary.Position.X - pPos.X
				local dz = primary.Position.Z - pPos.Z
				local distSq = dx * dx + dz * dz
				if distSq <= bestDistSq then
					bestDistSq = distSq
					bestId = id
				end
			end
		end
	end

	return bestId
end

function CombatController:Init()
	started = false
	attackRemote = nil
end

function CombatController:Start()
	if started then
		return
	end

	started = true
	attackRemote = Remotes.Get("BasicAttackIntent")

	inputConn = UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessedEvent: boolean)
		if gameProcessedEvent then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			local targetId = findClickedMonsterId() or self:FindNearestMonsterId()
			if targetId ~= nil then
				self:RequestBasicAttack(targetId)
			end
		end
	end)
end

function CombatController:Stop()
	started = false
	if inputConn ~= nil then
		inputConn:Disconnect()
		inputConn = nil
	end
	attackRemote = nil
end

function CombatController:RequestBasicAttack(targetId: string)
	local remote = attackRemote
	assert(remote ~= nil, "CombatController.RequestBasicAttack: controller not started")
	remote:FireServer(RemoteProtocol.BuildBasicAttackIntent(targetId))
end

return CombatController
