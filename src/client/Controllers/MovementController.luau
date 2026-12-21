--!strict
--[[
	MovementController — ผูกอินพุตการเคลื่อนที่ ส่ง intent และทำ dodge หลัง Server อนุมัติ (docs/INTERFACES.md §2, §3.4)

	- Client ส่งได้แค่ intent (boolean / direction enum) — ห้ามส่ง Vector/ตัวเลข
	- Server เป็นผู้ตรวจ type, loaded, rate limit และหัก Stamina เอง (SetSprinting / ConsumeStamina)
	- การหลบ (Dodge) เคลื่อนที่เฉพาะเมื่อได้รับ Movement:DodgeApproved จาก Server เท่านั้น
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Balance = require(Shared:WaitForChild("Config"):WaitForChild("Balance") :: ModuleScript)
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local RemoteProtocol = require(Shared:WaitForChild("Net"):WaitForChild("RemoteProtocol") :: ModuleScript)
local DodgeMath = require(Shared:WaitForChild("Util"):WaitForChild("DodgeMath") :: ModuleScript)

-- ปุ่มควบคุมฝั่ง Client (ไม่ใช่ค่า balance)
local KEYBINDS = {
	SPRINT = Enum.KeyCode.LeftShift,
	DODGE = Enum.KeyCode.Q,
}

-- แรงผลักแนวนอนของ LinearVelocity (มากพอให้แตะความเร็ว dodge ทันที แต่ยังชนกำแพงได้ตามฟิสิกส์)
local DODGE_MAX_FORCE = 50000
-- เวลารอคำอนุมัติจาก Server สูงสุดฝั่ง Client (ไม่ใช่ค่า balance) — กันกด Q ซ้ำก่อน approval มาถึง
local DODGE_APPROVAL_TIMEOUT_SECONDS = 1

local MovementController = {
	Name = "MovementController",
}

local started = false
local sprintIntent = false
local dodging = false
local awaitingDodgeApproval = false
local dodgeToken = 0
local approvalToken = 0
local sprintRemote: RemoteEvent? = nil
local dodgeRemote: RemoteEvent? = nil
local dodgeApprovedRemote: RemoteEvent? = nil
local connections: { RBXScriptConnection } = {}
local characterConnections: { RBXScriptConnection } = {}
local activeCharacter: Model? = nil
local activeHumanoid: Humanoid? = nil
local activeDodgeVelocity: LinearVelocity? = nil
local activeDodgeAttachment: Attachment? = nil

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

local function clearDodgeApproval()
	approvalToken += 1
	awaitingDodgeApproval = false
end

local function cancelDodge()
	clearDodgeApproval()
	dodgeToken += 1
	dodging = false
	if activeDodgeVelocity ~= nil then
		activeDodgeVelocity:Destroy()
		activeDodgeVelocity = nil
	end
	if activeDodgeAttachment ~= nil then
		activeDodgeAttachment:Destroy()
		activeDodgeAttachment = nil
	end
end

local function getRootPart(character: Model?): BasePart?
	if character == nil then
		return nil
	end
	local part = character:FindFirstChild("HumanoidRootPart")
	if part ~= nil and part:IsA("BasePart") then
		return part
	end
	return nil
end

local function isGrounded(humanoid: Humanoid): boolean
	return humanoid.Health > 0 and humanoid.FloorMaterial ~= Enum.Material.Air
end

local function resolveDodgeDirection(): DodgeMath.DodgeDirection
	local humanoid = activeHumanoid
	local rootPart = getRootPart(activeCharacter)
	if humanoid == nil or rootPart == nil then
		return "Back"
	end

	local moveDir = humanoid.MoveDirection
	local cf = rootPart.CFrame
	return DodgeMath.ResolveDirection(
		moveDir.X,
		moveDir.Z,
		cf.LookVector.X,
		cf.LookVector.Z,
		cf.RightVector.X,
		cf.RightVector.Z
	)
end

local function executeDodge(direction: DodgeMath.DodgeDirection)
	if dodging then
		return
	end

	local humanoid = activeHumanoid
	local rootPart = getRootPart(activeCharacter)
	if humanoid == nil or rootPart == nil or humanoid.Health <= 0 then
		return
	end

	local cf = rootPart.CFrame
	local vx, vz = DodgeMath.ComputeVelocity(
		direction,
		cf.LookVector.X,
		cf.LookVector.Z,
		cf.RightVector.X,
		cf.RightVector.Z,
		Balance.Movement.DODGE_DISTANCE,
		Balance.Movement.DODGE_DURATION
	)

	dodging = true
	dodgeToken += 1
	local token = dodgeToken

	local attachment = Instance.new("Attachment")
	attachment.Name = "DodgeAttachment"
	attachment.Parent = rootPart

	local velocity = Instance.new("LinearVelocity")
	velocity.Name = "DodgeLinearVelocity"
	velocity.Attachment0 = attachment
	velocity.RelativeTo = Enum.ActuatorRelativeTo.World
	velocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	velocity.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	velocity.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	velocity.PlaneVelocity = Vector2.new(vx, vz)
	velocity.MaxForce = DODGE_MAX_FORCE
	velocity.Parent = rootPart

	activeDodgeAttachment = attachment
	activeDodgeVelocity = velocity

	task.delay(Balance.Movement.DODGE_DURATION, function()
		if dodgeToken == token then
			cancelDodge()
		end
	end)
end

local function bindHumanoid(humanoid: Humanoid)
	activeHumanoid = humanoid
	table.insert(
		characterConnections,
		humanoid.Died:Connect(function()
			cancelDodge()
			MovementController:SetSprinting(false)
		end)
	)
end

local function bindCharacter(character: Model)
	cancelDodge()
	disconnectList(characterConnections)
	activeCharacter = character
	activeHumanoid = nil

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
	dodging = false
	awaitingDodgeApproval = false
	dodgeToken = 0
	approvalToken = 0
	sprintRemote = nil
	dodgeRemote = nil
	dodgeApprovedRemote = nil
	activeCharacter = nil
	activeHumanoid = nil
	activeDodgeVelocity = nil
	activeDodgeAttachment = nil
end

function MovementController:Start()
	if started then
		return
	end

	started = true
	sprintIntent = false
	dodging = false
	awaitingDodgeApproval = false
	sprintRemote = Remotes.Get("SprintIntent")
	dodgeRemote = Remotes.Get("DodgeIntent")
	dodgeApprovedRemote = Remotes.Get("DodgeApproved")

	table.insert(
		connections,
		(dodgeApprovedRemote :: RemoteEvent).OnClientEvent:Connect(function(payload: any)
			local direction = RemoteProtocol.DecodeDodgeApproved(payload)
			if direction ~= nil then
				clearDodgeApproval()
				executeDodge(direction)
			end
		end)
	)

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
				cancelDodge()
				disconnectList(characterConnections)
				activeCharacter = nil
				activeHumanoid = nil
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
	cancelDodge()
	disconnectList(connections)
	disconnectList(characterConnections)
	activeCharacter = nil
	activeHumanoid = nil
	sprintIntent = false
	sprintRemote = nil
	dodgeRemote = nil
	dodgeApprovedRemote = nil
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

-- แจ้ง intent หลบ/กลิ้งพร้อมทิศ enum (เฉพาะตอนอยู่บนพื้น ไม่ได้รออนุมัติ และไม่ได้กำลังหลบ) — เคลื่อนที่จริงเมื่อ Server ส่ง DodgeApproved
function MovementController:RequestDodge()
	local remote = requireRemote(dodgeRemote, "MovementController.RequestDodge")
	if dodging or awaitingDodgeApproval then
		return
	end
	if activeHumanoid == nil or not isGrounded(activeHumanoid) then
		return
	end

	awaitingDodgeApproval = true
	approvalToken += 1
	local token = approvalToken
	task.delay(DODGE_APPROVAL_TIMEOUT_SECONDS, function()
		if approvalToken == token then
			awaitingDodgeApproval = false
		end
	end)

	local direction = resolveDodgeDirection()
	remote:FireServer(RemoteProtocol.BuildDodgeIntent(direction))
end

return MovementController
