--!strict
--[[
	MovementController — ส่ง intent การเคลื่อนที่ไป Server เท่านั้น (docs/INTERFACES.md §2, §3.4)

	- Client ส่งได้แค่ intent (boolean / intent ว่าง) — ห้ามส่งตัวเลข Stamina/ตำแหน่ง
	- Server เป็นผู้ตรวจ type, loaded, rate limit และหัก Stamina เอง (SetSprinting / ConsumeStamina)
	- Controller นี้ไม่ตัดสินว่ากระทำสำเร็จหรือไม่ — ผลจริงดูจาก StatsController:GetSnapshot()
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local RemoteProtocol = require(Shared:WaitForChild("Net"):WaitForChild("RemoteProtocol") :: ModuleScript)

local MovementController = {
	Name = "MovementController",
}

local sprintRemote: RemoteEvent? = nil
local jumpRemote: RemoteEvent? = nil
local dodgeRemote: RemoteEvent? = nil

function MovementController:Init()
	sprintRemote = nil
	jumpRemote = nil
	dodgeRemote = nil
end

function MovementController:Start()
	if sprintRemote ~= nil then
		return
	end

	sprintRemote = Remotes.Get("SprintIntent")
	jumpRemote = Remotes.Get("JumpIntent")
	dodgeRemote = Remotes.Get("DodgeIntent")
end

function MovementController:Stop()
	sprintRemote = nil
	jumpRemote = nil
	dodgeRemote = nil
end

local function requireRemote(remote: RemoteEvent?, methodName: string): RemoteEvent
	assert(remote ~= nil, methodName .. ": controller not started")
	return remote :: RemoteEvent
end

-- แจ้ง intent เริ่ม/หยุดวิ่ง — Server ตัดสินจาก Stamina จริง
function MovementController:SetSprinting(sprinting: boolean)
	requireRemote(sprintRemote, "MovementController.SetSprinting"):FireServer(
		RemoteProtocol.BuildSprintIntent(sprinting)
	)
end

-- แจ้ง intent กระโดด — Server ตรวจ rate limit + หัก Stamina (50)
function MovementController:RequestJump()
	requireRemote(jumpRemote, "MovementController.RequestJump"):FireServer(RemoteProtocol.BuildEmptyIntent())
end

-- แจ้ง intent หลบ/กลิ้ง — Server ตรวจ rate limit + หัก Stamina (150)
function MovementController:RequestDodge()
	requireRemote(dodgeRemote, "MovementController.RequestDodge"):FireServer(RemoteProtocol.BuildEmptyIntent())
end

return MovementController
