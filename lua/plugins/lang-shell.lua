local env = require("config.env")

vim.filetype.add({
  pattern = {
    ["%.env%.[%w_.-]+"] = "sh",
  },
})

return {
  -- Shared support for shell scripting and shell-adjacent files.
  {
    "nvim-treesitter/nvim-treesitter",
    opts = { ensure_installed = env.has("fish") and { "bash", "fish" } or { "bash" } },
  },
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        bashls = {},
        fish_lsp = { enabled = env.has("fish") },
      },
    },
  },
}
