--!strict
--[[
	MovementController — ผูกอินพุตการเคลื่อนที่และส่ง intent ไป Server (docs/INTERFACES.md §2, §3.4)

	- Client ส่งได้แค่ intent (boolean / intent ว่าง) — ห้ามส่งตัวเลข Stamina/ตำแหน่ง
	- Server เป็นผู้ตรวจ type, loaded, rate limit และหัก Stamina เอง (SetSprinting / ConsumeStamina)
	- Controller นี้ไม่ตัดสินว่ากระทำสำเร็จหรือไม่ — ผลจริงดูจาก StatsController:GetSnapshot()
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local RemoteProtocol = require(Shared:WaitForChild("Net"):WaitForChild("RemoteProtocol") :: ModuleScript)

-- ปุ่มควบคุมฝั่ง Client (ไม่ใช่ค่า balance)
local KEYBINDS = {
	SPRINT = Enum.KeyCode.LeftShift,
	DODGE = Enum.KeyCode.Q,
}

local MovementController = {
	Name = "MovementController",
}

local started = false
local sprintIntent = false
local sprintRemote: RemoteEvent? = nil
local jumpRemote: RemoteEvent? = nil
local dodgeRemote: RemoteEvent? = nil
local connections: { RBXScriptConnection } = {}
local characterConnections: { RBXScriptConnection } = {}
local activeCharacter: Model? = nil

local function disconnectList(list: { RBXScriptConnection })
	for _, connection in list do
		connection:Disconnect()
	end
	table.clear(list)
end

local function requireRemote(remote: RemoteEvent?, methodName: string): RemoteEvent
	assert(remote ~= nil, methodName .. ": controller not started")
	return remote :: RemoteEvent
end

local function bindHumanoid(humanoid: Humanoid)
	-- กระโดด: ยิง RequestJump เฉพาะตอน Humanoid เข้าสถานะ Jumping จริง ไม่ผูกจากปุ่มโดยตรง
	table.insert(
		characterConnections,
		humanoid.StateChanged:Connect(function(_oldState: Enum.HumanoidStateType, newState: Enum.HumanoidStateType)
			if newState == Enum.HumanoidStateType.Jumping then
				MovementController:RequestJump()
			end
		end)
	)
	table.insert(
		characterConnections,
		humanoid.Died:Connect(function()
			MovementController:SetSprinting(false)
		end)
	)
end

local function bindCharacter(character: Model)
	disconnectList(characterConnections)
	activeCharacter = character

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid ~= nil then
		bindHumanoid(humanoid)
		return
	end

	task.spawn(function()
		local found = character:WaitForChild("Humanoid", 10)
		if not started or activeCharacter ~= character then
			return
		end
		if found ~= nil and found:IsA("Humanoid") then
			bindHumanoid(found)
		end
	end)
end

function MovementController:Init()
	started = false
	sprintIntent = false
	sprintRemote = nil
	jumpRemote = nil
	dodgeRemote = nil
	activeCharacter = nil
end

function MovementController:Start()
	if started then
		return
	end

	started = true
	sprintIntent = false
	sprintRemote = Remotes.Get("SprintIntent")
	jumpRemote = Remotes.Get("JumpIntent")
	dodgeRemote = Remotes.Get("DodgeIntent")

	table.insert(
		connections,
		UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessedEvent: boolean)
			if gameProcessedEvent then
				return
			end
			if input.KeyCode == KEYBINDS.SPRINT then
				self:SetSprinting(true)
			elseif input.KeyCode == KEYBINDS.DODGE then
				self:RequestDodge()
			end
		end)
	)

	-- ปล่อย Shift ต้องส่งหยุดวิ่งเสมอแม้ gameProcessedEvent == true (เช่น เปิดแชทขณะกด Shift ค้าง)
	table.insert(
		connections,
		UserInputService.InputEnded:Connect(function(input: InputObject, _gameProcessedEvent: boolean)
			if input.KeyCode == KEYBINDS.SPRINT then
				self:SetSprinting(false)
			end
		end)
	)

	table.insert(
		connections,
		UserInputService.WindowFocusReleased:Connect(function()
			self:SetSprinting(false)
		end)
	)

	local localPlayer = Players.LocalPlayer
	if localPlayer ~= nil then
		table.insert(
			connections,
			localPlayer.CharacterAdded:Connect(function(character: Model)
				bindCharacter(character)
			end)
		)
		table.insert(
			connections,
			localPlayer.CharacterRemoving:Connect(function()
				disconnectList(characterConnections)
				activeCharacter = nil
				self:SetSprinting(false)
			end)
		)
		if localPlayer.Character ~= nil then
			bindCharacter(localPlayer.Character)
		end
	end
end

function MovementController:Stop()
	started = false
	disconnectList(connections)
	disconnectList(characterConnections)
	activeCharacter = nil
	sprintIntent = false
	sprintRemote = nil
	jumpRemote = nil
	dodgeRemote = nil
end

-- แจ้ง intent เริ่ม/หยุดวิ่ง — ส่งเฉพาะเมื่อสถานะเปลี่ยน และให้ Server ตัดสินจาก Stamina จริง
function MovementController:SetSprinting(sprinting: boolean)
	local remote = requireRemote(sprintRemote, "MovementController.SetSprinting")
	if sprintIntent == sprinting then
		return
	end
	sprintIntent = sprinting
	remote:FireServer(RemoteProtocol.BuildSprintIntent(sprinting))
end

-- แจ้ง intent กระโดด — Server ตรวจ rate limit + หัก Stamina (50)
function MovementController:RequestJump()
	requireRemote(jumpRemote, "MovementController.RequestJump"):FireServer(RemoteProtocol.BuildEmptyIntent())
end

-- แจ้ง intent หลบ/กลิ้ง — Server ตรวจ rate limit + หัก Stamina (150)
function MovementController:RequestDodge()
	requireRemote(dodgeRemote, "MovementController.RequestDodge"):FireServer(RemoteProtocol.BuildEmptyIntent())
end

return MovementController
