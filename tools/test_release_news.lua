-- Release check: the newest version in CHANGELOG.md has a "what's new" entry in News.lua, so the
-- panel opens for it. Run from the BetterGearing folder: luajit tools/test_release_news.lua
--
-- Skipped for a release with only fixes: put <!-- fixes only --> under its heading (no panel then).
-- Betas ("## v0.12.0-beta1") are skipped too: their features go in the final version's entry.
-- An "## Unreleased" section is skipped; the newest numbered version is checked.

local function Read(path)
    local file = assert(io.open(path, "r"), "can't open " .. path .. " (run from the BetterGearing folder)")
    local text = file:read("*a")
    file:close()
    return text
end

local failed = 0
local function Check(label, ok)
    print((ok and "ok   " or "FAIL ") .. label)
    if not ok then failed = failed + 1 end
end

-- The newest "## vX.Y.Z" section of the changelog: its version and its text.
local version, lines = nil, {}
for line in Read("CHANGELOG.md"):gmatch("[^\r\n]*") do
    local heading = line:match("^## (.-)%s*$")
    if heading then
        if version then
            break           -- the next section: done
        end
        version = heading:match("^v?(%d+%.%d+%.%d+[%w%-]*)$")
    elseif version then
        lines[#lines + 1] = line
    end
end
local section = table.concat(lines, "\n")

-- The versions News.lua has entries for.
local entries = {}
for entry in Read("News.lua"):gmatch('version%s*=%s*"([^"]+)"') do
    entries[entry] = true
end

if not version then
    Check("CHANGELOG.md has a version heading (## vX.Y.Z)", false)
elseif version:find("%-") then
    Check("Newest version " .. version .. " is a pre-release: no entry needed", true)
elseif section:find("<!%-%- fixes only %-%->") then
    Check("Newest version " .. version .. " is marked fixes only: no entry needed", true)
else
    Check("News.lua has a what's new entry for " .. version
        .. " (or mark it <!-- fixes only --> in CHANGELOG.md)", entries[version] == true)
end

print(failed == 0 and "all passed" or (failed .. " failed"))
os.exit(failed == 0 and 0 or 1)
