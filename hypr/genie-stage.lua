-- Genie Stage: a layout mode of a whole monitor (SUPER+L). Each of its workspaces
-- is a stage whose windows float; the shell plugin draws the strip.
-- Loaded at runtime by Service.qml, which sets genie_stage_dir first. A config
-- reload starts a fresh Lua state, and the service loads this file again.
if genie_stage_loaded then
  return
end
genie_stage_loaded = true

local TAG = "genie-stage"
local SLOTS = 10 -- Omarchy gives every monitor a block of ten workspaces
-- Width of the strip on a monitor; matches stripWidth in StripWindow.qml.
local function strip_for(monitor)
  return math.min(160, math.floor(monitor.width / monitor.scale * 0.1 + 0.5))
end
local STATE = os.getenv("HOME") .. "/.local/state/omarchy/genie-stage-monitors"
-- Visible strip width per monitor name, kept up to date by the shell plugin.
genie_stage_strip = type(genie_stage_strip) == "table" and genie_stage_strip or {}

local function strip_width(monitor)
  return genie_stage_strip[monitor.name] or strip_for(monitor)
end

local function monitor_key(monitor)
  local description = monitor.description
  return description ~= nil and description ~= "" and description or monitor.name
end

local enabled = {} -- monitors in stage mode, by description
do
  local file = io.open(STATE)
  if file then
    for line in file:lines() do
      enabled[line] = true
    end
    file:close()
  end
end

local function save_enabled()
  local file = assert(io.open(STATE, "w"))
  for description in pairs(enabled) do
    file:write(description, "\n")
  end
  file:close()
  hl.dispatch(hl.dsp.event("genie-stage:modes"))
end

local function on_stage_monitor(monitor)
  return monitor ~= nil and enabled[monitor_key(monitor)] == true
end

local function free_stage(monitor)
  local active = monitor.active_workspace
  local base = math.floor(((active and active.id or 1) - 1) / SLOTS) * SLOTS
  for id = base + 1, base + SLOTS do
    if #hl.get_workspace_windows(tostring(id)) == 0 then
      -- Pinned, so a stage created while a window is mid-drag does not open next door.
      hl.workspace_rule({ workspace = tostring(id), monitor = monitor.name })
      return id
    end
  end
end

-- Remove the tags starting with prefix, returning the geometry the last one held.
local function take_geometry(window, prefix)
  local saved
  for _, tag in ipairs(window.tags or {}) do
    local x, y, w, h = tag:match("^" .. prefix .. "_(-?%d+)_(-?%d+)_(%d+)_(%d+)%*?$")
    if x then
      saved = { x = tonumber(x), y = tonumber(y), w = tonumber(w), h = tonumber(h) }
      hl.dispatch(hl.dsp.window.tag({ tag = "-" .. tag:gsub("%*$", ""), window = window }))
    end
  end
  return saved
end

local function tag_geometry(window, prefix)
  local tag = string.format("+%s_%d_%d_%d_%d", prefix,
    math.floor(window.at.x), math.floor(window.at.y), math.floor(window.size.x), math.floor(window.size.y))
  hl.dispatch(hl.dsp.window.tag({ tag = tag, window = window }))
end

local function set_geometry(window, x, y, w, h)
  hl.dispatch(hl.dsp.window.resize({ x = w, y = h, relative = false, window = window }))
  hl.dispatch(hl.dsp.window.move({ x = x, y = y, window = window }))
end

-- Float a tiled window where it was the last time this monitor was a stage, or
-- at a comfortable size beside the strip. Windows already floating (dialogs, apps
-- with their own rules) are left as they are.
local function float_on_stage(window, step)
  local monitor = window.monitor
  if window.floating or (window.fullscreen or 0) ~= 0 then
    return
  end

  local reserved = monitor.reserved or {}
  local left, top = math.max(strip_for(monitor), reserved.left or 0), reserved.top or 0
  local screen = math.floor(monitor.width / monitor.scale)
  local width = screen - left - (reserved.right or 0)
  local height = math.floor(monitor.height / monitor.scale) - top - (reserved.bottom or 0)
  local w, h = math.floor(width * 0.94), math.floor(height * 0.92)
  local x = monitor.x + left + 6 + (step or 0) % 3 * 24 -- close beside the strip
  local y = monitor.y + top + math.floor((height - h) / 2) + (step or 0) % 3 * 16

  local saved = take_geometry(window, "gspos")
  if saved and saved.x + saved.w > monitor.x and saved.x < monitor.x + screen then
    x, y, w, h = saved.x, saved.y, saved.w, saved.h
  end

  hl.dispatch(hl.dsp.window.tag({ tag = "+" .. TAG, window = window }))
  hl.dispatch(hl.dsp.window.float({ action = "on", window = window }))
  set_geometry(window, x, y, w, h)
end

-- Tile a window the mode floated, and only those.
local function unfloat(window)
  for _, tag in ipairs(window.tags or {}) do
    if tag == TAG then
      take_geometry(window, "gszoom")
      take_geometry(window, "gspos")
      tag_geometry(window, "gspos")
      hl.dispatch(hl.dsp.window.tag({ tag = "-" .. TAG, window = window }))
      hl.dispatch(hl.dsp.window.float({ action = "off", window = window }))
    end
  end
end

local function shares_stage_with_other_app(window)
  for _, other in ipairs(hl.get_workspace_windows(tostring(window.workspace.id))) do
    if other.address ~= window.address and other.class ~= window.class then
      return true
    end
  end
  return false
end

local function move_to_own_stage(window, follow)
  local id = free_stage(window.monitor)
  if id then
    hl.dispatch(hl.dsp.window.move({ workspace = tostring(id), follow = follow, window = window }))
  end
end

-- As on macOS: another app opens on its own stage, more windows of the same app
-- and dialogs join the current one.
hl.on("window.open", function(window)
  if not on_stage_monitor(window.monitor) or not window.workspace or window.workspace.id < 1 or window.floating then
    return
  end

  local crowded = shares_stage_with_other_app(window)
  float_on_stage(window)
  if crowded then
    move_to_own_stage(window, true)
  end
end)

local holding = false -- left button down: a drag may still be going on

-- Float a window on the stage monitor, and tile one we floated that has left it.
local function settle(window)
  if not window.workspace or window.workspace.id < 1 then
    return
  end

  if on_stage_monitor(window.monitor) then
    float_on_stage(window)
  else
    unfloat(window)
  end
end

hl.on("window.move_to_workspace", function(window)
  hl.timer(function()
    if not holding then
      settle(window)
    end
  end, { type = "oneshot", timeout = 50 })
end)

function genie_stage_split()
  local window = hl.get_active_window()
  if window and on_stage_monitor(window.monitor) then
    move_to_own_stage(window, true)
  end
end
o.bind("SUPER + SHIFT + U", "Move window to its own stage", genie_stage_split)

-- Drag a window onto the strip to give it a stage of its own, as on macOS.
-- Hyprland has no drag-ended event, so positions are noted when the left button
-- goes down and compared when it comes up over the strip.
local grabbed = {}
local grabbed_on = nil -- stage monitor the button went down on
local zone = 0 -- strip width at that moment

local function stage_monitor_at(point)
  for _, monitor in ipairs(hl.get_monitors()) do
    if on_stage_monitor(monitor) and point
        and point.x >= monitor.x and point.x < monitor.x + monitor.width / monitor.scale
        and point.y >= monitor.y and point.y < monitor.y + monitor.height / monitor.scale then
      return monitor
    end
  end
end

local function stage_windows(monitor)
  local workspace = monitor and monitor.active_workspace
  return workspace and hl.get_workspace_windows(tostring(workspace.id)) or {}
end

local function note_positions()
  holding = true
  grabbed_on = stage_monitor_at(hl.get_cursor_pos())
  zone = grabbed_on and strip_width(grabbed_on) or 0
  hl.dispatch(hl.dsp.event("genie-stage:hold")) -- the strip holds still meanwhile
  grabbed = {}
  for _, window in ipairs(stage_windows(grabbed_on)) do
    grabbed[window.address] = { x = window.at.x, y = window.at.y, w = window.size.x, h = window.size.y }
  end
end

-- Fill the stage beside the strip at its default width, or go back. The previous
-- geometry rides on the window as a tag, so a config reload does not lose it.
function genie_stage_zoom(window)
  local monitor = window.monitor
  if (window.fullscreen or 0) ~= 0 then
    hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "unset", window = window }))
  end

  local top = (monitor.reserved or {}).top or 0
  local x, y = monitor.x + strip_for(monitor) + 6, monitor.y + top + 12
  local w = math.floor(monitor.width / monitor.scale) - strip_for(monitor) - 6 - 12
  local h = math.floor(monitor.height / monitor.scale) - top - 24

  local saved = take_geometry(window, "gszoom")

  -- Still filling the stage: restore. Moved or resized since: fill it again.
  local filled = window.at.x == x and window.at.y == y and window.size.x == w and window.size.y == h
  if filled and saved then
    x, y, w, h = saved.x, saved.y, saved.w, saved.h
  else
    tag_geometry(window, "gszoom")
  end

  set_geometry(window, x, y, w, h)
end

-- Double-click a window's top strip to fill the stage, again to restore. Works
-- for any app, with or without a title bar; Omarchy already ignores the maximize
-- requests apps send themselves. Terminals are left out: their top line is text.
local HEADER = 44
local armed = nil

local function is_terminal(window)
  for _, tag in ipairs(window.tags or {}) do
    if tag == "terminal" or tag == "terminal*" then
      return true
    end
  end
  return false
end

local function header_click(monitor, cursor)
  local window = hl.get_active_window()
  local strip = strip_width(monitor)
  if not window or not on_stage_monitor(window.monitor) or is_terminal(window)
      or cursor.x < math.max(window.at.x, monitor.x + strip) or cursor.x >= window.at.x + window.size.x
      or cursor.y < window.at.y or cursor.y >= window.at.y + HEADER then
    armed = nil
    return
  end

  if armed and armed.address == window.address
      and math.abs(cursor.x - armed.x) < 8 and math.abs(cursor.y - armed.y) < 8 then
    armed = nil
    genie_stage_zoom(window)
    return
  end

  local click = { address = window.address, x = cursor.x, y = cursor.y }
  armed = click
  hl.timer(function()
    if armed == click then
      armed = nil
    end
  end, { type = "oneshot", timeout = 400 })
end

local function drop()
  holding = false
  -- Released a moment later, once a dropped window has been dealt with.
  hl.timer(function()
    hl.dispatch(hl.dsp.event("genie-stage:release"))
  end, { type = "oneshot", timeout = 150 })
  local monitor = grabbed_on
  local cursor = hl.get_cursor_pos()
  local noted = grabbed
  grabbed = {}
  if not monitor or not cursor then
    return
  end

  -- The strip narrows as a window nears it; keep the wider drop zone.
  local strip = math.max(zone, strip_width(monitor))
  local over_strip = cursor.x >= monitor.x and cursor.x < monitor.x + strip
  header_click(monitor, cursor)

  -- Let Hyprland finish the drag first. Windows are looked up by address, as a
  -- wide one dragged left already counts as being on the neighbouring monitor.
  hl.timer(function()
    for _, window in ipairs(hl.get_windows()) do
      local before = noted[window.address]
      -- Moved but not resized: resizing from the left edge also shifts it.
      if before and window.floating and window.size.x == before.w and window.size.y == before.h
          and (window.at.x ~= before.x or window.at.y ~= before.y) then
        if over_strip then
          -- Back where it was picked up, then off to a stage of its own.
          hl.dispatch(hl.dsp.window.move({ x = before.x, y = before.y, window = window }))
          local id = free_stage(monitor)
          if id then
            hl.dispatch(hl.dsp.window.move({ workspace = tostring(id), follow = false, window = window }))
          end
        else
          settle(window)
        end
      end
    end
  end, { type = "oneshot", timeout = 20 })
end

local watch = { non_consuming = true, ignore_mods = true, transparent = true }
hl.bind("mouse:272", note_positions, watch)
hl.bind("mouse:272", drop, { release = true, non_consuming = true, ignore_mods = true, transparent = true })

-- Turn the mode on or off for one monitor. Windows stay on their workspaces.
function genie_stage_set(name, on)
  for _, monitor in ipairs(hl.get_monitors()) do
    if monitor.name == name then
      enabled[monitor_key(monitor)] = on or nil
      save_enabled()

      local count = {}
      for _, window in ipairs(hl.get_windows()) do
        local id = window.workspace and window.workspace.id or 0
        if window.monitor and window.monitor.name == name and id > 0 then
          if on then
            float_on_stage(window, count[id])
            count[id] = (count[id] or 0) + 1
          else
            unfloat(window)
          end
        end
      end
    end
  end
end

-- Quoted for the shell that runs the binding.
local toggle = "'" .. (genie_stage_dir:gsub("'", "'\\''")) .. "/bin/layout-toggle'"
o.rebind("SUPER + L", "Cycle workspace layout", toggle)
o.rebind("SUPER + ALT + L", "Cycle workspace layout back", toggle .. " back")

-- SUPER+UP/DOWN walk the strip on a stage monitor (the plugin flies the windows);
-- elsewhere they keep Omarchy's focus movement.
function genie_stage_arrow(step, direction)
  local monitor = hl.get_active_monitor()
  if on_stage_monitor(monitor) then
    hl.dispatch(hl.dsp.event("genie-stage:step:" .. monitor.name .. ":" .. step))
  else
    hl.dispatch(hl.dsp.focus({ direction = direction }))
  end
end
o.rebind("SUPER + UP", "Previous stage, or focus window above", function() genie_stage_arrow(-1, "u") end)
o.rebind("SUPER + DOWN", "Next stage, or focus window below", function() genie_stage_arrow(1, "d") end)

-- The plugin draws its own flight; its overlay must not fade in.
hl.layer_rule({ match = { namespace = "^genie-stage-fly$" }, no_anim = true, animation = "none" })

-- Real windows are hidden while their copies fly. A tag and a rule, so removing
-- the tag gives back whatever opacity the window had.
o.window({ tag = "genie-stage-hidden" }, { opacity = "0 override 0 override" })
