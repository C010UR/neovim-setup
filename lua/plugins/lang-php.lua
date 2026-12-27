---@type string[]
local ROOT_MARKERS = {
  "composer.json",
  ".phpantom.toml",
  "mago.toml",
}

local function setup_php()
  require("config.scaffold.php").register()
end

return {
  {
    "nvim-treesitter/nvim-treesitter",
    opts = { ensure_installed = { "php", "twig" } },
  },
  {
    "neovim/nvim-lspconfig",
    init = setup_php,
    opts = {
      servers = {
        -- Guard against Mason re-enabling Twiggy if it is ever installed again.
        twiggy_language_server = { enabled = false },
        phpantom_lsp = {
          enabled = true,
          -- Twig support ships with PHPantom main, ahead of a release.
          cmd = { vim.fn.expand("~/.local/bin/phpantom_lsp") },
          mason = false,
          filetypes = { "php", "twig" },
          root_markers = ROOT_MARKERS,
        },
      },
    },
  },
  {
    "mfussenegger/nvim-dap",
    optional = true,
    opts = function()
      local dap = require("dap")
      dap.adapters.php = {
        type = "executable",
        command = "php-debug-adapter",
        args = {},
      }
    end,
  },
}
