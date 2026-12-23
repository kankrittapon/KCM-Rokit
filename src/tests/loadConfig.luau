--!strict
local fs = require("@lune/fs")

-- โหลดโมดูลใหม่ด้วย GameConfig ที่ระบุ โดยไม่ใช้แคช require ของชุดทดสอบ logic
return function(name: string, config: any)
	local chunk: any = assert(loadstring(fs.readFile("src/shared/Config/" .. name .. ".luau"), name))
	setfenv(
		chunk,
		setmetatable({
			require = function(path: string)
				assert(path == "./GameConfig", "ไม่รู้จักโมดูล " .. path)
				return config
			end,
		}, { __index = getfenv() })
	)
	return chunk
end
