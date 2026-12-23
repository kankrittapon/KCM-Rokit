--!strict
--[[
	Client bootstrap — จุดเริ่มต้นเดียวของฝั่ง Client (AGENT.md §3, docs/INTERFACES.md §2)

	Controller ทั้งหมดถูก require และเริ่มจากที่นี่: Init ทุกตัว -> Start ทุกตัว
	ห้ามตัดสินใจสถานะเกมฝั่ง Client (AGENT.md §1 ข้อ 1) — Controller แค่ส่ง intent + แสดงผล/เก็บ cache
]]

local Controllers = script:WaitForChild("Controllers")

local controllers = {
	require(Controllers:WaitForChild("StatsController") :: ModuleScript),
	require(Controllers:WaitForChild("MovementController") :: ModuleScript),
	require(Controllers:WaitForChild("CombatController") :: ModuleScript),
	require(Controllers:WaitForChild("InventoryController") :: ModuleScript),
	require(Controllers:WaitForChild("EquipmentController") :: ModuleScript),
	require(Controllers:WaitForChild("SettingsController") :: ModuleScript),
	require(Controllers:WaitForChild("RespawnController") :: ModuleScript),
}

for _, controller in controllers do
	controller:Init()
end

for _, controller in controllers do
	controller:Start()
end
