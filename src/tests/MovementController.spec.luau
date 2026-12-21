--!strict
--[[
	MovementController.spec — ทดสอบการผูกปุ่มและ event ของ MovementController ฝั่ง Client
	โหลด MovementController.luau ผ่าน loadstring + setfenv โดย stub Roblox globals
]]

local fs = require("@lune/fs")
local RemoteProtocol = require("../shared/Net/RemoteProtocol")

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
end

local function makeNode(path: string): any
	local node: any = { path = path }
	function node:WaitForChild(childName: string): any
		return makeNode(self.path .. "/" .. childName)
	end
	return node
end

local function makeSignal()
	local listeners: { (...any) -> () } = {}
	return {
		Connect = function(_, fn: (...any) -> ())
			table.insert(listeners, fn)
			local active = true
			return {
				Disconnect = function()
					if not active then
						return
					end
					active = false
					local idx = table.find(listeners, fn)
					if idx ~= nil then
						table.remove(listeners, idx)
					end
				end,
			}
		end,
		Fire = function(_, ...: any)
			for _, fn in table.clone(listeners) do
				fn(...)
			end
		end,
		ListenerCount = function()
			return #listeners
		end,
	}
end

local function makeHumanoid()
	local stateChanged = makeSignal()
	local died = makeSignal()
	return {
		StateChanged = stateChanged,
		Died = died,
		IsA = function(_, className: string)
			return className == "Humanoid"
		end,
	}
end

local function makeCharacter(humanoid: any)
	return {
		FindFirstChildOfClass = function(_, className: string)
			if className == "Humanoid" then
				return humanoid
			end
			return nil
		end,
		WaitForChild = function(_, name: string)
			if name == "Humanoid" then
				return humanoid
			end
			return nil
		end,
	}
end

local EnumStub = {
	KeyCode = {
		LeftShift = "LeftShift",
		Q = "Q",
		Space = "Space",
	},
	HumanoidStateType = {
		Running = "Running",
		Jumping = "Jumping",
		Freefall = "Freefall",
	},
}

local function loadMovementController()
	local source = fs.readFile("src/client/Controllers/MovementController.luau")
	local chunk, compileErr = loadstring(source, "=MovementController")
	check(chunk ~= nil, tostring(compileErr))

	local sprintPayloads: { any } = {}
	local jumpPayloads: { any } = {}
	local dodgePayloads: { any } = {}

	local remotesStub = {
		Get = function(key: string)
			local bucket = if key == "SprintIntent"
				then sprintPayloads
				elseif key == "JumpIntent" then jumpPayloads
				elseif key == "DodgeIntent" then dodgePayloads
				else error("unexpected remote key: " .. key)
			return {
				FireServer = function(_, payload: any)
					table.insert(bucket, payload)
				end,
			}
		end,
	}

	local inputBegan = makeSignal()
	local inputEnded = makeSignal()
	local windowFocusReleased = makeSignal()
	local characterAdded = makeSignal()
	local characterRemoving = makeSignal()

	local hum1 = makeHumanoid()
	local char1 = makeCharacter(hum1)
	local localPlayer = {
		Character = char1,
		CharacterAdded = characterAdded,
		CharacterRemoving = characterRemoving,
	}

	local gameStub = {
		GetService = function(_, serviceName: string)
			if serviceName == "Players" then
				return { LocalPlayer = localPlayer }
			elseif serviceName == "ReplicatedStorage" then
				return makeNode("ReplicatedStorage")
			elseif serviceName == "UserInputService" then
				return {
					InputBegan = inputBegan,
					InputEnded = inputEnded,
					WindowFocusReleased = windowFocusReleased,
				}
			end
			error("unexpected service: " .. serviceName)
		end,
	}

	local moduleMap: { [string]: any } = {
		["ReplicatedStorage/Shared/Net/Remotes"] = remotesStub,
		["ReplicatedStorage/Shared/Net/RemoteProtocol"] = RemoteProtocol,
	}

	local env = setmetatable({
		game = gameStub,
		Enum = EnumStub,
		require = function(node: any)
			local mod = moduleMap[node.path]
			if mod == nil then
				error("unexpected require: " .. tostring(node.path))
			end
			return mod
		end,
	}, { __index = getfenv(0) })

	setfenv(chunk :: any, env)
	local controller = (chunk :: any)()
	controller:Init()
	controller:Start()

	return {
		controller = controller,
		sprintPayloads = sprintPayloads,
		jumpPayloads = jumpPayloads,
		dodgePayloads = dodgePayloads,
		inputBegan = inputBegan,
		inputEnded = inputEnded,
		windowFocusReleased = windowFocusReleased,
		characterAdded = characterAdded,
		characterRemoving = characterRemoving,
		localPlayer = localPlayer,
		hum1 = hum1,
	}
end

local suite = {}

function suite.run()
	local harness = loadMovementController()

	-- 1) กด/ปล่อย LeftShift ส่งเฉพาะตอนสถานะเปลี่ยน
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.LeftShift }, false)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.LeftShift }, false)
	check(#harness.sprintPayloads == 1 and harness.sprintPayloads[1].sprinting == true)

	harness.inputEnded:Fire({ KeyCode = EnumStub.KeyCode.LeftShift }, false)
	harness.inputEnded:Fire({ KeyCode = EnumStub.KeyCode.LeftShift }, false)
	check(#harness.sprintPayloads == 2 and harness.sprintPayloads[2].sprinting == false)

	-- 2) gameProcessedEvent == true (พิมพ์แชท) ห้ามเริ่มวิ่งหรือ Dodge
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.LeftShift }, true)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.Q }, true)
	check(#harness.sprintPayloads == 2 and #harness.dodgePayloads == 0)

	-- 3) ปล่อย Shift แม้ gameProcessedEvent == true ต้องหยุดวิ่งเสมอ
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.LeftShift }, false)
	check(#harness.sprintPayloads == 3 and harness.sprintPayloads[3].sprinting == true)
	harness.inputEnded:Fire({ KeyCode = EnumStub.KeyCode.LeftShift }, true)
	check(#harness.sprintPayloads == 4 and harness.sprintPayloads[4].sprinting == false)

	-- 4) หน้าต่างเสีย focus ต้องหยุดวิ่งเสมอ
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.LeftShift }, false)
	check(#harness.sprintPayloads == 5 and harness.sprintPayloads[5].sprinting == true)
	harness.windowFocusReleased:Fire()
	check(#harness.sprintPayloads == 6 and harness.sprintPayloads[6].sprinting == false)

	-- 5) ตัวละครตายต้องหยุดวิ่งเสมอ
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.LeftShift }, false)
	check(#harness.sprintPayloads == 7 and harness.sprintPayloads[7].sprinting == true)
	harness.hum1.Died:Fire()
	check(#harness.sprintPayloads == 8 and harness.sprintPayloads[8].sprinting == false)

	-- 6) Dodge: ปุ่ม Q
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.Q }, false)
	check(#harness.dodgePayloads == 1 and harness.dodgePayloads[1].v == RemoteProtocol.PAYLOAD_VERSION)

	-- 7) Jump: ไม่ยิงจากปุ่ม Space แต่ยิงเมื่อ Humanoid เข้าสถานะ Jumping จริง
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.Space }, false)
	harness.hum1.StateChanged:Fire(EnumStub.HumanoidStateType.Running, EnumStub.HumanoidStateType.Freefall)
	check(#harness.jumpPayloads == 0)
	harness.hum1.StateChanged:Fire(EnumStub.HumanoidStateType.Running, EnumStub.HumanoidStateType.Jumping)
	check(#harness.jumpPayloads == 1 and harness.jumpPayloads[1].v == RemoteProtocol.PAYLOAD_VERSION)

	-- 8) CharacterAdded: ยกเลิก listener ตัวเก่าและผูกกับตัวละครใหม่
	local hum2 = makeHumanoid()
	local char2 = makeCharacter(hum2)
	harness.localPlayer.Character = char2
	harness.characterAdded:Fire(char2)

	check(harness.hum1.StateChanged:ListenerCount() == 0)
	check(harness.hum1.Died:ListenerCount() == 0)
	check(hum2.StateChanged:ListenerCount() == 1)
	check(hum2.Died:ListenerCount() == 1)

	hum2.StateChanged:Fire(EnumStub.HumanoidStateType.Running, EnumStub.HumanoidStateType.Jumping)
	check(#harness.jumpPayloads == 2)

	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.LeftShift }, false)
	hum2.Died:Fire()
	check(#harness.sprintPayloads == 10 and harness.sprintPayloads[10].sprinting == false)

	harness.controller:Stop()
	check(harness.inputBegan:ListenerCount() == 0)
	check(harness.inputEnded:ListenerCount() == 0)
	check(harness.windowFocusReleased:ListenerCount() == 0)
	check(hum2.StateChanged:ListenerCount() == 0)
end

return suite
