vim.filetype.add({
  extension = { mdx = "markdown.mdx" },
})

local function is_markdown(buf)
  local ft = buf and vim.bo[buf].filetype or ""
  return ft == "markdown" or ft == "markdown.mdx"
end

return {
  {
    "stevearc/conform.nvim",
    optional = true,
    opts = {
      formatters = {
        ["markdown-toc"] = {
          condition = function(_, ctx)
            if not is_markdown(ctx.buf) then
              return true
            end
            for _, line in ipairs(vim.api.nvim_buf_get_lines(ctx.buf, 0, -1, false)) do
              if line:find("<!%-%- toc %-%->") then
                return true
              end
            end
            return false
          end,
        },
        ["markdownlint-cli2"] = {
          condition = function(_, ctx)
            if not is_markdown(ctx.buf) then
              return true
            end
            local diag = vim.tbl_filter(function(d)
              return d.source == "markdownlint"
            end, vim.diagnostic.get(ctx.buf))
            return #diag > 0
          end,
        },
      },
      formatters_by_ft = {
        markdown = { "prettier", "markdownlint-cli2", "markdown-toc" },
        ["markdown.mdx"] = { "prettier", "markdownlint-cli2", "markdown-toc" },
      },
    },
  },
  {
    "mason-org/mason.nvim",
    opts = { ensure_installed = { "markdownlint-cli2", "markdown-toc" } },
  },
  {
    "mfussenegger/nvim-lint",
    optional = true,
    opts = {
      linters_by_ft = {
        markdown = {},
      },
    },
  },
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        marksman = {
          enabled = false,
        },
      },
    },
  },
  {
    "noisesfromspace/touchup.nvim",
    ft = { "markdown", "markdown.mdx" },
    opts = {
      filetypes = { "markdown", "markdown.mdx" },
    },
  },
  {
    "Necrom4/calcium.nvim",
    ft = { "markdown", "markdown.mdx" },
    cmd = { "Calcium" },
    opts = {
      notifications = false,
      default_mode = "append",
    },
    keys = {
      {
        "<leader>c=",
        function()
          require("calcium").calculate({ mode = "append" })
        end,
        desc = "Calculate Expression",
        mode = { "n", "x" },
        ft = { "markdown", "markdown.mdx" },
      },
    },
  },
}
