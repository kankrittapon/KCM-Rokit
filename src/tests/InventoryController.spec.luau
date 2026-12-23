--!strict
--[[
	InventoryController.spec — ทดสอบ:
	1) ผูกปุ่ม I ผ่าน ContextActionService (priority สูงกว่ากล้อง, Begin เท่านั้นที่ toggle, TextBox focus ไม่เปิด, Stop Unbind)
	2) 3 แท็บ (ส่วนตัว / ตีบวก / แฟมิลี่), แสดงเงิน Gold มีคอมมา, แท็บตีบวกแสดง "ไม่จำกัด"
	3) จำแท็บและช่องที่เลือกเมื่อ snapshot ใหม่มา · ถ้าของหายไปล้างการเลือกและการยืนยันทิ้ง (กันทิ้งผิดชิ้น)
	4) ปุ่มย้าย/ทิ้งส่ง Remote ถูกต้อง (ทิ้งต้องยืนยัน 2 ขั้น) และใช้ slot pool ซ้ำไม่สร้างใหม่ทุก snapshot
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
	}
end

local function makeInstance(className: string): any
	local propSignals: { [string]: any } = {}
	local data: { [string]: any } = {
		ClassName = className,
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

local function loadInventoryController()
	local boundAction: {
		name: string,
		fn: (string, any, any) -> any,
		priority: number,
		key: any,
	}? = nil
	local unboundActions: { string } = {}
	local focusedTextBox: any = nil
	local movePayloads: { any } = {}
	local discardPayloads: { any } = {}
	local splitPayloads: { any } = {}
	local sortPayloads: { any } = {}
	local equipPayloads: { any } = {}

	local snapshotSignal = makeSignal()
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
			table.insert(unboundActions, name)
			if boundAction ~= nil and boundAction.name == name then
				boundAction = nil
			end
		end,
	}

	local UserInputService = {
		GetFocusedTextBox = function()
			return focusedTextBox
		end,
	}

	local Players = {
		LocalPlayer = localPlayer,
	}

	local ReplicatedStorage = makeNode("ReplicatedStorage")

	local RemotesStub = {
		Get = function(key: string)
			if key == "InventorySnapshot" then
				return { OnClientEvent = snapshotSignal }
			elseif key == "LootNotice" then
				return { OnClientEvent = lootSignal }
			elseif key == "InventoryActionResult" then
				return { OnClientEvent = actionResultSignal }
			elseif key == "InventoryMoveIntent" then
				return {
					FireServer = function(_, payload: any)
						table.insert(movePayloads, payload)
					end,
				}
			elseif key == "InventoryDiscardIntent" then
				return {
					FireServer = function(_, payload: any)
						table.insert(discardPayloads, payload)
					end,
				}
			elseif key == "InventorySplitIntent" then
				return {
					FireServer = function(_, payload: any)
						table.insert(splitPayloads, payload)
					end,
				}
			elseif key == "InventorySortIntent" then
				return {
					FireServer = function(_, payload: any)
						table.insert(sortPayloads, payload)
					end,
				}
			elseif key == "EquipIntent" then
				return {
					FireServer = function(_, payload: any)
						table.insert(equipPayloads, payload)
					end,
				}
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

	local env = setmetatable({
		game = gameStub,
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
			end
			error("unexpected require: " .. tostring(path))
		end,
	}, { __index = getfenv(0) })

	local source = fs.readFile("src/client/Controllers/InventoryController.luau")
	local chunk, err = (loadstring :: any)(source, "@InventoryController.luau")
	assert(chunk, err)
	setfenv(chunk :: any, env)
	local controller = (chunk :: any)()

	return controller,
		{
			getBoundAction = function()
				return boundAction
			end,
			unboundActions = unboundActions,
			setFocusedTextBox = function(box: any)
				focusedTextBox = box
			end,
			playerGui = playerGui,
			snapshotSignal = snapshotSignal,
			actionResultSignal = actionResultSignal,
			movePayloads = movePayloads,
			discardPayloads = discardPayloads,
			splitPayloads = splitPayloads,
			sortPayloads = sortPayloads,
			equipPayloads = equipPayloads,
		}
end

local function findChild(parent: any, name: string): any
	for _, child in parent:GetChildren() do
		if child.Name == name then
			return child
		end
	end
	return nil
end

local function makeSnap(
	personalItems: { any },
	enchantItems: { any },
	familyItems: { any },
	gold: number,
	travelerCoins: number?
)
	return RemoteProtocol.EncodeInventorySnapshot({
		equipped = {},
		personal = {
			items = personalItems,
			usedSlots = #personalItems,
			maxSlots = 50,
			usedWeight = 10,
			maxWeight = 515,
		},
		enchant = {
			items = enchantItems,
			usedSlots = #enchantItems,
			maxSlots = nil,
			usedWeight = 2,
			maxWeight = nil,
		},
		family = {
			items = familyItems,
			usedSlots = #familyItems,
			maxSlots = 50,
			usedWeight = 4,
			maxWeight = 500,
		},
		gold = gold,
		travelerCoins = travelerCoins or 0,
	})
end

local function run()
	local ctrl, ctx = loadInventoryController()
	ctrl:Init()
	ctrl:Start()

	-- 1) ปุ่ม I ผ่าน ContextActionService: Begin เท่านั้นที่ toggle, TextBox focus คืน Pass
	local action = ctx.getBoundAction()
	check(action ~= nil and action.priority > EnumStub.ContextActionPriority.Medium.Value)
	check(action.key == EnumStub.KeyCode.I)

	local gui = findChild(ctx.playerGui, "InventoryGui")
	check(gui.DisplayOrder == 10)
	local panel = findChild(gui, "InventoryPanel")
	local headerBar = findChild(panel, "HeaderBar")
	local toolbarRow = findChild(panel, "ToolbarRow")
	local searchBox = findChild(toolbarRow, "SearchBox")
	local clearSearchBtn = findChild(toolbarRow, "ClearSearchButton")
	local sortBtn = findChild(toolbarRow, "SortButton")
	local toggleBtn = findChild(gui, "ToggleInventoryButton")
	local closeBtn = findChild(headerBar, "CloseButton")
	check(panel.Visible == false and toggleBtn.Visible == true)

	check(action.fn(action.name, EnumStub.UserInputState.Begin, {}) == EnumStub.ContextActionResult.Sink)
	check(panel.Visible == true)
	check(toggleBtn.Visible == false, "toggle button must hide while bag is open")
	check(action.fn(action.name, EnumStub.UserInputState.End, {}) == EnumStub.ContextActionResult.Sink)
	check(panel.Visible == true)
	check(action.fn(action.name, EnumStub.UserInputState.Cancel, {}) == EnumStub.ContextActionResult.Pass)
	check(panel.Visible == true)

	ctx.setFocusedTextBox(searchBox)
	check(action.fn(action.name, EnumStub.UserInputState.Begin, {}) == EnumStub.ContextActionResult.Pass)
	check(panel.Visible == true, "typing I inside SearchBox must not close bag")
	ctx.setFocusedTextBox(nil)

	-- ปิดด้วยปุ่ม X หรือคีย์ I ต้องคืนปุ่ม toggle
	closeBtn.Activated:Fire()
	check(panel.Visible == false and toggleBtn.Visible == true)
	check(action.fn(action.name, EnumStub.UserInputState.Begin, {}) == EnumStub.ContextActionResult.Sink)
	check(panel.Visible == true and toggleBtn.Visible == false)
	check(action.fn(action.name, EnumStub.UserInputState.Begin, {}) == EnumStub.ContextActionResult.Sink)
	check(panel.Visible == false and toggleBtn.Visible == true)

	-- 2) Snapshot 3 กระเป๋า + เงิน Gold & เหรียญนักเดินทาง มีคอมมา + slot pool ไม่สร้างซ้ำ
	ctx.snapshotSignal:Fire(
		makeSnap(
			{ { uid = "u1", itemId = "monster_hide", count = 10 }, { uid = "u2", itemId = "sharp_fang", count = 1 } },
			{ { uid = "e1", itemId = "enchant_stone", count = 2 } },
			{ { uid = "f1", itemId = "guardian_core", count = 1 } },
			12345,
			1500
		)
	)
	local summaryRow = findChild(panel, "SummaryRow")
	local goldLbl = findChild(summaryRow, "GoldLabel")
	local coinsLbl = findChild(summaryRow, "TravelerCoinsLabel")
	check(goldLbl.Text == "เงิน: 12,345 Gold")
	check(coinsLbl.Text == "เหรียญนักเดินทาง: 1,500")

	local grid = findChild(panel, "ItemGrid")
	local slot1Before = findChild(grid, "Slot_1")
	check(slot1Before ~= nil and slot1Before.LayoutOrder == 1)

	-- เลือก u1 แล้วกดทิ้งครั้งแรก (เข้าโหมดยืนยัน ยังไม่ยิง Remote, ปุ่มยกเลิกมาอยู่ตำแหน่งปุ่มทิ้งเดิม)
	ctrl:SelectUid("u1")
	check(ctrl:GetSelectedUid() == "u1" and not ctrl:IsConfirmingDiscard())
	local detailPanel = findChild(panel, "DetailPanel")
	local detailInfo = findChild(detailPanel, "DetailInfo")
	local actionBar = findChild(detailPanel, "ActionBar")
	local discardBtn = findChild(actionBar, "DiscardButton")
	local confirmBtn = findChild(actionBar, "ConfirmDiscardButton")
	local cancelBtn = findChild(actionBar, "CancelDiscardButton")
	local origDiscardOrder = discardBtn.LayoutOrder

	ctrl:RequestDiscardSelected()
	check(ctrl:IsConfirmingDiscard() and #ctx.discardPayloads == 0)
	check(cancelBtn.Visible and confirmBtn.Visible and not discardBtn.Visible)
	check(cancelBtn.LayoutOrder == origDiscardOrder, "cancel button must replace original discard slot")
	check(confirmBtn.LayoutOrder ~= origDiscardOrder, "confirm button must not occupy original discard slot")
	check(string.find(detailInfo.Text, "หนังมอนสเตอร์", 1, true) ~= nil)
	check(string.find(detailInfo.Text, "x10", 1, true) ~= nil)

	-- แตะปุ่มทิ้งรัวครั้งที่ 2 (RequestDiscardSelected ซ้ำ) ต้องยังไม่ทิ้งของ!
	ctrl:RequestDiscardSelected()
	check(#ctx.discardPayloads == 0, "double-tap on discard must not immediately discard")

	-- snapshot ใหม่ที่จำนวน u1 เปลี่ยน (10 → 12): ต้องยกเลิกการยืนยันอัตโนมัติ (แต่ยังเลือก u1 และ reuse slot pool เดิม)
	ctx.snapshotSignal:Fire(
		makeSnap(
			{ { uid = "u1", itemId = "monster_hide", count = 12 }, { uid = "u2", itemId = "sharp_fang", count = 1 } },
			{ { uid = "e1", itemId = "enchant_stone", count = 2 } },
			{ { uid = "f1", itemId = "guardian_core", count = 1 } },
			12345
		)
	)
	check(ctrl:GetSelectedUid() == "u1" and not ctrl:IsConfirmingDiscard(), "count change must cancel discard confirm")
	check(findChild(grid, "Slot_1") == slot1Before, "slot pool must be reused across snapshots")

	-- เข้าโหมดยืนยันใหม่ (x12) แล้ว snapshot ใหม่ที่ u1 หายไป: ต้องล้างทั้ง selectedUid และ confirmDiscard
	ctrl:RequestDiscardSelected()
	check(ctrl:IsConfirmingDiscard())
	ctx.snapshotSignal:Fire(
		makeSnap(
			{ { uid = "u2", itemId = "sharp_fang", count = 1 } },
			{ { uid = "e1", itemId = "enchant_stone", count = 2 } },
			{ { uid = "f1", itemId = "guardian_core", count = 1 } },
			12345
		)
	)
	check(ctrl:GetSelectedUid() == nil and not ctrl:IsConfirmingDiscard())

	-- กดย้าย u2 (ส่วนตัว → แฟมิลี่) และยืนยันทิ้ง 2 ขั้นผ่าน ConfirmDiscardSelected
	ctrl:SelectUid("u2")
	ctrl:RequestMoveSelected()
	check(#ctx.movePayloads == 1 and ctx.movePayloads[1].uid == "u2")
	check(ctx.movePayloads[1].from == "personal" and ctx.movePayloads[1].to == "family")

	ctrl:RequestDiscardSelected()
	check(ctrl:IsConfirmingDiscard() and #ctx.discardPayloads == 0)
	ctrl:ConfirmDiscardSelected()
	check(not ctrl:IsConfirmingDiscard() and #ctx.discardPayloads == 1 and ctx.discardPayloads[1].uid == "u2")

	-- แท็บตีบวกแสดง "ไม่จำกัด", ย้ายไม่ได้ และตอนยืนยันทิ้งปุ่มยกเลิกอยู่ตำแหน่งที่ 1 (แทนปุ่มทิ้งเดิม)
	ctrl:SetActiveTab("enchant")
	check(ctrl:GetActiveTab() == "enchant")
	local slotsLbl = findChild(summaryRow, "SlotsLabel")
	local weightLbl = findChild(summaryRow, "WeightLabel")
	check(string.find(slotsLbl.Text, "ไม่จำกัด", 1, true) ~= nil)
	check(string.find(weightLbl.Text, "ไม่จำกัด", 1, true) ~= nil)
	ctrl:SelectUid("e1")
	local splitBtn = findChild(actionBar, "SplitButton")
	check(splitBtn ~= nil and splitBtn.Visible == false, "enchant must hide SplitButton")
	ctrl:RequestSplitSelected()
	check(#ctx.splitPayloads == 0, "must not send split intent from enchant tab")
	ctrl:RequestMoveSelected()
	check(#ctx.movePayloads == 1, "must not send move intent from enchant tab")
	ctrl:RequestDiscardSelected()
	check(cancelBtn.LayoutOrder == 1 and confirmBtn.LayoutOrder == 2, "enchant confirm must keep cancel at slot 1")
	sortBtn.Activated:Fire()
	check(#ctx.sortPayloads == 1 and ctx.sortPayloads[1].bag == "enchant")

	-- ซ่อนปุ่มแบ่งครึ่งเมื่อ count < 2 หรือของไม่รู้จัก
	ctrl:SetActiveTab("personal")
	ctx.snapshotSignal:Fire(
		makeSnap(
			{
				{ uid = "u_one", itemId = "monster_hide", count = 1 },
				{ uid = "u_unk", itemId = "unknown_legacy", count = 5 },
				{ uid = "u_many", itemId = "monster_hide", count = 6 },
			},
			{ { uid = "e1", itemId = "enchant_stone", count = 2 } },
			{ { uid = "f1", itemId = "guardian_core", count = 4 } },
			12345
		)
	)
	ctrl:SelectUid("u_one")
	check(splitBtn.Visible == false, "count < 2 must hide SplitButton")
	ctrl:RequestSplitSelected()
	check(#ctx.splitPayloads == 0, "count < 2 must not fire SplitIntent")

	ctrl:SelectUid("u_unk")
	check(splitBtn.Visible == false, "unknown item must hide SplitButton")
	ctrl:RequestSplitSelected()
	check(#ctx.splitPayloads == 0, "unknown item must not fire SplitIntent")

	ctrl:SelectUid("u_many")
	check(splitBtn.Visible == true, "count >= 2 must show SplitButton")
	-- ยืนยันว่าปุ่มทิ้งยังคงตำแหน่งเดิม (LayoutOrder 2) และปุ่มยกเลิกมาแทนที่ตำแหน่งเดิมเมื่อยืนยันทิ้ง
	check(discardBtn.LayoutOrder == 2 and splitBtn.LayoutOrder == 3)
	ctrl:RequestDiscardSelected()
	check(splitBtn.Visible == false, "SplitButton must hide while confirming discard")
	ctrl:RequestSplitSelected()
	check(not ctrl:IsConfirmingDiscard(), "split must cancel discard confirmation")
	check(#ctx.splitPayloads == 1 and ctx.splitPayloads[1].v == RemoteProtocol.PAYLOAD_VERSION)
	check(ctx.splitPayloads[1].uid == "u_many" and ctx.splitPayloads[1].bag == "personal")
	ctrl:RequestDiscardSelected()
	check(cancelBtn.LayoutOrder == 2 and confirmBtn.LayoutOrder == 1)

	-- กดปุ่มจัดเรียงระหว่างรอยืนยันทิ้ง → ยกเลิกการยืนยัน, ส่ง SortIntent และไม่แก้ snapshot เอง
	check(sortBtn ~= nil and sortBtn.Text == "จัดเรียง")
	sortBtn.Activated:Fire()
	check(not ctrl:IsConfirmingDiscard(), "sort must cancel discard confirmation")
	check(#ctx.sortPayloads == 2)
	check(ctx.sortPayloads[2].v == RemoteProtocol.PAYLOAD_VERSION and ctx.sortPayloads[2].bag == "personal")
	check(#ctrl:GetSnapshot().personal.items == 3, "client must not mutate snapshot before server replies")

	-- แท็บแฟมิลี่ใช้ SplitButton และ SortButton ได้เช่นกัน
	ctrl:SetActiveTab("family")
	ctrl:SelectUid("f1")
	check(splitBtn.Visible == true, "family stack count=4 must show SplitButton")
	splitBtn.Activated:Fire()
	check(#ctx.splitPayloads == 2 and ctx.splitPayloads[2].uid == "f1" and ctx.splitPayloads[2].bag == "family")
	sortBtn.Activated:Fire()
	check(#ctx.sortPayloads == 3 and ctx.sortPayloads[3].bag == "family")

	-- Toast แจ้งเหตุผลที่แบ่งกองไม่ได้
	local toast = findChild(gui, "LootToast")
	ctx.actionResultSignal:Fire(
		RemoteProtocol.EncodeInventoryActionResult({ ok = false, action = "split", reason = "invalid_count" })
	)
	check(
		toast.Visible == true and string.find(toast.Text, "อย่างน้อย 2 ชิ้น", 1, true) ~= nil
	)
	ctx.actionResultSignal:Fire(
		RemoteProtocol.EncodeInventoryActionResult({ ok = false, action = "split", reason = "bag_not_allowed" })
	)
	check(string.find(toast.Text, "แบ่งกอง", 1, true) ~= nil)
	ctx.actionResultSignal:Fire(
		RemoteProtocol.EncodeInventoryActionResult({ ok = false, action = "split", reason = "inventory_full" })
	)
	check(toast.Visible == true and string.find(toast.Text, "ช่องเต็ม", 1, true) ~= nil)

	-- หลังจัดเรียง uid ที่เลือกหายไป → ล้างการเลือก
	ctx.snapshotSignal:Fire(
		makeSnap(
			{},
			{ { uid = "e1", itemId = "enchant_stone", count = 2 } },
			{ { uid = "f_new", itemId = "guardian_core", count = 4 } },
			12345
		)
	)
	check(ctrl:GetSelectedUid() == nil, "missing selected uid after sort snapshot must clear selection")

	-- 2b) ค้นหาแบบ plain text, อักขระพิเศษ (% . [), ล้างแล้วกลับมาครบ, สลับแท็บแล้วล้าง, ล้างการเลือก+ยืนยันทิ้งเมื่อถูกกรองออก
	ctrl:SetActiveTab("personal")
	ctx.snapshotSignal:Fire(
		makeSnap(
			{
				{ uid = "srch-1", itemId = "monster_hide", count = 5 },
				{ uid = "srch-2", itemId = "sharp_fang", count = 3 },
				{ uid = "srch-3", itemId = "item_[%1].raw", count = 2 },
			},
			{ { uid = "e1", itemId = "enchant_stone", count = 2 } },
			{ { uid = "f1", itemId = "guardian_core", count = 4 } },
			12345
		)
	)
	local slot1 = findChild(grid, "Slot_1")
	local slot2 = findChild(grid, "Slot_2")
	local slot3 = findChild(grid, "Slot_3")
	check(findChild(slot1, "CountLabel").Text == "5" and findChild(slot2, "CountLabel").Text == "3")

	-- เลือก srch-1 แล้วเข้าโหมดยืนยันทิ้ง → ค้นหา "เขี้ยว" ซึ่งกรอง srch-1 ออก → ต้องล้างการเลือกและยกเลิกการยืนยันทิ้ง
	ctrl:SelectUid("srch-1")
	ctrl:RequestDiscardSelected()
	check(ctrl:GetSelectedUid() == "srch-1" and ctrl:IsConfirmingDiscard())
	searchBox.Text = "เขี้ยว"
	check(ctrl:GetSearchQuery() == "เขี้ยว" and clearSearchBtn.Visible == true)
	check(
		ctrl:GetSelectedUid() == nil and not ctrl:IsConfirmingDiscard(),
		"filtered-out item must clear selection & discard confirm"
	)
	check(findChild(slot1, "CountLabel").Text == "3" and findChild(slot2, "CountLabel").Text == "")

	-- อักขระพิเศษ Lua pattern (%, ., [) ต้องไม่ error และจับคู่ตรงตัวแบบ plain text
	searchBox.Text = "[%1]."
	check(ctrl:GetSearchQuery() == "[%1].")
	check(findChild(slot1, "CountLabel").Text == "2" and findChild(slot2, "CountLabel").Text == "")

	-- ล้างค้นหาด้วยปุ่ม Clear → กลับมาครบทั้ง 3 กอง
	clearSearchBtn.Activated:Fire()
	check(ctrl:GetSearchQuery() == "" and searchBox.Text == "" and clearSearchBtn.Visible == false)
	check(
		findChild(slot1, "CountLabel").Text == "5"
			and findChild(slot2, "CountLabel").Text == "3"
			and findChild(slot3, "CountLabel").Text == "2"
	)

	-- สลับแท็บต้องล้างข้อความค้นหา และขีดเส้นใต้ย้ายตามแท็บที่เลือก
	searchBox.Text = "หนัง"
	check(ctrl:GetSearchQuery() == "หนัง")
	ctrl:SetActiveTab("family")
	check(ctrl:GetSearchQuery() == "" and searchBox.Text == "", "tab switch must clear search query")
	local tabBar = findChild(panel, "TabBar")
	local tabButtons = findChild(tabBar, "TabButtons")
	check(findChild(findChild(tabButtons, "Tab_family"), "Underline").Visible == true)
	check(findChild(findChild(tabButtons, "Tab_personal"), "Underline").Visible == false)

	-- 2c) Responsive layout, การชิดขวาบนจอกว้าง, ซ่อนรายละเอียด + ขยายตาราง/คำนวณคอลัมน์ใหม่, สัญลักษณ์หมวด/สีพื้น, เลื่อนช่องที่เลือกให้อยู่ในกรอบ
	ctrl:SetActiveTab("personal")
	ctx.snapshotSignal:Fire(makeSnap({
		{ uid = "cat-m", itemId = "monster_hide", count = 5 },
		{ uid = "cat-r", itemId = "sharp_fang", count = 3 },
		{ uid = "cat-b", itemId = "guardian_core", count = 1 },
		{ uid = "cat-u", itemId = "unknown_item_x", count = 2 },
	}, { { uid = "cat-e", itemId = "enchant_stone", count = 4 } }, {}, 100))
	-- ชื่อเต็มพร้อม TextTruncate = AtEnd + สัญลักษณ์หมวด (Material="M", Enchant="+", unknown="?") + พื้นช่องสีจางต่างกันตามความหายาก
	check(findChild(slot1, "NameLabel").Text == "หนังมอนสเตอร์")
	check(findChild(slot1, "NameLabel").TextTruncate == EnumStub.TextTruncate.AtEnd)
	check(findChild(slot1, "CategoryLabel").Text == "M")
	check(findChild(slot3, "NameLabel").Text == "แกนผู้พิทักษ์")
	check(findChild(findChild(grid, "Slot_4"), "CategoryLabel").Text == "?")
	check(slot1.BackgroundColor3 ~= slot2.BackgroundColor3, "Common and Rare slots must have distinct background tints")
	check(
		slot2.BackgroundColor3 ~= slot3.BackgroundColor3,
		"Rare and MiniBoss slots must have distinct background tints"
	)

	ctrl:SetActiveTab("enchant")
	check(findChild(slot1, "CategoryLabel").Text == "+", "Enchant category badge must be +")
	ctrl:SetActiveTab("personal")

	-- ไม่ได้เลือกไอเทม → DetailPanel ซ่อนอยู่ · เลือกแล้ว DetailPanel โผล่
	check(
		ctrl:IsDetailVisible() == false and detailPanel.Visible == false,
		"DetailPanel must hide when nothing selected"
	)

	-- 1280x720: ชิดขวา (เหลือที่ด้านซ้ายสำหรับแผงอุปกรณ์ ~480px), 8 คอลัมน์, ช่อง >= 40px
	ctrl:UpdateLayoutForViewport(1280, 720)
	check(ctrl:IsCompactLayout() == false and ctrl:IsRightAligned() == true, "1280x720 must align bag to the right")
	check(panel.AnchorPoint.X == 1, "right-aligned bag must anchor on right edge")
	check(ctrl:GetGridColumns() == 8 and ctrl:GetGridCellSize() >= 40, "1280x720 must use 8 columns with >=40px cells")

	-- 844x390: อยู่กลาง · ตอนซ่อนรายละเอียดตารางกว้างเต็ม (8 คอลัมน์) · ตอนเลือกไอเทมแผงโผล่ขวา ตารางหดและคำนวณคอลัมน์ใหม่ (7 คอลัมน์)
	ctrl:UpdateLayoutForViewport(844, 390)
	check(
		ctrl:IsCompactLayout() == true and ctrl:IsRightAligned() == false,
		"844x390 must stay centered in compact mode"
	)
	check(ctrl:GetGridColumns() == 8 and ctrl:GetGridCellSize() >= 40, "844x390 with hidden detail expands to 8 cols")
	ctrl:SelectUid("cat-m")
	check(ctrl:IsDetailVisible() == true and detailPanel.Visible == true)
	check(ctrl:GetGridColumns() == 7 and ctrl:GetGridCellSize() >= 40, "844x390 with visible detail shrinks to 7 cols")
	ctrl:SelectUid(nil)
	check(
		ctrl:IsDetailVisible() == false and ctrl:GetGridColumns() == 8,
		"clearing selection restores 8 cols on 844x390"
	)

	-- เลือกช่องแถวล่างสุดบน 844x390 เมื่อตารางหด → CanvasPosition ต้องเลื่อนตามให้ช่องที่เลือกยังมองเห็น
	local manyItems = {}
	for i = 1, 35 do
		table.insert(manyItems, { uid = "m-" .. tostring(i), itemId = "monster_hide", count = 1 })
	end
	ctx.snapshotSignal:Fire(makeSnap(manyItems, {}, {}, 100))
	grid.CanvasPosition = { X = 0, Y = 0 }
	ctrl:SelectUid("m-35")
	check(grid.CanvasPosition.Y > 0, "selecting bottom slot must scroll CanvasPosition so it stays visible")

	-- เมื่อผู้เล่นเลื่อนตารางเองแล้วมี snapshot ใหม่เข้ามา (layout ไม่เปลี่ยน) ต้องไม่เด้ง CanvasPosition กลับ
	ctrl:SelectUid("m-1")
	check(grid.CanvasPosition.Y == 0, "selecting top slot scrolls back to top")
	grid.CanvasPosition = { X = 0, Y = 180 }
	ctx.snapshotSignal:Fire(makeSnap(manyItems, {}, {}, 101))
	check(
		grid.CanvasPosition.Y == 180,
		"incoming snapshot without layout change must not bounce CanvasPosition back to selected slot"
	)
	ctrl:SelectUid("m-2")
	check(grid.CanvasPosition.Y == 0, "explicitly selecting top-row slot must scroll CanvasPosition into view")
	ctrl:SelectUid(nil)

	-- 375x812: อยู่กลาง, ลดคอลัมน์ (< 8) เพื่อให้ช่อง >= 40px
	ctrl:UpdateLayoutForViewport(375, 812)
	check(ctrl:IsCompactLayout() == false and ctrl:IsRightAligned() == false, "375x812 must stay centered")
	check(
		ctrl:GetGridColumns() < 8 and ctrl:GetGridColumns() >= 4 and ctrl:GetGridCellSize() >= 40,
		"375x812 must reduce columns so cells stay >=40px"
	)

	-- 3) Stop ต้อง UnbindAction
	ctrl:Stop()
	check(ctx.getBoundAction() == nil)
	check(table.find(ctx.unboundActions, action.name) ~= nil)
end

return {
	run = run,
}
