-- runs init.lua against the harness: the rows are where the plan says, the switch unlocks the game's data so
-- that the game's own checks answer "unlocked", locking again restores exactly what was there, and nothing throws
-- while the game has no catalog or lost a field
package.path = "tests/?.lua;" .. package.path
local H = require("harness")

local failures, checks = 0, 0
local function check(what, ok, detail)
  checks = checks + 1
  if not ok then
    failures = failures + 1
    print(("FAIL  %s%s"):format(what, detail and ("  (" .. detail .. ")") or ""))
  else
    print("ok    " .. what)
  end
end

-- the game's classes, as CS.<name> ---------------------------------------------------------------------------------
local function classes(world, opts)
  opts = opts or {}
  local cs = { GameInformation = { main = world }, SongSelector = {}, ChapterSelector = {}, SongSelectorItem = {},
    ChapterInfo = {} }
  cs.UnityEngine = { Object = { FindObjectOfType = function(class)
    if class == cs.ChapterSelector then return opts.selector end
    return nil
  end } }
  return cs
end

local function selector(cards)
  return { _chapterInfos = H.Array(cards), chapterPanel = { childCount = 0 } }
end

local function snapshot(world)
  local copy = { chapters = {}, songs = {} }
  for i = 0, #world.chapters - 1 do
    local c = world.chapters[i]
    copy.chapters[i] = { code = c.chapterCode, mode = c.unlockInfo and c.unlockInfo.unlockMode, songs = {} }
    for j = 0, c.songInfo.songs._size - 1 do
      local s = c.songInfo.songs._items[j]
      copy.chapters[i].songs[j] = { id = s.songsId, kind = s.unlockType, secret = s.secretType }
    end
  end
  for i, s in ipairs(world.songs) do
    copy.songs[i] = { id = s.songsId, kinds = {} }
    for j = 0, #s.levels - 1 do copy.songs[i].kinds[j] = s.unlockInfo[j] and s.unlockInfo[j].unlockType end
  end
  return copy
end

local function same(a, b)
  if #a.chapters ~= #b.chapters or #a.songs ~= #b.songs then return false end
  for i, c in ipairs(a.chapters) do
    local d = b.chapters[i]
    if c.code ~= d.code or c.mode ~= d.mode then return false end
    for j, s in pairs(c.songs) do
      if d.songs[j].kind ~= s.kind or d.songs[j].secret ~= s.secret then return false end
    end
  end
  for i, s in ipairs(a.songs) do
    for j, kind in pairs(s.kinds) do
      if b.songs[i].kinds[j] ~= kind then return false end
    end
  end
  return true
end

-- 1: the rows -----------------------------------------------------------------------------------------------------
do
  local world = H.World()
  local mod = H.Load("init.lua", { cs = classes(world, { selector = selector({}) }) })
  local settings = {}
  for _, s in ipairs(mod.settings) do settings[s.label] = s end
  local switch = settings["Unlock everything"]
  check("a setting names the switch", switch ~= nil)
  check("the switch is off at first", switch and switch.default == false)
  check("the switch is a toggle", switch and switch.options[1] == nil)
  check("the switch is in the Unlock tab", switch and switch.options.tab == "Unlock")
  local names = {}
  for _, b in ipairs(mod.buttons) do names[#names + 1] = b.label end
  check("a button unlocks", names[1] == "Unlock every chart and chapter", names[1])
  check("a red button locks again", names[2] == "Lock everything again")
  check("the lock button is only shown once something changed", mod.buttons[2].options.shown() == false)
end

-- 2: nothing changes while the switch is off -----------------------------------------------------------------------
do
  local world = H.World()
  local before = snapshot(world)
  local mod = H.Load("init.lua", { cs = classes(world, { selector = selector({}) }) })
  mod.event("load")
  mod.call("SongSelector", "Start", {})
  mod.call("ChapterSelector", "Start", selector({}))
  check("a screen start leaves the game alone while off", same(before, snapshot(world)))
end

-- 3: on, the game's own checks answer unlocked -----------------------------------------------------------------------
local world = H.World()
local before = snapshot(world)
local mod = H.Load("init.lua", { cs = classes(world, { selector = selector({}) }) })

mod.setting("Unlock everything", true)
mod.call("SongSelector", "Start", {})

do
  local all, why = true
  for _, s in ipairs(world.songs) do
    local kind, charts = H.CheckSongUnlock(world, s.songsId)
    for i = 0, #s.levels - 1 do
      -- a slot the song doesn't fill has no chart to unlock, and must stay locked, or it shows as an "AT 0"
      local real = (s.difficulty[i] or 0) > 0
      local want = real or nil
      if kind ~= -1 or (want and not charts[i]) or (not real and charts[i]) then
        all = false
        why = ("%s level %d (real %s): kind %s, chart %s"):format(s.songsId, i, tostring(real), tostring(kind),
          tostring(charts[i]))
      end
    end
  end
  check("every real chart of every song answers unlocked, and no placeholder does", all, why)

  local items = true
  for _, s in ipairs(world.songs) do
    items = items and H.Item(world, s.songsId)["<Unlocked>k__BackingField"]
  end
  check("every song list item is Unlocked", items)

  -- the regression: a song without an AT shows three levels, not four with an empty one
  local noAt = H.Item(world, "Cipher:/2&//<|0.0")
  check("a song without an AT keeps three levels", noAt["<PlayableLevelCount>k__BackingField"] == 3,
    tostring(noAt["<PlayableLevelCount>k__BackingField"]))
  check("and its level bar is the three level one", noAt["<SelectorTargetWidth>k__BackingField"] == 115,
    tostring(noAt["<SelectorTargetWidth>k__BackingField"]))
  local at = H.Item(world, "Glaciaxion.SunsetRay.0")
  check("a song with an AT keeps four", at["<PlayableLevelCount>k__BackingField"] == 4)
  check("and its level bar is the four level one", at["<SelectorTargetWidth>k__BackingField"] == 100)

  local chapters = true
  for i = 0, #world.chapters - 1 do
    local c = world.chapters[i]
    chapters = chapters and c.unlockInfo.unlockMode == 0
    for j = 0, c.songInfo.songs._size - 1 do
      local s = c.songInfo.songs._items[j]
      chapters = chapters and s.unlockType == -1 and s.secretType == 0
    end
  end
  check("every chapter and chapter song answers unlocked", chapters)
end

-- 4: the chapter screen's cards are drawn unlocked -----------------------------------------------------------------
do
  local cards, hidden = {}, 0
  for i = 1, 3 do
    cards[i] = { chapterCode = "C" .. i, unlockInfo = { unlockMode = 1 },
      locked = { SetActive = function(_, on) if not on then hidden = hidden + 1 end end }, play = {}, open = {} }
  end
  local screen = selector(cards)
  local world2 = H.World()
  local cs = classes(world2, { selector = screen })
  local mod2 = H.Load("init.lua", { cs = cs })
  mod2.setting("Unlock everything", true)
  mod2.call("ChapterSelector", "Start", screen)
  local unlocked = true
  for _, card in ipairs(cards) do unlocked = unlocked and card.unlockInfo.unlockMode == 0 end
  check("the screen's cards are unlocked", unlocked)
  -- Start hides them before and after: the screen is drawn once, so the last one is what shows
  check("the screen's cards are shown", hidden >= 3 and hidden % 2 == 0, "hidden " .. hidden)

  -- a chapter screen redrawn after a song gets them again
  hidden = 0
  for _, card in ipairs(cards) do card.unlockInfo.unlockMode = 1 end
  mod2.event("scene", "ChapterSelector")
  mod2.afters()
  check("a redrawn chapter screen is put right again", hidden == 3, "hidden " .. hidden)
end

-- 5: locking again restores the game's own values ------------------------------------------------------------------
mod.setting("Unlock everything", false)
check("locking again restores the game's own values", same(before, snapshot(world)))

-- 6: a second unlock changes nothing more -------------------------------------------------------------------------
do
  mod.setting("Unlock everything", true)
  local once = snapshot(world)
  mod.call("SongSelector", "Start", {})
  mod.event("scene", "SongSelector")
  mod.setting("Unlock everything", true)
  check("unlocking twice changes nothing more", same(once, snapshot(world)))
end

-- 7: the button unlocks too, and the switch is what the app saved -------------------------------------------------
do
  local world7 = H.World()
  local mod7 = H.Load("init.lua", { cs = classes(world7, { selector = selector({}) }) })
  mod7.buttons[1].fn()
  local item = H.Item(world7, world7.songs[2].songsId)
  check("the unlock button unlocks", item["<Unlocked>k__BackingField"] == true)
  check("a toast says what it did", #H.toasts > 0 and H.toasts[#H.toasts]:find("Unlocked", 1, true) ~= nil,
    H.toasts[#H.toasts])
end

-- 8: before the game's catalog exists nothing throws ---------------------------------------------------------------
do
  H.timers = {}
  local mod = H.Load("init.lua", {
    cs = { UnityEngine = { Object = { FindObjectOfType = function() return nil end } }, GameInformation = { main = nil },
      SongSelector = {}, ChapterSelector = {}, SongSelectorItem = {}, ChapterInfo = {} },
  })
  local ok = pcall(function()
    mod.setting("Unlock everything", true)
    mod.event("load")
    mod.call("SongSelector", "Start", {})
    mod.ticks()
    mod.ticks()
  end)
  check("a missing catalog doesn't throw", ok)
  check("it waits for the catalog", #H.timers == 1, #H.timers .. " timers")
end

-- 9: a game missing a field doesn't throw -------------------------------------------------------------------------
do
  local world3 = H.World()
  world3.chapters[0].unlockInfo = nil
  world3.chapters[1].songInfo = nil
  world3.songs[1].unlockInfo = nil
  local mod3 = H.Load("init.lua", { cs = classes(world3, { selector = selector({}) }) })
  local ok = pcall(function()
    mod3.setting("Unlock everything", true)
    mod3.call("SongSelector", "Start", {})
    mod3.setting("Unlock everything", false)
  end)
  check("missing fields don't throw", ok)
end

-- 10: nothing of the game's is written ----------------------------------------------------------------------------
do
  local world4 = H.World()
  local mod4 = H.Load("init.lua", { cs = classes(world4, { selector = selector({}) }) })
  mod4.setting("Unlock everything", true)
  mod4.call("SongSelector", "Start", {})
  check("no save, no record, no file", #mod4.writes == 0, #mod4.writes .. " writes")
end

-- 11: keys are answered for songs only ----------------------------------------------------------------------------
do
  local world5 = H.World()
  local mod5 = H.Load("init.lua", { cs = classes(world5, { selector = selector({}) }) })
  mod5.call("SongSelector", "Start", {})
  local locked = mod5.call("GameInformation", "GetRemainingUnlockTimes", world5, "a key", 0)
  check("a key is left alone while off", locked == nil, tostring(locked))
  mod5.setting("Unlock everything", true)
  local song = mod5.call("GameInformation", "GetRemainingUnlockTimes", world5, "a key", 0)
  local avatar = mod5.call("GameInformation", "GetRemainingUnlockTimes", world5, "an avatar", 3)
  check("a song's key has none left once unlocked", song == 0, tostring(song))
  check("an avatar's key is left alone", avatar == nil, tostring(avatar))
end

-- 12: the mod leaves the level count to the game, which counts only the charts a song really has ------------------
do
  local world6 = H.World()
  local mod6 = H.Load("init.lua", { cs = classes(world6, { selector = selector({}) }) })
  mod6.setting("Unlock everything", true)

  -- the game made a three level item for a song without an AT: the mod must not stretch it to four, which is what
  -- showed an "AT 0" (difficulty 0, no charter) as a playable chart
  local item = { ["<Unlocked>k__BackingField"] = false, ["<PlayableLevelCount>k__BackingField"] = 3,
    ["<SelectorTargetWidth>k__BackingField"] = 115 }
  local info = world6.songs[2] -- Cipher:/2&//<|0.0, three charts
  mod6.call("SongSelectorItem", ".ctor", item, info, -1, "", {})
  check("a song's item keeps the level count the game gave it", item["<PlayableLevelCount>k__BackingField"] == 3,
    tostring(item["<PlayableLevelCount>k__BackingField"]))
  check("its level bar is left as the game set it", item["<SelectorTargetWidth>k__BackingField"] == 115,
    tostring(item["<SelectorTargetWidth>k__BackingField"]))
  check("its item is unlocked", item["<Unlocked>k__BackingField"] == true)

  -- a custom chapter's song is left to its own chapter
  local custom = { songsId = "my.chapter.song.0", levels = H.Array({ "EZ" }), unlockInfo = H.Array({ { unlockType = 0 } }) }
  local mine = { ["<Unlocked>k__BackingField"] = false, ["<PlayableLevelCount>k__BackingField"] = 1 }
  local mod7 = H.Load("init.lua", { cs = classes(world6, { selector = selector({}) }),
    custom = { ["my.chapter.song.0"] = true } })
  mod7.setting("Unlock everything", true)
  mod7.call("SongSelectorItem", ".ctor", mine, custom, -1, "", {})
  check("a custom song's item is left alone", mine["<PlayableLevelCount>k__BackingField"] == 1)
end

-- 13: a game update that moved a hooked method still loads, unlocks what it can, and says what is missing ---------
do
  local world8 = H.World()
  local before8 = snapshot(world8)
  local loaded, mod8 = pcall(H.Load, "init.lua", {
    cs = classes(world8, { selector = selector({}) }),
    moved = { GetRemainingUnlockTimes = true, LoadSongSelector = true },
  })
  check("a moved method doesn't keep the mod from loading", loaded, tostring(mod8))

  if loaded then
    mod8.setting("Unlock everything", true)
    mod8.call("SongSelector", "Start", {})
    local charts = true
    for _, s in ipairs(world8.songs) do
      for i = 0, #s.levels - 1 do
        -- the charts it really has are unlocked, the slots it doesn't fill are left locked
        local want = (s.difficulty[i] or 0) > 0
        if want then charts = charts and s.unlockInfo[i].unlockType == -1 end
      end
    end
    check("the hooks it could make still unlock", charts)
    check("it counts the hooks it lost", mod8.links[1] and mod8.links[1].options.shown() == true)
    check("and says how many", mod8.links[1].label() == "2 hooks of this mod are missing on this game",
      mod8.links[1].label())
    -- the ones that did load still run, and locking again still restores everything
    mod8.setting("Unlock everything", false)
    check("locking again still restores the game's own values", same(before8, snapshot(world8)))
  end
end

-- 14: a placeholder level is never unlocked, however the game hands its difficulty out -------------------------
do
  local function unlocksFor(song, world)
    local mod = H.Load("init.lua", { cs = classes(world, { selector = selector({}) }) })
    mod.setting("Unlock everything", true)
    mod.call("SongSelector", "Start", {})
    local kinds = {}
    for i = 0, 3 do kinds[i] = song.unlockInfo[i] and song.unlockInfo[i].unlockType end
    return kinds
  end
  local world9 = H.World()
  local song = world9.songs[2] -- three charts, a placeholder fourth
  local kinds = unlocksFor(song, world9)
  check("a real chart is unlocked", kinds[0] == -1 and kinds[1] == -1 and kinds[2] == -1)
  check("a placeholder chart is left as the game had it", kinds[3] ~= -1, tostring(kinds[3]))

  -- the difficulty array missing: the empty charter is the second mark of a placeholder
  do
    local w = H.World()
    w.songs[2].difficulty = nil
    local k = unlocksFor(w.songs[2], w)
    check("without a difficulty array, an empty charter still marks a placeholder", k[3] ~= -1, tostring(k[3]))
  end

  -- neither array there: the slots are taken at face value, which unlocks everything
  do
    local w = H.World()
    w.songs[2].difficulty, w.songs[2].charter = nil, nil
    local k = unlocksFor(w.songs[2], w)
    check("with neither array, the slots are taken at face value", k[3] == -1, tostring(k[3]))
  end

  -- a difficulty the game hands over as something that isn't a plain Lua number but still reads as one
  do
    local w = H.World()
    local real = w.songs[2].difficulty
    w.songs[2].charter = nil -- so the difficulty is the only thing that can tell the slots apart
    w.songs[2].difficulty = setmetatable({}, {
      __index = function(_, i)
        if i == 3 then return setmetatable({}, { __add = function() return 0 end }) end
        return real[i]
      end,
    })
    local k = unlocksFor(w.songs[2], w)
    check("a difficulty that reads as 0 is a placeholder", k[3] ~= -1, tostring(k[3]))
    check("and the real ones beside it are still unlocked", k[0] == -1 and k[2] == -1, tostring(k[0]))
  end
end

-- 15: the ninth chapter and the story flags it is read from ----------------------------------------------------------
do
  local world10 = H.World()
  local save = H.Save({ chapter8Passed = false, Chapter9Phase2Passed = false, Chapter9Phase2Step = 2,
    GameCompleted = "3.9", ChallengeModeRank = 3, Chapter9SecretPassword = "poyidomejiu1", C9HappyEndingUnlocked = false })
  local cs = classes(world10, { selector = selector({}) })
  cs.SaveManagement = save.class
  local mod10 = H.Load("init.lua", { cs = cs, original = save.class })

  local function load(key, default) return mod10.call("SaveManagement", "LoadBool", key, default) end
  local function loadInt(key, default) return mod10.call("SaveManagement", "LoadInt", key, default) end
  local function loadStr(key, default) return mod10.call("SaveManagement", "LoadString", key, default) end
  local function saveIt(name, key, value) return mod10.call("SaveManagement", name, key, value) end

  check("the switch is off at first, and the save answers for itself",
    load("Chapter9Phase2Passed", false) == false and loadStr("GameCompleted", "") == "3.9")

  mod10.setting("Unlock everything", true)

  check("the second phase of chapter 9 answers passed", load("Chapter9Phase2Passed", false) == true)
  check("the step it saves answers its last one", loadInt("Chapter9Phase2Step", 0) == 4)
  check("the main story answers the version the game calls finished", loadStr("GameCompleted", "") == "4.0")
  check("chapter 8 answers passed, so All Song's list keeps its songs", load("chapter8Passed", false) == true)
  check("every song of the ninth chapter answers unlocked", load("C9HappyEndingUnlocked", false) == true
    and load("C9DesultorySignalsUnlocked", false) == true and load("C9AboutTheUniverseUnlocked", false) == true)

  -- the keys this mod has no business answering
  check("the secret password is left as the save has it",
    loadStr("Chapter9SecretPassword", "") == "poyidomejiu1", loadStr("Chapter9SecretPassword", ""))
  check("the challenge rank is left as the save has it", loadInt("ChallengeModeRank", 0) == 3)
  check("a key it doesn't know is left as the save has it", load("someOtherFlag", true) == true)

  -- what the game saves is dropped for those keys, and only those: a save module that writes back what it read must
  -- never put these answers on the disk
  local wrote = save.writes
  local dropped = saveIt("SaveBool", "Chapter9Phase2Passed", false)
  local alsoDropped = saveIt("SaveString", "GameCompleted", "3.9")
  check("a save of one of them doesn't reach the save", save.writes == wrote and dropped == nil and alsoDropped == nil)
  saveIt("SaveBool", "C9HappyEndingUnlocked", false)
  check("nor any of the others", save.writes == wrote and save.values.C9HappyEndingUnlocked == false)
  saveIt("SaveInt", "ChallengeModeRank", 7)
  check("a save of another key still writes", save.values.ChallengeModeRank == 7 and save.writes == wrote + 1)

  -- locking again hands the game's own values back
  mod10.setting("Unlock everything", false)
  check("locking again answers the save's own second phase", load("Chapter9Phase2Passed", false) == false)
  check("and its own step", loadInt("Chapter9Phase2Step", 0) == 2)
  check("and its own completion", loadStr("GameCompleted", "") == "3.9")
end

-- 16: the chapter 9 card is drawn from those flags, and gets no fake cover ------------------------------------------
do
  -- ChapterSelector.Start reads GameCompleted to decide whether the chapter 9 card wears the cover of its second
  -- phase, and Chapter9Phase2Passed to decide whether it keeps the card at all
  local world11 = H.World()
  local save = H.Save({ GameCompleted = "", Chapter9Phase2Passed = false, Chapter8Passed = false })
  local cards = { { chapterCode = "MainStory9", unlockInfo = { unlockMode = 3 } } }
  local screen = selector(cards)
  local cs = classes(world11, { selector = screen })
  cs.SaveManagement = save.class
  local mod11 = H.Load("init.lua", { cs = cs, original = save.class })
  mod11.setting("Unlock everything", true)
  mod11.call("ChapterSelector", "Start", screen)

  local function covered()
    -- the branch the game takes with the flags off: a fake cover, the second phase's
    local completed = mod11.call("SaveManagement", "LoadString", "GameCompleted", "")
    local passed = mod11.call("SaveManagement", "LoadBool", "Chapter9Phase2Passed", false)
    return not (completed == "4.0" and passed)
  end
  check("the ninth chapter's card is drawn finished, without a fake cover", covered() == false)
  check("and its own card rule is lifted with the rest", cards[1].unlockInfo.unlockMode == 0)
end

-- 17: a game without SaveManagement still unlocks the catalog --------------------------------------------------------
do
  local world12 = H.World()
  local before12 = snapshot(world12)
  local mod12 = H.Load("init.lua", { cs = classes(world12, { selector = selector({}) }) })
  mod12.setting("Unlock everything", true)
  mod12.call("SongSelector", "Start", {})
  check("a missing SaveManagement doesn't keep the catalogue from unlocking",
    world12.chapters[1].unlockInfo.unlockMode == 0 and world12.songs[1].unlockInfo[0].unlockType == -1)
  mod12.setting("Unlock everything", false)
  check("and locking again still restores the game's own values", same(before12, snapshot(world12)))
end

print(("\n%d checks, %d failed"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
