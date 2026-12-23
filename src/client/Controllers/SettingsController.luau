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
local UiTheme = require(script.Parent.Parent:WaitForChild("UiTheme") :: ModuleScript)
local StatsController = require(ControllersFolder:WaitForChild("StatsController") :: ModuleScript)
local InventoryController = require(ControllersFolder:WaitForChild("InventoryController") :: ModuleScript)
local EquipmentController = require(ControllersFolder:WaitForChild("EquipmentController") :: ModuleScript)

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
	closeOnHitButton.Text = if enabled then "ใช้งาน" else "ไม่ใช้งาน"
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
	local screenGui = UiTheme.Create("ScreenGui", playerGui, {
		Name = "SettingsGui",
		ResetOnSpawn = false,
		DisplayOrder = 11,
	}) :: ScreenGui

	-- ปุ่มเปิดตั้งค่าเหนือปุ่มกระเป๋า (เว้นช่อง 8px, ซ่อนเมื่อเปิดกระเป๋าหรือตั้งค่า ไม่ทับปุ่มกระโดด/กระเป๋า)
	local toggleBtn = UiTheme.Button(screenGui, "ToggleSettingsButton", "ตั้งค่า", {
		AnchorPoint = Vector2.new(1, 0.5),
		Size = UDim2.fromOffset(118, 40),
		Position = UDim2.new(1, -14, 0.5, -48),
		BackgroundColor3 = UiTheme.PANEL_BG,
		BorderSizePixel = 1,
		BorderColor3 = UiTheme.GOLD_ACCENT,
		TextSize = 15,
	})

	local panel = UiTheme.Create("Frame", screenGui, {
		Name = "SettingsPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(300, 136),
		BackgroundColor3 = UiTheme.PANEL_BG,
		BackgroundTransparency = 0.04,
		BorderSizePixel = 1,
		BorderColor3 = UiTheme.PANEL_BORDER,
		Visible = false,
	}) :: Frame

	local headerBar = UiTheme.Create("Frame", panel, {
		Name = "HeaderBar",
		Size = UDim2.new(1, 0, 0, 40),
		Position = UDim2.fromOffset(0, 0),
		BackgroundColor3 = UiTheme.HEADER_BG,
		BorderSizePixel = 0,
	}) :: Frame

	UiTheme.Label(headerBar, "Title", "ตั้งค่า", {
		Size = UDim2.new(1, -52, 1, 0),
		Position = UDim2.fromOffset(12, 0),
		Font = Enum.Font.SourceSansBold,
		TextSize = 18,
		TextXAlignment = Enum.TextXAlignment.Left,
	})

	local closeBtn = UiTheme.Button(headerBar, "CloseButton", "X", {
		AnchorPoint = Vector2.new(1, 0.5),
		Size = UDim2.fromOffset(40, 40),
		Position = UDim2.new(1, -2, 0.5, 0),
		BackgroundColor3 = UiTheme.BUTTON_CLOSE_BG,
		BackgroundTransparency = 0.25,
		TextSize = 18,
	})

	local row = UiTheme.Create("Frame", panel, {
		Name = "CloseOnHitRow",
		Position = UDim2.fromOffset(10, 52),
		Size = UDim2.new(1, -20, 0, 72),
		BackgroundColor3 = UiTheme.SURFACE_CARD,
		BorderSizePixel = 1,
		BorderColor3 = UiTheme.PANEL_BORDER,
	}) :: Frame

	UiTheme.Label(row, "CloseOnHitLabel", "ปิดหน้าต่างเมื่อโดนโจมตี", {
		Position = UDim2.fromOffset(10, 8),
		Size = UDim2.new(1, -120, 1, -16),
		TextSize = 15,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
	})

	-- ปุ่มกว้าง 96px เพื่อให้คำว่า "ไม่ใช้งาน" ไม่ถูกตัดที่ TextSize 15
	local switchBtn = UiTheme.Button(row, "CloseOnHitToggle", "ใช้งาน", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.fromOffset(96, 40),
		BackgroundColor3 = COLOR_TOGGLE_ON,
		BorderSizePixel = 1,
		BorderColor3 = UiTheme.GOLD_ACCENT,
		TextSize = 15,
	})

	UiTheme.OnClick(connections, toggleBtn, function()
		SettingsController:Toggle()
	end)
	UiTheme.OnClick(connections, closeBtn, function()
		SettingsController:SetOpen(false)
	end)
	UiTheme.OnClick(connections, switchBtn, function()
		SettingsController:RequestToggleCloseOnHit()
	end)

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

	statsUnsub = StatsController:OnChanged(function(snapshot: RemoteProtocol.Snapshot)
		handleStatsSnapshot(snapshot)
	end)

	invOpenUnsub = InventoryController:OnOpenChanged(function(bagOpen: boolean)
		if bagOpen then
			SettingsController:SetOpen(false)
		else
			syncToggleButtonVisibility()
		end
	end)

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
