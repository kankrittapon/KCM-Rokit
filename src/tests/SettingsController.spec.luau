--!strict
--[[
	SettingsController.spec — ทดสอบหน้าต่างตั้งค่าและการปิดหน้าต่างอัตโนมัติเมื่อตายหรือโดนโจมตี:
	1) ปุ่มตั้งค่าและหน้าต่างตั้งค่าไม่ทับปุ่มกระเป๋า/หน้าต่างอื่น และขนาด >= 40px บน 1280x720, 844x390, 375x812
	2) สวิตช์ "ปิดหน้าต่างเมื่อโดนโจมตี" ส่ง CloseOnHitIntent และอัปเดตตาม Attribute "CloseOnHit" (default true)
	3) โดนตี (currentHp ลดโดย maxHp ไม่เปลี่ยน): ปิดทั้ง 4 หน้าต่าง + ล้างยืนยันทิ้งเมื่อเปิดโหมด · ไม่ปิดเมื่อปิดโหมด
	4) ไม่ปิดเมื่อ: snapshot แรกหลังเข้าเกม, snapshot แรกหลังเกิดใหม่, MISS (HP เท่าเดิม), ฮีล (HP เพิ่ม), maxHp เปลี่ยน
	5) ตาย (currentHp <= 0): ปิดทั้ง 4 หน้าต่างเสมอไม่ขึ้นกับโหมด + ล้างยืนยันทิ้ง
	6) Stop เคลียร์ connection ทั้งหมด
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
	local attrSignals: { [string]: any } = {}
	local attrs: { [string]: any } = {}
	local data: { [string]: any } = {
		ClassName = className,
		Name = className,
		Visible = true,
		LayoutOrder = 0,
		Text = "",
		AbsoluteSize = { X = 0, Y = 0 },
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
	function data:GetAttribute(name: string)
		return attrs[name]
	end
	function data:SetAttribute(name: string, value: any)
		local prev = attrs[name]
		attrs[name] = value
		if prev ~= value and attrSignals[name] ~= nil then
			attrSignals[name]:Fire()
		end
	end
	function data:GetAttributeChangedSignal(name: string)
		if attrSignals[name] == nil then
			attrSignals[name] = makeSignal()
		end
		return attrSignals[name]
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
	ContextActionPriority = { Medium = { Value = 2000 }, High = { Value = 3000 } },
	ContextActionResult = { Sink = "Sink", Pass = "Pass" },
	UserInputState = { Begin = "Begin", End = "End", Cancel = "Cancel" },
	Font = { SourceSans = "SourceSans", SourceSansBold = "SourceSansBold", SourceSansSemibold = "SourceSansSemibold" },
	TextXAlignment = { Left = "Left", Right = "Right" },
	TextYAlignment = { Top = "Top", Center = "Center" },
	TextTruncate = { AtEnd = "AtEnd", None = "None" },
	AutomaticSize = { Y = "Y" },
	SortOrder = { LayoutOrder = "LayoutOrder" },
	FillDirection = { Horizontal = "Horizontal", Vertical = "Vertical" },
}

local function makeStatsSnap(currentHp: number, maxHp: number)
	return RemoteProtocol.EncodeSnapshot({
		level = 5,
		exp = 0,
		skillPoints = 0,
		maxHp = maxHp,
		maxMp = 300,
		maxStamina = 1000,
		maxWeight = 515,
		currentHp = currentHp,
		currentMp = 300,
		currentStamina = 1000,
		exhausted = false,
		sprinting = false,
		crouching = false,
		attacking = false,
		moveSpeed = 16,
		ap = 25,
		dp = 10,
		accuracy = 60,
		evasion = 0,
		critScore = 25,
		karma = 0,
		healthLevel = 1,
		breathLevel = 1,
		strengthLevel = 1,
	})
end

local function makeInvSnap(items: { any })
	return RemoteProtocol.EncodeInventorySnapshot({
		equipped = {},
		personal = { items = items, usedSlots = #items, maxSlots = 50, usedWeight = 1, maxWeight = 515 },
		enchant = { items = {}, usedSlots = 0, maxSlots = nil, usedWeight = 0, maxWeight = nil },
		family = { items = {}, usedSlots = 0, maxSlots = 50, usedWeight = 0, maxWeight = 500 },
		gold = 0,
		travelerCoins = 0,
	})
end

local function loadFullUiStack()
	local closeOnHitPayloads: { any } = {}
	local invSnapshotSignal = makeSignal()
	local statsSnapshotSignal = makeSignal()
	local lootSignal = makeSignal()
	local actionResultSignal = makeSignal()

	local playerGui = makeInstance("PlayerGui")
	playerGui.Name = "PlayerGui"
	local localPlayer = makeInstance("Player")
	localPlayer.Name = "TestPlayer"
	playerGui.Parent = localPlayer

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
			elseif key == "CloseOnHitIntent" then
				return {
					FireServer = function(_, payload: any)
						table.insert(closeOnHitPayloads, payload)
					end,
				}
			end
			return { FireServer = function() end }
		end,
	}

	local gameStub = {
		GetService = function(_, serviceName: string)
			if serviceName == "ContextActionService" then
				return { BindActionAtPriority = function() end, UnbindAction = function() end }
			elseif serviceName == "Players" then
				return { LocalPlayer = localPlayer }
			elseif serviceName == "ReplicatedStorage" then
				return makeNode("ReplicatedStorage")
			elseif serviceName == "UserInputService" then
				return {
					GetFocusedTextBox = function()
						return nil
					end,
				}
			end
			error("unexpected service: " .. serviceName)
		end,
	}

	local loaded: { [string]: any } = {}
	local function loadModule(filePath: string)
		local env = setmetatable({
			game = gameStub,
			script = { Parent = makeNode("Controllers") },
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
			task = { delay = function() end },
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
				elseif path == "Controllers/StatsController" then
					return loaded.StatsController
				elseif path == "Controllers/InventoryController" then
					return loaded.InventoryController
				elseif path == "Controllers/EquipmentController" then
					return loaded.EquipmentController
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

	loaded.StatsController = loadModule("src/client/Controllers/StatsController.luau")
	loaded.InventoryController = loadModule("src/client/Controllers/InventoryController.luau")
	loaded.EquipmentController = loadModule("src/client/Controllers/EquipmentController.luau")
	loaded.SettingsController = loadModule("src/client/Controllers/SettingsController.luau")

	return loaded.StatsController,
		loaded.InventoryController,
		loaded.EquipmentController,
		loaded.SettingsController,
		{
			localPlayer = localPlayer,
			playerGui = playerGui,
			invSnapshotSignal = invSnapshotSignal,
			statsSnapshotSignal = statsSnapshotSignal,
			closeOnHitPayloads = closeOnHitPayloads,
		}
end

local function run()
	local statsCtrl, invCtrl, eqCtrl, setCtrl, ctx = loadFullUiStack()
	statsCtrl:Init()
	invCtrl:Init()
	eqCtrl:Init()
	setCtrl:Init()
	statsCtrl:Start()
	invCtrl:Start()
	eqCtrl:Start()
	setCtrl:Start()

	local settingsGui = findChild(ctx.playerGui, "SettingsGui")
	local invGui = findChild(ctx.playerGui, "InventoryGui")
	check(settingsGui ~= nil and settingsGui.ResetOnSpawn == false and settingsGui.DisplayOrder == 11)
	local toggleSetBtn = findChild(settingsGui, "ToggleSettingsButton")
	local toggleBagBtn = findChild(invGui, "ToggleInventoryButton")
	local settingsPanel = findChild(settingsGui, "SettingsPanel")
	local row = findChild(settingsPanel, "CloseOnHitRow")
	local switchBtn = findChild(row, "CloseOnHitToggle")

	-- 1) ปุ่มตั้งค่าและหน้าต่างตั้งค่าขนาด >= 40px และไม่ทับปุ่มกระเป๋าบนทั้ง 3 ขนาดจอ
	check(toggleSetBtn.Size.yo >= 40 and switchBtn.Size.yo >= 40)
	for _, vp in { { w = 1280, h = 720 }, { w = 844, h = 390 }, { w = 375, h = 812 } } do
		local setBottom = vp.h * toggleSetBtn.Position.ys + toggleSetBtn.Position.yo + toggleSetBtn.Size.yo / 2
		local bagTop = vp.h * toggleBagBtn.Position.ys + toggleBagBtn.Position.yo - toggleBagBtn.Size.yo / 2
		check(setBottom < bagTop, "ToggleSettingsButton overlaps ToggleInventoryButton")
		check(settingsPanel.Size.xo <= vp.w and settingsPanel.Size.yo <= vp.h, "SettingsPanel fits viewport")
	end

	-- 2) ค่าเริ่มต้นเปิด, กดสวิตช์ส่ง CloseOnHitIntent, Attribute อัปเดต UI
	check(setCtrl:IsCloseOnHitEnabled() == true and switchBtn.Text == "เปิด")
	toggleSetBtn.Activated:Fire()
	check(setCtrl:IsOpen() == true and settingsPanel.Visible == true and toggleSetBtn.Visible == false)
	switchBtn.Activated:Fire()
	check(#ctx.closeOnHitPayloads == 1 and ctx.closeOnHitPayloads[1].enabled == false)
	-- Server ตั้ง Attribute -> UI อัปเดตเป็นปิด
	ctx.localPlayer:SetAttribute("CloseOnHit", false)
	check(setCtrl:IsCloseOnHitEnabled() == false and switchBtn.Text == "ปิด")
	switchBtn.Activated:Fire()
	check(#ctx.closeOnHitPayloads == 2 and ctx.closeOnHitPayloads[2].enabled == true)
	ctx.localPlayer:SetAttribute("CloseOnHit", true)
	check(setCtrl:IsCloseOnHitEnabled() == true and switchBtn.Text == "เปิด")

	-- เตรียมของในกระเป๋าเพื่อทดสอบล้างยืนยันทิ้ง
	ctx.invSnapshotSignal:Fire(makeInvSnap({ { uid = "h1", itemId = "monster_hide", count = 5 } }))
	invCtrl:UpdateLayoutForViewport(1280, 720)

	invCtrl:SetOpen(true)
	check(invCtrl:IsOpen() and not setCtrl:IsOpen() and not settingsPanel.Visible, "Opening bag must close settings")

	-- 3) snapshot แรกหลังเข้าเกมต้องไม่ปิดหน้าต่าง
	eqCtrl:SetWindow("equipment")
	setCtrl:SetOpen(true)
	check(toggleSetBtn.Visible == false, "ToggleSettingsButton hides when bag or settings is open")
	ctx.statsSnapshotSignal:Fire(makeStatsSnap(1000, 1000))
	check(invCtrl:IsOpen() and eqCtrl:GetOpenWindow() == "equipment" and setCtrl:IsOpen())

	-- MISS (HP เท่าเดิม), ฮีล (HP เพิ่ม), maxHp เปลี่ยน (buff/debuff/level up) → ต้องไม่ปิด
	ctx.statsSnapshotSignal:Fire(makeStatsSnap(1000, 1000))
	check(invCtrl:IsOpen() and eqCtrl:GetOpenWindow() == "equipment" and setCtrl:IsOpen(), "MISS must not close")
	ctx.statsSnapshotSignal:Fire(makeStatsSnap(1050, 1100))
	check(invCtrl:IsOpen() and setCtrl:IsOpen(), "maxHp increase must not close")
	ctx.statsSnapshotSignal:Fire(makeStatsSnap(1000, 1000))
	check(invCtrl:IsOpen() and setCtrl:IsOpen(), "maxHp decrease must not close")

	-- โดนตี (โหมดเปิด) ขณะเปิดกระเป๋า+อุปกรณ์+ตั้งค่า และกำลังรอยืนยันทิ้ง → ปิดทุกหน้าต่าง + ล้างยืนยันทิ้ง
	invCtrl:SelectUid("h1")
	invCtrl:RequestDiscardSelected()
	check(invCtrl:IsConfirmingDiscard() == true)
	ctx.statsSnapshotSignal:Fire(makeStatsSnap(900, 1000))
	check(not invCtrl:IsOpen() and eqCtrl:GetOpenWindow() == nil and not setCtrl:IsOpen(), "hit must close all")
	check(not invCtrl:IsConfirmingDiscard(), "hit close must clear discard confirmation")
	check(toggleSetBtn.Visible == true)

	-- ฮีล (900 -> 960) ต้องไม่ปิดหน้าต่างเจ็ม/กระเป๋า/ตั้งค่า
	invCtrl:SetOpen(true)
	eqCtrl:SetWindow("gems")
	setCtrl:SetOpen(true)
	ctx.statsSnapshotSignal:Fire(makeStatsSnap(960, 1000))
	check(invCtrl:IsOpen() and eqCtrl:GetOpenWindow() == "gems" and setCtrl:IsOpen(), "heal must not close")

	-- โดนตีขณะเปิดหน้าต่างเจ็ม (โหมดเปิด) → ปิดหมด
	ctx.statsSnapshotSignal:Fire(makeStatsSnap(920, 1000))
	check(not invCtrl:IsOpen() and eqCtrl:GetOpenWindow() == nil and not setCtrl:IsOpen(), "hit closes gem window too")

	-- 4) โหมดปิด (CloseOnHit = false): โดนตีต้องไม่ปิด · แต่ตายต้องปิดเสมอ + ล้างยืนยันทิ้ง
	ctx.localPlayer:SetAttribute("CloseOnHit", false)
	invCtrl:SetOpen(true)
	eqCtrl:SetWindow("gems")
	setCtrl:SetOpen(true)
	invCtrl:SelectUid("h1")
	invCtrl:RequestDiscardSelected()
	ctx.statsSnapshotSignal:Fire(makeStatsSnap(800, 1000))
	check(
		invCtrl:IsOpen() and eqCtrl:GetOpenWindow() == "gems" and setCtrl:IsOpen(),
		"hit with mode OFF must not close"
	)
	check(invCtrl:IsConfirmingDiscard() == true)

	-- ตายขณะโหมดปิด → ปิดทุกหน้าต่างเสมอ + ล้างยืนยันทิ้ง
	ctx.statsSnapshotSignal:Fire(makeStatsSnap(0, 1000))
	check(not invCtrl:IsOpen() and eqCtrl:GetOpenWindow() == nil and not setCtrl:IsOpen(), "death closes even when OFF")
	check(not invCtrl:IsConfirmingDiscard(), "death close must clear discard confirmation")

	-- เกิดใหม่ (snapshot แรกหลังตาย) ขณะเปิดหน้าต่างอยู่ → ต้องไม่นับเป็นโดนตี (แม้เปิดโหมดกลับเป็น true)
	ctx.localPlayer:SetAttribute("CloseOnHit", true)
	invCtrl:SetOpen(true)
	eqCtrl:SetWindow("equipment")
	setCtrl:SetOpen(true)
	ctx.statsSnapshotSignal:Fire(makeStatsSnap(1000, 1000))
	check(invCtrl:IsOpen() and eqCtrl:GetOpenWindow() == "equipment" and setCtrl:IsOpen(), "respawn must not count")

	-- ตายขณะโหมดเปิด → ปิดทุกหน้าต่างเช่นกัน
	ctx.statsSnapshotSignal:Fire(makeStatsSnap(0, 1000))
	check(not invCtrl:IsOpen() and eqCtrl:GetOpenWindow() == nil and not setCtrl:IsOpen(), "death closes when ON")

	-- 5) Stop เคลียร์ connection ทั้งหมด
	local attrSignal = ctx.localPlayer:GetAttributeChangedSignal("CloseOnHit")
	check(attrSignal.ListenerCount() == 1)
	setCtrl:Stop()
	check(findChild(ctx.playerGui, "SettingsGui") == nil, "Stop must destroy SettingsGui")
	check(attrSignal.ListenerCount() == 0, "Stop must disconnect attribute listener")
	local sentBefore = #ctx.closeOnHitPayloads
	switchBtn.Activated:Fire()
	ctx.statsSnapshotSignal:Fire(makeStatsSnap(1000, 1000))
	ctx.statsSnapshotSignal:Fire(makeStatsSnap(900, 1000))
	check(#ctx.closeOnHitPayloads == sentBefore, "stopped SettingsController must not send intents")

	eqCtrl:Stop()
	invCtrl:Stop()
	statsCtrl:Stop()
	check(ctx.statsSnapshotSignal.ListenerCount() == 0 and ctx.invSnapshotSignal.ListenerCount() == 0)
end

return {
	run = run,
}
