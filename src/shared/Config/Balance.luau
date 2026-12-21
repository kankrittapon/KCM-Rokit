--!strict
--[[
	Balance — ตำแหน่งเดียวสำหรับตัวเลขสมดุลเกมฝั่ง Shared (AGENT.md §1 ข้อ 6)

	ทุกค่าที่ใส่ที่นี่ต้องตรงกับ docs/BALANCE.md ใน commit เดียวกัน
	ค่า TBD ห้ามเดาเอง — ให้ถามก่อนแล้วค่อยเติมพร้อมอัปเดต BALANCE.md
]]

local Balance = {
	-- Progression (docs/BALANCE.md §1)
	MAX_LEVEL = 60, -- LOCKED — Structure.md §1 (โซนสุดท้าย Lv. 45–60)

	-- TBD: progression.expCurve
	-- TBD: progression.expPerMonster
	-- TBD: combat.damageCapBreakpoints
	-- TBD: economy.marketplaceFeePct
	-- TBD: inventory.characterSlots
	-- TBD: pets.tierRates
} :: { [string]: any }

return Balance
