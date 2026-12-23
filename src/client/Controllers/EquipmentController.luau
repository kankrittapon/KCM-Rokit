--!strict
--[[
	EquipmentController — หน้าสวมใส่อุปกรณ์และเจ็ม (แผงเดียว 2 หน้า เปิดคู่กับกระเป๋า, docs/INTERFACES.md §2, §3.4)

	- แผงเดียว 2 หน้า: "อุปกรณ์" (13 ช่องวงรอบ + หินเสริมสถานะตรงกลาง + อาร์ติแฟกต์ซ้าย/ขวา) และ "เจ็ม" (16 ช่องลายสมมาตร)
	- จอกว้าง (IsRightAligned): เปิดคู่กระเป๋าอยู่ด้านซ้ายไม่ทับกัน · จอแคบ/เตี้ย: แทนที่กระเป๋าพร้อมปุ่มกลับไปกระเป๋า
	- แสดงค่าสถานะ AP, DP, ความแม่นยำ, หลบหลีก จาก StatsController โดยตรง (ห้ามคำนวณเอง)
	- หน้าเจ็มแสดงผลรวมค่าสถานะจากเจ็มที่ใส่ (อ่านจาก Items เพื่อแสดงผลอย่างเดียว)
	- ส่งได้แค่ intent (UnequipIntent) ห้ามแก้ state เองก่อน Server ส่ง snapshot ใหม่
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local EquipmentConfig = require(Shared:WaitForChild("Config"):WaitForChild("Equipment") :: ModuleScript)
local ItemsConfig = require(Shared:WaitForChild("Config"):WaitForChild("Items") :: ModuleScript)
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local RemoteProtocol = require(Shared:WaitForChild("Net"):WaitForChild("RemoteProtocol") :: ModuleScript)

local ControllersFolder = script.Parent :: Instance
local InventoryController = require(ControllersFolder:WaitForChild("InventoryController") :: ModuleScript)
local StatsController = require(ControllersFolder:WaitForChild("StatsController") :: ModuleScript)

export type EquipmentPage = "equipment" | "gems"

export type SlotRect = {
	id: string,
	x: number,
	y: number,
	size: number,
}

export type PanelLayout = {
	compact: boolean,
	sideBySide: boolean,
	panelX: number,
	panelY: number,
	panelWidth: number,
	panelHeight: number,
	canvasWidth: number,
	canvasHeight: number,
	equipmentSlots: { SlotRect },
	gemSlots: { SlotRect },
}

export type GemStatTotals = {
	ap: number,
	dp: number,
	accuracy: number,
	evasion: number,
	critScore: number,
}

type SlotWidget = {
	slot: EquipmentConfig.Slot,
	button: TextButton,
	nameLabel: TextLabel,
	subLabel: TextLabel,
}

type PageTabWidget = {
	button: TextButton,
	underline: Frame,
}

local COMPACT_HEIGHT_THRESHOLD = 450
local WIDE_TWO_PANEL_MIN_WIDTH = 1040
local INVENTORY_WIDE_WIDTH = 500
local INVENTORY_RIGHT_MARGIN = 24
local PANEL_GAP = 16
local DEFAULT_VIEWPORT_WIDTH = 1280
local DEFAULT_VIEWPORT_HEIGHT = 720

-- ชุดสีเดียวกับกระเป๋า (พื้นเทาเข้มเกือบดำ หัวทองหม่น เน้นทอง)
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
local COLOR_SLOT_EMPTY_BORDER = Color3.fromRGB(56, 58, 66)
local COLOR_SLOT_SELECTED_BG = Color3.fromRGB(78, 66, 38)
local COLOR_SLOT_SELECTED_BORDER = Color3.fromRGB(252, 228, 144)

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

-- ลำดับ 13 ช่องวงรอบ (เริ่มจากซ้ายบนตามเข็มนาฬิกา: หมวก/เกราะด้านบน, แหวนขวา, อาวุธด้านล่าง, ต่างหูซ้าย)
local RING_SLOT_ORDER: { string } = {
	"Helmet",
	"Armor",
	"Ring1",
	"Ring2",
	"Gloves",
	"Necklace",
	"SubWeapon",
	"AwakeningWeapon",
	"MainWeapon",
	"Belt",
	"Shoes",
	"Earring2",
	"Earring1",
}

local PAGE_ORDER: { EquipmentPage } = { "equipment", "gems" }
local PAGE_LABELS: { [EquipmentPage]: string } = {
	equipment = "อุปกรณ์",
	gems = "เจ็ม",
}

local EquipmentController = {
	Name = "EquipmentController",
}

local started = false
local isOpen = false
local activePage: EquipmentPage = "equipment"
local selectedSlotId: string? = nil
local lastViewportWidth = DEFAULT_VIEWPORT_WIDTH
local lastViewportHeight = DEFAULT_VIEWPORT_HEIGHT
local latestEquipped: { [string]: RemoteProtocol.InventoryItemPayload } = {}

local connections: { RBXScriptConnection } = {}
local statsUnsub: (() -> ())? = nil

local guiRoot: ScreenGui? = nil
local panelFrame: Frame? = nil
local headerBarFrame: Frame? = nil
local titleLabel: TextLabel? = nil
local backToBagButton: TextButton? = nil
local pageTabBarFrame: Frame? = nil
local pageTabWidgets: { [EquipmentPage]: PageTabWidget } = {}
local slotCanvasFrame: Frame? = nil
local statsSummaryFrame: Frame? = nil
local statsTitleLabel: TextLabel? = nil
local apValueLabel: TextLabel? = nil
local dpValueLabel: TextLabel? = nil
local accValueLabel: TextLabel? = nil
local evaValueLabel: TextLabel? = nil
local detailCardFrame: Frame? = nil
local detailInfoLabel: TextLabel? = nil
local unequipButton: TextButton? = nil
local slotWidgets: { [string]: SlotWidget } = {}

local function formatItemStats(stats: ItemsConfig.ItemStats?): string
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

-- รวมค่าสถานะจากเจ็มที่ใส่เพื่อแสดงผลบนหน้าเจ็มเท่านั้น (อ่านจาก Items, ไม่คำนวณสถานะตัวละคร)
function EquipmentController.ComputeGemStats(
	equipped: { [string]: RemoteProtocol.InventoryItemPayload }?
): GemStatTotals
	local totals: GemStatTotals = { ap = 0, dp = 0, accuracy = 0, evasion = 0, critScore = 0 }
	if equipped == nil then
		return totals
	end
	for _, slot in EquipmentConfig.SLOTS do
		if slot.group == "Gem" then
			local entry = equipped[slot.id]
			if entry ~= nil then
				local def = ItemsConfig.DEFINITIONS[entry.itemId]
				local stats = if def ~= nil then def.stats else nil
				if stats ~= nil then
					totals.ap += stats.ap or 0
					totals.dp += stats.dp or 0
					totals.accuracy += stats.accuracy or 0
					totals.evasion += stats.evasion or 0
					totals.critScore += stats.critScore or 0
				end
			end
		end
	end
	return totals
end

-- คำนวณกรอบแผงและตำแหน่งช่องทั้ง 32 ช่องแบบบริสุทธิ์ (เทสต์ตรวจไม่ทับ/ไม่ล้นได้บนทุกขนาดจอ)
function EquipmentController.ComputeLayout(viewportWidth: number, viewportHeight: number): PanelLayout
	local safeW = if viewportWidth > 0 then viewportWidth else DEFAULT_VIEWPORT_WIDTH
	local safeH = if viewportHeight > 0 then viewportHeight else DEFAULT_VIEWPORT_HEIGHT
	local compact = safeH < COMPACT_HEIGHT_THRESHOLD
	local sideBySide = (not compact) and safeW >= WIDE_TWO_PANEL_MIN_WIDTH

	local panelWidth: number
	local panelHeight: number
	local panelX: number
	local panelY: number
	local canvasWidth: number
	local canvasHeight: number

	if compact then
		panelWidth = math.clamp(math.floor(safeW * 0.90), 340, 740)
		panelHeight = math.clamp(math.floor(safeH * 0.92), 320, 358)
		panelX = math.floor((safeW - panelWidth) / 2)
		panelY = math.floor((safeH - panelHeight) / 2)
		canvasWidth = math.max(320, math.floor(panelWidth * 0.59) - 10)
		canvasHeight = panelHeight - 54
	elseif sideBySide then
		local maxLeftWidth = safeW - INVENTORY_WIDE_WIDTH - INVENTORY_RIGHT_MARGIN - PANEL_GAP - 20
		panelWidth = math.clamp(maxLeftWidth, 340, 480)
		panelHeight = math.clamp(math.floor(safeH * 0.88), 320, 620)
		panelX = safeW - INVENTORY_WIDE_WIDTH - INVENTORY_RIGHT_MARGIN - PANEL_GAP - panelWidth
		panelY = math.floor((safeH - panelHeight) / 2)
		canvasWidth = panelWidth - 16
		canvasHeight = panelHeight - 238
	else
		panelWidth = math.clamp(math.floor(safeW * 0.95), 340, 480)
		panelHeight = math.clamp(math.floor(safeH * 0.88), 320, 620)
		panelX = math.floor((safeW - panelWidth) / 2)
		panelY = math.floor((safeH - panelHeight) / 2)
		canvasWidth = panelWidth - 16
		canvasHeight = panelHeight - 238
	end

	local minDim = math.min(canvasWidth, canvasHeight)
	local slotSize = math.clamp(math.floor(minDim / 7.6), 40, 48)
	local half = slotSize / 2
	local cx = canvasWidth / 2
	local cy = canvasHeight / 2
	local maxRx = math.floor((canvasWidth - slotSize) / 2) - 4
	local maxRy = math.floor((canvasHeight - slotSize) / 2) - 4

	-- หน้าอุปกรณ์: 13 ช่องวงรอบ + หินเสริมสถานะตรงกลาง + อาร์ติแฟกต์ซ้าย/ขวา
	local eqRx = math.min(maxRx, math.floor(maxRy * 1.32))
	local eqRy = math.min(maxRy, math.floor(maxRx * 1.08))
	local equipmentSlots: { SlotRect } = {}
	for index, slotId in ipairs(RING_SLOT_ORDER) do
		local angle = -math.pi / 2 + (index - 1.5) * (2 * math.pi / #RING_SLOT_ORDER)
		local x = math.floor(cx + eqRx * math.cos(angle) - half + 0.5)
		local y = math.floor(cy + eqRy * math.sin(angle) - half + 0.5)
		table.insert(equipmentSlots, { id = slotId, x = x, y = y, size = slotSize })
	end
	local centerX = math.floor(cx - half + 0.5)
	local centerY = math.floor(cy - half + 0.5)
	local artifactStep = slotSize + 6
	table.insert(equipmentSlots, { id = "StatusStone", x = centerX, y = centerY, size = slotSize })
	table.insert(equipmentSlots, { id = "Artifact1", x = centerX - artifactStep, y = centerY, size = slotSize })
	table.insert(equipmentSlots, { id = "Artifact2", x = centerX + artifactStep, y = centerY, size = slotSize })

	-- หน้าเจ็ม: วงใน 4 ช่อง (ลายสี่เหลี่ยมสมมาตร) + วงนอก 12 ช่อง (ลายนาฬิกา) = 16 ช่อง
	local gemRx = math.min(maxRx, math.floor(maxRy * 1.28))
	local gemRy = math.min(maxRy, math.floor(maxRx * 1.08))
	local rInX = math.max(math.floor(slotSize * 0.95), math.floor(gemRx * 0.36))
	local rInY = math.max(math.floor(slotSize * 0.95), math.floor(gemRy * 0.36))
	local gemSlots: { SlotRect } = {}
	for i = 1, 4 do
		local angle = -math.pi / 4 + (i - 1) * (math.pi / 2)
		local x = math.floor(cx + rInX * math.cos(angle) - half + 0.5)
		local y = math.floor(cy + rInY * math.sin(angle) - half + 0.5)
		table.insert(gemSlots, { id = "Gem" .. tostring(i), x = x, y = y, size = slotSize })
	end
	for i = 1, 12 do
		local angle = -math.pi / 2 + (i - 1) * (2 * math.pi / 12)
		local x = math.floor(cx + gemRx * math.cos(angle) - half + 0.5)
		local y = math.floor(cy + gemRy * math.sin(angle) - half + 0.5)
		table.insert(gemSlots, { id = "Gem" .. tostring(i + 4), x = x, y = y, size = slotSize })
	end

	return {
		compact = compact,
		sideBySide = sideBySide,
		panelX = panelX,
		panelY = panelY,
		panelWidth = panelWidth,
		panelHeight = panelHeight,
		canvasWidth = canvasWidth,
		canvasHeight = canvasHeight,
		equipmentSlots = equipmentSlots,
		gemSlots = gemSlots,
	}
end

local function isSlotOnPage(slot: EquipmentConfig.Slot, page: EquipmentPage): boolean
	if page == "gems" then
		return slot.group == "Gem"
	end
	return slot.group == "Equipment" or slot.group == "Artifact"
end

local function renderStatsSummary()
	if
		statsTitleLabel == nil
		or apValueLabel == nil
		or dpValueLabel == nil
		or accValueLabel == nil
		or evaValueLabel == nil
	then
		return
	end

	if activePage == "gems" then
		local totals = EquipmentController.ComputeGemStats(latestEquipped)
		statsTitleLabel.Text = "รวมค่าสถานะจากเจ็ม"
		apValueLabel.Text = string.format("AP +%d", totals.ap)
		dpValueLabel.Text = string.format("DP +%d", totals.dp)
		accValueLabel.Text = string.format("ความแม่นยำ +%d", totals.accuracy)
		evaValueLabel.Text = string.format("หลบหลีก +%d", totals.evasion)
		return
	end

	-- หน้าอุปกรณ์อ่านจาก StatsController โดยตรง (ห้ามคำนวณเอง)
	statsTitleLabel.Text = "ค่าสถานะตัวละคร"
	local snap = StatsController:GetSnapshot()
	if snap == nil then
		apValueLabel.Text = "AP: -"
		dpValueLabel.Text = "DP: -"
		accValueLabel.Text = "ความแม่นยำ: -"
		evaValueLabel.Text = "หลบหลีก: -"
	else
		apValueLabel.Text = string.format("AP: %d", snap.ap)
		dpValueLabel.Text = string.format("DP: %d", snap.dp)
		accValueLabel.Text = string.format("ความแม่นยำ: %d", snap.accuracy)
		evaValueLabel.Text = string.format("หลบหลีก: %d", snap.evasion)
	end
end

local function renderDetailCard()
	if detailInfoLabel == nil or unequipButton == nil then
		return
	end
	if selectedSlotId == nil then
		detailInfoLabel.Text =
			"แตะช่องเพื่อดูรายละเอียด หรือเลือกช่องปลายทาง"
		unequipButton.Visible = false
		return
	end
	local slot = EquipmentConfig.BY_ID[selectedSlotId]
	if slot == nil or not isSlotOnPage(slot, activePage) then
		detailInfoLabel.Text =
			"แตะช่องเพื่อดูรายละเอียด หรือเลือกช่องปลายทาง"
		unequipButton.Visible = false
		return
	end

	local entry = latestEquipped[slot.id]
	if entry == nil then
		detailInfoLabel.Text = string.format(
			"ช่องว่าง: %s — เลือกไอเทมในกระเป๋าส่วนตัวแล้วกด ใส่",
			slot.name
		)
		unequipButton.Visible = false
		return
	end

	local def = ItemsConfig.DEFINITIONS[entry.itemId]
	local itemName = if def ~= nil then def.name else entry.itemId
	local rarityText = if def ~= nil then (RARITY_LABELS[def.rarity] or def.rarity) else "ไม่รู้จัก"
	local statText = if def ~= nil then formatItemStats(def.stats) else ""
	if #statText > 0 then
		detailInfoLabel.Text = string.format("%s: %s [%s]  |  %s", slot.name, itemName, rarityText, statText)
	else
		detailInfoLabel.Text = string.format("%s: %s [%s]", slot.name, itemName, rarityText)
	end
	unequipButton.Visible = true
end

local function renderSlots()
	for _, pageKey in PAGE_ORDER do
		local widget = pageTabWidgets[pageKey]
		if widget ~= nil then
			local isActive = pageKey == activePage
			widget.button.TextColor3 = if isActive then COLOR_TEXT_PRIMARY else COLOR_TEXT_MUTED
			widget.underline.Visible = isActive
		end
	end

	if titleLabel ~= nil then
		titleLabel.Text = PAGE_LABELS[activePage]
	end

	for _, slot in EquipmentConfig.SLOTS do
		local widget = slotWidgets[slot.id]
		if widget ~= nil then
			local onPage = isSlotOnPage(slot, activePage)
			widget.button.Visible = onPage
			if onPage then
				local entry = latestEquipped[slot.id]
				local isSelected = selectedSlotId == slot.id
				if entry ~= nil then
					local def = ItemsConfig.DEFINITIONS[entry.itemId]
					local itemName = if def ~= nil then def.name else entry.itemId
					local rarityColor = if def ~= nil
						then (RARITY_COLORS[def.rarity] or COLOR_SLOT_EMPTY_BORDER)
						else Color3.fromRGB(170, 96, 96)
					local rarityBg = if def ~= nil
						then (RARITY_BG_COLORS[def.rarity] or COLOR_SLOT_EMPTY_BG)
						else Color3.fromRGB(48, 28, 30)

					widget.nameLabel.Text = itemName
					widget.nameLabel.TextColor3 = COLOR_TEXT_PRIMARY
					widget.subLabel.Text = if def ~= nil then formatItemStats(def.stats) else ""
					widget.subLabel.TextColor3 = COLOR_GOLD_ACCENT
					widget.button.BackgroundColor3 = if isSelected then COLOR_SLOT_SELECTED_BG else rarityBg
					widget.button.BorderSizePixel = if isSelected then 2 else 1
					widget.button.BorderColor3 = if isSelected then COLOR_SLOT_SELECTED_BORDER else rarityColor
				else
					widget.nameLabel.Text = slot.name
					widget.nameLabel.TextColor3 = COLOR_TEXT_MUTED
					widget.subLabel.Text = ""
					widget.button.BackgroundColor3 = if isSelected then COLOR_SLOT_SELECTED_BG else COLOR_SLOT_EMPTY_BG
					widget.button.BorderSizePixel = if isSelected then 2 else 1
					widget.button.BorderColor3 = if isSelected
						then COLOR_SLOT_SELECTED_BORDER
						else COLOR_SLOT_EMPTY_BORDER
				end
			end
		end
	end

	renderStatsSummary()
	renderDetailCard()
end

local function applyLayout(viewportWidth: number, viewportHeight: number)
	lastViewportWidth = if viewportWidth > 0 then viewportWidth else DEFAULT_VIEWPORT_WIDTH
	lastViewportHeight = if viewportHeight > 0 then viewportHeight else DEFAULT_VIEWPORT_HEIGHT

	local layout = EquipmentController.ComputeLayout(lastViewportWidth, lastViewportHeight)

	if
		panelFrame == nil
		or headerBarFrame == nil
		or titleLabel == nil
		or backToBagButton == nil
		or pageTabBarFrame == nil
		or slotCanvasFrame == nil
		or statsSummaryFrame == nil
		or detailCardFrame == nil
		or detailInfoLabel == nil
		or unequipButton == nil
	then
		return
	end

	panelFrame.AnchorPoint = Vector2.new(0, 0)
	panelFrame.Position = UDim2.fromOffset(layout.panelX, layout.panelY)
	panelFrame.Size = UDim2.fromOffset(layout.panelWidth, layout.panelHeight)

	backToBagButton.Visible = not layout.sideBySide
	titleLabel.Size = if layout.sideBySide then UDim2.new(1, -56, 1, 0) else UDim2.new(1, -168, 1, 0)

	if layout.compact then
		local rightX = layout.canvasWidth + 16
		local rightW = layout.panelWidth - rightX - 8
		headerBarFrame.Size = UDim2.new(1, 0, 0, 40)
		slotCanvasFrame.Position = UDim2.fromOffset(8, 46)
		slotCanvasFrame.Size = UDim2.fromOffset(layout.canvasWidth, layout.canvasHeight)

		pageTabBarFrame.Position = UDim2.fromOffset(rightX, 46)
		pageTabBarFrame.Size = UDim2.fromOffset(rightW, 40)

		statsSummaryFrame.Position = UDim2.fromOffset(rightX, 92)
		statsSummaryFrame.Size = UDim2.fromOffset(rightW, 96)

		detailCardFrame.Position = UDim2.fromOffset(rightX, 194)
		detailCardFrame.Size = UDim2.fromOffset(rightW, layout.panelHeight - 202)
		detailInfoLabel.Position = UDim2.fromOffset(8, 6)
		detailInfoLabel.Size = UDim2.new(1, -16, 1, -54)
		unequipButton.AnchorPoint = Vector2.new(0, 1)
		unequipButton.Position = UDim2.new(0, 8, 1, -6)
		unequipButton.Size = UDim2.new(1, -16, 0, 40)
	else
		headerBarFrame.Size = UDim2.new(1, 0, 0, 44)
		pageTabBarFrame.Position = UDim2.fromOffset(0, 44)
		pageTabBarFrame.Size = UDim2.new(1, 0, 0, 40)

		slotCanvasFrame.Position = UDim2.fromOffset(8, 90)
		slotCanvasFrame.Size = UDim2.fromOffset(layout.canvasWidth, layout.canvasHeight)

		local statsY = 90 + layout.canvasHeight + 6
		statsSummaryFrame.Position = UDim2.fromOffset(8, statsY)
		statsSummaryFrame.Size = UDim2.fromOffset(layout.panelWidth - 16, 56)

		local detailY = statsY + 62
		detailCardFrame.Position = UDim2.fromOffset(8, detailY)
		detailCardFrame.Size = UDim2.fromOffset(layout.panelWidth - 16, math.max(72, layout.panelHeight - detailY - 8))
		detailInfoLabel.Position = UDim2.fromOffset(8, 6)
		detailInfoLabel.Size = UDim2.new(1, -104, 1, -12)
		unequipButton.AnchorPoint = Vector2.new(1, 0.5)
		unequipButton.Position = UDim2.new(1, -8, 0.5, 0)
		unequipButton.Size = UDim2.fromOffset(86, 40)
	end

	for _, rect in layout.equipmentSlots do
		local widget = slotWidgets[rect.id]
		if widget ~= nil then
			widget.button.Position = UDim2.fromOffset(rect.x, rect.y)
			widget.button.Size = UDim2.fromOffset(rect.size, rect.size)
		end
	end
	for _, rect in layout.gemSlots do
		local widget = slotWidgets[rect.id]
		if widget ~= nil then
			widget.button.Position = UDim2.fromOffset(rect.x, rect.y)
			widget.button.Size = UDim2.fromOffset(rect.size, rect.size)
		end
	end

	-- ซิงก์การแทนที่กระเป๋าเมื่อหมุน/เปลี่ยนขนาดจอขณะที่แผงอุปกรณ์เปิดอยู่
	if isOpen then
		InventoryController:SetPanelSuppressed(not layout.sideBySide)
	end
end

local function onSlotClicked(slot: EquipmentConfig.Slot)
	selectedSlotId = slot.id
	InventoryController:SetPreferredEquipSlot(slot.id)

	local entry = latestEquipped[slot.id]
	local sideBySide = InventoryController:IsRightAligned()
	-- จอแคบ/เตี้ย: แตะช่องว่างแล้วพากลับไปกระเป๋าส่วนตัวโดยจำช่องไว้
	if entry == nil and not sideBySide then
		isOpen = false
		if panelFrame ~= nil then
			panelFrame.Visible = false
		end
		InventoryController:SetActiveTab("personal")
		InventoryController:SetPanelSuppressed(false)
		return
	end

	renderSlots()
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

	-- DisplayOrder = 9: อยู่เหนือแชต (0), ใต้ LootToast ใน InventoryGui (10) และใต้หน้าต่างเกิดใหม่ (20)
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "EquipmentGui"
	screenGui.ResetOnSpawn = false
	screenGui.DisplayOrder = 9
	screenGui.Parent = playerGui

	local panel = Instance.new("Frame")
	panel.Name = "EquipmentPanel"
	panel.BackgroundColor3 = COLOR_PANEL_BG
	panel.BackgroundTransparency = 0.04
	panel.BorderSizePixel = 1
	panel.BorderColor3 = COLOR_PANEL_BORDER
	panel.Visible = false
	panel.Parent = screenGui

	-- 1) หัวหน้าต่างสีทองหม่น + ปุ่มกลับไปกระเป๋า (จอแคบ) + ปุ่มปิด
	local headerBar = Instance.new("Frame")
	headerBar.Name = "HeaderBar"
	headerBar.Size = UDim2.new(1, 0, 0, 44)
	headerBar.Position = UDim2.fromOffset(0, 0)
	headerBar.BackgroundColor3 = COLOR_HEADER_BG
	headerBar.BorderSizePixel = 0
	headerBar.Parent = panel

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Size = UDim2.new(1, -56, 1, 0)
	title.Position = UDim2.fromOffset(14, 0)
	title.BackgroundTransparency = 1
	title.TextColor3 = COLOR_TEXT_PRIMARY
	title.Font = Enum.Font.SourceSansBold
	title.TextSize = 20
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = "อุปกรณ์"
	title.Parent = headerBar

	local backBtn = Instance.new("TextButton")
	backBtn.Name = "BackToBagButton"
	backBtn.AnchorPoint = Vector2.new(1, 0.5)
	backBtn.Size = UDim2.fromOffset(112, 40)
	backBtn.Position = UDim2.new(1, -48, 0.5, 0)
	backBtn.BackgroundColor3 = Color3.fromRGB(46, 42, 34)
	backBtn.BorderSizePixel = 1
	backBtn.BorderColor3 = COLOR_GOLD_ACCENT
	backBtn.TextColor3 = COLOR_TEXT_PRIMARY
	backBtn.Font = Enum.Font.SourceSansBold
	backBtn.TextSize = 14
	backBtn.Text = "กลับไปกระเป๋า"
	backBtn.Visible = false
	backBtn.Parent = headerBar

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

	-- 2) แถบสลับ 2 หน้า: อุปกรณ์ | เจ็ม
	local pageTabBar = Instance.new("Frame")
	pageTabBar.Name = "PageTabBar"
	pageTabBar.Size = UDim2.new(1, 0, 0, 40)
	pageTabBar.Position = UDim2.fromOffset(0, 44)
	pageTabBar.BackgroundColor3 = COLOR_TAB_BG
	pageTabBar.BorderSizePixel = 0
	pageTabBar.Parent = panel

	local tabLayout = Instance.new("UIListLayout")
	tabLayout.FillDirection = Enum.FillDirection.Horizontal
	tabLayout.Padding = UDim.new(0, 4)
	tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
	tabLayout.Parent = pageTabBar

	table.clear(pageTabWidgets)
	for index, pageKey in ipairs(PAGE_ORDER) do
		local tabBtn = Instance.new("TextButton")
		tabBtn.Name = "PageTab_" .. pageKey
		tabBtn.LayoutOrder = index
		tabBtn.Size = UDim2.new(0.5, -2, 1, 0)
		tabBtn.BackgroundTransparency = 1
		tabBtn.BorderSizePixel = 0
		tabBtn.TextColor3 = COLOR_TEXT_MUTED
		tabBtn.Font = Enum.Font.SourceSansBold
		tabBtn.TextSize = 15
		tabBtn.Text = PAGE_LABELS[pageKey]
		tabBtn.Parent = pageTabBar

		local underline = Instance.new("Frame")
		underline.Name = "Underline"
		underline.AnchorPoint = Vector2.new(0.5, 1)
		underline.Position = UDim2.new(0.5, 0, 1, -1)
		underline.Size = UDim2.new(0.76, 0, 0, 2)
		underline.BackgroundColor3 = COLOR_GOLD_ACCENT
		underline.BorderSizePixel = 0
		underline.Visible = pageKey == activePage
		underline.Parent = tabBtn

		pageTabWidgets[pageKey] = {
			button = tabBtn,
			underline = underline,
		}
		table.insert(
			connections,
			tabBtn.Activated:Connect(function()
				EquipmentController:SetPage(pageKey)
			end)
		)
	end

	-- 3) พื้นที่วางช่องอุปกรณ์/เจ็ม (สร้างครบทั้ง 32 ช่องครั้งเดียว สลับ Visible ตามหน้า)
	local slotCanvas = Instance.new("Frame")
	slotCanvas.Name = "SlotCanvas"
	slotCanvas.BackgroundColor3 = COLOR_SURFACE_DARK
	slotCanvas.BackgroundTransparency = 0.08
	slotCanvas.BorderSizePixel = 1
	slotCanvas.BorderColor3 = COLOR_SLOT_EMPTY_BORDER
	slotCanvas.Parent = panel

	table.clear(slotWidgets)
	for _, slot in EquipmentConfig.SLOTS do
		local btn = Instance.new("TextButton")
		btn.Name = "EquipSlot_" .. slot.id
		btn.BackgroundColor3 = COLOR_SLOT_EMPTY_BG
		btn.BorderSizePixel = 1
		btn.BorderColor3 = COLOR_SLOT_EMPTY_BORDER
		btn.Text = ""
		btn.AutoButtonColor = true
		btn.Parent = slotCanvas

		local nameLbl = Instance.new("TextLabel")
		nameLbl.Name = "NameLabel"
		nameLbl.Position = UDim2.fromOffset(2, 2)
		nameLbl.Size = UDim2.new(1, -4, 1, -14)
		nameLbl.BackgroundTransparency = 1
		nameLbl.TextColor3 = COLOR_TEXT_MUTED
		nameLbl.Font = Enum.Font.SourceSansSemibold
		nameLbl.TextSize = 11
		nameLbl.TextWrapped = true
		nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
		nameLbl.TextYAlignment = Enum.TextYAlignment.Top
		nameLbl.Text = slot.name
		nameLbl.Parent = btn

		local subLbl = Instance.new("TextLabel")
		subLbl.Name = "SubLabel"
		subLbl.Position = UDim2.new(0, 2, 1, -12)
		subLbl.Size = UDim2.new(1, -4, 0, 11)
		subLbl.BackgroundTransparency = 1
		subLbl.TextColor3 = COLOR_GOLD_ACCENT
		subLbl.Font = Enum.Font.SourceSansBold
		subLbl.TextSize = 10
		subLbl.TextTruncate = Enum.TextTruncate.AtEnd
		subLbl.Text = ""
		subLbl.Parent = btn

		slotWidgets[slot.id] = {
			slot = slot,
			button = btn,
			nameLabel = nameLbl,
			subLabel = subLbl,
		}
		table.insert(
			connections,
			btn.Activated:Connect(function()
				onSlotClicked(slot)
			end)
		)
	end

	-- 4) แถบสรุปค่าสถานะ (หน้าอุปกรณ์อ่านจาก StatsController, หน้าเจ็มแสดงผลรวมจากเจ็ม)
	local statsSummary = Instance.new("Frame")
	statsSummary.Name = "StatsSummary"
	statsSummary.BackgroundColor3 = COLOR_SURFACE_CARD
	statsSummary.BorderSizePixel = 1
	statsSummary.BorderColor3 = COLOR_PANEL_BORDER
	statsSummary.Parent = panel

	local statsTitle = Instance.new("TextLabel")
	statsTitle.Name = "StatsTitle"
	statsTitle.Position = UDim2.fromOffset(8, 2)
	statsTitle.Size = UDim2.new(1, -16, 0, 16)
	statsTitle.BackgroundTransparency = 1
	statsTitle.TextColor3 = COLOR_GOLD_ACCENT
	statsTitle.Font = Enum.Font.SourceSansBold
	statsTitle.TextSize = 13
	statsTitle.TextXAlignment = Enum.TextXAlignment.Left
	statsTitle.Text = "ค่าสถานะตัวละคร"
	statsTitle.Parent = statsSummary

	local function makeStatLabel(name: string, pos: UDim2): TextLabel
		local lbl = Instance.new("TextLabel")
		lbl.Name = name
		lbl.Position = pos
		lbl.Size = UDim2.new(0.5, -10, 0, 18)
		lbl.BackgroundTransparency = 1
		lbl.TextColor3 = COLOR_TEXT_PRIMARY
		lbl.Font = Enum.Font.SourceSansSemibold
		lbl.TextSize = 13
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.Text = "-"
		lbl.Parent = statsSummary
		return lbl
	end

	local apLbl = makeStatLabel("ApLabel", UDim2.fromOffset(8, 18))
	local dpLbl = makeStatLabel("DpLabel", UDim2.new(0.5, 4, 0, 18))
	local accLbl = makeStatLabel("AccuracyLabel", UDim2.fromOffset(8, 36))
	local evaLbl = makeStatLabel("EvasionLabel", UDim2.new(0.5, 4, 0, 36))

	-- 5) แผงรายละเอียดช่องที่เลือก + ปุ่ม "ถอด" (สูง 40px)
	local detailCard = Instance.new("Frame")
	detailCard.Name = "DetailCard"
	detailCard.BackgroundColor3 = COLOR_SURFACE_CARD
	detailCard.BorderSizePixel = 1
	detailCard.BorderColor3 = COLOR_PANEL_BORDER
	detailCard.Parent = panel

	local detailLbl = Instance.new("TextLabel")
	detailLbl.Name = "DetailInfo"
	detailLbl.Position = UDim2.fromOffset(8, 6)
	detailLbl.Size = UDim2.new(1, -104, 1, -12)
	detailLbl.BackgroundTransparency = 1
	detailLbl.TextColor3 = COLOR_TEXT_PRIMARY
	detailLbl.Font = Enum.Font.SourceSansSemibold
	detailLbl.TextSize = 14
	detailLbl.TextWrapped = true
	detailLbl.TextXAlignment = Enum.TextXAlignment.Left
	detailLbl.TextYAlignment = Enum.TextYAlignment.Top
	detailLbl.Text =
		"แตะช่องเพื่อดูรายละเอียด หรือเลือกช่องปลายทาง"
	detailLbl.Parent = detailCard

	local unequipBtn = Instance.new("TextButton")
	unequipBtn.Name = "UnequipButton"
	unequipBtn.AnchorPoint = Vector2.new(1, 0.5)
	unequipBtn.Position = UDim2.new(1, -8, 0.5, 0)
	unequipBtn.Size = UDim2.fromOffset(86, 40)
	unequipBtn.BackgroundColor3 = Color3.fromRGB(108, 64, 42)
	unequipBtn.BorderSizePixel = 0
	unequipBtn.TextColor3 = COLOR_TEXT_PRIMARY
	unequipBtn.Font = Enum.Font.SourceSansBold
	unequipBtn.TextSize = 15
	unequipBtn.Text = "ถอด"
	unequipBtn.Visible = false
	unequipBtn.Parent = detailCard

	table.insert(
		connections,
		backBtn.Activated:Connect(function()
			EquipmentController:SetOpen(false)
		end)
	)
	table.insert(
		connections,
		closeBtn.Activated:Connect(function()
			if InventoryController:IsRightAligned() then
				EquipmentController:SetOpen(false)
			else
				InventoryController:SetOpen(false)
			end
		end)
	)
	table.insert(
		connections,
		unequipBtn.Activated:Connect(function()
			EquipmentController:RequestUnequipSelected()
		end)
	)

	guiRoot = screenGui
	panelFrame = panel
	headerBarFrame = headerBar
	titleLabel = title
	backToBagButton = backBtn
	pageTabBarFrame = pageTabBar
	slotCanvasFrame = slotCanvas
	statsSummaryFrame = statsSummary
	statsTitleLabel = statsTitle
	apValueLabel = apLbl
	dpValueLabel = dpLbl
	accValueLabel = accLbl
	evaValueLabel = evaLbl
	detailCardFrame = detailCard
	detailInfoLabel = detailLbl
	unequipButton = unequipBtn
end

function EquipmentController:Init()
	started = false
	isOpen = false
	activePage = "equipment"
	selectedSlotId = nil
	lastViewportWidth = DEFAULT_VIEWPORT_WIDTH
	lastViewportHeight = DEFAULT_VIEWPORT_HEIGHT
	latestEquipped = {}
	table.clear(slotWidgets)
	table.clear(pageTabWidgets)
end

function EquipmentController:Start()
	if started then
		return
	end
	started = true

	buildGui()

	local initialSnap = InventoryController:GetSnapshot()
	if initialSnap ~= nil and initialSnap.equipped ~= nil then
		latestEquipped = initialSnap.equipped
	end

	InventoryController:SetEquipmentBridge({
		OnToggleRequested = function()
			self:Toggle()
		end,
		OnBagOpenChanged = function(bagIsOpen: boolean)
			if not bagIsOpen then
				self:SetOpen(false)
			end
		end,
		OnViewportChanged = function(width: number, height: number, _isRightAligned: boolean)
			applyLayout(width, height)
		end,
		OnSnapshotUpdated = function(snapshot: RemoteProtocol.InventorySnapshotData)
			latestEquipped = snapshot.equipped or {}
			renderSlots()
		end,
		OnEquipSent = function(_slotId: string)
			-- จอแคบที่แผงอุปกรณ์ปิดอยู่: หลังส่งคำสั่งใส่ลงช่องที่จำไว้แล้วให้ล้างช่องที่จำ เพื่อไม่ให้ชิ้นถัดไปสลับทับโดยไม่รู้ตัว
			if not isOpen then
				selectedSlotId = nil
				InventoryController:SetPreferredEquipSlot(nil)
			end
		end,
	})

	if type((StatsController :: any).OnChanged) == "function" then
		statsUnsub = StatsController:OnChanged(function(_snapshot: RemoteProtocol.Snapshot)
			renderStatsSummary()
		end)
	end

	local cam = if workspace ~= nil then workspace.CurrentCamera else nil
	if cam ~= nil then
		applyLayout(cam.ViewportSize.X, cam.ViewportSize.Y)
	else
		applyLayout(DEFAULT_VIEWPORT_WIDTH, DEFAULT_VIEWPORT_HEIGHT)
	end
	renderSlots()
end

function EquipmentController:Stop()
	started = false
	isOpen = false
	selectedSlotId = nil
	latestEquipped = {}

	InventoryController:SetEquipmentBridge(nil)
	InventoryController:SetPreferredEquipSlot(nil)
	InventoryController:SetPanelSuppressed(false)

	if statsUnsub ~= nil then
		statsUnsub()
		statsUnsub = nil
	end
	for _, conn in connections do
		conn:Disconnect()
	end
	table.clear(connections)

	if guiRoot ~= nil then
		guiRoot:Destroy()
		guiRoot = nil
	end
	panelFrame = nil
	headerBarFrame = nil
	titleLabel = nil
	backToBagButton = nil
	pageTabBarFrame = nil
	slotCanvasFrame = nil
	statsSummaryFrame = nil
	statsTitleLabel = nil
	apValueLabel = nil
	dpValueLabel = nil
	accValueLabel = nil
	evaValueLabel = nil
	detailCardFrame = nil
	detailInfoLabel = nil
	unequipButton = nil
	table.clear(slotWidgets)
	table.clear(pageTabWidgets)
end

function EquipmentController:SetOpen(open: boolean)
	if open and not InventoryController:IsOpen() then
		isOpen = false
		if panelFrame ~= nil then
			panelFrame.Visible = false
		end
		return
	end

	isOpen = open
	if panelFrame ~= nil then
		panelFrame.Visible = open
	end

	if open then
		local sideBySide = InventoryController:IsRightAligned()
		InventoryController:SetPanelSuppressed(not sideBySide)
		local snap = InventoryController:GetSnapshot()
		if snap ~= nil then
			latestEquipped = snap.equipped or {}
		end
		renderSlots()
	else
		InventoryController:SetPanelSuppressed(false)
		if not InventoryController:IsOpen() then
			selectedSlotId = nil
			InventoryController:SetPreferredEquipSlot(nil)
		end
	end
end

function EquipmentController:Toggle()
	self:SetOpen(not isOpen)
end

function EquipmentController:IsOpen(): boolean
	return isOpen
end

function EquipmentController:SetPage(page: EquipmentPage)
	if PAGE_LABELS[page] == nil or page == activePage then
		return
	end
	activePage = page
	if selectedSlotId ~= nil then
		local slot = EquipmentConfig.BY_ID[selectedSlotId]
		if slot == nil or not isSlotOnPage(slot, activePage) then
			selectedSlotId = nil
			InventoryController:SetPreferredEquipSlot(nil)
		end
	end
	renderSlots()
end

function EquipmentController:GetPage(): EquipmentPage
	return activePage
end

function EquipmentController:SelectSlot(slotId: string?)
	if slotId == nil then
		selectedSlotId = nil
		InventoryController:SetPreferredEquipSlot(nil)
		renderSlots()
		return
	end
	local slot = EquipmentConfig.BY_ID[slotId]
	if slot == nil then
		return
	end
	onSlotClicked(slot)
end

function EquipmentController:GetSelectedSlot(): string?
	return selectedSlotId
end

function EquipmentController:RequestUnequipSelected()
	if selectedSlotId == nil then
		return
	end
	if latestEquipped[selectedSlotId] == nil then
		return
	end
	local unequipRemote = Remotes.Get("UnequipIntent")
	unequipRemote:FireServer(RemoteProtocol.BuildUnequipIntent(selectedSlotId))
end

function EquipmentController:UpdateLayoutForViewport(width: number, height: number)
	applyLayout(width, height)
end

return EquipmentController
