-- ActionBarCopy: save every action slot on one client, put them back on another.
-- Action slots live on the server, so copying WTF files can't move them.
-- With dual spec each spec has its own action slots, so everything is kept per spec.
--   /abcopy save     store slots 1-180 of the active spec in ActionBarCopyDB (per character)
--   /abcopy restore  place the active spec's stored slots (out of combat); empties slots that were empty
--   /abcopy status   what is stored

local MAX_SLOT = 180
local PREFIX = "|cff33ccffActionBarCopy|r: "
local function say(msg) print(PREFIX .. msg) end

local pickupSpell = (C_Spell and C_Spell.PickupSpell) or PickupSpell
local function spellName(id)
  if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
  return (GetSpellInfo(id))
end

-- 1 or 2: which spec (talent group) is active
local function activeSpec()
  local g = (GetActiveTalentGroup and GetActiveTalentGroup())
    or (C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup and C_SpecializationInfo.GetActiveSpecGroup())
  return tonumber(g) or 1
end
local function specCount()
  return tonumber(GetNumTalentGroups and GetNumTalentGroups()) or 1
end

-- ActionBarCopyDB = { specs = { [1] = { slots, saved, who, pending }, [2] = {...} } }
-- 1.0 stored one set at the top level (slots, saved, who, pending) without saying which spec.
local function getDB()
  ActionBarCopyDB = ActionBarCopyDB or {}
  local db = ActionBarCopyDB
  db.specs = db.specs or {}
  return db
end
local function legacy(db)
  if db.slots then return { slots = db.slots, saved = db.saved, who = db.who, pending = db.pending, legacy = true } end
end

local function macroCount()
  local a, c = GetNumMacros()
  return a, c
end

-- find a macro by name, preferring one whose body also matches
local function findMacro(name, body)
  local acct, char = macroCount()
  local byName
  local function check(i)
    local n, _, b = GetMacroInfo(i)
    if n == name then
      if b == body then return true end
      byName = byName or i
    end
  end
  for i = 1, acct do if check(i) then return i end end
  local base = MAX_ACCOUNT_MACROS or 120
  for i = base + 1, base + char do if check(i) then return i end end
  return byName
end

local function save()
  local slots, n = {}, 0
  for s = 1, MAX_SLOT do
    local t, id, sub = GetActionInfo(s)
    if t then
      local e = { type = t, id = id, sub = sub }
      if t == "macro" then
        e.name, _, e.body = GetMacroInfo(id)
      elseif t == "spell" then
        e.name = spellName(id)
      elseif t == "item" then
        e.name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id) or nil
      end
      slots[s] = e
      n = n + 1
    end
  end
  local db, spec = getDB(), activeSpec()
  db.specs[spec] = { slots = slots, saved = date("%Y-%m-%d %H:%M"),
                     who = UnitName("player") .. "-" .. GetRealmName() }
  db.slots, db.saved, db.who, db.pending = nil, nil, nil, nil   -- drop the 1.0 set
  say(("saved %d slots for spec %d."):format(n, spec))
  if specCount() > 1 then
    local other = spec == 1 and 2 or 1
    if not db.specs[other] then
      say(("spec %d isn't saved yet: switch to it and /abcopy save again."):format(other))
    end
  end
end

local function pickup(e)
  if e.type == "spell" then
    pickupSpell(e.id)
    if not GetCursorInfo() and e.name then pickupSpell(e.name) end
  elseif e.type == "macro" then
    local i = findMacro(e.name, e.body)
    if i then PickupMacro(i) end
  elseif e.type == "item" then
    PickupItem(e.id)
  end
  return GetCursorInfo() ~= nil
end

local function restore(useOld)
  if InCombatLockdown() then say("not in combat."); return end
  local all, spec = getDB(), activeSpec()
  local db = all.specs[spec]
  if not db then
    db = legacy(all)
    if db and specCount() > 1 and not useOld then
      say("the saved set is from version 1.0, which didn't note the spec; it may be your other spec's bars.")
      say(("type /abcopy restore old to put it on spec %d anyway, or save both specs again on the other client."):format(spec))
      return
    end
    if db then
      all.specs[spec] = db; all.slots, all.saved, all.who, all.pending = nil, nil, nil, nil
      say(("using the version 1.0 set for spec %d."):format(spec))
    end
  end
  if not (db and db.slots) then
    say(("nothing saved for spec %d. On the other client: switch to that spec, /abcopy save, log out, copy the file again."):format(spec))
    return
  end
  db.legacy = nil
  ClearCursor()
  local placed, cleared, failed = 0, 0, {}
  db.pending = {}
  for s = 1, MAX_SLOT do
    local e = db.slots[s]
    if e then
      if pickup(e) then
        PlaceAction(s)
        ClearCursor()
        placed = placed + 1
      else
        ClearCursor()
        if e.type == "item" then db.pending[s] = e.id end
        failed[#failed + 1] = ("%d %s %s"):format(s, e.type, tostring(e.name or e.id))
      end
    elseif GetActionInfo(s) then
      PickupAction(s)
      ClearCursor()
      cleared = cleared + 1
    end
  end
  say(("spec %d: placed %d, emptied %d, failed %d (saved %s from %s)."):format(
    spec, placed, cleared, #failed, db.saved or "?", db.who or "?"))
  for _, f in ipairs(failed) do say("  failed: " .. f) end
  if next(db.pending) then say("items not in your bags go on their slot once you have them.") end
end

-- place items that failed for lack of a copy as soon as one is in the bags
local function placePending()
  local all = ActionBarCopyDB
  local db = all and all.specs and all.specs[activeSpec()]
  if not (db and db.pending) or InCombatLockdown() or GetCursorInfo() then return end
  for s, id in pairs(db.pending) do
    if GetActionInfo(s) then
      db.pending[s] = nil                      -- slot was filled by hand meanwhile
    elseif (C_Item and C_Item.GetItemCount or GetItemCount)(id) > 0 then
      PickupItem(id)
      if GetCursorInfo() then PlaceAction(s) end
      ClearCursor()
      if GetActionInfo(s) then
        db.pending[s] = nil
        local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
        say(("placed %s in slot %d."):format(name or ("item " .. id), s))
      end
    end
  end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("BAG_UPDATE_DELAYED")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED")
f:SetScript("OnEvent", placePending)

SLASH_ACTIONBARCOPY1 = "/abcopy"
SlashCmdList.ACTIONBARCOPY = function(arg)
  local cmd, rest = (arg or ""):lower():match("^%s*(%S*)%s*(%S*)")
  arg = cmd
  if arg == "save" then save()
  elseif arg == "restore" then restore(rest == "old")
  else
    local all = ActionBarCopyDB or {}
    local any = false
    for spec = 1, math.max(2, specCount()) do
      local db = (all.specs and all.specs[spec])
      if db and db.slots then
        local n = 0
        for _ in pairs(db.slots) do n = n + 1 end
        say(("spec %d: %d slots saved %s from %s."):format(spec, n, db.saved or "?", db.who or "?"))
        any = true
      end
    end
    if all.slots then
      local n = 0
      for _ in pairs(all.slots) do n = n + 1 end
      say(("%d slots saved %s from %s, spec unknown (older version)."):format(n, all.saved or "?", all.who or "?"))
      any = true
    end
    say((any and "active spec: %d. " or "nothing saved. active spec: %d. "):format(activeSpec()) .. "/abcopy save | restore")
  end
end
