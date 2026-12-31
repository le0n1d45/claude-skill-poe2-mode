-- Helpers for headless Path of Building (PoE2).
-- In a script run through pobrun:   local P = dofile(os.getenv("POB_LIB"))
-- PoB prints a lot of noise, so results go out prefixed "R": filter with  | grep '^R\|luajit:\|rror'
io.stdout:setvbuf("line")
package.path = "../runtime/lua/?.lua;../runtime/lua/?/init.lua;" .. package.path
dofile("HeadlessWrapper.lua")

local P = {}
local loaded = false
local asLoaded = {}   -- item id -> item as read from the file, see saveDB()

function P.out(...) print("R", ...) end
function P.round(v) return v and math.floor(v + 0.5) or 0 end

-- recalculate and return the main output table of the selected skill
function P.calc() build.buildFlag = true; runCallback("OnFrame"); return build.calcsTab.mainOutput end

-- load a build XML. ONE per process: a second load keeps the old build without any error.
function P.load(path)
  assert(not loaded, "one build per process: run a new process for the next build")
  local f = assert(io.open(path, "rb"), "no file " .. path)
  local xml = f:read("*a"); f:close()
  assert(#xml > 0, "empty file " .. path)
  loadBuildFromXML(xml, "x"); loaded = true
  for id, it in pairs(build.itemsTab.items) do asLoaded[id] = it end
  P.calc(); return P.calc()
end

---------------------------------------------------------------- items
function P.item(slot)
  local id = build.itemsTab.slots[slot].selItemId
  return id ~= 0 and build.itemsTab.items[id] or nil
end

-- item text for equip(). mods/implicits are lists of mod lines, runes a list of rune names.
-- Leave implicits out and the base's own are added (mid roll); pass {} for none. Granted skills are never added.
function P.mk(rarity, name, base, runes, mods, implicits)
  if not implicits then
    implicits = {}
    if rarity ~= "UNIQUE" then
      local probe = new("Item"):Item("Rarity: NORMAL\n" .. base)
      for line in tostring(probe.base and probe.base.implicit or ""):gmatch("[^\n]+") do
        if not (line:find("Grants Skill") or line:find("{variant")) then implicits[#implicits+1] = (line:gsub("%b{}", "")) end
      end
    end
  end
  local t = { "Rarity: " .. rarity }
  if rarity == "RARE" or rarity == "UNIQUE" then t[#t+1] = name end
  t[#t+1] = base; t[#t+1] = "Item Level: 82"; t[#t+1] = "Quality: 20"
  if runes and #runes > 0 then
    local s = {} for i = 1, #runes do s[i] = "S" end
    t[#t+1] = "Sockets: " .. table.concat(s, " ")
    for _, r in ipairs(runes) do t[#t+1] = "Rune: " .. r end
  end
  t[#t+1] = "Implicits: " .. #implicits
  for _, l in ipairs(implicits) do t[#t+1] = l end
  for _, l in ipairs(mods or {}) do t[#t+1] = l end
  return table.concat(t, "\n")
end

-- slot names: "Weapon 1", "Weapon 2", "Helmet", "Body Armour", "Gloves", "Boots", "Amulet", "Ring 1", "Ring 2", "Belt"
-- raw = nil empties the slot. note is carried into the planner file.
function P.equip(slot, raw, note)
  local IT = build.itemsTab
  if not raw then
    IT.slots[slot]:SetSelItemId(0)
  else
    local it = new("Item"):Item(raw)
    assert(it.base, "unknown base item in: " .. raw:sub(1, 80))
    IT:AddItem(it, true)
    if it.runes and #it.runes > 0 then it:UpdateRunes(); it:BuildAndParseRaw() end
    IT.slots[slot]:SetSelItemId(it.id)
  end
  IT:PopulateSlots()
  if note then IT.activeItemSet[slot].note = note end
  return P.calc()
end

-- which weapon set PoB counts (also decides spirit reservations of set-bound gear)
function P.weaponSet(n) build.itemsTab.activeItemSet.weaponSet = n; return P.calc() end

---------------------------------------------------------------- skills
local function effect(g) return g.gemData and g.gemData.grantedEffect or g.grantedEffect end

function P.active(group)
  for _, g in ipairs(group.gemList) do
    local e = effect(g)
    if e and not e.support then return g, e end
  end
end

function P.find(name)
  for i, group in ipairs(build.skillsTab.socketGroupList) do
    local g = P.active(group)
    if g and g.nameSpec == name then return group, i end
  end
end

function P.gem(name, level)
  for _, gd in pairs(data.gems) do
    if gd.name == name then
      return { nameSpec = gd.name, gemData = gd, gemId = gd.id, skillId = gd.grantedEffectId, level = level or 1,
        quality = 0, enabled = true, count = 1, enableGlobal1 = true, enableGlobal2 = true }
    end
  end
  error("no gem named " .. name)
end

function P.addSkill(name, supports, level)
  local ST = build.skillsTab
  local group = { enabled = true, includeInFullDPS = false, label = "", gemList = { P.gem(name, level or 20) } }
  for _, s in ipairs(supports or {}) do group.gemList[#group.gemList+1] = P.gem(s) end
  ST.socketGroupList[#ST.socketGroupList+1] = group
  ST:ProcessSocketGroup(group); P.calc()
  return group, #ST.socketGroupList
end

function P.setSupports(name, list)
  local group = assert(P.find(name), "no skill " .. name)
  local gems = { (P.active(group)) }
  for _, s in ipairs(list) do gems[#gems+1] = P.gem(s) end
  group.gemList = gems
  build.skillsTab:ProcessSocketGroup(group); P.calc()
end

function P.disable(name) local group = assert(P.find(name), "no skill " .. name); group.enabled = false; return P.calc() end

-- names of the parts of a skill group (triggered parts such as shockwaves come after the main one)
function P.parts(name)
  local group = assert(P.find(name), "no skill " .. name)
  local t = {}
  for _, s in ipairs(group.displaySkillList or {}) do t[#t+1] = s.activeEffect.grantedEffect.name end
  return t
end

-- what each group showed before select() moved it, put back before saving or exporting
local touched = {}
local function restore()
  for group, s in pairs(touched) do
    group.mainActiveSkill, group.mainActiveSkillCalcs = s.main, s.calcs
    if s.gem then s.gem.statSet, s.gem.statSetCalcs = s.statSet, s.statSetCalcs end
    build.skillsTab:ProcessSocketGroup(group)
  end
  touched = {}
  P.calc()
end

-- make a skill the main one and return its output. part = index from parts(); set = stat set index (1, 2, ...)
function P.select(name, part, set)
  local group, i = P.find(name)
  assert(group, "no skill " .. name)
  build.mainSocketGroup = i
  if not touched[group] then
    local g = P.active(group)
    touched[group] = { main = group.mainActiveSkill or 1, calcs = group.mainActiveSkillCalcs or 1,
      gem = g, statSet = g and g.statSet, statSetCalcs = g and g.statSetCalcs }
  end
  group.mainActiveSkill = part or 1; group.mainActiveSkillCalcs = part or 1
  if set then
    local y, e = P.active(group)
    y.statSet = { [e.id] = set }; y.statSetCalcs = { [e.id] = set }
    build.skillsTab:ProcessSocketGroup(group)
  end
  return P.calc()
end

---------------------------------------------------------------- config and tree
-- e.g. P.config{ bannerPlanted = true, multiplierRage = 30 }
function P.config(t)
  for k, v in pairs(t) do build.configTab.input[k] = v end
  build.configTab:BuildModList(); return P.calc()
end

-- APPENDS custom modifier lines; whatever the build already had stays
function P.addMods(text)
  local CT = build.configTab
  local CS = CT.configSets[CT.activeConfigSetId]
  CS.customModsList = CS.customModsList or {}
  table.insert(CS.customModsList, { enabled = true, title = "added", text = text })
  CT:BuildModList(); return P.calc()
end

-- unallocated passives whose text contains `text`, at most maxPoints from the tree
function P.near(text, maxPoints)
  local spec = build.spec
  spec:BuildAllDependsAndPaths()
  local list = {}
  for id, n in pairs(spec.nodes) do
    local s = table.concat(n.sd or {}, " / ")
    if not n.alloc and not n.ascendancyName and n.path and n.pathDist and n.pathDist <= maxPoints and s:find(text, 1, true) then
      list[#list+1] = { points = n.pathDist, id = id, name = n.dn, text = s }
    end
  end
  table.sort(list, function(a, b) return a.points < b.points end)
  return list
end

function P.alloc(id) local spec = build.spec; spec:AllocNode(spec.nodes[id]); spec:BuildAllDependsAndPaths(); return P.calc() end
function P.dealloc(id) local spec = build.spec; spec:DeallocNode(spec.nodes[id]); spec:BuildAllDependsAndPaths(); return P.calc() end

---------------------------------------------------------------- report, save, export
function P.stats(tag)
  local o = P.calc()
  local r = P.round
  P.out(tag, "| dps", r(o.TotalDPS), "hit", r(o.AverageDamage), "life", r(o.Life), "regen", r(o.LifeRegenRecovery), "armour", r(o.Armour),
    "maxhit phys/fire/chaos", r(o.PhysicalMaximumHitTaken), r(o.FireMaximumHitTaken), r(o.ChaosMaximumHitTaken),
    "res", o.FireResist .. "/" .. o.ColdResist .. "/" .. o.LightningResist .. "/" .. o.ChaosResist,
    "spirit free", o.SpiritUnreserved, "str", o.Str, "need", o.ReqStr, "dex", o.Dex, "need", o.ReqDex,
    "int", o.Int, "need", o.ReqInt, "points", (build.spec:CountAllocNodes()))
  return o
end

function P.notes(text)
  if text then build.notesTab.controls.edit:SetText(text) end
  return build.notesTab.controls.edit.buf
end

local function write(path, s)
  assert(type(s) == "string" and #s > 0, "nothing to write to " .. path)
  local f = assert(io.open(path, "wb")); f:write(s); f:close()
end

-- PoB rewrites every item's text when it saves. On some imported items each rewrite adds a rune and a socket, which
-- quietly raises damage and defence. Items read from the file and not replaced keep their original text.
local function saveDB()
  local held = {}
  for id, it in pairs(asLoaded) do
    if build.itemsTab.items[id] == it then it.BuildAndParseRaw = function() end; held[#held+1] = it end
  end
  local xml = build:SaveDB("code")
  for _, it in ipairs(held) do it.BuildAndParseRaw = nil end
  return xml
end

-- mainSkill: the skill the saved build opens on (the primary attack, not an item skill)
function P.save(xmlPath, mainSkill)
  restore()
  if mainSkill then P.select(mainSkill) end
  write(xmlPath, saveDB())
  P.audit(xmlPath:match("[^/]*$"))   -- the loadout that is open; check.lua audits them all
end

-- the in-game build planner (.build) file. Gem .note and equip() notes show in game.
function P.planner(path, name, description)
  restore()
  local E = require("Modules.BuildExportPoE2")
  -- generated item text: without it the planner file leaves out every slot that has no note
  write(path, E.Export(build, { name = name, description = description, useGeneratedItemText = true },
    { specIndex = build.treeTab.activeSpec, skillSetId = build.skillsTab.activeSkillSetId,
      itemSetId = build.itemsTab.activeItemSetId }))
end

local here = debug.getinfo(1, "S").source:match("^@(.*/)") or "./"
dofile(here .. "audit.lua")(P)    -- P.audit: what PoB accepts and the game does not
dofile(here .. "search.lua")(P)   -- P.bestSupports, P.removeTests, P.scorer, P.growTree

return P
