-- Build audit: what Path of Building accepts and the game does not, and what the numbers rest on.
-- Loaded by pob.lua. P.audit([label]) checks the loaded build; P.save() runs it, scripts/check.lua runs it on
-- every loadout of a file.
--   ILLEGAL  the game would not allow this; fix it before sending anything
--   CHECK    may be fine; confirm it, or tell the person
--   PRICE    look up what these cost before recommending them
--   ASSUMED  set by hand; say so wherever the numbers are quoted
-- On a real character's own gear, ILLEGAL means PoB's data is behind the game: the item wins.
-- Modifiers from essences, alloys, desecration, bloodmarking and rune influence come out as CHECK: it knows
-- the source exists, not that the source can put that modifier on this base.
-- It does not check: flasks and charms, whether an item can be found or afforded, weapon set rules, or how a
-- skill plays.
return function(P)

local ELEMENTS = { "Physical", "Lightning", "Cold", "Fire", "Chaos" }

local function norm(line)
  return (line:lower():gsub("%(%-?[%d%.]+%-%-?[%d%.]+%)", "#"):gsub("%-?%d+%.?%d*", "#"))
end

-- What a line does, as PoB reads it, so that two wordings of one modifier match ("Critical Spell Damage Bonus"
-- and "Critical Damage Bonus for Spells"). Falls back to the text when PoB does not read the line.
local function serial(v, hideNumbers)
  if type(v) ~= "table" then return (hideNumbers and type(v) == "number") and "#" or tostring(v) end
  local keys = {}
  for k in pairs(v) do if k ~= "source" then keys[#keys+1] = k end end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local t = {}
  for _, k in ipairs(keys) do
    t[#t+1] = tostring(k) .. "=" .. serial(v[k], hideNumbers or k == "value")
  end
  return "{" .. table.concat(t, ",") .. "}"
end
local meanings = {}
local function meaning(line)
  local k = norm(line)
  if not meanings[k] then
    local mods, extra = modLib.parseMod((k:gsub("#", "10")))
    if mods and not extra and #mods > 0 then
      local parts = {}
      for _, m in ipairs(mods) do parts[#parts+1] = serial(m) end
      table.sort(parts)
      meanings[k] = table.concat(parts)
    else meanings[k] = k end
  end
  return meanings[k]
end

-- "+1 Suffix Modifier allowed" on a base or a rune moves the limit
local function affixLimits(item)
  local base = item.rarity == "MAGIC" and 1 or (item.type == "Jewel" and 2 or 3)
  local limits = { Prefix = base, Suffix = base }
  for _, list in ipairs({ item.implicitModLines, item.enchantModLines, item.runeModLines, item.explicitModLines }) do
    for _, ml in ipairs(list or {}) do
      local n, kind = ml.line:match("^([%+%-]%d+) (%a+) Modifiers? allowed")
      if n and limits[kind] then limits[kind] = limits[kind] + tonumber(n) end
    end
  end
  return limits
end

-- the highest value each number in a modifier line can take
local function tops(line)
  local t, pos = {}, 1
  while true do
    local ns, ne = line:find("%-?%d+%.?%d*", pos)
    if not ns then return t end
    local rs, re, _, hi = line:find("%((%-?[%d%.]+)%-(%-?[%d%.]+)%)", pos)
    if rs and rs < ns then t[#t+1] = tonumber(hi); pos = re + 1
    else t[#t+1] = tonumber(line:sub(ns, ne)); pos = ne + 1 end
  end
end

-- a modifier line as the item shows it
local function shown(ml)
  local s = ml.line
  if s:find("%(%-?[%d%.]+%-%-?[%d%.]+%)") then s = itemLib.applyRange(s, ml.range or 0.5, ml.valueScalar) end
  return s
end

local function effect(gem) return gem.gemData and gem.gemData.grantedEffect or gem.grantedEffect end

---------------------------------------------------------------- affixes
local essenceMods
local function essences(itemType)
  if not essenceMods then
    essenceMods = {}
    for _, e in pairs(data.essences or {}) do
      for t, id in pairs(e.mods or {}) do essenceMods[t] = essenceMods[t] or {}; essenceMods[t][id] = true end
    end
  end
  return essenceMods[itemType] or {}
end

-- added by a league mechanic, never rolled: alloys, crafted jewel modifiers, Genesis Tree rings, belts and amulets.
-- PoB's other never-rolled entries are retired ones, and stay illegal.
local function crafting(id, itemType)
  if id:find("^Alloy") or id:find("^CraftedJewel") then return true end
  local genesis = id:match("^GenesisTree(%u%l+)")
  return genesis ~= nil and (genesis == itemType or (genesis ~= "Ring" and genesis ~= "Belt" and genesis ~= "Amulet"
    and (itemType == "Ring" or itemType == "Belt" or itemType == "Amulet")))
end

-- every modifier that could be on this base: ordinary rolls, plus the sources PoB's own item editor offers,
-- marked with where they come from
local function modsFor(item)
  local list, ess = {}, essences(item.type)
  local baseType, itemType = item:GetSocketedAugmentTypes()
  local influences = data.runeInfluences[itemType] or data.runeInfluences[baseType] or {}
  local function add(m, source)
    if m.type == "Prefix" or m.type == "Suffix" then list[#list+1] = { m = m, special = source } end
  end
  for id, m in pairs(item.affixes or {}) do
    if item:GetModSpawnWeight(m) > 0 then add(m)
    elseif ess[id] then add(m, "essence")
    else
      local source
      for _, tag in ipairs(influences) do
        if item:GetModSpawnWeight(m, { [tag] = true }) > 0 then source = "rune influence (" .. tag .. ")" end
      end
      if source then add(m, source)
      elseif crafting(id, item.type) then add(m, "crafting only (alloy or league mechanic)") end
    end
  end
  for id in pairs(ess) do
    local m = not (item.affixes or {})[id] and data.itemMods.Exclusive[id]
    if m then add(m, "essence") end
  end
  for source, pool in pairs({ desecration = data.itemMods.Desecrated, bloodmarking = data.itemMods.Bloodmarked }) do
    for _, m in pairs(pool or {}) do
      if item:GetModSpawnWeight(m) > 0 then add(m, source) end
    end
  end
  return list
end

-- modifiers whose every line is on the item, one entry per group with the best value of its tiers
local function candidates(mods, wanted, capLevel)
  local byKey, out = {}, {}
  for _, e in ipairs(mods) do
    local m = e.m
    if not capLevel or math.floor((m.level or 0) * 0.8) <= capLevel then
      local lines, ok = {}, #m > 0
      for _, l in ipairs(m) do
        local k = meaning(l)
        if not wanted[k] then ok = false break end
        lines[#lines+1] = { k = k, v = tops(l) }
      end
      if ok then
        table.sort(lines, function(a, b) return a.k < b.k end)
        local key = (e.special or "") .. m.type .. (m.group or "")
        for _, l in ipairs(lines) do key = key .. "|" .. l.k end
        local text = {}
        for _, l in ipairs(m) do text[#text+1] = l end
        local c = byKey[key]
        if not c then
          c = { type = m.type, group = m.group or key, lines = lines, special = e.special, has = {}, name = table.concat(text, " / ") }
          for _, l in ipairs(lines) do c.has[l.k] = true end
          byKey[key] = c; out[#out+1] = c
        else
          for i, l in ipairs(lines) do
            for j, v in ipairs(l.v) do if v > (c.lines[i].v[j] or -1e9) then c.lines[i].v[j] = v end end
          end
        end
      end
    end
  end
  -- ordinary rolls first, so a special source is only used when nothing else explains the line
  table.sort(out, function(a, b) return (a.special and 1 or 0) < (b.special and 1 or 0) end)
  return out
end

-- is there a set of modifiers, within the prefix and suffix limits and one per group, that gives these lines?
-- allowed = every line on the item, which a hybrid modifier may bring with it (default: just these)
local function solve(lines, cands, limits, mult, allowSpecial, allowed)
  local usedGroup, count, have, chosen, known = {}, { Prefix = 0, Suffix = 0 }, {}, {}, {}
  for _, l in ipairs(allowed or lines) do known[l.k] = true end
  local function get(k) have[k] = have[k] or { n = 0, sum = {} }; return have[k] end
  local steps = 0
  local function unmet()
    for i, l in ipairs(lines) do
      local h = get(l.k)
      if h.n == 0 then return i end
      for j, v in ipairs(l.v) do if math.abs(v) > math.abs((h.sum[j] or 0) * mult) + 0.001 then return i end end
    end
  end
  local function apply(c, sign)
    usedGroup[c.group] = sign > 0 or nil
    count[c.type] = count[c.type] + sign
    for _, cl in ipairs(c.lines) do
      local h = get(cl.k)
      h.n = h.n + sign
      for j, v in ipairs(cl.v) do h.sum[j] = (h.sum[j] or 0) + sign * v end
    end
  end
  local function rec()
    steps = steps + 1
    if steps > 20000 then return false end
    local i = unmet()
    if not i then return true end
    for _, c in ipairs(cands) do
      local fits = c.has[lines[i].k] and not usedGroup[c.group] and count[c.type] < limits[c.type] and (allowSpecial or not c.special)
      if fits then
        for _, cl in ipairs(c.lines) do if not known[cl.k] then fits = false end end
      end
      if fits then
        apply(c, 1); chosen[#chosen+1] = c
        if rec() then return true end
        chosen[#chosen] = nil; apply(c, -1)
      end
    end
    return false
  end
  return rec(), chosen
end

local function checkAffixes(item, where, level, add)
  local lines, byKey, wanted = {}, {}, {}
  for _, ml in ipairs(item.explicitModLines) do
    local s = shown(ml)
    if not (s:find("^Allocates ") or s:find("^Grants Skill") or s:find("Modifiers? allowed") or ml.extra) then
      local k, v = meaning(s), tops(s)
      local l = byKey[k]
      if l then for j, x in ipairs(v) do l.v[j] = (l.v[j] or 0) + x end
      else l = { k = k, v = v, text = s }; byKey[k] = l; lines[#lines+1] = l; wanted[k] = true end
    end
  end
  if #lines == 0 then return end
  local limits = affixLimits(item)
  local mult = 1
  if item.corrupted then mult = 1.25 end
  if (item.catalystQuality or 0) > 0 then mult = mult * (1 + item.catalystQuality / 100) end
  local mods = modsFor(item)
  local cands = candidates(mods, wanted)
  local ok, used = solve(lines, cands, limits, mult, false)
  if not ok then
    ok, used = solve(lines, cands, limits, mult, true)
    if ok then
      local by, crafted = {}, 0
      for _, c in ipairs(used) do
        if c.special then
          by[#by+1] = c.special .. " for '" .. c.name .. "'"
          if c.special == "essence" or c.special:find("^crafting only") then crafted = crafted + 1 end
        end
      end
      add("CHECK", where, "needs a special source, confirm it goes on this base: " .. table.concat(by, "; "))
      local room = 1
      for _, r in ipairs(item.runes or {}) do if r:gsub("%p", "") == "Astrids Creativity" then room = 2 end end
      if crafted > room then add("CHECK", where, crafted .. " crafted modifiers where " .. room .. " can be held") end
    end
  end
  if ok then
    if level and not solve(lines, candidates(mods, wanted, level), limits, mult, true) then
      add("ILLEGAL", where, "these rolls need a higher level than " .. level)
    end
    return
  end
  -- say what is wrong: each line that cannot be there, then whether the others fit together
  local rest, mix = {}, {}
  for _, l in ipairs(lines) do
    local types, best = {}, nil
    for _, c in ipairs(cands) do
      if c.has[l.k] then
        types[c.type] = true
        for _, cl in ipairs(c.lines) do if cl.k == l.k then best = math.max(best or 0, cl.v[#cl.v] or 0) end end
      end
    end
    if not next(types) then
      local with, most
      for _, e in ipairs(mods) do
        local others, hit = {}, nil
        for _, ml in ipairs(e.m) do
          if meaning(ml) == l.k then hit = tops(ml) else others[#others+1] = ml end
        end
        if hit and (not most or (hit[#hit] or 0) > most) then most, with = hit[#hit] or 0, table.concat(others, " / ") end
      end
      if with then
        add("ILLEGAL", where, "'" .. l.text .. "' only rolls together with another line ('" .. with .. "') on this base, at most " .. most)
      else
        add("ILLEGAL", where, "no modifier on this base gives: " .. l.text)
      end
    elseif not solve({ l }, cands, limits, mult, true, lines) then
      add("ILLEGAL", where, "above the best roll: " .. l.text .. " (best single modifier " .. tostring(best) .. ")")
    else
      local t = (types.Prefix and types.Suffix) and "prefix or suffix" or (types.Prefix and "prefix" or "suffix")
      rest[#rest+1] = l; mix[#mix+1] = l.text .. " [" .. t .. "]"
    end
  end
  if #rest > 0 and not solve(rest, cands, limits, mult, true, lines) then
    add("ILLEGAL", where, "no legal mix of at most " .. limits.Prefix .. " prefixes and " .. limits.Suffix .. " suffixes: " .. table.concat(mix, "; "))
  end
end

local function checkImplicits(item, where, add, missing)
  local base = {}
  for line in tostring(item.base.implicit or ""):gmatch("[^\n]+") do
    local text = line:gsub("%b{}", "")
    if not text:find("^Grants Skill") then base[meaning(text)] = { v = tops(text), text = text } end
  end
  local seen = {}
  local mult = 1 + (item.catalystQuality or 0) / 100
  for _, ml in ipairs(item.implicitModLines) do
    local s = shown(ml)
    if not (ml.rune or ml.enchant or s:find("^Grants Skill")) then
      local k = meaning(s)
      local b = base[k]
      seen[k] = true
      if not item.corrupted then
        if not b then add("CHECK", where, "implicit the base does not have: " .. s)
        else
          for j, v in ipairs(tops(s)) do
            if math.abs(v) > math.abs(b.v[j] or v) * mult + 0.5 then add("ILLEGAL", where, "implicit above its range: " .. s .. " (base " .. b.text .. ")") end
          end
        end
      end
    end
  end
  for k, b in pairs(base) do
    if not seen[k] and not item.corrupted then missing[#missing+1] = where .. " " .. b.text end
  end
end

---------------------------------------------------------------- uniques
local function uniqueRaw(name)
  for _, list in pairs(data.uniques or {}) do
    for _, raw in ipairs(list) do
      if raw:match("^%s*([^\n]+)") == name then return raw end
    end
  end
end

-- item text and PoB's unique data differ in plurals ("Charm Slot" / "Charm Slots")
local function loose(line) return (norm(line):gsub("(%a%a%a)s%f[%A]", "%1")) end

local function checkUnique(item, where, raw, add)
  local known = {}
  for line in raw:gmatch("[^\n]+") do
    local s = line:gsub("%b{}", "")
    local k, v = loose(s), tops(s)
    local e = known[k] or {}
    for j, x in ipairs(v) do e[j] = math.max(e[j] or x, x) end
    known[k] = e
  end
  local mult = item.corrupted and 1.25 or 1
  for _, list in ipairs({ item.implicitModLines, item.explicitModLines }) do
    for _, ml in ipairs(list) do
      local s = shown(ml)
      if not (ml.rune or ml.enchant or s:find("^Allocates ")) then
        local e = known[loose(s)]
        if not e then
          add("CHECK", where, "PoB's entry for this unique has no such line: " .. s)
        else
          for j, v in ipairs(tops(s)) do
            if e[j] and math.abs(v) > math.abs(e[j]) * mult + 0.001 then add("ILLEGAL", where, "above the best roll: " .. s .. " (best " .. e[j] .. ")") end
          end
        end
      end
    end
  end
end

---------------------------------------------------------------- the audit
function P.audit(label, stageLevel)
  P.calc()
  local out = build.calcsTab.mainOutput
  local found = { ILLEGAL = {}, CHECK = {}, PRICE = {}, ASSUMED = {} }
  local function add(kind, where, msg) table.insert(found[kind], (where and ("[" .. where .. "] ") or "") .. msg) end
  local level = stageLevel or build.characterLevel
  local known = stageLevel ~= nil or not build.characterLevelAutoMode
  local spec = build.spec

  -- passive points
  local used, ascUsed, _, _, w1, w2, w3 = spec:CountAllocNodes()
  local normal = used - ((w1 + w2 + w3) - math.max(w1, w2, w3))
  local quest = 0
  for _, act in ipairs(build.acts) do if level >= act.level then quest = act.questPoints end end
  local max = level - 1 + quest + (out.ExtraPoints or 0)
  if not known then add("CHECK", nil, "character level is on Auto, so points and level requirements are unchecked: pass the stage's level")
  else
    local ever = level - 1 + build.maxWeaponSets + (out.ExtraPoints or 0)
    if normal > ever + 1 then add("ILLEGAL", nil, normal .. " passive points; level " .. level .. " can never have more than " .. ever)
    elseif normal > ever then add("CHECK", nil, normal .. " passive points; PoB's cap at level " .. level .. " is " .. ever .. ". Some real imports show one extra, but don't plan a build on it")
    elseif normal > max then add("CHECK", nil, normal .. " passive points; PoB expects " .. max .. " at level " .. level .. " (depends on quests done)") end
    if max - normal > 3 then add("CHECK", nil, (max - normal) .. " passive points unspent at level " .. level) end
  end
  if ascUsed > 8 then add("ILLEGAL", nil, ascUsed .. " ascendancy points; the limit is 8") end

  -- requirements
  for _, a in ipairs({ "Str", "Dex", "Int" }) do
    if (out["Req" .. a] or 0) > (out[a] or 0) then add("ILLEGAL", nil, a .. " " .. out[a] .. " of " .. out["Req" .. a] .. " required") end
  end
  if (out.SpiritUnreserved or 0) < 0 then add("ILLEGAL", nil, "spirit over-reserved by " .. -out.SpiritUnreserved) end
  local CI = false
  local unread = {}
  for _, n in pairs(spec.allocNodes) do
    if n.dn == "Chaos Inoculation" then CI = true end
    if (n.unknown or n.extra) and not n.ascendancyName then unread[#unread+1] = n.dn end
  end
  if #unread > 0 then add("CHECK", nil, "PoB does not read all of these passives, so work them out by hand: " .. table.concat(unread, ", ")) end
  if level >= 75 then
    local low = {}
    for _, t in ipairs({ "Fire", "Cold", "Lightning" }) do if (out[t .. "Resist"] or 0) < 75 then low[#low+1] = t .. " " .. out[t .. "Resist"] end end
    if not CI and (out.ChaosResist or 0) < 75 then low[#low+1] = "Chaos " .. out.ChaosResist end
    if #low > 0 then add("CHECK", nil, "resistance under 75: " .. table.concat(low, ", ")) end
  end

  -- equipped items and socketed jewels
  local worn = {}
  local set = build.itemsTab.activeItemSet
  for slot, v in pairs(set) do
    if type(v) == "table" and (v.selItemId or 0) > 0 and not slot:find("Flask") and not slot:find("Charm") and not slot:find("Swap") then
      local it = build.itemsTab.items[v.selItemId]
      if it and it.base then worn[#worn+1] = { slot = slot, it = it } end
    end
  end
  for nodeId, itemId in pairs(spec.jewels) do
    local it = itemId > 0 and spec.allocNodes[nodeId] and build.itemsTab.items[itemId]
    if it and it.base then worn[#worn+1] = { slot = "Jewel " .. it.name, it = it } end
  end
  table.sort(worn, function(a, b) return a.slot < b.slot end)

  local augments, limits, unique, jewels, missing = {}, {}, {}, {}, {}
  for _, w in ipairs(worn) do
    local it, where = w.it, w.slot
    local req = it.requirements and it.requirements.level or it.base.req and it.base.req.level or 0
    if known and req > level then add("ILLEGAL", where, "needs level " .. req .. ", build is " .. level) end

    local raw = (it.rarity == "UNIQUE" or it.rarity == "RELIC") and uniqueRaw(it.title or "") or nil
    if it.rarity == "RARE" or it.rarity == "MAGIC" then
      if it.type ~= "Jewel" then checkImplicits(it, where, add, missing) end
      checkAffixes(it, where, known and level or nil, add)
    elseif it.rarity == "UNIQUE" or it.rarity == "RELIC" then
      unique[#unique+1] = it.title
      if raw then checkUnique(it, where, raw, add) else add("CHECK", where, "PoB has no entry for this unique, so its lines are unverified") end
      if it.type == "Jewel" and it.limit then
        jewels[it.title] = (jewels[it.title] or 0) + 1
        if jewels[it.title] > it.limit then add("ILLEGAL", where, it.title .. " is limited to " .. it.limit) end
      end
    end

    -- sockets and what is in them
    local count = math.max(it.itemSocketCount or 0, it.runes and #it.runes or 0)
    if count > 0 then
      local tags = it.base.tags
      local normalMax = 0
      if it.base.weapon or tags.staff or tags.wand or tags.sceptre then
        normalMax = (tags.two_hand_weapon or tags.twohand or tags.staff) and 2 or 1
      elseif it.base.armour then normalMax = it.type == "Body Armour" and 2 or 1 end
      if raw then
        local s = raw:match("\nSockets: ([S ]+)")
        if s then normalMax = math.max(normalMax, select(2, s:gsub("S", ""))) end
      end
      if count > normalMax then add("CHECK", where, count .. " sockets, normally " .. normalMax .. ": needs corruption, an exceptional base or a special unique") end
    end
    for _, name in ipairs(it.runes or {}) do
      if name ~= "None" then
        local rune = data.itemMods.Runes[name]
        if not rune then
          local plain = name:gsub("%p", "")
          for real, r in pairs(data.itemMods.Runes) do
            if real:gsub("%p", "") == plain then
              add("CHECK", where, "rune name is misspelled, so PoB will not recognise it: write " .. real)
              rune, name = r, real
            end
          end
        end
        if not rune then
          add("ILLEGAL", where, "no such rune or core: " .. name)
        else
          local baseType, itemType = it:GetSocketedAugmentTypes()
          local entry = rune[itemType] or (baseType and rune[baseType])
          if not entry then
            add("CHECK", where, name .. " has no effect listed for this slot")
          else
            if entry.limit then
              augments[name] = (augments[name] or 0) + 1; limits[name] = entry.limit
            end
            if known and (entry.levelReq or 0) > level then add("ILLEGAL", where, name .. " needs level " .. entry.levelReq) end
          end
        end
      end
    end

    for _, list in ipairs({ it.implicitModLines, it.explicitModLines, it.runeModLines, it.enchantModLines }) do
      for _, ml in ipairs(list or {}) do
        local crafting = ml.line:find("^Can roll ") or ml.line:find("^Can have ") or ml.line:find("to Maximum Quality")
        if ml.extra and not ml.bonded and not crafting then add("CHECK", where, "PoB does not read this line, so it counts for nothing: " .. ml.line) end
      end
    end
  end
  if #missing > 0 then add("CHECK", nil, "items lack what their base always has, so PoB undercounts: " .. table.concat(missing, "; ")) end
  local priced = {}
  for name, n in pairs(augments) do
    if n > limits[name] then add("ILLEGAL", nil, name .. " used " .. n .. " times, limit " .. limits[name]) end
    priced[#priced+1] = name
  end
  local legacy = 0
  for name, n in pairs(augments) do if name:find("Legacy of") then legacy = legacy + n end end
  if legacy > 1 then add("CHECK", nil, "more than one Legacy rune; confirm the limit in game") end

  -- skills
  local lineage, lineageNames = {}, {}
  for _, group in ipairs(build.skillsTab.socketGroupList) do
    if group.enabled then
      local actives = group.displaySkillList or {}
      local supports = 0
      for _, gem in ipairs(group.gemList) do
        local e = effect(gem)
        if e and gem.enabled then
          local name = gem.nameSpec or e.name
          if e.support then
            supports = supports + 1
            local applied = false
            for _, as in ipairs(actives) do
              for _, eff in ipairs(as.effectList or {}) do if eff.grantedEffect == e then applied = true end end
            end
            if not applied then add("CHECK", nil, "support " .. name .. " does nothing for " .. (actives[1] and actives[1].activeEffect.grantedEffect.name or "its group")) end
            if e.isLineage or (gem.gemData and gem.gemData.tags and gem.gemData.tags.lineage) then
              lineage[name] = (lineage[name] or 0) + 1
              if lineage[name] == 1 then lineageNames[#lineageNames+1] = name end
            end
          end
          local lv = e.levels and e.levels[gem.level]
          if not group.source and known and lv and (lv.levelRequirement or 0) > level then
            add("ILLEGAL", nil, name .. " level " .. gem.level .. " needs character level " .. lv.levelRequirement)
          end
        end
      end
      if supports > 5 then add("ILLEGAL", nil, supports .. " supports on one skill; the limit is 5") end
      for _, as in ipairs(actives) do
        if as.skillFlags and as.skillFlags.disable then
          add("CHECK", nil, as.activeEffect.grantedEffect.name .. " cannot be used: " .. (as.disableReason or "disabled"))
        end
      end
    end
  end
  for _, name in ipairs(lineageNames) do
    if lineage[name] > 1 then add("ILLEGAL", nil, "lineage support " .. name .. " used " .. lineage[name] .. " times") end
    priced[#priced+1] = name
  end

  -- damage bonuses for an element the main skill does not deal
  local hit = out.MainHand or out
  local total, by = 0, {}
  for _, t in ipairs(ELEMENTS) do by[t] = hit[t .. "HitAverage"] or 0; total = total + by[t] end
  if total > 0 then
    local elemental = by.Fire + by.Cold + by.Lightning > 0.05 * total
    local wasted = {}
    local function scan(text, source)
      local s = text:lower()
      if s:find("taken") or s:find("resistance") then return end
      for _, t in ipairs({ "Lightning", "Cold", "Fire", "Chaos" }) do
        local l = t:lower()
        if by[t] <= 0.05 * total and (s:find("increased " .. l .. " damage") or s:find("level of all " .. l)) then
          wasted[t] = wasted[t] or {}; wasted[t][source] = true
        end
      end
      if not elemental and s:find("increased elemental damage") then wasted.Elemental = wasted.Elemental or {}; wasted.Elemental[source] = true end
    end
    for _, n in pairs(spec.allocNodes) do for _, l in ipairs(n.sd or {}) do scan(l, n.dn) end end
    for _, w in ipairs(worn) do for _, ml in ipairs(w.it.explicitModLines) do scan(ml.line, w.slot) end end
    for t, sources in pairs(wasted) do
      local names = {}
      for s in pairs(sources) do names[#names+1] = s end
      table.sort(names)
      add("CHECK", nil, t .. " damage bonuses but the main skill deals none: " .. table.concat(names, ", "))
    end
  end

  -- what was set by hand
  local CT = build.configTab
  local CS = CT.configSets[CT.activeConfigSetId]
  for _, entry in ipairs(CS.customModsList or {}) do
    if entry.enabled ~= false then
      for line in tostring(entry.text or ""):gmatch("[^\n]+") do
        if line:match("%S") then add("ASSUMED", nil, "custom line: " .. (line:gsub("^%s+", ""))) end
      end
    end
  end
  local inputs = {}
  for k, v in pairs(CT.input) do
    if k ~= "customMods" and v ~= CT.defaultState[k] and v ~= false and v ~= "" then inputs[#inputs+1] = k .. "=" .. tostring(v) end
  end
  table.sort(inputs)
  if #inputs > 0 then add("ASSUMED", nil, "config: " .. table.concat(inputs, ", ")) end

  for _, n in ipairs(unique) do priced[#priced+1] = n end
  if #priced > 0 then table.sort(priced); add("PRICE", nil, table.concat(priced, ", ")) end

  P.out("AUDIT", label or "", "illegal " .. #found.ILLEGAL, "check " .. #found.CHECK)
  for _, kind in ipairs({ "ILLEGAL", "CHECK", "PRICE", "ASSUMED" }) do
    for _, msg in ipairs(found[kind]) do P.out("  " .. kind, msg) end
  end
  return found
end

end
