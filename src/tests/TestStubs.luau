--!strict
--[[
	TestStubs — ตัวช่วยสร้าง Signal / Instance / Node ปลอมร่วมกันสำหรับ spec ใน Lune
]]

local fs = require("@lune/fs")

local TestStubs = {}

TestStubs.Enum = {
	KeyCode = { I = "I" },
	ContextActionPriority = { Medium = { Value = 2000 }, High = { Value = 3000 } },
	ContextActionResult = { Sink = "Sink", Pass = "Pass" },
	UserInputState = { Begin = "Begin", End = "End", Cancel = "Cancel" },
	Font = { SourceSans = "SourceSans", SourceSansBold = "SourceSansBold", SourceSansSemibold = "SourceSansSemibold" },
	TextXAlignment = { Left = "Left", Right = "Right" },
	TextYAlignment = { Top = "Top", Center = "Center" },
	TextTruncate = { AtEnd = "AtEnd", None = "None" },
	AutomaticSize = { Y = "Y" },
	SortOrder = { LayoutOrder = "LayoutOrder" },
	FillDirection = { Horizontal = "Horizontal", Vertical = "Vertical" },
}

function TestStubs.MakeSignal()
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

function TestStubs.MakeNode(path: string, parent: any?): any
	local node: any = { path = path, Parent = parent }
	function node:WaitForChild(childName: string): any
		return TestStubs.MakeNode(self.path .. "/" .. childName, self)
	end
	return node
end

function TestStubs.MakeInstance(className: string): any
	local propSignals: { [string]: any } = {}
	local attrSignals: { [string]: any } = {}
	local attrs: { [string]: any } = {}
	local data: { [string]: any } = {
		ClassName = className,
		Name = className,
		Visible = true,
		LayoutOrder = 0,
		Text = "",
		AbsoluteSize = { X = 0, Y = 0 },
		_children = {},
		Activated = TestStubs.MakeSignal(),
	}
	local inst: any = {}
	function data:IsA(target: string): boolean
		return data.ClassName == target
	end
	function data:GetChildren()
		return table.clone(data._children)
	end
	function data:WaitForChild(name: string)
		for _, child in data._children do
			if child.Name == name then
				return child
			end
		end
		return nil
	end
	function data:GetPropertyChangedSignal(propName: string)
		if propSignals[propName] == nil then
			propSignals[propName] = TestStubs.MakeSignal()
		end
		return propSignals[propName]
	end
	function data:GetAttribute(name: string)
		return attrs[name]
	end
	function data:SetAttribute(name: string, value: any)
		local prev = attrs[name]
		attrs[name] = value
		if prev ~= value and attrSignals[name] ~= nil then
			attrSignals[name]:Fire()
		end
	end
	function data:GetAttributeChangedSignal(name: string)
		if attrSignals[name] == nil then
			attrSignals[name] = TestStubs.MakeSignal()
		end
		return attrSignals[name]
	end
	function data:Destroy()
		if data._parent ~= nil then
			local idx = table.find(data._parent._children, inst)
			if idx ~= nil then
				table.remove(data._parent._children, idx)
			end
			data._parent = nil
		end
	end
	return setmetatable(inst, {
		__index = data,
		__newindex = function(_, key, value)
			if key == "Parent" then
				if data._parent ~= nil then
					local idx = table.find(data._parent._children, inst)
					if idx ~= nil then
						table.remove(data._parent._children, idx)
					end
				end
				data._parent = value
				if value ~= nil then
					table.insert(value._children, inst)
				end
			else
				local prev = data[key]
				data[key] = value
				if prev ~= value and propSignals[key] ~= nil then
					propSignals[key]:Fire()
				end
			end
		end,
	})
end

function TestStubs.FindChild(parent: any, name: string): any
	for _, child in parent:GetChildren() do
		if child.Name == name then
			return child
		end
	end
	return nil
end

local function loadUiFile(filePath: string, gameStub: any, modules: { [string]: any }): any
	local env = setmetatable({
		game = gameStub,
		script = { Parent = TestStubs.MakeNode("Controllers", TestStubs.MakeNode("Client")) },
		Enum = TestStubs.Enum,
		Instance = { new = TestStubs.MakeInstance },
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
		task = { delay = function() end },
		require = function(target: any)
			local module = modules[target.path]
			assert(module ~= nil, "unexpected require: " .. tostring(target.path))
			return module
		end,
	}, { __index = getfenv(0) })
	local chunk, err = (loadstring :: any)(fs.readFile(filePath), "@" .. filePath)
	assert(chunk, err)
	setfenv(chunk :: any, env)
	return (chunk :: any)()
end

-- โมดูลที่หน้าต่างฝั่ง Client require ได้ ผู้เรียกเพิ่ม Controller อื่นด้วยคีย์ "Controllers/<ชื่อ>"
function TestStubs.UiModules(gameStub: any, remotesStub: any): { [string]: any }
	return {
		["ReplicatedStorage/Shared/Config/Equipment"] = require("../shared/Config/Equipment"),
		["ReplicatedStorage/Shared/Config/Items"] = require("../shared/Config/Items"),
		["ReplicatedStorage/Shared/Util/InventoryModel"] = require("../shared/Util/InventoryModel"),
		["ReplicatedStorage/Shared/Net/RemoteProtocol"] = require("../shared/Net/RemoteProtocol"),
		["ReplicatedStorage/Shared/Net/Remotes"] = remotesStub,
		["Client/UiTheme"] = loadUiFile("src/client/UiTheme.luau", gameStub, {}),
	} :: { [string]: any }
end

function TestStubs.LoadUi(name: string, gameStub: any, modules: { [string]: any }): any
	return loadUiFile("src/client/Controllers/" .. name .. ".luau", gameStub, modules)
end

return TestStubs
