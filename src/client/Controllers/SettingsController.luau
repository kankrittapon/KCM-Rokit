--!strict
--[[
	SettingsController — หน้าต่างตั้งค่าขนาดเล็ก + ปิดหน้าต่างอัตโนมัติเมื่อตายหรือโดนโจมตี (docs/INTERFACES.md §2, §3.4)

	- ปุ่ม "ตั้งค่า" วางเหนือปุ่มกระเป๋า (เว้นระยะ 8px, ซ่อนเมื่อเปิดกระเป๋าหรือตั้งค่า ไม่ทับปุ่มกระเป๋า/กระโดด/หน้าต่างอื่น)
	- หน้าต่าง "ตั้งค่า" มีสวิตช์เดียว: "ปิดหน้าต่างเมื่อโดนโจมตี" ส่ง Settings:CloseOnHitIntent และอ่านค่าจริงจาก Attribute "CloseOnHit"
	- ตาย (currentHp <= 0): ปิดทุกหน้าต่าง (กระเป๋า อุปกรณ์ ช่องเจ็ม ตั้งค่า) เสมอ ไม่ขึ้นกับการตั้งค่า
	- โดนโจมตี (currentHp ลดลงโดย maxHp ไม่เปลี่ยน, ไม่นับครั้งแรก/หลังเกิดใหม่/MISS/ฮีล): ปิดทุกหน้าต่างเมื่อเปิดโหมดไว้
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local RemoteProtocol = require(Shared:WaitForChild("Net"):WaitForChild("RemoteProtocol") :: ModuleScript)

local ControllersFolder = script.Parent :: Instance
local StatsController = require(ControllersFolder:WaitForChild("StatsController") :: ModuleScript)
local InventoryController = require(ControllersFolder:WaitForChild("InventoryController") :: ModuleScript)
local EquipmentController = require(ControllersFolder:WaitForChild("EquipmentController") :: ModuleScript)

local COLOR_PANEL_BG = Color3.fromRGB(20, 21, 24)
local COLOR_PANEL_BORDER = Color3.fromRGB(78, 68, 48)
local COLOR_HEADER_BG = Color3.fromRGB(98, 82, 52)
local COLOR_GOLD_ACCENT = Color3.fromRGB(218, 186, 114)
local COLOR_TEXT_PRIMARY = Color3.fromRGB(244, 238, 222)
local COLOR_SURFACE_CARD = Color3.fromRGB(26, 27, 32)
local COLOR_TOGGLE_ON = Color3.fromRGB(64, 112, 68)
local COLOR_TOGGLE_OFF = Color3.fromRGB(66, 66, 72)

local SettingsController = {
	Name = "SettingsController",
}

local started = false
local isOpen = false
local lastHp: number? = nil
local lastMaxHp: number? = nil
local wasDead = false

local connections: { RBXScriptConnection } = {}
local statsUnsub: (() -> ())? = nil
local invOpenUnsub: (() -> ())? = nil

local guiRoot: ScreenGui? = nil
local toggleButton: TextButton? = nil
local panelFrame: Frame? = nil
local closeOnHitButton: TextButton? = nil

-- ตัดสินใจปิดหน้าต่างจาก HP ล่าสุดแบบบริสุทธิ์ (ตายปิดเสมอ; โดนตีปิดเฉพาะเมื่อเปิดโหมดและ maxHp เท่าเดิม)
function SettingsController.ShouldCloseOnStatsUpdate(
	prevHp: number?,
	prevMaxHp: number?,
	prevWasDead: boolean,
	nextHp: number,
	nextMaxHp: number,
	closeOnHitEnabled: boolean
): (boolean, boolean)
	if nextHp <= 0 then
		return true, true
	end
	if prevHp == nil or prevWasDead then
		return false, false
	end
	if nextHp < prevHp and nextMaxHp == prevMaxHp then
		return closeOnHitEnabled, false
	end
	return false, false
end

local function readCloseOnHitEnabled(): boolean
	local localPlayer = Players.LocalPlayer
	if localPlayer == nil then
		return true
	end
	local attr = localPlayer:GetAttribute("CloseOnHit")
	if type(attr) == "boolean" then
		return attr
	end
	return true
end

local function syncToggleButtonVisibility()
	if toggleButton ~= nil then
		toggleButton.Visible = (not isOpen) and (not InventoryController:IsOpen())
	end
end

local function renderCloseOnHitSwitch()
	if closeOnHitButton == nil then
		return
	end
	local enabled = readCloseOnHitEnabled()
	closeOnHitButton.Text = if enabled then "เปิด" else "ปิด"
	closeOnHitButton.BackgroundColor3 = if enabled then COLOR_TOGGLE_ON else COLOR_TOGGLE_OFF
end

local function closeAllWindows()
	InventoryController:SetOpen(false)
	EquipmentController:SetWindow(nil)
	SettingsController:SetOpen(false)
end

local function handleStatsSnapshot(snapshot: RemoteProtocol.Snapshot)
	local shouldClose, nextWasDead = SettingsController.ShouldCloseOnStatsUpdate(
		lastHp,
		lastMaxHp,
		wasDead,
		snapshot.currentHp,
		snapshot.maxHp,
		readCloseOnHitEnabled()
	)
	lastHp = snapshot.currentHp
	lastMaxHp = snapshot.maxHp
	wasDead = nextWasDead
	if shouldClose then
		closeAllWindows()
	end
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

	-- DisplayOrder = 11: อยู่เหนือกระเป๋า/อุปกรณ์/เจ็ม แต่ต่ำกว่าหน้าต่างเกิดใหม่ (20)
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "SettingsGui"
	screenGui.ResetOnSpawn = false
	screenGui.DisplayOrder = 11
	screenGui.Parent = playerGui

	-- ปุ่มเปิดตั้งค่าเหนือปุ่มกระเป๋า (เว้นช่อง 8px, ซ่อนเมื่อเปิดกระเป๋าหรือตั้งค่า ไม่ทับปุ่มกระโดด/กระเป๋า)
	local toggleBtn = Instance.new("TextButton")
	toggleBtn.Name = "ToggleSettingsButton"
	toggleBtn.AnchorPoint = Vector2.new(1, 0.5)
	toggleBtn.Size = UDim2.fromOffset(118, 40)
	toggleBtn.Position = UDim2.new(1, -14, 0.5, -48)
	toggleBtn.BackgroundColor3 = COLOR_PANEL_BG
	toggleBtn.BorderSizePixel = 1
	toggleBtn.BorderColor3 = COLOR_GOLD_ACCENT
	toggleBtn.TextColor3 = COLOR_TEXT_PRIMARY
	toggleBtn.Font = Enum.Font.SourceSansBold
	toggleBtn.TextSize = 15
	toggleBtn.Text = "ตั้งค่า"
	toggleBtn.Parent = screenGui

	local panel = Instance.new("Frame")
	panel.Name = "SettingsPanel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromOffset(300, 136)
	panel.BackgroundColor3 = COLOR_PANEL_BG
	panel.BackgroundTransparency = 0.04
	panel.BorderSizePixel = 1
	panel.BorderColor3 = COLOR_PANEL_BORDER
	panel.Visible = false
	panel.Parent = screenGui

	local headerBar = Instance.new("Frame")
	headerBar.Name = "HeaderBar"
	headerBar.Size = UDim2.new(1, 0, 0, 40)
	headerBar.Position = UDim2.fromOffset(0, 0)
	headerBar.BackgroundColor3 = COLOR_HEADER_BG
	headerBar.BorderSizePixel = 0
	headerBar.Parent = panel

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Size = UDim2.new(1, -52, 1, 0)
	title.Position = UDim2.fromOffset(12, 0)
	title.BackgroundTransparency = 1
	title.TextColor3 = COLOR_TEXT_PRIMARY
	title.Font = Enum.Font.SourceSansBold
	title.TextSize = 18
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = "ตั้งค่า"
	title.Parent = headerBar

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.AnchorPoint = Vector2.new(1, 0.5)
	closeBtn.Size = UDim2.fromOffset(40, 40)
	closeBtn.Position = UDim2.new(1, -2, 0.5, 0)
	closeBtn.BackgroundColor3 = Color3.fromRGB(72, 54, 38)
	closeBtn.BackgroundTransparency = 0.25
	closeBtn.BorderSizePixel = 0
	closeBtn.TextColor3 = COLOR_TEXT_PRIMARY
	closeBtn.Font = Enum.Font.SourceSansBold
	closeBtn.TextSize = 18
	closeBtn.Text = "X"
	closeBtn.Parent = headerBar

	local row = Instance.new("Frame")
	row.Name = "CloseOnHitRow"
	row.Position = UDim2.fromOffset(10, 52)
	row.Size = UDim2.new(1, -20, 0, 72)
	row.BackgroundColor3 = COLOR_SURFACE_CARD
	row.BorderSizePixel = 1
	row.BorderColor3 = COLOR_PANEL_BORDER
	row.Parent = panel

	local rowLabel = Instance.new("TextLabel")
	rowLabel.Name = "CloseOnHitLabel"
	rowLabel.Position = UDim2.fromOffset(10, 8)
	rowLabel.Size = UDim2.new(1, -96, 1, -16)
	rowLabel.BackgroundTransparency = 1
	rowLabel.TextColor3 = COLOR_TEXT_PRIMARY
	rowLabel.Font = Enum.Font.SourceSansSemibold
	rowLabel.TextSize = 15
	rowLabel.TextWrapped = true
	rowLabel.TextXAlignment = Enum.TextXAlignment.Left
	rowLabel.Text = "ปิดหน้าต่างเมื่อโดนโจมตี"
	rowLabel.Parent = row

	local switchBtn = Instance.new("TextButton")
	switchBtn.Name = "CloseOnHitToggle"
	switchBtn.AnchorPoint = Vector2.new(1, 0.5)
	switchBtn.Position = UDim2.new(1, -10, 0.5, 0)
	switchBtn.Size = UDim2.fromOffset(72, 40)
	switchBtn.BackgroundColor3 = COLOR_TOGGLE_ON
	switchBtn.BorderSizePixel = 1
	switchBtn.BorderColor3 = COLOR_GOLD_ACCENT
	switchBtn.TextColor3 = COLOR_TEXT_PRIMARY
	switchBtn.Font = Enum.Font.SourceSansBold
	switchBtn.TextSize = 15
	switchBtn.Text = "เปิด"
	switchBtn.Parent = row

	table.insert(
		connections,
		toggleBtn.Activated:Connect(function()
			SettingsController:Toggle()
		end)
	)
	table.insert(
		connections,
		closeBtn.Activated:Connect(function()
			SettingsController:SetOpen(false)
		end)
	)
	table.insert(
		connections,
		switchBtn.Activated:Connect(function()
			SettingsController:RequestToggleCloseOnHit()
		end)
	)

	guiRoot = screenGui
	toggleButton = toggleBtn
	panelFrame = panel
	closeOnHitButton = switchBtn
end

function SettingsController:Init()
	started = false
	isOpen = false
	lastHp = nil
	lastMaxHp = nil
	wasDead = false
end

function SettingsController:Start()
	if started then
		return
	end
	started = true

	buildGui()

	local initialStats = StatsController:GetSnapshot()
	if initialStats ~= nil then
		lastHp = initialStats.currentHp
		lastMaxHp = initialStats.maxHp
		wasDead = initialStats.currentHp <= 0
	end

	if type((StatsController :: any).OnChanged) == "function" then
		statsUnsub = StatsController:OnChanged(function(snapshot: RemoteProtocol.Snapshot)
			handleStatsSnapshot(snapshot)
		end)
	end

	if type((InventoryController :: any).OnOpenChanged) == "function" then
		invOpenUnsub = InventoryController:OnOpenChanged(function(bagOpen: boolean)
			if bagOpen then
				SettingsController:SetOpen(false)
			else
				syncToggleButtonVisibility()
			end
		end)
	end

	local localPlayer = Players.LocalPlayer
	if localPlayer ~= nil then
		table.insert(
			connections,
			localPlayer:GetAttributeChangedSignal("CloseOnHit"):Connect(function()
				renderCloseOnHitSwitch()
			end)
		)
	end

	renderCloseOnHitSwitch()
	syncToggleButtonVisibility()
end

function SettingsController:Stop()
	started = false
	isOpen = false
	lastHp = nil
	lastMaxHp = nil
	wasDead = false

	if statsUnsub ~= nil then
		statsUnsub()
		statsUnsub = nil
	end
	if invOpenUnsub ~= nil then
		invOpenUnsub()
		invOpenUnsub = nil
	end
	for _, conn in connections do
		conn:Disconnect()
	end
	table.clear(connections)

	if guiRoot ~= nil then
		guiRoot:Destroy()
		guiRoot = nil
	end
	toggleButton = nil
	panelFrame = nil
	closeOnHitButton = nil
end

function SettingsController:SetOpen(open: boolean)
	isOpen = open
	if panelFrame ~= nil then
		panelFrame.Visible = open
	end
	if open then
		renderCloseOnHitSwitch()
	end
	syncToggleButtonVisibility()
end

function SettingsController:Toggle()
	self:SetOpen(not isOpen)
end

function SettingsController:IsOpen(): boolean
	return isOpen
end

function SettingsController:IsCloseOnHitEnabled(): boolean
	return readCloseOnHitEnabled()
end

function SettingsController:RequestToggleCloseOnHit()
	local nextValue = not readCloseOnHitEnabled()
	local remote = Remotes.Get("CloseOnHitIntent")
	remote:FireServer(RemoteProtocol.BuildCloseOnHitIntent(nextValue))
end

return SettingsController
