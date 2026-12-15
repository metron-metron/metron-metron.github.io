-- ActionBarCopy: save every action slot on one client, put them back on another.
-- Action slots live on the server, so copying WTF files can't move them.
--   /abcopy save     store slots 1-180 in ActionBarCopyDB (per character)
--   /abcopy restore  place the stored slots (out of combat); empties slots that were empty
--   /abcopy status   what is stored

local MAX_SLOT = 180
local PREFIX = "|cff33ccffActionBarCopy|r: "
local function say(msg) print(PREFIX .. msg) end

local pickupSpell = (C_Spell and C_Spell.PickupSpell) or PickupSpell
local function spellName(id)
  if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
  return (GetSpellInfo(id))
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
  ActionBarCopyDB = { slots = slots, saved = date("%Y-%m-%d %H:%M"),
                      who = UnitName("player") .. "-" .. GetRealmName() }
  say(("saved %d slots."):format(n))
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

local function restore()
  if InCombatLockdown() then say("not in combat."); return end
  local db = ActionBarCopyDB
  if not (db and db.slots) then say("nothing saved for this character."); return end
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
  say(("placed %d, emptied %d, failed %d (saved %s from %s)."):format(
    placed, cleared, #failed, db.saved or "?", db.who or "?"))
  for _, f in ipairs(failed) do say("  failed: " .. f) end
  if next(db.pending) then say("items not in your bags go on their slot once you have them.") end
end

-- place items that failed for lack of a copy as soon as one is in the bags
local function placePending()
  local db = ActionBarCopyDB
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
f:SetScript("OnEvent", placePending)

SLASH_ACTIONBARCOPY1 = "/abcopy"
SlashCmdList.ACTIONBARCOPY = function(arg)
  arg = (arg or ""):lower():match("^%s*(%S*)")
  if arg == "save" then save()
  elseif arg == "restore" then restore()
  else
    local db = ActionBarCopyDB
    if db and db.slots then
      local n = 0
      for _ in pairs(db.slots) do n = n + 1 end
      say(("%d slots saved %s from %s. /abcopy save | restore"):format(n, db.saved or "?", db.who or "?"))
    else
      say("nothing saved. /abcopy save | restore")
    end
  end
end
