--!strict
--[[
	Lune test runner (ไม่พึ่ง Roblox runtime)
	รัน: lune run src/tests/run_all.luau
]]

-- ตรวจค่าจริงก่อน แล้วเปลี่ยนเฉพาะตารางในแคช Lune ก่อนโหลดโมดูลเกม
local GameConfig = require("./GameConfig.spec")
GameConfig.validate()
local cached = require("../shared/Config/GameConfig") :: { [string]: any }
for key, value in require("./GameConfigFixture") do
	cached[key] = value
end

local suites = {
	{ name = "GameConfig", suite = GameConfig },
	{ name = "Scheduler", suite = require("./Scheduler.spec") },
	{ name = "Progression", suite = require("./Progression.spec") },
	{ name = "StatsCalc", suite = require("./StatsCalc.spec") },
	{ name = "StaminaModel", suite = require("./StaminaModel.spec") },
	{ name = "StatModifiers", suite = require("./StatModifiers.spec") },
	{ name = "DodgeMath", suite = require("./DodgeMath.spec") },
	{ name = "DoubleTapDetector", suite = require("./DoubleTapDetector.spec") },
	{ name = "MonsterStats", suite = require("./MonsterStats.spec") },
	{ name = "MonsterAI", suite = require("./MonsterAI.spec") },
	{ name = "Inventory", suite = require("./Inventory.spec") },
	{ name = "Equipment", suite = require("./Equipment.spec") },
	{ name = "Loot", suite = require("./Loot.spec") },
	{ name = "CombatCalc", suite = require("./CombatCalc.spec") },
	{ name = "RateLimiter", suite = require("./RateLimiter.spec") },
	{ name = "RemoteProtocol", suite = require("./RemoteProtocol.spec") },
	{ name = "RemoteService", suite = require("./RemoteService.spec") },
	{ name = "Migration", suite = require("./Migration.spec") },
	{ name = "DataService", suite = require("./DataService.spec") },
	{ name = "StatsService", suite = require("./StatsService.spec") },
	{ name = "Respawn", suite = require("./Respawn.spec") },
	{ name = "MovementController", suite = require("./MovementController.spec") },
	{ name = "InventoryController", suite = require("./InventoryController.spec") },
	{ name = "EquipmentController", suite = require("./EquipmentController.spec") },
	{ name = "SettingsController", suite = require("./SettingsController.spec") },
	{ name = "Worktree", suite = require("./Worktree.spec") },
}

local passed = 0
for _, entry in suites do
	entry.suite.run()
	passed += 1
	print(string.format("[PASS] %s", entry.name))
end

print(string.format("All %d suites passed", passed))
