--!strict
-- Headless checks for the pure gameplay math. Run from the repo root:
--   lune run tests/run.luau

local process = require("@lune/process")

local suites = {
	require("./dog_sim"),
	require("./economy"),
	require("./save_schema"),
	require("./server_guards"),
}

local failed = 0
local passed = 0

for _, suite in suites do
	for _, case in suite do
		local ok, err = xpcall(case.run, function(message: unknown)
			return `{case.name}\n{debug.traceback(tostring(message), 2)}`
		end)
		if ok then
			passed += 1
			print(`ok  {case.name}`)
		else
			failed += 1
			print(`FAIL {err}`)
		end
	end
end

print(`\n{passed} passed, {failed} failed`)
if failed > 0 then
	process.exit(1)
end
