--!strict
local Balance = require("../shared/Config/Balance")
local StaminaModel = require("../shared/Util/StaminaModel").new(Balance)

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
end

local suite = {}

function suite.run()
	local state = StaminaModel:New(1000)
	check(state.current == 1000 and state.max == 1000 and not state.exhausted)
	check(StaminaModel:CanSprint(state))

	-- วิ่ง 1 วินาที = 65
	local spent = StaminaModel:DrainSprint(state, 1)
	check(spent == 65 and state.current == 935)
	check(StaminaModel:CanSprint(state))

	-- วิ่งจนหมดหลอด → Exhausted + delay 0.8
	StaminaModel:DrainSprint(state, 20)
	check(state.current == 0 and state.exhausted and state.regenDelay == 0.8)
	check(not StaminaModel:CanSprint(state))
	check(not StaminaModel:Consume(state, "Dodge"))
	check(not StaminaModel:Consume(state, "MobilitySkill", 150))

	-- delay 0.8 กินเวลาไปก่อน ยังไม่ฟื้น
	StaminaModel:Tick(state, 0.8, false)
	check(state.current == 0 and state.exhausted)

	-- ฟื้น 1 วินาที = 120 (< 20% ของ 1000 = 200) ยัง exhausted
	StaminaModel:Tick(state, 1, false)
	check(state.current == 120 and state.exhausted)

	-- อีก 1 วินาที = 240 (> 200) หลุด exhausted
	StaminaModel:Tick(state, 1, false)
	check(state.current == 240 and not state.exhausted)
	check(StaminaModel:CanSprint(state))

	-- หยุดวิ่งแล้วต้องรอ delay ก่อนฟื้น
	local state2 = StaminaModel:New(1000)
	StaminaModel:DrainSprint(state2, 10)
	check(state2.current == 350)
	StaminaModel:MarkSprintStop(state2)
	StaminaModel:Tick(state2, 0.8, false)
	check(state2.current == 350)

	-- Dodge 150 + delay 0.8 + regen idle 120/s (0.5 วิแรก eaten by delay ที่เหลือ 0.3)
	local state3 = StaminaModel:New(1000)
	state3.current = 500
	check(StaminaModel:Consume(state3, "Dodge"))
	check(state3.current == 350 and state3.regenDelay == 0.8)
	StaminaModel:Tick(state3, 0.5, false)
	check(state3.current == 350)
	StaminaModel:Tick(state3, 0.8, false)
	check(state3.current == 410) -- ฟื้น 0.5 วิ × 120

	-- ขณะออกท่าโจมตีปกติ regen 40/s
	local state4 = StaminaModel:New(1000)
	state4.current = 500
	check(StaminaModel:Consume(state4, "Dodge"))
	StaminaModel:Tick(state4, 1.8, true)
	check(state4.current == 390) -- ฟื้น 1 วิ × 40

	-- Stamina ไม่พอสำหรับ Dodge → ปฏิเสธ
	local state5 = StaminaModel:New(1000)
	state5.current = 100
	check(not StaminaModel:Consume(state5, "Dodge"))
	check(state5.current == 100)

	-- Mobility skill: ช่วง 100–250 ตาม BALANCE
	local state6 = StaminaModel:New(1000)
	check(StaminaModel:Consume(state6, "MobilitySkill", 200))
	check(state6.current == 800)
	check(not pcall(function()
		StaminaModel:Consume(state6, "MobilitySkill", 99)
	end))
	check(not pcall(function()
		StaminaModel:Consume(state6, "MobilitySkill", 251)
	end))

	-- การกระโดดไม่ใช้ Stamina: action ที่ไม่รู้จัก ("Jump") ต้องถูกปฏิเสธด้วย error
	local state7 = StaminaModel:New(1000)
	check(not pcall(function()
		StaminaModel:Consume(state7, "Jump" :: any)
	end))
	check(state7.current == 1000)
end

return suite
