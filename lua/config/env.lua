--- External binary and toolchain detection shared by plugin specs and
--- `:checkhealth config`.
---
--- Language stacks call `env.has("<name>")` to skip plugins, LSPs, and Mason
--- installs cleanly on machines where the underlying runtime/binary is absent.
--- Override any entry with `vim.g["config_enable_" .. name] = true|false`.

local M = {}

local cache = {}

local function mason_bin(bin)
  return vim.fn.stdpath("data") .. "/mason/bin/" .. bin
end

---@param bin string
---@return string|nil
function M.find_executable(bin)
  if bin:find("[/\\]") or bin:sub(1, 1) == "~" then
    local expanded = vim.fn.expand(bin)
    if vim.fn.executable(expanded) == 1 then
      return expanded
    end
    return nil
  end

  if vim.fn.executable(bin) == 1 then
    return vim.fn.exepath(bin)
  end

  local mason_path = mason_bin(bin)
  if vim.fn.executable(mason_path) == 1 then
    return mason_path
  end

  return nil
end

---@class ConfigEnvEntry
---@field label string
---@field bins string[]          All listed executables must be present.
---@field any_bins? string[]     At least one of these executables must be present.
---@field category "core"|"lang"|"tool"
---@field effect string          What is skipped when unavailable.
---@field hint? string           Install suggestion shown in :checkhealth config.

---@type table<string, ConfigEnvEntry>
M.ENTRIES = {
  -- Core CLI tools
  git = {
    label = "git",
    bins = { "git" },
    category = "core",
    effect = "vim.pack, gitsigns, and git pickers require git",
    hint = "Install git via your system package manager",
  },
  curl = {
    label = "curl",
    bins = { "curl" },
    category = "core",
    effect = "fff.nvim binary download and Mason package installs require curl",
    hint = "Install curl via your system package manager",
  },
  rg = {
    label = "ripgrep (rg)",
    bins = { "rg" },
    category = "core",
    effect = "grepprg, fff grep, and grug-far require rg",
    hint = "Install ripgrep (https://github.com/BurntSushi/ripgrep)",
  },
  fd = {
    label = "fd",
    bins = { "fd" },
    category = "core",
    effect = "snacks.picker file search is slower without fd",
    hint = "Install fd (https://github.com/sharkdp/fd)",
  },
  treesitter_cli = {
    label = "tree-sitter CLI",
    bins = { "tree-sitter" },
    category = "core",
    effect = "nvim-treesitter (main branch) needs tree-sitter CLI to compile parsers",
    hint = "Install tree-sitter-cli via cargo, npm, or Mason",
  },

  -- Optional CLI integrations
  gh = {
    label = "GitHub CLI (gh)",
    bins = { "gh" },
    category = "tool",
    effect = "snacks.gh and <leader>gi/<leader>gp pickers are skipped",
    hint = "Install gh (https://cli.github.com/)",
  },
  lazygit = {
    label = "lazygit",
    bins = { "lazygit" },
    category = "tool",
    effect = "<leader>gg / <leader>gG keymaps are skipped",
    hint = "Install lazygit (https://github.com/jesseduffield/lazygit)",
  },

  -- Language runtimes / toolchains
  ruby = {
    label = "Ruby toolchain (ruby + gem)",
    bins = { "ruby", "gem" },
    category = "lang",
    effect = "lang-ruby (ruby_lsp, rubocop, erb-formatter, nvim-dap-ruby) is skipped",
    hint = "Install Ruby (e.g. mise, rbenv, or system ruby + rubygems)",
  },
  python = {
    label = "Python (python3)",
    bins = { "python3" },
    category = "lang",
    effect = "lang-python (ty/pyright, ruff, nvim-dap-python, venv-selector) is skipped",
    hint = "Install Python 3 or uv (https://docs.astral.sh/uv/)",
  },
  rust = {
    label = "Rust toolchain (cargo)",
    bins = { "cargo" },
    category = "lang",
    effect = "lang-rust (rustaceanvim, crates.nvim, codelldb) is skipped",
    hint = "Install Rust via rustup (https://rustup.rs/)",
  },
  rust_analyzer = {
    label = "rust-analyzer",
    bins = { "rust-analyzer" },
    category = "lang",
    effect = "rustaceanvim LSP features require rust-analyzer",
    hint = "Run `rustup component add rust-analyzer`",
  },
  node = {
    label = "Node.js (node + npm)",
    bins = { "node", "npm" },
    category = "lang",
    effect = "Node-based Mason LSPs (vtsls, eslint, tailwind, html/css/emmet) may fail to install",
    hint = "Install Node.js (e.g. mise, fnm, nvm, or system nodejs/npm)",
  },
  php = {
    label = "PHP (php)",
    bins = { "php" },
    category = "lang",
    effect = "PHP runtime tools are unavailable",
    hint = "Install PHP via your system package manager",
  },
  phpantom_lsp = {
    label = "phpantom_lsp",
    bins = {},
    any_bins = { "phpantom_lsp", "~/.local/bin/phpantom_lsp" },
    category = "lang",
    effect = "phpantom_lsp server is skipped (treesitter + PHP scaffold still active)",
    hint = "Place phpantom_lsp in PATH or ~/.local/bin/phpantom_lsp",
  },
  fish = {
    label = "Fish shell (fish)",
    bins = { "fish" },
    category = "lang",
    effect = "fish_lsp, fish_indent, and fish linting are skipped",
    hint = "Install fish shell if you edit .fish scripts",
  },
}

---@param name string
---@return boolean, string[]
function M.check(name)
  local override = vim.g["config_enable_" .. name]
  if type(override) == "boolean" then
    return override, override and {} or { "disabled via vim.g.config_enable_" .. name }
  end

  local entry = M.ENTRIES[name]
  if not entry then
    local found = M.find_executable(name) ~= nil
    return found, found and {} or { name }
  end

  local missing = {}
  for _, bin in ipairs(entry.bins or {}) do
    if not M.find_executable(bin) then
      missing[#missing + 1] = bin
    end
  end

  if entry.any_bins and #entry.any_bins > 0 then
    local found_any = false
    for _, bin in ipairs(entry.any_bins) do
      if M.find_executable(bin) then
        found_any = true
        break
      end
    end
    if not found_any then
      missing[#missing + 1] = table.concat(entry.any_bins, " or ")
    end
  end

  return #missing == 0, missing
end

---@param name string
---@return boolean
function M.has(name)
  if cache[name] == nil then
    cache[name] = M.check(name)
  end
  return cache[name]
end

--- Resolve the concrete binary path for an entry (first matching executable).
---@param name string
---@return string|nil
function M.bin(name)
  local entry = M.ENTRIES[name]
  if not entry then
    return M.find_executable(name)
  end
  for _, bin in ipairs(entry.any_bins or entry.bins or {}) do
    local path = M.find_executable(bin)
    if path then
      return path
    end
  end
  return nil
end

function M.clear_cache()
  cache = {}
end

return M
