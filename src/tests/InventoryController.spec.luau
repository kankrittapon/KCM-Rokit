--!strict
--[[
	InventoryController.spec — ทดสอบการผูกปุ่ม I ผ่าน ContextActionService (priority สูงกว่ากล้อง,
	toggle เฉพาะ Begin, ไม่เปิดเมื่อโฟกัส TextBox/แชต, Unbind ตอน Stop) และ LayoutOrder ของแถวไอเทม
]]

local fs = require("@lune/fs")
local ItemsConfig = require("../shared/Config/Items")
local RemoteProtocol = require("../shared/Net/RemoteProtocol")

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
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
	}
end

local function makeInstance(className: string): any
	local inst: any = {
		ClassName = className,
		Name = className,
		Visible = true,
		LayoutOrder = 0,
		Text = "",
		_children = {},
		Activated = makeSignal(),
	}
	function inst:IsA(target: string): boolean
		return self.ClassName == target
	end
	function inst:GetChildren()
		return table.clone(self._children)
	end
	function inst:WaitForChild(name: string)
		for _, child in self._children do
			if child.Name == name then
				return child
			end
		end
		return nil
	end
	function inst:Destroy()
		if self._parent ~= nil then
			local idx = table.find(self._parent._children, self)
			if idx ~= nil then
				table.remove(self._parent._children, idx)
			end
			self._parent = nil
		end
	end
	return setmetatable(inst, {
		__newindex = function(t, key, value)
			if key == "Parent" then
				if t._parent ~= nil then
					local idx = table.find(t._parent._children, t)
					if idx ~= nil then
						table.remove(t._parent._children, idx)
					end
				end
				t._parent = value
				if value ~= nil then
					table.insert(value._children, t)
				end
			else
				rawset(t, key, value)
			end
		end,
	})
end

local function makeNode(path: string): any
	local node: any = { path = path }
	function node:WaitForChild(childName: string): any
		return makeNode(self.path .. "/" .. childName)
	end
	return node
end

local EnumStub = {
	KeyCode = { I = "I" },
	ContextActionPriority = {
		Medium = { Value = 2000 },
		High = { Value = 3000 },
	},
	ContextActionResult = {
		Sink = "Sink",
		Pass = "Pass",
	},
	UserInputState = {
		Begin = "Begin",
		End = "End",
		Cancel = "Cancel",
	},
	Font = {
		SourceSans = "SourceSans",
		SourceSansBold = "SourceSansBold",
		SourceSansSemibold = "SourceSansSemibold",
	},
	TextXAlignment = { Left = "Left" },
	AutomaticSize = { Y = "Y" },
	SortOrder = { LayoutOrder = "LayoutOrder" },
}

local function loadInventoryController()
	local boundAction: {
		name: string,
		fn: (string, any, any) -> any,
		priority: number,
		key: any,
	}? = nil
	local unboundActions: { string } = {}
	local focusedTextBox: any = nil

	local snapshotSignal = makeSignal()
	local lootSignal = makeSignal()

	local playerGui = makeInstance("PlayerGui")
	playerGui.Name = "PlayerGui"
	local localPlayer = makeInstance("Player")
	localPlayer.Name = "TestPlayer"
	playerGui.Parent = localPlayer

	local ContextActionService = {
		BindActionAtPriority = function(_, name: string, fn: any, _createTouch: boolean, priority: number, key: any)
			boundAction = { name = name, fn = fn, priority = priority, key = key }
		end,
		UnbindAction = function(_, name: string)
			table.insert(unboundActions, name)
			if boundAction ~= nil and boundAction.name == name then
				boundAction = nil
			end
		end,
	}

	local UserInputService = {
		GetFocusedTextBox = function()
			return focusedTextBox
		end,
	}

	local Players = {
		LocalPlayer = localPlayer,
	}

	local ReplicatedStorage = makeNode("ReplicatedStorage")

	local RemotesStub = {
		Get = function(key: string)
			if key == "InventorySnapshot" then
				return { OnClientEvent = snapshotSignal }
			elseif key == "LootNotice" then
				return { OnClientEvent = lootSignal }
			end
			error("unexpected remote: " .. tostring(key))
		end,
	}

	local gameStub = {
		GetService = function(_, serviceName: string)
			if serviceName == "ContextActionService" then
				return ContextActionService
			elseif serviceName == "Players" then
				return Players
			elseif serviceName == "ReplicatedStorage" then
				return ReplicatedStorage
			elseif serviceName == "UserInputService" then
				return UserInputService
			end
			error("unexpected service: " .. serviceName)
		end,
	}

	local env = setmetatable({
		game = gameStub,
		Enum = EnumStub,
		Instance = { new = makeInstance },
		Vector2 = {
			new = function(x: number, y: number)
				return { X = x, Y = y }
			end,
		},
		UDim = {
			new = function(s: number, o: number)
				return { Scale = s, Offset = o }
			end,
		},
		UDim2 = {
			new = function(xs: number, xo: number, ys: number, yo: number)
				return { xs = xs, xo = xo, ys = ys, yo = yo }
			end,
			fromOffset = function(x: number, y: number)
				return { xo = x, yo = y }
			end,
			fromScale = function(x: number, y: number)
				return { xs = x, ys = y }
			end,
		},
		Color3 = {
			fromRGB = function(r: number, g: number, b: number)
				return { r = r, g = g, b = b }
			end,
		},
		task = {
			delay = function() end,
		},
		require = function(target: any)
			local path = target.path
			if path == "ReplicatedStorage/Shared/Config/Items" then
				return ItemsConfig
			elseif path == "ReplicatedStorage/Shared/Net/Remotes" then
				return RemotesStub
			elseif path == "ReplicatedStorage/Shared/Net/RemoteProtocol" then
				return RemoteProtocol
			end
			error("unexpected require: " .. tostring(path))
		end,
	}, { __index = getfenv(0) })

	local source = fs.readFile("src/client/Controllers/InventoryController.luau")
	local chunk, err = (loadstring :: any)(source, "@InventoryController.luau")
	assert(chunk, err)
	setfenv(chunk :: any, env)
	local controller = (chunk :: any)()

	return controller,
		{
			getBoundAction = function()
				return boundAction
			end,
			unboundActions = unboundActions,
			setFocusedTextBox = function(box: any)
				focusedTextBox = box
			end,
			playerGui = playerGui,
			snapshotSignal = snapshotSignal,
		}
end

local function findChild(parent: any, name: string): any
	for _, child in parent:GetChildren() do
		if child.Name == name then
			return child
		end
	end
	return nil
end

local function run()
	-- 1. BindActionAtPriority สูงกว่ากล้อง, toggle เฉพาะ Begin, End/Cancel ไม่ toggle, TextBox focus ไม่เปิด
	do
		local ctrl, ctx = loadInventoryController()
		ctrl:Init()
		ctrl:Start()

		local action = ctx.getBoundAction()
		check(action ~= nil, "Start must bind InventoryToggle via ContextActionService")
		check(
			action.priority > EnumStub.ContextActionPriority.Medium.Value,
			"priority must be higher than camera zoom (Medium)"
		)
		check(action.key == EnumStub.KeyCode.I, "must bind KeyCode.I")

		local gui = findChild(ctx.playerGui, "InventoryGui")
		local panel = findChild(gui, "InventoryPanel")
		check(panel.Visible == false, "panel starts closed")

		-- Begin เปิดกระเป๋า และคืน Sink
		local resBegin = action.fn(action.name, EnumStub.UserInputState.Begin, {})
		check(resBegin == EnumStub.ContextActionResult.Sink, "Begin must return Sink")
		check(panel.Visible == true, "Begin must open panel")

		-- End ไม่ toggle และคืน Sink (กันกล้องซูมตอนปล่อยปุ่ม)
		local resEnd = action.fn(action.name, EnumStub.UserInputState.End, {})
		check(resEnd == EnumStub.ContextActionResult.Sink, "End must return Sink")
		check(panel.Visible == true, "End must not toggle panel")

		-- Cancel ไม่ toggle และคืน Pass
		local resCancel = action.fn(action.name, EnumStub.UserInputState.Cancel, {})
		check(resCancel == EnumStub.ContextActionResult.Pass, "Cancel must return Pass")
		check(panel.Visible == true, "Cancel must not toggle panel")

		-- เมื่อพิมพ์ในแชต (FocusedTextBox ~= nil) ต้องคืน Pass และไม่ toggle
		ctx.setFocusedTextBox({})
		local resChat = action.fn(action.name, EnumStub.UserInputState.Begin, {})
		check(resChat == EnumStub.ContextActionResult.Pass, "focused TextBox must return Pass")
		check(panel.Visible == true, "focused TextBox must not toggle panel")
		ctx.setFocusedTextBox(nil)

		-- Begin อีกรอบปิดกระเป๋า
		action.fn(action.name, EnumStub.UserInputState.Begin, {})
		check(panel.Visible == false, "second Begin must close panel")

		-- 2. ตรวจ LayoutOrder ของแถวไอเทม
		ctx.snapshotSignal:Fire(RemoteProtocol.EncodeInventorySnapshot({
			items = {
				{ uid = "u1", itemId = "monster_hide", count = 100 },
				{ uid = "u2", itemId = "sharp_fang", count = 2 },
				{ uid = "u3", itemId = "guardian_core", count = 1 },
			},
			usedSlots = 3,
			maxSlots = 50,
			usedWeight = 114,
			maxWeight = 515,
		}))
		local list = findChild(panel, "ItemList")
		local row1 = findChild(list, "ItemRow_1")
		local row2 = findChild(list, "ItemRow_2")
		local row3 = findChild(list, "ItemRow_3")
		check(row1 ~= nil and row1.LayoutOrder == 1, "ItemRow_1 must have LayoutOrder = 1")
		check(row2 ~= nil and row2.LayoutOrder == 2, "ItemRow_2 must have LayoutOrder = 2")
		check(row3 ~= nil and row3.LayoutOrder == 3, "ItemRow_3 must have LayoutOrder = 3")

		-- 3. Stop ต้อง UnbindAction
		ctrl:Stop()
		check(ctx.getBoundAction() == nil, "Stop must unbind InventoryToggle")
		check(table.find(ctx.unboundActions, action.name) ~= nil, "UnbindAction must be called with action name")
	end
end

return {
	run = run,
}
