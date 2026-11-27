local wezterm = require 'wezterm'
local config = wezterm.config_builder()

-- GNOME draws no title bar for Wayland clients, so WezTerm paints an extra bar of its own above the tabs that also pushes the window below the panel; through XWayland GNOME draws its normal title bar and handles move, maximize and tiling
config.enable_wayland = false
config.window_background_opacity = 0.85
config.color_scheme = 'Tokyo Night'
config.use_fancy_tab_bar = false
config.tab_max_width = 64
config.enable_scroll_bar = true
-- Independent of the login shell, which user-workstation resets to /bin/bash on every deploy; no -l, like GNOME Terminal
config.default_prog = { '/usr/bin/zsh' }

local function vulkan_gpu()
  if not wezterm.gui then
    return nil
  end
  local discrete
  for _, gpu in ipairs(wezterm.gui.enumerate_gpus()) do
    if gpu.backend == 'Vulkan' and gpu.device_type == 'IntegratedGpu' then
      return gpu
    end
    if gpu.backend == 'Vulkan' and gpu.device_type == 'DiscreteGpu' and not discrete then
      discrete = gpu
    end
  end
  return discrete
end

local gpu = vulkan_gpu()
if gpu then
  config.front_end = 'WebGpu'
  config.webgpu_preferred_adapter = gpu
end

local notice, notice_until = nil, 0

local function notify(message)
  notice = message
  notice_until = os.time() + 3
end

local function first_line(path)
  local file = io.open(path, 'r')
  if not file then
    return nil
  end
  local line = file:read('l')
  file:close()
  return line
end

local git_cache = {}

local function git_info(path)
  local cached = git_cache[path]
  if cached and cached.expires > os.time() then
    return cached.repo, cached.branch
  end
  local repo, branch
  local dir = path
  while dir and dir ~= '' do
    local head = first_line(dir .. '/.git/HEAD')
    if head then
      repo = dir:match('([^/]+)$')
    else
      local linked = (first_line(dir .. '/.git') or ''):match('^gitdir: (.+)$')
      if linked then
        if not linked:match('^/') then
          linked = dir .. '/' .. linked
        end
        head = first_line(linked .. '/HEAD')
        repo = linked:match('([^/]+)/%.git/worktrees/') or dir:match('([^/]+)$')
      end
    end
    if head then
      branch = head:match('^ref: refs/heads/(.+)$') or head:sub(1, 7)
      break
    end
    dir = dir:match('^(.*)/[^/]*$')
  end
  git_cache[path] = { repo = repo, branch = branch, expires = os.time() + 5 }
  return repo, branch
end

local function short_path(path)
  if path == wezterm.home_dir then
    return '~'
  end
  return (path:gsub('^' .. wezterm.home_dir:gsub('%p', '%%%0'), '~'))
end

wezterm.on('format-tab-title', function(tab, tabs, panes, cfg, hover, max_width)
  local title = tab.tab_title
  if not title or title == '' then
    local cwd = tab.active_pane.current_working_dir
    local repo, branch
    if cwd then
      repo, branch = git_info(cwd.file_path)
    end
    if repo then
      title = repo .. ':' .. branch
    elseif cwd then
      title = short_path(cwd.file_path):match('([^/]+)$')
    else
      title = tab.active_pane.title
    end
  end
  local unseen = ''
  for _, pane in ipairs(tab.panes) do
    if pane.has_unseen_output then
      unseen = '● '
    end
  end
  return wezterm.truncate_right(' ' .. (tab.tab_index + 1) .. ': ' .. unseen .. title .. ' ', max_width)
end)

local function status_text()
  if notice and os.time() < notice_until then
    return notice
  end
  return ''
end

local bookmarks_file = wezterm.config_dir .. '/bookmarks'

local function read_bookmarks()
  local bookmarks = {}
  local file = io.open(bookmarks_file, 'r')
  if file then
    for line in file:lines() do
      if line ~= '' then
        table.insert(bookmarks, { label = line })
      end
    end
    file:close()
  end
  return bookmarks
end

wezterm.on('bookmark-add', function(window, pane)
  local cwd = pane:get_current_working_dir()
  if not cwd then
    return
  end
  local path = cwd.file_path
  for _, bookmark in ipairs(read_bookmarks()) do
    if bookmark.label == path then
      notify('Bookmark already exists: ' .. path)
      return
    end
  end
  local file = io.open(bookmarks_file, 'a')
  file:write(path .. '\n')
  file:close()
  notify('Bookmark saved: ' .. path)
end)

wezterm.on('bookmark-open', function(window, pane)
  window:perform_action(wezterm.action.InputSelector {
    title = 'Bookmarks',
    fuzzy = true,
    choices = read_bookmarks(),
    action = wezterm.action_callback(function(window, pane, id, label)
      if label then
        window:perform_action(wezterm.action.SpawnCommandInNewTab { cwd = label }, pane)
      end
    end),
  }, pane)
end)

local function change_opacity(window, delta)
  local overrides = window:get_config_overrides() or {}
  local opacity = window:effective_config().window_background_opacity + delta
  overrides.window_background_opacity = math.floor(math.max(0.1, math.min(1.0, opacity)) * 100 + 0.5) / 100
  window:set_config_overrides(overrides)
end

wezterm.on('opacity-increase', function(window) change_opacity(window, 0.05) end)
wezterm.on('opacity-decrease', function(window) change_opacity(window, -0.05) end)

local session_file = wezterm.config_dir .. '/session'
local saved_session

local function save_session()
  local lines = {}
  for index, mux_window in ipairs(wezterm.mux.all_windows()) do
    for _, tab in ipairs(mux_window:tabs()) do
      local cwd = tab:active_pane():get_current_working_dir()
      if cwd then
        table.insert(lines, index .. '\t' .. cwd.file_path .. '\t' .. tab:get_title() .. '\n')
      end
    end
  end
  local session = table.concat(lines)
  -- Never write an empty list: a single tick without any known folder would wipe the tabs saved for the next reboot
  if session == '' or session == saved_session then
    return
  end
  local file = io.open(session_file, 'w')
  file:write(session)
  file:close()
  saved_session = session
end

wezterm.on('update-status', function(window)
  save_session()
  window:set_right_status(status_text())
end)

wezterm.on('gui-startup', function(cmd)
  if cmd and cmd.args and table.concat(cmd.args, '\0') ~= table.concat(config.default_prog, '\0') then
    wezterm.mux.spawn_window(cmd)
    return
  end
  local file = io.open(session_file, 'r')
  if not file then
    return
  end
  local windows = {}
  for line in file:lines() do
    local index, cwd, title = line:match('^(%d+)\t([^\t]+)\t(.*)$')
    if index then
      local tab
      if windows[index] then
        tab = windows[index]:spawn_tab { cwd = cwd }
      else
        local new_window
        tab, _, new_window = wezterm.mux.spawn_window { cwd = cwd }
        windows[index] = new_window
      end
      if title ~= '' then
        tab:set_title(title)
      end
    end
  end
  file:close()
end)

config.keys = {
  { key = 'V', mods = 'CTRL|SHIFT|ALT', action = wezterm.action.SplitHorizontal{ domain = 'CurrentPaneDomain' } },
  { key = 'H', mods = 'CTRL|SHIFT|ALT', action = wezterm.action.SplitVertical{ domain = 'CurrentPaneDomain' } },
  { key = 'W', mods = 'CTRL|SHIFT|ALT', action = wezterm.action.CloseCurrentPane{ confirm = true } },

  { key = 'LeftArrow',  mods = 'ALT', action = wezterm.action.ActivatePaneDirection 'Left' },
  { key = 'RightArrow', mods = 'ALT', action = wezterm.action.ActivatePaneDirection 'Right' },
  { key = 'UpArrow',    mods = 'ALT', action = wezterm.action.ActivatePaneDirection 'Up' },
  { key = 'DownArrow',  mods = 'ALT', action = wezterm.action.ActivatePaneDirection 'Down' },

  { key = 'T', mods = 'CTRL|SHIFT', action = wezterm.action.SpawnTab 'CurrentPaneDomain' },
  { key = 'w', mods = 'CTRL', action = wezterm.action.CloseCurrentTab { confirm = true } },
  { key = 'PageUp',   mods = 'CTRL', action = wezterm.action.ActivateTabRelative(-1) },
  { key = 'PageDown', mods = 'CTRL', action = wezterm.action.ActivateTabRelative(1) },
  { key = 'LeftArrow',  mods = 'ALT|SHIFT', action = wezterm.action.MoveTabRelative(-1) },
  { key = 'RightArrow', mods = 'ALT|SHIFT', action = wezterm.action.MoveTabRelative(1) },

  { key = 'R', mods = 'CTRL|SHIFT', action = wezterm.action.PromptInputLine {
      description = 'Enter a new name for this tab:',
      action = wezterm.action_callback(function(window, pane, line)
        if line then
          window:active_tab():set_title(line)
        end
      end),
    }
  },

  { key = 'B', mods = 'CTRL|SHIFT', action = wezterm.action.EmitEvent 'bookmark-add' },
  { key = 'O', mods = 'CTRL|SHIFT', action = wezterm.action.EmitEvent 'bookmark-open' },

  { key = 'UpArrow',   mods = 'ALT|SHIFT', action = wezterm.action.EmitEvent 'opacity-increase' },
  { key = 'DownArrow', mods = 'ALT|SHIFT', action = wezterm.action.EmitEvent 'opacity-decrease' },

  { key = 'F1', action = wezterm.action.ShowLauncherArgs { flags = 'FUZZY|KEY_ASSIGNMENTS' } },
  { key = 'F1', mods = 'CTRL|SHIFT', action = wezterm.action.SpawnCommandInNewTab { args = { 'less', wezterm.config_dir .. '/HELP.md' } } },
}

return config
