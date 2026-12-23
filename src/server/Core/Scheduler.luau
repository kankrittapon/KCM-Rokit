--!strict
--[[
	Scheduler — central tick เดียวของ Server (AGENT.md §9)

	ทุกงานที่เป็นคาบเวลาต้องลงทะเบียนที่นี่ผ่าน Scheduler.every(...)
	ห้ามสร้าง RunService.Heartbeat หรือ while true do task.wait() end ของตัวเอง

	หมายเหตุ: เมื่อ accumulator ถึง interval จะรีเซ็ตเป็น 0 และเรียกครั้งเดียว (ไม่ catch-up)
	เพื่อกันการสะสมย้อนหลังตอนเซิร์ฟเวอร์ lag — callback ได้ dt = เวลาที่ผ่านไปจริงตั้งแต่รอบก่อน
]]

local RunService = game:GetService("RunService")
local Logger = require(script.Parent:WaitForChild("Logger") :: ModuleScript)

local log = Logger.scope("Scheduler")

export type Entry = {
	interval: number,
	callback: (dt: number) -> (),
	accumulator: number,
	cancelled: boolean,
}

local Scheduler = {}

local entries: { Entry } = {}
local connection: RBXScriptConnection? = nil

function Scheduler.every(interval: number, callback: (dt: number) -> ()): () -> ()
	assert(type(interval) == "number" and interval > 0, "Scheduler.every: interval must be > 0")
	assert(type(callback) == "function", "Scheduler.every: callback must be a function")

	local entry: Entry = {
		interval = interval,
		callback = callback,
		accumulator = 0,
		cancelled = false,
	}
	table.insert(entries, entry)

	local function cancel()
		entry.cancelled = true
	end

	return cancel
end

function Scheduler.start()
	if connection ~= nil then
		return
	end

	connection = RunService.Heartbeat:Connect(function(dt: number)
		for _, entry in table.clone(entries) do
			if not entry.cancelled then
				entry.accumulator += dt
				if entry.accumulator >= entry.interval then
					local elapsed = entry.accumulator
					entry.accumulator = 0
					-- กัน callback เดียวพังแล้วลาก entry อื่น ๆ ใน Heartbeat เดียวกันพังตาม
					local ok, err = pcall(entry.callback, elapsed)
					if not ok then
						log.error("scheduled callback failed", { err = tostring(err) })
					end
				end
			end
		end

		for index = #entries, 1, -1 do
			if entries[index].cancelled then
				table.remove(entries, index)
			end
		end
	end)
end

function Scheduler.stop()
	if connection ~= nil then
		connection:Disconnect()
		connection = nil
	end
end

return Scheduler
