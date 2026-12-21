--!strict
--[[
	Server bootstrap — จุดเริ่มต้นเดียวของฝั่ง Server (AGENT.md §3, docs/INTERFACES.md §1)

	ลำดับ: register Services -> Init ทุกตัว -> Start Scheduler -> Start ทุกตัว
	ห้ามใส่ logic ธุรกิจในไฟล์นี้ — ทำหน้าที่แค่ประกอบ service เท่านั้น
]]

local Core = script:WaitForChild("Core")

local ServiceRegistry = require(Core:WaitForChild("ServiceRegistry") :: ModuleScript)
local Scheduler = require(Core:WaitForChild("Scheduler") :: ModuleScript)
local Logger = require(Core:WaitForChild("Logger") :: ModuleScript)

local log = Logger.scope("Bootstrap")

local function registerServices()
	-- ลงทะเบียน Service ที่นี่ตามลำดับ dependency เช่น
	-- local Services = script:WaitForChild("Services")
	-- ServiceRegistry.register(require(Services:WaitForChild("DataService") :: ModuleScript))
	-- ServiceRegistry.register(require(Services:WaitForChild("PlayerService") :: ModuleScript))
end

registerServices()
ServiceRegistry.initAll()
Scheduler.start()
ServiceRegistry.startAll()

log.info("Server ready")
