--!strict
--[[
	MovementController.spec — ทดสอบการผูกปุ่ม, กดทิศเบิ้ล dodge, นั่งย่อสลับ (Q) และกลิ้งตอนนั่งย่อ
	โหลด MovementController.luau ผ่าน loadstring + setfenv โดย stub Roblox globals
]]

local fs = require("@lune/fs")
local Balance = require("../shared/Config/Balance")
local RemoteProtocol = require("../shared/Net/RemoteProtocol")
local DodgeMath = require("../shared/Util/DodgeMath")
local DoubleTapDetector = require("../shared/Util/DoubleTapDetector")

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
		W = "W",
		S = "S",
		A = "A",
		D = "D",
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
	local crouchPayloads: { any } = {}
	local dodgePayloads: { any } = {}
	local dodgeApprovedSignal = makeSignal()
	local statsSnapshotSignal = makeSignal()
	local createdInstances: { any } = {}
	local delayedCallbacks: { { duration: number, fn: () -> () } } = {}
	local now = 100

	local remotesStub = {
		Get = function(key: string)
			if key == "DodgeApproved" then
				return { OnClientEvent = dodgeApprovedSignal }
			elseif key == "StatsSnapshot" then
				return { OnClientEvent = statsSnapshotSignal }
			end
			local bucket = if key == "SprintIntent"
				then sprintPayloads
				elseif key == "CrouchIntent" then crouchPayloads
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
		["ReplicatedStorage/Shared/Util/DoubleTapDetector"] = DoubleTapDetector,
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

	local osProxy = setmetatable({
		clock = function(): number
			return now
		end,
	}, { __index = os })

	local env = setmetatable({
		game = gameStub,
		Enum = EnumStub,
		Instance = instanceStub,
		Vector2 = vector2Stub,
		Vector3 = vector3Stub,
		task = taskStub,
		os = osProxy,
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
		crouchPayloads = crouchPayloads,
		dodgePayloads = dodgePayloads,
		dodgeApprovedSignal = dodgeApprovedSignal,
		statsSnapshotSignal = statsSnapshotSignal,
		createdInstances = createdInstances,
		delayedCallbacks = delayedCallbacks,
		inputBegan = inputBegan,
		inputEnded = inputEnded,
		windowFocusReleased = windowFocusReleased,
		characterAdded = characterAdded,
		characterRemoving = characterRemoving,
		localPlayer = localPlayer,
		hum1 = hum1,
		advanceClock = function(delta: number)
			now += delta
		end,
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
	check(#harness.sprintPayloads == 2 and harness.sprintPayloads[2].sprinting == false)

	-- 2) gameProcessedEvent == true ห้ามเริ่มวิ่ง/นั่งย่อ/เบิ้ลหลบ
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.LeftShift }, true)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.Q }, true)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.W }, true)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.W }, true)
	check(#harness.sprintPayloads == 2 and #harness.crouchPayloads == 0 and #harness.dodgePayloads == 0)

	-- 3) Q สลับนั่งย่อ / ลุก และขณะนั่งย่อกด Shift ต้องไม่ส่ง SprintIntent
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.Q }, false)
	check(#harness.crouchPayloads == 1 and harness.crouchPayloads[1].crouching == true)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.LeftShift }, false)
	check(#harness.sprintPayloads == 2, "cannot sprint while crouching")

	-- 3b) ซิงก์ crouchIntent จาก StatsSnapshot ของ Server: ถ้า Server ส่ง crouching = false → กด Shift วิ่งได้ทันที
	local standingSnapshot = RemoteProtocol.EncodeSnapshot({
		level = 1,
		exp = 0,
		skillPoints = 0,
		maxHp = 1035,
		maxMp = 310,
		maxStamina = 1020,
		maxWeight = 515,
		currentHp = 1035,
		currentMp = 310,
		currentStamina = 1020,
		exhausted = false,
		sprinting = false,
		crouching = false,
		attacking = false,
		moveSpeed = 16,
		ap = 25,
		dp = 10,
		accuracy = 60,
		evasion = 0,
		critScore = 25,
		karma = 0,
		healthLevel = 1,
		breathLevel = 1,
		strengthLevel = 1,
	})
	harness.statsSnapshotSignal:Fire(standingSnapshot)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.LeftShift }, false)
	check(#harness.sprintPayloads == 3 and harness.sprintPayloads[3].sprinting == true)
	harness.inputEnded:Fire({ KeyCode = EnumStub.KeyCode.LeftShift }, false)
	check(#harness.sprintPayloads == 4 and harness.sprintPayloads[4].sprinting == false)

	-- กด Q หลังซิงก์กลับมาเป็นยืนแล้ว ต้องส่ง crouching = true แล้วกด Q อีกครั้งลุกได้
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.Q }, false)
	check(#harness.crouchPayloads == 2 and harness.crouchPayloads[2].crouching == true)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.Q }, false)
	check(#harness.crouchPayloads == 3 and harness.crouchPayloads[3].crouching == false)

	-- 4) กด W ครั้งเดียวหรือเบิ้ลช้ากว่า 0.3s → ไม่ส่ง DodgeIntent
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.W }, false)
	harness.advanceClock(0.35)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.W }, false)
	check(#harness.dodgePayloads == 0)

	-- 5) เบิ้ล W ภายใน 0.3s → ส่ง Forward, กันส่งซ้ำระหว่างรออนุมัติ, หลังหมดเวลารอ 1s กดใหม่ได้
	harness.advanceClock(0.15)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.W }, false)
	check(#harness.dodgePayloads == 1 and harness.dodgePayloads[1].direction == "Forward")
	check(#harness.createdInstances == 0, "must not move before server approval")

	-- เบิ้ล S ทันทีระหว่างรออนุมัติ → ถูกบล็อก
	harness.advanceClock(0.1)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.S }, false)
	harness.advanceClock(0.1)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.S }, false)
	check(#harness.dodgePayloads == 1, "must block re-request while awaiting approval")

	-- หมดเวลารออนุมัติ 1s → เบิ้ล S รอบใหม่ส่งได้
	harness.delayedCallbacks[1].fn()
	harness.advanceClock(0.5)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.S }, false)
	harness.advanceClock(0.1)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.S }, false)
	check(#harness.dodgePayloads == 2 and harness.dodgePayloads[2].direction == "Back")

	-- 6) Dodge บนอากาศ (FloorMaterial == Air) → ไม่ส่ง intent
	harness.delayedCallbacks[2].fn()
	harness.hum1.FloorMaterial = EnumStub.Material.Air
	harness.advanceClock(0.5)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.D }, false)
	harness.advanceClock(0.1)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.D }, false)
	check(#harness.dodgePayloads == 2)
	harness.hum1.FloorMaterial = EnumStub.Material.Plastic

	-- 7) Server อนุมัติพร้อม style = "Roll" → สร้าง LinearVelocity และเก็บ style ไว้
	harness.dodgeApprovedSignal:Fire(RemoteProtocol.EncodeDodgeApproved("Back", "Roll"))
	check(harness.controller:GetLastDodgeStyle() == "Roll")
	check(#harness.createdInstances == 2)
	local lv = harness.createdInstances[2]
	check(lv.ClassName == "LinearVelocity" and lv.PlaneVelocity.X == 0 and lv.PlaneVelocity.Y == 20)

	-- ตายระหว่าง dodge → เก็บ constraint ทิ้ง + รีเซ็ตนั่งย่อ
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.Q }, false)
	check(#harness.crouchPayloads == 4 and harness.crouchPayloads[4].crouching == true)
	harness.hum1.Died:Fire()
	check(harness.createdInstances[1].Destroyed and harness.createdInstances[2].Destroyed)

	-- หลังตาย กด Q อีกครั้งต้องส่ง crouching = true (เพราะรีเซ็ตเป็นยืนแล้ว)
	harness.inputBegan:Fire({ KeyCode = EnumStub.KeyCode.Q }, false)
	check(#harness.crouchPayloads == 5 and harness.crouchPayloads[5].crouching == true)

	harness.controller:Stop()
	check(harness.inputBegan:ListenerCount() == 0)
	check(harness.inputEnded:ListenerCount() == 0)
	check(harness.windowFocusReleased:ListenerCount() == 0)
	check(harness.statsSnapshotSignal:ListenerCount() == 0)
	check(harness.hum1.Died:ListenerCount() == 0)
end

return suite
