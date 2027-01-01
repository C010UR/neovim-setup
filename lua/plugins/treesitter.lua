return {
  {
    "nvim-treesitter/nvim-treesitter",
    event = { "BufReadPre", "BufNewFile" },
    cmd = { "TSUpdate", "TSInstall", "TSLog", "TSUninstall" },
    branch = "main",
    version = false,
    hooks = {
      post = {
        install = ":TSUpdate",
        update = ":TSUpdate",
      },
    },
    dependencies = { "neovim-treesitter/treesitter-parser-registry" },
    opts_extend = { "ensure_installed" },
    opts = {
      ensure_installed = {
        "bash",
        "c",
        "diff",
        "javascript",
        "jsdoc",
        "json",
        "lua",
        "luadoc",
        "luap",
        "markdown",
        "markdown_inline",
        "printf",
        "python",
        "query",
        "regex",
        "toml",
        "tsx",
        "typescript",
        "vim",
        "vimdoc",
        "xml",
        "yaml",
      },
      highlight = true,
      indent = true,
      folds = true,
    },
    config = function(_, opts)
      local ts = require("nvim-treesitter")
      local interactive = #vim.api.nvim_list_uis() > 0
      if interactive then
        ts.install(opts.ensure_installed)
      end

      vim.api.nvim_create_autocmd("FileType", {
        group = vim.api.nvim_create_augroup("config_treesitter_features", { clear = true }),
        callback = function(event)
          local ok = true
          if opts.highlight then
            ok = pcall(vim.treesitter.start, event.buf)
          end
          if not ok then
            return
          end

          if opts.folds then
            local win = vim.fn.bufwinid(event.buf)
            if win ~= -1 and vim.wo[win].foldmethod == "indent" then
              vim.wo[win].foldmethod = "expr"
              vim.wo[win].foldexpr = "v:lua.vim.treesitter.foldexpr()"
            end
          end

          if opts.indent then
            vim.bo[event.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
          end
        end,
      })
    end,
  },
  {
    "nvim-treesitter/nvim-treesitter-textobjects",
    event = { "BufReadPre", "BufNewFile" },
    branch = "main",
    dependencies = { "nvim-treesitter/nvim-treesitter" },
    opts = {
      move = {
        set_jumps = true,
      },
    },
    config = function(_, opts)
      require("nvim-treesitter-textobjects").setup(opts)

      local move = require("nvim-treesitter-textobjects.move")
      local function map(method, mode, rhs, query)
        vim.keymap.set(mode, rhs, function()
          move[method](query, "textobjects")
        end, { desc = ("Treesitter %s %s"):format(method:gsub("_", " "), query) })
      end

      for lhs, query in pairs({ ["]f"] = "@function.outer", ["]c"] = "@class.outer", ["]a"] = "@parameter.inner" }) do
        map("goto_next_start", { "n", "x", "o" }, lhs, query)
      end
      for lhs, query in pairs({ ["]F"] = "@function.outer", ["]C"] = "@class.outer", ["]A"] = "@parameter.inner" }) do
        map("goto_next_end", { "n", "x", "o" }, lhs, query)
      end
      for lhs, query in pairs({ ["[f"] = "@function.outer", ["[c"] = "@class.outer", ["[a"] = "@parameter.inner" }) do
        map("goto_previous_start", { "n", "x", "o" }, lhs, query)
      end
      for lhs, query in pairs({ ["[F"] = "@function.outer", ["[C"] = "@class.outer", ["[A"] = "@parameter.inner" }) do
        map("goto_previous_end", { "n", "x", "o" }, lhs, query)
      end
    end,
  },

  {
    "nvim-treesitter/nvim-treesitter-context",
    event = { "BufReadPre", "BufNewFile" },
    opts = {
      enabled = true,
      max_lines = 6,
      trim_scope = "outer",
      mode = "cursor",
      line_numbers = true,
    },
  },
}
