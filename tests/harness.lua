-- a stand-in for Phigros++ and the game, to run unlock-all.lua outside of the app: the classes it reaches and the
-- parts of the game's own logic its result depends on (see notes/il2cpp-findings.md), nothing else

local M = {}

-- a C# array as Phigros++ hands one out: indexed from 0, its length through #
local function Array(items)
  local stored = {}
  for i, item in ipairs(items) do stored[i - 1] = item end
  return setmetatable(stored, { __len = function() return #items end })
end

-- a List<T> as the game filled it: _size and _items, indexed from 0
local function List(items)
  local stored = {}
  for i, item in ipairs(items) do stored[i - 1] = item end
  return { _size = #items, _items = stored }
end

M.Array, M.List = Array, List

local ALWAYS, SHOWN = -1, 0

local function ChartUnlock(kind) return { unlockType = kind, unlockInfo = {} } end
local function ChapterSongItem(id, kind, secret) return { songsId = id, unlockType = kind, secretType = secret } end

-- the game's data ------------------------------------------------------------------------------------------------

function M.World()
  local songs = {}
  -- a song as the game holds it: levels, difficulty and charter are four entries long, and a chart the song doesn't
  -- have is a placeholder with difficulty 0 and an empty charter
  local defs = {
    { "Glaciaxion.SunsetRay.0", { ALWAYS, ALWAYS, ALWAYS, ALWAYS }, { 8, 12, 15, 16 } },
    { "Cipher:/2&//<|0.0", { 0, 0, 0 }, { 6, 11, 14 } },                -- EZ, HD, IN, no AT
    { "Introduction.0", { ALWAYS }, { 1 } },                            -- one level only
    { "Chapter8.TheChariotREVIIVAL.0", { 0, 0, 0, 0 }, { 9, 13, 15, 16 } },
    { "C9AboutTheUniverse.0", { 2, 2, 0 }, { 11, 14, 16 } },            -- no AT, keyed
    { "Lyrith.-Journey-.0", { ALWAYS, ALWAYS, 1, ALWAYS }, { 7, 12, 15, 16 } },
  }
  local LEVELS = { "EZ", "HD", "IN", "AT" }
  for _, d in ipairs(defs) do
    local unlocks, levels, difficulties, charters = {}, {}, {}, {}
    for i, kind in ipairs(d[2]) do
      unlocks[i] = ChartUnlock(kind)
      levels[i] = LEVELS[i]
      difficulties[i] = d[3][i]
      charters[i] = d[3][i] and "charter" or ""
    end
    -- the slots the song doesn't fill: still four entries, difficulty 0, no charter
    for i = #d[2] + 1, 4 do
      unlocks[i] = ChartUnlock(0)
      levels[i] = LEVELS[i]
      difficulties[i] = 0
      charters[i] = ""
    end
    songs[#songs + 1] = { songsId = d[1], levels = Array(levels), difficulty = Array(difficulties),
      charter = Array(charters), unlockInfo = Array(unlocks) }
  end
  local chapters = Array({
    { chapterCode = "MainStory1", unlockInfo = { unlockMode = SHOWN },
      songInfo = { songs = List({ ChapterSongItem("Glaciaxion.SunsetRay.0", ALWAYS, SHOWN) }) } },
    { chapterCode = "MainStory8", unlockInfo = { unlockMode = 1 },
      songInfo = { songs = List({ ChapterSongItem("Chapter8.TheChariotREVIIVAL.0", 0, 1) }) } },
    { chapterCode = "Chapter9", unlockInfo = { unlockMode = 3 },
      songInfo = { songs = List({ ChapterSongItem("C9AboutTheUniverse.0", 2, 2) }) } },
    { chapterCode = "Legacy", unlockInfo = { unlockMode = 2 },
      songInfo = { songs = List({ ChapterSongItem("Lyrith.-Journey-.0", 1, SHOWN) }) } },
  })
  return { chapters = chapters, song = { AllSongsBypassLimited = List(songs) }, songs = songs }
end

-- the game's decision, as GameInformation.CheckSongUnlock makes it for these branches. a chart is unlocked when its
-- ChartUnlock says -1 (always), or when it says 0 (normal) and the player has a record for it. a song's own unlockType
-- is -1 only when every chart it really has says -1: a placeholder slot is not a chart, and doesn't count
function M.CheckSongUnlock(world, id)
  local song
  for _, s in ipairs(world.songs) do
    if s.songsId == id then song = s end
  end
  if not song then error("no song " .. tostring(id)) end
  local played = world.played or {}
  local kind, chart = -1, {}
  for i = 0, #song.levels - 1 do
    local k = song.unlockInfo[i] and song.unlockInfo[i].unlockType or 0
    local real = (song.difficulty[i] or 0) > 0
    chart[i] = real and (k == -1 or (k == 0 and played[id .. "/" .. i] == true))
    if real and k ~= -1 then kind = 0 end
  end
  return kind, chart
end

-- SongSelectorItem.ctor: Unlocked = unlockType == -1, and the level bar from the charts the game found unlocked.
-- PlayableLevelCount and SelectorTargetWidth come out of chartUnlockInfo at 0x1DB1030..0x1DB1054, which counts down
-- from four: four levels unless the fourth chart isn't unlocked, then three unless the third isn't either, then two
-- unless the second isn't either. a level the song doesn't have is a chart the game left locked, so it counts one less
function M.Item(world, id)
  local kind, charts = M.CheckSongUnlock(world, id)
  local song
  for _, s in ipairs(world.songs) do
    if s.songsId == id then song = s end
  end
  local STEPS = { { 4, 100 }, { 3, 115 }, { 2, 150 }, { 1, 200 } } -- as the ctor's constants have them
  local playable, width = 4, 100
  for level = 4, 2, -1 do
    if charts[level - 1] then break end
    playable, width = STEPS[5 - level + 1][1], STEPS[5 - level + 1][2]
  end
  return {
    songInfo = song,
    ["<Unlocked>k__BackingField"] = kind == -1,
    ["<PlayableLevelCount>k__BackingField"] = playable,
    ["<SelectorTargetWidth>k__BackingField"] = width,
    unlockType = kind,
    chartUnlock = charts,
  }
end

-- the chapter screen: a card is drawn locked while its mode is not 0
function M.CardLocked(card) return card.unlockInfo.unlockMode ~= 0 end

-- SaveManagement, as the game calls it: PlayerPrefs under a key, with the value the caller asked for by default. the
-- three kinds are kept apart, as PlayerPrefs keeps them, and every call is recorded so a test can see what the mod
-- answered and whether a write went through
function M.Save(values)
  local save = { values = values or {}, reads = 0, writes = 0, written = {}, read = {} }
  local class = {}
  local function reader(kind, name)
    class[name] = function(key, value)
      save.reads = save.reads + 1
      save.read[#save.read + 1] = { key = key, kind = kind }
      local stored = save.values[key]
      if stored == nil then return value end -- PlayerPrefs' own default, which the game passes in
      return stored
    end
  end
  local function writer(kind, name)
    class[name] = function(key, value)
      save.writes = save.writes + 1
      save.written[#save.written + 1] = { key = key, value = value, kind = kind }
      save.values[key] = value
    end
  end
  reader("bool", "LoadBool")
  reader("int", "LoadInt")
  reader("str", "LoadString")
  writer("bool", "SaveBool")
  writer("int", "SaveInt")
  writer("str", "SaveString")
  save.class = class
  return save
end

-- Phigros++ -------------------------------------------------------------------------------------------------------

M.toasts, M.timers, M.afters = {}, {}, {}

function M.Load(path, opts)
  opts = opts or {}
  local handlers, settings, buttons, rows, tabs = {}, {}, {}, {}, {}
  local links = {}
  local values, writes = {}, {}
  local backup = {}

  local env = {
    CS = setmetatable({}, {
      __index = function(t, k)
        local v = opts.cs and opts.cs[k]
        if v ~= nil then
          rawset(t, k, v)
          return v
        end
        error("the mod reached CS." .. tostring(k), 2)
      end,
    }),
    phigrospp = {
      root = opts.root or "/tmp/unlock-all-test",
      charts = { custom = function(id) return (opts.custom or {})[id] == true end },
      write = function(p, data) writes[#writes + 1] = { path = p, data = data } ; backup[p] = data end,
      read = function(p)
        if backup[p] then return backup[p] end
        error("no such file " .. tostring(p))
      end,
      ui = { text = function() return { transform = {} } end, colours = {} },
    },
    setting = function(label, default, options)
      settings[#settings + 1] = { label = label, default = default, options = options }
      if values[label] == nil then values[label] = default end
      return function(value)
        if value ~= nil then values[label] = value end
        return values[label]
      end
    end,
    button = function(label, fn, options) buttons[#buttons + 1] = { label = label, fn = fn, options = options } end,
    link = function(label, fn, options) links[#links + 1] = { label = label, fn = fn, options = options } end,
    row = function(height, draw, options) rows[#rows + 1] = { height = height, draw = draw, options = options } end,
    tab = function(name) tabs[#tabs + 1] = name end,
    toast = function(message) M.toasts[#M.toasts + 1] = message end,
    hook = function(class, name, params, callbacks)
      if type(params) == "table" then callbacks = params end
      -- a method this version of the game doesn't have, as hook() raises for it
      if opts.moved and opts.moved[name] then error(("%s has no method %s"):format(tostring(class), name), 2) end
      local list = opts.hooks or {}
      list[#list + 1] = { class = class, name = name, callbacks = callbacks }
      opts.hooks = list
      return #list
    end,
    every = function(seconds, fn)
      local timer = { seconds = seconds, fn = fn }
      M.timers[#M.timers + 1] = timer
      return function() for i, t in ipairs(M.timers) do if t == timer then table.remove(M.timers, i) return end end end
    end,
    after = function(seconds, fn) M.afters[#M.afters + 1] = { seconds = seconds, fn = fn } end,
    on = function(event, fn) handlers[event] = handlers[event] or {}; table.insert(handlers[event], fn) end,
  }
  -- the standard library, as a mod gets it
  for _, name in ipairs({ "assert", "error", "type", "tostring", "tonumber", "ipairs", "pairs", "next", "select",
      "pcall", "xpcall", "setmetatable", "getmetatable", "rawget", "rawset", "rawequal", "rawlen", "unpack", "table",
      "string", "math", "utf8", "os", "io", "load", "loadfile", "require", "coroutine", "debug" }) do
    env[name] = _G[name]
  end
  env.print = function(...) end
  env._G = env
  assert(loadfile(path, "t", env))()

  local api
  api = {
    hooks = opts.hooks or {},
    settings = settings,
    buttons = buttons,
    links = links,
    rows = rows,
    tabs = tabs,
    values = values,
    writes = writes,
    -- runs the hooks of a method: every before, then the method itself, then every after, whose result replaces what
    -- it returned. a skip that answers true is the method not running at all, and its after not either, as Phigros++
    -- does it. `run` is the method the game would have run
    call = function(class, name, self, ...)
      -- a class by the name CS holds it under, or the class itself
      local wanted = type(class) == "string" and (opts.cs or {})[class] or class
      -- lua keeps one value of a call that isn't the last argument, so the arguments are packed once
      local passed = table.pack(self, ...)
      local function invoke(fn, result)
        local all = table.pack(table.unpack(passed, 1, passed.n))
        all[all.n + 1], all.n = result, all.n + 1
        return fn(table.unpack(all, 1, all.n))
      end
      local ran, result, skipped = false, nil, false
      local matched = {}
      for _, h in ipairs(api.hooks) do
        if h.class == wanted and h.name == name then
          ran = true
          matched[#matched + 1] = h
          if h.callbacks.before then invoke(h.callbacks.before) end
          if h.callbacks.skip and invoke(h.callbacks.skip) == true then skipped = true end
        end
      end
      if not skipped then
        local original = opts.original and opts.original[name]
        if original then result = original(table.unpack(passed, 1, passed.n)) end
        for _, h in ipairs(matched) do
          if h.callbacks.after then
            local replaced = invoke(h.callbacks.after, result)
            if replaced ~= nil then result = replaced end
          end
        end
      end
      return result, ran, skipped
    end,
    event = function(event, ...)
      for _, fn in ipairs(handlers[event] or {}) do fn(...) end
    end,
    setting = function(label, value)
      values[label] = value
      api.event("setting", label, value)
    end,
    ticks = function()
      for _, t in ipairs(M.timers) do t.fn() end
    end,
    afters = function()
      local list = M.afters
      M.afters = {}
      for _, a in ipairs(list) do a.fn() end
    end,
    timers = function() return #M.timers end,
  }
  for _, b in ipairs(buttons) do
    if type(b.label) == "function" then b.label = b.label() end
  end
  return api
end

return M
