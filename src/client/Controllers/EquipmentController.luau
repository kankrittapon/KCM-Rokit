--!strict
--[[
	EquipmentController — หน้าต่างอุปกรณ์และหน้าต่างช่องเจ็ม (Inventory Gem) แยกกัน ใช้โค้ดร่วมกัน (docs/INTERFACES.md §2, §3.4)

	- หน้าต่างอุปกรณ์ ("อุปกรณ์"): 15 ช่องวงรอบรวมอาร์ติแฟกต์ซ้าย/ขวา + หินเสริมสถานะกลาง + ค่าสถานะจาก StatsController
	- หน้าต่างเจ็ม ("ช่องเจ็ม"): 16 ช่องลายสมมาตร + ผลรวมค่าสถานะจากเจ็ม (อ่านจาก Items แสดงอย่างเดียว)
	- เปิดจากปุ่ม "อุปกรณ์" / "เจ็ม" ในหัวกระเป๋า · เปิดอันหนึ่งปิดอีกอัน · ปิดกระเป๋า = ปิดทั้งคู่
	- จอกว้าง (IsRightAligned): วางซ้ายข้างกระเป๋าไม่ทับกัน · จอแคบ/เตี้ย: แทนที่กระเป๋าพร้อมปุ่มกลับไปกระเป๋า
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

export type WindowKind = "equipment" | "gems"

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

type GearWindowRefs = {
	kind: WindowKind,
	panel: Frame,
	headerBar: Frame,
	titleLabel: TextLabel,
	backToBagButton: TextButton,
	slotCanvas: Frame,
	statsSummary: Frame,
	statsTitle: TextLabel,
	apLabel: TextLabel,
	dpLabel: TextLabel,
	accLabel: TextLabel,
	evaLabel: TextLabel,
	detailCard: Frame,
	detailInfo: TextLabel,
	unequipButton: TextButton,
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

-- เริ่มที่ 9 นาฬิกา เดินตามเข็มถึง 3 นาฬิกาแล้ววนกลับทางครึ่งล่าง
local RING_SLOT_ORDER: { string } = {
	"Artifact1",
	"Earring2",
	"Earring1",
	"Helmet",
	"Armor",
	"Ring1",
	"Ring2",
	"Artifact2",
	"Gloves",
	"Necklace",
	"SubWeapon",
	"AwakeningWeapon",
	"MainWeapon",
	"Belt",
	"Shoes",
}

local WINDOW_META: { [WindowKind]: { panelName: string, title: string, statsTitle: string } } = {
	equipment = {
		panelName = "EquipmentPanel",
		title = "อุปกรณ์",
		statsTitle = "ค่าสถานะตัวละคร",
	},
	gems = {
		panelName = "GemPanel",
		title = "ช่องเจ็ม",
		statsTitle = "รวมค่าสถานะจากเจ็ม",
	},
}

local EquipmentController = {
	Name = "EquipmentController",
}

local started = false
local openWindow: WindowKind? = nil
local selectedSlotId: string? = nil
local lastViewportWidth = DEFAULT_VIEWPORT_WIDTH
local lastViewportHeight = DEFAULT_VIEWPORT_HEIGHT
local latestEquipped: { [string]: RemoteProtocol.InventoryItemPayload } = {}

local connections: { RBXScriptConnection } = {}
local statsUnsub: (() -> ())? = nil

local guiRoot: ScreenGui? = nil
local windows: { [WindowKind]: GearWindowRefs } = {}
local slotWidgets: { [string]: SlotWidget } = {}

-- รวมค่าสถานะจากเจ็มที่ใส่เพื่อแสดงผลบนหน้าต่างช่องเจ็มเท่านั้น (อ่านจาก Items, ไม่คำนวณสถานะตัวละคร)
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

-- คำนวณกรอบแผงและตำแหน่งช่องทั้ง 32 ช่องแบบบริสุทธิ์ (ใช้พื้นที่เดิมของแท็บที่เอาออกให้ช่องได้ใช้มากขึ้น)
local function computeLayout(viewportWidth: number, viewportHeight: number, guiHeight: number?): PanelLayout
	local safeW = if viewportWidth > 0 then viewportWidth else DEFAULT_VIEWPORT_WIDTH
	local safeH = if viewportHeight > 0 then viewportHeight else DEFAULT_VIEWPORT_HEIGHT
	local compact = safeH < COMPACT_HEIGHT_THRESHOLD
	local sideBySide = (not compact) and safeW >= WIDE_TWO_PANEL_MIN_WIDTH

	local panelWidth: number
	local panelHeight: number
	local panelX: number
	local availableH = if guiHeight and guiHeight > 0 then guiHeight else safeH
	local canvasWidth: number
	local canvasHeight: number

	if compact then
		panelWidth = math.clamp(math.floor(safeW * 0.90), 340, 740)
		panelHeight = math.clamp(math.round(availableH * 0.92), 320, 358)
		panelX = math.floor((safeW - panelWidth) / 2)
		canvasWidth = math.max(320, math.floor(panelWidth * 0.59) - 10)
		canvasHeight = panelHeight - 54
	elseif sideBySide then
		local maxLeftWidth = safeW - INVENTORY_WIDE_WIDTH - INVENTORY_RIGHT_MARGIN - PANEL_GAP - 20
		panelWidth = math.clamp(maxLeftWidth, 340, 480)
		panelHeight = math.clamp(math.round(availableH * 0.88), 320, 620)
		panelX = safeW - INVENTORY_WIDE_WIDTH - INVENTORY_RIGHT_MARGIN - PANEL_GAP - panelWidth
		canvasWidth = panelWidth - 16
		canvasHeight = panelHeight - 198
	else
		panelWidth = math.clamp(math.floor(safeW * 0.95), 340, 480)
		panelHeight = math.clamp(math.round(availableH * 0.88), 320, 620)
		panelX = math.floor((safeW - panelWidth) / 2)
		canvasWidth = panelWidth - 16
		canvasHeight = panelHeight - 198
	end

	local minDim = math.min(canvasWidth, canvasHeight)
	local slotSize = math.clamp(math.floor(minDim / 7.6), 40, 50)
	local half = slotSize / 2
	local cx = canvasWidth / 2
	local cy = canvasHeight / 2
	local maxRx = math.floor((canvasWidth - slotSize) / 2) - 4
	local maxRy = math.floor((canvasHeight - slotSize) / 2) - 4

	-- หน้าต่างอุปกรณ์: 15 ช่องวงรอบรวมอาร์ติแฟกต์ซ้าย/ขวา + หินเสริมสถานะกลาง
	local eqRx = math.min(maxRx, math.floor(maxRy * 1.32))
	local eqRy = math.min(maxRy, math.floor(maxRx * 1.18))
	local equipmentSlots: { SlotRect } = {}
	for index, slotId in ipairs(RING_SLOT_ORDER) do
		local angle = math.pi * (if index <= 8 then (index - 8) / 7 else (index - 8) / 8)
		local x = math.floor(cx + eqRx * math.cos(angle) - half + 0.5)
		local y = math.floor(cy + eqRy * math.sin(angle) - half + 0.5)
		table.insert(equipmentSlots, { id = slotId, x = x, y = y, size = slotSize })
	end
	local centerX = math.floor(cx - half + 0.5)
	local centerY = math.floor(cy - half + 0.5)
	table.insert(equipmentSlots, { id = "StatusStone", x = centerX, y = centerY, size = slotSize })

	-- หน้าต่างช่องเจ็ม: วงใน 4 ช่อง (ลายสี่เหลี่ยมสมมาตร) + วงนอก 12 ช่อง (ลายนาฬิกา) = 16 ช่อง
	local gemRx = math.min(maxRx, math.floor(maxRy * 1.28))
	local gemRy = math.min(maxRy, math.floor(maxRx * 1.18))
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
		panelY = math.floor((availableH - panelHeight) / 2),
		panelWidth = panelWidth,
		panelHeight = panelHeight,
		canvasWidth = canvasWidth,
		canvasHeight = canvasHeight,
		equipmentSlots = equipmentSlots,
		gemSlots = gemSlots,
	}
end

function EquipmentController.ComputeLayout(viewportWidth: number, viewportHeight: number): PanelLayout
	return computeLayout(viewportWidth, viewportHeight, nil)
end

local function slotKind(slot: EquipmentConfig.Slot): WindowKind
	if slot.group == "Gem" then
		return "gems"
	end
	return "equipment"
end

local function renderStatsSummaryFor(win: GearWindowRefs)
	if win.kind == "gems" then
		local totals = EquipmentController.ComputeGemStats(latestEquipped)
		win.statsTitle.Text = WINDOW_META.gems.statsTitle
		win.apLabel.Text = string.format("AP +%d", totals.ap)
		win.dpLabel.Text = string.format("DP +%d", totals.dp)
		win.accLabel.Text = string.format("ความแม่นยำ +%d", totals.accuracy)
		win.evaLabel.Text = string.format("หลบหลีก +%d", totals.evasion)
		return
	end

	-- หน้าต่างอุปกรณ์อ่านจาก StatsController โดยตรง (ห้ามคำนวณเอง)
	win.statsTitle.Text = WINDOW_META.equipment.statsTitle
	local snap = StatsController:GetSnapshot()
	if snap == nil then
		win.apLabel.Text = "AP: -"
		win.dpLabel.Text = "DP: -"
		win.accLabel.Text = "ความแม่นยำ: -"
		win.evaLabel.Text = "หลบหลีก: -"
	else
		win.apLabel.Text = string.format("AP: %d", snap.ap)
		win.dpLabel.Text = string.format("DP: %d", snap.dp)
		win.accLabel.Text = string.format("ความแม่นยำ: %d", snap.accuracy)
		win.evaLabel.Text = string.format("หลบหลีก: %d", snap.evasion)
	end
end

local function renderAllStatsSummaries()
	for _, win in windows do
		renderStatsSummaryFor(win)
	end
end

local function renderDetailCardFor(win: GearWindowRefs)
	if selectedSlotId == nil then
		win.detailInfo.Text =
			"แตะช่องเพื่อดูรายละเอียด หรือเลือกช่องปลายทาง"
		win.unequipButton.Visible = false
		return
	end
	local slot = EquipmentConfig.BY_ID[selectedSlotId]
	if slot == nil or slotKind(slot) ~= win.kind then
		win.detailInfo.Text =
			"แตะช่องเพื่อดูรายละเอียด หรือเลือกช่องปลายทาง"
		win.unequipButton.Visible = false
		return
	end

	local entry = latestEquipped[slot.id]
	if entry == nil then
		win.detailInfo.Text = string.format(
			"ช่องว่าง: %s — เลือกไอเทมในกระเป๋าส่วนตัวแล้วกด ใส่",
			slot.name
		)
		win.unequipButton.Visible = false
		return
	end

	local def = ItemsConfig.DEFINITIONS[entry.itemId]
	local itemName = if def ~= nil then def.name else entry.itemId
	local rarityText = if def ~= nil then (RARITY_LABELS[def.rarity] or def.rarity) else "ไม่รู้จัก"
	local statText = if def ~= nil then InventoryController.FormatItemStats(def.stats) else ""
	if #statText > 0 then
		win.detailInfo.Text = string.format("%s: %s [%s]  |  %s", slot.name, itemName, rarityText, statText)
	else
		win.detailInfo.Text = string.format("%s: %s [%s]", slot.name, itemName, rarityText)
	end
	win.unequipButton.Visible = true
end

local function renderSlots()
	for _, slot in EquipmentConfig.SLOTS do
		local widget = slotWidgets[slot.id]
		if widget ~= nil then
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
				local stats = if def ~= nil then InventoryController.FormatItemStats(def.stats) else ""
				widget.subLabel.Text = stats
					:gsub("แม่นยำ", "แม่น")
					:gsub("หลบหลีก", "หลบ")
					:gsub(" · ", "\n")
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
				widget.button.BorderColor3 = if isSelected then COLOR_SLOT_SELECTED_BORDER else COLOR_SLOT_EMPTY_BORDER
			end
			local height = if string.find(widget.subLabel.Text, "\n") then 22 else 11
			widget.nameLabel.Size = UDim2.new(1, -4, 1, -height - 3)
			widget.subLabel.Position = UDim2.new(0, 1, 1, -height - 1)
			widget.subLabel.Size = UDim2.new(1, -2, 0, height)
		end
	end

	renderAllStatsSummaries()
	for _, win in windows do
		renderDetailCardFor(win)
	end
end

local function applyLayoutForWindow(win: GearWindowRefs, layout: PanelLayout)
	win.panel.AnchorPoint = Vector2.new(0, 0.5)
	win.panel.Position = UDim2.new(0, layout.panelX, 0.5, 0)
	win.panel.Size = UDim2.fromOffset(layout.panelWidth, layout.panelHeight)

	win.backToBagButton.Visible = not layout.sideBySide
	win.titleLabel.Size = if layout.sideBySide then UDim2.new(1, -56, 1, 0) else UDim2.new(1, -168, 1, 0)

	if layout.compact then
		local rightX = layout.canvasWidth + 16
		local rightW = layout.panelWidth - rightX - 8
		win.headerBar.Size = UDim2.new(1, 0, 0, 40)
		win.slotCanvas.Position = UDim2.fromOffset(8, 46)
		win.slotCanvas.Size = UDim2.fromOffset(layout.canvasWidth, layout.canvasHeight)

		-- พื้นที่ที่เคยเป็นแถบแท็บถูกนำมาขยาย DetailCard บนจอเตี้ย
		win.statsSummary.Position = UDim2.fromOffset(rightX, 46)
		win.statsSummary.Size = UDim2.fromOffset(rightW, 96)

		win.detailCard.Position = UDim2.fromOffset(rightX, 148)
		win.detailCard.Size = UDim2.fromOffset(rightW, layout.panelHeight - 156)
		win.detailInfo.Position = UDim2.fromOffset(8, 6)
		win.detailInfo.Size = UDim2.new(1, -16, 1, -54)
		win.unequipButton.AnchorPoint = Vector2.new(0, 1)
		win.unequipButton.Position = UDim2.new(0, 8, 1, -6)
		win.unequipButton.Size = UDim2.new(1, -16, 0, 40)
	else
		win.headerBar.Size = UDim2.new(1, 0, 0, 44)
		win.slotCanvas.Position = UDim2.fromOffset(8, 50)
		win.slotCanvas.Size = UDim2.fromOffset(layout.canvasWidth, layout.canvasHeight)

		local statsY = 50 + layout.canvasHeight + 6
		win.statsSummary.Position = UDim2.fromOffset(8, statsY)
		win.statsSummary.Size = UDim2.fromOffset(layout.panelWidth - 16, 56)

		local detailY = statsY + 62
		win.detailCard.Position = UDim2.fromOffset(8, detailY)
		win.detailCard.Size = UDim2.fromOffset(layout.panelWidth - 16, math.max(72, layout.panelHeight - detailY - 8))
		win.detailInfo.Position = UDim2.fromOffset(8, 6)
		win.detailInfo.Size = UDim2.new(1, -104, 1, -12)
		win.unequipButton.AnchorPoint = Vector2.new(1, 0.5)
		win.unequipButton.Position = UDim2.new(1, -8, 0.5, 0)
		win.unequipButton.Size = UDim2.fromOffset(86, 40)
	end
end

local function applyLayout(viewportWidth: number, viewportHeight: number)
	lastViewportWidth = if viewportWidth > 0 then viewportWidth else DEFAULT_VIEWPORT_WIDTH
	lastViewportHeight = if viewportHeight > 0 then viewportHeight else DEFAULT_VIEWPORT_HEIGHT

	-- ใช้ความสูงหลังหัก GuiInset แต่เลือกโหมดจอจาก viewport เหมือนกระเป๋า
	local guiH = if guiRoot and guiRoot.AbsoluteSize then guiRoot.AbsoluteSize.Y else nil
	local layout = computeLayout(lastViewportWidth, lastViewportHeight, guiH)

	for _, win in windows do
		applyLayoutForWindow(win, layout)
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

	-- ซิงก์การแทนที่กระเป๋าเมื่อหมุน/เปลี่ยนขนาดจอขณะที่หน้าต่างใดเปิดอยู่
	if openWindow ~= nil then
		InventoryController:SetPanelSuppressed(not layout.sideBySide)
	end
end

local function syncWindowVisibility()
	for kind, win in windows do
		win.panel.Visible = openWindow == kind
	end
end

local function onSlotClicked(slot: EquipmentConfig.Slot)
	selectedSlotId = slot.id
	InventoryController:SetPreferredEquipSlot(slot.id)

	local entry = latestEquipped[slot.id]
	local sideBySide = InventoryController:IsRightAligned()
	-- จอแคบ/เตี้ย: แตะช่องว่างแล้วพากลับไปกระเป๋าส่วนตัวโดยจำช่องไว้
	if entry == nil and not sideBySide then
		openWindow = nil
		syncWindowVisibility()
		InventoryController:SetActiveTab("personal")
		InventoryController:SetPanelSuppressed(false)
		return
	end

	renderSlots()
end

-- สร้างหน้าต่างอุปกรณ์หรือหน้าต่างช่องเจ็มด้วยโครงสร้างร่วมกัน (ไม่ก็อปไฟล์)
local function createWindowPanel(parent: ScreenGui, kind: WindowKind): GearWindowRefs
	local meta = WINDOW_META[kind]

	local panel = Instance.new("Frame")
	panel.Name = meta.panelName
	panel.BackgroundColor3 = COLOR_PANEL_BG
	panel.BackgroundTransparency = 0.04
	panel.BorderSizePixel = 1
	panel.BorderColor3 = COLOR_PANEL_BORDER
	panel.Visible = false
	panel.Parent = parent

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
	title.Text = meta.title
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

	local slotCanvas = Instance.new("Frame")
	slotCanvas.Name = "SlotCanvas"
	slotCanvas.BackgroundColor3 = COLOR_SURFACE_DARK
	slotCanvas.BackgroundTransparency = 0.08
	slotCanvas.BorderSizePixel = 1
	slotCanvas.BorderColor3 = COLOR_SLOT_EMPTY_BORDER
	slotCanvas.Parent = panel

	for _, slot in EquipmentConfig.SLOTS do
		if slotKind(slot) == kind then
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
			subLbl.BackgroundTransparency = 1
			subLbl.TextColor3 = COLOR_GOLD_ACCENT
			subLbl.Font = Enum.Font.SourceSansBold
			subLbl.TextSize = 10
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
	end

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
	statsTitle.Text = meta.statsTitle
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
			EquipmentController:SetWindow(nil)
		end)
	)
	table.insert(
		connections,
		closeBtn.Activated:Connect(function()
			if InventoryController:IsRightAligned() then
				EquipmentController:SetWindow(nil)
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

	return {
		kind = kind,
		panel = panel,
		headerBar = headerBar,
		titleLabel = title,
		backToBagButton = backBtn,
		slotCanvas = slotCanvas,
		statsSummary = statsSummary,
		statsTitle = statsTitle,
		apLabel = apLbl,
		dpLabel = dpLbl,
		accLabel = accLbl,
		evaLabel = evaLbl,
		detailCard = detailCard,
		detailInfo = detailLbl,
		unequipButton = unequipBtn,
	}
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

	table.clear(slotWidgets)
	table.clear(windows)
	windows.equipment = createWindowPanel(screenGui, "equipment")
	windows.gems = createWindowPanel(screenGui, "gems")
	guiRoot = screenGui
end

function EquipmentController:Init()
	started = false
	openWindow = nil
	selectedSlotId = nil
	lastViewportWidth = DEFAULT_VIEWPORT_WIDTH
	lastViewportHeight = DEFAULT_VIEWPORT_HEIGHT
	latestEquipped = {}
	table.clear(slotWidgets)
	table.clear(windows)
end

function EquipmentController:Start()
	if started then
		return
	end
	started = true

	buildGui()
	if guiRoot then
		table.insert(
			connections,
			guiRoot:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
				applyLayout(lastViewportWidth, lastViewportHeight)
			end)
		)
	end

	local initialSnap = InventoryController:GetSnapshot()
	if initialSnap ~= nil and initialSnap.equipped ~= nil then
		latestEquipped = initialSnap.equipped
	end

	InventoryController:SetEquipmentBridge({
		OnToggleRequested = function()
			self:ToggleWindow("equipment")
		end,
		OnToggleGemRequested = function()
			self:ToggleWindow("gems")
		end,
		OnBagOpenChanged = function(bagIsOpen: boolean)
			if not bagIsOpen then
				self:SetWindow(nil)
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
			selectedSlotId = nil
			InventoryController:SetPreferredEquipSlot(nil)
			renderSlots()
		end,
	})

	if type((StatsController :: any).OnChanged) == "function" then
		statsUnsub = StatsController:OnChanged(function(_snapshot: RemoteProtocol.Snapshot)
			renderAllStatsSummaries()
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
	openWindow = nil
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
	table.clear(slotWidgets)
	table.clear(windows)
end

-- เปิดหน้าต่าง "equipment" หรือ "gems" (เปิดอันหนึ่งปิดอีกอัน) หรือ nil เพื่อปิดทั้งคู่
function EquipmentController:SetWindow(kind: WindowKind?)
	if kind ~= nil and WINDOW_META[kind] == nil then
		return
	end
	if kind ~= nil and not InventoryController:IsOpen() then
		openWindow = nil
		syncWindowVisibility()
		return
	end

	openWindow = kind
	if selectedSlotId ~= nil and kind ~= nil then
		local slot = EquipmentConfig.BY_ID[selectedSlotId]
		if slot == nil or slotKind(slot) ~= kind then
			selectedSlotId = nil
			InventoryController:SetPreferredEquipSlot(nil)
		end
	end
	syncWindowVisibility()

	if kind ~= nil then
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

function EquipmentController:ToggleWindow(kind: WindowKind)
	if openWindow == kind then
		self:SetWindow(nil)
	else
		self:SetWindow(kind)
	end
end

function EquipmentController:GetOpenWindow(): WindowKind?
	return openWindow
end

function EquipmentController:SetOpen(open: boolean)
	self:SetWindow(if open then "equipment" else nil)
end

function EquipmentController:Toggle()
	self:ToggleWindow("equipment")
end

function EquipmentController:IsOpen(): boolean
	return openWindow ~= nil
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
