-- Phigros++ mod: unlocks every song, every difficulty and every chapter card of the game's own catalog, from the rows
-- of an "Unlock" tab in the settings. Nothing is written to the game's save: the game decides what is locked from data
-- it keeps in memory when it builds a screen, so this mod rewrites that data in place and remembers what it was, which
-- "Lock everything again" puts back.
--
-- what is rewritten, as the game's own code reads it (see notes/il2cpp-findings.md):
--   Chapter.unlockInfo.unlockMode          0 = always unlocked, 1..4 = a condition (a song at 880k, keys...)
--   ChapterInfo.unlockInfo.unlockMode      the same, on each card of the chapter screen
--   ChapterSongItem.unlockType             -1 = always unlocked, 0 = normal, 1 = bought, 2..4 = keys
--   ChapterSongItem.secretType             0 = always shown, 1..3 = shown once unlocked
--   SongsItem.unlockInfo[i].unlockType     one ChartUnlock per difficulty, -1 = always unlocked
-- and GameInformation.GetRemainingUnlockTimes, which the game asks for keys (0 left = unlocked).

local UE = CS.UnityEngine

local TAB = "Unlock"
local LABEL = "Unlock everything"
local ALWAYS, SHOWN = -1, 0 -- ChartUnlock.unlockType "always unlocked", secretType / unlockMode "no condition"

local enabled = setting(LABEL, false, { tab = TAB })

-- whether every hook this mod needs could be made. a game update that moves one of the methods they name leaves the
-- rest of the mod working: it unlocks what it can and says so, rather than failing to load at all
local missing = 0

local function hookMethod(class, name, params, callbacks)
  local ok = pcall(function() hook(class, name, params, callbacks) end)
  if not ok then
    missing = missing + 1
    print(("unlock-all: %s.%s moved in this version of the game"):format(tostring(class), name))
  end
  return ok
end

-- the game's objects ---------------------------------------------------------------------------------------------

-- a member of one of the game's objects, nil when this version of the game doesn't have it. a game update may move
-- things around, and a mod must never break a screen it has nothing to do with
local function get(object, name)
  if object == nil then return nil end
  local ok, value = pcall(function() return object[name] end)
  if ok then return value end
end

local function put(object, name, value)
  if object == nil then return false end
  return (pcall(function() object[name] = value end))
end

-- the GameInformation of the running app, nil before it is made
local function game()
  local ok, main = pcall(function() return CS.GameInformation.main end)
  return ok and main or nil
end

local function find(class)
  local ok, found = pcall(function() return UE.Object.FindObjectOfType(class) end)
  return ok and found or nil
end

-- the lists the game filled itself (a List<T> has _size and _items)
local function eachItem(list, fn)
  local size, items = get(list, "_size"), get(list, "_items")
  if not size or not items then return end
  for i = 0, size - 1 do
    local item = items[i]
    if item then fn(item, i) end
  end
end

-- the arrays the game made (indexed from 0, their length through #)
local function eachArray(array, fn)
  if array == nil then return end
  local ok, count = pcall(function() return #array end)
  if not ok then return end
  for i = 0, count - 1 do
    local item = array[i]
    if item then fn(item, i) end
  end
end

-- what the game had, by a key that outlives a reload (a game object doesn't). numbers only:
--   "chapter\0<code>"    the unlockMode of a chapter
--   "card\0<code>"       the unlockMode of one of its cards
--   "song\0<id>"         the unlockType of a chapter song
--   "secret\0<id>"       the secretType of a chapter song
--   "level\0<id>\0<i>"   the unlockType of the i-th chart of a song
local saved, changes = {}, 0

local function remember(key, value)
  if saved[key] == nil then
    saved[key] = value
    changes = changes + 1
  end
end

local function recall(object, key, name)
  if saved[key] ~= nil then put(object, name, saved[key]) end
end

-- a song of a chapter: always unlocked, always shown
local function applySong(item)
  local id = get(item, "songsId")
  if not id then return end
  local kind = get(item, "unlockType")
  if kind and kind ~= ALWAYS then
    remember("song\0" .. id, kind)
    put(item, "unlockType", ALWAYS)
  end
  local secret = get(item, "secretType")
  if secret and secret ~= SHOWN then
    remember("secret\0" .. id, secret)
    put(item, "secretType", SHOWN)
  end
end

local function applyChapter(chapter)
  local code, info = get(chapter, "chapterCode"), get(chapter, "unlockInfo")
  if code and info then
    local mode = get(info, "unlockMode")
    if mode and mode ~= SHOWN then
      remember("chapter\0" .. code, mode)
      put(info, "unlockMode", SHOWN)
    end
  end
  eachItem(get(get(chapter, "songInfo"), "songs"), applySong)
end

-- whether a song really has a chart at level i. its levels, difficulty and charter arrays are all four entries long
-- whether or not the song has four charts, and the slots it doesn't have are placeholders: difficulty 0 and an empty
-- charter. no chart of the game is difficulty 0 (that is where an "AT 0" comes from), so that is what tells them
-- apart. when neither array can be read, the slot is taken at face value
local function number(value)
  if type(value) == "number" then return value end
  local ok, n = pcall(function() return value + 0.0 end)
  return ok and n or nil
end

local function realLevel(song, i)
  local difficulties = get(song, "difficulty")
  if difficulties ~= nil then
    local ok, value = pcall(function() return difficulties[i] end)
    if ok and value ~= nil then
      local level = number(value)
      if level then return level > 0 end
    end
  end
  -- no difficulty to go by: an empty charter is the other mark of a slot a song doesn't fill
  local charters = get(song, "charter")
  if charters ~= nil then
    local ok, value = pcall(function() return charters[i] end)
    if ok and type(value) == "string" then return value ~= "" end
  end
  return true
end

-- a song of the catalog: each of its charts unlocked
local function applyCharts(song)
  local id = get(song, "songsId")
  if not id then return end
  eachArray(get(song, "unlockInfo"), function(unlock, i)
    -- a song's levels, difficulty and charter are arrays of four whether or not it has four charts: the ones it
    -- doesn't have are placeholders, difficulty 0, and the game keeps them out of the song list by leaving
    -- chartUnlocked false for them. unlocking one would add a level that isn't there, an "AT 0"
    if not realLevel(song, i) then return end
    local kind = get(unlock, "unlockType")
    if kind and kind ~= ALWAYS then
      remember(("level\0%s\0%d"):format(id, i), kind)
      put(unlock, "unlockType", ALWAYS)
    end
  end)
end

-- the cards of the chapter screen: _chapterInfos once the screen collected them, its panel's children before that
local function eachCard(selector, fn)
  eachArray(get(selector, "_chapterInfos"), fn)
  local panel = get(selector, "chapterPanel")
  if panel == nil then return end
  local ok, count = pcall(function() return panel.childCount end)
  if not ok then return end
  for i = 0, count - 1 do
    local got, card = pcall(function() return panel:GetChild(i):GetComponent(CS.ChapterInfo) end)
    if got and card then fn(card) end
  end
end

-- one card of the chapter screen: its own copy of the rules, which the screen reads before the chapter's
local function applyCard(card)
  local code, info = get(card, "chapterCode"), get(card, "unlockInfo")
  if not code or not info then return end
  local mode = get(info, "unlockMode")
  if mode and mode ~= SHOWN then
    remember("card\0" .. code, mode)
    put(info, "unlockMode", SHOWN)
  end
end

-- a card the screen drew locked stays locked until it draws it again, which it only does for the one it opens
local function showCards(selector)
  eachCard(selector, function(card)
    applyCard(card)
    local locked = get(card, "locked")
    if locked then pcall(function() locked:SetActive(false) end) end
    for _, name in ipairs({ "play", "open" }) do
      local button = get(card, name)
      if button then pcall(function() button.interactable = true end) end
    end
  end)
end

-- every chapter and song of the catalog, now. false while the game has no catalog to rewrite yet
local function eachWorld(fn)
  local main = game()
  if main == nil then return false end
  local chapters = get(main, "chapters")
  if chapters == nil then return false end
  eachArray(chapters, fn)
  eachItem(get(get(main, "song"), "AllSongsBypassLimited"), applyCharts)
  return true
end

-- the game's own values again ------------------------------------------------------------------------------------

local function restore()
  local main = game()
  if main ~= nil then
    eachArray(get(main, "chapters"), function(chapter)
      local code = get(chapter, "chapterCode")
      if code then recall(get(chapter, "unlockInfo"), "chapter\0" .. code, "unlockMode") end
      eachItem(get(get(chapter, "songInfo"), "songs"), function(item)
        local id = get(item, "songsId")
        if not id then return end
        recall(item, "song\0" .. id, "unlockType")
        recall(item, "secret\0" .. id, "secretType")
      end)
    end)
    eachItem(get(get(main, "song"), "AllSongsBypassLimited"), function(song)
      local id = get(song, "songsId")
      if not id then return end
      eachArray(get(song, "unlockInfo"), function(unlock, i)
        recall(unlock, ("level\0%s\0%d"):format(id, i), "unlockType")
      end)
    end)
  end
  local selector = find(CS.ChapterSelector)
  if selector then
    eachCard(selector, function(card)
      local code = get(card, "chapterCode")
      if code then recall(get(card, "unlockInfo"), "card\0" .. code, "unlockMode") end
    end)
  end
  saved, changes = {}, 0
end

-- what the rows say: the songs, charts and chapters this mod unlocked
local function counts()
  local songs, charts, chapters = 0, 0, 0
  for key in pairs(saved) do
    if key:sub(1, 6) == "level\0" then
      charts = charts + 1
    elseif key:sub(1, 5) == "song\0" then
      songs = songs + 1
    elseif key:sub(1, 5) == "card\0" then
      chapters = chapters + 1
    end
  end
  return songs, charts, chapters
end

-- applying --------------------------------------------------------------------------------------------------------

local retrying -- the timer waiting for the game to have a catalog

local function apply()
  if not enabled() then return end
  local worked, ready = pcall(eachWorld, applyChapter)
  if worked and ready then return end
  -- before the game built its catalog (a reload in a menu): try again in a moment, twenty times
  if retrying then return end
  local tries = 0
  retrying = every(0.5, function()
    tries = tries + 1
    local done, there = pcall(eachWorld, applyChapter)
    if tries >= 20 or (enabled() and done and there) then
      local stop = retrying
      retrying = nil
      stop()
    end
  end)
end

-- the game reads the rules when a screen starts, and the chapter screen draws its cards while it does: the rules are
-- set before, the cards once it is done
hookMethod(CS.SongSelector, "Start", { before = apply })
hookMethod(CS.ChapterSelector, "Start", {
  before = function(selector)
    apply()
    if enabled() then showCards(selector) end
  end,
  after = function(selector) if enabled() then showCards(selector) end end,
})
hookMethod(CS.ChapterSelector, "LoadSongSelector", {
  before = function(selector) if enabled() then showCards(selector) end end,
})

-- a song list item is drawn from the charts the game found unlocked: SongSelectorItem.ctor sets PlayableLevelCount and
-- SelectorTargetWidth itself, counting only real charts (4 with an AT, 3 without, 2 without an IN). it is left as the
-- game made it, so a song without an AT keeps its three levels. only the lock is lifted
hookMethod(CS.SongSelectorItem, ".ctor", 4, {
  after = function(item)
    if not enabled() then return end
    put(item, "<Unlocked>k__BackingField", true)
  end,
})

-- a key the player doesn't have holds a song back: none is left to find. collections and avatars (kinds 1 to 3) are
-- left as they are
hookMethod(CS.GameInformation, "GetRemainingUnlockTimes", {
  after = function(_, _, kind)
    if enabled() and kind == 0 then return 0 end
  end,
})

-- the story's own progress, answered while the switch is on ------------------------------------------------------
--
-- the ninth chapter is not one flag. the game asks its save several questions while it builds a screen, and each
-- answer draws a different card: GameCompleted "4.0" whether the chapter's card is in the list at all,
-- Chapter9Phase2Passed whether the card wears a fake cover, chapter8Passed whether "All Song" leaves chapter 8 out of
-- its list, and the C9...Unlocked keys whether its songs are there. Challenge Mode and All Song are not stored
-- chapters either: GameInformation.GetChapterWithCode makes them from AllSongsBypassLimitedAndOthers, keeping only the
-- songs whose CheckSongUnlock doesn't answer locked, so the flags below are what makes the two of them whole.
--
-- the same keys are never written back. GameProgressSaveModule saves what it loaded, so one write would put the
-- answers this mod gives onto the disk: skipping them is what keeps "no save is written" true.
local DONE_BOOL = {
  chapter8Passed = true,               -- "All Song" keeps chapter 8 out of its list until this is true
  Chapter9Phase2Passed = true,         -- a finished second phase: no fake cover, no locked selector
  C9BaselineChallengeReached = true,   -- its last step, reached
  -- what the ninth chapter's story unlocks as it goes
  C9ImplexroughUnlocked = true, C9AboutTheUniverseUnlocked = true, C9EvanescentUnlocked = true,
  C9ExoplanetaryMirageUnlocked = true, C9EntranceToTheChaosUnlocked = true, C9S6Unlocked = true,
  C9AmetrineUnlocked = true, C9PetrichorUnlocked = true, C9HateUnlocked = true,
  C9DesultorySignalsUnlocked = true, C9MessageUnlocked = true, C9HappyEndingUnlocked = true,
}
local DONE_INT = { Chapter9Phase2Step = 4 } -- Chapter9Phase2State.Step: 4 is BaselineChallenge, the last one
local DONE_STRING = { GameCompleted = "4.0" } -- the version the game compares against to call the main story over

-- a read answers the value above, a write to the same key is dropped
local READS = { LoadBool = DONE_BOOL, LoadInt = DONE_INT, LoadString = DONE_STRING }
local WRITES = { SaveBool = DONE_BOOL, SaveInt = DONE_INT, SaveString = DONE_STRING }

do
  local ok, class = pcall(function() return CS.SaveManagement end)
  if not ok or class == nil then
    print("unlock-all: this version of the game has no SaveManagement, so its progress is left as it is")
  else
    -- static methods, so a callback is handed the arguments and nothing else: the key first, the answer last
    for _, name in ipairs({ "LoadBool", "LoadInt", "LoadString" }) do
      local answers = READS[name]
      hookMethod(class, name, {
        after = function(key, _, _)
          if enabled() and answers[key] ~= nil then return answers[key] end
        end,
      })
    end
    for _, name in ipairs({ "SaveBool", "SaveInt", "SaveString" }) do
      local answers = WRITES[name]
      hookMethod(class, name, {
        skip = function(key) return enabled() and answers[key] ~= nil end,
      })
    end
  end
end

-- the catalog is made once, when GameInformation starts: a reload after that applies again
hookMethod(CS.GameInformation, "Awake", { after = apply })

on("load", apply)

on("scene", function(name)
  if not enabled() then return end
  apply()
  -- a chapter screen redraws its cards after a song, when their rules are the game's again
  if name == "ChapterSelector" then
    after(0, function()
      if not enabled() then return end
      local selector = find(CS.ChapterSelector)
      if selector then showCards(selector) end
    end)
  end
end)

on("setting", function(label, value)
  if label ~= LABEL then return end
  if not value then
    restore()
    return toast("Locked again: go back to the song list, or restart the game")
  end
  apply()
  local songs, charts, chapters = counts()
  toast(changes > 0 and ("Unlocked %d songs, %d charts and %d chapters"):format(songs, charts, chapters)
    or "Everything was already unlocked")
end)

-- the rows ---------------------------------------------------------------------------------------------------------

button(function()
  if not enabled() then
    return changes > 0 and "Locked again: turn the switch back on to unlock" or "Unlock every chart and chapter"
  end
  if changes == 0 then return "Everything is already unlocked" end
  return ("Unlocked: %d songs, %d charts, %d chapters"):format(counts())
end, function()
  if not enabled() then enabled(true) end
  apply()
  if changes == 0 then return toast("Everything was already unlocked") end
  toast(("Unlocked %d songs, %d charts and %d chapters"):format(counts()))
end, { tab = TAB })

button("Lock everything again", function()
  enabled(false)
  restore()
  toast("Locked again: go back to the song list, or restart the game")
end, { tab = TAB, danger = true, shown = function() return enabled() or changes > 0 end })

-- a game update moved one of the methods this mod hooks: what it couldn't take, and what still works
link(function() return ("%d hooks of this mod are missing on this game"):format(missing) end, function()
  phigrospp.ui.confirm({
    title = "Part of this mod can't run",
    message = ("This version of the game moved %d of the methods the mod hooks. Unlocking still rewrites the "
      .. "catalogue, but a screen the game fills from its own copy of the rules may show a lock. Check the mod's "
      .. "page for a release for this game version."):format(missing),
    yes = "OK", no = false,
  })
end, { tab = TAB, shown = function() return missing > 0 end })

row(150, function(area, font)
  local width = area.rect.m_Width
  -- a row is laid out from its bottom left corner, as update.lua's preview row is
  local text = phigrospp.ui.text(area, "unlock-all-note", font, { 0, 145 }, { width, 0 }, 24, 0, { 0, 1 })
  text.text = "Only what the game keeps in memory changes: no record, no RKS and no save is written. Chapter 9, " ..
    "Challenge Mode and All Song are answered while the switch is on, and the save is left as it is, so quitting the " ..
    "game or turning the switch off puts its own progress back."
  text.color, text.horizontalOverflow = { 1, 1, 1, 0.6 }, 0 -- UpperLeft, Wrap
end, { tab = TAB })
