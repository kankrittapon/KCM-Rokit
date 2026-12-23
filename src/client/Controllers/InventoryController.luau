--!strict
--[[
	InventoryController — กระเป๋า 3 แท็บแบบตาราง MMORPG + ย้าย/ทิ้งทั้งกอง + เงิน (docs/INTERFACES.md §2, §3.4)

	- กด I (ContextActionService priority สูงกว่ากล้อง) หรือแตะปุ่มบนจอเพื่อเปิด/ปิด
	- แสดง 3 แท็บ: ไอเทมส่วนตัว | ไอเทมตีบวก | ไอเทมแฟมิลี่ พร้อมช่องว่าง แถบน้ำหนัก และเงิน (Gold)
	- ใช้ pool ช่องซ้ำเมื่อ snapshot ใหม่มา ไม่สร้าง UI ใหม่ทั้งหมด และจำแท็บ/ช่องที่เลือกไว้
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ItemsConfig = require(Shared:WaitForChild("Config"):WaitForChild("Items") :: ModuleScript)
local InventoryModel = require(Shared:WaitForChild("Util"):WaitForChild("InventoryModel") :: ModuleScript)
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local RemoteProtocol = require(Shared:WaitForChild("Net"):WaitForChild("RemoteProtocol") :: ModuleScript)

local TOGGLE_ACTION_NAME = "InventoryToggle"
local TOGGLE_KEY = Enum.KeyCode.I
local TOGGLE_ACTION_PRIORITY = Enum.ContextActionPriority.High.Value
local TOAST_DURATION_SECONDS = 3.0
local MIN_ENCHANT_DISPLAY_SLOTS = 15
local COMPACT_HEIGHT_THRESHOLD = 450

local TAB_ORDER: { RemoteProtocol.BagName } = { "personal", "enchant", "family" }
local TAB_LABELS: { [RemoteProtocol.BagName]: string } = {
	personal = "ไอเทมส่วนตัว",
	enchant = "ไอเทมตีบวก",
	family = "ไอเทมแฟมิลี่",
}
local RARITY_LABELS: { [string]: string } = {
	Common = "ทั่วไป",
	Rare = "หายาก",
	MiniBoss = "มินิบอส",
}
local RARITY_COLORS: { [string]: Color3 } = {
	Common = Color3.fromRGB(130, 140, 155),
	Rare = Color3.fromRGB(90, 165, 255),
	MiniBoss = Color3.fromRGB(245, 195, 70),
}
local ACTION_ERROR_LABELS: { [string]: string } = {
	inventory_full = "กระเป๋าปลายทางช่องเต็ม",
	overweight = "กระเป๋าปลายทางน้ำหนักเกิน",
	dead = "ไม่สามารถจัดการกระเป๋าได้ขณะตาย",
	bag_not_allowed = "ไม่สามารถย้ายเข้า/ออกกระเป๋าตีบวกได้",
	same_bag = "กระเป๋าต้นทางและปลายทางเดียวกัน",
	not_found = "ไม่พบไอเทมในกระเป๋าแล้ว",
	unknown_item = "ไอเทมไม่รู้จัก ไม่สามารถจัดการได้",
	malformed_entry = "ข้อมูลไอเทมผิดปกติ ไม่สามารถจัดการได้",
	cannot_split = "ต้องมีอย่างน้อย 2 ชิ้นจึงแบ่งครึ่งได้",
	insufficient_count = "ต้องมีอย่างน้อย 2 ชิ้นจึงแบ่งครึ่งได้",
	invalid_bag = "กระเป๋าไม่ถูกต้อง",
}
local ACTION_SUCCESS_LABELS: { [string]: string } = {
	split = "แบ่งครึ่งกองเรียบร้อย",
	sort = "จัดเรียงกระเป๋าเรียบร้อย",
}

type SlotWidget = {
	button: TextButton,
	nameLabel: TextLabel,
	countLabel: TextLabel,
	uid: string?,
}

local InventoryController = {
	Name = "InventoryController",
}

local started = false
local latestSnapshot: RemoteProtocol.InventorySnapshotData? = nil
local activeTab: RemoteProtocol.BagName = "personal"
local selectedUid: string? = nil
local confirmDiscardUid: string? = nil
local confirmDiscardCount: number? = nil
local compactLayout = false

local connections: { RBXScriptConnection } = {}
local cameraConn: RBXScriptConnection? = nil
local guiRoot: ScreenGui? = nil
local toggleButton: TextButton? = nil
local panelFrame: Frame? = nil
local panelSizeConstraint: UISizeConstraint? = nil
local tabButtons: { [RemoteProtocol.BagName]: TextButton } = {}
local slotsLabel: TextLabel? = nil
local weightLabel: TextLabel? = nil
local weightBarFill: Frame? = nil
local goldLabel: TextLabel? = nil
local travelerCoinsLabel: TextLabel? = nil
local gridFrame: ScrollingFrame? = nil
local slotPool: { SlotWidget } = {}
local detailPanelFrame: Frame? = nil
local detailInfoLabel: TextLabel? = nil
local actionBarFrame: Frame? = nil
local actionBarLayout: UIListLayout? = nil
local moveButton: TextButton? = nil
local splitButton: TextButton? = nil
local discardButton: TextButton? = nil
local confirmDiscardButton: TextButton? = nil
local cancelDiscardButton: TextButton? = nil
local toastLabel: TextLabel? = nil
local toastToken = 0

local function getItemDef(itemId: string): ItemsConfig.ItemDef?
	return ItemsConfig.DEFINITIONS[itemId]
end

local function getItemDisplayName(itemId: string): string
	local def = getItemDef(itemId)
	if def ~= nil then
		return def.name
	end
	return itemId
end

local function getShortName(name: string): string
	-- ตัดชื่อสั้นสำหรับช่องตารางโดยรองรับ UTF-8 ภาษาไทย
	local count = 0
	local lastEnd = #name
	for pos, _ in utf8.codes(name) do
		count += 1
		if count == 7 then
			lastEnd = pos - 1
			break
		end
	end
	if count >= 7 and lastEnd < #name then
		return string.sub(name, 1, lastEnd) .. "…"
	end
	return name
end

local function getActiveBag(): RemoteProtocol.BagSnapshotPayload?
	if latestSnapshot == nil then
		return nil
	end
	return (latestSnapshot :: any)[activeTab]
end

local function findItemInBag(
	bag: RemoteProtocol.BagSnapshotPayload?,
	uid: string?
): RemoteProtocol.InventoryItemPayload?
	if bag == nil or uid == nil then
		return nil
	end
	for _, item in bag.items do
		if item.uid == uid then
			return item
		end
	end
	return nil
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

local function createSlotWidget(index: number): SlotWidget
	local btn = Instance.new("TextButton")
	btn.Name = "Slot_" .. tostring(index)
	btn.LayoutOrder = index
	btn.BackgroundColor3 = Color3.fromRGB(28, 31, 40)
	btn.BorderSizePixel = 2
	btn.BorderColor3 = Color3.fromRGB(52, 56, 68)
	btn.Text = ""
	btn.AutoButtonColor = true
	btn.Parent = gridFrame

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "NameLabel"
	nameLabel.Size = UDim2.new(1, -6, 0, 34)
	nameLabel.Position = UDim2.fromOffset(3, 4)
	nameLabel.BackgroundTransparency = 1
	nameLabel.TextColor3 = Color3.fromRGB(238, 240, 248)
	nameLabel.Font = Enum.Font.SourceSansSemibold
	nameLabel.TextSize = 13
	nameLabel.TextWrapped = true
	nameLabel.Text = ""
	nameLabel.Parent = btn

	local countLabel = Instance.new("TextLabel")
	countLabel.Name = "CountLabel"
	countLabel.Size = UDim2.new(1, -6, 0, 18)
	countLabel.Position = UDim2.new(0, 3, 1, -20)
	countLabel.BackgroundTransparency = 1
	countLabel.TextColor3 = Color3.fromRGB(245, 224, 150)
	countLabel.Font = Enum.Font.SourceSansBold
	countLabel.TextSize = 13
	countLabel.TextXAlignment = Enum.TextXAlignment.Right
	countLabel.Text = ""
	countLabel.Parent = btn

	local widget: SlotWidget = {
		button = btn,
		nameLabel = nameLabel,
		countLabel = countLabel,
		uid = nil,
	}

	table.insert(
		connections,
		btn.Activated:Connect(function()
			InventoryController:SelectUid(widget.uid)
		end)
	)

	return widget
end

local function ensureSlotPoolSize(targetCount: number)
	if gridFrame == nil then
		return
	end
	for i = #slotPool + 1, targetCount do
		table.insert(slotPool, createSlotWidget(i))
	end
end

local function applyResponsiveLayout(viewportHeight: number)
	compactLayout = viewportHeight < COMPACT_HEIGHT_THRESHOLD
	if
		panelFrame == nil
		or panelSizeConstraint == nil
		or gridFrame == nil
		or detailPanelFrame == nil
		or detailInfoLabel == nil
		or actionBarFrame == nil
		or actionBarLayout == nil
		or moveButton == nil
		or splitButton == nil
		or discardButton == nil
		or confirmDiscardButton == nil
		or cancelDiscardButton == nil
	then
		return
	end

	if compactLayout then
		-- จอเตี้ย (เช่น 844x390): วางแผงรายละเอียดด้านขวาของตารางให้เห็นอย่างน้อย 2 แถวเต็ม และไม่ทับปุ่มกระเป๋า
		panelFrame.Size = UDim2.fromScale(0.82, 0.88)
		panelSizeConstraint.MaxSize = Vector2.new(560, 356)
		gridFrame.Position = UDim2.fromOffset(10, 142)
		gridFrame.Size = UDim2.new(0.62, -14, 1, -150)
		detailPanelFrame.Position = UDim2.new(0.62, 2, 0, 142)
		detailPanelFrame.Size = UDim2.new(0.38, -12, 1, -150)
		detailInfoLabel.Position = UDim2.fromOffset(6, 4)
		detailInfoLabel.Size = UDim2.new(1, -12, 1, -138)
		actionBarFrame.Position = UDim2.new(0, 6, 1, -132)
		actionBarFrame.Size = UDim2.new(1, -12, 0, 128)
		actionBarLayout.FillDirection = Enum.FillDirection.Vertical
		actionBarLayout.Padding = UDim.new(0, 4)
		local btnSize = UDim2.new(1, 0, 0, 40)
		moveButton.Size = btnSize
		splitButton.Size = btnSize
		discardButton.Size = btnSize
		confirmDiscardButton.Size = btnSize
		cancelDiscardButton.Size = btnSize
	else
		-- จอปกติ/แนวตั้ง (เช่น 1280x720, 375x812): แผงรายละเอียดอยู่ด้านล่างตาราง (3 ปุ่ม x 98 + 2x6 = 306 <= 309px ที่ 375px)
		panelFrame.Size = UDim2.fromScale(0.92, 0.84)
		panelSizeConstraint.MaxSize = Vector2.new(540, 560)
		gridFrame.Position = UDim2.fromOffset(10, 146)
		gridFrame.Size = UDim2.new(1, -20, 1, -238)
		detailPanelFrame.Position = UDim2.new(0, 10, 1, -88)
		detailPanelFrame.Size = UDim2.new(1, -20, 0, 84)
		detailInfoLabel.Position = UDim2.fromOffset(8, 4)
		detailInfoLabel.Size = UDim2.new(1, -16, 0, 34)
		actionBarFrame.Position = UDim2.fromOffset(8, 40)
		actionBarFrame.Size = UDim2.new(1, -16, 0, 40)
		actionBarLayout.FillDirection = Enum.FillDirection.Horizontal
		actionBarLayout.Padding = UDim.new(0, 6)
		local btnSize = UDim2.fromOffset(98, 40)
		moveButton.Size = btnSize
		splitButton.Size = btnSize
		discardButton.Size = btnSize
		confirmDiscardButton.Size = btnSize
		cancelDiscardButton.Size = btnSize
	end
end

local function renderDetailPanel()
	if
		detailInfoLabel == nil
		or moveButton == nil
		or splitButton == nil
		or discardButton == nil
		or confirmDiscardButton == nil
		or cancelDiscardButton == nil
	then
		return
	end

	local bag = getActiveBag()
	local item = findItemInBag(bag, selectedUid)
	if item == nil then
		selectedUid = nil
		confirmDiscardUid = nil
		confirmDiscardCount = nil
		detailInfoLabel.Text = "แตะช่องไอเทมเพื่อดูรายละเอียด"
		moveButton.Visible = false
		splitButton.Visible = false
		discardButton.Visible = false
		confirmDiscardButton.Visible = false
		cancelDiscardButton.Visible = false
		return
	end

	local def = getItemDef(item.itemId)
	local fullName = if def ~= nil then def.name else item.itemId
	local rarityText = if def ~= nil then (RARITY_LABELS[def.rarity] or def.rarity) else "ไม่รู้จัก"
	local unitWeight = if def ~= nil then def.weight else 0
	local totalWeight = unitWeight * item.count

	local canMove = def ~= nil and (activeTab == "personal" or activeTab == "family")
	local canSplit = def ~= nil and item.count >= 2
	local canDiscard = def ~= nil
	local isConfirming = canDiscard and confirmDiscardUid == item.uid and confirmDiscardCount == item.count

	if isConfirming then
		-- สลับตำแหน่งให้ปุ่ม "ยกเลิก" มาอยู่ตำแหน่งเดิมของปุ่ม "ทิ้งทั้งกอง" กันแตะรัว 2 ครั้งแล้วของหาย
		detailInfoLabel.Text =
			string.format("ยืนยันทิ้ง %s x%d หรือไม่?", fullName, item.count)
		moveButton.Visible = false
		splitButton.Visible = false
		discardButton.Visible = false
		confirmDiscardButton.Visible = true
		cancelDiscardButton.Visible = true
		if canMove then
			-- ปุ่มทิ้งเดิมอยู่ตำแหน่งที่ 2 → ย้ายยกเลิกไปตำแหน่งที่ 2, ยืนยันไปตำแหน่งที่ 1
			confirmDiscardButton.LayoutOrder = 1
			cancelDiscardButton.LayoutOrder = 2
		else
			-- แท็บตีบวกไม่มีปุ่มย้าย (ปุ่มทิ้งเดิมอยู่ตำแหน่งที่ 1) → ย้ายยกเลิกไปตำแหน่งที่ 1, ยืนยันไปตำแหน่งที่ 2
			cancelDiscardButton.LayoutOrder = 1
			confirmDiscardButton.LayoutOrder = 2
		end
	else
		detailInfoLabel.Text = string.format(
			"%s [%s]  |  x%d  |  %d LT/ชิ้น (รวม %d LT)",
			fullName,
			rarityText,
			item.count,
			unitWeight,
			totalWeight
		)
		moveButton.Visible = canMove
		if activeTab == "personal" then
			moveButton.Text = "ย้ายไปแฟมิลี่"
		elseif activeTab == "family" then
			moveButton.Text = "ย้ายไปส่วนตัว"
		end
		splitButton.Visible = canSplit
		discardButton.Visible = canDiscard
		confirmDiscardButton.Visible = false
		cancelDiscardButton.Visible = false
	end
end

local function renderInventory()
	if
		slotsLabel == nil
		or weightLabel == nil
		or weightBarFill == nil
		or goldLabel == nil
		or travelerCoinsLabel == nil
		or gridFrame == nil
	then
		return
	end

	-- อัปเดตสีปุ่มแท็บ
	for _, bagKey in TAB_ORDER do
		local btn = tabButtons[bagKey]
		if btn ~= nil then
			local isActive = bagKey == activeTab
			btn.BackgroundColor3 = if isActive then Color3.fromRGB(58, 72, 102) else Color3.fromRGB(30, 34, 44)
			btn.TextColor3 = if isActive then Color3.fromRGB(255, 240, 190) else Color3.fromRGB(195, 202, 216)
		end
	end

	local snap = latestSnapshot
	if snap == nil then
		slotsLabel.Text = "ช่อง: ..."
		weightLabel.Text = "น้ำหนัก: กำลังโหลด..."
		weightBarFill.Size = UDim2.fromScale(0, 1)
		goldLabel.Text = "เงิน: 0 Gold"
		travelerCoinsLabel.Text = "เหรียญนักเดินทาง: 0"
		renderDetailPanel()
		return
	end

	goldLabel.Text = string.format("เงิน: %s Gold", InventoryModel.FormatGold(snap.gold))
	travelerCoinsLabel.Text = string.format(
		"เหรียญนักเดินทาง: %s",
		InventoryModel.FormatGold(snap.travelerCoins)
	)

	local bag = getActiveBag() :: RemoteProtocol.BagSnapshotPayload

	-- ถ้าไอเทมที่เลือกอยู่หายไป หรือจำนวนในกองเปลี่ยนระหว่างรอยืนยัน ให้ล้างการยืนยันทันที
	if selectedUid ~= nil then
		local currentItem = findItemInBag(bag, selectedUid)
		if currentItem == nil then
			selectedUid = nil
			confirmDiscardUid = nil
			confirmDiscardCount = nil
		elseif confirmDiscardUid == selectedUid and currentItem.count ~= confirmDiscardCount then
			confirmDiscardUid = nil
			confirmDiscardCount = nil
		end
	end

	if bag.maxSlots == nil then
		slotsLabel.Text = string.format("ช่อง: %d (ไม่จำกัด)", bag.usedSlots)
	else
		slotsLabel.Text = string.format("ช่อง: %d/%d", bag.usedSlots, bag.maxSlots)
	end

	if bag.maxWeight == nil then
		weightLabel.Text = "น้ำหนัก: ไม่จำกัด"
		weightBarFill.Size = UDim2.fromScale(0, 1)
		weightBarFill.BackgroundColor3 = Color3.fromRGB(90, 165, 255)
	else
		local usedW = math.floor(bag.usedWeight + 0.5)
		local maxW = math.floor(bag.maxWeight + 0.5)
		local ratio = if maxW > 0 then math.clamp(bag.usedWeight / bag.maxWeight, 0, 1) else 0
		weightLabel.Text = string.format("น้ำหนัก: %d/%d LT", usedW, maxW)
		weightBarFill.Size = UDim2.fromScale(ratio, 1)
		if ratio >= 0.9 then
			weightBarFill.BackgroundColor3 = Color3.fromRGB(220, 72, 72)
		elseif ratio >= 0.75 then
			weightBarFill.BackgroundColor3 = Color3.fromRGB(235, 180, 62)
		else
			weightBarFill.BackgroundColor3 = Color3.fromRGB(72, 185, 115)
		end
	end

	local displaySlots = if bag.maxSlots ~= nil
		then bag.maxSlots
		else math.max(MIN_ENCHANT_DISPLAY_SLOTS, #bag.items + 5)

	ensureSlotPoolSize(displaySlots)

	for i = 1, #slotPool do
		local widget = slotPool[i]
		if i > displaySlots then
			widget.button.Visible = false
			widget.uid = nil
		else
			widget.button.Visible = true
			widget.button.LayoutOrder = i
			local item = bag.items[i]
			if item ~= nil then
				local def = getItemDef(item.itemId)
				local fullName = if def ~= nil then def.name else item.itemId
				local rarityColor = if def ~= nil
					then (RARITY_COLORS[def.rarity] or Color3.fromRGB(130, 140, 155))
					else Color3.fromRGB(160, 100, 100)
				local isSelected = selectedUid == item.uid

				widget.uid = item.uid
				widget.nameLabel.Text = getShortName(fullName)
				widget.countLabel.Text = "x" .. tostring(item.count)
				widget.button.BackgroundColor3 = if isSelected
					then Color3.fromRGB(52, 60, 80)
					else Color3.fromRGB(36, 40, 52)
				widget.button.BorderColor3 = if isSelected then Color3.fromRGB(255, 255, 255) else rarityColor
			else
				widget.uid = nil
				widget.nameLabel.Text = ""
				widget.countLabel.Text = ""
				widget.button.BackgroundColor3 = Color3.fromRGB(20, 22, 29)
				widget.button.BorderColor3 = Color3.fromRGB(42, 46, 56)
			end
		end
	end

	renderDetailPanel()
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
	screenGui.DisplayOrder = 10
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

	-- หน้าต่างกระเป๋าแบบ Responsive (รองรับ 1280x720, 844x390, 375x812)
	local panel = Instance.new("Frame")
	panel.Name = "InventoryPanel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromScale(0.92, 0.84)
	panel.BackgroundColor3 = Color3.fromRGB(22, 24, 32)
	panel.BackgroundTransparency = 0.06
	panel.BorderSizePixel = 0
	panel.Visible = false
	panel.Parent = screenGui

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MaxSize = Vector2.new(540, 560)
	sizeConstraint.MinSize = Vector2.new(320, 320)
	sizeConstraint.Parent = panel

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Size = UDim2.new(1, -142, 0, 40)
	title.Position = UDim2.fromOffset(12, 4)
	title.BackgroundTransparency = 1
	title.TextColor3 = Color3.fromRGB(250, 232, 180)
	title.Font = Enum.Font.SourceSansBold
	title.TextSize = 20
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = "กระเป๋า"
	title.Parent = panel

	local sortBtn = Instance.new("TextButton")
	sortBtn.Name = "SortButton"
	sortBtn.Size = UDim2.fromOffset(76, 40)
	sortBtn.Position = UDim2.new(1, -126, 0, 4)
	sortBtn.BackgroundColor3 = Color3.fromRGB(44, 62, 88)
	sortBtn.BorderSizePixel = 0
	sortBtn.TextColor3 = Color3.fromRGB(240, 245, 255)
	sortBtn.Font = Enum.Font.SourceSansBold
	sortBtn.TextSize = 14
	sortBtn.Text = "จัดเรียง"
	sortBtn.Parent = panel

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.Size = UDim2.fromOffset(40, 40)
	closeBtn.Position = UDim2.new(1, -44, 0, 4)
	closeBtn.BackgroundColor3 = Color3.fromRGB(68, 36, 40)
	closeBtn.TextColor3 = Color3.fromRGB(255, 230, 230)
	closeBtn.Font = Enum.Font.SourceSansBold
	closeBtn.TextSize = 18
	closeBtn.Text = "X"
	closeBtn.Parent = panel

	-- แถบ 3 แท็บ (สูง 40px)
	local tabBar = Instance.new("Frame")
	tabBar.Name = "TabBar"
	tabBar.Size = UDim2.new(1, -20, 0, 40)
	tabBar.Position = UDim2.fromOffset(10, 48)
	tabBar.BackgroundTransparency = 1
	tabBar.Parent = panel

	local tabLayout = Instance.new("UIListLayout")
	tabLayout.FillDirection = Enum.FillDirection.Horizontal
	tabLayout.Padding = UDim.new(0, 6)
	tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
	tabLayout.Parent = tabBar

	table.clear(tabButtons)
	for index, bagKey in ipairs(TAB_ORDER) do
		local tabBtn = Instance.new("TextButton")
		tabBtn.Name = "Tab_" .. bagKey
		tabBtn.LayoutOrder = index
		tabBtn.Size = UDim2.new(1 / 3, -4, 1, 0)
		tabBtn.BackgroundColor3 = Color3.fromRGB(30, 34, 44)
		tabBtn.BorderSizePixel = 0
		tabBtn.TextColor3 = Color3.fromRGB(215, 220, 232)
		tabBtn.Font = Enum.Font.SourceSansBold
		tabBtn.TextSize = 14
		tabBtn.Text = TAB_LABELS[bagKey]
		tabBtn.Parent = tabBar

		tabButtons[bagKey] = tabBtn
		table.insert(
			connections,
			tabBtn.Activated:Connect(function()
				InventoryController:SetActiveTab(bagKey)
			end)
		)
	end

	-- แถวสรุป: ช่อง, แถบน้ำหนัก, เงิน (เว้นพื้นที่ด้านขวาสำหรับสกุลเงินในอนาคต — ห้ามแสดง Robux)
	local summaryFrame = Instance.new("Frame")
	summaryFrame.Name = "SummaryRow"
	summaryFrame.Size = UDim2.new(1, -20, 0, 50)
	summaryFrame.Position = UDim2.fromOffset(10, 92)
	summaryFrame.BackgroundColor3 = Color3.fromRGB(16, 18, 25)
	summaryFrame.BackgroundTransparency = 0.2
	summaryFrame.BorderSizePixel = 0
	summaryFrame.Parent = panel

	local slotsLbl = Instance.new("TextLabel")
	slotsLbl.Name = "SlotsLabel"
	slotsLbl.Size = UDim2.new(0.45, -8, 0, 22)
	slotsLbl.Position = UDim2.fromOffset(8, 2)
	slotsLbl.BackgroundTransparency = 1
	slotsLbl.TextColor3 = Color3.fromRGB(210, 218, 232)
	slotsLbl.Font = Enum.Font.SourceSansSemibold
	slotsLbl.TextSize = 14
	slotsLbl.TextXAlignment = Enum.TextXAlignment.Left
	slotsLbl.Text = "ช่อง: 0/50"
	slotsLbl.Parent = summaryFrame

	local weightLbl = Instance.new("TextLabel")
	weightLbl.Name = "WeightLabel"
	weightLbl.Size = UDim2.new(0.55, -8, 0, 18)
	weightLbl.Position = UDim2.new(0.45, 0, 0, 2)
	weightLbl.BackgroundTransparency = 1
	weightLbl.TextColor3 = Color3.fromRGB(210, 218, 232)
	weightLbl.Font = Enum.Font.SourceSansSemibold
	weightLbl.TextSize = 13
	weightLbl.TextXAlignment = Enum.TextXAlignment.Right
	weightLbl.Text = "น้ำหนัก: 0/515 LT"
	weightLbl.Parent = summaryFrame

	local weightBarBg = Instance.new("Frame")
	weightBarBg.Name = "WeightBarBg"
	weightBarBg.Size = UDim2.new(0.55, -8, 0, 6)
	weightBarBg.Position = UDim2.new(0.45, 0, 0, 21)
	weightBarBg.BackgroundColor3 = Color3.fromRGB(40, 44, 56)
	weightBarBg.BorderSizePixel = 0
	weightBarBg.Parent = summaryFrame

	local weightFill = Instance.new("Frame")
	weightFill.Name = "WeightBarFill"
	weightFill.Size = UDim2.fromScale(0, 1)
	weightFill.BackgroundColor3 = Color3.fromRGB(72, 185, 115)
	weightFill.BorderSizePixel = 0
	weightFill.Parent = weightBarBg

	local goldLbl = Instance.new("TextLabel")
	goldLbl.Name = "GoldLabel"
	goldLbl.Size = UDim2.new(0.42, -8, 0, 20)
	goldLbl.Position = UDim2.fromOffset(8, 27)
	goldLbl.BackgroundTransparency = 1
	goldLbl.TextColor3 = Color3.fromRGB(250, 215, 105)
	goldLbl.Font = Enum.Font.SourceSansBold
	goldLbl.TextSize = 14
	goldLbl.TextXAlignment = Enum.TextXAlignment.Left
	goldLbl.Text = "เงิน: 0 Gold"
	goldLbl.Parent = summaryFrame

	-- ยอดเหรียญนักเดินทาง (แสดงอย่างเดียว ไม่มีปุ่มซื้อ/ทางได้/ใช้ในรอบนี้)
	local coinsLbl = Instance.new("TextLabel")
	coinsLbl.Name = "TravelerCoinsLabel"
	coinsLbl.Size = UDim2.new(0.58, -8, 0, 20)
	coinsLbl.Position = UDim2.new(0.42, 0, 0, 27)
	coinsLbl.BackgroundTransparency = 1
	coinsLbl.TextColor3 = Color3.fromRGB(145, 220, 255)
	coinsLbl.Font = Enum.Font.SourceSansBold
	coinsLbl.TextSize = 13
	coinsLbl.TextXAlignment = Enum.TextXAlignment.Right
	coinsLbl.Text = "เหรียญนักเดินทาง: 0"
	coinsLbl.Parent = summaryFrame

	-- ตารางช่องแบบ MMORPG
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "ItemGrid"
	scroll.Size = UDim2.new(1, -20, 1, -238)
	scroll.Position = UDim2.fromOffset(10, 146)
	scroll.BackgroundColor3 = Color3.fromRGB(14, 16, 22)
	scroll.BackgroundTransparency = 0.2
	scroll.BorderSizePixel = 0
	scroll.CanvasSize = UDim2.fromScale(0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.Parent = panel

	local gridPadding = Instance.new("UIPadding")
	gridPadding.PaddingTop = UDim.new(0, 6)
	gridPadding.PaddingBottom = UDim.new(0, 6)
	gridPadding.PaddingLeft = UDim.new(0, 6)
	gridPadding.PaddingRight = UDim.new(0, 6)
	gridPadding.Parent = scroll

	local gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellSize = UDim2.fromOffset(60, 60)
	gridLayout.CellPadding = UDim2.fromOffset(6, 6)
	gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gridLayout.Parent = scroll

	-- แผงรายละเอียด + ปุ่มย้าย/ทิ้งด้านล่าง (ปุ่มสูง 40px)
	local detailPanel = Instance.new("Frame")
	detailPanel.Name = "DetailPanel"
	detailPanel.Size = UDim2.new(1, -20, 0, 84)
	detailPanel.Position = UDim2.new(0, 10, 1, -88)
	detailPanel.BackgroundColor3 = Color3.fromRGB(16, 18, 25)
	detailPanel.BackgroundTransparency = 0.15
	detailPanel.BorderSizePixel = 0
	detailPanel.Parent = panel

	local detailLbl = Instance.new("TextLabel")
	detailLbl.Name = "DetailInfo"
	detailLbl.Size = UDim2.new(1, -16, 0, 34)
	detailLbl.Position = UDim2.fromOffset(8, 4)
	detailLbl.BackgroundTransparency = 1
	detailLbl.TextColor3 = Color3.fromRGB(235, 238, 246)
	detailLbl.Font = Enum.Font.SourceSansSemibold
	detailLbl.TextSize = 14
	detailLbl.TextWrapped = true
	detailLbl.TextXAlignment = Enum.TextXAlignment.Left
	detailLbl.Text = "แตะช่องไอเทมเพื่อดูรายละเอียด"
	detailLbl.Parent = detailPanel

	local actionBar = Instance.new("Frame")
	actionBar.Name = "ActionBar"
	actionBar.Size = UDim2.new(1, -16, 0, 40)
	actionBar.Position = UDim2.fromOffset(8, 40)
	actionBar.BackgroundTransparency = 1
	actionBar.Parent = detailPanel

	local actionLayout = Instance.new("UIListLayout")
	actionLayout.FillDirection = Enum.FillDirection.Horizontal
	actionLayout.Padding = UDim.new(0, 6)
	actionLayout.SortOrder = Enum.SortOrder.LayoutOrder
	actionLayout.Parent = actionBar

	local moveBtn = Instance.new("TextButton")
	moveBtn.Name = "MoveButton"
	moveBtn.LayoutOrder = 1
	moveBtn.Size = UDim2.fromOffset(98, 40)
	moveBtn.BackgroundColor3 = Color3.fromRGB(48, 86, 130)
	moveBtn.BorderSizePixel = 0
	moveBtn.TextColor3 = Color3.fromRGB(245, 248, 255)
	moveBtn.Font = Enum.Font.SourceSansBold
	moveBtn.TextSize = 14
	moveBtn.Text = "ย้ายไปแฟมิลี่"
	moveBtn.Visible = false
	moveBtn.Parent = actionBar

	local discardBtn = Instance.new("TextButton")
	discardBtn.Name = "DiscardButton"
	discardBtn.LayoutOrder = 2
	discardBtn.Size = UDim2.fromOffset(98, 40)
	discardBtn.BackgroundColor3 = Color3.fromRGB(92, 40, 44)
	discardBtn.BorderSizePixel = 0
	discardBtn.TextColor3 = Color3.fromRGB(255, 235, 235)
	discardBtn.Font = Enum.Font.SourceSansBold
	discardBtn.TextSize = 14
	discardBtn.Text = "ทิ้งทั้งกอง"
	discardBtn.Visible = false
	discardBtn.Parent = actionBar

	-- วางปุ่มแบ่งครึ่งหลังปุ่มทิ้ง (LayoutOrder 3) เพื่อให้ตำแหน่งปุ่มทิ้งคงที่เสมอเมื่อเทียบกับปุ่มยกเลิกตอนรอยืนยัน
	local splitBtn = Instance.new("TextButton")
	splitBtn.Name = "SplitButton"
	splitBtn.LayoutOrder = 3
	splitBtn.Size = UDim2.fromOffset(98, 40)
	splitBtn.BackgroundColor3 = Color3.fromRGB(58, 92, 74)
	splitBtn.BorderSizePixel = 0
	splitBtn.TextColor3 = Color3.fromRGB(240, 252, 244)
	splitBtn.Font = Enum.Font.SourceSansBold
	splitBtn.TextSize = 14
	splitBtn.Text = "แบ่งครึ่ง"
	splitBtn.Visible = false
	splitBtn.Parent = actionBar

	local confirmBtn = Instance.new("TextButton")
	confirmBtn.Name = "ConfirmDiscardButton"
	confirmBtn.LayoutOrder = 1
	confirmBtn.Size = UDim2.fromOffset(98, 40)
	confirmBtn.BackgroundColor3 = Color3.fromRGB(165, 42, 42)
	confirmBtn.BorderSizePixel = 0
	confirmBtn.TextColor3 = Color3.fromRGB(255, 240, 240)
	confirmBtn.Font = Enum.Font.SourceSansBold
	confirmBtn.TextSize = 14
	confirmBtn.Text = "ยืนยันทิ้ง"
	confirmBtn.Visible = false
	confirmBtn.Parent = actionBar

	local cancelBtn = Instance.new("TextButton")
	cancelBtn.Name = "CancelDiscardButton"
	cancelBtn.LayoutOrder = 2
	cancelBtn.Size = UDim2.fromOffset(98, 40)
	cancelBtn.BackgroundColor3 = Color3.fromRGB(54, 58, 70)
	cancelBtn.BorderSizePixel = 0
	cancelBtn.TextColor3 = Color3.fromRGB(235, 238, 246)
	cancelBtn.Font = Enum.Font.SourceSansBold
	cancelBtn.TextSize = 14
	cancelBtn.Text = "ยกเลิก"
	cancelBtn.Visible = false
	cancelBtn.Parent = actionBar

	-- Toast แจ้งผลดรอป / ข้อผิดพลาด (ด้านบนกลางจอ ขยายสูงตามข้อความ)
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
	table.insert(
		connections,
		sortBtn.Activated:Connect(function()
			InventoryController:RequestSortActiveBag()
		end)
	)
	table.insert(
		connections,
		moveBtn.Activated:Connect(function()
			InventoryController:RequestMoveSelected()
		end)
	)
	table.insert(
		connections,
		splitBtn.Activated:Connect(function()
			InventoryController:RequestSplitSelected()
		end)
	)
	table.insert(
		connections,
		discardBtn.Activated:Connect(function()
			InventoryController:RequestDiscardSelected()
		end)
	)
	table.insert(
		connections,
		confirmBtn.Activated:Connect(function()
			InventoryController:ConfirmDiscardSelected()
		end)
	)
	table.insert(
		connections,
		cancelBtn.Activated:Connect(function()
			InventoryController:CancelDiscard()
		end)
	)

	guiRoot = screenGui
	toggleButton = toggleBtn
	panelFrame = panel
	panelSizeConstraint = sizeConstraint
	slotsLabel = slotsLbl
	weightLabel = weightLbl
	weightBarFill = weightFill
	goldLabel = goldLbl
	travelerCoinsLabel = coinsLbl
	gridFrame = scroll
	detailPanelFrame = detailPanel
	detailInfoLabel = detailLbl
	actionBarFrame = actionBar
	actionBarLayout = actionLayout
	moveButton = moveBtn
	splitButton = splitBtn
	discardButton = discardBtn
	confirmDiscardButton = confirmBtn
	cancelDiscardButton = cancelBtn
	toastLabel = toast
end

local function bindViewportListener()
	if cameraConn ~= nil then
		cameraConn:Disconnect()
		cameraConn = nil
	end
	if workspace == nil then
		return
	end
	local cam = workspace.CurrentCamera
	if cam ~= nil then
		applyResponsiveLayout(cam.ViewportSize.Y)
		cameraConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			applyResponsiveLayout(cam.ViewportSize.Y)
		end)
	end
end

function InventoryController:Init()
	started = false
	latestSnapshot = nil
	activeTab = "personal"
	selectedUid = nil
	confirmDiscardUid = nil
	confirmDiscardCount = nil
	compactLayout = false
	toastToken = 0
	table.clear(slotPool)
	table.clear(tabButtons)
end

function InventoryController:Start()
	if started then
		return
	end
	started = true

	buildGui()
	bindViewportListener()
	if workspace ~= nil then
		table.insert(
			connections,
			workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
				bindViewportListener()
			end)
		)
	end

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

	local actionResultRemote = Remotes.Get("InventoryActionResult")
	table.insert(
		connections,
		actionResultRemote.OnClientEvent:Connect(function(payload: any)
			local decoded = RemoteProtocol.DecodeInventoryActionResult(payload)
			if decoded == nil then
				return
			end
			if decoded.ok then
				local okText = ACTION_SUCCESS_LABELS[decoded.action]
				if okText ~= nil then
					showToast(okText, false)
				end
				return
			end
			local reason = decoded.reason or ""
			local text: string
			if decoded.action == "split" and reason == "inventory_full" then
				text =
					"กระเป๋าช่องเต็ม ไม่สามารถแบ่งครึ่งได้"
			else
				text = ACTION_ERROR_LABELS[reason] or "ไม่สามารถทำรายการได้"
			end
			showToast(text, true)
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
	if cameraConn ~= nil then
		cameraConn:Disconnect()
		cameraConn = nil
	end
	if guiRoot ~= nil then
		guiRoot:Destroy()
		guiRoot = nil
	end
	toggleButton = nil
	panelFrame = nil
	panelSizeConstraint = nil
	slotsLabel = nil
	weightLabel = nil
	weightBarFill = nil
	goldLabel = nil
	travelerCoinsLabel = nil
	gridFrame = nil
	detailPanelFrame = nil
	detailInfoLabel = nil
	actionBarFrame = nil
	actionBarLayout = nil
	moveButton = nil
	splitButton = nil
	discardButton = nil
	confirmDiscardButton = nil
	cancelDiscardButton = nil
	toastLabel = nil
	latestSnapshot = nil
	selectedUid = nil
	confirmDiscardUid = nil
	confirmDiscardCount = nil
	compactLayout = false
	table.clear(slotPool)
	table.clear(tabButtons)
end

function InventoryController:SetOpen(isOpen: boolean)
	if panelFrame ~= nil then
		panelFrame.Visible = isOpen
		if toggleButton ~= nil then
			toggleButton.Visible = not isOpen
		end
		if not isOpen then
			confirmDiscardUid = nil
			confirmDiscardCount = nil
		end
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

function InventoryController:SetActiveTab(tab: RemoteProtocol.BagName)
	if TAB_LABELS[tab] == nil or tab == activeTab then
		return
	end
	activeTab = tab
	selectedUid = nil
	confirmDiscardUid = nil
	confirmDiscardCount = nil
	renderInventory()
end

function InventoryController:SelectUid(uid: string?)
	if uid == nil then
		selectedUid = nil
		confirmDiscardUid = nil
		confirmDiscardCount = nil
	else
		if selectedUid ~= uid then
			confirmDiscardUid = nil
			confirmDiscardCount = nil
		end
		selectedUid = uid
	end
	renderInventory()
end

function InventoryController:RequestMoveSelected()
	if selectedUid == nil then
		return
	end
	local toBag: RemoteProtocol.BagName? = nil
	if activeTab == "personal" then
		toBag = "family"
	elseif activeTab == "family" then
		toBag = "personal"
	end
	if toBag == nil then
		return
	end
	confirmDiscardUid = nil
	confirmDiscardCount = nil
	local moveRemote = Remotes.Get("InventoryMoveIntent")
	moveRemote:FireServer(RemoteProtocol.BuildInventoryMoveIntent(selectedUid, activeTab, toBag))
end

function InventoryController:RequestSplitSelected()
	if selectedUid == nil then
		return
	end
	-- ยกเลิกการยืนยันทิ้งทันทีหากกดแบ่งครึ่งระหว่างรอยืนยัน
	if confirmDiscardUid ~= nil then
		confirmDiscardUid = nil
		confirmDiscardCount = nil
		renderDetailPanel()
	end
	local bag = getActiveBag()
	local item = findItemInBag(bag, selectedUid)
	if item == nil or getItemDef(item.itemId) == nil or item.count < 2 then
		return
	end
	local splitRemote = Remotes.Get("InventorySplitIntent")
	splitRemote:FireServer(RemoteProtocol.BuildInventorySplitIntent(item.uid, activeTab))
end

function InventoryController:RequestSortActiveBag()
	-- ยกเลิกการยืนยันทิ้งทันทีหากกดจัดเรียงระหว่างรอยืนยัน
	if confirmDiscardUid ~= nil then
		confirmDiscardUid = nil
		confirmDiscardCount = nil
		renderDetailPanel()
	end
	local sortRemote = Remotes.Get("InventorySortIntent")
	sortRemote:FireServer(RemoteProtocol.BuildInventorySortIntent(activeTab))
end

-- ขั้นที่ 1: เข้าโหมดรอยืนยันทิ้ง (ปุ่มทิ้งเดิมจะถูกแทนที่ด้วยปุ่มยกเลิก กันแตะรัว 2 ครั้งแล้วของหาย)
function InventoryController:RequestDiscardSelected()
	if selectedUid == nil then
		return
	end
	local bag = getActiveBag()
	local item = findItemInBag(bag, selectedUid)
	if item == nil or getItemDef(item.itemId) == nil then
		return
	end
	confirmDiscardUid = item.uid
	confirmDiscardCount = item.count
	renderDetailPanel()
end

-- ขั้นที่ 2: ยืนยันทิ้งจริงจากปุ่ม ConfirmDiscardButton (อยู่คนละตำแหน่งกับปุ่มทิ้งเดิม)
function InventoryController:ConfirmDiscardSelected()
	if selectedUid == nil or confirmDiscardUid ~= selectedUid then
		return
	end
	local bag = getActiveBag()
	local item = findItemInBag(bag, selectedUid)
	if item == nil or getItemDef(item.itemId) == nil or item.count ~= confirmDiscardCount then
		confirmDiscardUid = nil
		confirmDiscardCount = nil
		renderDetailPanel()
		return
	end
	local uidToDiscard = item.uid
	confirmDiscardUid = nil
	confirmDiscardCount = nil
	local discardRemote = Remotes.Get("InventoryDiscardIntent")
	discardRemote:FireServer(RemoteProtocol.BuildInventoryDiscardIntent(uidToDiscard, activeTab))
	renderDetailPanel()
end

function InventoryController:CancelDiscard()
	confirmDiscardUid = nil
	confirmDiscardCount = nil
	renderDetailPanel()
end

function InventoryController:UpdateLayoutForViewport(_width: number, height: number)
	applyResponsiveLayout(height)
end

function InventoryController:IsCompactLayout(): boolean
	return compactLayout
end

function InventoryController:GetActiveTab(): RemoteProtocol.BagName
	return activeTab
end

function InventoryController:GetSelectedUid(): string?
	return selectedUid
end

function InventoryController:IsConfirmingDiscard(): boolean
	return confirmDiscardUid ~= nil
end

function InventoryController:GetSnapshot(): RemoteProtocol.InventorySnapshotData?
	return latestSnapshot
end

return InventoryController
