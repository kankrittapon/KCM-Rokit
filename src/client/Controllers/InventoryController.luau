--!strict
--[[
	InventoryController — กระเป๋า 3 แท็บแบบตาราง MMORPG (โทนเทาเข้ม-ทองหม่น) + ค้นหา + ย้าย/แบ่ง/จัดเรียง/ทิ้ง (docs/INTERFACES.md §2, §3.4)

	- กด I (ContextActionService priority สูงกว่ากล้อง, คืน Pass เมื่อโฟกัส TextBox) หรือแตะปุ่มบนจอเพื่อเปิด/ปิด
	- 3 แท็บ (ขีดเส้นใต้แท็บที่เลือก): ไอเทมส่วนตัว | ไอเทมตีบวก | ไอเทมแฟมิลี่
	- แถวเครื่องมือ: ค้นหาชื่อไอเทมแบบ plain text (ฝั่ง Client เฉพาะแท็บที่เปิด, สลับแท็บแล้วล้าง) + ปุ่มจัดเรียง
	- ตาราง 8 คอลัมน์บนจอกว้าง ลดคอลัมน์บนจอแคบเพื่อให้ช่องแตะได้ >= 40px และใช้ slot pool ซ้ำไม่สร้างใหม่ทุก snapshot
	- แยกหน้าต่างหลักเป็น Frame อิสระ เผื่อขยับวางแผงอุปกรณ์/เจ็มด้านข้างในขั้นถัดไป
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local EquipmentConfig = require(Shared:WaitForChild("Config"):WaitForChild("Equipment") :: ModuleScript)
local ItemsConfig = require(Shared:WaitForChild("Config"):WaitForChild("Items") :: ModuleScript)
local InventoryModel = require(Shared:WaitForChild("Util"):WaitForChild("InventoryModel") :: ModuleScript)
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local RemoteProtocol = require(Shared:WaitForChild("Net"):WaitForChild("RemoteProtocol") :: ModuleScript)

local TOGGLE_ACTION_NAME = "InventoryToggle"
local TOGGLE_KEY = Enum.KeyCode.I
local TOGGLE_ACTION_PRIORITY = Enum.ContextActionPriority.High.Value
local TOAST_DURATION_SECONDS = 3.0
local MIN_ENCHANT_DISPLAY_SLOTS = 16
local COMPACT_HEIGHT_THRESHOLD = 450
local DEFAULT_VIEWPORT_WIDTH = 1280
local DEFAULT_VIEWPORT_HEIGHT = 720

-- ค่าตารางช่อง: 8 คอลัมน์บนจอกว้าง ลดคอลัมน์บนจอแคบเพื่อให้ช่องสี่เหลี่ยมจัตุรัสแตะได้ >= 40px
local GRID_MAX_COLUMNS = 8
local GRID_MIN_COLUMNS = 4
local GRID_CELL_GAP = 4
local GRID_MIN_CELL_SIZE = 44
local GRID_MAX_CELL_SIZE = 60
local GRID_PADDING_AND_SCROLLBAR = 20
-- จอกว้างพอสำหรับวางแผงอุปกรณ์/เจ็ม ~480px ด้านซ้ายคู่กับหน้าต่างกระเป๋า 500px ด้านขวา
local WIDE_TWO_PANEL_MIN_WIDTH = 1040

-- ชุดสี: พื้นเทาเข้มเกือบดำ หัวสีทองหม่น เน้นทอง ตัวอักษรอ่านง่าย
local COLOR_PANEL_BG = Color3.fromRGB(20, 21, 24)
local COLOR_PANEL_BORDER = Color3.fromRGB(78, 68, 48)
local COLOR_HEADER_BG = Color3.fromRGB(98, 82, 52)
local COLOR_TAB_BG = Color3.fromRGB(28, 29, 34)
local COLOR_GOLD_ACCENT = Color3.fromRGB(218, 186, 114)
local COLOR_TEXT_PRIMARY = Color3.fromRGB(244, 238, 222)
local COLOR_TEXT_MUTED = Color3.fromRGB(168, 162, 148)
local COLOR_SURFACE_DARK = Color3.fromRGB(14, 15, 18)
local COLOR_SURFACE_CARD = Color3.fromRGB(26, 27, 32)
local COLOR_SLOT_EMPTY_BG = Color3.fromRGB(24, 25, 30)
local COLOR_SLOT_EMPTY_BORDER = Color3.fromRGB(48, 49, 56)
local COLOR_SLOT_UNKNOWN_BG = Color3.fromRGB(48, 28, 30)
local COLOR_SLOT_SELECTED_BG = Color3.fromRGB(78, 66, 38)
local COLOR_SLOT_SELECTED_BORDER = Color3.fromRGB(252, 228, 144)
local COLOR_BAR_BG = Color3.fromRGB(40, 40, 46)
local COLOR_BAR_NORMAL = Color3.fromRGB(206, 164, 86)
local COLOR_BAR_WARN = Color3.fromRGB(232, 162, 58)
local COLOR_BAR_DANGER = Color3.fromRGB(214, 76, 68)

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
	Common = Color3.fromRGB(122, 128, 140),
	Rare = Color3.fromRGB(88, 162, 245),
	MiniBoss = Color3.fromRGB(232, 186, 74),
}
local RARITY_BG_COLORS: { [string]: Color3 } = {
	Common = Color3.fromRGB(34, 36, 42),
	Rare = Color3.fromRGB(28, 42, 62),
	MiniBoss = Color3.fromRGB(54, 44, 24),
}
-- สัญลักษณ์มุมซ้ายบนบอกหมวดไอเทม (อักษร ASCII ที่ฟอนต์ Roblox มีแน่นอน ไม่ใช้ asset id)
local CATEGORY_SYMBOLS: { [string]: string } = {
	Material = "M",
	Enchant = "+",
	Equipment = "E",
	Gem = "G",
	Artifact = "A",
}
local ACTION_ERROR_LABELS: { [string]: string } = {
	inventory_full = "กระเป๋าปลายทางช่องเต็ม",
	overweight = "กระเป๋าปลายทางน้ำหนักเกิน",
	dead = "ไม่สามารถจัดการกระเป๋าได้ขณะตาย",
	bag_not_allowed = "กระเป๋าตีบวกไม่รองรับการย้ายไอเทมหรือแบ่งกอง",
	same_bag = "กระเป๋าต้นทางและปลายทางเดียวกัน",
	not_found = "ไม่พบไอเทมในกระเป๋าแล้ว",
	unknown_item = "ไอเทมไม่รู้จัก ไม่สามารถจัดการได้",
	malformed_entry = "ข้อมูลไอเทมผิดปกติ ไม่สามารถจัดการได้",
	invalid_count = "ต้องมีอย่างน้อย 2 ชิ้นจึงแบ่งครึ่งได้",
	invalid_bag = "กระเป๋าไม่ถูกต้อง",
	wrong_slot = "ไอเทมนี้ไม่สามารถใส่ในช่องที่เลือกได้",
	empty_slot = "ช่องนี้ไม่มีอุปกรณ์ให้ถอด",
	invalid_slot = "ช่องสวมใส่ไม่ถูกต้อง",
	invalid_uid = "ข้อมูลไอเทมไม่ถูกต้อง",
	not_loaded = "ข้อมูลตัวละครยังไม่พร้อมใช้งาน",
}

export type EquipmentBridge = {
	OnToggleRequested: (() -> ())?,
	OnToggleGemRequested: (() -> ())?,
	OnBagOpenChanged: ((isOpen: boolean) -> ())?,
	OnViewportChanged: ((width: number, height: number, isRightAligned: boolean) -> ())?,
	OnSnapshotUpdated: ((snapshot: RemoteProtocol.InventorySnapshotData) -> ())?,
	OnEquipSent: ((slotId: string) -> ())?,
}

type SlotWidget = {
	button: TextButton,
	categoryLabel: TextLabel,
	nameLabel: TextLabel,
	countLabel: TextLabel,
	uid: string?,
}

type TabWidget = {
	button: TextButton,
	underline: Frame,
}

local InventoryController = {
	Name = "InventoryController",
}

local started = false
local bagOpen = false
local panelSuppressed = false
local latestSnapshot: RemoteProtocol.InventorySnapshotData? = nil
local activeTab: RemoteProtocol.BagName = "personal"
local searchQuery = ""
local selectedUid: string? = nil
local preferredEquipSlot: string? = nil
local equipmentBridge: EquipmentBridge? = nil
local confirmDiscardUid: string? = nil
local confirmDiscardCount: number? = nil
local compactLayout = false
local rightAlignedLayout = false
local detailVisible = false
local lastViewportWidth = DEFAULT_VIEWPORT_WIDTH
local lastViewportHeight = DEFAULT_VIEWPORT_HEIGHT
local lastGridViewHeight = 322
local currentGridColumns = GRID_MAX_COLUMNS
local currentGridCellSize = 54

local connections: { RBXScriptConnection } = {}
local openListeners: { (boolean) -> () } = {}
local cameraConn: RBXScriptConnection? = nil
local guiRoot: ScreenGui? = nil
local toggleButton: TextButton? = nil
local panelFrame: Frame? = nil
local panelSizeConstraint: UISizeConstraint? = nil
local headerBarFrame: Frame? = nil
local tabBarFrame: Frame? = nil
local tabWidgets: { [RemoteProtocol.BagName]: TabWidget } = {}
local toolbarFrame: Frame? = nil
local searchBox: TextBox? = nil
local clearSearchButton: TextButton? = nil
local summaryFrameRef: Frame? = nil
local slotsLabel: TextLabel? = nil
local slotsBarFill: Frame? = nil
local weightLabel: TextLabel? = nil
local weightBarFill: Frame? = nil
local goldLabel: TextLabel? = nil
local travelerCoinsLabel: TextLabel? = nil
local gridFrame: ScrollingFrame? = nil
local gridLayoutRef: UIGridLayout? = nil
local slotPool: { SlotWidget } = {}
local detailPanelFrame: Frame? = nil
local detailInfoLabel: TextLabel? = nil
local actionBarFrame: Frame? = nil
local actionBarLayout: UIListLayout? = nil
local moveButton: TextButton? = nil
local equipButton: TextButton? = nil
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

local function getCategorySymbol(def: ItemsConfig.ItemDef?): string
	if def == nil then
		return "?"
	end
	return CATEGORY_SYMBOLS[def.category] or "?"
end

function InventoryController.FormatItemStats(stats: ItemsConfig.ItemStats?): string
	if stats == nil then
		return ""
	end
	local parts: { string } = {}
	local order: { { key: string, label: string } } = {
		{ key = "ap", label = "AP" },
		{ key = "dp", label = "DP" },
		{ key = "accuracy", label = "แม่นยำ" },
		{ key = "evasion", label = "หลบหลีก" },
		{ key = "critScore", label = "คริ" },
	}
	for _, entry in order do
		local value = (stats :: any)[entry.key]
		if type(value) == "number" and value ~= 0 then
			local sign = if value > 0 then "+" else ""
			table.insert(parts, string.format("%s %s%d", entry.label, sign, value))
		end
	end
	return table.concat(parts, " · ")
end

-- หาช่องสวมใส่ปลายทาง: ช่องที่เลือกไว้ถ้าชนิดตรง -> ช่องว่างแรกที่ชนิดตรง -> ช่องแรกที่ชนิดตรง (สลับ)
function InventoryController.ResolveEquipSlot(
	def: ItemsConfig.ItemDef?,
	equipped: { [string]: RemoteProtocol.InventoryItemPayload }?,
	preferredSlot: string?
): string?
	if def == nil or def.equipType == nil then
		return nil
	end
	local function matches(slot: EquipmentConfig.Slot): boolean
		return slot.group == def.category and slot.accepts == def.equipType
	end
	if preferredSlot ~= nil then
		local preferred = EquipmentConfig.BY_ID[preferredSlot]
		if preferred ~= nil and matches(preferred) then
			return preferred.id
		end
	end
	local firstMatch: string? = nil
	for _, slot in EquipmentConfig.SLOTS do
		if matches(slot) then
			if firstMatch == nil then
				firstMatch = slot.id
			end
			if equipped == nil or equipped[slot.id] == nil then
				return slot.id
			end
		end
	end
	return firstMatch
end

local function syncPanelVisibility()
	if panelFrame ~= nil then
		panelFrame.Visible = bagOpen and not panelSuppressed
	end
	if toggleButton ~= nil then
		toggleButton.Visible = not bagOpen
	end
end

local function getActiveBag(): RemoteProtocol.BagSnapshotPayload?
	if latestSnapshot == nil then
		return nil
	end
	return (latestSnapshot :: any)[activeTab]
end

-- กรองไอเทมด้วย plain text (ไม่ใช้ Lua pattern เพื่อรองรับ %, ., [, ], ฯลฯ อย่างปลอดภัย)
local function matchesSearch(item: RemoteProtocol.InventoryItemPayload, query: string): boolean
	if #query == 0 then
		return true
	end
	local needle = string.lower(query)
	local displayName = string.lower(getItemDisplayName(item.itemId))
	return string.find(displayName, needle, 1, true) ~= nil
end

local function getFilteredItems(bag: RemoteProtocol.BagSnapshotPayload?): { RemoteProtocol.InventoryItemPayload }
	if bag == nil then
		return {}
	end
	if #searchQuery == 0 then
		return bag.items
	end
	local out: { RemoteProtocol.InventoryItemPayload } = {}
	for _, item in bag.items do
		if matchesSearch(item, searchQuery) then
			table.insert(out, item)
		end
	end
	return out
end

local function findItemInList(
	items: { RemoteProtocol.InventoryItemPayload },
	uid: string?
): RemoteProtocol.InventoryItemPayload?
	if uid == nil then
		return nil
	end
	for _, item in items do
		if item.uid == uid then
			return item
		end
	end
	return nil
end

local function computeGridGeometry(gridWidth: number): (number, number)
	local innerW = math.max(GRID_MIN_CELL_SIZE * GRID_MIN_COLUMNS, gridWidth - GRID_PADDING_AND_SCROLLBAR)
	local maxFit = math.floor((innerW + GRID_CELL_GAP) / (GRID_MIN_CELL_SIZE + GRID_CELL_GAP))
	local columns = math.clamp(maxFit, GRID_MIN_COLUMNS, GRID_MAX_COLUMNS)
	local rawCell = math.floor((innerW - GRID_CELL_GAP * (columns - 1)) / columns)
	local cellSize = math.clamp(rawCell, GRID_MIN_CELL_SIZE, GRID_MAX_CELL_SIZE)
	return columns, cellSize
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
	btn.BackgroundColor3 = COLOR_SLOT_EMPTY_BG
	btn.BorderSizePixel = 1
	btn.BorderColor3 = COLOR_SLOT_EMPTY_BORDER
	btn.Text = ""
	btn.AutoButtonColor = true
	btn.Parent = gridFrame

	-- สัญลักษณ์หมวดไอเทมมุมซ้ายบน (y = 1..12 ไม่ทับชื่อหรือจำนวนแม้ที่ช่อง 47px)
	local categoryLabel = Instance.new("TextLabel")
	categoryLabel.Name = "CategoryLabel"
	categoryLabel.Size = UDim2.fromOffset(14, 11)
	categoryLabel.Position = UDim2.fromOffset(2, 1)
	categoryLabel.BackgroundTransparency = 1
	categoryLabel.TextColor3 = COLOR_TEXT_MUTED
	categoryLabel.Font = Enum.Font.SourceSansBold
	categoryLabel.TextSize = 10
	categoryLabel.TextXAlignment = Enum.TextXAlignment.Left
	categoryLabel.Text = ""
	categoryLabel.Parent = btn

	-- ชื่อเต็ม 2 บรรทัด (TextWrapped + TextTruncate.AtEnd) เว้นช่วงกลาง y = 12..(H-13) ไม่ทับสัญลักษณ์และจำนวน
	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "NameLabel"
	nameLabel.Size = UDim2.new(1, -4, 1, -25)
	nameLabel.Position = UDim2.fromOffset(2, 12)
	nameLabel.BackgroundTransparency = 1
	nameLabel.TextColor3 = COLOR_TEXT_PRIMARY
	nameLabel.Font = Enum.Font.SourceSansSemibold
	nameLabel.TextSize = 11
	nameLabel.TextWrapped = true
	nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
	nameLabel.TextYAlignment = Enum.TextYAlignment.Top
	nameLabel.Text = ""
	nameLabel.Parent = btn

	local countLabel = Instance.new("TextLabel")
	countLabel.Name = "CountLabel"
	countLabel.Size = UDim2.new(1, -4, 0, 12)
	countLabel.Position = UDim2.new(0, 2, 1, -13)
	countLabel.BackgroundTransparency = 1
	countLabel.TextColor3 = COLOR_GOLD_ACCENT
	countLabel.Font = Enum.Font.SourceSansBold
	countLabel.TextSize = 11
	countLabel.TextXAlignment = Enum.TextXAlignment.Right
	countLabel.Text = ""
	countLabel.Parent = btn

	local widget: SlotWidget = {
		button = btn,
		categoryLabel = categoryLabel,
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

local function applyResponsiveLayout(viewportWidth: number, viewportHeight: number, showDetail: boolean?)
	local safeW = if viewportWidth > 0 then viewportWidth else DEFAULT_VIEWPORT_WIDTH
	local safeH = if viewportHeight > 0 then viewportHeight else DEFAULT_VIEWPORT_HEIGHT
	lastViewportWidth = safeW
	lastViewportHeight = safeH

	local isDetailShown = if showDetail ~= nil then showDetail else detailVisible
	detailVisible = isDetailShown

	compactLayout = safeH < COMPACT_HEIGHT_THRESHOLD
	rightAlignedLayout = (not compactLayout) and safeW >= WIDE_TWO_PANEL_MIN_WIDTH

	local panelWidth: number
	local panelHeight: number
	local gridWidth: number
	if compactLayout then
		panelWidth = math.clamp(math.floor(safeW * 0.88), 320, 640)
		panelHeight = math.clamp(math.floor(safeH * 0.92), 320, 358)
		gridWidth = if isDetailShown then (math.floor(panelWidth * 0.62) - 14) else (panelWidth - 20)
		lastGridViewHeight = math.max(80, panelHeight - 204)
	else
		panelWidth = math.clamp(math.floor(safeW * 0.92), 320, 500)
		panelHeight = math.clamp(math.floor(safeH * 0.88), 320, 620)
		gridWidth = panelWidth - 20
		lastGridViewHeight = math.max(80, panelHeight - (if isDetailShown then 298 else 210))
	end

	local cols, cellSize = computeGridGeometry(gridWidth)
	currentGridColumns = cols
	currentGridCellSize = cellSize

	if
		panelFrame == nil
		or panelSizeConstraint == nil
		or headerBarFrame == nil
		or tabBarFrame == nil
		or toolbarFrame == nil
		or summaryFrameRef == nil
		or gridFrame == nil
		or gridLayoutRef == nil
		or detailPanelFrame == nil
		or detailInfoLabel == nil
		or actionBarFrame == nil
		or actionBarLayout == nil
		or moveButton == nil
		or equipButton == nil
		or splitButton == nil
		or discardButton == nil
		or confirmDiscardButton == nil
		or cancelDiscardButton == nil
	then
		return
	end

	gridLayoutRef.CellSize = UDim2.fromOffset(cellSize, cellSize)
	gridLayoutRef.CellPadding = UDim2.fromOffset(GRID_CELL_GAP, GRID_CELL_GAP)
	detailPanelFrame.Visible = isDetailShown

	-- จอกว้างวางกระเป๋าชิดขวา เหลือพื้นที่ด้านซ้าย ~480px+ สำหรับแผงอุปกรณ์/เจ็มในอนาคต · จอแคบ/เตี้ยอยู่กลาง
	if rightAlignedLayout then
		panelFrame.AnchorPoint = Vector2.new(1, 0.5)
		panelFrame.Position = UDim2.new(1, -24, 0.5, 0)
	else
		panelFrame.AnchorPoint = Vector2.new(0.5, 0.5)
		panelFrame.Position = UDim2.fromScale(0.5, 0.5)
	end

	if compactLayout then
		-- จอเตี้ย (เช่น 844x390): ซ่อนรายละเอียดเมื่อไม่ได้เลือก → ตารางขยายเต็มความกว้างและคำนวณคอลัมน์ใหม่
		panelFrame.Size = UDim2.fromScale(0.88, 0.92)
		panelSizeConstraint.MaxSize = Vector2.new(640, 358)
		headerBarFrame.Size = UDim2.new(1, 0, 0, 40)
		tabBarFrame.Position = UDim2.fromOffset(0, 40)
		toolbarFrame.Position = UDim2.fromOffset(10, 84)
		gridFrame.Position = UDim2.fromOffset(10, 128)
		if isDetailShown then
			gridFrame.Size = UDim2.new(0.62, -14, 1, -204)
			summaryFrameRef.Position = UDim2.new(0, 10, 1, -72)
			summaryFrameRef.Size = UDim2.new(0.62, -14, 0, 66)
		else
			gridFrame.Size = UDim2.new(1, -20, 1, -204)
			summaryFrameRef.Position = UDim2.new(0, 10, 1, -72)
			summaryFrameRef.Size = UDim2.new(1, -20, 0, 66)
		end
		detailPanelFrame.Position = UDim2.new(0.62, 2, 0, 128)
		detailPanelFrame.Size = UDim2.new(0.38, -12, 1, -134)
		detailInfoLabel.Position = UDim2.fromOffset(8, 6)
		detailInfoLabel.Size = UDim2.new(1, -16, 1, -140)
		actionBarFrame.Position = UDim2.new(0, 8, 1, -132)
		actionBarFrame.Size = UDim2.new(1, -16, 0, 128)
		actionBarLayout.FillDirection = Enum.FillDirection.Vertical
		actionBarLayout.Padding = UDim.new(0, 4)
		local btnSize = UDim2.new(1, 0, 0, 40)
		moveButton.Size = btnSize
		equipButton.Size = btnSize
		splitButton.Size = btnSize
		discardButton.Size = btnSize
		confirmDiscardButton.Size = btnSize
		cancelDiscardButton.Size = btnSize
	else
		-- จอปกติ/แนวตั้ง (เช่น 1280x720, 375x812): ซ่อนรายละเอียดเมื่อไม่ได้เลือก → ตารางขยายลงล่างใช้พื้นที่แทน
		panelFrame.Size = UDim2.fromScale(0.92, 0.88)
		panelSizeConstraint.MaxSize = Vector2.new(500, 620)
		headerBarFrame.Size = UDim2.new(1, 0, 0, 44)
		tabBarFrame.Position = UDim2.fromOffset(0, 44)
		toolbarFrame.Position = UDim2.fromOffset(10, 88)
		gridFrame.Position = UDim2.fromOffset(10, 132)
		if isDetailShown then
			gridFrame.Size = UDim2.new(1, -20, 1, -298)
			summaryFrameRef.Position = UDim2.new(0, 10, 1, -162)
			summaryFrameRef.Size = UDim2.new(1, -20, 0, 68)
		else
			gridFrame.Size = UDim2.new(1, -20, 1, -210)
			summaryFrameRef.Position = UDim2.new(0, 10, 1, -74)
			summaryFrameRef.Size = UDim2.new(1, -20, 0, 68)
		end
		detailPanelFrame.Position = UDim2.new(0, 10, 1, -90)
		detailPanelFrame.Size = UDim2.new(1, -20, 0, 84)
		detailInfoLabel.Position = UDim2.fromOffset(8, 4)
		detailInfoLabel.Size = UDim2.new(1, -16, 0, 34)
		actionBarFrame.Position = UDim2.fromOffset(8, 40)
		actionBarFrame.Size = UDim2.new(1, -16, 0, 40)
		actionBarLayout.FillDirection = Enum.FillDirection.Horizontal
		actionBarLayout.Padding = UDim.new(0, 6)
		local btnSize = UDim2.fromOffset(98, 40)
		moveButton.Size = btnSize
		equipButton.Size = btnSize
		splitButton.Size = btnSize
		discardButton.Size = btnSize
		confirmDiscardButton.Size = btnSize
		cancelDiscardButton.Size = btnSize
	end

	if equipmentBridge ~= nil and equipmentBridge.OnViewportChanged ~= nil then
		equipmentBridge.OnViewportChanged(safeW, safeH, rightAlignedLayout)
	end
end

-- เลื่อนตารางให้ช่องที่เลือกยังมองเห็นได้เสมอเมื่อตารางหดตัวตอนเปิดแผงรายละเอียด
local function ensureSelectedSlotVisible(slotIndex: number, preferComputedHeight: boolean?)
	if gridFrame == nil or slotIndex < 1 or currentGridColumns < 1 then
		return
	end
	local row = math.floor((slotIndex - 1) / currentGridColumns)
	local slotTop = 6 + row * (currentGridCellSize + GRID_CELL_GAP)
	local slotBottom = slotTop + currentGridCellSize
	local absSize = gridFrame.AbsoluteSize
	local viewH = if not preferComputedHeight
			and absSize ~= nil
			and absSize.Y > 0
		then absSize.Y
		else lastGridViewHeight
	local currentPos = gridFrame.CanvasPosition
	local curY = if currentPos ~= nil then currentPos.Y else 0
	if slotTop < curY then
		gridFrame.CanvasPosition = Vector2.new(0, math.max(0, slotTop - 6))
	elseif slotBottom > curY + viewH - 6 then
		gridFrame.CanvasPosition = Vector2.new(0, math.max(0, slotBottom - viewH + 6))
	end
end

local function updateSearchControls()
	if clearSearchButton == nil or searchBox == nil then
		return
	end
	local hasQuery = #searchQuery > 0
	clearSearchButton.Visible = hasQuery
	searchBox.Size = if hasQuery then UDim2.new(1, -132, 1, 0) else UDim2.new(1, -88, 1, 0)
end

local function renderDetailPanel()
	if
		detailInfoLabel == nil
		or moveButton == nil
		or equipButton == nil
		or splitButton == nil
		or discardButton == nil
		or confirmDiscardButton == nil
		or cancelDiscardButton == nil
	then
		return
	end

	local bag = getActiveBag()
	local visibleItems = getFilteredItems(bag)
	local item = findItemInList(visibleItems, selectedUid)
	if item == nil then
		selectedUid = nil
		confirmDiscardUid = nil
		confirmDiscardCount = nil
		detailInfoLabel.Text = "แตะช่องไอเทมเพื่อดูรายละเอียด"
		moveButton.Visible = false
		equipButton.Visible = false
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
	local canEquip = activeTab == "personal" and def ~= nil and def.equipType ~= nil and item.count == 1
	local canSplit = canMove and item.count >= 2 and not canEquip
	local canDiscard = def ~= nil
	local isConfirming = canDiscard and confirmDiscardUid == item.uid and confirmDiscardCount == item.count

	if isConfirming then
		-- สลับตำแหน่งให้ปุ่ม "ยกเลิก" มาอยู่ตำแหน่งเดิมของปุ่ม "ทิ้งทั้งกอง" กันแตะรัว 2 ครั้งแล้วของหาย
		detailInfoLabel.Text =
			string.format("ยืนยันทิ้ง %s x%d หรือไม่?", fullName, item.count)
		moveButton.Visible = false
		equipButton.Visible = false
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
		local statText = if def ~= nil then InventoryController.FormatItemStats(def.stats) else ""
		if #statText > 0 then
			detailInfoLabel.Text =
				string.format("%s [%s]  |  %s  |  %d LT", fullName, rarityText, statText, totalWeight)
		else
			detailInfoLabel.Text = string.format(
				"%s [%s]  |  x%d  |  %d LT/ชิ้น (รวม %d LT)",
				fullName,
				rarityText,
				item.count,
				unitWeight,
				totalWeight
			)
		end
		moveButton.Visible = canMove
		if activeTab == "personal" then
			moveButton.Text = "ย้ายไปแฟมิลี่"
		elseif activeTab == "family" then
			moveButton.Text = "ย้ายไปส่วนตัว"
		end
		equipButton.Visible = canEquip
		splitButton.Visible = canSplit
		discardButton.Visible = canDiscard
		confirmDiscardButton.Visible = false
		cancelDiscardButton.Visible = false
	end
end

local function barColorForRatio(ratio: number): Color3
	if ratio >= 0.9 then
		return COLOR_BAR_DANGER
	elseif ratio >= 0.75 then
		return COLOR_BAR_WARN
	end
	return COLOR_BAR_NORMAL
end

local function renderInventory(scrollToSelected: boolean?)
	if
		slotsLabel == nil
		or slotsBarFill == nil
		or weightLabel == nil
		or weightBarFill == nil
		or goldLabel == nil
		or travelerCoinsLabel == nil
		or gridFrame == nil
	then
		return
	end

	-- อัปเดตแท็บพร้อมขีดเส้นใต้สีทองเฉพาะแท็บที่เลือก
	for _, bagKey in TAB_ORDER do
		local widget = tabWidgets[bagKey]
		if widget ~= nil then
			local isActive = bagKey == activeTab
			widget.button.TextColor3 = if isActive then COLOR_TEXT_PRIMARY else COLOR_TEXT_MUTED
			widget.underline.Visible = isActive
		end
	end

	updateSearchControls()

	local snap = latestSnapshot
	if snap == nil then
		slotsLabel.Text = "ช่อง: ..."
		slotsBarFill.Size = UDim2.fromScale(0, 1)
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

	local bag = getActiveBag()
	local visibleItems = getFilteredItems(bag)
	local selectedIndex: number? = nil

	-- ถ้าไอเทมที่เลือกอยู่หายไป ถูกกรองออก หรือจำนวนเปลี่ยนระหว่างรอยืนยัน ให้ล้างการเลือก/การยืนยันทันที
	if selectedUid ~= nil then
		local currentItem: RemoteProtocol.InventoryItemPayload? = nil
		for idx, item in ipairs(visibleItems) do
			if item.uid == selectedUid then
				currentItem = item
				selectedIndex = idx
				break
			end
		end
		if currentItem == nil then
			selectedUid = nil
			confirmDiscardUid = nil
			confirmDiscardCount = nil
		elseif confirmDiscardUid == selectedUid and currentItem.count ~= confirmDiscardCount then
			confirmDiscardUid = nil
			confirmDiscardCount = nil
		end
	end

	-- ซ่อนแผงรายละเอียดเมื่อไม่ได้เลือกไอเทม และขยายตารางใช้พื้นที่นั้นพร้อมคำนวณคอลัมน์ใหม่
	local shouldShowDetail = selectedIndex ~= nil
	local layoutChanged = shouldShowDetail ~= detailVisible
	if layoutChanged then
		applyResponsiveLayout(lastViewportWidth, lastViewportHeight, shouldShowDetail)
	end

	if bag == nil then
		return
	end
	if bag.maxSlots == nil then
		slotsLabel.Text = string.format("ช่อง: %d (ไม่จำกัด)", bag.usedSlots)
		slotsBarFill.Size = UDim2.fromScale(0, 1)
		slotsBarFill.BackgroundColor3 = COLOR_GOLD_ACCENT
	else
		local slotRatio = if bag.maxSlots > 0 then math.clamp(bag.usedSlots / bag.maxSlots, 0, 1) else 0
		slotsLabel.Text = string.format("ช่อง: %d/%d", bag.usedSlots, bag.maxSlots)
		slotsBarFill.Size = UDim2.fromScale(slotRatio, 1)
		slotsBarFill.BackgroundColor3 = barColorForRatio(slotRatio)
	end

	if bag.maxWeight == nil then
		weightLabel.Text = "น้ำหนัก: ไม่จำกัด"
		weightBarFill.Size = UDim2.fromScale(0, 1)
		weightBarFill.BackgroundColor3 = COLOR_GOLD_ACCENT
	else
		local usedW = math.floor(bag.usedWeight + 0.5)
		local maxW = math.floor(bag.maxWeight + 0.5)
		local weightRatio = if maxW > 0 then math.clamp(bag.usedWeight / bag.maxWeight, 0, 1) else 0
		weightLabel.Text = string.format("น้ำหนัก: %d/%d LT", usedW, maxW)
		weightBarFill.Size = UDim2.fromScale(weightRatio, 1)
		weightBarFill.BackgroundColor3 = barColorForRatio(weightRatio)
	end

	local displaySlots = if bag.maxSlots ~= nil
		then bag.maxSlots
		else math.max(MIN_ENCHANT_DISPLAY_SLOTS, #visibleItems + currentGridColumns)

	ensureSlotPoolSize(displaySlots)

	for i = 1, #slotPool do
		local widget = slotPool[i]
		if i > displaySlots then
			widget.button.Visible = false
			widget.uid = nil
		else
			widget.button.Visible = true
			widget.button.LayoutOrder = i
			local item = visibleItems[i]
			if item ~= nil then
				local def = getItemDef(item.itemId)
				local fullName = if def ~= nil then def.name else item.itemId
				local rarityColor = if def ~= nil
					then (RARITY_COLORS[def.rarity] or COLOR_SLOT_EMPTY_BORDER)
					else Color3.fromRGB(170, 96, 96)
				local rarityBg = if def ~= nil
					then (RARITY_BG_COLORS[def.rarity] or COLOR_SLOT_EMPTY_BG)
					else COLOR_SLOT_UNKNOWN_BG
				local isSelected = selectedUid == item.uid

				widget.uid = item.uid
				widget.categoryLabel.Text = getCategorySymbol(def)
				widget.categoryLabel.TextColor3 = if isSelected then COLOR_SLOT_SELECTED_BORDER else rarityColor
				widget.nameLabel.Text = fullName
				widget.countLabel.Text = tostring(item.count)
				widget.button.BackgroundColor3 = if isSelected then COLOR_SLOT_SELECTED_BG else rarityBg
				widget.button.BorderSizePixel = if isSelected then 2 else 1
				widget.button.BorderColor3 = if isSelected then COLOR_SLOT_SELECTED_BORDER else rarityColor
			else
				widget.uid = nil
				widget.categoryLabel.Text = ""
				widget.nameLabel.Text = ""
				widget.countLabel.Text = ""
				widget.button.BackgroundColor3 = COLOR_SLOT_EMPTY_BG
				widget.button.BorderSizePixel = 1
				widget.button.BorderColor3 = COLOR_SLOT_EMPTY_BORDER
			end
		end
	end

	renderDetailPanel()
	-- เลื่อนตารางเฉพาะเมื่อเพิ่งเลือกไอเทมหรือ layout เปลี่ยน (กันตารางเด้งกลับขณะผู้เล่นกำลังเลื่อนดูตอน snapshot ใหม่เข้า)
	if selectedIndex ~= nil and (layoutChanged or scrollToSelected == true) then
		ensureSelectedSlotVisible(selectedIndex, layoutChanged)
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
	screenGui.DisplayOrder = 10
	screenGui.Parent = playerGui

	-- ปุ่มเปิด/ปิดกระเป๋าบนจอ (ขอบขวาช่วงกลางจอ เหนือปุ่มกระโดดมือถือ ไม่ทับรายชื่อผู้เล่น)
	local toggleBtn = Instance.new("TextButton")
	toggleBtn.Name = "ToggleInventoryButton"
	toggleBtn.AnchorPoint = Vector2.new(1, 0.5)
	toggleBtn.Size = UDim2.fromOffset(118, 40)
	toggleBtn.Position = UDim2.new(1, -14, 0.5, 0)
	toggleBtn.BackgroundColor3 = COLOR_PANEL_BG
	toggleBtn.BorderSizePixel = 1
	toggleBtn.BorderColor3 = COLOR_GOLD_ACCENT
	toggleBtn.TextColor3 = COLOR_TEXT_PRIMARY
	toggleBtn.Font = Enum.Font.SourceSansBold
	toggleBtn.TextSize = 16
	toggleBtn.Text = "กระเป๋า [I]"
	toggleBtn.Parent = screenGui

	-- หน้าต่างกระเป๋าหลัก (เป็น Frame อิสระ เผื่อขยับวางแผงอุปกรณ์/เจ็มข้างกันในขั้นถัดไป)
	local panel = Instance.new("Frame")
	panel.Name = "InventoryPanel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromScale(0.92, 0.88)
	panel.BackgroundColor3 = COLOR_PANEL_BG
	panel.BackgroundTransparency = 0.04
	panel.BorderSizePixel = 1
	panel.BorderColor3 = COLOR_PANEL_BORDER
	panel.Visible = false
	panel.Parent = screenGui

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MaxSize = Vector2.new(500, 620)
	sizeConstraint.MinSize = Vector2.new(320, 320)
	sizeConstraint.Parent = panel

	-- 1) หัวหน้าต่างสีทองหม่น + ปุ่มปิด
	local headerBar = Instance.new("Frame")
	headerBar.Name = "HeaderBar"
	headerBar.Size = UDim2.new(1, 0, 0, 44)
	headerBar.Position = UDim2.fromOffset(0, 0)
	headerBar.BackgroundColor3 = COLOR_HEADER_BG
	headerBar.BorderSizePixel = 0
	headerBar.Parent = panel

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Size = UDim2.new(1, -196, 1, 0)
	title.Position = UDim2.fromOffset(12, 0)
	title.BackgroundTransparency = 1
	title.TextColor3 = COLOR_TEXT_PRIMARY
	title.Font = Enum.Font.SourceSansBold
	title.TextSize = 20
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = "กระเป๋า"
	title.Parent = headerBar

	local equipmentBtn = Instance.new("TextButton")
	equipmentBtn.Name = "EquipmentButton"
	equipmentBtn.AnchorPoint = Vector2.new(1, 0.5)
	equipmentBtn.Size = UDim2.fromOffset(72, 40)
	equipmentBtn.Position = UDim2.new(1, -110, 0.5, 0)
	equipmentBtn.BackgroundColor3 = Color3.fromRGB(46, 42, 34)
	equipmentBtn.BorderSizePixel = 1
	equipmentBtn.BorderColor3 = COLOR_GOLD_ACCENT
	equipmentBtn.TextColor3 = COLOR_TEXT_PRIMARY
	equipmentBtn.Font = Enum.Font.SourceSansBold
	equipmentBtn.TextSize = 14
	equipmentBtn.Text = "อุปกรณ์"
	equipmentBtn.Parent = headerBar

	local gemBtn = Instance.new("TextButton")
	gemBtn.Name = "GemButton"
	gemBtn.AnchorPoint = Vector2.new(1, 0.5)
	gemBtn.Size = UDim2.fromOffset(60, 40)
	gemBtn.Position = UDim2.new(1, -46, 0.5, 0)
	gemBtn.BackgroundColor3 = Color3.fromRGB(46, 42, 34)
	gemBtn.BorderSizePixel = 1
	gemBtn.BorderColor3 = COLOR_GOLD_ACCENT
	gemBtn.TextColor3 = COLOR_TEXT_PRIMARY
	gemBtn.Font = Enum.Font.SourceSansBold
	gemBtn.TextSize = 14
	gemBtn.Text = "เจ็ม"
	gemBtn.Parent = headerBar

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

	-- 2) แถวแท็บ 3 แท็บพร้อมขีดเส้นใต้แท็บที่เลือก (สูง 40px)
	local tabBar = Instance.new("Frame")
	tabBar.Name = "TabBar"
	tabBar.Size = UDim2.new(1, 0, 0, 40)
	tabBar.Position = UDim2.fromOffset(0, 44)
	tabBar.BackgroundColor3 = COLOR_TAB_BG
	tabBar.BorderSizePixel = 0
	tabBar.Parent = panel

	local tabDivider = Instance.new("Frame")
	tabDivider.Name = "TabDivider"
	tabDivider.Size = UDim2.new(1, 0, 0, 1)
	tabDivider.Position = UDim2.new(0, 0, 1, -1)
	tabDivider.BackgroundColor3 = COLOR_PANEL_BORDER
	tabDivider.BorderSizePixel = 0
	tabDivider.Parent = tabBar

	local tabButtonsHolder = Instance.new("Frame")
	tabButtonsHolder.Name = "TabButtons"
	tabButtonsHolder.Size = UDim2.new(1, -16, 1, 0)
	tabButtonsHolder.Position = UDim2.fromOffset(8, 0)
	tabButtonsHolder.BackgroundTransparency = 1
	tabButtonsHolder.Parent = tabBar

	local tabLayout = Instance.new("UIListLayout")
	tabLayout.FillDirection = Enum.FillDirection.Horizontal
	tabLayout.Padding = UDim.new(0, 4)
	tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
	tabLayout.Parent = tabButtonsHolder

	table.clear(tabWidgets)
	for index, bagKey in ipairs(TAB_ORDER) do
		local tabBtn = Instance.new("TextButton")
		tabBtn.Name = "Tab_" .. bagKey
		tabBtn.LayoutOrder = index
		tabBtn.Size = UDim2.new(1 / 3, -3, 1, 0)
		tabBtn.BackgroundTransparency = 1
		tabBtn.BorderSizePixel = 0
		tabBtn.TextColor3 = COLOR_TEXT_MUTED
		tabBtn.Font = Enum.Font.SourceSansBold
		tabBtn.TextSize = 14
		tabBtn.Text = TAB_LABELS[bagKey]
		tabBtn.Parent = tabButtonsHolder

		local underline = Instance.new("Frame")
		underline.Name = "Underline"
		underline.Size = UDim2.new(0.84, 0, 0, 2)
		underline.AnchorPoint = Vector2.new(0.5, 1)
		underline.Position = UDim2.new(0.5, 0, 1, -1)
		underline.BackgroundColor3 = COLOR_GOLD_ACCENT
		underline.BorderSizePixel = 0
		underline.Visible = bagKey == activeTab
		underline.Parent = tabBtn

		tabWidgets[bagKey] = {
			button = tabBtn,
			underline = underline,
		}
		table.insert(
			connections,
			tabBtn.Activated:Connect(function()
				InventoryController:SetActiveTab(bagKey)
			end)
		)
	end

	-- 3) แถวเครื่องมือ: ช่องค้นหา (plain text) + ปุ่มล้างค้นหา + ปุ่มจัดเรียง (สูง 40px)
	local toolbar = Instance.new("Frame")
	toolbar.Name = "ToolbarRow"
	toolbar.Size = UDim2.new(1, -20, 0, 40)
	toolbar.Position = UDim2.fromOffset(10, 88)
	toolbar.BackgroundTransparency = 1
	toolbar.Parent = panel

	local searchInput = Instance.new("TextBox")
	searchInput.Name = "SearchBox"
	searchInput.Size = UDim2.new(1, -88, 1, 0)
	searchInput.Position = UDim2.fromOffset(0, 0)
	searchInput.BackgroundColor3 = COLOR_SURFACE_DARK
	searchInput.BorderSizePixel = 1
	searchInput.BorderColor3 = COLOR_PANEL_BORDER
	searchInput.TextColor3 = COLOR_TEXT_PRIMARY
	searchInput.PlaceholderColor3 = COLOR_TEXT_MUTED
	searchInput.PlaceholderText = "ค้นหาชื่อไอเทม..."
	searchInput.Font = Enum.Font.SourceSans
	searchInput.TextSize = 15
	searchInput.TextXAlignment = Enum.TextXAlignment.Left
	searchInput.ClearTextOnFocus = false
	searchInput.Text = ""
	searchInput.Parent = toolbar

	local searchPadding = Instance.new("UIPadding")
	searchPadding.PaddingLeft = UDim.new(0, 10)
	searchPadding.PaddingRight = UDim.new(0, 8)
	searchPadding.Parent = searchInput

	local clearSearchBtn = Instance.new("TextButton")
	clearSearchBtn.Name = "ClearSearchButton"
	clearSearchBtn.Size = UDim2.fromOffset(40, 40)
	clearSearchBtn.Position = UDim2.new(1, -128, 0, 0)
	clearSearchBtn.BackgroundColor3 = Color3.fromRGB(48, 44, 38)
	clearSearchBtn.BorderSizePixel = 1
	clearSearchBtn.BorderColor3 = COLOR_PANEL_BORDER
	clearSearchBtn.TextColor3 = COLOR_TEXT_PRIMARY
	clearSearchBtn.Font = Enum.Font.SourceSansBold
	clearSearchBtn.TextSize = 16
	clearSearchBtn.Text = "X"
	clearSearchBtn.Visible = false
	clearSearchBtn.Parent = toolbar

	local sortBtn = Instance.new("TextButton")
	sortBtn.Name = "SortButton"
	sortBtn.Size = UDim2.fromOffset(82, 40)
	sortBtn.Position = UDim2.new(1, -82, 0, 0)
	sortBtn.BackgroundColor3 = Color3.fromRGB(46, 42, 34)
	sortBtn.BorderSizePixel = 1
	sortBtn.BorderColor3 = COLOR_GOLD_ACCENT
	sortBtn.TextColor3 = COLOR_TEXT_PRIMARY
	sortBtn.Font = Enum.Font.SourceSansBold
	sortBtn.TextSize = 14
	sortBtn.Text = "จัดเรียง"
	sortBtn.Parent = toolbar

	-- 4) ตารางช่องแบบ MMORPG (เลื่อนได้, 8 คอลัมน์บนจอกว้าง, ลดคอลัมน์บนจอแคบ)
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "ItemGrid"
	scroll.Size = UDim2.new(1, -20, 1, -298)
	scroll.Position = UDim2.fromOffset(10, 132)
	scroll.BackgroundColor3 = COLOR_SURFACE_DARK
	scroll.BackgroundTransparency = 0.08
	scroll.BorderSizePixel = 1
	scroll.BorderColor3 = COLOR_SLOT_EMPTY_BORDER
	scroll.CanvasSize = UDim2.fromScale(0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.ScrollBarImageColor3 = COLOR_GOLD_ACCENT
	scroll.Parent = panel

	local gridPadding = Instance.new("UIPadding")
	gridPadding.PaddingTop = UDim.new(0, 6)
	gridPadding.PaddingBottom = UDim.new(0, 6)
	gridPadding.PaddingLeft = UDim.new(0, 6)
	gridPadding.PaddingRight = UDim.new(0, 6)
	gridPadding.Parent = scroll

	local gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellSize = UDim2.fromOffset(54, 54)
	gridLayout.CellPadding = UDim2.fromOffset(GRID_CELL_GAP, GRID_CELL_GAP)
	gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gridLayout.Parent = scroll

	-- 5) ด้านล่าง: แถบช่อง used/max, แถบน้ำหนัก used/max LT, เงิน Gold และเหรียญนักเดินทาง
	local summaryFrame = Instance.new("Frame")
	summaryFrame.Name = "SummaryRow"
	summaryFrame.Size = UDim2.new(1, -20, 0, 68)
	summaryFrame.Position = UDim2.new(0, 10, 1, -162)
	summaryFrame.BackgroundColor3 = COLOR_SURFACE_CARD
	summaryFrame.BorderSizePixel = 1
	summaryFrame.BorderColor3 = COLOR_PANEL_BORDER
	summaryFrame.Parent = panel

	local slotsLbl = Instance.new("TextLabel")
	slotsLbl.Name = "SlotsLabel"
	slotsLbl.Size = UDim2.new(1, -16, 0, 16)
	slotsLbl.Position = UDim2.fromOffset(8, 2)
	slotsLbl.BackgroundTransparency = 1
	slotsLbl.TextColor3 = COLOR_TEXT_PRIMARY
	slotsLbl.Font = Enum.Font.SourceSansSemibold
	slotsLbl.TextSize = 13
	slotsLbl.TextXAlignment = Enum.TextXAlignment.Left
	slotsLbl.Text = "ช่อง: 0/50"
	slotsLbl.Parent = summaryFrame

	local slotsBarBg = Instance.new("Frame")
	slotsBarBg.Name = "SlotsBarBg"
	slotsBarBg.Size = UDim2.new(1, -16, 0, 4)
	slotsBarBg.Position = UDim2.fromOffset(8, 19)
	slotsBarBg.BackgroundColor3 = COLOR_BAR_BG
	slotsBarBg.BorderSizePixel = 0
	slotsBarBg.Parent = summaryFrame

	local slotsFill = Instance.new("Frame")
	slotsFill.Name = "SlotsBarFill"
	slotsFill.Size = UDim2.fromScale(0, 1)
	slotsFill.BackgroundColor3 = COLOR_BAR_NORMAL
	slotsFill.BorderSizePixel = 0
	slotsFill.Parent = slotsBarBg

	local weightLbl = Instance.new("TextLabel")
	weightLbl.Name = "WeightLabel"
	weightLbl.Size = UDim2.new(1, -16, 0, 16)
	weightLbl.Position = UDim2.fromOffset(8, 25)
	weightLbl.BackgroundTransparency = 1
	weightLbl.TextColor3 = COLOR_TEXT_PRIMARY
	weightLbl.Font = Enum.Font.SourceSansSemibold
	weightLbl.TextSize = 13
	weightLbl.TextXAlignment = Enum.TextXAlignment.Left
	weightLbl.Text = "น้ำหนัก: 0/515 LT"
	weightLbl.Parent = summaryFrame

	local weightBarBg = Instance.new("Frame")
	weightBarBg.Name = "WeightBarBg"
	weightBarBg.Size = UDim2.new(1, -16, 0, 4)
	weightBarBg.Position = UDim2.fromOffset(8, 42)
	weightBarBg.BackgroundColor3 = COLOR_BAR_BG
	weightBarBg.BorderSizePixel = 0
	weightBarBg.Parent = summaryFrame

	local weightFill = Instance.new("Frame")
	weightFill.Name = "WeightBarFill"
	weightFill.Size = UDim2.fromScale(0, 1)
	weightFill.BackgroundColor3 = COLOR_BAR_NORMAL
	weightFill.BorderSizePixel = 0
	weightFill.Parent = weightBarBg

	local goldLbl = Instance.new("TextLabel")
	goldLbl.Name = "GoldLabel"
	goldLbl.Size = UDim2.new(0.42, -8, 0, 18)
	goldLbl.Position = UDim2.fromOffset(8, 48)
	goldLbl.BackgroundTransparency = 1
	goldLbl.TextColor3 = Color3.fromRGB(242, 206, 110)
	goldLbl.Font = Enum.Font.SourceSansBold
	goldLbl.TextSize = 13
	goldLbl.TextXAlignment = Enum.TextXAlignment.Left
	goldLbl.Text = "เงิน: 0 Gold"
	goldLbl.Parent = summaryFrame

	-- ยอดเหรียญนักเดินทาง (แสดงอย่างเดียว ไม่มีปุ่มซื้อ/ทางได้/ใช้ในรอบนี้)
	local coinsLbl = Instance.new("TextLabel")
	coinsLbl.Name = "TravelerCoinsLabel"
	coinsLbl.Size = UDim2.new(0.58, -8, 0, 18)
	coinsLbl.Position = UDim2.new(0.42, 0, 0, 48)
	coinsLbl.BackgroundTransparency = 1
	coinsLbl.TextColor3 = Color3.fromRGB(160, 218, 248)
	coinsLbl.Font = Enum.Font.SourceSansBold
	coinsLbl.TextSize = 13
	coinsLbl.TextXAlignment = Enum.TextXAlignment.Right
	coinsLbl.Text = "เหรียญนักเดินทาง: 0"
	coinsLbl.Parent = summaryFrame

	-- 6) แผงรายละเอียดไอเทมที่เลือก + ปุ่มย้าย/ทิ้ง/แบ่งครึ่ง (สูง 40px, ซ่อนเมื่อไม่ได้เลือก)
	local detailPanel = Instance.new("Frame")
	detailPanel.Name = "DetailPanel"
	detailPanel.Size = UDim2.new(1, -20, 0, 84)
	detailPanel.Position = UDim2.new(0, 10, 1, -90)
	detailPanel.BackgroundColor3 = COLOR_SURFACE_CARD
	detailPanel.BorderSizePixel = 1
	detailPanel.BorderColor3 = COLOR_PANEL_BORDER
	detailPanel.Visible = false
	detailPanel.Parent = panel

	local detailLbl = Instance.new("TextLabel")
	detailLbl.Name = "DetailInfo"
	detailLbl.Size = UDim2.new(1, -16, 0, 34)
	detailLbl.Position = UDim2.fromOffset(8, 4)
	detailLbl.BackgroundTransparency = 1
	detailLbl.TextColor3 = COLOR_TEXT_PRIMARY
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
	moveBtn.BackgroundColor3 = Color3.fromRGB(56, 76, 106)
	moveBtn.BorderSizePixel = 0
	moveBtn.TextColor3 = COLOR_TEXT_PRIMARY
	moveBtn.Font = Enum.Font.SourceSansBold
	moveBtn.TextSize = 14
	moveBtn.Text = "ย้ายไปแฟมิลี่"
	moveBtn.Visible = false
	moveBtn.Parent = actionBar

	local discardBtn = Instance.new("TextButton")
	discardBtn.Name = "DiscardButton"
	discardBtn.LayoutOrder = 2
	discardBtn.Size = UDim2.fromOffset(98, 40)
	discardBtn.BackgroundColor3 = Color3.fromRGB(102, 44, 42)
	discardBtn.BorderSizePixel = 0
	discardBtn.TextColor3 = Color3.fromRGB(255, 236, 232)
	discardBtn.Font = Enum.Font.SourceSansBold
	discardBtn.TextSize = 14
	discardBtn.Text = "ทิ้งทั้งกอง"
	discardBtn.Visible = false
	discardBtn.Parent = actionBar

	-- วางปุ่มแบ่งครึ่งและปุ่มใส่หลังปุ่มทิ้ง (LayoutOrder 3) ของ maxStack 1 ไม่แบ่งกองจึงใช้ตำแหน่งเดียวกันโดยไม่ขยับปุ่มทิ้ง
	local splitBtn = Instance.new("TextButton")
	splitBtn.Name = "SplitButton"
	splitBtn.LayoutOrder = 3
	splitBtn.Size = UDim2.fromOffset(98, 40)
	splitBtn.BackgroundColor3 = Color3.fromRGB(82, 68, 42)
	splitBtn.BorderSizePixel = 0
	splitBtn.TextColor3 = COLOR_TEXT_PRIMARY
	splitBtn.Font = Enum.Font.SourceSansBold
	splitBtn.TextSize = 14
	splitBtn.Text = "แบ่งครึ่ง"
	splitBtn.Visible = false
	splitBtn.Parent = actionBar

	local equipBtn = Instance.new("TextButton")
	equipBtn.Name = "EquipButton"
	equipBtn.LayoutOrder = 3
	equipBtn.Size = UDim2.fromOffset(98, 40)
	equipBtn.BackgroundColor3 = Color3.fromRGB(64, 92, 58)
	equipBtn.BorderSizePixel = 0
	equipBtn.TextColor3 = COLOR_TEXT_PRIMARY
	equipBtn.Font = Enum.Font.SourceSansBold
	equipBtn.TextSize = 14
	equipBtn.Text = "ใส่"
	equipBtn.Visible = false
	equipBtn.Parent = actionBar

	local confirmBtn = Instance.new("TextButton")
	confirmBtn.Name = "ConfirmDiscardButton"
	confirmBtn.LayoutOrder = 1
	confirmBtn.Size = UDim2.fromOffset(98, 40)
	confirmBtn.BackgroundColor3 = Color3.fromRGB(168, 46, 42)
	confirmBtn.BorderSizePixel = 0
	confirmBtn.TextColor3 = Color3.fromRGB(255, 240, 236)
	confirmBtn.Font = Enum.Font.SourceSansBold
	confirmBtn.TextSize = 14
	confirmBtn.Text = "ยืนยันทิ้ง"
	confirmBtn.Visible = false
	confirmBtn.Parent = actionBar

	local cancelBtn = Instance.new("TextButton")
	cancelBtn.Name = "CancelDiscardButton"
	cancelBtn.LayoutOrder = 2
	cancelBtn.Size = UDim2.fromOffset(98, 40)
	cancelBtn.BackgroundColor3 = Color3.fromRGB(58, 56, 52)
	cancelBtn.BorderSizePixel = 0
	cancelBtn.TextColor3 = COLOR_TEXT_PRIMARY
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
	toast.BackgroundColor3 = COLOR_PANEL_BG
	toast.BackgroundTransparency = 0.14
	toast.BorderSizePixel = 1
	toast.BorderColor3 = COLOR_GOLD_ACCENT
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
		equipmentBtn.Activated:Connect(function()
			if equipmentBridge ~= nil and equipmentBridge.OnToggleRequested ~= nil then
				equipmentBridge.OnToggleRequested()
			end
		end)
	)
	table.insert(
		connections,
		gemBtn.Activated:Connect(function()
			if equipmentBridge ~= nil and equipmentBridge.OnToggleGemRequested ~= nil then
				equipmentBridge.OnToggleGemRequested()
			end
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
		searchInput:GetPropertyChangedSignal("Text"):Connect(function()
			InventoryController:SetSearchQuery(searchInput.Text)
		end)
	)
	table.insert(
		connections,
		clearSearchBtn.Activated:Connect(function()
			InventoryController:SetSearchQuery("")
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
		equipBtn.Activated:Connect(function()
			InventoryController:RequestEquipSelected()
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
	headerBarFrame = headerBar
	tabBarFrame = tabBar
	toolbarFrame = toolbar
	searchBox = searchInput
	clearSearchButton = clearSearchBtn
	summaryFrameRef = summaryFrame
	slotsLabel = slotsLbl
	slotsBarFill = slotsFill
	weightLabel = weightLbl
	weightBarFill = weightFill
	goldLabel = goldLbl
	travelerCoinsLabel = coinsLbl
	gridFrame = scroll
	gridLayoutRef = gridLayout
	detailPanelFrame = detailPanel
	detailInfoLabel = detailLbl
	actionBarFrame = actionBar
	actionBarLayout = actionLayout
	moveButton = moveBtn
	equipButton = equipBtn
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
		applyResponsiveLayout(DEFAULT_VIEWPORT_WIDTH, DEFAULT_VIEWPORT_HEIGHT)
		return
	end
	local cam = workspace.CurrentCamera
	if cam ~= nil then
		applyResponsiveLayout(cam.ViewportSize.X, cam.ViewportSize.Y)
		cameraConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			applyResponsiveLayout(cam.ViewportSize.X, cam.ViewportSize.Y)
		end)
	else
		applyResponsiveLayout(DEFAULT_VIEWPORT_WIDTH, DEFAULT_VIEWPORT_HEIGHT)
	end
end

function InventoryController:Init()
	started = false
	bagOpen = false
	panelSuppressed = false
	latestSnapshot = nil
	activeTab = "personal"
	searchQuery = ""
	selectedUid = nil
	preferredEquipSlot = nil
	equipmentBridge = nil
	confirmDiscardUid = nil
	confirmDiscardCount = nil
	compactLayout = false
	rightAlignedLayout = false
	detailVisible = false
	lastViewportWidth = DEFAULT_VIEWPORT_WIDTH
	lastViewportHeight = DEFAULT_VIEWPORT_HEIGHT
	lastGridViewHeight = 322
	currentGridColumns = GRID_MAX_COLUMNS
	currentGridCellSize = 54
	toastToken = 0
	table.clear(slotPool)
	table.clear(tabWidgets)
	table.clear(openListeners)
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
				if equipmentBridge ~= nil and equipmentBridge.OnSnapshotUpdated ~= nil then
					equipmentBridge.OnSnapshotUpdated(decoded)
				end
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
			if decoded == nil or decoded.ok then
				return
			end
			local reason = decoded.reason or ""
			local text: string
			if decoded.action == "split" and reason == "inventory_full" then
				text =
					"กระเป๋าช่องเต็ม ไม่สามารถแบ่งครึ่งได้"
			elseif decoded.action == "unequip" and reason == "inventory_full" then
				text = "กระเป๋าส่วนตัวเต็ม ถอดไม่ได้"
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
	bagOpen = false
	panelSuppressed = false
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
	headerBarFrame = nil
	tabBarFrame = nil
	toolbarFrame = nil
	searchBox = nil
	clearSearchButton = nil
	summaryFrameRef = nil
	slotsLabel = nil
	slotsBarFill = nil
	weightLabel = nil
	weightBarFill = nil
	goldLabel = nil
	travelerCoinsLabel = nil
	gridFrame = nil
	gridLayoutRef = nil
	detailPanelFrame = nil
	detailInfoLabel = nil
	actionBarFrame = nil
	actionBarLayout = nil
	moveButton = nil
	equipButton = nil
	splitButton = nil
	discardButton = nil
	confirmDiscardButton = nil
	cancelDiscardButton = nil
	toastLabel = nil
	latestSnapshot = nil
	searchQuery = ""
	selectedUid = nil
	preferredEquipSlot = nil
	equipmentBridge = nil
	confirmDiscardUid = nil
	confirmDiscardCount = nil
	compactLayout = false
	rightAlignedLayout = false
	detailVisible = false
	table.clear(slotPool)
	table.clear(tabWidgets)
	table.clear(openListeners)
end

function InventoryController:SetOpen(isOpen: boolean)
	bagOpen = isOpen
	if not isOpen then
		panelSuppressed = false
		confirmDiscardUid = nil
		confirmDiscardCount = nil
		preferredEquipSlot = nil
		renderDetailPanel()
	end
	syncPanelVisibility()
	if isOpen then
		renderInventory()
	end
	if equipmentBridge ~= nil and equipmentBridge.OnBagOpenChanged ~= nil then
		equipmentBridge.OnBagOpenChanged(isOpen)
	end
	for _, fn in table.clone(openListeners) do
		fn(isOpen)
	end
end

function InventoryController:OnOpenChanged(callback: (boolean) -> ()): () -> ()
	table.insert(openListeners, callback)
	local active = true
	return function()
		if not active then
			return
		end
		active = false
		local idx = table.find(openListeners, callback)
		if idx ~= nil then
			table.remove(openListeners, idx)
		end
	end
end

function InventoryController:IsOpen(): boolean
	return bagOpen
end

function InventoryController:SetPanelSuppressed(suppressed: boolean)
	panelSuppressed = suppressed
	syncPanelVisibility()
end

function InventoryController:SetEquipmentBridge(bridge: EquipmentBridge?)
	equipmentBridge = bridge
end

function InventoryController:SetPreferredEquipSlot(slotId: string?)
	preferredEquipSlot = slotId
end

function InventoryController:GetPreferredEquipSlot(): string?
	return preferredEquipSlot
end

function InventoryController:Toggle()
	self:SetOpen(not bagOpen)
end

function InventoryController:SetActiveTab(tab: RemoteProtocol.BagName)
	if TAB_LABELS[tab] == nil or tab == activeTab then
		return
	end
	activeTab = tab
	searchQuery = ""
	if searchBox ~= nil and searchBox.Text ~= "" then
		searchBox.Text = ""
	end
	selectedUid = nil
	confirmDiscardUid = nil
	confirmDiscardCount = nil
	renderInventory()
end

function InventoryController:SetSearchQuery(query: string)
	local nextQuery = if type(query) == "string" then query else ""
	if searchBox ~= nil and searchBox.Text ~= nextQuery then
		searchBox.Text = nextQuery
	end
	if nextQuery == searchQuery then
		return
	end
	searchQuery = nextQuery
	renderInventory()
end

function InventoryController:GetSearchQuery(): string
	return searchQuery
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
	renderInventory(uid ~= nil)
end

function InventoryController:RequestEquipSelected()
	if selectedUid == nil or activeTab ~= "personal" then
		return
	end
	if confirmDiscardUid ~= nil then
		confirmDiscardUid = nil
		confirmDiscardCount = nil
		renderDetailPanel()
	end
	local bag = getActiveBag()
	local visibleItems = getFilteredItems(bag)
	local item = findItemInList(visibleItems, selectedUid)
	if item == nil or item.count ~= 1 then
		return
	end
	local def = getItemDef(item.itemId)
	local equipped = if latestSnapshot ~= nil then latestSnapshot.equipped else nil
	local targetSlot = InventoryController.ResolveEquipSlot(def, equipped, preferredEquipSlot)
	if targetSlot == nil then
		return
	end
	local equipRemote = Remotes.Get("EquipIntent")
	equipRemote:FireServer(RemoteProtocol.BuildEquipIntent(item.uid, targetSlot))
	if equipmentBridge ~= nil and equipmentBridge.OnEquipSent ~= nil then
		equipmentBridge.OnEquipSent(targetSlot)
	end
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
	if selectedUid == nil or activeTab == "enchant" then
		return
	end
	-- ยกเลิกการยืนยันทิ้งทันทีหากกดแบ่งครึ่งระหว่างรอยืนยัน
	if confirmDiscardUid ~= nil then
		confirmDiscardUid = nil
		confirmDiscardCount = nil
		renderDetailPanel()
	end
	local bag = getActiveBag()
	local visibleItems = getFilteredItems(bag)
	local item = findItemInList(visibleItems, selectedUid)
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
	local visibleItems = getFilteredItems(bag)
	local item = findItemInList(visibleItems, selectedUid)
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
	local visibleItems = getFilteredItems(bag)
	local item = findItemInList(visibleItems, selectedUid)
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

function InventoryController:UpdateLayoutForViewport(width: number, height: number)
	applyResponsiveLayout(width, height)
end

function InventoryController:IsCompactLayout(): boolean
	return compactLayout
end

function InventoryController:IsRightAligned(): boolean
	return rightAlignedLayout
end

function InventoryController:IsDetailVisible(): boolean
	return detailVisible
end

function InventoryController:GetGridColumns(): number
	return currentGridColumns
end

function InventoryController:GetGridCellSize(): number
	return currentGridCellSize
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
