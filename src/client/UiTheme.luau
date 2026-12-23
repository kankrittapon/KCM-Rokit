--!strict
--[[
	UiTheme — ธีมสี ชื่อระดับ ค่าขนาดจอ และตัวช่วยสร้างปุ่ม/ข้อความร่วมของ UI ฝั่ง Client
]]

local UiTheme = {
	COMPACT_HEIGHT_THRESHOLD = 450,
	WIDE_TWO_PANEL_MIN_WIDTH = 1040,
	DEFAULT_VIEWPORT_WIDTH = 1280,
	DEFAULT_VIEWPORT_HEIGHT = 720,

	-- ชุดสีหลัก: พื้นเทาเข้มเกือบดำ หัวทองหม่น เน้นทอง ตัวอักษรอ่านง่าย
	PANEL_BG = Color3.fromRGB(20, 21, 24),
	PANEL_BORDER = Color3.fromRGB(78, 68, 48),
	HEADER_BG = Color3.fromRGB(98, 82, 52),
	TAB_BG = Color3.fromRGB(28, 29, 34),
	GOLD_ACCENT = Color3.fromRGB(218, 186, 114),
	TEXT_PRIMARY = Color3.fromRGB(244, 238, 222),
	TEXT_MUTED = Color3.fromRGB(168, 162, 148),
	SURFACE_DARK = Color3.fromRGB(14, 15, 18),
	SURFACE_CARD = Color3.fromRGB(26, 27, 32),
	SLOT_EMPTY_BG = Color3.fromRGB(24, 25, 30),
	SLOT_EMPTY_BORDER = Color3.fromRGB(56, 58, 66),
	SLOT_UNKNOWN_BG = Color3.fromRGB(48, 28, 30),
	SLOT_UNKNOWN_BORDER = Color3.fromRGB(170, 96, 96),
	SLOT_SELECTED_BG = Color3.fromRGB(78, 66, 38),
	SLOT_SELECTED_BORDER = Color3.fromRGB(252, 228, 144),
	BUTTON_HEADER_BG = Color3.fromRGB(46, 42, 34),
	BUTTON_CLOSE_BG = Color3.fromRGB(72, 54, 38),

	RARITY_LABELS = {
		Common = "ทั่วไป",
		Rare = "หายาก",
		MiniBoss = "มินิบอส",
	} :: { [string]: string },

	RARITY_COLORS = {
		Common = Color3.fromRGB(122, 128, 140),
		Rare = Color3.fromRGB(88, 162, 245),
		MiniBoss = Color3.fromRGB(232, 186, 74),
	} :: { [string]: Color3 },

	RARITY_BG_COLORS = {
		Common = Color3.fromRGB(34, 36, 42),
		Rare = Color3.fromRGB(28, 42, 62),
		MiniBoss = Color3.fromRGB(54, 44, 24),
	} :: { [string]: Color3 },
}

local function applyProps(inst: any, props: { [string]: any }?)
	if props == nil then
		return
	end
	for key, value in props do
		inst[key] = value
	end
end

function UiTheme.Create(className: string, parent: Instance?, props: { [string]: any }?): any
	local inst = Instance.new(className)
	applyProps(inst, props)
	inst.Parent = parent
	return inst
end

function UiTheme.Label(parent: Instance, name: string, text: string, props: { [string]: any }?): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.Name = name
	lbl.BackgroundTransparency = 1
	lbl.TextColor3 = UiTheme.TEXT_PRIMARY
	lbl.Font = Enum.Font.SourceSansSemibold
	lbl.TextSize = 14
	lbl.Text = text
	applyProps(lbl, props)
	lbl.Parent = parent
	return lbl
end

function UiTheme.Button(parent: Instance, name: string, text: string, props: { [string]: any }?): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.BackgroundColor3 = UiTheme.BUTTON_HEADER_BG
	btn.BorderSizePixel = 0
	btn.TextColor3 = UiTheme.TEXT_PRIMARY
	btn.Font = Enum.Font.SourceSansBold
	btn.TextSize = 14
	btn.Text = text
	applyProps(btn, props)
	btn.Parent = parent
	return btn
end

function UiTheme.OnClick(connections: { RBXScriptConnection }, button: TextButton, handler: () -> ())
	table.insert(connections, button.Activated:Connect(handler))
end

return UiTheme
