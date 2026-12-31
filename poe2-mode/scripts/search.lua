-- Searches that are too slow to do by hand. Loaded by pob.lua; all work on the loaded build.
--   P.scorer{ weights = {...}, floors = {...} }   -> a function(output) that says how good a build is
--   P.bestSupports("Skill", 5, { measure = fn })  -> best supports for one skill (changes nothing)
--   P.removeTests()                               -> what each notable and ascendancy point is worth
--   P.growTree(score, { small = {...} })          -> spends passive points by gain per point (changes the tree)
-- They only see what PoB calculates, and PoB takes conditions as met: a support that needs a setup you never
-- make still looks strong. Read what each pick asks for, put the build's own mechanic in the score (a recoup
-- build scored on damage alone loses its recoup), and run check.lua on whatever comes out.
return function(P)

local function dps(o)
  local m = o.Minion or o
  return m.CombinedDPS or m.TotalDPS or 0
end
P.dps = dps

local function value(o, key) if key == "dps" then return dps(o) end return o[key] or 0 end

-- weights are on the log of each value, so 1% more of a thing weighted 2 is worth 2% more of a thing weighted 1.
-- floors cost heavily when missed. Resistances under 75 and unmet attributes are always penalised.
function P.scorer(opts)
  opts = opts or {}
  local weights = opts.weights or { dps = 3, TotalEHP = 1, PhysicalMaximumHitTaken = 0.5 }
  local floors = opts.floors or {}
  local CI
  return function(o)
    if CI == nil then
      CI = false
      for _, n in pairs(build.spec.allocNodes) do if n.dn == "Chaos Inoculation" then CI = true end end
    end
    local s = 0
    for k, w in pairs(weights) do s = s + w * math.log(math.max(value(o, k), 0) + 1) end
    for k, floor in pairs(floors) do s = s - 10 * math.max(floor - value(o, k), 0) / floor end
    for _, t in ipairs({ "Fire", "Cold", "Lightning", "Chaos" }) do
      if not (t == "Chaos" and CI) then s = s - math.max(75 - (o[t .. "Resist"] or 0), 0) / 25 end
    end
    for _, a in ipairs({ "Str", "Dex", "Int" }) do s = s - math.max((o["Req" .. a] or 0) - (o[a] or 0), 0) / 50 end
    return s
  end
end

---------------------------------------------------------------- supports
local function effect(g) return g.gemData and g.gemData.grantedEffect or g.grantedEffect end
local function family(gd)
  local f = gd.gemFamily or gd.grantedEffect.gemFamily
  if type(f) == "table" then f = f[1] end
  return ((f or gd.name):gsub(" [IV]+$", ""))
end

-- opts.measure(output) -> number (default: damage of the skill); opts.skip = { ["Name"] = true } for supports
-- that do not suit how the skill is played; opts.lineage = true to include lineage supports (price them).
function P.bestSupports(skill, count, opts)
  opts = opts or {}
  local measure, skip = opts.measure or dps, opts.skip or {}
  local group = assert(P.find(skill), "no skill " .. skill)
  local original = group.gemList
  P.select(skill)
  local active = P.active(group)
  local ST = build.skillsTab
  local function try(list)
    local gems = { active }
    for _, gd in ipairs(list) do gems[#gems+1] = P.gem(gd.name) end
    group.gemList = gems
    ST:ProcessSocketGroup(group)
    return measure(P.calc())
  end

  local bare = try({})
  local useful = {}
  for _, gd in pairs(data.gems) do
    local e = gd.grantedEffect
    local lineage = e and (e.isLineage or (gd.tags and gd.tags.lineage))
    if e and e.support and not skip[gd.name] and (opts.lineage or not lineage) then
      local v = try({ gd })
      if v > bare * 1.005 then useful[#useful+1] = { gd = gd, v = v } end
    end
  end
  table.sort(useful, function(a, b) if a.v ~= b.v then return a.v > b.v end return a.gd.name < b.gd.name end)
  while #useful > 50 do table.remove(useful) end

  local function fits(list, gd)
    for _, c in ipairs(list) do if family(c) == family(gd) then return false end end
    return true
  end
  local function with(list, gd, without)
    local t = {}
    for i, c in ipairs(list) do if i ~= without then t[#t+1] = c end end
    t[#t+1] = gd
    return t
  end
  local chosen, cur = {}, bare
  while #chosen < (count or 5) do
    local best, v
    for _, u in ipairs(useful) do
      if fits(chosen, u.gd) then
        local x = try(with(chosen, u.gd))
        if not v or x > v then best, v = u.gd, x end
      end
    end
    if not best or v <= cur * 1.005 then break end
    chosen[#chosen+1] = best; cur = v
  end
  -- one pass of swaps, for pairs the greedy order misses
  for i = 1, #chosen do
    for _, u in ipairs(useful) do
      local rest = {}
      for j, c in ipairs(chosen) do if j ~= i then rest[#rest+1] = c end end
      if fits(rest, u.gd) then
        local x = try(with(chosen, u.gd, i))
        if x > cur * 1.005 then table.remove(chosen, i); table.insert(chosen, i, u.gd); cur = x end
      end
    end
  end
  -- how much each is worth, most important first
  local rank = {}
  for i, gd in ipairs(chosen) do
    local rest = {}
    for j, c in ipairs(chosen) do if j ~= i then rest[#rest+1] = c end end
    rank[#rank+1] = { name = gd.name, loss = cur - try(rest), text = gd.grantedEffect.description or "" }
  end
  table.sort(rank, function(a, b) return a.loss > b.loss end)
  group.gemList = original
  ST:ProcessSocketGroup(group); P.calc()

  local names = {}
  P.out("SUPPORTS", skill, "bare", math.floor(bare), "best", math.floor(cur))
  -- PoB takes every condition as met, so print what each support actually asks for
  for _, r in ipairs(rank) do
    names[#names+1] = r.name
    P.out("  ", r.name, "lose " .. math.floor(r.loss) .. " without it |", (r.text:gsub("%s+", " ")))
  end
  return names, cur
end

---------------------------------------------------------------- what each point is worth
-- keys: output fields to compare ("dps" is damage). Lists the least useful first.
function P.removeTests(keys)
  keys = keys or { "dps", "TotalEHP", "PhysicalMaximumHitTaken", "FireMaximumHitTaken", "Life", "EnergyShield", "Mana",
    "Armour", "Evasion", "LifeRegenRecovery", "ManaRegenRecovery", "LifeRecoup", "EnergyShieldRecoup", "ManaRecoup" }
  P.calc()
  local calc = build.calcsTab:GetMiscCalculator(build)
  local base = calc({})
  local rows = {}
  for id, n in pairs(build.spec.allocNodes) do
    local asc = n.ascendancyName and n.type ~= "AscendClassStart"
    if (n.type == "Notable" or n.type == "Keystone" or n.type == "Socket" or asc) and n.depends then
      local gone = {}
      for _, d in ipairs(n.depends) do gone[d] = true end
      local o = calc({ removeNodes = gone })
      local parts, total = {}, 0
      for _, k in ipairs(keys) do
        local a, b = value(base, k), value(o, k)
        if a > 0 and math.abs(a - b) > a * 0.001 then
          parts[#parts+1] = string.format("%s %+.1f%%", k, (b - a) / a * 100)
          total = total + (a - b) / a
        end
      end
      rows[#rows+1] = { name = (asc and "asc " or "") .. n.dn, total = total, behind = #n.depends - 1,
        text = #parts > 0 and table.concat(parts, ", ") or "no change in what PoB measures" }
    end
  end
  table.sort(rows, function(a, b) if a.total ~= b.total then return a.total < b.total end return a.name < b.name end)
  P.out("REMOVE TESTS (what is lost without each, least useful first)")
  for _, r in ipairs(rows) do P.out("  ", r.name, r.behind > 0 and ("(+" .. r.behind .. " behind it)") or "", r.text) end
  return rows
end

---------------------------------------------------------------- tree
-- Notables and jewel sockets are candidates, plus small passives whose text contains one of opts.small.
-- Keystones and ascendancy are your choice: allocate them first. opts.points = normal points to spend
-- (default: what the character's level allows), opts.seconds = time limit (default 120).
function P.growTree(score, opts)
  opts = opts or {}
  local spec = build.spec
  local points = opts.points
  if not points then
    local quest = 0
    for _, act in ipairs(build.acts) do if build.characterLevel >= act.level then quest = act.questPoints end end
    points = build.characterLevel - 1 + quest
  end
  local deadline = os.time() + (opts.seconds or 120)
  local function used() return (spec:CountAllocNodes()) end
  local function eligible(n)
    if n.ascendancyName or n.type == "Keystone" or n.type == "ClassStart" or n.isQuestReward or n.unlockConstraint then return false end
    if n.type == "Socket" or n.type == "Notable" then return true end
    local t = table.concat(n.sd or {}, " "):lower()
    for _, p in ipairs(opts.small or {}) do if t:find(p:lower(), 1, true) then return true end end
  end
  local function refresh() spec:BuildAllDependsAndPaths(); P.calc() end
  local function alloc(n)
    local ids = {}
    for _, d in ipairs(n.path) do if not d.alloc then ids[#ids+1] = d.id end end
    spec:AllocNode(n); refresh()
    for _, id in ipairs(ids) do
      if spec.nodes[id].isAttribute then
        local o = build.calcsTab.mainOutput
        local need = { (o.ReqStr or 0) - o.Str, (o.ReqDex or 0) - o.Dex, (o.ReqInt or 0) - o.Int }
        local pick, most = opts.attribute or 1, 0
        for i = 1, 3 do if need[i] > most then pick, most = i, need[i] end end
        spec:SwitchAttributeNode(id, pick); refresh()
      end
    end
  end
  local tried = {}
  local function bestAdd(limit, reach)
    local calc = build.calcsTab:GetMiscCalculator(build)
    local s0, best = score(calc({})), nil
    for id, n in pairs(spec.nodes) do
      if not tried[id] and not n.alloc and n.path and n.pathDist and n.pathDist <= reach and eligible(n) then
        local add, c = {}, 0
        for _, d in ipairs(n.path) do if not d.alloc then add[d] = true; c = c + 1 end end
        if c > 0 and c <= limit then
          local g = (score(calc({ addNodes = add })) - s0) / c
          if not best or g > best.g then best = { id = id, g = g, c = c } end
        end
      end
    end
    return best
  end
  local function worst(protect)
    local calc = build.calcsTab:GetMiscCalculator(build)
    local s0, best = score(calc({})), nil
    for id, n in pairs(spec.allocNodes) do
      if not n.ascendancyName and not n.isQuestReward and n.type ~= "ClassStart" and n.type ~= "AscendClassStart"
        and n.type ~= "Keystone" and n.depends and #n.depends >= 1 and #n.depends <= 6 and not protect[id] then
        local gone, ok = {}, true
        for _, d in ipairs(n.depends) do
          if d.ascendancyName or d.isQuestReward or protect[d.id] then ok = false end
          gone[d] = true
        end
        if ok then
          local per = (score(calc({ removeNodes = gone })) - s0) / #n.depends
          if not best or per > best.per then best = { n = n, per = per } end
        end
      end
    end
    return best
  end

  refresh()
  while used() < points and os.time() < deadline do
    local left = points - used()
    local b = bestAdd(math.min(left, 12), 12)
    if not b or b.g <= 0 then b = bestAdd(left, 18) end
    if not b or b.g <= 0 then break end
    alloc(spec.nodes[b.id])
  end
  P.out("TREE grown", used(), "of", points, "score", string.format("%.3f", score(build.calcsTab.mainOutput)))
  -- swaps: take something better, give up the least useful, keep it only if the total improves
  local fails = 0
  while os.time() < deadline and fails < 40 do
    local b = bestAdd(14, 9)
    if not b or b.g <= 0 then break end
    tried[b.id] = true
    local undo, before = spec:CreateUndoState(), score(build.calcsTab.mainOutput)
    local protect = {}
    for _, d in ipairs(spec.nodes[b.id].path) do if not d.alloc then protect[d.id] = true end end
    alloc(spec.nodes[b.id])
    while used() > points do
      local w = worst(protect)
      if not w then break end
      spec:DeallocNode(w.n); refresh()
    end
    if used() > points or score(build.calcsTab.mainOutput) <= before + 0.004 then
      spec:RestoreUndoState(undo); refresh(); fails = fails + 1
    else
      tried = { [b.id] = true }; fails = 0
    end
  end
  P.out("TREE done", used(), "of", points, "score", string.format("%.3f", score(build.calcsTab.mainOutput)),
    os.time() >= deadline and "(time limit: run again to continue)" or "")
end

end
