--!strict
--[[
	ServiceRegistry — ลงทะเบียนและเรียกใช้ Service ฝั่ง Server (docs/INTERFACES.md §1)

	ลำดับ boot: register ทุกตัว -> initAll -> startAll
	Service แต่ละตัวต้องมี field Name และอาจมีเมธอด Init / Start / Stop (optional)
]]

local ServiceRegistry = {}

local services: { [string]: any } = {}
local order: { string } = {}

function ServiceRegistry.register(service: any)
	assert(type(service) == "table", "ServiceRegistry.register: service must be a table")

	local name = service.Name
	assert(type(name) == "string" and name ~= "", "ServiceRegistry.register: service.Name is required")
	assert(services[name] == nil, string.format("ServiceRegistry.register: service '%s' is already registered", name))

	services[name] = service
	table.insert(order, name)
end

function ServiceRegistry.get(name: string): any
	local service = services[name]
	assert(service ~= nil, string.format("ServiceRegistry.get: unknown service '%s'", name))
	return service
end

function ServiceRegistry.initAll()
	for _, name in order do
		local service = services[name]
		if service.Init ~= nil then
			service:Init()
		end
	end
end

function ServiceRegistry.startAll()
	for _, name in order do
		local service = services[name]
		if service.Start ~= nil then
			service:Start()
		end
	end
end

function ServiceRegistry.stopAll()
	for index = #order, 1, -1 do
		local service = services[order[index]]
		if service.Stop ~= nil then
			service:Stop()
		end
	end
end

return ServiceRegistry
