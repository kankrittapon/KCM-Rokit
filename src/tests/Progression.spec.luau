--!strict
--[[
	Test specs (Lune) — โหลด Balance + Util แล้ว assert ค่าตาม docs/BALANCE.md
	รัน: lune run src/tests/run_all.luau
]]

local Balance = require("../shared/Config/Balance")
local Progression = require("../shared/Util/Progression").new(Balance)

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
end

local suite = {}

function suite.run()
	-- EXP 1→2 = 150
	local result = Progression:AddExp(1, 0, 150)
	check(result.level == 2 and result.exp == 0 and result.leveledUp and result.levelsGained == 1)

	-- ยังไม่พอเลเวล
	result = Progression:AddExp(1, 0, 149)
	check(result.level == 1 and result.exp == 149 and not result.leveledUp and result.levelsGained == 0)

	-- ข้ามหลายเลเวลในครั้งเดียว: 150 + 345 + 555 = 1,050 → Lv.4
	result = Progression:AddExp(1, 0, 1050)
	check(result.level == 4 and result.exp == 0 and result.levelsGained == 3)

	-- exp ค้าง + gain พอดีเลเวล
	result = Progression:AddExp(1, 149, 1)
	check(result.level == 2 and result.exp == 0 and result.levelsGained == 1)

	-- Lv.69 → Lv.70 (EXP เต็มเลเวลสุดท้าย)
	result = Progression:AddExp(69, 0, Balance.expToNext(69))
	check(result.level == 70 and result.exp == 0 and result.levelsGained == 1)

	-- เลเวลสูงสุดไม่สะสม EXP ต่อ
	result = Progression:AddExp(70, 0, 999999)
	check(result.level == 70 and result.exp == 0 and not result.leveledUp and result.levelsGained == 0)

	-- EXP รวม 1→70
	check(Progression:TotalExpToLevel(1) == 0)
	check(Progression:TotalExpToLevel(70) == 769185)

	-- input ผิดต้อง error
	check(not pcall(function()
		Progression:AddExp(1, 0, -1)
	end))
end

return suite
