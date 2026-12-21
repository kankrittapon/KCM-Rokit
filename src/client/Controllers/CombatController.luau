--!strict
--[[
	CombatController — รับคลิกซ้ายส่ง Combat:BasicAttackIntent และแสดงตัวเลขดาเมจลอยจาก Combat:HitResult (docs/INTERFACES.md §2, §3.4)

	- Client ส่งได้แค่ { v, targetId } — ห้ามส่งดาเมจ ระยะ หรือผลคริ
	- ตัวเลขดาเมจลอยแสดงเฉพาะผลที่ Server ส่งผ่าน Combat:HitResult (ปกติ / คริ / MISS)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Balance = require(Shared:WaitForChild("Config"):WaitForChild("Balance") :: ModuleScript)
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local RemoteProtocol = require(Shared:WaitForChild("Net"):WaitForChild("RemoteProtocol") :: ModuleScript)

local MONSTERS_FOLDER_NAME = "Monsters"
local RAYCAST_DISTANCE = 200
local FLOAT_DURATION_SECONDS = 0.75
local FLOAT_RISE_STUDS = 2.5

local COLOR_NORMAL = Color3.fromRGB(255, 255, 255)
local COLOR_CRIT = Color3.fromRGB(255, 215, 40)
local COLOR_MISS = Color3.fromRGB(200, 200, 200)

local CombatController = {
	Name = "CombatController",
}

local started = false
local attackRemote: RemoteEvent? = nil
local hitResultRemote: RemoteEvent? = nil
local inputConn: RBXScriptConnection? = nil
local hitResultConn: RBXScriptConnection? = nil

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

local function resolveTargetPosition(targetId: string): Vector3?
	local monstersFolder = workspace:FindFirstChild(MONSTERS_FOLDER_NAME)
	if monstersFolder ~= nil then
		local monster = monstersFolder:FindFirstChild(targetId)
		if monster ~= nil and monster:IsA("Model") and monster.PrimaryPart ~= nil then
			return monster.PrimaryPart.Position + Vector3.new(0, monster.PrimaryPart.Size.Y * 0.5 + 1.5, 0)
		end
	end

	local userId = tonumber(targetId)
	if userId ~= nil then
		local player = Players:GetPlayerByUserId(userId)
		local char = if player ~= nil then player.Character else nil
		local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
		if root ~= nil and root:IsA("BasePart") then
			return root.Position + Vector3.new(0, 3.5, 0)
		end
	end

	return nil
end

local function spawnFloatingDamage(data: RemoteProtocol.HitResultData)
	local basePos = resolveTargetPosition(data.targetId)
	if basePos == nil then
		return
	end

	local jitterX = (math.random() - 0.5) * 1.6
	local jitterZ = (math.random() - 0.5) * 1.6
	local startPos = basePos + Vector3.new(jitterX, 0, jitterZ)

	local anchor = Instance.new("Part")
	anchor.Name = "DamageNumberAnchor"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanTouch = false
	anchor.CanQuery = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.Position = startPos
	anchor.Parent = workspace

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "DamageNumberGui"
	billboard.Size = if data.crit then UDim2.fromOffset(120, 44) else UDim2.fromOffset(100, 34)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 120
	billboard.Parent = anchor

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextScaled = true
	label.Font = Enum.Font.SourceSansBold
	label.TextStrokeTransparency = 0.25
	if data.miss then
		label.Text = "MISS"
		label.TextColor3 = COLOR_MISS
	elseif data.crit then
		label.Text = string.format("%d!", math.floor(data.damage + 0.5))
		label.TextColor3 = COLOR_CRIT
	else
		label.Text = string.format("%d", math.floor(data.damage + 0.5))
		label.TextColor3 = COLOR_NORMAL
	end
	label.Parent = billboard

	local tween = TweenService:Create(
		anchor,
		TweenInfo.new(FLOAT_DURATION_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Position = startPos + Vector3.new(0, FLOAT_RISE_STUDS, 0) }
	)
	tween:Play()

	task.delay(FLOAT_DURATION_SECONDS, function()
		if anchor.Parent ~= nil then
			anchor:Destroy()
		end
	end)
end

function CombatController:FindNearestMonsterId(): string?
	local localPlayer = Players.LocalPlayer
	local char = if localPlayer ~= nil then localPlayer.Character else nil
	local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
	local monstersFolder = workspace:FindFirstChild(MONSTERS_FOLDER_NAME)
	if root == nil or not root:IsA("BasePart") or monstersFolder == nil then
		return nil
	end

	local maxRange = Balance.Character.BASIC_ATTACK_RANGE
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
	hitResultRemote = nil
end

function CombatController:Start()
	if started then
		return
	end

	started = true
	attackRemote = Remotes.Get("BasicAttackIntent")
	hitResultRemote = Remotes.Get("HitResult")

	hitResultConn = (hitResultRemote :: RemoteEvent).OnClientEvent:Connect(function(payload: any)
		local decoded = RemoteProtocol.DecodeHitResult(payload)
		if decoded ~= nil then
			spawnFloatingDamage(decoded)
		end
	end)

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
	if hitResultConn ~= nil then
		hitResultConn:Disconnect()
		hitResultConn = nil
	end
	attackRemote = nil
	hitResultRemote = nil
end

function CombatController:RequestBasicAttack(targetId: string)
	local remote = attackRemote
	assert(remote ~= nil, "CombatController.RequestBasicAttack: controller not started")
	remote:FireServer(RemoteProtocol.BuildBasicAttackIntent(targetId))
end

return CombatController
