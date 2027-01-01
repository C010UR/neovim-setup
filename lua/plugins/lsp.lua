local format = require("config.format")
local icons = require("config.icons")
local lsp = require("config.lsp")

local lua_lsp = vim.g.lua_lsp or "emmylua_ls"

local lua_root_markers = {
  { ".emmyrc.json", ".emmyrc.lua", ".luarc.json", ".luarc.jsonc" },
  "stylua.toml",
  ".stylua.toml",
  "selene.toml",
  "selene.yml",
  ".git",
}

-- lspconfig ships some legacy/integration-only filetype aliases that are not
-- recognized by this Neovim runtime. Drop them from resolved configs so only
-- filetypes Neovim can actually assign remain (and :checkhealth stays clean).
local function filter_unknown_filetypes()
  if not (vim.filetype and vim.filetype._get_known_filetypes) then
    return
  end
  local known = vim.filetype._get_known_filetypes()
  for _, config in ipairs(vim.lsp.get_configs({ enabled = true })) do
    local filetypes = config.filetypes
    if type(filetypes) == "table" then
      local filtered = vim.tbl_filter(function(ft)
        return known[ft] == true
      end, filetypes)
      if #filtered ~= #filetypes then
        vim.lsp.config(config.name, { filetypes = filtered })
      end
    end
  end
end

return {
  {
    "folke/lazydev.nvim",
    ft = "lua",
    opts = {
      library = {
        { path = "${3rd}/luv/library", words = { "vim%.uv" } },
        { path = "/usr/share/hypr/stubs", words = { "hl%.", "Hyprland" } },
      },
      enabled = function(root_dir)
        return lua_lsp == "lua_ls" and not vim.uv.fs_stat(root_dir .. "/.luarc.json")
      end,
    },
  },
  -- Base LSP and Mason integration shared by language-specific specs.
  {
    "neovim/nvim-lspconfig",
    event = { "BufReadPre", "BufNewFile" },
    dependencies = {
      "mason-org/mason.nvim",
      { "mason-org/mason-lspconfig.nvim", config = function() end },
    },
    opts_extend = { "servers.*.keys" },
    opts = {
      diagnostics = {
        underline = true,
        update_in_insert = false,
        virtual_text = {
          spacing = 4,
          source = "if_many",
          prefix = "●",
        },
        severity_sort = true,
        signs = {
          text = {
            [vim.diagnostic.severity.ERROR] = icons.diagnostics.Error,
            [vim.diagnostic.severity.WARN] = icons.diagnostics.Warn,
            [vim.diagnostic.severity.HINT] = icons.diagnostics.Hint,
            [vim.diagnostic.severity.INFO] = icons.diagnostics.Info,
          },
        },
      },
      inlay_hints = {
        enabled = true,
        exclude = { "vue" },
      },
      codelens = {
        enabled = false,
      },
      folds = {
        enabled = true,
      },
      format = {
        formatting_options = nil,
        timeout_ms = nil,
      },
      completion = {
        autotrigger = true,
      },
      servers = {
        stylua = { enabled = false },
        emmylua_ls = {
          enabled = lua_lsp == "emmylua_ls",
          root_markers = lua_root_markers,
          settings = {
            Lua = {
              runtime = { version = "LuaJIT" },
              workspace = {
                library = { vim.env.VIMRUNTIME },
              },
              hint = {
                enable = true,
                paramHint = true,
                indexHint = false,
                localHint = false,
                overrideHint = true,
              },
            },
          },
        },
        lua_ls = {
          enabled = lua_lsp == "lua_ls",
          root_markers = lua_root_markers,
          settings = {
            Lua = {
              workspace = {
                checkThirdParty = false,
              },
              codeLens = {
                enable = true,
              },
              completion = {
                callSnippet = "Replace",
              },
              doc = {
                privateName = { "^_" },
              },
              hint = {
                enable = true,
                setType = false,
                paramType = true,
                paramName = "Disable",
                semicolon = "Disable",
                arrayIndex = "Disable",
              },
            },
          },
        },
      },
      setup = {},
    },
    config = function(_, opts)
      format.register(lsp.formatter())

      for server, server_opts in pairs(opts.servers) do
        if type(server_opts) == "table" and server_opts.keys then
          lsp.register_keys(server, server_opts.keys)
        end
      end
      lsp.enable_keymaps()
      lsp.enable_progress_messages()

      vim.api.nvim_create_autocmd("LspAttach", {
        group = vim.api.nvim_create_augroup("config_lsp_features", { clear = true }),
        callback = function(event)
          local client = vim.lsp.get_client_by_id(event.data.client_id)
          if not client then
            return
          end
          local buf = event.buf

          if opts.completion.autotrigger and client:supports_method("textDocument/completion") then
            vim.lsp.completion.enable(true, client.id, buf, {
              autotrigger = true,
            })
          end

          if opts.inlay_hints.enabled then
            if
              not vim.tbl_contains(opts.inlay_hints.exclude, vim.bo[buf].filetype)
              and client:supports_method("textDocument/inlayHint")
            then
              vim.lsp.inlay_hint.enable(true, { bufnr = buf })
            end
          end

          if opts.folds.enabled and client:supports_method("textDocument/foldingRange") then
            local win = vim.fn.bufwinid(buf)
            if win ~= -1 and vim.wo[win].foldmethod == "indent" then
              vim.wo[win].foldmethod = "expr"
              vim.wo[win].foldexpr = "v:lua.vim.lsp.foldexpr()"
            end
          end

          if opts.codelens.enabled and client:supports_method("textDocument/codeLens") then
            vim.lsp.codelens.refresh()
            vim.api.nvim_create_autocmd({ "BufEnter", "CursorHold", "InsertLeave" }, {
              buffer = buf,
              callback = vim.lsp.codelens.refresh,
            })
          end
        end,
      })

      vim.diagnostic.config(vim.deepcopy(opts.diagnostics))
      if opts.servers["*"] then
        local default_server_opts = vim.tbl_deep_extend("force", {}, opts.servers["*"])
        default_server_opts.keys = nil
        default_server_opts.enabled = nil
        default_server_opts.mason = nil
        vim.lsp.config("*", default_server_opts)
      end

      local pack = require("config.pack")
      local have_mason = pack.is_registered("mason-lspconfig.nvim")
      local mason_exclude = {}

      local function configure(server)
        if server == "*" then
          return false
        end

        local raw = opts.servers[server]
        local server_opts = raw == true and {} or (not raw and { enabled = false } or vim.deepcopy(raw))
        if server_opts.enabled == false then
          mason_exclude[#mason_exclude + 1] = server
          return false
        end

        server_opts.enabled = nil
        server_opts.keys = nil
        local use_mason = have_mason and server_opts.mason ~= false
        server_opts.mason = nil

        local setup = opts.setup[server] or opts.setup["*"]
        if setup and setup(server, server_opts) then
          mason_exclude[#mason_exclude + 1] = server
          return false
        end

        vim.lsp.config(server, server_opts)
        if not use_mason then
          vim.lsp.enable(server)
        end
        return use_mason
      end

      local install = vim.tbl_filter(configure, vim.tbl_keys(opts.servers))
      if have_mason then
        local ensure =
          vim.deepcopy(vim.tbl_get(pack.plugin_opts("mason-lspconfig.nvim") or {}, "ensure_installed") or {})
        local install_set = {}
        local ensure_installed = {}
        for _, server in ipairs(vim.list_extend(install, ensure)) do
          if not install_set[server] then
            install_set[server] = true
            ensure_installed[#ensure_installed + 1] = server
          end
        end
        local ok, err = pcall(function()
          require("mason-lspconfig").setup({
            ensure_installed = ensure_installed,
            automatic_enable = { exclude = mason_exclude },
          })
        end)
        if not ok then
          vim.notify(err, vim.log.levels.WARN, { title = "mason-lspconfig" })
        end
      end

      filter_unknown_filetypes()
    end,
  },
  {
    "mason-org/mason.nvim",
    cmd = { "Mason", "MasonInstall", "MasonUpdate", "MasonUninstall", "MasonLog" },
    keys = { { "<leader>cm", "<cmd>Mason<cr>", desc = "Mason" } },
    opts_extend = { "ensure_installed" },
    opts = {
      ensure_installed = require("config.env").has("fish") and {
        "stylua",
        "shfmt",
        "fish-lsp",
      } or {
        "stylua",
        "shfmt",
      },
    },
    config = function(_, opts)
      require("mason").setup(opts)
      local interactive = #vim.api.nvim_list_uis() > 0
      if interactive then
        vim.defer_fn(function()
          local registry = require("mason-registry")
          registry:on("package:install:success", function()
            vim.defer_fn(function()
              vim.api.nvim_exec_autocmds("FileType", {
                buffer = vim.api.nvim_get_current_buf(),
                modeline = false,
              })
            end, 100)
          end)
          registry.refresh(function()
            for _, tool in ipairs(opts.ensure_installed) do
              local ok, pkg = pcall(registry.get_package, tool)
              if ok and pkg and not pkg:is_installed() then
                pkg:install()
              end
            end
          end)
        end, 100)
      end
    end,
  },
}
