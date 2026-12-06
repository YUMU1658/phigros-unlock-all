-- the globals a Phigros++ mod is given, as PhigrosPlusPlus/.luacheckrc lists them, and the two the core adds later
std = "lua54"
max_line_length = false
globals = {
  "__il2cpp", "__phigrospp_emit", "CS", "il2cpp", "hook", "unhook", "on", "now", "phigrospp", "setting",
  "after", "every", "scene", "toast", "image", "songs", "song", "playing", "stats", "rks", "language", "button",
  "skin", "hitsound", "touches", "replaying", "grade", "tab", "records", "appearance", "progress", "link", "chapter",
  "require", "row",
}
files["tests/harness.lua"] = { globals = { "_G" }, }
