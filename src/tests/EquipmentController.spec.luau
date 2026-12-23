--!strict
--[[
	EquipmentController.spec — ทดสอบหน้าสวมใส่อุปกรณ์และเจ็มร่วมกับ InventoryController + StatsController:
	1) คำนวณตำแหน่งช่องทั้ง 32 ช่องบน 3 ขนาดจอ (1280x720, 844x390, 375x812): >= 40px, อยู่ในกรอบ, ไม่ทับกัน, และไม่ทับกระเป๋าบนจอกว้าง
	2) แผงเดียว 2 หน้า ("อุปกรณ์" / "เจ็ม"), ปิดกระเป๋า = ปิดแผง, จอกว้างเปิดคู่กัน, จอแคบ/เตี้ยแทนที่กระเป๋าพร้อมปุ่มกลับ
	3) ค่าสถานะ AP/DP/ความแม่นยำ/หลบหลีก อ่านจาก StatsController โดยตรง (ไม่คำนวณเอง) และผลรวมเจ็มอ่านจาก Items
	4) ใส่จากกระเป๋าส่วนตัว (ปุ่ม "ใส่" เฉพาะของมี equipType ในส่วนตัว, ไม่ขยับปุ่มทิ้ง, ช่องปลายทาง/แหวน 2 วง/สลับ/เลือกช่องไว้)
	5) ถอด + จอแคบแตะช่องว่างพากลับไปกระเป๋าส่วนตัวโดยจำช่องไว้
	6) ข้อความ error ภาษาไทยครบทุก reason (wrong_slot, empty_slot, invalid_slot, invalid_uid, not_loaded, dead, unequip+inventory_full)
	7) ตาย/เกิดใหม่ (ResetOnSpawn=false ไม่สร้างซ้ำ) และ Stop เคลียร์ connection ทั้งหมด
]]

local fs = require("@lune/fs")
local EquipmentConfig = require("../shared/Config/Equipment")
local ItemsConfig = require("../shared/Config/Items")
local InventoryModel = require("../shared/Util/InventoryModel")
local RemoteProtocol = require("../shared/Net/RemoteProtocol")

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
end

local function makeSignal()
	local listeners: { (...any) -> () } = {}
	return {
		Connect = function(_, fn: (...any) -> ())
			table.insert(listeners, fn)
			local active = true
			return {
				Disconnect = function()
					if not active then
						return
					end
					active = false
					local idx = table.find(listeners, fn)
					if idx ~= nil then
						table.remove(listeners, idx)
					end
				end,
			}
		end,
		Fire = function(_, ...: any)
			for _, fn in table.clone(listeners) do
				fn(...)
			end
		end,
		ListenerCount = function()
			return #listeners
		end,
	}
end

local function makeInstance(className: string): any
	local propSignals: { [string]: any } = {}
	local data: { [string]: any } = {
		ClassName = className,
		AbsoluteSize = { Y = 0 },
		Name = className,
		Visible = true,
		LayoutOrder = 0,
		Text = "",
		_children = {},
		Activated = makeSignal(),
	}
	local inst: any = {}
	function data:IsA(target: string): boolean
		return data.ClassName == target
	end
	function data:GetChildren()
		return table.clone(data._children)
	end
	function data:WaitForChild(name: string)
		for _, child in data._children do
			if child.Name == name then
				return child
			end
		end
		return nil
	end
	function data:GetPropertyChangedSignal(propName: string)
		if propSignals[propName] == nil then
			propSignals[propName] = makeSignal()
		end
		return propSignals[propName]
	end
	function data:Destroy()
		if data._parent ~= nil then
			local idx = table.find(data._parent._children, inst)
			if idx ~= nil then
				table.remove(data._parent._children, idx)
			end
			data._parent = nil
		end
	end
	return setmetatable(inst, {
		__index = data,
		__newindex = function(_, key, value)
			if key == "Parent" then
				if data._parent ~= nil then
					local idx = table.find(data._parent._children, inst)
					if idx ~= nil then
						table.remove(data._parent._children, idx)
					end
				end
				data._parent = value
				if value ~= nil then
					table.insert(value._children, inst)
				end
			else
				local prev = data[key]
				data[key] = value
				if prev ~= value and propSignals[key] ~= nil then
					propSignals[key]:Fire()
				end
			end
		end,
	})
end

local function makeNode(path: string): any
	local node: any = { path = path }
	function node:WaitForChild(childName: string): any
		return makeNode(self.path .. "/" .. childName)
	end
	return node
end

local function findChild(parent: any, name: string): any
	for _, child in parent:GetChildren() do
		if child.Name == name then
			return child
		end
	end
	return nil
end

local EnumStub = {
	KeyCode = { I = "I" },
	ContextActionPriority = {
		Medium = { Value = 2000 },
		High = { Value = 3000 },
	},
	ContextActionResult = {
		Sink = "Sink",
		Pass = "Pass",
	},
	UserInputState = {
		Begin = "Begin",
		End = "End",
		Cancel = "Cancel",
	},
	Font = {
		SourceSans = "SourceSans",
		SourceSansBold = "SourceSansBold",
		SourceSansSemibold = "SourceSansSemibold",
	},
	TextXAlignment = { Left = "Left", Right = "Right" },
	TextYAlignment = { Top = "Top", Center = "Center" },
	TextTruncate = { AtEnd = "AtEnd", None = "None" },
	AutomaticSize = { Y = "Y" },
	SortOrder = { LayoutOrder = "LayoutOrder" },
	FillDirection = { Horizontal = "Horizontal", Vertical = "Vertical" },
}

local function loadClientStack()
	local boundAction: any = nil
	local equipPayloads: { any } = {}
	local unequipPayloads: { any } = {}
	local discardPayloads: { any } = {}

	local invSnapshotSignal = makeSignal()
	local statsSnapshotSignal = makeSignal()
	local lootSignal = makeSignal()
	local actionResultSignal = makeSignal()

	local playerGui = makeInstance("PlayerGui")
	playerGui.Name = "PlayerGui"
	local localPlayer = makeInstance("Player")
	localPlayer.Name = "TestPlayer"
	playerGui.Parent = localPlayer

	local ContextActionService = {
		BindActionAtPriority = function(_, name: string, fn: any, _createTouch: boolean, priority: number, key: any)
			boundAction = { name = name, fn = fn, priority = priority, key = key }
		end,
		UnbindAction = function(_, name: string)
			if boundAction ~= nil and boundAction.name == name then
				boundAction = nil
			end
		end,
	}

	local UserInputService = {
		GetFocusedTextBox = function()
			return nil
		end,
	}

	local Players = {
		LocalPlayer = localPlayer,
	}

	local ReplicatedStorage = makeNode("ReplicatedStorage")

	local RemotesStub = {
		Get = function(key: string)
			if key == "InventorySnapshot" then
				return { OnClientEvent = invSnapshotSignal }
			elseif key == "StatsSnapshot" then
				return { OnClientEvent = statsSnapshotSignal }
			elseif key == "LootNotice" then
				return { OnClientEvent = lootSignal }
			elseif key == "InventoryActionResult" then
				return { OnClientEvent = actionResultSignal }
			elseif key == "EquipIntent" then
				return {
					FireServer = function(_, payload: any)
						table.insert(equipPayloads, payload)
					end,
				}
			elseif key == "UnequipIntent" then
				return {
					FireServer = function(_, payload: any)
						table.insert(unequipPayloads, payload)
					end,
				}
			elseif key == "InventoryDiscardIntent" then
				return {
					FireServer = function(_, payload: any)
						table.insert(discardPayloads, payload)
					end,
				}
			elseif key == "InventoryMoveIntent" or key == "InventorySplitIntent" or key == "InventorySortIntent" then
				return { FireServer = function() end }
			end
			error("unexpected remote: " .. tostring(key))
		end,
	}

	local gameStub = {
		GetService = function(_, serviceName: string)
			if serviceName == "ContextActionService" then
				return ContextActionService
			elseif serviceName == "Players" then
				return Players
			elseif serviceName == "ReplicatedStorage" then
				return ReplicatedStorage
			elseif serviceName == "UserInputService" then
				return UserInputService
			end
			error("unexpected service: " .. serviceName)
		end,
	}

	local loadedControllers: { [string]: any } = {}
	local function loadModule(filePath: string, scriptParent: any?)
		local env = setmetatable({
			game = gameStub,
			script = { Parent = scriptParent },
			Enum = EnumStub,
			Instance = { new = makeInstance },
			Vector2 = {
				new = function(x: number, y: number)
					return { X = x, Y = y }
				end,
			},
			UDim = {
				new = function(s: number, o: number)
					return { Scale = s, Offset = o }
				end,
			},
			UDim2 = {
				new = function(xs: number, xo: number, ys: number, yo: number)
					return { xs = xs, xo = xo, ys = ys, yo = yo }
				end,
				fromOffset = function(x: number, y: number)
					return { xo = x, yo = y }
				end,
				fromScale = function(x: number, y: number)
					return { xs = x, ys = y }
				end,
			},
			Color3 = {
				fromRGB = function(r: number, g: number, b: number)
					return { r = r, g = g, b = b }
				end,
			},
			task = {
				delay = function() end,
			},
			require = function(target: any)
				local path = target.path
				if path == "ReplicatedStorage/Shared/Config/Equipment" then
					return EquipmentConfig
				elseif path == "ReplicatedStorage/Shared/Config/Items" then
					return ItemsConfig
				elseif path == "ReplicatedStorage/Shared/Util/InventoryModel" then
					return InventoryModel
				elseif path == "ReplicatedStorage/Shared/Net/Remotes" then
					return RemotesStub
				elseif path == "ReplicatedStorage/Shared/Net/RemoteProtocol" then
					return RemoteProtocol
				elseif path == "Controllers/InventoryController" then
					return loadedControllers.InventoryController
				elseif path == "Controllers/StatsController" then
					return loadedControllers.StatsController
				end
				error("unexpected require: " .. tostring(path))
			end,
		}, { __index = getfenv(0) })

		local source = fs.readFile(filePath)
		local chunk, err = (loadstring :: any)(source, "@" .. filePath)
		assert(chunk, err)
		setfenv(chunk :: any, env)
		return (chunk :: any)()
	end

	local controllersNode = makeNode("Controllers")
	loadedControllers.StatsController = loadModule("src/client/Controllers/StatsController.luau", controllersNode)
	loadedControllers.InventoryController =
		loadModule("src/client/Controllers/InventoryController.luau", controllersNode)
	loadedControllers.EquipmentController =
		loadModule("src/client/Controllers/EquipmentController.luau", controllersNode)

	return loadedControllers.StatsController,
		loadedControllers.InventoryController,
		loadedControllers.EquipmentController,
		{
			playerGui = playerGui,
			invSnapshotSignal = invSnapshotSignal,
			statsSnapshotSignal = statsSnapshotSignal,
			actionResultSignal = actionResultSignal,
			equipPayloads = equipPayloads,
			unequipPayloads = unequipPayloads,
			discardPayloads = discardPayloads,
			pressI = function()
				assert(boundAction ~= nil, "I key not bound")
				boundAction.fn(boundAction.name, EnumStub.UserInputState.Begin, {})
			end,
		}
end

local function makeInvSnap(
	personalItems: { any },
	equipped: { [string]: any }?,
	familyItems: { any }?,
	enchantItems: { any }?
)
	return RemoteProtocol.EncodeInventorySnapshot({
		equipped = equipped or {},
		personal = {
			items = personalItems,
			usedSlots = #personalItems,
			maxSlots = 50,
			usedWeight = #personalItems,
			maxWeight = 515,
		},
		enchant = {
			items = enchantItems or {},
			usedSlots = if enchantItems ~= nil then #enchantItems else 0,
			maxSlots = nil,
			usedWeight = 0,
			maxWeight = nil,
		},
		family = {
			items = familyItems or {},
			usedSlots = if familyItems ~= nil then #familyItems else 0,
			maxSlots = 50,
			usedWeight = 0,
			maxWeight = 500,
		},
		gold = 500,
		travelerCoins = 10,
	})
end

local function makeStatsSnap(ap: number, dp: number, accuracy: number, evasion: number, hp: number?)
	return RemoteProtocol.EncodeSnapshot({
		level = 5,
		exp = 0,
		skillPoints = 0,
		maxHp = 1000,
		maxMp = 300,
		maxStamina = 1000,
		maxWeight = 515,
		currentHp = hp or 1000,
		currentMp = 300,
		currentStamina = 1000,
		exhausted = false,
		sprinting = false,
		crouching = false,
		attacking = false,
		moveSpeed = 16,
		ap = ap,
		dp = dp,
		accuracy = accuracy,
		evasion = evasion,
		critScore = 25,
		karma = 0,
		healthLevel = 1,
		breathLevel = 1,
		strengthLevel = 1,
	})
end

local function rectsOverlap(a: any, b: any): boolean
	return not (a.x + a.size <= b.x or b.x + b.size <= a.x or a.y + a.size <= b.y or b.y + b.size <= a.y)
end

local function verifyAll32SlotLayout(eqCtrl: any)
	local viewports = {
		{ name = "1280x720", w = 1280, h = 720, expectSideBySide = true },
		{ name = "844x390", w = 844, h = 390, expectSideBySide = false },
		{ name = "375x812", w = 375, h = 812, expectSideBySide = false },
	}

	for _, vp in viewports do
		local layout = eqCtrl.ComputeLayout(vp.w, vp.h)
		check(layout.sideBySide == vp.expectSideBySide, vp.name .. ": sideBySide mismatch")
		check(layout.panelX >= 0 and layout.panelY >= 0, vp.name .. ": panel origin outside viewport")
		check(
			layout.panelX + layout.panelWidth <= vp.w and layout.panelY + layout.panelHeight <= vp.h,
			vp.name .. ": panel overflows viewport"
		)

		-- จอกว้าง: แผงอุปกรณ์ (ซ้าย) ต้องไม่ทับหน้าต่างกระเป๋า 500px ชิดขวา (เว้นขอบ 24px)
		if vp.expectSideBySide then
			local invLeft = vp.w - 24 - 500
			check(
				layout.panelX + layout.panelWidth < invLeft,
				string.format(
					"%s: equipment right (%d) overlaps bag left (%d)",
					vp.name,
					layout.panelX + layout.panelWidth,
					invLeft
				)
			)
		end

		check(#layout.equipmentSlots == 16, vp.name .. ": equipment page must have 16 slots")
		check(#layout.gemSlots == 16, vp.name .. ": gem page must have 16 slots")

		local seenIds: { [string]: boolean } = {}
		local function checkPage(pageName: string, rects: { any })
			for i, r in ipairs(rects) do
				check(EquipmentConfig.BY_ID[r.id] ~= nil, vp.name .. ": unknown slot " .. r.id)
				check(not seenIds[r.id], vp.name .. ": duplicate slot " .. r.id)
				seenIds[r.id] = true
				check(r.size >= 40, string.format("%s %s %s: size %d < 40", vp.name, pageName, r.id, r.size))
				check(
					r.x >= 0 and r.y >= 0 and r.x + r.size <= layout.canvasWidth and r.y + r.size <= layout.canvasHeight,
					string.format(
						"%s %s %s: (%d,%d,%d) outside canvas (%dx%d)",
						vp.name,
						pageName,
						r.id,
						r.x,
						r.y,
						r.size,
						layout.canvasWidth,
						layout.canvasHeight
					)
				)
				for j = i + 1, #rects do
					check(
						not rectsOverlap(r, rects[j]),
						string.format("%s %s: %s overlaps %s", vp.name, pageName, r.id, rects[j].id)
					)
				end
			end
		end

		checkPage("equipment", layout.equipmentSlots)
		local slots = {}
		for _, rect in layout.equipmentSlots do
			slots[rect.id] = rect
		end
		local stone, left, right = slots.StatusStone, slots.Artifact1, slots.Artifact2
		check(math.abs(2 * stone.x + stone.size - layout.canvasWidth) <= 1)
		check(math.abs(2 * stone.y + stone.size - layout.canvasHeight) <= 1)
		check(left.y == stone.y and right.y == stone.y and math.abs(left.x + right.x - 2 * stone.x) <= 1)
		local upper = { "Earring2", "Earring1", "Helmet", "Armor", "Ring1", "Ring2" }
		local lower = { "Gloves", "Necklace", "SubWeapon", "AwakeningWeapon", "MainWeapon", "Belt", "Shoes" }
		for _, arc in { upper, lower } do
			local previous = if arc == upper then left else right
			for i, id in arc do
				local r, mirror = slots[id], slots[arc[#arc + 1 - i]]
				check(left.x < r.x and r.x < right.x, vp.name .. ": artifacts must be outermost")
				check(r.y == mirror.y and math.abs(r.x + mirror.x - 2 * stone.x) <= 1, id .. ": asymmetric")
				check(if arc == upper then r.y < stone.y and r.x > previous.x else r.y > stone.y and r.x < previous.x)
				previous = r
			end
		end
		checkPage("gems", layout.gemSlots)

		-- ต้องครบทุกช่องใน EquipmentConfig.SLOTS (32 ช่อง)
		for _, slot in EquipmentConfig.SLOTS do
			check(seenIds[slot.id] == true, vp.name .. ": missing slot " .. slot.id)
		end
	end
end

local function run()
	local statsCtrl, invCtrl, eqCtrl, ctx = loadClientStack()
	statsCtrl:Init()
	invCtrl:Init()
	eqCtrl:Init()
	statsCtrl:Start()
	invCtrl:Start()
	eqCtrl:Start()

	-- 1) ตรวจตำแหน่งช่องทั้ง 32 ช่องบน 3 ขนาดจอ (ไม่ทับ ไม่ล้น >= 40px)
	verifyAll32SlotLayout(eqCtrl)

	local invGui = findChild(ctx.playerGui, "InventoryGui")
	local eqGui = findChild(ctx.playerGui, "EquipmentGui")
	check(invGui ~= nil and eqGui ~= nil, "both ScreenGuis must exist")
	check(eqGui.ResetOnSpawn == false, "EquipmentGui must have ResetOnSpawn = false")
	check(eqGui.DisplayOrder < invGui.DisplayOrder, "EquipmentGui must stay under InventoryGui LootToast")

	local invPanel = findChild(invGui, "InventoryPanel")
	local toggleBagBtn = findChild(invGui, "ToggleInventoryButton")
	local invHeader = findChild(invPanel, "HeaderBar")
	local invTitle = findChild(invHeader, "Title")
	local openEqBtn = findChild(invHeader, "EquipmentButton")
	local openGemBtn = findChild(invHeader, "GemButton")
	local invCloseBtn = findChild(invHeader, "CloseButton")
	local invDetail = findChild(invPanel, "DetailPanel")
	local invDetailInfo = findChild(invDetail, "DetailInfo")
	local invActionBar = findChild(invDetail, "ActionBar")
	local equipBtn = findChild(invActionBar, "EquipButton")
	local splitBtn = findChild(invActionBar, "SplitButton")
	local discardBtn = findChild(invActionBar, "DiscardButton")
	local cancelDiscardBtn = findChild(invActionBar, "CancelDiscardButton")
	local toastLbl = findChild(invGui, "LootToast")

	-- ปุ่มหัวกระเป๋า (อุปกรณ์, เจ็ม, X) ต้องสูง >= 40px และไม่ทับกันหรือทับชื่อที่จอ 375 และ 844x390
	check(openEqBtn ~= nil and openGemBtn ~= nil and invCloseBtn ~= nil, "bag header must have Equipment, Gem, Close")
	check(openEqBtn.Size.yo >= 40 and openGemBtn.Size.yo >= 40 and invCloseBtn.Size.yo >= 40, "header buttons >= 40px")
	for _, panelW in { 345, 500, 640 } do
		local titleRight = invTitle.Position.xo + (panelW + invTitle.Size.xo)
		local eqRight = panelW + openEqBtn.Position.xo
		local eqLeft = eqRight - openEqBtn.Size.xo
		local gemRight = panelW + openGemBtn.Position.xo
		local gemLeft = gemRight - openGemBtn.Size.xo
		local closeRight = panelW + invCloseBtn.Position.xo
		local closeLeft = closeRight - invCloseBtn.Size.xo
		check(titleRight <= eqLeft, "Title overlaps EquipmentButton at panelW=" .. tostring(panelW))
		check(eqRight <= gemLeft, "EquipmentButton overlaps GemButton at panelW=" .. tostring(panelW))
		check(gemRight <= closeLeft, "GemButton overlaps CloseButton at panelW=" .. tostring(panelW))
		check(closeRight <= panelW, "CloseButton overflows header at panelW=" .. tostring(panelW))
	end

	-- หน้าต่างแยก 2 หน้าต่าง (EquipmentPanel "อุปกรณ์" และ GemPanel "ช่องเจ็ม") ไม่มี PageTabBar
	local eqPanel = findChild(eqGui, "EquipmentPanel")
	local gemPanel = findChild(eqGui, "GemPanel")
	check(eqPanel ~= nil and gemPanel ~= nil, "EquipmentPanel and GemPanel must exist separately")
	check(findChild(eqPanel, "PageTabBar") == nil and findChild(gemPanel, "PageTabBar") == nil, "no PageTabBar")
	local eqHeader = findChild(eqPanel, "HeaderBar")
	local backBtn = findChild(eqHeader, "BackToBagButton")
	local eqCloseBtn = findChild(eqHeader, "CloseButton")
	local eqSlotCanvas = findChild(eqPanel, "SlotCanvas")
	local eqStatsSummary = findChild(eqPanel, "StatsSummary")
	local eqApLbl = findChild(eqStatsSummary, "ApLabel")
	local eqDpLbl = findChild(eqStatsSummary, "DpLabel")
	local eqAccLbl = findChild(eqStatsSummary, "AccuracyLabel")
	local eqEvaLbl = findChild(eqStatsSummary, "EvasionLabel")
	local eqDetailCard = findChild(eqPanel, "DetailCard")
	local eqDetailInfo = findChild(eqDetailCard, "DetailInfo")
	local unequipBtn = findChild(eqDetailCard, "UnequipButton")

	local gemHeader = findChild(gemPanel, "HeaderBar")
	local gemTitle = findChild(gemHeader, "Title")
	local gemBackBtn = findChild(gemHeader, "BackToBagButton")
	local gemSlotCanvas = findChild(gemPanel, "SlotCanvas")
	local gemStatsSummary = findChild(gemPanel, "StatsSummary")
	local gemApLbl = findChild(gemStatsSummary, "ApLabel")
	local gemDpLbl = findChild(gemStatsSummary, "DpLabel")
	local gemAccLbl = findChild(gemStatsSummary, "AccuracyLabel")
	local gemEvaLbl = findChild(gemStatsSummary, "EvasionLabel")
	check(findChild(eqHeader, "Title").Text == "อุปกรณ์" and gemTitle.Text == "ช่องเจ็ม")

	-- 2) จอกว้าง 1280x720: เปิดกระเป๋า -> สลับเปิดหน้าต่างอุปกรณ์และหน้าต่างเจ็ม (เปิดอันหนึ่งปิดอีกอัน) · ปิดกระเป๋า = ปิดทั้งหมด
	invCtrl:UpdateLayoutForViewport(1280, 720)
	eqGui.AbsoluteSize = { Y = 720 - 58 }
	check(eqPanel.AnchorPoint.Y == invPanel.AnchorPoint.Y and eqPanel.Position.ys == invPanel.Position.ys)
	check(eqPanel.Position.yo == 0 and eqPanel.Size.yo == math.round(eqGui.AbsoluteSize.Y * invPanel.Size.ys))
	check(gemPanel.Position.xo == eqPanel.Position.xo and gemPanel.Size.xo == eqPanel.Size.xo)
	eqGui.AbsoluteSize = { Y = 0 }
	invCtrl:SetOpen(true)
	check(invPanel.Visible == true and eqPanel.Visible == false and gemPanel.Visible == false)
	openEqBtn.Activated:Fire()
	check(eqCtrl:GetOpenWindow() == "equipment" and eqPanel.Visible == true and gemPanel.Visible == false)
	check(invPanel.Visible == true and backBtn.Visible == false, "wide screen must show bag + equipment side-by-side")
	-- กดปุ่มเจ็ม → เปิดหน้าต่างเจ็มและปิดหน้าต่างอุปกรณ์อัตโนมัติ
	openGemBtn.Activated:Fire()
	check(eqCtrl:GetOpenWindow() == "gems" and gemPanel.Visible == true and eqPanel.Visible == false)
	check(invPanel.Visible == true and gemBackBtn.Visible == false, "wide screen must show bag + gem side-by-side")
	-- กดปุ่มเจ็มซ้ำ → ปิดหน้าต่างเจ็ม
	openGemBtn.Activated:Fire()
	check(eqCtrl:GetOpenWindow() == nil and gemPanel.Visible == false and eqPanel.Visible == false)
	-- เปิดเจ็มแล้วปิดกระเป๋า → ปิดหน้าต่างเจ็มตาม
	openGemBtn.Activated:Fire()
	check(gemPanel.Visible == true)
	invCtrl:SetOpen(false)
	check(eqCtrl:IsOpen() == false and eqPanel.Visible == false and gemPanel.Visible == false)

	-- จอแคบ 375x812 และจอเตี้ย 844x390: แผงอุปกรณ์/เจ็มแทนที่กระเป๋า และมีปุ่มกลับไปกระเป๋า
	invCtrl:UpdateLayoutForViewport(844, 390)
	invCtrl:SetOpen(true)
	openEqBtn.Activated:Fire()
	check(eqPanel.Visible == true and gemPanel.Visible == false and invPanel.Visible == false)
	check(
		backBtn.Visible == true and toggleBagBtn.Visible == false,
		"844x390 must show back button and hide bag toggle"
	)
	backBtn.Activated:Fire()
	check(eqPanel.Visible == false and invPanel.Visible == true, "back button must return to bag")

	openGemBtn.Activated:Fire()
	check(gemPanel.Visible == true and eqPanel.Visible == false and invPanel.Visible == false)
	check(gemBackBtn.Visible == true)
	gemBackBtn.Activated:Fire()
	check(gemPanel.Visible == false and invPanel.Visible == true, "gem back button must return to bag")

	-- กด I ขณะหน้าต่างเจ็มแทนที่กระเป๋าบนจอแคบ ต้องปิดทั้งคู่และคืนปุ่มกระเป๋า
	invCtrl:UpdateLayoutForViewport(375, 812)
	openGemBtn.Activated:Fire()
	check(gemPanel.Visible == true and invPanel.Visible == false)
	ctx.pressI()
	check(gemPanel.Visible == false and invPanel.Visible == false and toggleBagBtn.Visible == true)

	-- 3) หน้าต่างอุปกรณ์อ่าน AP/DP/แม่นยำ/หลบหลีก จาก StatsController โดยตรง (ไม่คำนวณเอง)
	invCtrl:UpdateLayoutForViewport(1280, 720)
	invCtrl:SetOpen(true)
	openEqBtn.Activated:Fire()
	ctx.statsSnapshotSignal:Fire(makeStatsSnap(99, 77, 66, 55))
	check(eqApLbl.Text == "AP: 99", "AP must read directly from StatsController")
	check(eqDpLbl.Text == "DP: 77", "DP must read directly from StatsController")
	check(eqAccLbl.Text == "ความแม่นยำ: 66", "Accuracy must read directly from StatsController")
	check(eqEvaLbl.Text == "หลบหลีก: 55", "Evasion must read directly from StatsController")

	-- ช่องว่างแสดงชื่อช่องภาษาไทย, ช่องมีของแสดงชื่อไอเทม, หน้าเจ็มแสดง 16 ช่อง + ผลรวมจาก Items
	ctx.invSnapshotSignal:Fire(makeInvSnap({
		{ uid = "u-sword", itemId = "tide_blade", count = 1 },
		{ uid = "u-ring1", itemId = "tide_ring", count = 1 },
		{ uid = "u-ring2", itemId = "tide_ring", count = 1 },
		{ uid = "u-helm", itemId = "shell_helm", count = 1 },
		{ uid = "u-hide", itemId = "monster_hide", count = 5 },
	}, {
		Artifact1 = { uid = "a1", itemId = "mist_compass", count = 1 },
		Gem1 = { uid = "g1", itemId = "ember_gem", count = 1 },
		Gem2 = { uid = "g2", itemId = "cliff_gem", count = 1 },
		Gem3 = { uid = "g3", itemId = "hawk_gem", count = 1 },
		Gem4 = { uid = "g4", itemId = "breeze_gem", count = 1 },
	}, {
		{ uid = "f-blade", itemId = "tide_blade", count = 1 },
	}))

	local mainWeaponSlot = findChild(eqSlotCanvas, "EquipSlot_MainWeapon")
	local gem1Slot = findChild(gemSlotCanvas, "EquipSlot_Gem1")
	check(mainWeaponSlot ~= nil and findChild(eqSlotCanvas, "EquipSlot_Gem1") == nil, "equipment canvas holds gear")
	check(gem1Slot ~= nil and findChild(gemSlotCanvas, "EquipSlot_MainWeapon") == nil, "gem canvas holds gems")
	check(
		findChild(mainWeaponSlot, "NameLabel").Text == "อาวุธหลัก",
		"empty slot must show Thai slot name"
	)

	local artifact = findChild(eqSlotCanvas, "EquipSlot_Artifact1")
	local name, sub = findChild(artifact, "NameLabel"), findChild(artifact, "SubLabel")
	check(sub.Text == "แม่น +1\nหลบ +1" and sub.Size.yo >= 20)
	check(name.Position.yo + name.Size.yo <= sub.Position.yo, "stats overlap name")
	artifact.Activated:Fire()
	check(string.find(eqDetailInfo.Text, "แม่นยำ +1 · หลบหลีก +1", 1, true) ~= nil)

	openGemBtn.Activated:Fire()
	check(findChild(findChild(gemSlotCanvas, "EquipSlot_Gem3"), "SubLabel").Text == "แม่น +2")
	check(findChild(findChild(gemSlotCanvas, "EquipSlot_Gem4"), "SubLabel").Text == "หลบ +2")
	check(eqCtrl:GetOpenWindow() == "gems" and gemPanel.Visible == true and eqPanel.Visible == false)
	check(
		findChild(gem1Slot, "NameLabel").Text == "เจ็มสะเก็ดเพลิง",
		"occupied gem slot must show item name"
	)
	check(gemApLbl.Text == "AP +1" and gemDpLbl.Text == "DP +1", "gem summary must sum AP/DP from Items")
	check(
		gemAccLbl.Text == "ความแม่นยำ +2" and gemEvaLbl.Text == "หลบหลีก +2",
		"gem summary must sum ACC/EVA from Items"
	)

	openEqBtn.Activated:Fire()
	check(eqCtrl:GetOpenWindow() == "equipment" and eqPanel.Visible == true and gemPanel.Visible == false)

	-- 4) ปุ่ม "ใส่" ในกระเป๋าส่วนตัว + ค่าสถานะ + กันขยับปุ่มทิ้ง + ไม่ใช่อุปกรณ์/อยู่แฟมิลี่ไม่มีปุ่ม
	invCtrl:SetActiveTab("personal")
	invCtrl:SelectUid("u-sword")
	check(equipBtn.Visible == true and splitBtn.Visible == false, "wearable in personal tab must show Equip button")
	check(string.find(invDetailInfo.Text, "AP +2", 1, true) ~= nil, "detail info must show item stats")
	local discardOrderBefore = discardBtn.LayoutOrder
	invCtrl:RequestDiscardSelected()
	check(equipBtn.Visible == false and cancelDiscardBtn.Visible == true)
	check(cancelDiscardBtn.LayoutOrder == discardOrderBefore, "cancel discard must keep exact Discard position")
	invCtrl:CancelDiscard()
	check(equipBtn.Visible == true and discardBtn.LayoutOrder == discardOrderBefore)

	-- ไอเทมที่ไม่ใช่อุปกรณ์ต้องไม่มีปุ่มใส่
	invCtrl:SelectUid("u-hide")
	check(equipBtn.Visible == false and splitBtn.Visible == true, "non-wearable material must not show Equip button")

	-- อุปกรณ์ในแท็บแฟมิลี่ต้องไม่มีปุ่มใส่
	invCtrl:SetActiveTab("family")
	invCtrl:SelectUid("f-blade")
	check(equipBtn.Visible == false, "wearable in family tab must not show Equip button")
	invCtrl:SetActiveTab("personal")

	-- 4b) การเลือกช่องปลายทาง: แหวน 2 วง, เลือกช่องไว้ก่อน, และสลับเมื่อเต็ม
	-- ว่างทั้ง 2 ช่อง -> ใส่ลง Ring1 โดยไม่แก้ state ฝั่ง Client เอง
	invCtrl:SelectUid("u-ring1")
	equipBtn.Activated:Fire()
	check(#ctx.equipPayloads == 1)
	check(ctx.equipPayloads[1].uid == "u-ring1" and ctx.equipPayloads[1].slot == "Ring1")
	check(invCtrl:GetSnapshot().equipped.Ring1 == nil, "client must not mutate equipped state before server snapshot")

	-- Server ส่ง snapshot หลังใส่ Ring1 -> ใส่แหวนวงที่ 2 ต้องลงช่องว่างแรก Ring2
	ctx.invSnapshotSignal:Fire(makeInvSnap({
		{ uid = "u-ring2", itemId = "tide_ring", count = 1 },
		{ uid = "u-ring3", itemId = "tide_ring", count = 1 },
		{ uid = "u-helm", itemId = "shell_helm", count = 1 },
	}, {
		Ring1 = { uid = "u-ring1", itemId = "tide_ring", count = 1 },
	}))
	invCtrl:SelectUid("u-ring2")
	equipBtn.Activated:Fire()
	check(#ctx.equipPayloads == 2)
	check(
		ctx.equipPayloads[2].uid == "u-ring2" and ctx.equipPayloads[2].slot == "Ring2",
		"second ring goes to empty Ring2"
	)

	-- เต็มทั้ง Ring1/Ring2 และไม่ได้เลือกช่อง -> สลับกับช่องแรก Ring1
	ctx.invSnapshotSignal:Fire(makeInvSnap({
		{ uid = "u-ring3", itemId = "tide_ring", count = 1 },
		{ uid = "u-helm", itemId = "shell_helm", count = 1 },
	}, {
		Ring1 = { uid = "u-ring1", itemId = "tide_ring", count = 1 },
		Ring2 = { uid = "u-ring2", itemId = "tide_ring", count = 1 },
	}))
	invCtrl:SelectUid("u-ring3")
	equipBtn.Activated:Fire()
	check(#ctx.equipPayloads == 3)
	check(
		ctx.equipPayloads[3].uid == "u-ring3" and ctx.equipPayloads[3].slot == "Ring1",
		"full rings must swap first matching slot"
	)

	-- ผู้เล่นแตะเลือกช่อง Ring2 ไว้ -> กดใส่แหวนต้องลง Ring2 แต่กดใส่หมวกต้องลง Helmet (ชนิดไม่ตรง Ring2)
	local ring2Slot = findChild(eqSlotCanvas, "EquipSlot_Ring2")
	ring2Slot.Activated:Fire()
	check(eqCtrl:GetSelectedSlot() == "Ring2")
	invCtrl:SelectUid("u-ring3")
	equipBtn.Activated:Fire()
	check(ctx.equipPayloads[4].slot == "Ring2", "selected matching slot Ring2 must take priority")

	invCtrl:SelectUid("u-helm")
	equipBtn.Activated:Fire()
	check(ctx.equipPayloads[5].slot == "Helmet", "non-matching selected slot must fall back to Helmet")

	-- 5) ถอดอุปกรณ์: แตะช่องที่มีของ -> แสดงชื่อ+ค่า + ปุ่ม "ถอด" -> ส่ง UnequipIntent ไม่แก้ state เอง
	ring2Slot.Activated:Fire()
	check(unequipBtn.Visible == true, "occupied slot must show Unequip button")
	check(
		string.find(eqDetailInfo.Text, "แหวนเกลียวสมุทร", 1, true) ~= nil
			and string.find(eqDetailInfo.Text, "AP +1", 1, true) ~= nil
	)
	unequipBtn.Activated:Fire()
	check(#ctx.unequipPayloads == 1 and ctx.unequipPayloads[1].slot == "Ring2")
	check(invCtrl:GetSnapshot().equipped.Ring2 ~= nil, "client must not mutate state on unequip before snapshot")

	-- จอแคบ 375x812: แตะช่องว่าง Ring2 แล้วพากลับไปกระเป๋าส่วนตัวโดยจำช่องไว้ -> ใส่แหวนลง Ring2
	ctx.invSnapshotSignal:Fire(makeInvSnap({
		{ uid = "u-ring2", itemId = "tide_ring", count = 1 },
		{ uid = "u-ring3", itemId = "tide_ring", count = 1 },
	}, {}))
	invCtrl:UpdateLayoutForViewport(375, 812)
	eqCtrl:SetOpen(true)
	check(eqPanel.Visible == true and invPanel.Visible == false)
	invCtrl:SetActiveTab("family")
	ring2Slot.Activated:Fire()
	check(
		eqPanel.Visible == false and invPanel.Visible == true,
		"tapping empty slot on narrow screen must return to bag"
	)
	check(invCtrl:GetActiveTab() == "personal", "returning from empty slot must switch to personal tab")
	check(invCtrl:GetPreferredEquipSlot() == "Ring2", "must remember empty slot Ring2")
	invCtrl:SelectUid("u-ring2")
	equipBtn.Activated:Fire()
	check(
		ctx.equipPayloads[6].uid == "u-ring2" and ctx.equipPayloads[6].slot == "Ring2",
		"remembered empty slot must be used"
	)
	check(invCtrl:GetPreferredEquipSlot() == nil, "remembered slot clears after one-shot equip when panel is closed")

	-- 6) ข้อความ error ภาษาไทยครบทุก reason ของ EquipmentModel / InventoryService
	local errorCases = {
		{
			action = "equip",
			reason = "wrong_slot",
			expect = "ไอเทมนี้ไม่สามารถใส่ในช่องที่เลือกได้",
		},
		{
			action = "unequip",
			reason = "empty_slot",
			expect = "ช่องนี้ไม่มีอุปกรณ์ให้ถอด",
		},
		{
			action = "equip",
			reason = "invalid_slot",
			expect = "ช่องสวมใส่ไม่ถูกต้อง",
		},
		{
			action = "equip",
			reason = "invalid_uid",
			expect = "ข้อมูลไอเทมไม่ถูกต้อง",
		},
		{
			action = "equip",
			reason = "not_loaded",
			expect = "ข้อมูลตัวละครยังไม่พร้อมใช้งาน",
		},
		{
			action = "unequip",
			reason = "inventory_full",
			expect = "กระเป๋าส่วนตัวเต็ม ถอดไม่ได้",
		},
		{
			action = "equip",
			reason = "dead",
			expect = "ไม่สามารถจัดการกระเป๋าได้ขณะตาย",
		},
	}
	for _, case in errorCases do
		ctx.actionResultSignal:Fire(RemoteProtocol.EncodeInventoryActionResult({
			ok = false,
			action = case.action :: any,
			reason = case.reason,
		}))
		check(
			toastLbl.Visible == true and toastLbl.Text == case.expect,
			string.format(
				"%s/%s toast mismatch: got '%s', expected '%s'",
				case.action,
				case.reason,
				toastLbl.Text,
				case.expect
			)
		)
	end

	-- จอกว้าง: เลือก Gem1 ครั้งเดียว เจ็มถัดไปต้องลงช่องว่างแม้แผงยังเปิด
	invCtrl:UpdateLayoutForViewport(1280, 720)
	eqCtrl:SetWindow("gems")
	local firstGem = { uid = "g1", itemId = "ember_gem", count = 1 }
	local secondGem = { uid = "g2", itemId = "cliff_gem", count = 1 }
	ctx.invSnapshotSignal:Fire(makeInvSnap({ firstGem, secondGem }, {}))
	gem1Slot.Activated:Fire()
	check(eqCtrl:IsOpen() and eqCtrl:GetSelectedSlot() == "Gem1")
	local sent = #ctx.equipPayloads
	invCtrl:SelectUid("g1")
	equipBtn.Activated:Fire()
	check(ctx.equipPayloads[sent + 1].slot == "Gem1")
	ctx.invSnapshotSignal:Fire(makeInvSnap({ secondGem }, { Gem1 = firstGem }))
	invCtrl:SelectUid("g2")
	equipBtn.Activated:Fire()
	check(ctx.equipPayloads[sent + 2].slot == "Gem2", "second gem goes to empty Gem2")
	check(eqCtrl:IsOpen() and eqCtrl:GetSelectedSlot() == nil and invCtrl:GetPreferredEquipSlot() == nil)

	-- 7) ตาย (HP=0) ไม่พัง และปุ่มปิดบนจอกว้างปิดเฉพาะแผงอุปกรณ์ · Stop เคลียร์ connection ทั้งหมด
	ctx.statsSnapshotSignal:Fire(makeStatsSnap(25, 10, 60, 0, 0))
	invCtrl:UpdateLayoutForViewport(1280, 720)
	eqCtrl:SetOpen(true)
	eqCloseBtn.Activated:Fire()
	check(eqCtrl:IsOpen() == false and invCtrl:IsOpen() == true, "wide CloseButton closes only equipment panel")

	eqCtrl:Stop()
	check(findChild(ctx.playerGui, "EquipmentGui") == nil, "Stop must destroy EquipmentGui")
	-- ยิง event หลัง Stop ต้องไม่ error และไม่ส่ง intent
	local unequipCountBefore = #ctx.unequipPayloads
	ctx.statsSnapshotSignal:Fire(makeStatsSnap(40, 20, 60, 10))
	ctx.invSnapshotSignal:Fire(makeInvSnap({}, {}))
	unequipBtn.Activated:Fire()
	openEqBtn.Activated:Fire()
	check(#ctx.unequipPayloads == unequipCountBefore and eqCtrl:IsOpen() == false, "Stop must clear all connections")

	invCtrl:Stop()
	statsCtrl:Stop()
	check(ctx.statsSnapshotSignal.ListenerCount() == 0, "StatsController Stop must disconnect remote")
	check(ctx.invSnapshotSignal.ListenerCount() == 0, "InventoryController Stop must disconnect remote")
end

return {
	run = run,
}
