--!strict
--[[
	StatsController — เก็บ StatsSnapshot ล่าสุดที่ Server ส่งมา (docs/INTERFACES.md §2, §3.4)

	- Client เป็นเพียงตัวแสดงผล/เก็บ cache — ห้ามแก้ค่าที่ Server ตัดสินแล้ว
	- payload ตรวจด้วย RemoteProtocol.DecodeSnapshot (pure) ก่อนเก็บ; payload เสีย = ignore
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local RemoteProtocol = require(Shared:WaitForChild("Net"):WaitForChild("RemoteProtocol") :: ModuleScript)

local StatsController = {
	Name = "StatsController",
}

local latest: RemoteProtocol.Snapshot? = nil
local connection: RBXScriptConnection? = nil
local listeners: { (RemoteProtocol.Snapshot) -> () } = {}

function StatsController:Init()
	latest = nil
	table.clear(listeners)
end

function StatsController:Start()
	if connection ~= nil then
		return
	end

	local remote = Remotes.Get("StatsSnapshot")
	connection = remote.OnClientEvent:Connect(function(payload: any)
		local snapshot = RemoteProtocol.DecodeSnapshot(payload)
		if snapshot ~= nil then
			latest = snapshot
			for _, fn in table.clone(listeners) do
				fn(snapshot)
			end
		end
	end)
end

function StatsController:Stop()
	if connection ~= nil then
		connection:Disconnect()
		connection = nil
	end
	latest = nil
	table.clear(listeners)
end

-- สมัครรับแจ้งเตือนเมื่อได้รับ StatsSnapshot ใหม่ (คืนฟังก์ชันยกเลิก)
function StatsController:OnChanged(callback: (RemoteProtocol.Snapshot) -> ()): () -> ()
	table.insert(listeners, callback)
	local active = true
	return function()
		if not active then
			return
		end
		active = false
		local idx = table.find(listeners, callback)
		if idx ~= nil then
			table.remove(listeners, idx)
		end
	end
end

-- คืน snapshot ล่าสุด (nil = ยังไม่เคยได้รับจาก Server)
function StatsController:GetSnapshot(): RemoteProtocol.Snapshot?
	return latest
end

return StatsController
