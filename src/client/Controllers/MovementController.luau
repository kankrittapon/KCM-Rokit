--!strict
--[[
	MovementController — ผูกอินพุตการเคลื่อนที่ ส่ง intent และทำ dodge หลัง Server อนุมัติ (docs/INTERFACES.md §2, §3.4)

	- LeftShift = วิ่ง · Q = นั่งย่อแบบกดสลับ · กดทิศเบิ้ล (WW/SS/DD/AA) = หลบ/กลิ้งตามทิศ
	- Client ส่งได้แค่ intent (boolean / direction enum) — ห้ามส่ง Vector/ตัวเลข/ชนิดท่า
	- Server เป็นผู้ตรวจ type, loaded, rate limit, หัก Stamina และเลือกชนิดท่า ("Step" | "Roll") เอง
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
local DoubleTapDetectorModule = require(Shared:WaitForChild("Util"):WaitForChild("DoubleTapDetector") :: ModuleScript)

-- ปุ่มควบคุมและค่าคงที่ฝั่ง Client (ไม่ใช่ค่า balance)
local KEYBINDS = {
	SPRINT = Enum.KeyCode.LeftShift,
	CROUCH = Enum.KeyCode.Q,
}

local DIRECTION_KEYS: { [Enum.KeyCode]: DodgeMath.DodgeDirection } = {
	[Enum.KeyCode.W] = "Forward",
	[Enum.KeyCode.S] = "Back",
	[Enum.KeyCode.A] = "Left",
	[Enum.KeyCode.D] = "Right",
}

local DOUBLE_TAP_WINDOW_SECONDS = 0.3
-- แรงผลักแนวนอนของ LinearVelocity (มากพอให้แตะความเร็ว dodge ทันที แต่ยังชนกำแพงได้ตามฟิสิกส์)
local DODGE_MAX_FORCE = 50000
-- เวลารอคำอนุมัติจาก Server สูงสุดฝั่ง Client — กันส่ง DodgeIntent ซ้ำก่อน approval มาถึง
local DODGE_APPROVAL_TIMEOUT_SECONDS = 1

local MovementController = {
	Name = "MovementController",
}

local started = false
local sprintIntent = false
local crouchIntent = false
local dodging = false
local awaitingDodgeApproval = false
local dodgeToken = 0
local approvalToken = 0
local lastDodgeStyle: RemoteProtocol.DodgeStyle? = nil
local doubleTap = DoubleTapDetectorModule.new(DOUBLE_TAP_WINDOW_SECONDS)
local sprintRemote: RemoteEvent? = nil
local crouchRemote: RemoteEvent? = nil
local dodgeRemote: RemoteEvent? = nil
local dodgeApprovedRemote: RemoteEvent? = nil
local statsSnapshotRemote: RemoteEvent? = nil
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

local function executeDodge(direction: DodgeMath.DodgeDirection, style: RemoteProtocol.DodgeStyle)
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
	lastDodgeStyle = style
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
			doubleTap:Reset()
			crouchIntent = false
			MovementController:SetSprinting(false)
		end)
	)
end

local function bindCharacter(character: Model)
	cancelDodge()
	doubleTap:Reset()
	crouchIntent = false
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
	crouchIntent = false
	dodging = false
	awaitingDodgeApproval = false
	dodgeToken = 0
	approvalToken = 0
	lastDodgeStyle = nil
	doubleTap:Reset()
	sprintRemote = nil
	crouchRemote = nil
	dodgeRemote = nil
	dodgeApprovedRemote = nil
	statsSnapshotRemote = nil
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
	crouchIntent = false
	dodging = false
	awaitingDodgeApproval = false
	lastDodgeStyle = nil
	doubleTap:Reset()
	sprintRemote = Remotes.Get("SprintIntent")
	crouchRemote = Remotes.Get("CrouchIntent")
	dodgeRemote = Remotes.Get("DodgeIntent")
	dodgeApprovedRemote = Remotes.Get("DodgeApproved")
	statsSnapshotRemote = Remotes.Get("StatsSnapshot")

	-- ซิงก์สถานะนั่งย่อจาก Server snapshot เสมอ (กัน Client/Server หลุดตรงกันเมื่อ CrouchIntent ถูก rate limit)
	table.insert(
		connections,
		(statsSnapshotRemote :: RemoteEvent).OnClientEvent:Connect(function(payload: any)
			local snapshot = RemoteProtocol.DecodeSnapshot(payload)
			if snapshot ~= nil then
				crouchIntent = snapshot.crouching
				if crouchIntent then
					sprintIntent = false
				end
			end
		end)
	)

	table.insert(
		connections,
		(dodgeApprovedRemote :: RemoteEvent).OnClientEvent:Connect(function(payload: any)
			local approved = RemoteProtocol.DecodeDodgeApproved(payload)
			if approved ~= nil then
				clearDodgeApproval()
				executeDodge(approved.direction, approved.style)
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
			elseif input.KeyCode == KEYBINDS.CROUCH then
				self:ToggleCrouch()
			else
				local direction = DIRECTION_KEYS[input.KeyCode]
				if direction ~= nil and doubleTap:RecordTap(direction, os.clock()) then
					self:RequestDodge(direction)
				end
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
			doubleTap:Reset()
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
				doubleTap:Reset()
				crouchIntent = false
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
	doubleTap:Reset()
	disconnectList(connections)
	disconnectList(characterConnections)
	activeCharacter = nil
	activeHumanoid = nil
	sprintIntent = false
	crouchIntent = false
	lastDodgeStyle = nil
	sprintRemote = nil
	crouchRemote = nil
	dodgeRemote = nil
	dodgeApprovedRemote = nil
	statsSnapshotRemote = nil
end

-- แจ้ง intent เริ่ม/หยุดวิ่ง — ส่งเฉพาะเมื่อสถานะเปลี่ยน และให้ Server ตัดสินจาก Stamina/สถานะนั่งย่อ
function MovementController:SetSprinting(sprinting: boolean)
	local remote = requireRemote(sprintRemote, "MovementController.SetSprinting")
	if sprinting and crouchIntent then
		return
	end
	if sprintIntent == sprinting then
		return
	end
	sprintIntent = sprinting
	remote:FireServer(RemoteProtocol.BuildSprintIntent(sprinting))
end

-- แจ้ง intent นั่งย่อ/ลุก — Server คุม WalkSpeed และหยุดวิ่งเมื่อนั่งย่อ
function MovementController:SetCrouching(crouching: boolean)
	local remote = requireRemote(crouchRemote, "MovementController.SetCrouching")
	if crouchIntent == crouching then
		return
	end
	crouchIntent = crouching
	if crouching then
		sprintIntent = false
	end
	remote:FireServer(RemoteProtocol.BuildCrouchIntent(crouching))
end

function MovementController:ToggleCrouch()
	self:SetCrouching(not crouchIntent)
end

-- แจ้ง intent หลบ/กลิ้งพร้อมทิศ enum (เฉพาะตอนอยู่บนพื้น ไม่ได้รออนุมัติ และไม่ได้กำลังหลบ)
function MovementController:RequestDodge(direction: DodgeMath.DodgeDirection)
	assert(DodgeMath.IsDirection(direction), "MovementController.RequestDodge: invalid direction")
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

	remote:FireServer(RemoteProtocol.BuildDodgeIntent(direction))
end

-- ชนิดท่า dodge ล่าสุดที่ Server อนุมัติ ("Step" | "Roll" | nil) — เผื่อระบบ animation ใช้อ้างอิง
function MovementController:GetLastDodgeStyle(): RemoteProtocol.DodgeStyle?
	return lastDodgeStyle
end

return MovementController
