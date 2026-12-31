-- Audit every loadout of a build and print its headline numbers.
--   pobrun <skill folder>/scripts/check.lua build.xml [level]
-- A loadout titled "... Level 33" or "... 80" is checked at that level, others at [level] if given.
-- Decode a PoB code first: python3 -I scripts/pobcode.py decode code.txt build.xml
-- Exit status 1 if any loadout has something the game would not allow.
local path = assert(arg and arg[1], "usage: check.lua build.xml")
local P = dofile(os.getenv("POB_LIB"))
if path:sub(1, 1) ~= "/" then path = assert(os.getenv("POB_CWD"), "give an absolute path") .. "/" .. path end
P.load(path)

local illegal = 0
local function one(name)
  P.stats(name)
  local lv = tonumber(name:match("[Ll]evel%s*(%d+)") or name:match("%s(%d%d)%s*$")) or tonumber(arg[2])
  if lv and (lv < 2 or lv > 100) then lv = nil end
  illegal = illegal + #P.audit(name, lv).ILLEGAL
end

build:SyncLoadouts()
local names = {}
for _, n in ipairs(build.controls.buildLoadouts.list) do
  if n ~= "No Loadouts" and not n:find("^%^7%^7") then names[#names+1] = n end
end
if #names < 2 then
  one(names[1] or "build")
else
  for _, n in ipairs(names) do
    build:SetActiveLoadout(build:GetLoadoutByName(n))
    P.calc()
    one(n)
  end
end
os.exit(illegal > 0 and 1 or 0)
