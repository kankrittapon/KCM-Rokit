--!strict
--[[
	Server bootstrap — จุดเริ่มต้นเพียงจุดเดียวของ Server (AGENT.md §3, docs/INTERFACES.md §1)

	ลำดับ: register Services -> Init ทุกตัว -> Start Scheduler -> Start ทุกตัว
	ห้ามใส่ logic เกมที่นี่ — ทุกอย่างต้องอยู่ใน Service ที่ลงทะเบียน
]]

local Core = script:WaitForChild("Core")
local Services = script:WaitForChild("Services")

local ServiceRegistry = require(Core:WaitForChild("ServiceRegistry") :: ModuleScript)
local Scheduler = require(Core:WaitForChild("Scheduler") :: ModuleScript)
local Logger = require(Core:WaitForChild("Logger") :: ModuleScript)

local log = Logger.scope("Bootstrap")

local function registerServices()
	-- ลำดับสำคัญ: Data -> Stats -> Economy -> Inventory -> Loot -> Respawn -> Player -> Combat -> Monster -> Remote
	ServiceRegistry.register(require(Services:WaitForChild("DataService") :: ModuleScript))
	ServiceRegistry.register(require(Services:WaitForChild("StatsService") :: ModuleScript))
	ServiceRegistry.register(require(Services:WaitForChild("EconomyService") :: ModuleScript))
	ServiceRegistry.register(require(Services:WaitForChild("InventoryService") :: ModuleScript))
	ServiceRegistry.register(require(Services:WaitForChild("LootService") :: ModuleScript))
	ServiceRegistry.register(require(Services:WaitForChild("RespawnService") :: ModuleScript))
	ServiceRegistry.register(require(Services:WaitForChild("PlayerService") :: ModuleScript))
	ServiceRegistry.register(require(Services:WaitForChild("CombatService") :: ModuleScript))
	ServiceRegistry.register(require(Services:WaitForChild("MonsterService") :: ModuleScript))
	ServiceRegistry.register(require(Services:WaitForChild("RemoteService") :: ModuleScript))
end

registerServices()
ServiceRegistry.initAll()
Scheduler.start()
ServiceRegistry.startAll()

log.info("Server ready")
