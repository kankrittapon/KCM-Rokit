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

local RemoteProtocol = require("../shared/Net/RemoteProtocol")
local TestStubs = require("./TestStubs")

local makeSignal = TestStubs.MakeSignal
local makeInstance = TestStubs.MakeInstance
local makeNode = TestStubs.MakeNode
local findChild = TestStubs.FindChild

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
end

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

	local modules = TestStubs.UiModules(gameStub, RemotesStub)
	local loaded: { [string]: any } = {}
	for _, name in { "StatsController", "InventoryController", "EquipmentController", "SettingsController" } do
		loaded[name] = TestStubs.LoadUi(name, gameStub, modules)
		modules["Controllers/" .. name] = loaded[name]
	end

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
	check(setCtrl:IsCloseOnHitEnabled() == true and switchBtn.Text == "ใช้งาน")
	toggleSetBtn.Activated:Fire()
	check(setCtrl:IsOpen() == true and settingsPanel.Visible == true and toggleSetBtn.Visible == false)
	switchBtn.Activated:Fire()
	check(#ctx.closeOnHitPayloads == 1 and ctx.closeOnHitPayloads[1].enabled == false)
	-- Server ตั้ง Attribute -> UI อัปเดตเป็นปิด
	ctx.localPlayer:SetAttribute("CloseOnHit", false)
	check(setCtrl:IsCloseOnHitEnabled() == false and switchBtn.Text == "ไม่ใช้งาน")
	switchBtn.Activated:Fire()
	check(#ctx.closeOnHitPayloads == 2 and ctx.closeOnHitPayloads[2].enabled == true)
	ctx.localPlayer:SetAttribute("CloseOnHit", true)
	check(setCtrl:IsCloseOnHitEnabled() == true and switchBtn.Text == "ใช้งาน")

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
