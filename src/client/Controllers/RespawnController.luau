--!strict
--[[
	RespawnController — หน้าต่างเลือกจุดเกิดใหม่ 3 แบบตอนตาย (docs/INTERFACES.md §2, §3.4)

	- รับ Respawn:Options จาก Server และส่งเฉพาะ Respawn:ChooseIntent ({ v, choice })
	- แสดงชื่อสถานที่ เวลานับถอยหลัง และเหตุผลเมื่อปุ่มใช้ไม่ได้
	- รองรับทั้งคอมและมือถือ ไม่ทับปุ่มกระเป๋าที่ขอบขวากลางจอ · เกิดใหม่แล้วซ่อนทันที ไม่มี GUI ซ้ำ
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local RemoteProtocol = require(Shared:WaitForChild("Net"):WaitForChild("RemoteProtocol") :: ModuleScript)

local GUI_NAME = "RespawnGui"
local COUNTDOWN_STEP_SECONDS = 0.2
local SUBMIT_COOLDOWN_SECONDS = 1 -- server อาจปฏิเสธเงียบ ๆ เช่น rate limit

local COLOR_ENABLED_BG = Color3.fromRGB(46, 86, 130)
local COLOR_ENABLED_TEXT = Color3.fromRGB(245, 248, 255)
local COLOR_DISABLED_BG = Color3.fromRGB(42, 44, 52)
local COLOR_DISABLED_TEXT = Color3.fromRGB(145, 148, 160)

local RespawnController = {
	Name = "RespawnController",
}

local started = false
local connections: { RBXScriptConnection } = {}
local guiRoot: ScreenGui? = nil
local modalFrame: Frame? = nil
local titleLabel: TextLabel? = nil
local autoLabel: TextLabel? = nil
local buttons: { [RemoteProtocol.RespawnChoice]: TextButton } = {}
local chooseRemote: RemoteEvent? = nil

local activeOptions: RemoteProtocol.RespawnOptionsData? = nil
local receivedAt = 0
local submittedUntil = 0
local loopToken = 0

local function formatDeathReason(reason: string): string
	if reason == "no_ground_position" then
		return "ไม่มีตำแหน่งยืนบนพื้นล่าสุด"
	end
	return "ไม่สามารถใช้ได้"
end

local function styleButton(button: TextButton, enabled: boolean, text: string)
	button.Text = text
	button.Active = enabled
	button.AutoButtonColor = enabled
	button.BackgroundColor3 = if enabled then COLOR_ENABLED_BG else COLOR_DISABLED_BG
	button.TextColor3 = if enabled then COLOR_ENABLED_TEXT else COLOR_DISABLED_TEXT
end

local function updateUi()
	local options = activeOptions
	if options == nil or modalFrame == nil then
		return
	end

	local elapsed = math.max(0, os.clock() - receivedAt)
	local submitted = os.clock() < submittedUntil
	local autoRem = math.max(0, math.ceil(options.autoTimeout - elapsed))
	if autoLabel ~= nil then
		autoLabel.Text = if submitted
			then "กำลังเกิดใหม่..."
			else string.format(
				"เกิดอัตโนมัติที่หมู่บ้านใน %d วิ",
				autoRem
			)
	end

	local deathBtn = buttons.DeathPoint
	if deathBtn ~= nil then
		local rem = math.max(0, math.ceil(options.deathPointWait - elapsed))
		local heading = "เกิดจุดที่ตาย"
		local detail = "พร้อมใช้งาน"
		if options.reviveItemRequired > 0 then
			detail = string.format(
				"ใช้%s %d (มี %d) · ได้ EXP คืน",
				options.reviveItemName,
				options.reviveItemRequired,
				options.reviveItemOwned
			)
		end
		if not options.deathPointAvailable then
			if options.deathPointReason == "no_revive_item" then
				heading ..= " · หินไม่พอในกระเป๋าส่วนตัว"
			else
				detail = formatDeathReason(options.deathPointReason)
			end
		elseif submitted then
			heading ..= " · กำลังดำเนินการ..."
		elseif rem > 0 then
			heading ..= string.format(" · รออีก %d วิ", rem)
		end
		styleButton(deathBtn, options.deathPointAvailable and not submitted and rem == 0, heading .. "\n" .. detail)
	end

	local safeBtn = buttons.SafeZone
	if safeBtn ~= nil then
		local rem = math.max(0, math.ceil(options.safeZoneWait - elapsed))
		if submitted then
			styleButton(
				safeBtn,
				false,
				string.format(
					"เขตปลอดภัย: %s\n(กำลังดำเนินการ...)",
					options.safeZoneName
				)
			)
		elseif rem > 0 then
			styleButton(
				safeBtn,
				false,
				string.format(
					"เขตปลอดภัย: %s\n(รออีก %d วิ)",
					options.safeZoneName,
					rem
				)
			)
		else
			styleButton(
				safeBtn,
				true,
				string.format(
					"เขตปลอดภัย: %s\n(พร้อมใช้งาน)",
					options.safeZoneName
				)
			)
		end
	end

	local villageBtn = buttons.Village
	if villageBtn ~= nil then
		local rem = math.max(0, math.ceil(options.villageWait - elapsed))
		if submitted then
			styleButton(
				villageBtn,
				false,
				string.format(
					"หมู่บ้าน: %s\n(กำลังดำเนินการ...)",
					options.villageName
				)
			)
		elseif rem > 0 then
			styleButton(
				villageBtn,
				false,
				string.format("หมู่บ้าน: %s\n(รออีก %d วิ)", options.villageName, rem)
			)
		else
			styleButton(
				villageBtn,
				true,
				string.format("หมู่บ้าน: %s\n(พร้อมใช้งาน)", options.villageName)
			)
		end
	end
end

local function hideModal()
	loopToken += 1
	activeOptions = nil
	submittedUntil = 0
	if modalFrame ~= nil then
		modalFrame.Visible = false
	end
end

local function sendChoice(choice: RemoteProtocol.RespawnChoice)
	local options = activeOptions
	if options == nil or os.clock() < submittedUntil or chooseRemote == nil then
		return
	end

	local elapsed = math.max(0, os.clock() - receivedAt)
	if choice == "DeathPoint" then
		if not options.deathPointAvailable or elapsed < options.deathPointWait then
			return
		end
	elseif choice == "SafeZone" then
		if elapsed < options.safeZoneWait then
			return
		end
	elseif choice == "Village" then
		if elapsed < options.villageWait then
			return
		end
	end

	submittedUntil = os.clock() + SUBMIT_COOLDOWN_SECONDS
	updateUi()
	chooseRemote:FireServer(RemoteProtocol.BuildRespawnChooseIntent(choice))
end

local function showModal(options: RemoteProtocol.RespawnOptionsData)
	activeOptions = options
	receivedAt = os.clock()
	submittedUntil = 0

	if titleLabel ~= nil then
		titleLabel.Text = if options.reviveItemRequired > 0
			then string.format("คุณเสียชีวิต · เสีย EXP %d", options.expLost)
			else "คุณเสียชีวิต — เลือกจุดเกิดใหม่"
	end

	if modalFrame ~= nil then
		modalFrame.Visible = true
	end
	updateUi()

	loopToken += 1
	local token = loopToken
	task.spawn(function()
		while started and loopToken == token and activeOptions ~= nil do
			updateUi()
			task.wait(COUNTDOWN_STEP_SECONDS)
		end
	end)
end

local function createChoiceButton(
	parent: Instance,
	name: string,
	layoutOrder: number,
	choice: RemoteProtocol.RespawnChoice
): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.LayoutOrder = layoutOrder
	btn.Size = UDim2.new(1, 0, 0, 48)
	btn.BorderSizePixel = 0
	btn.Font = Enum.Font.SourceSansBold
	btn.TextSize = 16
	btn.TextWrapped = true
	if choice == "DeathPoint" then
		btn.TextScaled = true
		local limit = Instance.new("UITextSizeConstraint")
		limit.MaxTextSize = 16
		limit.Parent = btn
	end
	btn.BackgroundColor3 = COLOR_DISABLED_BG
	btn.TextColor3 = COLOR_DISABLED_TEXT
	btn.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = btn

	table.insert(
		connections,
		btn.Activated:Connect(function()
			sendChoice(choice)
		end)
	)
	return btn
end

local function buildGui()
	local localPlayer = Players.LocalPlayer
	if localPlayer == nil then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui", 10)
	if playerGui == nil then
		return
	end

	local existing = playerGui:FindFirstChild(GUI_NAME)
	if existing ~= nil then
		existing:Destroy()
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = GUI_NAME
	screenGui.ResetOnSpawn = false
	screenGui.DisplayOrder = 20
	screenGui.Parent = playerGui

	-- วางกลางจอ สูงตามเนื้อหา (~246px) ให้พอดีจอมือถือแนวนอน 844x390 และไม่ทับปุ่มกระเป๋าที่ขอบขวากลางจอ
	local panel = Instance.new("Frame")
	panel.Name = "RespawnPanel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromScale(0.88, 0)
	panel.AutomaticSize = Enum.AutomaticSize.Y
	panel.BackgroundColor3 = Color3.fromRGB(20, 22, 30)
	panel.BackgroundTransparency = 0.06
	panel.BorderSizePixel = 0
	panel.Visible = false
	panel.Parent = screenGui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = panel

	local constraint = Instance.new("UISizeConstraint")
	constraint.MaxSize = Vector2.new(380, 360)
	constraint.MinSize = Vector2.new(250, 0)
	constraint.Parent = panel

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 12)
	padding.PaddingBottom = UDim.new(0, 12)
	padding.PaddingLeft = UDim.new(0, 14)
	padding.PaddingRight = UDim.new(0, 14)
	padding.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Parent = panel

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.LayoutOrder = 1
	title.Size = UDim2.new(1, 0, 0, 26)
	title.BackgroundTransparency = 1
	title.TextColor3 = Color3.fromRGB(245, 110, 110)
	title.Font = Enum.Font.SourceSansBold
	title.TextSize = 21
	title.Text = ""
	title.Parent = panel

	local autoText = Instance.new("TextLabel")
	autoText.Name = "AutoCountdown"
	autoText.LayoutOrder = 2
	autoText.Size = UDim2.new(1, 0, 0, 20)
	autoText.BackgroundTransparency = 1
	autoText.TextColor3 = Color3.fromRGB(205, 210, 222)
	autoText.Font = Enum.Font.SourceSans
	autoText.TextSize = 15
	autoText.Text = ""
	autoText.Parent = panel

	buttons.DeathPoint = createChoiceButton(panel, "DeathPointButton", 3, "DeathPoint")
	buttons.SafeZone = createChoiceButton(panel, "SafeZoneButton", 4, "SafeZone")
	buttons.Village = createChoiceButton(panel, "VillageButton", 5, "Village")

	guiRoot = screenGui
	modalFrame = panel
	titleLabel = title
	autoLabel = autoText
end

function RespawnController:Init()
	started = false
	activeOptions = nil
	submittedUntil = 0
	loopToken = 0
end

function RespawnController:Start()
	if started then
		return
	end
	started = true

	buildGui()

	chooseRemote = Remotes.Get("RespawnChooseIntent")
	local optionsRemote = Remotes.Get("RespawnOptions")
	table.insert(
		connections,
		optionsRemote.OnClientEvent:Connect(function(payload: any)
			local decoded = RemoteProtocol.DecodeRespawnOptions(payload)
			if decoded ~= nil then
				showModal(decoded)
			end
		end)
	)

	local localPlayer = Players.LocalPlayer
	if localPlayer ~= nil then
		table.insert(
			connections,
			localPlayer.CharacterAdded:Connect(function()
				hideModal()
			end)
		)
	end
end

function RespawnController:Stop()
	started = false
	hideModal()
	for _, conn in connections do
		conn:Disconnect()
	end
	table.clear(connections)
	table.clear(buttons)
	if guiRoot ~= nil then
		guiRoot:Destroy()
		guiRoot = nil
	end
	modalFrame = nil
	titleLabel = nil
	autoLabel = nil
	chooseRemote = nil
end

function RespawnController:IsVisible(): boolean
	return modalFrame ~= nil and modalFrame.Visible
end

return RespawnController
