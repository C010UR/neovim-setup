local M = {}

local function source_path(level)
  local info = debug.getinfo(level or 1, "S")
  if not info or type(info.source) ~= "string" then
    return nil
  end
  return info.source:sub(1, 1) == "@" and info.source:sub(2) or nil
end

local CONFIG_ROOT =
  vim.fs.normalize(vim.fs.joinpath(vim.fs.dirname(assert(source_path(1), "missing module source")), "..", ".."))

local state = {
  plugins = {},
  order = {},
  raw = {},
  configured = {},
  setup_ran = false,
}

-- This loader preserves the repo's declaration shape (merged specs, opts,
-- hooks, dependencies, and keys), while adding lazy loading on top of native
-- vim.pack: plugins with keys/event/ft/cmd triggers (and their dependencies)
-- are only added to 'runtimepath' and configured when first needed. Set
-- `lazy = false` to force eager loading, or `lazy = true` to defer a plugin
-- without triggers (load it through `require("config.pack").load_plugin`).

local DISABLED_BUILTINS = {
  "gzip",
  "tarPlugin",
  "tohtml",
  "tutor",
  "zipPlugin",
}

local function notify(msg, level, opts)
  vim.notify(msg, level or vim.log.levels.INFO, opts or { title = "config.pack" })
end

local function listify(value)
  if value == nil then
    return {}
  end
  if type(value) == "table" and not vim.islist(value) then
    return { value }
  end
  if type(value) == "table" then
    return vim.deepcopy(value)
  end
  return { value }
end

local function looks_like_source(value)
  if type(value) ~= "string" then
    return false
  end
  return value:find("^[%w.+-]+://") ~= nil
    or value:find("^git@") ~= nil
    or value:find("^ssh://") ~= nil
    or value:find("^[%w_.-]+/[%w_.-]+$") ~= nil
end

local function normalize_source(src)
  if not src then
    return nil
  end
  if src:find("^[%w.+-]+://") ~= nil or src:find("^git@") ~= nil or src:find("^ssh://") ~= nil then
    return src
  end
  if src:find("^[%w_.-]+/[%w_.-]+$") ~= nil then
    return ("https://github.com/%s"):format(src)
  end
  return src
end

local function derive_name(src)
  local tail = src:gsub("/+$", ""):match("([^/]+)$") or src
  return tail:gsub("%.git$", "")
end

local function is_single_spec(spec)
  if type(spec) ~= "table" then
    return false
  end
  return spec.src ~= nil
    or type(spec[1]) == "string"
    or spec.name ~= nil
    or spec.opts ~= nil
    or spec.config ~= nil
    or spec.init ~= nil
    or spec.keys ~= nil
    or spec.dependencies ~= nil
    or spec.data ~= nil
    or spec.hooks ~= nil
    or spec.optional ~= nil
end

local function append_path(path, key)
  local new_path = vim.deepcopy(path)
  new_path[#new_path + 1] = key
  return new_path
end

local function split_pattern(pattern)
  return vim.split(pattern or "", ".", { plain = true, trimempty = true })
end

local function path_matches(path, pattern)
  local parts = split_pattern(pattern)
  if #parts ~= #path then
    return false
  end
  for index, part in ipairs(parts) do
    if part ~= "*" and tostring(path[index]) ~= part then
      return false
    end
  end
  return true
end

local function should_extend(path, patterns)
  for _, pattern in ipairs(patterns or {}) do
    if path_matches(path, pattern) then
      return true
    end
  end
  return false
end

local function merge_into(dst, src, extend_patterns, path)
  if src == nil then
    return dst
  end
  if dst == nil or type(dst) ~= "table" or type(src) ~= "table" then
    return vim.deepcopy(src)
  end

  local dst_is_list = vim.islist(dst)
  local src_is_list = vim.islist(src)
  if dst_is_list or src_is_list then
    if dst_is_list and src_is_list and should_extend(path, extend_patterns) then
      vim.list_extend(dst, vim.deepcopy(src))
      return dst
    end
    return vim.deepcopy(src)
  end

  for key, value in pairs(src) do
    dst[key] = merge_into(dst[key], value, extend_patterns, append_path(path, key))
  end
  return dst
end

local function merge_opts(dst, src, extend_patterns, path)
  return merge_into(dst ~= nil and vim.deepcopy(dst) or nil, src, extend_patterns, path)
end

local function list_to_set(list)
  local set = {}
  for _, item in ipairs(list) do
    set[item] = true
  end
  return set
end

local PACK_CHANGE_KINDS = { "install", "update", "delete" }
local PACK_CHANGE_KIND_SET = list_to_set(PACK_CHANGE_KINDS)
local PACK_CHANGE_EVENTS = {
  { event = "PackChangedPre", stage = "pre" },
  { event = "PackChanged", stage = "post" },
}

local function merge_data(dst, src)
  return merge_opts(dst, src, {}, {})
end

local function is_cmd_argv(value)
  if type(value) ~= "table" or not vim.islist(value) or #value == 0 then
    return false
  end

  for _, item in ipairs(value) do
    if type(item) ~= "string" then
      return false
    end
  end

  return true
end

local function hook_actions(value)
  if value == nil then
    return {}
  end
  if type(value) == "table" and vim.islist(value) then
    return vim.deepcopy(value)
  end
  return { value }
end

local function new_hook_stage()
  local stage = {}
  for _, kind in ipairs(PACK_CHANGE_KINDS) do
    stage[kind] = {}
  end
  return stage
end

local function add_hook_actions(stage, kinds, value)
  for _, action in ipairs(hook_actions(value)) do
    for _, kind in ipairs(kinds) do
      stage[kind][#stage[kind] + 1] = action
    end
  end
end

local function resolve_stage_hooks(stage, value, default_kinds)
  if value == nil then
    return
  end

  if type(value) == "table" and not vim.islist(value) then
    local has_kind_map = false
    for key in pairs(value) do
      if key == "*" or PACK_CHANGE_KIND_SET[key] then
        has_kind_map = true
        break
      end
    end

    if has_kind_map then
      if value["*"] ~= nil then
        add_hook_actions(stage, PACK_CHANGE_KINDS, value["*"])
      end
      for _, kind in ipairs(PACK_CHANGE_KINDS) do
        if value[kind] ~= nil then
          add_hook_actions(stage, { kind }, value[kind])
        end
      end
      return
    end
  end

  add_hook_actions(stage, default_kinds or PACK_CHANGE_KINDS, value)
end

local function normalize_version(raw)
  if raw.commit then
    return raw.commit
  end
  if raw.branch then
    return raw.branch
  end
  if raw.version == false or raw.version == nil then
    return nil
  end
  if type(raw.version) == "string" and raw.version:find("[%*<>=~%^]") then
    local ok, range = pcall(vim.version.range, raw.version)
    if ok then
      return range
    end
  end
  return raw.version
end

local function compare_plugins(a, b)
  if a.priority == b.priority then
    return a.name < b.name
  end
  return a.priority > b.priority
end

local function register_raw(spec, meta)
  if type(spec) == "string" then
    spec = { spec }
  end
  if type(spec) ~= "table" then
    return nil
  end

  local raw = vim.deepcopy(spec)
  raw._origin = meta and meta.origin or ""
  raw._dependencies = {}
  state.raw[#state.raw + 1] = raw

  local nested = raw.specs
  raw.specs = nil
  for _, nested_spec in ipairs(listify(nested)) do
    register_raw(nested_spec, { origin = raw._origin })
  end

  local dependencies = raw.dependencies
  raw.dependencies = nil
  for _, dependency in ipairs(listify(dependencies)) do
    local dep_raw = register_raw(dependency, { origin = raw._origin })
    if dep_raw then
      raw._dependencies[#raw._dependencies + 1] = dep_raw
    end
  end

  return raw
end

local function collect_module_specs(value, origin)
  if is_single_spec(value) then
    register_raw(value, { origin = origin })
    return
  end

  for _, spec in ipairs(value or {}) do
    collect_module_specs(spec, origin)
  end
end

local function discover_specs()
  state.raw = {}
  local files = vim.fn.readdir(CONFIG_ROOT .. "/lua/plugins")
  table.sort(files)
  for _, file in ipairs(files) do
    if file:sub(-4) == ".lua" then
      collect_module_specs(require("plugins." .. file:gsub("%.lua$", "")), file)
    end
  end
end

local function resolve_laziness()
  for _, plugin in ipairs(state.order) do
    plugin._parents = {}
  end
  for _, plugin in ipairs(state.order) do
    for _, dep_name in ipairs(plugin.dependencies) do
      local dep = state.plugins[dep_name]
      if dep then
        dep._parents[#dep._parents + 1] = plugin
      end
    end
  end

  local function has_trigger(plugin)
    return #plugin.event > 0 or #plugin.ft > 0 or #plugin.cmd > 0 or #plugin.keys > 0
  end

  for _, plugin in ipairs(state.order) do
    if plugin._lazy_explicit ~= nil then
      plugin.lazy = plugin._lazy_explicit
    else
      plugin.lazy = has_trigger(plugin)
    end
  end

  -- A plugin with no triggers that is only used as a dependency of lazy
  -- plugins can be loaded together with them instead of eagerly at startup.
  local changed = true
  while changed do
    changed = false
    for _, plugin in ipairs(state.order) do
      if plugin._lazy_explicit == nil and not plugin.lazy and #plugin._parents > 0 then
        local all_lazy = true
        for _, parent in ipairs(plugin._parents) do
          if not parent.lazy then
            all_lazy = false
            break
          end
        end
        if all_lazy then
          plugin.lazy = true
          changed = true
        end
      end
    end
  end
end

local function resolve_specs()
  local alias_map = {}
  for _, raw in ipairs(state.raw) do
    local locator = raw.src or raw[1]
    if raw.src or looks_like_source(locator) then
      raw._source = normalize_source(raw.src or locator)
      raw._name = raw.name or derive_name(raw._source)
      alias_map[raw._name] = raw._name
      if type(locator) == "string" then
        alias_map[locator] = raw._name
      end
    elseif raw.name then
      raw._name = raw.name
      alias_map[raw._name] = raw._name
    end
  end

  for _, raw in ipairs(state.raw) do
    if not raw._name then
      raw._name = alias_map[raw.src or raw[1]]
    end
  end

  local groups = {}
  for _, raw in ipairs(state.raw) do
    if raw._name then
      groups[raw._name] = groups[raw._name] or { has_base = false }
      if not raw.optional then
        groups[raw._name].has_base = true
      end
    elseif not raw.optional then
      notify(("Skipping unresolved plugin reference from %s"):format(raw._origin), vim.log.levels.WARN)
    end
  end

  state.plugins = {}
  state.order = {}
  state.configured = {}
  local seen = {}

  for _, raw in ipairs(state.raw) do
    local name = raw._name
    local group = name and groups[name] or nil
    if name and group and not (raw.optional and not group.has_base) then
      local plugin = state.plugins[name]
      if not plugin then
        plugin = {
          name = name,
          src = nil,
          version = nil,
          priority = 0,
          opts_extend = {},
          opts_specs = {},
          data_specs = {},
          hook_specs = {},
          config_specs = {},
          init_specs = {},
          build_specs = {},
          keys = {},
          event = {},
          ft = {},
          cmd = {},
          dependencies = {},
          desc = nil,
          main = nil,
          _lazy_explicit = nil,
          _parents = {},
          _loaded = false,
          _rtp_added = false,
          path = nil,
        }
        state.plugins[name] = plugin
      end

      plugin.priority = math.max(plugin.priority, raw.priority or 0)
      plugin.desc = plugin.desc or raw.desc
      plugin.main = plugin.main or raw.main

      if raw._source then
        plugin.src = plugin.src or raw._source
      end

      local version = normalize_version(raw)
      if version ~= nil then
        plugin.version = version
      end

      for _, pattern in ipairs(listify(raw.opts_extend)) do
        plugin.opts_extend[#plugin.opts_extend + 1] = pattern
      end
      if raw.opts ~= nil then
        plugin.opts_specs[#plugin.opts_specs + 1] = raw.opts
      end
      if raw.data ~= nil then
        plugin.data_specs[#plugin.data_specs + 1] = raw.data
      end
      if raw.hooks ~= nil then
        plugin.hook_specs[#plugin.hook_specs + 1] = raw.hooks
      end
      if raw.config ~= nil then
        plugin.config_specs[#plugin.config_specs + 1] = raw.config
      end
      if raw.init ~= nil then
        plugin.init_specs[#plugin.init_specs + 1] = raw.init
      end
      if raw.build ~= nil then
        plugin.build_specs[#plugin.build_specs + 1] = raw.build
      end
      for _, key_spec in ipairs(listify(raw.keys)) do
        plugin.keys[#plugin.keys + 1] = key_spec
      end
      if raw.lazy ~= nil then
        plugin._lazy_explicit = raw.lazy
      end
      for _, ev in ipairs(listify(raw.event)) do
        plugin.event[#plugin.event + 1] = ev
      end
      for _, ft in ipairs(listify(raw.ft)) do
        plugin.ft[#plugin.ft + 1] = ft
      end
      for _, cmd in ipairs(listify(raw.cmd)) do
        plugin.cmd[#plugin.cmd + 1] = cmd
      end
      for _, dep_raw in ipairs(raw._dependencies) do
        local dep_name = dep_raw._name
        local dep_group = dep_name and groups[dep_name] or nil
        if dep_name and dep_group and dep_group.has_base and not vim.tbl_contains(plugin.dependencies, dep_name) then
          plugin.dependencies[#plugin.dependencies + 1] = dep_name
        end
      end

      if not seen[name] then
        seen[name] = true
        state.order[#state.order + 1] = plugin
      end
    end
  end
  table.sort(state.order, compare_plugins)
  resolve_laziness()
end

local function ensure_packpath()
  local site = vim.fs.normalize(vim.fn.stdpath("data") .. "/site")
  local packpath = vim.opt.packpath:get()
  if not vim.tbl_contains(packpath, site) then
    vim.opt.packpath:append(site)
  end
end

local function guess_main(plugin)
  if plugin.main then
    return plugin.main
  end
  if plugin.name:match("^mini%.") then
    return plugin.name
  end
  local guess = plugin.name:gsub("%.nvim$", "")
  guess = guess:gsub("^nvim%-", "")
  return guess ~= "" and guess or nil
end

function M.is_registered(name)
  return state.plugins[name] ~= nil
end

function M.plugin_opts(name)
  local plugin = state.plugins[name]
  if not plugin then
    return nil
  end
  if plugin._opts_resolved then
    return plugin._opts
  end

  local opts = {}
  local have_opts = false
  for _, spec in ipairs(plugin.opts_specs) do
    have_opts = true
    if type(spec) == "function" then
      local result = spec(plugin, opts)
      if result ~= nil then
        opts = merge_opts(opts, result, plugin.opts_extend, {})
      end
    else
      opts = merge_opts(opts, spec, plugin.opts_extend, {})
    end
  end

  plugin._opts = have_opts and opts or nil
  plugin._opts_resolved = true
  return plugin._opts
end

function M.plugin_data(name)
  local plugin = state.plugins[name]
  if not plugin then
    return nil
  end
  if plugin._data_resolved then
    return plugin._data
  end

  local data = nil
  local have_data = false
  for _, spec in ipairs(plugin.data_specs) do
    have_data = true
    if type(spec) == "function" then
      local result = spec(plugin, data)
      if result ~= nil then
        data = merge_data(data, result)
      end
    else
      data = merge_data(data, spec)
    end
  end

  plugin._data = have_data and data or nil
  plugin._data_resolved = true
  return plugin._data
end

local function plugin_spec_data(plugin)
  local data = M.plugin_data(plugin.name)
  if type(data) == "table" then
    data = vim.deepcopy(data)
  end
  if plugin.desc == nil then
    return data
  end
  if data == nil then
    return { desc = plugin.desc }
  end
  if type(data) == "table" and not vim.islist(data) then
    if data.desc == nil then
      data.desc = plugin.desc
    end
    return data
  end
  return data
end

function M.plugin_hooks(name)
  local plugin = state.plugins[name]
  if not plugin then
    return nil
  end
  if plugin._hooks_resolved then
    return plugin._hooks
  end

  local hooks = {
    pre = new_hook_stage(),
    post = new_hook_stage(),
  }

  for _, build in ipairs(plugin.build_specs) do
    resolve_stage_hooks(hooks.post, build, { "install", "update" })
  end

  for _, spec in ipairs(plugin.hook_specs) do
    if type(spec) == "table" and not vim.islist(spec) and (spec.pre ~= nil or spec.post ~= nil) then
      resolve_stage_hooks(hooks.pre, spec.pre)
      resolve_stage_hooks(hooks.post, spec.post)
    else
      resolve_stage_hooks(hooks.post, spec)
    end
  end

  plugin._hooks = hooks
  plugin._hooks_resolved = true
  return plugin._hooks
end

local function default_config(plugin, opts)
  if opts == nil then
    return
  end

  local main = guess_main(plugin)
  if not main then
    return
  end

  local ok, module = pcall(require, main)
  if not ok then
    notify(("Failed to load %s for %s: %s"):format(main, plugin.name, module), vim.log.levels.ERROR)
    return
  end

  if type(module.setup) == "function" then
    module.setup(opts)
  end
end

local function packadd_plugin(plugin)
  if plugin._rtp_added then
    return true
  end
  if not plugin.src then
    plugin._rtp_added = true
    return true
  end

  local ok, err = pcall(vim.cmd.packadd, {
    vim.fn.escape(plugin.name, " "),
    bang = false,
    magic = { file = false },
  })
  if not ok then
    notify(("Failed to load plugin %s: %s"):format(plugin.name, err), vim.log.levels.ERROR)
    return false
  end
  plugin._rtp_added = true

  if vim.v.vim_did_enter == 1 and plugin.path then
    for _, script in ipairs(vim.fn.glob(plugin.path .. "/after/plugin/**/*.{vim,lua}", false, true)) do
      pcall(vim.cmd.source, { script, magic = { file = false } })
    end
  end
  return true
end

local function source_ftplugin(plugin)
  if not plugin.path then
    return
  end
  local ft = vim.bo.filetype
  if ft == "" then
    return
  end
  for _, root in ipairs({ "ftplugin", "after/ftplugin" }) do
    for _, ext in ipairs({ "lua", "vim" }) do
      local file = plugin.path .. "/" .. root .. "/" .. ft .. "." .. ext
      if vim.uv.fs_stat(file) then
        pcall(vim.cmd.source, { file, magic = { file = false } })
      end
    end
    local dir = plugin.path .. "/" .. root .. "/" .. ft
    if vim.fn.isdirectory(dir) == 1 then
      for _, script in ipairs(vim.fn.glob(dir .. "/*.{lua,vim}", false, true)) do
        pcall(vim.cmd.source, { script, magic = { file = false } })
      end
    end
  end
end

local function ensure_loaded(plugin, visiting)
  if plugin._loaded then
    return true
  end
  visiting = visiting or {}
  if visiting[plugin.name] then
    return true
  end
  visiting[plugin.name] = true

  local deps = {}
  for _, dep_name in ipairs(plugin.dependencies) do
    local dep = state.plugins[dep_name]
    if dep then
      deps[#deps + 1] = dep
    end
  end
  table.sort(deps, compare_plugins)
  for _, dep in ipairs(deps) do
    if not ensure_loaded(dep, visiting) then
      visiting[plugin.name] = nil
      return false
    end
  end

  if packadd_plugin(plugin) then
    plugin._loaded = true
  end
  visiting[plugin.name] = nil
  return plugin._loaded
end

local function configure_plugin(plugin, visiting)
  if state.configured[plugin.name] then
    return
  end
  visiting = visiting or {}
  if visiting[plugin.name] then
    return
  end
  if not ensure_loaded(plugin, {}) then
    return
  end
  visiting[plugin.name] = true

  local deps = {}
  for _, dep_name in ipairs(plugin.dependencies) do
    local dep = state.plugins[dep_name]
    if dep then
      deps[#deps + 1] = dep
    end
  end
  table.sort(deps, compare_plugins)
  for _, dep in ipairs(deps) do
    configure_plugin(dep, visiting)
  end

  local opts = M.plugin_opts(plugin.name)
  if #plugin.config_specs > 0 then
    for _, config in ipairs(plugin.config_specs) do
      config(plugin, opts)
    end
  else
    default_config(plugin, opts)
  end

  state.configured[plugin.name] = true
  source_ftplugin(plugin)
  visiting[plugin.name] = nil
end

local function register_keymap(plugin, key_spec)
  local lhs = key_spec[1]
  local rhs = key_spec[2]
  if type(lhs) ~= "string" or (type(rhs) ~= "function" and type(rhs) ~= "string") then
    return
  end

  local mode = key_spec.mode or "n"
  local map_opts = {
    desc = key_spec.desc,
    expr = key_spec.expr,
    nowait = key_spec.nowait,
    remap = key_spec.remap,
    silent = key_spec.silent ~= false,
  }

  local mapped_rhs = rhs
  if plugin and plugin.lazy then
    local function load()
      M.load_plugin(plugin.name)
    end
    if type(rhs) == "function" then
      mapped_rhs = function(...)
        load()
        return rhs(...)
      end
    elseif key_spec.expr then
      mapped_rhs = function()
        load()
        return vim.api.nvim_eval(rhs)
      end
    else
      local command = rhs:match("^<[Cc][Mm][Dd]>(.*)<[Cc][Rr]>$")
      if command then
        mapped_rhs = function()
          load()
          local ok, err = pcall(vim.cmd, command)
          if not ok then
            notify(("Keymap %s failed: %s"):format(lhs, err), vim.log.levels.ERROR)
          end
        end
      else
        mapped_rhs = function()
          load()
          local keys = vim.api.nvim_replace_termcodes(rhs, true, false, true)
          vim.api.nvim_feedkeys(keys, "m", false)
        end
      end
    end
  end

  if key_spec.ft then
    vim.api.nvim_create_autocmd("FileType", {
      group = state.keymap_group,
      pattern = key_spec.ft,
      callback = function(event)
        vim.keymap.set(mode, lhs, mapped_rhs, vim.tbl_extend("force", map_opts, { buffer = event.buf }))
      end,
    })
    return
  end

  vim.keymap.set(mode, lhs, mapped_rhs, map_opts)
end

local function register_lazy_triggers(plugin)
  if not plugin.lazy then
    return
  end

  for _, ev in ipairs(plugin.event) do
    local event_name, pattern = ev, "*"
    if type(ev) == "table" then
      event_name = ev.event or ev[1]
      pattern = ev.pattern or ev[2] or "*"
    end
    if type(event_name) == "string" then
      vim.api.nvim_create_autocmd(event_name, {
        group = state.load_group,
        pattern = pattern,
        once = true,
        callback = function()
          M.load_plugin(plugin.name)
        end,
      })
    end
  end

  if #plugin.ft > 0 then
    vim.api.nvim_create_autocmd("FileType", {
      group = state.load_group,
      pattern = plugin.ft,
      once = true,
      callback = function()
        M.load_plugin(plugin.name)
      end,
    })
  end

  for _, cmd in ipairs(plugin.cmd) do
    if type(cmd) == "string" and cmd ~= "" then
      vim.api.nvim_create_user_command(cmd, function(opts)
        pcall(vim.api.nvim_del_user_command, cmd)
        if not M.load_plugin(plugin.name) then
          return
        end
        local cmd_spec = {
          cmd = cmd,
          args = opts.fargs,
          bang = opts.bang,
          mods = opts.smods,
        }
        if opts.range == 1 then
          cmd_spec.range = { opts.line1 }
        elseif opts.range == 2 then
          cmd_spec.range = { opts.line1, opts.line2 }
        elseif opts.count and opts.count >= 0 then
          cmd_spec.count = opts.count
        end
        local ok, err = pcall(vim.api.nvim_cmd, cmd_spec, {})
        if not ok then
          notify(("Failed to run :%s: %s"):format(cmd, err), vim.log.levels.ERROR)
        end
      end, {
        nargs = "*",
        range = true,
        bang = true,
        desc = ("Lazy-load %s"):format(plugin.name),
      })
    end
  end
end

-- Hook actions support functions, Ex command strings, lists of actions, or
-- structured tables: { run = fn }, { ex = ":Cmd" }, { cmd = { "make" } }.
-- Function/Ex hooks auto-load the plugin if needed; shell argv hooks run in
-- the plugin directory by default and do not force a packadd.
local function normalize_hook_action(action)
  if type(action) == "function" then
    return { run = action, load = true }
  end
  if type(action) == "string" then
    return { ex = action, load = true }
  end
  if type(action) ~= "table" then
    return nil, "unsupported hook action"
  end

  local result = vim.deepcopy(action)
  if type(result.run) == "function" then
    if result.load == nil then
      result.load = true
    end
    return result
  end
  if type(result.ex) == "string" then
    if result.load == nil then
      result.load = true
    end
    return result
  end
  if is_cmd_argv(result.cmd) then
    if result.load == nil then
      result.load = false
    end
    return result
  end

  return nil, "expected function, Ex command string, argv list, or { run|ex|cmd = ... }"
end

local function hook_action_label(action)
  if type(action.ex) == "string" then
    return action.ex
  end
  if is_cmd_argv(action.cmd) then
    return table.concat(action.cmd, " ")
  end
  return "callback"
end

local function ensure_hook_plugin_loaded(event, loaded_state)
  if loaded_state.loaded then
    return true
  end

  local spec = (event and event.data or {}).spec or {}
  local ok, err = pcall(vim.cmd.packadd, spec.name)
  if not ok then
    notify(("Failed to load %s for pack hook: %s"):format(spec.name or "<unknown>", err), vim.log.levels.ERROR)
    return false
  end

  loaded_state.loaded = true
  return true
end

local function run_system_hook(action, event)
  local data = event.data or {}
  local result = vim
    .system(action.cmd, {
      cwd = action.cwd or data.path,
      text = true,
    })
    :wait()
  if result.code == 0 then
    return
  end

  local stderr = result.stderr or ""
  local stdout = result.stdout or ""
  local message = vim.trim(stderr ~= "" and stderr or stdout)
  if message == "" then
    message = ("exited with code %d"):format(result.code)
  end
  error(message)
end

local function run_hook_action(plugin, event, action, loaded_state)
  local normalized, err = normalize_hook_action(action)
  if not normalized then
    notify(("Invalid pack hook for %s: %s"):format(plugin.name, err), vim.log.levels.WARN)
    return
  end

  if normalized.load and not ensure_hook_plugin_loaded(event, loaded_state) then
    return
  end

  local ok, hook_err = pcall(function()
    if normalized.run then
      normalized.run(plugin, event)
      return
    end
    if normalized.ex then
      vim.cmd(normalized.ex:match("^:") and normalized.ex:sub(2) or normalized.ex)
      return
    end
    if normalized.cmd then
      run_system_hook(normalized, event)
    end
  end)
  if ok then
    return
  end

  local data = event.data or {}
  notify(
    ("Pack hook failed for %s (%s, %s): %s"):format(
      plugin.name,
      data.kind or "unknown",
      hook_action_label(normalized),
      hook_err
    ),
    vim.log.levels.ERROR
  )
end

local function run_plugin_hooks(stage, event)
  local data = event.data or {}
  if not PACK_CHANGE_KIND_SET[data.kind] then
    return
  end

  local spec = data.spec or {}
  local plugin = state.plugins[spec.name]
  if not plugin then
    return
  end

  local hooks = M.plugin_hooks(plugin.name)
  local actions = hooks and hooks[stage] and hooks[stage][data.kind] or nil
  if not actions or #actions == 0 then
    return
  end

  local loaded_state = { loaded = plugin._rtp_added == true }
  for _, action in ipairs(actions) do
    run_hook_action(plugin, event, action, loaded_state)
  end
end

local function register_hook_autocmds()
  for _, item in ipairs(PACK_CHANGE_EVENTS) do
    vim.api.nvim_create_autocmd(item.event, {
      group = state.hook_group,
      callback = function(event)
        run_plugin_hooks(item.stage, event)
      end,
    })
  end
end

local function bootstrap_plugins()
  discover_specs()
  resolve_specs()

  state.hook_group = vim.api.nvim_create_augroup("config_pack_hooks", { clear = true })
  state.keymap_group = vim.api.nvim_create_augroup("config_pack_keymaps", { clear = true })
  state.load_group = vim.api.nvim_create_augroup("config_pack_load", { clear = true })

  register_hook_autocmds()

  for _, plugin in ipairs(state.order) do
    for _, init in ipairs(plugin.init_specs) do
      init(plugin)
    end
  end

  local specs = {}
  for _, plugin in ipairs(state.order) do
    if plugin.src then
      specs[#specs + 1] = {
        src = plugin.src,
        name = plugin.name,
        version = plugin.version,
        data = plugin_spec_data(plugin),
      }
    end
  end

  vim.pack.add(specs, {
    load = function(data)
      local plugin = state.plugins[data.spec.name]
      if plugin then
        plugin.path = data.path
      end
    end,
    confirm = false,
  })

  for _, plugin in ipairs(state.order) do
    register_lazy_triggers(plugin)
  end
  for _, plugin in ipairs(state.order) do
    if not plugin.lazy then
      M.load_plugin(plugin.name)
    end
  end
  for _, plugin in ipairs(state.order) do
    for _, key_spec in ipairs(plugin.keys) do
      register_keymap(plugin, key_spec)
    end
  end
end

function M.load_plugin(name)
  local plugin = state.plugins[name]
  if not plugin then
    return false
  end
  if state.configured[plugin.name] then
    return true
  end
  if not ensure_loaded(plugin, {}) then
    return false
  end
  configure_plugin(plugin)
  return state.configured[plugin.name] == true
end

function M.open_undotree()
  vim.cmd.packadd("nvim.undotree")
  vim.cmd.Undotree()
end

function M.setup()
  if state.setup_ran then
    return
  end
  state.setup_ran = true

  local ok, pack = pcall(function()
    return vim.pack
  end)
  if (not ok or not pack) and package.loaded["vim.pack"] == nil then
    ok, pack = pcall(require, "vim.pack")
  end
  if not ok or not pack then
    error("This config requires Neovim 0.13 with the bundled vim.pack runtime")
  end
  vim.pack = pack

  ensure_packpath()
  for _, plugin in ipairs(DISABLED_BUILTINS) do
    vim.g["loaded_" .. plugin] = 1
  end

  require("config.options")
  require("config.root").setup()
  require("config.util")

  bootstrap_plugins()

  require("config.format").setup()
  require("config.statusline").setup()
  require("config.tmp").setup()
  require("config.finder").setup()
  require("config.autocmds")
  require("config.keymaps")
  require("config.cheatsheet").setup()
end

return M
