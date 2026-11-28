local mod = (SMODS and SMODS.current_mod) or {}
local lg, lt = love.graphics, love.timer
local floor = math.floor

-- [config]
local DEFAULTS = {
  icon_size = 56, icon_fx = 1, icon_fy = 0.08, icon_idle_alpha = 0.6,
  snap_edges = true,
  win_fx = 0.50, win_fy = 0.12, win_fw = 0.48, win_fh = 0.74,
  win_alpha = 0.94, font_size = 10, ui_scale = 1.0, max_lines = 600,
  filter = 1, auto_open_error = false, capture_print = true, collapse_dupes = true,
}
mod.config = mod.config or {}
local CFG = mod.config
for k, v in pairs(DEFAULTS) do if CFG[k] == nil then CFG[k] = v end end

local ICON_ATLAS
if SMODS and SMODS.Atlas then
  local ok, at = pcall(SMODS.Atlas, { key = "modicon", path = "senku.png", px = 128, py = 128 })
  if ok then ICON_ATLAS = at end
end

local function save_cfg()
  if SMODS and SMODS.save_mod_config and mod.id then pcall(SMODS.save_mod_config, mod) end
end

-- [utils]
local function clamp(v, a, b) if v < a then return a elseif v > b then return b end return v end
local function inRect(x, y, rx, ry, rw, rh) return x >= rx and x <= rx + rw and y >= ry and y <= ry + rh end

local COL = {
  bg = {0.118, 0.165, 0.176}, bar = {0.216, 0.259, 0.267}, bar2 = {0.31, 0.388, 0.404},
  edge = {0.31, 0.388, 0.404}, line = {1, 1, 1, 0.07}, txt = {0.93, 0.95, 0.96}, dim = {0.6, 0.68, 0.7},
  acc = {0.0, 0.616, 1.0}, ok = {0.29, 0.76, 0.57}, red = {0.996, 0.373, 0.333}, amber = {1.0, 0.64, 0.0},
}
local LCOL = { TRACE = {0.5, 0.55, 0.6}, DEBUG = {0.55, 0.72, 0.9}, INFO = COL.txt,
               WARN = COL.amber, ERROR = COL.red, FATAL = {1, 0.3, 0.6} }
local RANK = { TRACE = 1, DEBUG = 2, INFO = 3, WARN = 4, ERROR = 5, FATAL = 6 }

local function setc(c, a) lg.setColor(c[1], c[2], c[3], (c[4] or 1) * (a or 1)) end
local function rr(mode, x, y, w, h, r) lg.rectangle(mode, x, y, w, h, r, r) end

local fonts = {}
local FONT_PATH = "resources/fonts/m6x11plus.ttf"
local FONT_BASE = 18
local function getFont(size)
  local k = math.max(1, floor(size / FONT_BASE + 0.5))
  local f = fonts[k]
  if f then return f end
  local ok, nf = pcall(lg.newFont, FONT_PATH, FONT_BASE * k)
  if not ok or not nf then nf = lg.newFont(FONT_BASE * k) end
  pcall(nf.setFilter, nf, "nearest", "nearest")
  fonts[k] = nf
  return nf
end

local function U()
  local w, h = lg.getDimensions()
  return CFG.ui_scale * math.max(0.8, math.min(w, h) / 540)
end

-- [state]
local L = { entries = {}, ver = 0, cnt = { WARN = 0, ERROR = 0 } }
local ST = {
  open = false, openT = 0, view = "log", follow = true, vel = 0, unseen = 0, flash = 0,
  ia = 1, lastTouch = 0, lastScroll = 0, dt = 0, fails = 0,
  scroll = { log = 0, analysis = 0, settings = 0, cheats = 0 }, total = {}, lay = {}, vh = 0,
}
local A = { ver = -1, t = 0 }

local _ts, _tstr = 0, ""
local function stamp()
  local t = os.time()
  if t ~= _ts then _ts, _tstr = t, os.date("%H:%M:%S", t) end
  return _tstr
end

-- [log core]
local function push(lvl, msg, prev)
  lvl = RANK[lvl] and lvl or "INFO"
  msg = tostring(msg):gsub("[\128-\255]", "?")
  if #msg > 3000 then msg = msg:sub(1, 3000) .. "... [truncated]" end
  local es = L.entries
  local last = es[#es]
  local nk = msg:gsub("%d+", "#"):sub(1, 80)
  if CFG.collapse_dupes and last and not prev and last.nk == nk and last.lvl == lvl then
    last.rep = (last.rep or 1) + 1
    last.msg = msg
    last.text = last.time .. " " .. lvl:sub(1, 1) .. " " .. msg .. "  (x" .. last.rep .. ")"
    last.wk = nil
    L.ver = L.ver + 1
    if lvl == "WARN" then L.cnt.WARN = L.cnt.WARN + 1
    elseif last.rank >= 5 then L.cnt.ERROR = L.cnt.ERROR + 1 end
    return
  end
  local e = { lvl = lvl, rank = RANK[lvl], msg = msg, nk = nk, time = prev and "prev" or stamp() }
  e.text = e.time .. " " .. lvl:sub(1, 1) .. " " .. msg
  e.color = LCOL[lvl]
  es[#es + 1] = e
  local maxn, n = math.max(100, CFG.max_lines), #es
  if n > maxn + 50 then
    local drop = n - maxn
    for i = 1, n - drop do es[i] = es[i + drop] end
    for i = n - drop + 1, n do es[i] = nil end
  end
  L.ver = L.ver + 1
  if lvl == "WARN" then
    L.cnt.WARN = L.cnt.WARN + 1
  elseif e.rank >= 5 then
    L.cnt.ERROR = L.cnt.ERROR + 1
    if not ST.open then ST.unseen = ST.unseen + 1 end
    ST.flash = 2.0
    if CFG.auto_open_error and not ST.open then ST.open = true; ST.follow = true end
  end
end

local function detect(s)
  local l = s:match(":: (%u+) ::") or s:match("^%[?(%u+)%]?[%s:%-]")
  if l == "WARNING" then return "WARN" end
  if l and RANK[l] then return l end
  local low = s:lower()
  if low:find("stack traceback", 1, true) or low:find("attempt to ", 1, true)
     or low:find("%f[%a]error%f[%A]") then return "ERROR" end
  if low:find("%f[%a]warn") or low:find("failed to", 1, true) then return "WARN" end
  return "INFO"
end

local _print = print
print = function(...)
  if CFG.capture_print and not L.inSend then
    local n, parts = select("#", ...), {}
    for i = 1, n do parts[i] = tostring((select(i, ...))) end
    local s = table.concat(parts, "\t")
    pcall(push, detect(s), s)
  end
  return _print(...)
end

local SEND = { sendTraceMessage = "TRACE", sendDebugMessage = "DEBUG", sendInfoMessage = "INFO",
               sendWarnMessage = "WARN", sendErrorMessage = "ERROR", sendFatalMessage = "FATAL" }
for name, lvl in pairs(SEND) do
  local f = rawget(_G, name)
  if type(f) == "function" then
    _G[name] = function(msg, logger, ...)
      pcall(push, lvl, (logger and ("[" .. tostring(logger) .. "] ") or "") .. tostring(msg))
      L.inSend = true
      local ok, r = pcall(f, msg, logger, ...)
      L.inSend = false
      if not ok then error(r, 0) end
      return r
    end
  end
end

local CRASH_FILE = "DebugRemake_lastlog.txt"
local function esc(s) return (s:gsub("\\", "\\\\"):gsub("\n", "\\n"):gsub("\r", "")) end
local function unesc(s) return (s:gsub("\\n", "\n"):gsub("\\\\", "\\")) end

local function saveCrash(msg)
  local out, es = {}, L.entries
  for i = math.max(1, #es - 299), #es do out[#out + 1] = es[i].lvl .. "\t" .. esc(es[i].msg) end
  out[#out + 1] = "FATAL\t" .. esc("[CRASH] " .. tostring(msg))
  love.filesystem.write(CRASH_FILE, table.concat(out, "\n"))
end

for _, name in ipairs({ "errorhandler", "errhand" }) do
  local o = love[name]
  if type(o) == "function" then
    love[name] = function(msg, ...)
      pcall(saveCrash, msg)
      return o(msg, ...)
    end
  end
end

local function loadPrev()
  if not love.filesystem.getInfo(CRASH_FILE) then return end
  local data = love.filesystem.read(CRASH_FILE)
  love.filesystem.remove(CRASH_FILE)
  if not data then return end
  push("WARN", "=== PREVIOUS SESSION LOG (game crashed) ===", true)
  for line in data:gmatch("[^\n]+") do
    local lvl, msg = line:match("^(%u+)\t(.*)$")
    if lvl then push(lvl, unesc(msg), true) end
  end
  push("WARN", "=== END OF PREVIOUS SESSION LOG ===", true)
end

-- [analyzer]
local function has(l, ...)
  for i = 1, select("#", ...) do
    if not l:find((select(i, ...)), 1, true) then return false end
  end
  return true
end

local RULES = {
  { id = "idx_nil", t = function(l) return has(l, "attempt to index") end,
    title = "Indexing a nil value",
    why = "The code reads a field from a variable that is nil (not created yet, a typo, or not loaded).",
    fix = "Check the variable and field names. Use a guard: if card and card.ability then ... end. In calculate(), check context and card.ability.extra." },
  { id = "call_nil", t = function(l) return has(l, "attempt to call") end,
    title = "Calling a nil function",
    why = "The function is not defined, its name has a typo, or it is called before it is created or hooked.",
    fix = "Check the function name spelling, the file load order, and that your hook keeps the original function correctly." },
  { id = "arith", t = function(l) return has(l, "attempt to perform arithmetic") end,
    title = "Arithmetic on a non-number",
    why = "A nil, string, or table is used with + - * /.",
    fix = "Add a default (x or 0) and use tonumber(). Make sure config/ability.extra has that field." },
  { id = "cmp", t = function(l) return has(l, "attempt to compare") end,
    title = "Comparing different types",
    why = "Comparing nil with a number, or a table with a number.",
    fix = "Make sure both sides have the same type and are not nil before < > <= >=." },
  { id = "concat", t = function(l) return has(l, "attempt to concatenate") end,
    title = "Concatenating a nil value",
    why = "The .. operator is used on nil or a table.",
    fix = "Wrap the value in tostring(x) or add a default (x or '')." },
  { id = "badarg", t = function(l) return has(l, "bad argument #") end,
    title = "Wrong argument type",
    why = "A function received an argument of the wrong type (often nil).",
    fix = "Check the function name in the message and the arguments you pass." },
  { id = "module", t = function(l) return has(l, "module", "not found") end,
    title = "Module / require not found",
    why = "The require path is wrong or the file does not exist. Paths are case-sensitive on Android.",
    fix = "Use SMODS.load_file('folder/file.lua')() and check the letter case of the file name." },
  { id = "syntax", t = function(l) return has(l, "unexpected symbol") or has(l, "' expected") or has(l, "unfinished string") or has(l, "<eof>") end,
    title = "Syntax error in a Lua file",
    why = "A missing or extra 'end', parenthesis, comma, or quote.",
    fix = "Open the file:line shown and check that line and the one before it." },
  { id = "stack", t = function(l) return has(l, "stack overflow") end,
    title = "Stack overflow (endless recursion)",
    why = "A function keeps calling itself. Usually a hook installed twice or a hook that calls the hooked function itself.",
    fix = "Keep the original: local o = Foo; function Foo(...) ... return o(...) end, and install the hook only once." },
  { id = "mem", t = function(l) return has(l, "not enough memory") end,
    title = "Out of memory",
    why = "Too many objects or tables are created, or a loop keeps adding data.",
    fix = "Check for unbounded loops and ever-growing caches." },
  { id = "atlas", t = function(l) return has(l, "atlas") and (l:find("not found", 1, true) or l:find("missing", 1, true) or l:find("invalid", 1, true)) end,
    title = "Atlas / image not found",
    why = "Wrong atlas key, or the png file is missing from assets/1x and assets/2x.",
    fix = "Check SMODS.Atlas{key=...}, the png file name (case-sensitive), and the px/py size." },
  { id = "dep", t = function(l) return has(l, "dependenc") and (l:find("missing", 1, true) or l:find("not", 1, true)) end,
    title = "Mod dependency not met",
    why = "The mod needs another mod or a specific Steamodded version that is missing.",
    fix = "Check the dependencies field in the .json file and install the requested mods." },
  { id = "lovely", t = function(l) return has(l, "lovely") and (l:find("fail", 1, true) or l:find("error", 1, true) or l:find("panic", 1, true)) end,
    title = "Lovely patch failed",
    why = "The target pattern was not found (the game version changed or another mod already changed that code).",
    fix = "Check lovely.toml: the target, pattern, and indentation/spacing must match the game code exactly." },
  { id = "dup", t = function(l) return has(l, "duplicate") or has(l, "already exists") or has(l, "already registered") end,
    title = "Duplicate key / ID",
    why = "Two objects (joker, atlas, etc.) share the same key.",
    fix = "Make sure keys are unique and use the mod prefix." },
  { id = "file", t = function(l) return has(l, "no such file") or has(l, "could not open") or has(l, "cannot open") end,
    title = "File not found",
    why = "Wrong file path, or a different letter case in the file name.",
    fix = "Check the path relative to the mod folder and the file name spelling." },
  { id = "json", t = function(l) return has(l, "json") and (l:find("error", 1, true) or l:find("invalid", 1, true) or l:find("parse", 1, true)) end,
    title = "Invalid JSON metadata",
    why = "The mod .json file is broken (extra comma, missing quote).",
    fix = "Validate the .json file: keys id, name, author, description, prefix, main_file, version." },
  { id = "calc", t = function(l) return has(l, "calculate") or has(l, "calc_") end,
    title = "Error in calculate() / trigger effect",
    why = "A joker/enhancement/seal effect failed while triggering.",
    fix = "Check the context you use (context.joker_main, individual, cardarea, before, after), the return format {mult=, chips=, message=}, and card.ability.extra." },
  { id = "event", t = function(l) return has(l, "e_manager") or has(l, "event") and has(l, "error") end,
    title = "Error inside an Event",
    why = "The func in G.E_MANAGER:add_event throws an error or does not return true.",
    fix = "Make sure func always returns true and every variable it uses is still valid when the event runs." },
  { id = "loc", t = function(l) return has(l, "loc_vars") or has(l, "localization") end,
    title = "Error in loc_vars / localization",
    why = "A card description reads a field that does not exist yet, or the localization key is wrong.",
    fix = "Guard loc_vars: card.ability.extra can be nil in the collection. Check the key in localization/en-us.lua." },
}

local function analyze()
  local now = lt.getTime()
  if A.ver == L.ver or (A.blocks and now - A.t < 0.4) then return A end
  local issues, order, warns, worder = {}, {}, {}, {}
  local nErr, nWarn = 0, 0
  for _, e in ipairs(L.entries) do
    if e.rank >= 4 then
      if e.rank >= 5 then nErr = nErr + 1 else nWarn = nWarn + 1 end
      local l, hit = e.msg:lower(), nil
      for _, r in ipairs(RULES) do
        if r.t(l) then hit = r; break end
      end
      if hit or e.rank >= 5 then
        local f, ln = e.msg:match("([%w_%-%./\\]+%.lua):(%d+)")
        local kind, name = e.msg:match("%((%a+) '([^']+)'%)")
        local m = e.msg:match("[Mm]ods[/\\]([^/\\]+)[/\\]") or e.msg:match("%[SMODS ([%w_%-]+)")
        local key = (hit and hit.id or "other") .. "|" .. (f and (f .. ":" .. ln) or "?") .. "|" .. (name or "")
        local it = issues[key]
        if it then
          it.n = it.n + 1
        else
          it = { rule = hit, n = 1, file = f, line = ln, mod = m,
                 var = name and (kind .. " '" .. name .. "'") or nil,
                 sample = e.msg:match("^[^\n]*"):sub(1, 200) }
          issues[key] = it
          order[#order + 1] = it
        end
      else
        local g = e.msg:gsub("%d+", "#"):sub(1, 100)
        if warns[g] then warns[g].n = warns[g].n + 1
        else warns[g] = { n = 1, sample = e.msg:match("^[^\n]*"):sub(1, 140) }; worder[#worder + 1] = warns[g] end
      end
    end
  end
  table.sort(order, function(a, b) return a.n > b.n end)
  table.sort(worder, function(a, b) return a.n > b.n end)

  local B, R = {}, {}
  local function add(text, color, rep) B[#B + 1] = { text = text, color = color }; R[#R + 1] = rep or text end
  add("LOG ANALYSIS", COL.acc)
  add(string.format("Total %d lines | Errors: %d | Warnings: %d", #L.entries, nErr, nWarn), COL.txt)
  add("", COL.dim, "")
  if #order == 0 then
    add("No errors detected in the log.", COL.ok)
    add("If a joker/effect does not trigger but the log is clean:", COL.txt)
    add("1) Make sure calculate() is actually called: put sendDebugMessage('entered calculate') at the start of the function.", COL.txt)
    add("2) Check the context conditions (context.joker_main / individual / cardarea / before / after).", COL.txt)
    add("3) Check the return format: {mult = x, chips = y, message = ...}, and the card.ability.extra fields.", COL.txt)
    add("4) Check rarity, pool, in_pool, unlock, and that the joker is actually registered (key + prefix).", COL.txt)
  else
    for i = 1, math.min(#order, 12) do
      local it = order[i]
      local title = it.rule and it.rule.title or "Other error (not recognized)"
      add(string.format("#%d  %s%s", i, title, it.n > 1 and ("  (x" .. it.n .. ")") or ""), COL.red)
      local loc = {}
      if it.file then loc[#loc + 1] = it.file .. ":" .. it.line end
      if it.var then loc[#loc + 1] = it.var end
      if it.mod then loc[#loc + 1] = "mod: " .. it.mod end
      if #loc > 0 then add("Location: " .. table.concat(loc, " | "), COL.amber) end
      add("Cause: " .. (it.rule and it.rule.why or "This error pattern is not in the database yet."), COL.txt)
      add("Fix: " .. (it.rule and it.rule.fix or "Read the message and traceback in the Log tab, find file:line, then send this report with that file's code to an AI assistant."), COL.ok)
      add("Log: " .. it.sample, COL.dim)
      add("", COL.dim, "")
    end
  end
  if #worder > 0 then
    add("MOST FREQUENT WARNINGS", COL.amber)
    for i = 1, math.min(#worder, 5) do add(string.format("(x%d) %s", worder[i].n, worder[i].sample), COL.txt) end
    add("", COL.dim, "")
  end
  add("Tip: press Copy Analysis, then paste it to an AI assistant together with the code of the problem file.", COL.dim)

  R[#R + 1] = ""
  R[#R + 1] = "=== LATEST ERRORS/WARNINGS ==="
  local c, tail = 0, {}
  for i = #L.entries, 1, -1 do
    if L.entries[i].rank >= 4 then tail[#tail + 1] = L.entries[i].text; c = c + 1 end
    if c >= 40 then break end
  end
  for i = #tail, 1, -1 do R[#R + 1] = tail[i] end
  R[#R + 1] = ""
  R[#R + 1] = "=== LAST 60 LOG LINES ==="
  for i = math.max(1, #L.entries - 59), #L.entries do R[#R + 1] = L.entries[i].text end

  A.blocks, A.report, A.ver, A.t = B, table.concat(R, "\n"), L.ver, now
  return A
end

-- [layout]
local TITLE_H, BOT_H, TAB_H, CHIP_H = 34, 46, 32, 28

local function viewTab(v) if v == "analysis" then return "log" end return v end

local TABS = { { "tab_log", "Log", "log" }, { "tab_cheats", "Cheats", "cheats" }, { "tab_settings", "Settings", "settings" } }

local function fit(f, s, w)
  if f:getWidth(s) <= w then return s end
  while #s > 1 and f:getWidth(s .. "..") > w do s = s:sub(1, #s - 1) end
  return s .. ".."
end

local function compute()
  local u = U()
  local sw, sh = lg.getDimensions()
  local minw, minh = math.min(280 * u, sw), math.min(220 * u, sh)
  local ww = clamp(CFG.win_fw * sw, minw, sw)
  local wh = clamp(CFG.win_fh * sh, minh, sh)
  local x = clamp(CFG.win_fx * sw, 0, sw - ww)
  local y = clamp(CFG.win_fy * sh, 0, sh - wh)
  local R = { u = u, x = x, y = y, w = ww, h = wh, sw = sw, sh = sh, minw = minw, minh = minh }
  R.th, R.bh, R.tabh = TITLE_H * u, BOT_H * u, TAB_H * u
  R.chh = (ST.view == "log") and CHIP_H * u or 0
  R.cx, R.cy, R.cw = x, y + R.th + R.tabh + R.chh, ww
  R.chgt = wh - R.th - R.tabh - R.chh - R.bh
  local btns, bs, gap = {}, 24 * u, 6 * u
  btns[#btns + 1] = { id = "close", title = true, x = x + ww - bs - 10 * u, y = y + (R.th - bs) / 2, w = bs, h = bs }
  local twid = (ww - 20 * u - (#TABS - 1) * gap) / #TABS
  for i, t in ipairs(TABS) do
    btns[#btns + 1] = { id = t[1], label = t[2], view = t[3], tab = true,
      x = x + 10 * u + (i - 1) * (twid + gap), y = y + R.th + 3 * u, w = twid, h = R.tabh - 6 * u }
  end
  if R.chh > 0 then
    local labels = { { "f1", "ALL", 1 }, { "f3", "INFO", 3 }, { "f4", "WARN", 4 }, { "f5", "ERR", 5 } }
    local cwid = (ww - 20 * u - 3 * gap) / 4
    for i, c in ipairs(labels) do
      btns[#btns + 1] = { id = c[1], rank = c[3], label = c[2], chip = true,
        x = x + 10 * u + (i - 1) * (cwid + gap), y = y + R.th + R.tabh + 3 * u, w = cwid, h = R.chh - 6 * u }
    end
  end
  local defs
  if ST.view == "log" then defs = { { "copylog", "Copy Log" }, { "analyze", "Analyze" }, { "clear", "Clear" } }
  elseif ST.view == "analysis" then defs = { { "copyan", "Copy Analysis" }, { "back", "Back" } }
  elseif ST.view == "cheats" then defs = { { "winround", "Win Round" }, { "winante", "Win Ante" } }
  else defs = { { "resetpos", "Reset Position" } } end
  local n, g, pad = #defs, 8 * u, 14 * u
  local bw = (ww - 2 * pad - (n - 1) * g) / n
  for i, d in ipairs(defs) do
    btns[#btns + 1] = { id = d[1], label = d[2], x = x + pad + (i - 1) * (bw + g), y = y + wh - R.bh + 6 * u, w = bw, h = R.bh - 17 * u }
  end
  R.btns = btns
  return R
end

local function edgeAt(R, x, y)
  local m, c = 12 * R.u, 22 * R.u
  if x < R.x - m or x > R.x + R.w + m or y < R.y - m or y > R.y + R.h + m then return nil end
  local nl, nr, nt, nb = x < R.x + c, x > R.x + R.w - c, y < R.y + c, y > R.y + R.h - c
  local l, r, t, b = x < R.x + m, x > R.x + R.w - m, y < R.y + m, y > R.y + R.h - m
  if (nl or nr) and (nt or nb) then l, r, t, b = nl, nr, nt, nb
  elseif not (l or r or t or b) then return nil end
  return { l = l, r = r, t = t, b = b }
end

-- [settings rows]
local SROWS = {
  { label = "Icon size", key = "icon_size", step = 4, min = 32, max = 120 },
  { label = "Log font size", key = "font_size", step = 1, min = 9, max = 28 },
  { label = "UI scale", key = "ui_scale", step = 0.1, min = 0.6, max = 2.0, fmt = "%.1f" },
  { label = "Window opacity", key = "win_alpha", step = 0.05, min = 0.3, max = 1.0, fmt = "%.2f" },
  { label = "Idle icon opacity", key = "icon_idle_alpha", step = 0.1, min = 0.2, max = 1.0, fmt = "%.1f" },
  { label = "Max log lines", key = "max_lines", step = 100, min = 100, max = 3000 },
  { label = "Snap icon to edge", key = "snap_edges", toggle = true },
  { label = "Auto-open on error", key = "auto_open_error", toggle = true },
  { label = "Capture print()", key = "capture_print", toggle = true },
  { label = "Merge repeated logs", key = "collapse_dupes", toggle = true },
}

local function sRowGeom(R, i)
  local rh = 36 * R.u
  local ry = R.cy + 6 * R.u + (i - 1) * rh - ST.scroll.settings
  local bs = 28 * R.u
  local px = R.cx + R.cw - 14 * R.u - bs
  local mx = px - 56 * R.u - bs
  return ry, rh, mx, px, bs
end

local function adjust(row, dir)
  local v = CFG[row.key] + dir * row.step
  v = clamp(v, row.min, row.max)
  CFG[row.key] = tonumber(string.format("%.3f", v))
  save_cfg()
end

-- [actions]
local function toast(text) ST.toast = { text = text, t = lt.getTime() } end

local function copy(text, okmsg)
  local ok = pcall(love.system.setClipboardText, text)
  toast(ok and okmsg or "Copy failed")
end

local function buildLogText()
  local out, total, es = {}, 0, L.entries
  for i = #es, 1, -1 do
    total = total + #es[i].text + 1
    if total > 150000 then break end
    out[#out + 1] = es[i].text
  end
  local rev = {}
  for i = #out, 1, -1 do rev[#rev + 1] = out[i] end
  return table.concat(rev, "\n")
end

local function setView(v) ST.view = v; ST.vel = 0 end

-- [cheats]
local CH = { lists = {}, pick = {} }

local function inRun()
  return (G and G.GAME and G.STAGES and G.STAGE == G.STAGES.RUN and G.GAME.round_resets) and true or false
end

local function num(v)
  if type(v) == "number" then return v end
  if type(v) == "table" and to_number then
    local ok, r = pcall(to_number, v)
    if ok and type(r) == "number" then return r end
  end
  return tonumber(v) or 0
end

local function fmtNum(v)
  local n = num(v)
  if math.abs(n) >= 1e9 then return string.format("%.3e", n) end
  return string.format("%d", floor(n + 0.5))
end

local function safe(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then
    pcall(push, "ERROR", "[DebugRemake] cheat failed: " .. tostring(err))
    toast("Cheat failed, check the log")
  end
  return ok
end

local function addMoney(d)
  if not pcall(ease_dollars, d, true) then G.GAME.dollars = num(G.GAME.dollars) + d end
end

local function addHands(d)
  local r, c = G.GAME.round_resets, G.GAME.current_round
  r.hands = math.max(1, r.hands + d)
  c.hands_left = math.max(0, c.hands_left + d)
end

local function addDiscards(d)
  local r, c = G.GAME.round_resets, G.GAME.current_round
  r.discards = math.max(0, r.discards + d)
  c.discards_left = math.max(0, c.discards_left + d)
end

local function addHandSize(d)
  if not G.hand then return end
  d = math.max(d, 1 - G.hand.config.card_limit)
  if d ~= 0 then G.hand:change_size(d) end
end

local function addSlots(area, d)
  if not area then return end
  area.config.card_limit = math.max(0, area.config.card_limit + d)
end

local function refreshBlindSelect()
  if G.STATE == G.STATES.BLIND_SELECT then
    if G.blind_select then pcall(function() G.blind_select:remove() end); G.blind_select = nil end
    if G.blind_prompt_box then pcall(function() G.blind_prompt_box:remove() end); G.blind_prompt_box = nil end
    G.STATE_COMPLETE = false
  end
end

local function addRound(d)
  G.GAME.round = math.max(0, num(G.GAME.round) + d)
end

local function addAnte(d)
  local r = G.GAME.round_resets
  r.ante = math.max(0, num(r.ante) + d)
  r.blind_ante = r.ante
  refreshBlindSelect()
end

local function advanceAnte()
  local r = G.GAME.round_resets
  r.ante = num(r.ante) + 1
  r.blind_ante = r.ante
  r.blind_states = { Small = "Select", Big = "Upcoming", Boss = "Upcoming" }
  G.GAME.blind_on_deck = "Small"
  if get_new_boss then r.blind_choices.Boss = get_new_boss() end
  r.boss_rerolled = false
  if get_next_tag_key then
    r.blind_tags = r.blind_tags or {}
    r.blind_tags.Small = get_next_tag_key()
    r.blind_tags.Big = get_next_tag_key()
  end
  refreshBlindSelect()
end

local function winRound()
  local b = G.GAME.blind
  if not (b and b.in_blind) then toast("You are not in a blind"); return false end
  if G.STATE ~= G.STATES.SELECTING_HAND then toast("Wait until you can play a hand"); return false end
  G.GAME.chips = b.chips
  G.STATE = G.STATES.HAND_PLAYED
  G.STATE_COMPLETE = true
  end_round()
  return true
end

local function winAnte()
  local b = G.GAME.blind
  if b and b.in_blind then
    local boss = b.boss
    if winRound() then
      if not boss then ST.pendingAnte = true end
      toast("Blind cleared, ante will advance")
    end
  elseif G.STATE == G.STATES.BLIND_SELECT or G.STATE == G.STATES.SHOP then
    advanceAnte()
    toast("Ante cleared")
  else
    toast("Not available right now")
  end
end

local function selection()
  local cards, jokers = {}, {}
  local function take(area, dst)
    if area and area.highlighted then for _, c in ipairs(area.highlighted) do dst[#dst + 1] = c end end
  end
  take(G.hand, cards)
  take(G.jokers, jokers)
  return cards, jokers
end

local function nameOf(set, key, alt)
  local ok, r = pcall(localize, { type = "name_text", set = set, key = key })
  if ok and type(r) == "string" and r ~= "ERROR" and r ~= "" then return r end
  return alt or key
end

local function listEnh()
  local out = { { key = false, label = "None" } }
  local pool = G.P_CENTER_POOLS and G.P_CENTER_POOLS.Enhanced
  if pool then for _, c in ipairs(pool) do out[#out + 1] = { key = c.key, label = nameOf("Enhanced", c.key) } end end
  return out
end

local function listSeal()
  local out, keys = { { key = false, label = "None" } }, {}
  for k in pairs(G.P_SEALS or {}) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b)
    local oa, ob = G.P_SEALS[a].order or 99, G.P_SEALS[b].order or 99
    if oa ~= ob then return oa < ob end
    return a < b
  end)
  for _, k in ipairs(keys) do
    out[#out + 1] = { key = k, label = nameOf("Other", k:lower() .. "_seal", nameOf("Other", k, k)) }
  end
  return out
end

local function listEdition()
  local out = { { key = false, label = "None" } }
  local pool = G.P_CENTER_POOLS and G.P_CENTER_POOLS.Edition
  if pool then
    for _, c in ipairs(pool) do
      if c.key ~= "e_base" then out[#out + 1] = { key = c.key, label = nameOf("Edition", c.key) } end
    end
  end
  return out
end

local function listSuit()
  return { { key = "Hearts", label = "Hearts" }, { key = "Clubs", label = "Clubs" },
           { key = "Diamonds", label = "Diamonds" }, { key = "Spades", label = "Spades" } }
end

local function listRank()
  local out = {}
  for _, k in ipairs({ "2", "3", "4", "5", "6", "7", "8", "9", "10", "Jack", "Queen", "King", "Ace" }) do
    out[#out + 1] = { key = k, label = k }
  end
  return out
end

local function listSticker()
  return { { key = false, label = "None" }, { key = "eternal", label = "Eternal" },
           { key = "perishable", label = "Perishable" }, { key = "rental", label = "Rental" } }
end

local function applyEnh(item)
  local cards = selection()
  if #cards == 0 then toast("Select playing cards first"); return end
  for _, c in ipairs(cards) do c:set_ability(G.P_CENTERS[item.key or "c_base"]) end
  toast("Applied to " .. #cards .. " card(s)")
end

local function applySeal(item)
  local cards = selection()
  if #cards == 0 then toast("Select playing cards first"); return end
  for _, c in ipairs(cards) do c:set_seal(item.key or nil, true, true) end
  toast("Applied to " .. #cards .. " card(s)")
end

local function setEdition(c, key)
  if not key then c:set_edition(nil, true, true); return end
  if not pcall(c.set_edition, c, key, true, true) then
    c:set_edition({ [(key:gsub("^e_", ""))] = true }, true, true)
  end
end

local function applyEdition(item)
  local cards, jokers = selection()
  if #cards + #jokers == 0 then toast("Select cards or jokers first"); return end
  for _, c in ipairs(cards) do setEdition(c, item.key) end
  for _, j in ipairs(jokers) do setEdition(j, item.key) end
  toast("Applied to " .. (#cards + #jokers) .. " card(s)")
end

local function applySuit(item)
  local cards = selection()
  if #cards == 0 then toast("Select playing cards first"); return end
  if not (SMODS and SMODS.change_base) then toast("Not supported by this Steamodded"); return end
  for _, c in ipairs(cards) do SMODS.change_base(c, item.key, nil) end
  toast("Applied to " .. #cards .. " card(s)")
end

local function applyRank(item)
  local cards = selection()
  if #cards == 0 then toast("Select playing cards first"); return end
  if not (SMODS and SMODS.change_base) then toast("Not supported by this Steamodded"); return end
  for _, c in ipairs(cards) do SMODS.change_base(c, nil, item.key) end
  toast("Applied to " .. #cards .. " card(s)")
end

local function applySticker(item)
  local _, jokers = selection()
  if #jokers == 0 then toast("Select jokers first"); return end
  for _, j in ipairs(jokers) do
    j.ability.eternal = nil
    j.ability.perishable = nil
    j:set_rental(nil)
    if item.key == "eternal" then j:set_eternal(true)
    elseif item.key == "perishable" then j:set_perishable(true)
    elseif item.key == "rental" then j:set_rental(true) end
  end
  toast("Applied to " .. #jokers .. " joker(s)")
end

local function duplicateSel()
  local cards, jokers = selection()
  if #cards + #jokers == 0 then toast("Select cards or jokers first"); return end
  for _, c in ipairs(cards) do
    G.playing_card = (G.playing_card and G.playing_card + 1) or 1
    local n = copy_card(c, nil, nil, G.playing_card)
    n:add_to_deck()
    G.deck.config.card_limit = G.deck.config.card_limit + 1
    table.insert(G.playing_cards, n)
    G.hand:emplace(n)
    n.states.visible = nil
    G.E_MANAGER:add_event(Event({ func = function() n:start_materialize(); return true end }))
  end
  for _, j in ipairs(jokers) do
    local n = copy_card(j, nil, nil, nil, j.edition and j.edition.negative)
    n:add_to_deck()
    G.jokers:emplace(n)
  end
  toast("Duplicated " .. (#cards + #jokers) .. " card(s)")
end

local function deleteSel()
  local cards, jokers = selection()
  local all = {}
  for _, c in ipairs(cards) do all[#all + 1] = c end
  for _, j in ipairs(jokers) do all[#all + 1] = j end
  if #all == 0 then toast("Select cards or jokers first"); return end
  if G.hand then G.hand:unhighlight_all() end
  if G.jokers then G.jokers:unhighlight_all() end
  if SMODS and SMODS.destroy_cards then
    SMODS.destroy_cards(all, true)
  else
    for _, c in ipairs(all) do
      if c.ability and c.ability.set == "Joker" then c:remove_from_deck() end
      c:start_dissolve()
    end
  end
  toast("Deleted " .. #all .. " card(s)")
end

local ROW_H = { header = 28, step = 56, cycle = 56, info = 30, actions = 46 }

local function selText()
  local cards, jokers = selection()
  return string.format("Selected: %d card(s), %d joker(s)", #cards, #jokers)
end

local CH_ROWS = {
  { kind = "header", label = "Resources" },
  { kind = "step", label = "Money", get = function() return fmtNum(G.GAME.dollars) end, add = addMoney, s1 = 10, s2 = 1000 },
  { kind = "step", label = "Hands (left / per round)", get = function() return fmtNum(G.GAME.current_round.hands_left) .. " / " .. fmtNum(G.GAME.round_resets.hands) end, add = addHands, s1 = 1, s2 = 5 },
  { kind = "step", label = "Discards (left / per round)", get = function() return fmtNum(G.GAME.current_round.discards_left) .. " / " .. fmtNum(G.GAME.round_resets.discards) end, add = addDiscards, s1 = 1, s2 = 5 },
  { kind = "step", label = "Hand size", get = function() return fmtNum(G.hand and G.hand.config.card_limit or 0) end, add = addHandSize, s1 = 1, s2 = 5 },
  { kind = "step", label = "Joker slots", get = function() return fmtNum(G.jokers and G.jokers.config.card_limit or 0) end, add = function(d) addSlots(G.jokers, d) end, s1 = 1, s2 = 5 },
  { kind = "step", label = "Consumable slots", get = function() return fmtNum(G.consumeables and G.consumeables.config.card_limit or 0) end, add = function(d) addSlots(G.consumeables, d) end, s1 = 1, s2 = 5 },
  { kind = "header", label = "Progress" },
  { kind = "step", label = "Round", get = function() return fmtNum(G.GAME.round) end, add = addRound, s1 = 1, s2 = 10 },
  { kind = "step", label = "Ante", get = function() return fmtNum(G.GAME.round_resets.ante) end, add = addAnte, s1 = 1, s2 = 5 },
  { kind = "header", label = "Selected cards" },
  { kind = "info", text = selText },
  { kind = "cycle", id = "enh", label = "Enhancement", list = listEnh, apply = applyEnh },
  { kind = "cycle", id = "seal", label = "Seal", list = listSeal, apply = applySeal },
  { kind = "cycle", id = "ed", label = "Edition (cards and jokers)", list = listEdition, apply = applyEdition },
  { kind = "cycle", id = "suit", label = "Suit", list = listSuit, apply = applySuit },
  { kind = "cycle", id = "rank", label = "Rank", list = listRank, apply = applyRank },
  { kind = "cycle", id = "sticker", label = "Joker sticker", list = listSticker, apply = applySticker },
  { kind = "actions", items = { { "Duplicate", duplicateSel, COL.acc }, { "Delete", deleteSel, COL.red } } },
}

local CH_IDLE = { { kind = "info", text = "Start or continue a run to use cheats." } }

local function cheatRows()
  if inRun() then return CH_ROWS end
  return CH_IDLE
end

local function getList(row)
  local l = CH.lists[row.id]
  if not l then l = row.list(); CH.lists[row.id] = l end
  return l
end

local function pickIdx(row, list)
  local i = CH.pick[row.id] or 1
  if i > #list then i = #list end
  if i < 1 then i = 1 end
  CH.pick[row.id] = i
  return i
end

local function cycle(row, d)
  local list = getList(row)
  local n = #list
  if n == 0 then return end
  local i = pickIdx(row, list) + d
  if i < 1 then i = n elseif i > n then i = 1 end
  CH.pick[row.id] = i
end

local function cheatLayout(R)
  local items, y = {}, 6 * R.u
  for _, row in ipairs(cheatRows()) do
    local h = (ROW_H[row.kind] or 40) * R.u
    items[#items + 1] = { row = row, y = y, h = h }
    y = y + h
  end
  ST.total.cheats = y + 8 * R.u
  return items
end

local function cheatCtrls(R, it)
  local u, row = R.u, it.row
  local ry = R.cy + it.y - ST.scroll.cheats
  local gap = 4 * u
  local x0, W = R.cx + 12 * u, R.cw - 24 * u - 8 * u
  local by, bh = ry + 22 * u, 28 * u
  local out = {}
  if row.kind == "step" then
    local bw = 42 * u
    local vw = W - 4 * bw - 4 * gap
    local function btn(i, s)
      out[#out + 1] = { x = x0 + i * (bw + gap) + (i > 1 and vw + gap or 0), y = by, w = bw, h = bh,
        label = (s > 0 and "+" or "") .. s, col = s > 0 and COL.ok or COL.red, fn = function() safe(row.add, s) end }
    end
    btn(0, -row.s2); btn(1, -row.s1)
    out.value = { x = x0 + 2 * (bw + gap), y = by, w = vw, h = bh }
    btn(2, row.s1); btn(3, row.s2)
  elseif row.kind == "cycle" then
    local aw, sa = 72 * u, 30 * u
    local vw = W - 2 * sa - aw - 3 * gap
    out[#out + 1] = { x = x0, y = by, w = sa, h = bh, label = "<", col = COL.bar2, fn = function() cycle(row, -1) end }
    out.value = { x = x0 + sa + gap, y = by, w = vw, h = bh }
    out[#out + 1] = { x = x0 + sa + gap + vw + gap, y = by, w = sa, h = bh, label = ">", col = COL.bar2, fn = function() cycle(row, 1) end }
    out[#out + 1] = { x = x0 + 2 * sa + vw + 3 * gap, y = by, w = aw, h = bh, label = "Apply", col = COL.acc,
      fn = function()
        local l = getList(row)
        local item = l[pickIdx(row, l)]
        if item then safe(row.apply, item) end
      end }
  elseif row.kind == "actions" then
    local n = #row.items
    local bw = (W - (n - 1) * gap) / n
    for i, d in ipairs(row.items) do
      out[#out + 1] = { x = x0 + (i - 1) * (bw + gap), y = ry + 4 * u, w = bw, h = 34 * u, label = d[1], col = d[3], fn = function() safe(d[2]) end }
    end
  end
  return out
end

local function cheatTap(R, x, y)
  for _, it in ipairs(cheatLayout(R)) do
    local ry = R.cy + it.y - ST.scroll.cheats
    if y >= ry and y <= ry + it.h then
      for _, c in ipairs(cheatCtrls(R, it)) do
        if inRect(x, y, c.x, c.y, c.w, c.h) then c.fn(); return end
      end
    end
  end
end

local function doAction(b)
  local id = b.id
  if id == "close" then ST.open = false
  elseif b.tab then setView(b.view)
  elseif b.chip then CFG.filter = b.rank; save_cfg()
  elseif id == "copylog" then copy(buildLogText(), "Log copied (" .. #L.entries .. " lines)")
  elseif id == "analyze" then A.ver = -1; setView("analysis")
  elseif id == "copyan" then copy(analyze().report, "Analysis copied")
  elseif id == "back" then setView("log")
  elseif id == "winround" then
    if inRun() then safe(function() if winRound() then toast("Round won") end end) else toast("No active run") end
  elseif id == "winante" then
    if inRun() then safe(winAnte) else toast("No active run") end
  elseif id == "clear" then
    L.entries, L.ver, L.cnt = {}, L.ver + 1, { WARN = 0, ERROR = 0 }
    ST.unseen = 0; A.ver = -1; ST.scroll.log = 0
    toast("Log cleared")
  elseif id == "resetpos" then
    for _, k in ipairs({ "icon_fx", "icon_fy", "win_fx", "win_fy", "win_fw", "win_fh" }) do CFG[k] = DEFAULTS[k] end
    save_cfg(); toast("Position reset")
  end
end

local function contentTap(x, y)
  local R = compute()
  if ST.view == "settings" then
    for i, row in ipairs(SROWS) do
      local ry, rh, mx, px, bs = sRowGeom(R, i)
      if row.toggle then
        if inRect(x, y, R.cx, ry, R.cw, rh) then CFG[row.key] = not CFG[row.key]; save_cfg() end
      else
        local by = ry + (rh - bs) / 2
        if inRect(x, y, mx, by, bs, bs) then adjust(row, -1)
        elseif inRect(x, y, px, by, bs, bs) then adjust(row, 1) end
      end
    end
  elseif ST.view == "cheats" then
    cheatTap(R, x, y)
  elseif ST.view == "log" and not ST.follow then
    local s = 34 * R.u
    if inRect(x, y, R.cx + R.cw - s - 10 * R.u, R.cy + R.chgt - s - 10 * R.u, s, s) then ST.follow = true end
  end
end

-- [input]
local function onPress(x, y, btn)
  if btn ~= 1 then return false end
  local now = lt.getTime()
  ST.lastTouch = now
  local u = U()
  local r = CFG.icon_size * u / 2
  if ST.ix and (x - ST.ix) ^ 2 + (y - ST.iy) ^ 2 <= (r * 1.15) ^ 2 then
    ST.drag = { type = "icon", sx = x, sy = y, ox = ST.ix, oy = ST.iy, moved = false }
    return true
  end
  if not (ST.open and ST.openT > 0.5) then return false end
  local R = compute()
  for _, b in ipairs(R.btns) do
    if b.title and inRect(x, y, b.x, b.y, b.w, b.h) then ST.drag = { type = "btn", id = b.id }; return true end
  end
  local e = edgeAt(R, x, y)
  if e then
    ST.drag = { type = "resize", sx = x, sy = y, x = R.x, y = R.y, w = R.w, h = R.h, minw = R.minw, minh = R.minh,
                l = e.l, r = e.r, t = e.t, b = e.b }
    return true
  end
  for _, b in ipairs(R.btns) do
    if not b.title and inRect(x, y, b.x, b.y, b.w, b.h) then ST.drag = { type = "btn", id = b.id }; return true end
  end
  if inRect(x, y, R.x, R.y, R.w, R.th) then
    ST.drag = { type = "move", sx = x, sy = y, x = R.x, y = R.y }
    return true
  end
  if inRect(x, y, R.cx, R.cy, R.cw, R.chgt) then
    ST.drag = { type = "scroll", sx = x, sy = y, s0 = ST.scroll[ST.view], moved = false, ly = y, lt = now }
    ST.vel = 0
    return true
  end
  return inRect(x, y, R.x, R.y, R.w, R.h)
end

local function onMove(x, y)
  local d = ST.drag
  if not d then return false end
  local u = U()
  local sw, sh = lg.getDimensions()
  if d.type == "icon" then
    if not d.moved and (x - d.sx) ^ 2 + (y - d.sy) ^ 2 > (8 * u) ^ 2 then d.moved = true end
    if d.moved then
      local r = CFG.icon_size * u / 2
      ST.ix = clamp(d.ox + x - d.sx, r, sw - r)
      ST.iy = clamp(d.oy + y - d.sy, r, sh - r)
    end
  elseif d.type == "move" then
    local R = compute()
    CFG.win_fx = clamp(d.x + x - d.sx, 0, sw - R.w) / sw
    CFG.win_fy = clamp(d.y + y - d.sy, 0, sh - R.h) / sh
  elseif d.type == "resize" then
    local dx, dy = x - d.sx, y - d.sy
    local nx, ny, nw, nh = d.x, d.y, d.w, d.h
    if d.l then nw = clamp(d.w - dx, d.minw, d.x + d.w); nx = d.x + d.w - nw end
    if d.r then nw = clamp(d.w + dx, d.minw, sw - d.x) end
    if d.t then nh = clamp(d.h - dy, d.minh, d.y + d.h); ny = d.y + d.h - nh end
    if d.b then nh = clamp(d.h + dy, d.minh, sh - d.y) end
    CFG.win_fx, CFG.win_fy, CFG.win_fw, CFG.win_fh = nx / sw, ny / sh, nw / sw, nh / sh
  elseif d.type == "scroll" then
    if not d.moved and math.abs(y - d.sy) + math.abs(x - d.sx) > 8 * u then d.moved = true end
    if d.moved then
      local v = ST.view
      local maxs = math.max(0, (ST.total[v] or 0) - ST.vh)
      local raw = d.s0 + (d.sy - y)
      local shown = raw
      if raw < 0 then shown = raw * 0.4 elseif raw > maxs then shown = maxs + (raw - maxs) * 0.4 end
      ST.scroll[v] = shown
      local now = lt.getTime()
      local dt = math.max(now - d.lt, 0.008)
      ST.vel = clamp(ST.vel * 0.4 + ((d.ly - y) / dt) * 0.6, -8000, 8000)
      d.ly, d.lt = y, now
      if v == "log" then ST.follow = raw >= maxs - 3 end
      ST.lastScroll = now
    end
  end
  return true
end

local function onRelease(x, y)
  local d = ST.drag
  if not d then return false end
  ST.drag = nil
  local sw, sh = lg.getDimensions()
  if d.type == "icon" then
    if not d.moved then
      ST.open = not ST.open
      if ST.open then ST.unseen = 0; ST.follow = true end
    else
      local r = CFG.icon_size * U() / 2
      CFG.icon_fy = clamp((ST.iy - r) / math.max(1, sh - 2 * r), 0, 1)
      if CFG.snap_edges then CFG.icon_fx = (ST.ix < sw / 2) and 0 or 1
      else CFG.icon_fx = clamp((ST.ix - r) / math.max(1, sw - 2 * r), 0, 1) end
      save_cfg()
    end
  elseif d.type == "btn" then
    for _, b in ipairs(compute().btns) do
      if b.id == d.id and inRect(x, y, b.x, b.y, b.w, b.h) then doAction(b); break end
    end
  elseif d.type == "scroll" then
    if d.moved then
      if lt.getTime() - d.lt > 0.1 then ST.vel = 0 end
    else
      ST.vel = 0
      contentTap(x, y)
    end
  else
    save_cfg()
  end
  return true
end

local function onWheel(wx, wy)
  if not (ST.open and ST.openT > 0.5) then return false end
  local mx, my = love.mouse.getPosition()
  local R = compute()
  if not inRect(mx, my, R.x, R.y, R.w, R.h) then return false end
  if wy > 0 and ST.view == "log" then ST.follow = false end
  ST.vel = ST.vel - wy * 900
  ST.lastScroll = lt.getTime()
  return true
end

-- [drawing]
local function iconImage()
  if ST.iconImg then return ST.iconImg end
  local img = ICON_ATLAS and ICON_ATLAS.image
  if not img and G and G.ASSET_ATLAS then
    local at = G.ASSET_ATLAS["dbgr_modicon"] or G.ASSET_ATLAS[(mod.prefix or "dbgr") .. "_modicon"]
    img = at and at.image
  end
  if img then ST.iconImg = img end
  return img
end

local function drawIcon()
  if not ST.ix then return end
  local u = U()
  local r = CFG.icon_size * u / 2
  if ST.drag and ST.drag.type == "icon" and ST.drag.moved then r = r * 1.08 end
  local a, x, y = ST.ia, ST.ix, ST.iy
  setc({ 0, 0, 0, 0.35 }, a); lg.circle("fill", x + 2 * u, y + 3 * u, r)
  setc({ 0.118, 0.165, 0.176, 0.96 }, a); lg.circle("fill", x, y, r)
  local img = iconImage()
  if img then
    local iw, ih = img:getDimensions()
    local s = (r * 1.9) / iw
    setc({ 1, 1, 1, 1 }, a)
    lg.draw(img, x - iw * s / 2, y - ih * s / 2, 0, s, s)
  else
    local f = getFont(r * 0.7)
    lg.setFont(f); setc(COL.acc, a)
    lg.print("LOG", floor(x - f:getWidth("LOG") / 2), floor(y - f:getHeight() / 2))
  end
  lg.setLineWidth(2 * u)
  setc(ST.unseen > 0 and COL.red or (ST.open and COL.acc or COL.edge), a)
  lg.circle("line", x, y, r)
  if ST.flash > 0 then
    local p = (lt.getTime() * 1.5) % 1
    setc(COL.red, a * (1 - p) * 0.8)
    lg.circle("line", x, y, r * (1 + 0.6 * p))
  end
  if ST.unseen > 0 then
    local br = math.max(8 * u, r * 0.34)
    local bx, by = x + r * 0.72, y - r * 0.72
    setc(COL.red, a); lg.circle("fill", bx, by, br)
    local f = getFont(br * 1.1)
    local s = ST.unseen > 99 and "99+" or tostring(ST.unseen)
    lg.setFont(f); setc({ 1, 1, 1, 1 }, a)
    lg.print(s, floor(bx - f:getWidth(s) / 2), floor(by - f:getHeight() / 2))
  end
end

local function stext(f, str, x, y, c, a, u)
  lg.setFont(f)
  setc({ 0, 0, 0, 0.45 }, a); lg.print(str, floor(x), floor(y + 1.5 * u))
  setc(c, a); lg.print(str, floor(x), floor(y))
end

local function chunky(x, y, w, h, col, a, u, pressed, radius)
  radius = radius or 7 * u
  local off = pressed and 1 * u or 3 * u
  setc({ col[1] * 0.5, col[2] * 0.5, col[3] * 0.5 }, a); rr("fill", x, y + 3 * u, w, h, radius)
  setc(col, a); rr("fill", x, y + (3 * u - off), w, h, radius)
end

local BTN_COL = { copylog = COL.acc, analyze = COL.amber, clear = COL.red, copyan = COL.acc,
                  back = COL.amber, resetpos = COL.red, close = COL.red, winround = COL.ok, winante = COL.amber }
local CHIP_COL = { [1] = COL.acc, [3] = COL.ok, [4] = COL.amber, [5] = COL.red }

local function drawBtn(R, b, a, pressed)
  local u, f = R.u, ST.uf
  local fh = b.h - 3 * u
  local dy = pressed and 2 * u or 0
  if b.title then
    chunky(b.x, b.y, b.w, fh, BTN_COL[b.id], a, u, pressed, 6 * u)
    setc({ 1, 1, 1, 1 }, a); lg.setLineWidth(2 * u)
    local cx, cy, q = b.x + b.w / 2, b.y + fh / 2 + dy, b.w * 0.22
    lg.line(cx - q, cy - q, cx + q, cy + q); lg.line(cx - q, cy + q, cx + q, cy - q)
    return
  end
  local sel
  if b.chip then sel = CFG.filter == b.rank elseif b.tab then sel = viewTab(ST.view) == b.view end
  local toggle = b.chip or b.tab
  local col = toggle and (sel and (b.chip and CHIP_COL[b.rank] or COL.acc) or COL.bar2) or (BTN_COL[b.id] or COL.bar2)
  chunky(b.x, b.y, b.w, fh, col, a * ((toggle and not sel) and 0.8 or 1), u, pressed, toggle and fh / 2 or 7 * u)
  local label = fit(f, b.label, b.w - 8 * u)
  stext(f, label, b.x + (b.w - f:getWidth(label)) / 2, b.y + (fh - f:getHeight()) / 2 + dy,
        (toggle and not sel) and COL.dim or { 1, 1, 1 }, a, u)
end

local function drawDoc(R, view, ver, getBlocks, a)
  local lf = getFont(CFG.font_size * R.u)
  local pad = 8 * R.u
  local width = floor(R.cw - 2 * pad - 6 * R.u)
  local fh = lf:getHeight()
  local now = lt.getTime()
  local lay = ST.lay[view]
  local stale = not lay or lay.fh ~= fh or lay.width ~= width or lay.filter ~= CFG.filter or lay.font ~= lf
  if stale or (lay.ver ~= ver and now - lay.t > 0.15) then
    local fkey = fh .. ":" .. width
    local blocks = getBlocks()
    local nl = { fh = fh, width = width, filter = CFG.filter, font = lf, ver = ver, t = now, items = {}, lh = floor(fh * 1.1 + 0.5) }
    local y, gap = 0, 3 * R.u
    local items = nl.items
    for _, b in ipairs(blocks) do
      if b.wk ~= fkey then
        local _, lines = lf:getWrap(b.text, width)
        if #lines == 0 then lines = { "" } end
        b.lines, b.wk = lines, fkey
      end
      local h = #b.lines * nl.lh + gap
      items[#items + 1] = { b = b, y = y, h = h }
      y = y + h
    end
    nl.total = y + gap
    ST.lay[view] = nl
    lay = nl
  end
  ST.total[view] = lay.total
  local top, bot, sc = R.cy, R.cy + R.chgt, ST.scroll[view]
  lg.setFont(lf)
  local items, lh, redh = lay.items, lay.lh, R.u
  for i = 1, #items do
    local it = items[i]
    local iy = top + it.y - sc
    if iy > bot then break end
    if iy + it.h >= top then
      local b = it.b
      if b.rank and b.rank >= 5 then
        setc(COL.red, 0.10 * a); lg.rectangle("fill", R.cx + 2 * R.u, iy, R.cw - 4 * R.u, it.h - redh)
      end
      setc(b.color or COL.txt, a)
      local lines = b.lines
      for k = 1, #lines do lg.print(lines[k], floor(R.cx + pad), floor(iy + (k - 1) * lh)) end
    end
  end
end

local function drawSettings(R, a)
  local uf, u = ST.uf, R.u
  ST.total.settings = #SROWS * 36 * u + 12 * u
  for i, row in ipairs(SROWS) do
    local ry, rh, mx, px, bs = sRowGeom(R, i)
    if ry + rh > R.cy and ry < R.cy + R.chgt then
      setc(COL.line, a); lg.setLineWidth(1)
      lg.line(R.cx + 10 * u, ry + rh, R.cx + R.cw - 10 * u, ry + rh)
      stext(uf, row.label, R.cx + 14 * u, ry + (rh - uf:getHeight()) / 2, COL.txt, a, u)
      if row.toggle then
        local on = CFG[row.key]
        local tw, th = 48 * u, 24 * u
        local tx, ty = R.cx + R.cw - 14 * u - tw, ry + (rh - th) / 2
        setc({ 0, 0, 0, 0.35 }, a); rr("fill", tx, ty + 2 * u, tw, th, th / 2)
        setc(on and COL.ok or COL.bar2, a); rr("fill", tx, ty, tw, th, th / 2)
        setc({ 1, 1, 1, 1 }, a); lg.circle("fill", on and (tx + tw - th / 2) or (tx + th / 2), ty + th / 2, th / 2 - 3 * u)
      else
        local by = ry + (rh - bs) / 2
        for k = 1, 2 do
          local bx = k == 1 and mx or px
          chunky(bx, by, bs, bs - 3 * u, k == 1 and COL.red or COL.ok, a, u, false, 6 * u)
          setc({ 1, 1, 1, 1 }, a); lg.setLineWidth(2 * u)
          local cx, cy, q = bx + bs / 2, by + (bs - 3 * u) / 2, bs * 0.2
          lg.line(cx - q, cy, cx + q, cy)
          if k == 2 then lg.line(cx, cy - q, cx, cy + q) end
        end
        local sv = string.format(row.fmt or "%d", row.fmt and CFG[row.key] or floor(CFG[row.key] + 0.5))
        stext(uf, sv, mx + bs + (56 * u - uf:getWidth(sv)) / 2, ry + (rh - uf:getHeight()) / 2, COL.amber, a, u)
      end
    end
  end
end

local function drawCheats(R, a)
  local u, f = R.u, ST.uf
  local x0, W = R.cx + 12 * u, R.cw - 24 * u - 8 * u
  for _, it in ipairs(cheatLayout(R)) do
    local ry = R.cy + it.y - ST.scroll.cheats
    if ry + it.h >= R.cy and ry <= R.cy + R.chgt then
      local row = it.row
      if row.kind == "header" then
        stext(f, row.label:upper(), x0, ry + (it.h - f:getHeight()) / 2, COL.acc, a, u)
        setc(COL.line, a); lg.setLineWidth(1)
        lg.line(R.cx + 10 * u, ry + it.h - 2 * u, R.cx + R.cw - 10 * u, ry + it.h - 2 * u)
      elseif row.kind == "info" then
        local text = type(row.text) == "function" and row.text() or row.text
        stext(f, fit(f, text, W), x0, ry + (it.h - f:getHeight()) / 2, COL.dim, a, u)
      else
        if row.label then stext(f, fit(f, row.label, W), x0, ry + 2 * u, COL.txt, a, u) end
        local ctrls = cheatCtrls(R, it)
        for _, c in ipairs(ctrls) do
          chunky(c.x, c.y, c.w, c.h - 3 * u, c.col, a, u, false, 6 * u)
          local label = fit(f, c.label, c.w - 6 * u)
          stext(f, label, c.x + (c.w - f:getWidth(label)) / 2, c.y + (c.h - 3 * u - f:getHeight()) / 2, { 1, 1, 1 }, a, u)
        end
        local v = ctrls.value
        if v then
          setc({ 0, 0, 0, 0.3 }, a); rr("fill", v.x, v.y, v.w, v.h - 3 * u, 6 * u)
          local text
          if row.kind == "step" then
            local ok, t = pcall(row.get)
            text = ok and t or "-"
          else
            local list = getList(row)
            local item = list[pickIdx(row, list)]
            text = item and item.label or "-"
          end
          text = fit(f, text, v.w - 8 * u)
          stext(f, text, v.x + (v.w - f:getWidth(text)) / 2, v.y + (v.h - 3 * u - f:getHeight()) / 2, COL.amber, a, u)
        end
      end
    end
  end
end

local function drawWindow()
  local t = ST.openT
  local a = t * t * (3 - 2 * t)
  local R = compute()
  local u = R.u
  local f = getFont(12 * u)
  ST.uf = f
  ST.vh = R.chgt
  local ba = a * CFG.win_alpha
  local x, y, w, h = R.x, R.y, R.w, R.h

  setc({ 0, 0, 0, 0.4 }, a); rr("fill", x, y + 6 * u, w, h, 12 * u)
  setc(COL.edge, ba); rr("fill", x, y, w, h, 12 * u)
  setc(COL.bg, ba); rr("fill", x + 3 * u, y + 3 * u, w - 6 * u, h - 6 * u, 10 * u)
  setc(COL.bar, ba)
  rr("fill", x + 3 * u, y + 3 * u, w - 6 * u, R.th - 3 * u, 10 * u)
  lg.rectangle("fill", x + 3 * u, y + R.th - 10 * u, w - 6 * u, 10 * u)
  rr("fill", x + 3 * u, y + h - R.bh, w - 6 * u, R.bh - 3 * u, 10 * u)
  lg.rectangle("fill", x + 3 * u, y + h - R.bh, w - 6 * u, 10 * u)
  setc({ 0, 0, 0, 0.35 }, ba)
  lg.rectangle("fill", x + 3 * u, y + R.th, w - 6 * u, 2 * u)
  lg.rectangle("fill", x + 3 * u, y + h - R.bh - 2 * u, w - 6 * u, 2 * u)

  local title = "Debug Remake"
  local ty = y + (R.th - f:getHeight()) / 2
  local padx = 10 * u
  local bw = f:getWidth(title) + 2 * padx
  local bh = math.min(f:getHeight() + 8 * u, R.th - 8 * u)
  local bx, by = x + 12 * u, y + (R.th - bh) / 2
  chunky(bx, by, bw, bh - 3 * u, COL.ok, a, u, false, 6 * u)
  stext(f, title, bx + padx, by + (bh - 3 * u - f:getHeight()) / 2, { 1, 1, 1 }, a, u)
  local cs = string.format("E:%d W:%d", L.cnt.ERROR, L.cnt.WARN)
  local tx = bx + bw + 12 * u
  if tx + f:getWidth(cs) < x + w - 2 * 24 * u - 30 * u then
    stext(f, cs, tx, ty, L.cnt.ERROR > 0 and COL.red or (L.cnt.WARN > 0 and COL.amber or COL.dim), a, u)
  end
  for _, b in ipairs(R.btns) do
    drawBtn(R, b, a, ST.drag and ST.drag.type == "btn" and ST.drag.id == b.id)
  end

  lg.setScissor(floor(R.cx), floor(R.cy), floor(R.cw) + 1, floor(R.chgt) + 1)
  if ST.view == "log" then
    drawDoc(R, "log", L.ver, function()
      local out = {}
      for _, e in ipairs(L.entries) do if e.rank >= CFG.filter then out[#out + 1] = e end end
      return out
    end, a)
  elseif ST.view == "analysis" then
    local an = analyze()
    drawDoc(R, "analysis", an.ver, function() return an.blocks end, a)
  elseif ST.view == "cheats" then
    drawCheats(R, a)
  else
    drawSettings(R, a)
  end

  local total, vh = ST.total[ST.view] or 0, R.chgt
  local fade = clamp(1 - (lt.getTime() - ST.lastScroll - 0.6) / 0.8, 0, 1)
  if total > vh and fade > 0 then
    local th = math.max(24 * u, vh * vh / total)
    local py = R.cy + (vh - th) * clamp(ST.scroll[ST.view] / (total - vh), 0, 1)
    setc(COL.edge, a * fade); rr("fill", R.cx + R.cw - 8 * u, py, 4 * u, th, 2 * u)
  end

  if ST.view == "log" and not ST.follow then
    local s = 34 * u
    local cx, cy = R.cx + R.cw - s / 2 - 10 * u, R.cy + R.chgt - s / 2 - 10 * u
    setc({ 0, 0, 0, 0.4 }, a); lg.circle("fill", cx, cy + 3 * u, s / 2)
    setc(COL.acc, a); lg.circle("fill", cx, cy, s / 2)
    setc({ 1, 1, 1, 1 }, a)
    lg.polygon("fill", cx - s * 0.2, cy - s * 0.1, cx + s * 0.2, cy - s * 0.1, cx, cy + s * 0.15)
  end

  if ST.toast then
    local age = lt.getTime() - ST.toast.t
    if age < 1.6 then
      local ta = a * clamp(math.min(age / 0.15, (1.6 - age) / 0.4), 0, 1)
      local tw, th = f:getWidth(ST.toast.text) + 28 * u, f:getHeight() + 14 * u
      local bx, by = R.cx + (R.cw - tw) / 2, R.cy + R.chgt - th - 10 * u
      chunky(bx, by, tw, th - 3 * u, COL.ok, ta, u, false, 8 * u)
      stext(f, ST.toast.text, bx + 14 * u, by + (th - 3 * u - f:getHeight()) / 2, { 1, 1, 1 }, ta, u)
    else
      ST.toast = nil
    end
  end
  lg.setScissor()

  setc(COL.dim, a * 0.9); lg.setLineWidth(1.5 * u)
  local gx, gy = x + w - 6 * u, y + h - 6 * u
  for i = 1, 3 do lg.line(gx - i * 4 * u, gy, gx, gy - i * 4 * u) end
end

local function drawOverlay()
  lg.push("all")
  lg.origin(); lg.setCanvas(); lg.setShader(); lg.setScissor()
  lg.setBlendMode("alpha"); lg.setColorMask(true, true, true, true); lg.setLineStyle("smooth")
  if ST.openT > 0.01 then drawWindow() end
  drawIcon()
  lg.pop()
end

-- [update]
local function updateOverlay(dt)
  dt = math.min(dt, 0.1)
  ST.dt = dt
  if ST.pendingAnte and G and G.GAME and G.STATES and (G.STATE == G.STATES.SHOP or G.STATE == G.STATES.BLIND_SELECT) then
    ST.pendingAnte = nil
    pcall(advanceAnte)
  end
  local now = lt.getTime()
  local u = U()
  local sw, sh = lg.getDimensions()
  local r = CFG.icon_size * u / 2
  local tx = r + clamp(CFG.icon_fx, 0, 1) * (sw - 2 * r)
  local ty = r + clamp(CFG.icon_fy, 0, 1) * (sh - 2 * r)
  if not ST.ix then ST.ix, ST.iy = tx, ty end
  if not (ST.drag and ST.drag.type == "icon" and ST.drag.moved) then
    local k = 1 - math.exp(-dt * 16)
    ST.ix = ST.ix + (tx - ST.ix) * k
    ST.iy = ST.iy + (ty - ST.iy) * k
  end
  local target = ST.open and 1 or 0
  ST.openT = ST.openT + (target - ST.openT) * (1 - math.exp(-dt * 16))
  if math.abs(target - ST.openT) < 0.01 then ST.openT = target end
  if ST.flash > 0 then ST.flash = ST.flash - dt end
  local active = ST.open or ST.drag or ST.flash > 0 or (now - ST.lastTouch) < 3
  local ta = active and 1 or clamp(CFG.icon_idle_alpha, 0.1, 1)
  ST.ia = ST.ia + (ta - ST.ia) * (1 - math.exp(-dt * 8))

  if ST.openT > 0 then
    local v = ST.view
    local pos = ST.scroll[v]
    local maxs = math.max(0, (ST.total[v] or 0) - ST.vh)
    if not (ST.drag and ST.drag.type == "scroll" and ST.drag.moved) then
      if v == "log" and ST.follow then
        pos = pos + (maxs - pos) * math.min(1, dt * 12)
        if math.abs(maxs - pos) < 0.5 then pos = maxs end
        ST.vel = 0
      else
        pos = pos + ST.vel * dt
        ST.vel = ST.vel * math.exp(-dt * 4.5)
        if math.abs(ST.vel) < 5 then ST.vel = 0 end
        if pos < 0 then pos = pos * (1 - math.min(1, dt * 14)); ST.vel = 0
        elseif pos > maxs then pos = pos + (maxs - pos) * math.min(1, dt * 14); ST.vel = 0 end
        if v == "log" and ST.vel == 0 and pos >= maxs - 2 and not ST.drag then ST.follow = true end
      end
      ST.scroll[v] = pos
    end
  end
end

-- [install hooks]
local function fail(where, err)
  ST.fails = ST.fails + 1
  if ST.fails <= 3 then pcall(push, "ERROR", "[DebugRemake] " .. where .. ": " .. tostring(err)) end
  if ST.fails > 20 then ST.dead = true end
end

local o_update = love.update
love.update = function(dt, ...)
  if not ST.dead then
    local ok, err = pcall(updateOverlay, dt)
    if not ok then fail("update", err) end
  end
  if o_update then return o_update(dt, ...) end
end

local o_draw = love.draw
love.draw = function(...)
  if o_draw then o_draw(...) end
  if ST.dead then return end
  local d0 = lg.getStackDepth()
  local ok, err = pcall(drawOverlay)
  if not ok then
    while lg.getStackDepth() > d0 do pcall(lg.pop) end
    fail("draw", err)
  end
end

local function hookInput(name, fn)
  local o = love[name]
  love[name] = function(...)
    if not ST.dead then
      local ok, consumed = pcall(fn, ...)
      if not ok then fail(name, consumed)
      elseif consumed then return end
    end
    if o then return o(...) end
  end
end

hookInput("mousepressed", onPress)
hookInput("mousemoved", onMove)
hookInput("mousereleased", onRelease)
hookInput("wheelmoved", onWheel)
hookInput("keypressed", function(key)
  if key == "f8" then
    ST.open = not ST.open
    if ST.open then ST.unseen = 0; ST.follow = true end
    return true
  end
end)

local swallow = {}
local function overlayHit(x, y)
  local u = U()
  local r = CFG.icon_size * u / 2
  if ST.ix and (x - ST.ix) ^ 2 + (y - ST.iy) ^ 2 <= (r * 1.15) ^ 2 then return true end
  if ST.open and ST.openT > 0.5 then
    local R = compute()
    return inRect(x, y, R.x - 12 * u, R.y - 12 * u, R.w + 24 * u, R.h + 24 * u)
  end
  return false
end
hookInput("touchpressed", function(id, x, y)
  if overlayHit(x, y) then swallow[id] = true; return true end
end)
hookInput("touchmoved", function(id) return swallow[id] end)
hookInput("touchreleased", function(id)
  if swallow[id] then swallow[id] = nil; return true end
end)

-- [mod page (Steamodded)]
if mod.id then
  mod.custom_ui = function(nodes)
    pcall(function()
      local at = ICON_ATLAS
      if not (at and at.image) and G.ASSET_ATLAS then at = G.ASSET_ATLAS["dbgr_modicon"] end
      for i = #nodes, 1, -1 do nodes[i] = nil end
      if at and at.image then
        nodes[#nodes + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.12 }, nodes = {
          { n = G.UIT.O, config = { object = Sprite(0, 0, 1.6, 1.6, at, { x = 0, y = 0 }) } } } }
      end
      nodes[#nodes + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.1 }, nodes = {
        { n = G.UIT.T, config = { text = "DebugPlus but better?!", scale = 0.42, colour = G.C.UI.TEXT_LIGHT, shadow = true } } } }
    end)
  end
end

-- [config tab (Steamodded)]
if mod.id then
  mod.config_tab = function()
    local function slider(label, key, min, max, dec)
      return create_slider({ label = label, w = 4, h = 0.4, text_scale = 0.3, label_scale = 0.3,
        ref_table = CFG, ref_value = key, min = min, max = max, decimal_places = dec or 0 })
    end
    return { n = G.UIT.ROOT, config = { align = "cm", padding = 0.05, colour = G.C.CLEAR }, nodes = {
      slider("Icon size", "icon_size", 32, 120),
      slider("Log font size", "font_size", 9, 28),
      slider("UI scale", "ui_scale", 0.6, 2.0, 1),
      slider("Window opacity", "win_alpha", 0.3, 1.0, 2),
      slider("Max log lines", "max_lines", 100, 3000),
      create_toggle({ label = "Snap icon to edge", ref_table = CFG, ref_value = "snap_edges" }),
      create_toggle({ label = "Auto-open on error", ref_table = CFG, ref_value = "auto_open_error" }),
      create_toggle({ label = "Capture print()", ref_table = CFG, ref_value = "capture_print" }),
      create_toggle({ label = "Merge repeated logs", ref_table = CFG, ref_value = "collapse_dupes" }),
    } }
  end
end

loadPrev()
push("INFO", "[DebugRemake] Active. Tap the icon to open the live log and cheat menu.")
