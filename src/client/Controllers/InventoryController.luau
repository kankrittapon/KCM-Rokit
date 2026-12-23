--!strict
--[[
	InventoryController — แสดงกระเป๋าตัวละคร (กด I หรือแตะปุ่มบนจอ) และแจ้งเตือนผลดรอป (docs/INTERFACES.md §2, §3.4)

	- รับ Inventory:Snapshot และ Loot:Notice จาก Server เท่านั้น (ไม่มี Remote C→S ในรอบนี้)
	- อ่านได้ทั้งจอคอมและมือถือ (มีปุ่มเปิดบนจอ + UISizeConstraint) — ไม่ทำ drag/drop
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ItemsConfig = require(Shared:WaitForChild("Config"):WaitForChild("Items") :: ModuleScript)
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local RemoteProtocol = require(Shared:WaitForChild("Net"):WaitForChild("RemoteProtocol") :: ModuleScript)

local TOGGLE_ACTION_NAME = "InventoryToggle"
local TOGGLE_KEY = Enum.KeyCode.I
local TOGGLE_ACTION_PRIORITY = Enum.ContextActionPriority.High.Value
local TOAST_DURATION_SECONDS = 3.0

local InventoryController = {
	Name = "InventoryController",
}

local started = false
local latestSnapshot: RemoteProtocol.InventorySnapshotData? = nil
local connections: { RBXScriptConnection } = {}
local guiRoot: ScreenGui? = nil
local panelFrame: Frame? = nil
local summaryLabel: TextLabel? = nil
local listFrame: ScrollingFrame? = nil
local toastLabel: TextLabel? = nil
local toastToken = 0

local function getItemDisplayName(itemId: string): string
	local def = ItemsConfig.DEFINITIONS[itemId]
	if def ~= nil then
		return def.name
	end
	return itemId
end

local function getItemWeight(itemId: string, count: number): number
	local def = ItemsConfig.DEFINITIONS[itemId]
	if def == nil then
		return 0
	end
	return def.weight * count
end

local function formatLootNotice(notice: RemoteProtocol.LootNoticeData): (string, boolean)
	local parts: { string } = {}
	local hasRejected = #notice.rejected > 0

	for _, entry in notice.granted do
		table.insert(parts, string.format("+ %s x%d", getItemDisplayName(entry.itemId), entry.count))
	end
	for _, entry in notice.rejected do
		local reasonText = if entry.reason == "overweight"
			then "น้ำหนักเกิน"
			else "ช่องเต็ม"
		table.insert(
			parts,
			string.format(
				"กระเป๋าเต็ม (%s): %s x%d",
				reasonText,
				getItemDisplayName(entry.itemId),
				entry.count
			)
		)
	end

	return table.concat(parts, " · "), hasRejected
end

local function showToast(text: string, isWarning: boolean)
	if toastLabel == nil or #text == 0 then
		return
	end
	toastToken += 1
	local token = toastToken
	toastLabel.Text = text
	toastLabel.TextColor3 = if isWarning then Color3.fromRGB(255, 165, 90) else Color3.fromRGB(165, 245, 185)
	toastLabel.Visible = true

	task.delay(TOAST_DURATION_SECONDS, function()
		if toastToken == token and toastLabel ~= nil then
			toastLabel.Visible = false
		end
	end)
end

local function renderInventory()
	if summaryLabel == nil or listFrame == nil then
		return
	end

	for _, child in listFrame:GetChildren() do
		if child:IsA("TextLabel") then
			child:Destroy()
		end
	end

	local snap = latestSnapshot
	if snap == nil then
		summaryLabel.Text = "กำลังโหลดกระเป๋า..."
		return
	end

	summaryLabel.Text = string.format(
		"ช่อง: %d/%d  |  น้ำหนัก: %d/%d LT",
		snap.usedSlots,
		snap.maxSlots,
		math.floor(snap.usedWeight + 0.5),
		math.floor(snap.maxWeight + 0.5)
	)

	if #snap.items == 0 then
		local emptyRow = Instance.new("TextLabel")
		emptyRow.Name = "EmptyRow"
		emptyRow.Size = UDim2.new(1, -8, 0, 32)
		emptyRow.BackgroundTransparency = 1
		emptyRow.TextColor3 = Color3.fromRGB(185, 185, 195)
		emptyRow.Font = Enum.Font.SourceSans
		emptyRow.TextSize = 18
		emptyRow.Text = "ยังไม่มีไอเทมในกระเป๋า"
		emptyRow.Parent = listFrame
		return
	end

	for index, item in ipairs(snap.items) do
		local row = Instance.new("TextLabel")
		row.Name = "ItemRow_" .. tostring(index)
		row.LayoutOrder = index
		row.Size = UDim2.new(1, -8, 0, 34)
		row.BackgroundColor3 = Color3.fromRGB(36, 39, 48)
		row.BackgroundTransparency = 0.2
		row.BorderSizePixel = 0
		row.TextColor3 = Color3.fromRGB(240, 242, 248)
		row.Font = Enum.Font.SourceSansSemibold
		row.TextSize = 17
		row.TextXAlignment = Enum.TextXAlignment.Left
		row.Text = string.format(
			"  %s  x%d  (%d LT)",
			getItemDisplayName(item.itemId),
			item.count,
			getItemWeight(item.itemId, item.count)
		)
		row.Parent = listFrame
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

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "InventoryGui"
	screenGui.ResetOnSpawn = false
	screenGui.Parent = playerGui

	-- ปุ่มเปิด/ปิดกระเป๋าบนจอ (ขอบขวาช่วงกลางจอ เหนือปุ่มกระโดดมือถือ ไม่ทับรายชื่อผู้เล่น)
	local toggleBtn = Instance.new("TextButton")
	toggleBtn.Name = "ToggleInventoryButton"
	toggleBtn.AnchorPoint = Vector2.new(1, 0.5)
	toggleBtn.Size = UDim2.fromOffset(118, 40)
	toggleBtn.Position = UDim2.new(1, -14, 0.5, 0)
	toggleBtn.BackgroundColor3 = Color3.fromRGB(30, 34, 44)
	toggleBtn.TextColor3 = Color3.fromRGB(245, 245, 250)
	toggleBtn.Font = Enum.Font.SourceSansBold
	toggleBtn.TextSize = 17
	toggleBtn.Text = "กระเป๋า [I]"
	toggleBtn.Parent = screenGui

	-- หน้าต่างกระเป๋าแบบเรียบ (Responsive ทั้งมือถือและคอม)
	local panel = Instance.new("Frame")
	panel.Name = "InventoryPanel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromScale(0.86, 0.72)
	panel.BackgroundColor3 = Color3.fromRGB(22, 24, 32)
	panel.BackgroundTransparency = 0.08
	panel.BorderSizePixel = 0
	panel.Visible = false
	panel.Parent = screenGui

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MaxSize = Vector2.new(420, 440)
	sizeConstraint.MinSize = Vector2.new(260, 260)
	sizeConstraint.Parent = panel

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Size = UDim2.new(1, -44, 0, 36)
	title.Position = UDim2.fromOffset(12, 6)
	title.BackgroundTransparency = 1
	title.TextColor3 = Color3.fromRGB(250, 232, 180)
	title.Font = Enum.Font.SourceSansBold
	title.TextSize = 21
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = "กระเป๋าตัวละคร"
	title.Parent = panel

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.Size = UDim2.fromOffset(32, 32)
	closeBtn.Position = UDim2.new(1, -38, 0, 8)
	closeBtn.BackgroundColor3 = Color3.fromRGB(60, 36, 40)
	closeBtn.TextColor3 = Color3.fromRGB(255, 230, 230)
	closeBtn.Font = Enum.Font.SourceSansBold
	closeBtn.TextSize = 18
	closeBtn.Text = "X"
	closeBtn.Parent = panel

	local summary = Instance.new("TextLabel")
	summary.Name = "Summary"
	summary.Size = UDim2.new(1, -24, 0, 26)
	summary.Position = UDim2.fromOffset(12, 44)
	summary.BackgroundTransparency = 1
	summary.TextColor3 = Color3.fromRGB(205, 212, 226)
	summary.Font = Enum.Font.SourceSansSemibold
	summary.TextSize = 16
	summary.TextXAlignment = Enum.TextXAlignment.Left
	summary.Text = "ช่อง: 0/50  |  น้ำหนัก: 0/515 LT"
	summary.Parent = panel

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "ItemList"
	scroll.Size = UDim2.new(1, -24, 1, -84)
	scroll.Position = UDim2.fromOffset(12, 74)
	scroll.BackgroundColor3 = Color3.fromRGB(16, 18, 24)
	scroll.BackgroundTransparency = 0.25
	scroll.BorderSizePixel = 0
	scroll.CanvasSize = UDim2.fromScale(0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 4)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll

	local toast = Instance.new("TextLabel")
	toast.Name = "LootToast"
	toast.AnchorPoint = Vector2.new(0.5, 0)
	toast.Position = UDim2.new(0.5, 0, 0, 14)
	toast.Size = UDim2.fromScale(0.85, 0)
	toast.AutomaticSize = Enum.AutomaticSize.Y
	toast.BackgroundColor3 = Color3.fromRGB(18, 20, 28)
	toast.BackgroundTransparency = 0.2
	toast.BorderSizePixel = 0
	toast.TextColor3 = Color3.fromRGB(165, 245, 185)
	toast.Font = Enum.Font.SourceSansBold
	toast.TextSize = 17
	toast.TextScaled = false
	toast.TextWrapped = true
	toast.Visible = false
	toast.Parent = screenGui

	local toastPadding = Instance.new("UIPadding")
	toastPadding.PaddingTop = UDim.new(0, 8)
	toastPadding.PaddingBottom = UDim.new(0, 8)
	toastPadding.PaddingLeft = UDim.new(0, 12)
	toastPadding.PaddingRight = UDim.new(0, 12)
	toastPadding.Parent = toast

	local toastConstraint = Instance.new("UISizeConstraint")
	toastConstraint.MaxSize = Vector2.new(460, 140)
	toastConstraint.MinSize = Vector2.new(0, 34)
	toastConstraint.Parent = toast

	table.insert(
		connections,
		toggleBtn.Activated:Connect(function()
			InventoryController:Toggle()
		end)
	)
	table.insert(
		connections,
		closeBtn.Activated:Connect(function()
			InventoryController:SetOpen(false)
		end)
	)

	guiRoot = screenGui
	panelFrame = panel
	summaryLabel = summary
	listFrame = scroll
	toastLabel = toast
end

function InventoryController:Init()
	started = false
	latestSnapshot = nil
	toastToken = 0
end

function InventoryController:Start()
	if started then
		return
	end
	started = true

	buildGui()

	local snapshotRemote = Remotes.Get("InventorySnapshot")
	table.insert(
		connections,
		snapshotRemote.OnClientEvent:Connect(function(payload: any)
			local decoded = RemoteProtocol.DecodeInventorySnapshot(payload)
			if decoded ~= nil then
				latestSnapshot = decoded
				renderInventory()
			end
		end)
	)

	local lootRemote = Remotes.Get("LootNotice")
	table.insert(
		connections,
		lootRemote.OnClientEvent:Connect(function(payload: any)
			local decoded = RemoteProtocol.DecodeLootNotice(payload)
			if decoded ~= nil then
				local message, isWarn = formatLootNotice(decoded)
				showToast(message, isWarn)
			end
		end)
	)

	ContextActionService:BindActionAtPriority(
		TOGGLE_ACTION_NAME,
		function(
			_actionName: string,
			inputState: Enum.UserInputState,
			_inputObject: InputObject
		): Enum.ContextActionResult
			if UserInputService:GetFocusedTextBox() ~= nil then
				return Enum.ContextActionResult.Pass
			end
			if inputState == Enum.UserInputState.Begin then
				self:Toggle()
				return Enum.ContextActionResult.Sink
			end
			if inputState == Enum.UserInputState.End then
				return Enum.ContextActionResult.Sink
			end
			return Enum.ContextActionResult.Pass
		end,
		false,
		TOGGLE_ACTION_PRIORITY,
		TOGGLE_KEY
	)

	renderInventory()
end

function InventoryController:Stop()
	started = false
	toastToken += 1
	ContextActionService:UnbindAction(TOGGLE_ACTION_NAME)
	for _, conn in connections do
		conn:Disconnect()
	end
	table.clear(connections)
	if guiRoot ~= nil then
		guiRoot:Destroy()
		guiRoot = nil
	end
	panelFrame = nil
	summaryLabel = nil
	listFrame = nil
	toastLabel = nil
	latestSnapshot = nil
end

function InventoryController:SetOpen(isOpen: boolean)
	if panelFrame ~= nil then
		panelFrame.Visible = isOpen
		if isOpen then
			renderInventory()
		end
	end
end

function InventoryController:Toggle()
	if panelFrame ~= nil then
		self:SetOpen(not panelFrame.Visible)
	end
end

function InventoryController:GetSnapshot(): RemoteProtocol.InventorySnapshotData?
	return latestSnapshot
end

return InventoryController
