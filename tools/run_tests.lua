-- Runs every offline test in tools/ (tools/test_*.lua), each in its own interpreter so their
-- globals and stubs can't leak into one another. Run from the BetterGearing folder:
--     luajit tools/run_tests.lua        (failures only)
--     luajit tools/run_tests.lua -v     (every line of every test)
-- A test passes when its last line is "all passed"; a crash or a FAIL line fails it.
-- Exits 1 if any test failed, so CI can stop a release on it.
local verbose = arg[1] == "-v"
local lua = arg[-1] or "luajit"
local windows = package.config:sub(1, 1) == "\\"

local list = io.popen(windows and 'dir /b "tools\\test_*.lua"' or "ls tools/test_*.lua")
local files = {}
for line in list:lines() do
    local name = line:match("(test_[%w_]+%.lua)%s*$")
    if name then files[#files + 1] = name end
end
list:close()
table.sort(files)
if #files == 0 then
    print("No tests found. Run this from the BetterGearing folder.")
    os.exit(1)
end

local failedFiles = {}
for _, name in ipairs(files) do
    local run = io.popen(lua .. " tools/" .. name .. " 2>&1")
    local lines = {}
    for line in run:lines() do lines[#lines + 1] = line end
    run:close()
    local last = lines[#lines] or ""
    local ok = last == "all passed"
    print((ok and "PASS " or "FAIL ") .. name .. (ok and "" or ("  (" .. last .. ")")))
    for _, line in ipairs(lines) do
        if verbose or (not ok and not line:match("^ok ")) then print("     " .. line) end
    end
    if not ok then failedFiles[#failedFiles + 1] = name end
end

print(("%d of %d test files passed"):format(#files - #failedFiles, #files))
os.exit(#failedFiles == 0 and 0 or 1)
