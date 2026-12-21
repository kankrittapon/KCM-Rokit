--!strict
--[[
	MovementController.spec — ทดสอบการผูกปุ่ม, ส่ง DodgeIntent และทำ dodge เฉพาะเมื่อ Server อนุมัติ
	โหลด MovementController.luau ผ่าน loadstring + setfenv โดย stub Roblox globals
]]

local fs = require("@lune/fs")
local Balance = require("../shared/Config/Balance")
local RemoteProtocol = require("../shared/Net/RemoteProtocol")
local DodgeMath = require("../shared/Util/DodgeMath")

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

local EnumStub = {
	KeyCode = {
		LeftShift = "LeftShift",
		Q = "Q",
	},
	Material = {
		Air = "Air",
		Plastic = "Plastic",
	},
	ActuatorRelativeTo = {
		World = "World",
	},
	VelocityConstraintMode = {
		Plane = "Plane",
	},
}

local function makeHumanoid()
	local died = makeSignal()
	return {
		Died = died,
		Health = 100,
		FloorMaterial = EnumStub.Material.Plastic,
		MoveDirection = { X = 0, Y = 0, Z = 0 },
		IsA = function(_, className: string)
			return className == "Humanoid"
		end,
	}
end

local function makeRootPart()
	return {
		CFrame = {
			LookVector = { X = 0, Y = 0, Z = -1 },
			RightVector = { X = 1, Y = 0, Z = 0 },
		},
		IsA = function(_, className: string)
			return className == "BasePart"
		end,
	}
end

local function makeCharacter(humanoid: any, rootPart: any)
	return {
		FindFirstChildOfClass = function(_, className: string)
			if className == "Humanoid" then
				return humanoid
			end
			return nil
		end,
		FindFirstChild = function(_, name: string)
			if name == "HumanoidRootPart" then
				return rootPart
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

local function loadMovementController()
	local source = fs.readFile("src/client/Controllers/MovementController.luau")
	local chunk, compileErr = loadstring(source, "=MovementController")
	check(chunk ~= nil, tostring(compileErr))

	local sprintPayloads: { any } = {}
	local dodgePayloads: { any } = {}
	local dodgeApprovedSignal = makeSignal()
	local createdInstances: { any } = {}
	local delayedCallbacks: { { duration: number, fn: () -> () } } = {}

	local remotesStub = {
		Get = function(key: string)
			if key == "DodgeApproved" then
				return { OnClientEvent = dodgeApprovedSignal }
			end
			local bucket = if key == "SprintIntent"
				then sprintPayloads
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
	local root1 = makeRootPart()
	local char1 = makeCharacter(hum1, root1)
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
		["ReplicatedStorage/Shared/Config/Balance"] = Balance,
		["ReplicatedStorage/Shared/Net/Remotes"] = remotesStub,
		["ReplicatedStorage/Shared/Net/RemoteProtocol"] = RemoteProtocol,
		["ReplicatedStorage/Shared/Util/DodgeMath"] = DodgeMath,
	}

	local instanceStub = {
		new = function(className: string)
			local obj: any = {
				ClassName = className,
				Destroyed = false,
			}
			function obj:Destroy()
				self.Destroyed = true
			end
			table.insert(createdInstances, obj)
			return obj
		end,
	}

	local vector2Stub = {
		new = function(x: number, y: number)
			return { X = x, Y = y }
		end,
	}

	local vector3Stub = {
		new = function(x: number, y: number, z: number)
			return { X = x, Y = y, Z = z }
		end,
	}

	local taskStub = {
		spawn = function(fn: () -> ())
			fn()
		end,
		delay = function(duration: number, fn: () -> ())
			table.insert(delayedCallbacks, { duration = duration, fn = fn })
		end,
	}

	local env = setmetatable({
		game = gameStub,
		Enum = EnumStub,
		Instance = instanceStub,
		Vector2 = vector2Stub,
		Vector3 = vector3Stub,
		task = taskStub,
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
		dodgePayloads = dodgePayloads,
		dodgeApprovedSignal = dodgeApprovedSignal,
		createdInstances = createdInstances,
		delayedCallbacks = delayedCallbacks,
		inputBegan = inputBegan,
		inputEnded = inputEnded,
		windowFocusReleased = windowFocusReleased,
		characterAdded = characterAdded,
		characterRemoving = characterRemoving,
		localPlayer = localPlayer,
		hum1 = hum1,
		root1 = root1,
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

	-- 6) Dodge บนอากาศ (FloorMaterial == Air) ต้องไม่ส่ง intent
	harness.hum1.FloorMaterial = EnumStub.Material.Air
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.Q }, false)
	check(#harness.dodgePayloads == 0 and #harness.createdInstances == 0)

	-- 7) Dodge ยืนนิ่งบนพื้น: ส่ง direction = "Back" และห้ามขยับจนกว่า Server จะส่ง DodgeApproved
	-- กด Q 2 ครั้งติดกันก่อนได้ approval → FireServer ต้องถูกเรียกแค่ 1 ครั้ง
	harness.hum1.FloorMaterial = EnumStub.Material.Plastic
	harness.hum1.MoveDirection = { X = 0, Y = 0, Z = 0 }
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.Q }, false)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.Q }, false)
	check(#harness.dodgePayloads == 1, "must block re-request while awaiting approval")
	check(harness.dodgePayloads[1].v == RemoteProtocol.PAYLOAD_VERSION)
	check(harness.dodgePayloads[1].direction == "Back")
	check(#harness.createdInstances == 0, "must not apply physics before server approval")
	check(#harness.delayedCallbacks == 1 and harness.delayedCallbacks[1].duration == 1)

	-- หลังหมดเวลารออนุมัติ (1s) → กด Q ใหม่ได้
	harness.delayedCallbacks[1].fn()
	harness.hum1.MoveDirection = { X = 0, Y = 0, Z = -1 }
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.Q }, false)
	check(#harness.dodgePayloads == 2 and harness.dodgePayloads[2].direction == "Forward")
	check(#harness.delayedCallbacks == 2 and harness.delayedCallbacks[2].duration == 1)

	-- 8) Server อนุมัติ → เคลียร์สถานะรออนุมัติ + สร้าง LinearVelocity ความเร็ว 20 studs/s และห้าม dodge ซ้อนระหว่างหลบ
	harness.dodgeApprovedSignal:Fire(RemoteProtocol.EncodeDodgeApproved("Forward"))
	check(#harness.createdInstances == 2) -- Attachment + LinearVelocity
	local lv = harness.createdInstances[2]
	check(lv.ClassName == "LinearVelocity")
	check(lv.PlaneVelocity.X == 0 and lv.PlaneVelocity.Y == -20)
	check(#harness.delayedCallbacks == 3 and harness.delayedCallbacks[3].duration == Balance.Movement.DODGE_DURATION)

	-- กด Q ซ้อนขณะกำลัง dodge → ต้องไม่ส่ง intent เพิ่ม
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.Q }, false)
	check(#harness.dodgePayloads == 2)

	-- หมดเวลา DODGE_DURATION → เก็บ constraint ทิ้งและกด Q ใหม่ได้
	harness.delayedCallbacks[3].fn()
	check(harness.createdInstances[1].Destroyed and harness.createdInstances[2].Destroyed)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.Q }, false)
	check(#harness.dodgePayloads == 3)

	-- 9) ตัวละครตายระหว่าง dodge → หยุดและเก็บ constraint ทิ้งทันที และเคลียร์สถานะรอ/หลบ
	harness.dodgeApprovedSignal:Fire(RemoteProtocol.EncodeDodgeApproved("Left"))
	local att2 = harness.createdInstances[3]
	local lv2 = harness.createdInstances[4]
	check(not lv2.Destroyed and lv2.PlaneVelocity.X == -20 and lv2.PlaneVelocity.Y == 0)
	harness.hum1.Died:Fire()
	check(att2.Destroyed and lv2.Destroyed)

	-- 10) CharacterAdded: ยกเลิก listener ตัวเก่าและผูกกับตัวละครใหม่
	local hum2 = makeHumanoid()
	local root2 = makeRootPart()
	local char2 = makeCharacter(hum2, root2)
	harness.localPlayer.Character = char2
	harness.characterAdded:Fire(char2)

	check(harness.hum1.Died:ListenerCount() == 0)
	check(hum2.Died:ListenerCount() == 1)

	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.LeftShift }, false)
	hum2.Died:Fire()
	check(#harness.sprintPayloads == 10 and harness.sprintPayloads[10].sprinting == false)

	harness.controller:Stop()
	check(harness.inputBegan:ListenerCount() == 0)
	check(harness.inputEnded:ListenerCount() == 0)
	check(harness.windowFocusReleased:ListenerCount() == 0)
	check(hum2.Died:ListenerCount() == 0)
end

return suite
